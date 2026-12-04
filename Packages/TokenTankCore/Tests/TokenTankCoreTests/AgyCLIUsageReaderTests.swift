import Foundation
import Testing
@testable import TokenTankCore
import TokenTankDomain

@Suite("Antigravity CLI usage reader", .serialized)
struct AgyCLIUsageReaderTests {
    /// Successive sign-in stamps: each read takes the next one and the last one repeats.
    private final class SignInStamp: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [String?]

        init(_ values: String?...) { self.values = values }

        func set(_ newValue: String?) { lock.withLock { values = [newValue] } }
        func get() -> String? { lock.withLock { values.count > 1 ? values.removeFirst() : values[0] } }
    }

    /// A clock the test moves by hand.
    private final class ManualClock: @unchecked Sendable {
        private let lock = NSLock()
        private var instant = ContinuousClock.now

        func advance(by duration: Duration) { lock.withLock { instant = instant.advanced(by: duration) } }
        func now() -> ContinuousClock.Instant { lock.withLock { instant } }
    }

    private let envelope = #"{"conversation_id":"","status":"SUCCESS","num_turns":0,"command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-5h","window":"5h","remaining_fraction":0.5}]}]}}}"#

    private func makeDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("TokenTankAgyTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A fake `agy` that appends its arguments, one per line, to `launches` and then runs `body`.
    private func makeExecutable(in directory: URL, body: String) throws -> URL {
        let executable = directory.appendingPathComponent("agy")
        let script = """
        #!/bin/sh
        printf '%s\\n' "$@" >> "\(directory.path)/launches"
        printf '%s\\n' '--' >> "\(directory.path)/launches"
        \(body)
        """
        try Data(script.utf8).write(to: executable, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        return executable
    }

    private func launches(in directory: URL) -> [[String]] {
        guard let text = try? String(contentsOf: directory.appendingPathComponent("launches"), encoding: .utf8) else {
            return []
        }
        return text.split(separator: "--\n", omittingEmptySubsequences: true)
            .map { $0.split(separator: "\n").map(String.init) }
    }

    private func reader(
        _ executable: URL,
        in directory: URL,
        stamp: SignInStamp,
        timeout: Duration = .seconds(5),
        clock: ManualClock = ManualClock(),
        screenIsUnlocked: @escaping @Sendable () -> Bool = { true }
    ) -> AgyCLIUsageReader {
        AgyCLIUsageReader(
            executableCandidates: [executable],
            timeout: timeout,
            workingDirectoryParent: directory,
            screenIsUnlocked: screenIsUnlocked,
            accounts: { [Self.defaultAccount(home: directory) { stamp.get() }] },
            now: { clock.now() }
        )
    }

    static func defaultAccount(
        home: URL,
        stamp: @escaping @Sendable () async throws -> String?
    ) -> AgyCLIUsageReader.Account {
        AgyCLIUsageReader.Account(sourceID: AntigravityAccount.defaultSourceID, homeDirectory: home, signInStamp: stamp)
    }

    /// A `~/.agy-<name>` sign-in as agy 1.5.x leaves it: an owner-only token file under `.gemini`.
    @discardableResult
    private func makeFileSignIn(in home: URL, folder: String) throws -> URL {
        let directory = home.appendingPathComponent("\(folder)/.gemini/antigravity-cli", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let token = directory.appendingPathComponent("antigravity-oauth-token")
        try Data("synthetic".utf8).write(to: token)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: token.path)
        return token
    }

    /// The `HOME` of every agy launch, in order (the fake agy appends it to `homes`).
    private func homes(in directory: URL) -> [String] {
        let text = (try? String(contentsOf: directory.appendingPathComponent("homes"), encoding: .utf8)) ?? ""
        return text.split(separator: "\n").map(String.init)
    }

    @Test("runs only the read-only /usage command and returns its command data")
    func usageCommand() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let executable = try makeExecutable(in: directory, body: "printf '%s\\n' '\(envelope)'")

        let data = try await reader(executable, in: directory, stamp: SignInStamp("0x01")).readUsage()

        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect((object["groups"] as? [Any])?.count == 1)
        #expect(launches(in: directory) == [["--output-format", "json", "--log-file", "/dev/null", "-p", "/usage"]])
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(Set(leftovers) == ["agy", "launches"], "the temporary workspace is removed")
    }

    @Test("without agy's Keychain sign-in the CLI is never started")
    func missingSignIn() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let executable = try makeExecutable(in: directory, body: "printf '%s\\n' '\(envelope)'")

        await #expect(throws: CollectionError(
            kind: .externalSessionMissing,
            diagnosticCode: "antigravity.agy.sign-in-missing",
            recoveryAction: .signInSourceApp
        )) {
            try await reader(executable, in: directory, stamp: SignInStamp(nil)).readUsage()
        }
        #expect(launches(in: directory).isEmpty)
    }

    @Test("a refresh cancelled during the Keychain lookup never starts agy")
    func cancellationDuringLookupSkipsLaunch() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let executable = try makeExecutable(in: directory, body: "printf '%s\\n' '\(envelope)'")
        let reader = AgyCLIUsageReader(
            executableCandidates: [executable],
            timeout: .seconds(5),
            workingDirectoryParent: directory,
            screenIsUnlocked: { true },
            accounts: { [Self.defaultAccount(home: directory) {
                // The refresh is cancelled while the lookup is in flight; the lookup still answers.
                withUnsafeCurrentTask { $0?.cancel() }
                return "0x01"
            }] }
        )

        await #expect(throws: CancellationError.self) { try await reader.readUsage() }
        #expect(launches(in: directory).isEmpty)
    }

    @Test("a hung sign-in prompt is stopped and not reopened until the sign-in item changes or the retry interval passes")
    func signInPromptPausesLaunches() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let executable = try makeExecutable(
            in: directory,
            body: "printf '%s\\n' 'Authentication required. Please visit the URL to log in:' >&2\nexec sleep 10"
        )
        let stamp = SignInStamp("0x01")
        let clock = ManualClock()
        // The prompt is written at once; the deadline leaves room for a slow fork on a loaded machine.
        let reader = reader(executable, in: directory, stamp: stamp, timeout: .seconds(2), clock: clock)
        let required = CollectionError(
            kind: .authenticationRejected,
            diagnosticCode: "antigravity.agy.sign-in-required",
            recoveryAction: .signInSourceApp
        )

        await #expect(throws: required) { try await reader.readUsage() }
        clock.advance(by: AgyCLIUsageReader.signInRetryInterval - .seconds(1))
        await #expect(throws: required) { try await reader.readUsage() }
        #expect(launches(in: directory).count == 1)

        stamp.set("0x02")
        await #expect(throws: required) { try await reader.readUsage() }
        #expect(launches(in: directory).count == 2)

        clock.advance(by: AgyCLIUsageReader.signInRetryInterval)
        await #expect(throws: required) { try await reader.readUsage() }
        #expect(launches(in: directory).count == 3, "a failure that was only momentary is retried")
    }

    @Test("a retry that succeeds ends the pause")
    func successfulRetryEndsPause() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let outcome = directory.appendingPathComponent("outcome")
        try Data("fail".utf8).write(to: outcome)
        let executable = try makeExecutable(
            in: directory,
            body: """
            if [ "$(cat '\(outcome.path)')" = fail ]; then
              printf '%s\\n' 'Authentication required. Please visit the URL to log in:' >&2
              exit 1
            fi
            printf '%s\\n' '\(envelope)'
            """
        )
        let stamp = SignInStamp("0x01")
        let reader = reader(executable, in: directory, stamp: stamp)

        await #expect(throws: CollectionError.self) { try await reader.readUsage() }
        // The item changing lifts the pause; that run succeeds and must clear the pause, so a
        // later prompt on the original stamp within the retry interval still starts agy.
        stamp.set("0x02")
        try Data("ok".utf8).write(to: outcome)
        _ = try await reader.readUsage()
        stamp.set("0x01")
        try Data("fail".utf8).write(to: outcome)
        await #expect(throws: CollectionError.self) { try await reader.readUsage() }
        #expect(launches(in: directory).count == 3)
    }

    @Test("agy runs without /usr/bin on PATH, so it cannot open a browser sign-in")
    func pathHasNoOpen() {
        let environment = AgyCLIUsageReader.environment(
            homeDirectory: URL(fileURLWithPath: "/home"),
            workingDirectory: URL(fileURLWithPath: "/work"),
            fileTokenStorage: false
        )
        let path = (environment["PATH"] ?? "").split(separator: ":").map(String.init)
        #expect(!path.isEmpty)
        #expect(!path.contains("/usr/bin"))
        #expect(path.allSatisfy { !FileManager.default.isExecutableFile(atPath: "\($0)/open") })
    }

    @Test("a sign-in item agy rewrites during the failing run is the one that pauses launches")
    func stampAfterFailureIsRemembered() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let executable = try makeExecutable(
            in: directory,
            body: #"printf '%s\n' '{"status":"ERROR","error":"authentication failed or timed out","num_turns":0}'"#
        )
        let reader = reader(executable, in: directory, stamp: SignInStamp("0x01", "0x02"))

        await #expect(throws: CollectionError.self) { try await reader.readUsage() }
        await #expect(throws: CollectionError.self) { try await reader.readUsage() }
        #expect(launches(in: directory).count == 1)
    }

    @Test("a console locked during the failing run skips the second Keychain lookup")
    func lockDuringRunKeepsPreRunStamp() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let executable = try makeExecutable(
            in: directory,
            body: #"printf '%s\n' '{"status":"ERROR","error":"authentication failed or timed out","num_turns":0}'"#
        )
        // Before the lookup, before the launch, after the failure, then the next refresh.
        let unlockChecks = SignInStamp("unlocked", "unlocked", "locked", "unlocked")
        let stamp = SignInStamp("0x01", "0x02")
        let reader = reader(executable, in: directory, stamp: stamp) { unlockChecks.get() == "unlocked" }

        await #expect(throws: CollectionError.self) { try await reader.readUsage() }
        // The locked check skipped the post-run lookup, so 0x02 is new to the reader and agy runs again.
        await #expect(throws: CollectionError.self) { try await reader.readUsage() }
        #expect(launches(in: directory).count == 2)
    }

    @Test("a refresh cancelled during the post-failure Keychain lookup ends as cancelled")
    func cancellationDuringPostFailureLookup() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let executable = try makeExecutable(
            in: directory,
            body: #"printf '%s\n' '{"status":"ERROR","error":"authentication failed or timed out","num_turns":0}'"#
        )
        let lookups = SignInStamp("first", "second")
        let reader = AgyCLIUsageReader(
            executableCandidates: [executable],
            timeout: .seconds(5),
            workingDirectoryParent: directory,
            screenIsUnlocked: { true },
            accounts: { [Self.defaultAccount(home: directory) {
                if lookups.get() == "second" {
                    withUnsafeCurrentTask { $0?.cancel() }
                    throw CancellationError()
                }
                return "0x01"
            }] }
        )

        await #expect(throws: CancellationError.self) { try await reader.readUsage() }
        #expect(launches(in: directory).count == 1)
    }

    @Test("cancelling a refresh stops agy and removes its workspace")
    func cancellationStopsTheChild() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let started = directory.appendingPathComponent("started")
        #expect(mkfifo(started.path, 0o600) == 0)
        let executable = try makeExecutable(in: directory, body: "printf 'up' > '\(started.path)'\nexec sleep 30")
        let reader = reader(executable, in: directory, stamp: SignInStamp("0x01"), timeout: .seconds(30))
        let clock = ContinuousClock()
        let begin = clock.now
        let task = Task { try await reader.readUsage() }
        // Opening the FIFO blocks until the fake agy writes to it, so the child is running after this.
        _ = try await Task.detached { try FileHandle(forReadingFrom: started).readToEnd() }.value
        task.cancel()

        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(begin.duration(to: clock.now) < .seconds(10))
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(Set(leftovers) == ["agy", "launches", "started"])
    }

    @Test("a flood on stderr is capped and the run still ends at the deadline")
    func stderrIsBounded() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let executable = try makeExecutable(in: directory, body: "/usr/bin/head -c 5000000 /dev/zero >&2\nexec sleep 10")

        await #expect(throws: CollectionError(kind: .sourceUnavailable, diagnosticCode: "antigravity.agy.timeout")) {
            try await reader(executable, in: directory, stamp: SignInStamp("0x01"), timeout: .seconds(1)).readUsage()
        }
    }

    @Test("a valid envelope from a child that then hangs with stderr open is a timeout")
    func envelopeThenHangIsTimeout() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let executable = try makeExecutable(in: directory, body: "printf '%s\\n' '\(envelope)'\nexec >&-\nexec sleep 10")

        await #expect(throws: CollectionError(kind: .sourceUnavailable, diagnosticCode: "antigravity.agy.timeout")) {
            try await reader(executable, in: directory, stamp: SignInStamp("0x01"), timeout: .seconds(1)).readUsage()
        }
    }

    @Test("stdout beyond 4 MiB is a size failure, not usage")
    func stdoutIsBounded() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let executable = try makeExecutable(in: directory, body: "/usr/bin/head -c 5000000 /dev/zero")

        await #expect(throws: CollectionError(kind: .malformedResponse, diagnosticCode: "antigravity.agy.response-size-limit")) {
            try await reader(executable, in: directory, stamp: SignInStamp("0x01")).readUsage()
        }
    }

    @Test("a console that locks during the Keychain lookup does not start agy")
    func lockDuringLookupSkipsLaunch() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let executable = try makeExecutable(in: directory, body: "printf '%s\\n' '\(envelope)'")
        let unlockChecks = SignInStamp("unlocked", "locked")

        await #expect(throws: CollectionError(kind: .keychainUnavailable, diagnosticCode: "antigravity.agy.screen-locked", recoveryAction: .retry)) {
            try await reader(executable, in: directory, stamp: SignInStamp("0x01")) { unlockChecks.get() == "unlocked" }.readUsage()
        }
        #expect(launches(in: directory).isEmpty)
    }

    @Test("an envelope that is not the usage command, took a model turn, or failed is not usage")
    func envelopeContract() throws {
        func run(_ stdout: String, status: Int32 = 0, stderr: String = "") -> BoundedRun {
            BoundedRun(stdout: Data(stdout.utf8), stderr: Data(stderr.utf8), status: status, failure: nil)
        }
        let modelReply = #"{"conversation_id":"c1","status":"SUCCESS","response":"/usage is not supported","num_turns":1}"#
        let usageWithTurn = envelope.replacingOccurrences(of: #""num_turns":0"#, with: #""num_turns":1"#)
        let authError = #"{"status":"ERROR","error":"authentication failed or timed out","num_turns":0}"#
        #expect(throws: CollectionError(kind: .schemaChanged, diagnosticCode: "antigravity.agy.usage-missing")) {
            try AgyCLIUsageReader.usageData(from: run(modelReply))
        }
        #expect(throws: CollectionError(kind: .schemaChanged, diagnosticCode: "antigravity.agy.model-turn")) {
            try AgyCLIUsageReader.usageData(from: run(usageWithTurn))
        }
        #expect(throws: CollectionError(kind: .sourceUnavailable, diagnosticCode: "antigravity.agy.exit-2")) {
            try AgyCLIUsageReader.usageData(from: run("", status: 2))
        }
        #expect(throws: CollectionError(kind: .authenticationRejected, diagnosticCode: "antigravity.agy.sign-in-required", recoveryAction: .signInSourceApp)) {
            try AgyCLIUsageReader.usageData(from: run(authError))
        }
        #expect(throws: CollectionError(kind: .authenticationRejected, diagnosticCode: "antigravity.agy.sign-in-required", recoveryAction: .signInSourceApp)) {
            try AgyCLIUsageReader.usageData(from: run("", status: 1, stderr: "\u{1B}[1mAUTHENTICATION REQUIRED.\u{1B}[0m Please visit"))
        }
        #expect(throws: Never.self) { try AgyCLIUsageReader.usageData(from: run(envelope)) }
    }

    @Test("the sign-in stamp is the mdat attribute the security tool lists; exit 44 is no sign-in")
    func securityToolStamp() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        func tool(_ body: String) throws -> URL {
            let url = directory.appendingPathComponent("security-\(UUID().uuidString)")
            try Data("#!/bin/sh\nprintf '%s\\n' \"$@\" > '\(directory.path)/security-args'\n\(body)\n".utf8).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
            return url
        }
        let listing = #"""
        cat <<'EOF'
        keychain: "/Users/u/Library/Keychains/login.keychain-db"
            "acct"<blob>="antigravity"
            "mdat"<timedate>=0x32303236313132333038353830335A00  "20261123085803Z\000"
            "svce"<blob>="gemini"
        EOF
        """#
        func stamp(_ body: String) async throws -> String? {
            try await AgyCLIUsageReader.keychainSignInStamp(securityTool: try tool(body), timeout: .seconds(2))
        }
        func keychainError(_ code: String) -> CollectionError {
            CollectionError(kind: .keychainUnavailable, diagnosticCode: code, recoveryAction: .retry)
        }

        #expect(try await stamp(listing) == "0x32303236313132333038353830335A00")
        let arguments = try String(contentsOf: directory.appendingPathComponent("security-args"), encoding: .utf8)
        #expect(arguments == "find-generic-password\n-s\ngemini\n-a\nantigravity\n", "attributes only, never -w")
        #expect(try await stamp("exit 44") == nil)
        await #expect(throws: keychainError("antigravity.agy.keychain.status-51")) { try await stamp("exit 51") }
        await #expect(throws: keychainError("antigravity.agy.keychain.attributes-invalid")) { try await stamp("echo 'keychain: x'") }
        await #expect(throws: keychainError("antigravity.agy.keychain.timeout")) { try await stamp("exec sleep 10") }
        await #expect(throws: keychainError("antigravity.agy.keychain.launch-failed")) {
            try await AgyCLIUsageReader.keychainSignInStamp(securityTool: directory.appendingPathComponent("missing"))
        }
    }

    @Test("each account runs agy with its own HOME, excluded accounts are never started")
    func perAccountHome() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let executable = try makeExecutable(
            in: directory,
            body: "printf '%s %s\\n' \"$HOME\" \"${AGY_CLI_FORCE_FILE_TOKEN_STORAGE:-keychain}\" >> '\(directory.path)/homes'\nprintf '%s\\n' '\(envelope)'"
        )
        let work = directory.appendingPathComponent(".agy-work", isDirectory: true)
        let other = directory.appendingPathComponent(".agy-other", isDirectory: true)
        let reader = AgyCLIUsageReader(
            executableCandidates: [executable],
            timeout: .seconds(5),
            workingDirectoryParent: directory,
            screenIsUnlocked: { true },
            accounts: {
                [
                    Self.defaultAccount(home: directory) { "0x01" },
                    AgyCLIUsageReader.Account(sourceID: "antigravity.home.work", homeDirectory: work) { "1:2.3" },
                    AgyCLIUsageReader.Account(sourceID: "antigravity.home.other", homeDirectory: other) { "4:5.6" },
                ]
            }
        )

        let reads = try await reader.readAccounts(excluding: ["antigravity.home.other"])

        #expect(reads.map(\.sourceID) == [AntigravityAccount.defaultSourceID, "antigravity.home.work"])
        #expect(reads.allSatisfy { $0.data != nil && $0.failure == nil })
        // Only the default account may use the Keychain; a folder account's refresh writing there
        // makes macOS show "Keychain Not Found", since that HOME has no login Keychain.
        #expect(homes(in: directory) == ["\(directory.path) keychain", "\(work.path) 1"])
        #expect(launches(in: directory).allSatisfy { $0 == AgyCLIUsageReader.arguments })
    }

    @Test("beside a ~/.agy-<name> account, a default without a Keychain sign-in is left out")
    func absentDefaultBesideFolderAccount() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let executable = try makeExecutable(
            in: directory,
            body: "printf '%s\\n' \"$HOME\" >> '\(directory.path)/homes'\nprintf '%s\\n' '\(envelope)'"
        )
        let work = directory.appendingPathComponent(".agy-work", isDirectory: true)
        let reader = AgyCLIUsageReader(
            executableCandidates: [executable],
            timeout: .seconds(5),
            workingDirectoryParent: directory,
            screenIsUnlocked: { true },
            accounts: {
                [
                    Self.defaultAccount(home: directory) { nil },
                    AgyCLIUsageReader.Account(sourceID: "antigravity.home.work", homeDirectory: work) { "1:2.3" },
                ]
            }
        )

        let reads = try await reader.readAccounts(excluding: [])

        #expect(reads.map(\.sourceID) == ["antigravity.home.work"])
        #expect(reads.first?.data != nil)
        #expect(homes(in: directory) == [work.path])

        let alone = AgyCLIUsageReader(
            executableCandidates: [executable],
            timeout: .seconds(5),
            workingDirectoryParent: directory,
            screenIsUnlocked: { true },
            accounts: { [Self.defaultAccount(home: directory) { nil }] }
        )
        let only = try await alone.readAccounts(excluding: [])
        #expect(only.map(\.failure) == [CollectionError(
            kind: .externalSessionMissing,
            diagnosticCode: "antigravity.agy.sign-in-missing",
            recoveryAction: .signInSourceApp
        )], "with no other account the missing sign-in is still shown")
    }

    @Test("a sign-in prompt pauses only the account that asked for it")
    func pauseIsPerAccount() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let executable = try makeExecutable(
            in: directory,
            body: """
            printf '%s\\n' "$HOME" >> '\(directory.path)/homes'
            case "$HOME" in
              *.agy-work) printf '%s\\n' 'Authentication required. Please visit the URL to log in:' >&2; exit 1 ;;
            esac
            printf '%s\\n' '\(envelope)'
            """
        )
        let work = directory.appendingPathComponent(".agy-work", isDirectory: true)
        let clock = ManualClock()
        let reader = AgyCLIUsageReader(
            executableCandidates: [executable],
            timeout: .seconds(5),
            workingDirectoryParent: directory,
            screenIsUnlocked: { true },
            accounts: {
                [
                    Self.defaultAccount(home: directory) { "0x01" },
                    AgyCLIUsageReader.Account(sourceID: "antigravity.home.work", homeDirectory: work) { "1:2.3" },
                ]
            },
            now: { clock.now() }
        )
        let required = CollectionError(
            kind: .authenticationRejected,
            diagnosticCode: "antigravity.agy.sign-in-required",
            recoveryAction: .signInSourceApp
        )

        let first = try await reader.readAccounts(excluding: [])
        #expect(first.map(\.failure) == [nil, required])
        let second = try await reader.readAccounts(excluding: [])
        #expect(second.map(\.failure) == [nil, required])
        #expect(second.first?.data != nil)
        #expect(homes(in: directory) == [directory.path, work.path, directory.path], "the paused account is not started again")
    }

    @Test("a ~/.agy-<name> sign-in is the token file's attributes: present, missing, or behind a symlink")
    func fileSignInDetection() throws {
        let home = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: home) }
        let unsafe = CollectionError(kind: .unsafePath, diagnosticCode: "antigravity.agy.sign-in-file.unsafe")

        #expect(try AgyCLIUsageReader.fileSignIn(homeDirectory: home, folderName: ".agy-work") == nil)
        try FileManager.default.createDirectory(
            at: home.appendingPathComponent(".agy-work/.gemini/antigravity-cli"),
            withIntermediateDirectories: true
        )
        #expect(try AgyCLIUsageReader.fileSignIn(homeDirectory: home, folderName: ".agy-work") == nil)

        let token = try makeFileSignIn(in: home, folder: ".agy-work")
        let written = Date(timeIntervalSince1970: 1_800_000_000)
        try FileManager.default.setAttributes([.modificationDate: written], ofItemAtPath: token.path)
        let signIn = try #require(try AgyCLIUsageReader.fileSignIn(homeDirectory: home, folderName: ".agy-work"))
        #expect(signIn.modifiedAt == written)
        try FileManager.default.setAttributes([.modificationDate: written.addingTimeInterval(60)], ofItemAtPath: token.path)
        let rewritten = try #require(try AgyCLIUsageReader.fileSignIn(homeDirectory: home, folderName: ".agy-work"))
        #expect(rewritten.stamp != signIn.stamp)

        // A symlinked parent inside the folder would let the check leave the home directory.
        let elsewhere = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: elsewhere) }
        try makeFileSignIn(in: elsewhere, folder: "target")
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".agy-linked"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: home.appendingPathComponent(".agy-linked/.gemini"),
            withDestinationURL: elsewhere.appendingPathComponent("target/.gemini")
        )
        #expect(throws: unsafe) { try AgyCLIUsageReader.fileSignIn(homeDirectory: home, folderName: ".agy-linked") }

        try FileManager.default.createSymbolicLink(
            at: home.appendingPathComponent(".agy-alias"),
            withDestinationURL: elsewhere.appendingPathComponent("target")
        )
        #expect(throws: unsafe) { try AgyCLIUsageReader.fileSignIn(homeDirectory: home, folderName: ".agy-alias") }

        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: token.path)
        #expect(throws: unsafe) { try AgyCLIUsageReader.fileSignIn(homeDirectory: home, folderName: ".agy-work") }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: token.path)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o777],
            ofItemAtPath: home.appendingPathComponent(".agy-work/.gemini").path
        )
        #expect(throws: unsafe) { try AgyCLIUsageReader.fileSignIn(homeDirectory: home, folderName: ".agy-work") }
        #expect(throws: unsafe) { try AgyCLIUsageReader.fileSignIn(homeDirectory: home, folderName: "../.agy-work") }
    }

    @Test("discovery lists the default sign-in, then signed-in ~/.agy-<name> folders; an unsafe one fails without starting agy")
    func discoveryAndUnsafeFolder() async throws {
        let home = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: home) }
        let elsewhere = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: elsewhere) }
        try makeFileSignIn(in: home, folder: ".agy-work")
        try makeFileSignIn(in: home, folder: ".agy-Bad!")
        try makeFileSignIn(in: elsewhere, folder: "target")
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".agy-empty"), withIntermediateDirectories: true)
        try Data("notes".utf8).write(to: home.appendingPathComponent(".agy-notes"))
        try FileManager.default.createSymbolicLink(
            at: home.appendingPathComponent(".agy-link"),
            withDestinationURL: elsewhere.appendingPathComponent("target")
        )

        let discovered = AgyCLIUsageReader.discoverAccounts(homeDirectory: home)
        #expect(discovered.map(\.sourceID) == [AntigravityAccount.defaultSourceID, "antigravity.home.link", "antigravity.home.work"])
        #expect(discovered.map(\.homeDirectory.path) == [
            home.path,
            home.appendingPathComponent(".agy-link").path,
            home.appendingPathComponent(".agy-work").path,
        ])

        let executable = try makeExecutable(
            in: home,
            body: "printf '%s\\n' \"$HOME\" >> '\(home.path)/homes'\nprintf '%s\\n' '\(envelope)'"
        )
        // The default account's Keychain lookup is left out; only the folder accounts are read.
        let folders = Array(discovered.dropFirst())
        let reader = AgyCLIUsageReader(
            executableCandidates: [executable],
            timeout: .seconds(5),
            workingDirectoryParent: home,
            screenIsUnlocked: { true },
            accounts: { folders }
        )
        let reads = try await reader.readAccounts(excluding: [])
        #expect(reads.map(\.failure) == [CollectionError(kind: .unsafePath, diagnosticCode: "antigravity.agy.sign-in-file.unsafe"), nil])
        #expect(homes(in: home) == [home.appendingPathComponent(".agy-work").path])
    }

    @Test("~/.agy-<name> folder names map to stable source IDs")
    func folderSourceIDs() {
        #expect(AntigravityAccount.homeDirectorySourceID(named: ".agy-work") == "antigravity.home.work")
        #expect(AntigravityAccount.homeDirectorySourceID(named: ".agy-Work_2") == "antigravity.home.work_2")
        #expect(AntigravityAccount.homeDirectorySourceID(named: ".agy-") == nil)
        #expect(AntigravityAccount.homeDirectorySourceID(named: ".agy-a.b") == nil)
        #expect(AntigravityAccount.homeDirectorySourceID(named: ".agy-\(String(repeating: "a", count: 65))") == nil)
        #expect(AntigravityAccount.homeDirectorySourceID(named: ".gemini") == nil)
    }

    @Test("Antigravity sends no HTTP request of its own")
    func noNetworkRoute() {
        for url in [
            "https://daily-cloudcode-pa.googleapis.com/v1internal:retrieveUserQuotaSummary",
            "https://cloudcode-pa.googleapis.com/v1internal:loadCodeAssist",
            "https://oauth2.googleapis.com/token",
        ] {
            let request = NetworkRequest(
                providerID: .antigravity,
                url: URL(string: url)!,
                method: .post,
                body: Data("{}".utf8),
                timeout: 15
            )
            #expect(!URLSessionNetworkClient.isAllowed(request))
        }
    }
}

private extension AgyCLIUsageReader {
    /// The single account's usage, or its failure.
    func readUsage() async throws -> Data {
        let read = try await readAccounts(excluding: []).first
        if let failure = read?.failure { throw failure }
        guard let data = read?.data else { throw CollectionError(kind: .sourceUnavailable, diagnosticCode: "test.no-account") }
        return data
    }
}
