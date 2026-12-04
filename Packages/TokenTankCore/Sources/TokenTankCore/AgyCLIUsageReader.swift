import Darwin
import Foundation
import TokenTankDomain

/// One Antigravity sign-in. The default one is agy's login Keychain item in the real home; an extra
/// one is a `~/.agy-<name>` folder used as agy's `HOME`, where agy keeps its sign-in in a file.
public enum AntigravityAccount {
    public static let defaultSourceID = "antigravity.agy"
    public static let homeDirectoryPrefix = ".agy-"

    /// The source for a directory directly under the home directory (".agy-work"); `nil` for any
    /// other name or a suffix outside `a-z 0-9 - _` and 64 characters.
    public static func homeDirectorySourceID(named name: String) -> String? {
        guard name.hasPrefix(homeDirectoryPrefix) else { return nil }
        let suffix = String(name.dropFirst(homeDirectoryPrefix.count)).lowercased()
        let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789-_")
        guard !suffix.isEmpty, suffix.count <= 64, suffix.allSatisfy(allowed.contains) else { return nil }
        return "antigravity.home.\(suffix)"
    }
}

/// The attributes of agy's sign-in file in a `~/.agy-<name>` folder; its contents are never read.
public struct AgyFileSignIn: Equatable, Sendable {
    public let modifiedAt: Date
    /// Inode and modification time, which change whenever agy writes a new sign-in.
    let stamp: String
}

/// Runs the official Antigravity CLI's read-only `/usage` command once per sign-in, which answers
/// from the CLI's own sign-in without a model turn. The CLI renews its own token; Token Jar never
/// reads the token, only the attributes of the Keychain item (default account) or the sign-in file
/// (`~/.agy-<name>` accounts, run with that folder as `HOME`).
///
/// Without a usable sign-in `agy` asks for a browser sign-in instead. The reader launches it only
/// while that sign-in exists and without `/usr/bin` on `PATH`, so `agy` cannot run `open` and no
/// browser appears. A refresh can also fail for a moment (no network right after waking), so after
/// `agy` asked an account for a sign-in the reader tries that account again once its sign-in
/// changes or `signInRetryInterval` has passed, instead of on every refresh or never.
public actor AgyCLIUsageReader: AntigravityUsageReader {
    /// One sign-in to read: the `HOME` agy runs with and how to find that sign-in's stamp.
    struct Account: Sendable {
        let sourceID: String
        let homeDirectory: URL
        let signInStamp: @Sendable () async throws -> String?
    }

    static let keychainService = "gemini"
    static let keychainAccount = "antigravity"
    static let maximumTimeout: Duration = .seconds(30)
    static let signInRetryInterval: Duration = .seconds(15 * 60)
    static let securityTool = URL(fileURLWithPath: "/usr/bin/security")
    /// Where agy keeps a file sign-in inside its `HOME` (agy 1.5.x).
    public static let signInFileDirectories = [".gemini", "antigravity-cli"]
    public static let signInFileName = "antigravity-oauth-token"
    /// Makes agy keep its sign-in in that file only. Without it agy first tries the Keychain, and
    /// under a `HOME` with no login Keychain macOS answers with a "Keychain Not Found" dialog.
    public static let fileTokenStorageVariable = "AGY_CLI_FORCE_FILE_TOKEN_STORAGE"
    /// `security` exits with `errSecItemNotFound` truncated to its low byte.
    private static let itemNotFoundExitStatus: Int32 = 44

    private let executableCandidates: [URL]
    private let timeout: Duration
    private let workingDirectoryParent: URL
    private let screenIsUnlocked: @Sendable () -> Bool
    private let accounts: @Sendable () async -> [Account]
    private let now: @Sendable () -> ContinuousClock.Instant
    /// Per account: the sign-in stamp when `agy` last asked for a new sign-in, and when.
    private var rejectedSignIns: [String: (stamp: String, at: ContinuousClock.Instant)] = [:]

    /// The allowlisted agy locations, always resolved from the real home directory.
    public static func defaultExecutableCandidates(homeDirectory: URL) -> [URL] {
        [
            homeDirectory.appendingPathComponent(".local/bin/agy"),
            URL(fileURLWithPath: "/opt/homebrew/bin/agy"),
            URL(fileURLWithPath: "/usr/local/bin/agy"),
        ]
    }

    public init(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.init(
            executableCandidates: Self.defaultExecutableCandidates(homeDirectory: homeDirectory),
            timeout: Self.maximumTimeout,
            screenIsUnlocked: consoleSessionIsUnlocked,
            accounts: { Self.discoverAccounts(homeDirectory: homeDirectory) }
        )
    }

    init(
        executableCandidates: [URL],
        timeout: Duration,
        workingDirectoryParent: URL = FileManager.default.temporaryDirectory,
        screenIsUnlocked: @escaping @Sendable () -> Bool,
        accounts: @escaping @Sendable () async -> [Account],
        now: @escaping @Sendable () -> ContinuousClock.Instant = { ContinuousClock.now }
    ) {
        self.executableCandidates = executableCandidates
        self.timeout = min(max(timeout, .milliseconds(1)), Self.maximumTimeout)
        self.workingDirectoryParent = workingDirectoryParent
        self.screenIsUnlocked = screenIsUnlocked
        self.accounts = accounts
        self.now = now
    }

    /// Reads every account except `sourceIDs`, one after another; an excluded account's agy is
    /// never started. A failure belongs to its account; cancellation ends the whole read.
    public func readAccounts(excluding sourceIDs: Set<String>) async throws -> [AntigravityAccountRead] {
        let discovered = await accounts()
        let known = Set(discovered.map(\.sourceID))
        rejectedSignIns = rejectedSignIns.filter { known.contains($0.key) }
        var reads: [AntigravityAccountRead] = []
        for account in discovered where !sourceIDs.contains(account.sourceID) {
            do {
                reads.append(.success(sourceID: account.sourceID, data: try await readUsage(account)))
            } catch let error as CollectionError {
                reads.append(.failed(sourceID: account.sourceID, failure: error))
            }
        }
        // Beside other sign-ins, a default with no Keychain sign-in is not an account; listing it
        // would only add a permanent sign-in failure. Claude's discovery skips it the same way.
        if reads.count > 1 {
            reads.removeAll { $0.sourceID == AntigravityAccount.defaultSourceID && $0.failure == Self.signInMissing }
        }
        return reads
    }

    private func readUsage(_ account: Account) async throws -> Data {
        try Task.checkCancellation()
        guard screenIsUnlocked() else { throw Self.screenLocked }
        guard let signIn = try await account.signInStamp() else { throw Self.signInMissing }
        if let rejected = rejectedSignIns[account.sourceID], rejected.stamp == signIn,
           now() < rejected.at.advanced(by: Self.signInRetryInterval) {
            throw Self.signInRequired
        }
        // agy reads the Keychain itself, so a console that locked during the lookup also skips it.
        guard screenIsUnlocked() else { throw Self.screenLocked }
        try Task.checkCancellation()
        guard let executable = executableCandidates.first(where: {
            FileManager.default.isExecutableFile(atPath: $0.path)
        }) else {
            throw CollectionError(kind: .sourceUnavailable, diagnosticCode: "antigravity.agy.executable-missing")
        }
        let run = try await runAgy(executable, account: account)
        do {
            let usage = try Self.usageData(from: run)
            rejectedSignIns[account.sourceID] = nil
            return usage
        } catch let error as CollectionError where error == Self.signInRequired {
            // agy may rewrite its sign-in while failing; remember the stamp it left behind, unless the
            // console locked meanwhile (no lookups then). A failed lookup keeps the pre-run stamp;
            // cancellation still ends the refresh as cancelled.
            var after: String?
            if screenIsUnlocked() {
                do {
                    after = try await account.signInStamp()
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    after = nil
                }
            }
            rejectedSignIns[account.sourceID] = (after ?? signIn, now())
            throw error
        }
    }

    /// `command.data` of a successful `/usage` envelope that took no model turn. A sign-in prompt
    /// on stderr or an authentication error in the envelope means the CLI's sign-in no longer works.
    static func usageData(from run: BoundedRun) throws -> Data {
        let root = try? JSONSerialization.jsonObject(with: run.stdout) as? [String: Any]
        if String(decoding: run.stderr, as: UTF8.self).lowercased().contains("authentication required")
            || (root?["error"] as? String)?.localizedCaseInsensitiveContains("authentication") == true {
            throw signInRequired
        }
        if let failure = run.failure { throw failure }
        guard run.status == 0 else {
            throw CollectionError(kind: .sourceUnavailable, diagnosticCode: "antigravity.agy.exit-\(run.status)")
        }
        guard let root else {
            throw CollectionError(kind: .malformedResponse, diagnosticCode: "antigravity.agy.invalid-json")
        }
        guard root["status"] as? String == "SUCCESS" else {
            throw CollectionError(kind: .sourceUnavailable, diagnosticCode: "antigravity.agy.command-failed")
        }
        guard let command = root["command"] as? [String: Any],
              command["name"] as? String == "usage",
              let data = command["data"] as? [String: Any]
        else {
            throw CollectionError(kind: .schemaChanged, diagnosticCode: "antigravity.agy.usage-missing")
        }
        guard root["num_turns"] as? Int == 0 else {
            throw CollectionError(kind: .schemaChanged, diagnosticCode: "antigravity.agy.model-turn")
        }
        return try JSONSerialization.data(withJSONObject: data, options: [.sortedKeys])
    }

    /// The log goes to `/dev/null` so the CLI writes no file Token Jar has to bound.
    static let arguments = ["--output-format", "json", "--log-file", "/dev/null", "-p", "/usage"]

    /// A `~/.agy-<name>` account (`fileTokenStorage`) also keeps its token refreshes in its file.
    static func environment(homeDirectory: URL, workingDirectory: URL, fileTokenStorage: Bool) -> [String: String] {
        let username = NSUserName()
        // No GEMINI_API_KEY or other overrides: agy must answer from its own sign-in under HOME.
        // No /usr/bin: agy starts a browser sign-in through `open` from PATH, and only a person can
        // finish that sign-in, so it fails with a sign-in prompt instead. /usage needs no other tool.
        var environment = [
            "HOME": homeDirectory.path,
            "USER": username,
            "LOGNAME": username,
            "PATH": "/bin:/usr/sbin:/sbin",
            "PWD": workingDirectory.path,
            "TMPDIR": FileManager.default.temporaryDirectory.path,
            "TERM": "dumb",
            "NO_COLOR": "1",
            "LANG": "en_US.UTF-8",
        ]
        if fileTokenStorage { environment[fileTokenStorageVariable] = "1" }
        return environment
    }

    /// The modification stamp of agy's sign-in item, or `nil` when the CLI is not signed in.
    /// `/usr/bin/security` without `-w` prints only attributes, so no Keychain dialog can appear,
    /// and a stalled lookup is terminated at the deadline instead of blocking collection.
    static func keychainSignInStamp(securityTool: URL = securityTool, timeout: Duration = .seconds(5)) async throws -> String? {
        let process = Process()
        process.executableURL = securityTool
        process.arguments = ["find-generic-password", "-s", keychainService, "-a", keychainAccount]
        let run: BoundedRun
        do {
            run = try await runBounded(process, timeout: timeout, diagnosticPrefix: "antigravity.agy.keychain")
        } catch let error as CollectionError {
            throw keychainError(error.diagnosticCode)
        }
        if let failure = run.failure { throw keychainError(failure.diagnosticCode) }
        switch run.status {
        case 0:
            guard let stamp = signInStamp(fromSecurityOutput: run.stdout) else {
                throw keychainError("antigravity.agy.keychain.attributes-invalid")
            }
            return stamp
        case itemNotFoundExitStatus:
            return nil
        case let status:
            throw keychainError("antigravity.agy.keychain.status-\(status)")
        }
    }

    /// The raw `mdat` attribute (`"mdat"<timedate>=0x3230…5A00`) of a `security` attribute listing.
    static func signInStamp(fromSecurityOutput output: Data) -> String? {
        let text = String(decoding: output, as: UTF8.self)
        guard let range = text.range(of: #""mdat"<timedate>=0x[0-9A-Fa-f]+"#, options: .regularExpression) else {
            return nil
        }
        return String(text[range].split(separator: "=").last ?? "")
    }

    /// The default account (real home, Keychain sign-in) first, then every `~/.agy-<name>` folder
    /// with a valid name whose sign-in file exists, in name order. A folder (or symlink) whose path
    /// to that file is unsafe is listed too, so its read reports the unsafe path instead of the
    /// account vanishing; a plain file with such a name is ignored.
    static func discoverAccounts(homeDirectory: URL, fileManager: FileManager = .default) -> [Account] {
        var accounts = [Account(
            sourceID: AntigravityAccount.defaultSourceID,
            homeDirectory: homeDirectory,
            signInStamp: { try await keychainSignInStamp() }
        )]
        var seen: Set<String> = [AntigravityAccount.defaultSourceID]
        let names = ((try? fileManager.contentsOfDirectory(atPath: homeDirectory.path)) ?? [])
            .filter { $0.hasPrefix(AntigravityAccount.homeDirectoryPrefix) }
            .sorted()
        for name in names {
            guard let sourceID = AntigravityAccount.homeDirectorySourceID(named: name),
                  !seen.contains(sourceID)
            else { continue }
            let present: Bool
            do {
                present = try fileSignIn(homeDirectory: homeDirectory, folderName: name) != nil
            } catch {
                // A folder or symlink that fails the checks is reported; a plain file is no sign-in.
                // attributesOfItem describes a symlink itself, not its target.
                let entry = homeDirectory.appendingPathComponent(name).path
                let type = (try? fileManager.attributesOfItem(atPath: entry))?[.type] as? FileAttributeType
                present = type != nil && type != .typeRegular
            }
            guard present else { continue }
            seen.insert(sourceID)
            accounts.append(Account(
                sourceID: sourceID,
                homeDirectory: homeDirectory.appendingPathComponent(name, isDirectory: true),
                signInStamp: { try fileSignIn(homeDirectory: homeDirectory, folderName: name)?.stamp }
            ))
        }
        return accounts
    }

    /// The attributes of agy's sign-in file in `~/<folderName>`, or `nil` while there is none.
    /// Every folder from the home directory down is opened without following a symlink and must
    /// be a directory of this user that others cannot write. The file is opened without following
    /// a symlink for event notification only (`O_EVTONLY`, no read access), never read, and must be
    /// this user's single-link regular file readable by nobody else.
    public static func fileSignIn(homeDirectory: URL, folderName: String) throws -> AgyFileSignIn? {
        guard AntigravityAccount.homeDirectorySourceID(named: folderName) != nil else { throw signInFileUnsafe }
        let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
        var directory = Darwin.open(homeDirectory.path, flags)
        guard directory >= 0 else { throw signInFileUnsafe }
        defer { Darwin.close(directory) }
        try validateSignInDirectory(directory)
        for component in [folderName] + signInFileDirectories {
            let next = openat(directory, component, flags)
            guard next >= 0 else {
                if errno == ENOENT { return nil }
                throw signInFileUnsafe
            }
            Darwin.close(directory)
            directory = next
            try validateSignInDirectory(directory)
        }
        let file = openat(directory, signInFileName, O_EVTONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else {
            if errno == ENOENT { return nil }
            throw signInFileUnsafe
        }
        defer { Darwin.close(file) }
        let attributes = try attributes(of: file)
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == geteuid(),
              (attributes[.referenceCount] as? NSNumber)?.intValue == 1,
              let permissions = (attributes[.posixPermissions] as? NSNumber)?.intValue,
              permissions & 0o077 == 0,
              let inode = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value,
              let modified = attributes[.modificationDate] as? Date
        else { throw signInFileUnsafe }
        return AgyFileSignIn(modifiedAt: modified, stamp: "\(inode):\(modified.timeIntervalSince1970)")
    }

    private static func validateSignInDirectory(_ descriptor: Int32) throws {
        let attributes = try attributes(of: descriptor)
        guard attributes[.type] as? FileAttributeType == .typeDirectory,
              (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == geteuid(),
              let permissions = (attributes[.posixPermissions] as? NSNumber)?.intValue,
              permissions & 0o022 == 0
        else { throw signInFileUnsafe }
    }

    /// An open descriptor's attributes through Foundation: the release audit rejects direct
    /// `stat`-family imports in the app outside Sparkle. `/dev/fd/<n>` reports the device node's
    /// mode (0444), not the item's, so the item is read at the path the descriptor resolves to,
    /// which must still be the same inode; Foundation does not follow a symlink there.
    private static func attributes(of descriptor: Int32) throws -> [FileAttributeKey: Any] {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(descriptor, F_GETPATH, &buffer) != -1 else { throw signInFileUnsafe }
        let path = String(cString: buffer)
        let opened: [FileAttributeKey: Any]
        let attributes: [FileAttributeKey: Any]
        do {
            opened = try FileManager.default.attributesOfItem(atPath: "/dev/fd/\(descriptor)")
            attributes = try FileManager.default.attributesOfItem(atPath: path)
        } catch {
            throw signInFileUnsafe
        }
        guard let inode = (opened[.systemFileNumber] as? NSNumber)?.uint64Value,
              (attributes[.systemFileNumber] as? NSNumber)?.uint64Value == inode
        else { throw signInFileUnsafe }
        return attributes
    }

    private func runAgy(_ executable: URL, account: Account) async throws -> BoundedRun {
        // mkdtemp creates a new owner-only (0700) directory atomically and fails rather than reuse a path.
        var template = Array(
            workingDirectoryParent.appendingPathComponent("TokenTank-Agy-XXXXXXXX").path.utf8CString
        )
        guard let created = mkdtemp(&template) else {
            throw CollectionError(kind: .sourceUnavailable, diagnosticCode: "antigravity.agy.workspace-unavailable")
        }
        let directory = URL(fileURLWithPath: String(cString: created), isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let process = Process()
        process.executableURL = executable
        process.arguments = Self.arguments
        process.currentDirectoryURL = directory
        process.environment = Self.environment(
            homeDirectory: account.homeDirectory,
            workingDirectory: directory,
            fileTokenStorage: account.sourceID != AntigravityAccount.defaultSourceID
        )
        return try await Self.runBounded(process, timeout: timeout, diagnosticPrefix: "antigravity.agy")
    }

    private static func keychainError(_ code: String) -> CollectionError {
        CollectionError(kind: .keychainUnavailable, diagnosticCode: code, recoveryAction: .retry)
    }

    private static let screenLocked = keychainError("antigravity.agy.screen-locked")

    private static let signInMissing = CollectionError(
        kind: .externalSessionMissing,
        diagnosticCode: "antigravity.agy.sign-in-missing",
        recoveryAction: .signInSourceApp
    )

    private static let signInFileUnsafe = CollectionError(
        kind: .unsafePath,
        diagnosticCode: "antigravity.agy.sign-in-file.unsafe"
    )

    private static let signInRequired = CollectionError(
        kind: .authenticationRejected,
        diagnosticCode: "antigravity.agy.sign-in-required",
        recoveryAction: .signInSourceApp
    )
}

/// One finished child: stdout and stderr as far as they were read (each within 4 MiB), and why the
/// run did not end cleanly at EOF before the deadline (read failure, timeout, size cap), if it did not.
struct BoundedRun: Sendable {
    let stdout: Data
    let stderr: Data
    let status: Int32
    let failure: CollectionError?
}

extension AgyCLIUsageReader {
    /// Runs `process` with closed stdin, draining stdout and stderr concurrently under one deadline,
    /// then terminates it (also on cancellation) before returning.
    static func runBounded(_ process: Process, timeout: Duration, diagnosticPrefix: String) async throws -> BoundedRun {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        let output = Pipe()
        let errors = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = errors
        let termination = ProcessTermination()
        process.terminationHandler = { _ in
            Task { await termination.didExit() }
        }
        try Task.checkCancellation()
        do {
            try process.run()
        } catch {
            throw CollectionError(kind: .sourceUnavailable, diagnosticCode: "\(diagnosticPrefix).launch-failed")
        }

        func reader(_ pipe: Pipe) -> Task<BoundedOutput, Error> {
            let descriptor = pipe.fileHandleForReading.fileDescriptor
            return Task.detached(priority: .utility) {
                try readBoundedProcessOutputPrefix(
                    fileDescriptor: descriptor,
                    deadline: deadline,
                    diagnosticPrefix: diagnosticPrefix
                )
            }
        }
        let stdoutReader = reader(output)
        let stderrReader = reader(errors)
        /// The bytes and the failure (if any) of one reader, or nil when it was cancelled.
        func collect(_ task: Task<BoundedOutput, Error>) async -> (data: Data, failure: CollectionError?)? {
            do {
                let read = try await task.value
                return (read.data, read.cutShort)
            } catch let error as CollectionError {
                return (Data(), error)
            } catch {
                return nil
            }
        }
        let results = await withTaskCancellationHandler {
            let stdout = await collect(stdoutReader)
            // A stdout failure (size cap, deadline) ends the run; stopping the child closes stderr too.
            if stdout?.failure != nil { await termination.stop(process) }
            return (stdout, await collect(stderrReader))
        } onCancel: {
            stdoutReader.cancel()
            stderrReader.cancel()
        }
        await termination.stop(process)
        output.fileHandleForReading.closeFile()
        errors.fileHandleForReading.closeFile()
        guard let stdout = results.0, let stderr = results.1 else { throw CancellationError() }
        return BoundedRun(
            stdout: stdout.data,
            stderr: stderr.data,
            status: process.terminationReason == .exit ? process.terminationStatus : -1,
            failure: stdout.failure ?? stderr.failure
        )
    }
}
