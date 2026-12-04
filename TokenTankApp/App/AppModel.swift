import Combine
import Foundation
import TokenTankCore
import TokenTankDomain
import TokenTankProviders
import AppKit
import ServiceManagement

struct CredentialField: Identifiable, Sendable {
    let providerID: ProviderID
    let name: String
    let labelKey: String

    var id: String { "\(providerID.rawValue).\(name)" }
    var credentialID: CredentialID { CredentialID(providerID: providerID, name: name) }
}

struct CredentialGroup: Identifiable, Sendable {
    let providerID: ProviderID
    let fields: [CredentialField]

    var id: ProviderID { providerID }
}

enum AppLanguage: String, CaseIterable, Identifiable {
    case english = "en"
    case korean = "ko"

    var id: String { rawValue }
    var title: String { self == .english ? "English" : "한국어" }
    var locale: Locale { Locale(identifier: rawValue) }

    var appName: String {
        let bundle = Bundle.main.url(forResource: rawValue, withExtension: "lproj")
            .flatMap(Bundle.init(url:)) ?? Bundle.main
        return bundle.localizedString(forKey: "detail.title", value: nil, table: nil)
    }

    static func preferred(_ languages: [String]) -> AppLanguage {
        languages.first?.split(whereSeparator: { $0 == "-" || $0 == "_" }).first == "ko"
            ? .korean : .english
    }
}

/// The app bundle's localization for the language chosen in Settings, not the system one.
/// `String(localized:bundle:locale:)` would still pick the system language here.
func appLanguageStrings(for locale: Locale) -> Bundle {
    let bundle = Bundle(for: AppModel.self)
    let language = locale.language.languageCode?.identifier ?? "en"
    return bundle.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)) ?? bundle
}

struct CodexAccountMenuValue: Equatable, Identifiable, Sendable {
    let sourceID: String
    let value: String
    let isStale: Bool
    var isResetImminent = false

    var id: String { sourceID }
}
/// One account row in settings; a disabled account is skipped by collection and display.
struct AccountToggle: Equatable, Identifiable, Sendable {
    let sourceID: String
    let label: String
    let isEnabled: Bool
    /// False for the last enabled account: the provider toggle turns a provider off.
    let canToggle: Bool
    /// True for a `~/.codex-<name>`, `~/.claude-<name>` or `~/.agy-<name>` account that is not the
    /// last enabled one.
    var canRemove = false
    /// The home-directory folder of a removable account, e.g. ".codex-work".
    var directoryName: String?

    var id: String { sourceID }
}

/// A sign-in folder Token Jar can add or remove: `~/.codex-<name>`, `~/.claude-<name>`, or
/// `~/.agy-<name>` (agy's `HOME`). The default sign-ins and `CODEX_HOME`/`CLAUDE_CONFIG_DIR`
/// locations are not managed.
struct AccountDirectory: Equatable, Sendable {
    static let providers: [ProviderID] = [.codex, .claude, .antigravity]

    let providerID: ProviderID
    let name: String
    let sourceID: String

    /// `nil` unless the provider supports added accounts and the lowercased name uses only
    /// `a-z 0-9 - _` within the provider's length limit.
    init?(providerID: ProviderID, name rawName: String) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !name.isEmpty else { return nil }
        let sourceID: String?
        switch providerID {
        case .codex:
            sourceID = CodexAccountSource.homeDirectory(named: ".codex-\(name)")?.id
        case .claude:
            sourceID = ClaudeAccount.homeDirectorySourceID(named: ".claude-\(name)")
        case .antigravity:
            sourceID = AntigravityAccount.homeDirectorySourceID(named: "\(AntigravityAccount.homeDirectoryPrefix)\(name)")
        case .grok, .cursor, .doubao:
            sourceID = nil
        }
        guard let sourceID else { return nil }
        self.providerID = providerID
        self.name = name
        self.sourceID = sourceID
    }

    /// The managed folder behind a collected account, or `nil` for default and other locations.
    init?(providerID: ProviderID, sourceID: String) {
        let name: String
        switch providerID {
        case .codex where sourceID == CodexAccountSource.secondary.id:
            name = "secondary"
        case .codex where sourceID.hasPrefix("codex.home."):
            name = String(sourceID.dropFirst("codex.home.".count))
        case .claude where sourceID.hasPrefix("\(ClaudeAccount.defaultSourceID).claude-"):
            name = String(sourceID.dropFirst("\(ClaudeAccount.defaultSourceID).claude-".count))
        case .antigravity where sourceID.hasPrefix("antigravity.home."):
            name = String(sourceID.dropFirst("antigravity.home.".count))
        default:
            return nil
        }
        guard let directory = AccountDirectory(providerID: providerID, name: name),
              directory.sourceID == sourceID
        else { return nil }
        self = directory
    }

    /// The folder name under the home directory, e.g. ".codex-work".
    var directoryName: String {
        switch providerID {
        case .codex: ".codex-\(name)"
        case .antigravity: "\(AntigravityAccount.homeDirectoryPrefix)\(name)"
        default: ".claude-\(name)"
        }
    }
}

enum AccountFolderState: Equatable, Sendable {
    case missing
    case empty
    case signedIn
    /// Holds other files but no sign-in, so another tool may own it.
    case inUse
}

enum AddAccountResult: Equatable, Sendable {
    /// A removed account whose sign-in is still there was listed again.
    case restored
    /// The official CLI sign-in was opened in Terminal; the account appears once it finishes.
    case signInStarted
    case invalidName
    case alreadyAdded
    case folderInUse
    case signInFailed
}

/// Creates sign-ins with the official CLIs; Token Jar itself never writes credentials.
protocol AccountSignInServicing: Sendable {
    func folderState(of directory: AccountDirectory) -> AccountFolderState
    func startSignIn(_ directory: AccountDirectory, locale: Locale) async throws
    /// `true` once the folder holds a sign-in written at or after `since`, so signing an
    /// already signed-in folder in again waits for the new sign-in; `false` on cancellation
    /// or after giving up.
    func waitForSignIn(_ directory: AccountDirectory, since: Date) async -> Bool
}

/// Runs `codex login`, `claude auth login`, or agy with the folder as `HOME` in a new Terminal window.
struct TerminalAccountSignInService: AccountSignInServicing {
    private static let pollInterval: Duration = .seconds(2)
    private static let signInTimeout: TimeInterval = 15 * 60
    private static let configMaximumBytes = 16 * 1024 * 1024

    let homeDirectory: URL

    init(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.homeDirectory = homeDirectory
    }

    /// The exact path the account discovery hashes for Claude's Keychain item name.
    func path(of directory: AccountDirectory) -> String {
        "\(homeDirectory.standardizedFileURL.path)/\(directory.directoryName)"
    }

    func folderState(of directory: AccountDirectory) -> AccountFolderState {
        let path = path(of: directory)
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: path, isDirectory: &isDirectory) else { return .missing }
        guard isDirectory.boolValue, (try? fileManager.destinationOfSymbolicLink(atPath: path)) == nil else {
            return .inUse
        }
        if isSignedIn(directory) { return .signedIn }
        return ((try? fileManager.contentsOfDirectory(atPath: path)) ?? [""]).isEmpty ? .empty : .inUse
    }

    func startSignIn(_ directory: AccountDirectory, locale: Locale) async throws {
        let script = signInScript(for: directory, locale: locale)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("TokenJar-SignIn-\(UUID().uuidString).command")
        try Data(script.utf8).write(to: url, options: .withoutOverwriting)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        guard let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else {
            try? FileManager.default.removeItem(at: url)
            throw CocoaError(.fileNoSuchFile)
        }
        do {
            _ = try await NSWorkspace.shared.open(
                [url],
                withApplicationAt: terminal,
                configuration: NSWorkspace.OpenConfiguration()
            )
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    func waitForSignIn(_ directory: AccountDirectory, since: Date) async -> Bool {
        let deadline = Date().addingTimeInterval(Self.signInTimeout)
        while Date() < deadline {
            do {
                try await Task.sleep(for: Self.pollInterval)
            } catch {
                return false
            }
            if isSignedIn(directory), let written = signInWrittenAt(directory), written >= since {
                return true
            }
        }
        return false
    }

    /// Codex: `auth.json` from the file credential store. Claude: `.credentials.json`, or an
    /// `oauthAccount` record in `.claude.json`; that file alone appears before sign-in finishes.
    /// Antigravity: agy's sign-in file, checked by its attributes only without following symlinks.
    private func isSignedIn(_ directory: AccountDirectory) -> Bool {
        let path = path(of: directory)
        switch directory.providerID {
        case .antigravity:
            return agySignIn(directory) != nil
        case .codex:
            return FileManager.default.fileExists(atPath: "\(path)/auth.json")
        case .claude:
            if FileManager.default.fileExists(atPath: "\(path)/.credentials.json") { return true }
            let configURL = URL(fileURLWithPath: "\(path)/.claude.json")
            guard
                let size = (try? configURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
                size <= Self.configMaximumBytes,
                let data = try? Data(contentsOf: configURL),
                let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { return false }
            return root["oauthAccount"] is [String: Any]
        case .grok, .cursor, .doubao:
            return false
        }
    }

    /// When the newest sign-in file of the folder was last written.
    private func signInWrittenAt(_ directory: AccountDirectory) -> Date? {
        if directory.providerID == .antigravity { return agySignIn(directory)?.modifiedAt }
        let path = path(of: directory)
        let names = switch directory.providerID {
        case .codex: ["auth.json"]
        default: [".credentials.json", ".claude.json"]
        }
        return names.compactMap {
            try? URL(fileURLWithPath: "\(path)/\($0)").resourceValues(forKeys: [.contentModificationDateKey])
                .contentModificationDate
        }.max()
    }

    private func agySignIn(_ directory: AccountDirectory) -> AgyFileSignIn? {
        try? AgyCLIUsageReader.fileSignIn(homeDirectory: homeDirectory, folderName: directory.directoryName)
    }

    private func signInScript(for directory: AccountDirectory, locale: Locale) -> String {
        let path = Self.shellQuoted(path(of: directory))
        let variable: String
        let command: String
        switch directory.providerID {
        case .codex:
            variable = "CODEX_HOME"
            command = "\(executable(CodexAppServerUsageReader.defaultExecutableCandidates, fallback: "codex")) "
                + "login -c 'cli_auth_credentials_store=\"file\"'"
        case .antigravity:
            // agy keeps a sign-in made under another HOME in a file in that folder. It stays open
            // as a chat after the browser sign-in, so the result is the sign-in file, not its exit.
            variable = "HOME"
            command = executable(AgyCLIUsageReader.defaultExecutableCandidates(homeDirectory: homeDirectory), fallback: "agy")
        default:
            variable = "CLAUDE_CONFIG_DIR"
            command = "\(executable(ClaudeCLIAuthRefresher.defaultExecutableCandidates(homeDirectory: homeDirectory), fallback: "claude")) "
                + "auth login"
        }
        let strings = appLanguageStrings(for: locale)
        let title = Self.shellQuoted(String(
            format: strings.localizedString(forKey: "settings.account.add.terminal_title", value: nil, table: nil),
            directory.providerID.displayName,
            "~/\(directory.directoryName)"
        ))
        let done = Self.shellQuoted(strings.localizedString(forKey: "settings.account.add.terminal_done", value: nil, table: nil))
        let failed = Self.shellQuoted(strings.localizedString(forKey: "settings.account.add.terminal_failed", value: nil, table: nil))
        if directory.providerID == .antigravity {
            let hint = Self.shellQuoted(strings.localizedString(forKey: "settings.account.add.terminal_agy_hint", value: nil, table: nil))
            let signInFile = (AgyCLIUsageReader.signInFileDirectories + [AgyCLIUsageReader.signInFileName]).joined(separator: "/")
            return """
            #!/bin/zsh
            rm -f -- "$0"
            echo \(title)
            echo \(hint)
            echo
            export \(variable)=\(path)
            export \(AgyCLIUsageReader.fileTokenStorageVariable)=1
            mkdir -p -m 700 -- "$\(variable)" || exit 1
            \(command)
            if [ -f "$\(variable)/\(signInFile)" ]; then
              echo; echo \(done)
            else
              echo; echo \(failed)
            fi

            """
        }
        return """
        #!/bin/zsh
        rm -f -- "$0"
        echo \(title)
        echo
        export \(variable)=\(path)
        mkdir -p -m 700 -- "$\(variable)" || exit 1
        if \(command); then
          echo; echo \(done)
        else
          echo; echo \(failed)
        fi

        """
    }

    private func executable(_ candidates: [URL], fallback: String) -> String {
        candidates
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
            .map { Self.shellQuoted($0.path) } ?? fallback
    }

    static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
enum LaunchAtLoginStatus: Equatable, Sendable {
    case enabled
    case notRegistered
    case requiresApproval
    case notFound

    var isRegistered: Bool {
        switch self {
        case .enabled, .requiresApproval:
            return true
        case .notRegistered, .notFound:
            return false
        }
    }
}

@MainActor
protocol LaunchAtLoginServicing: AnyObject {
    var status: LaunchAtLoginStatus { get }

    func register() throws
    func unregister() throws
    func openSystemSettings()
}

@MainActor
final class SMAppLaunchAtLoginService: LaunchAtLoginServicing {
    private let service = SMAppService.mainApp

    var status: LaunchAtLoginStatus {
        switch service.status {
        case .enabled:
            return .enabled
        case .notRegistered:
            return .notRegistered
        case .requiresApproval:
            return .requiresApproval
        case .notFound:
            return .notFound
        @unknown default:
            return .notFound
        }
    }

    func register() throws {
        try service.register()
    }

    func unregister() throws {
        try service.unregister()
    }

    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}

@MainActor
private final class DisabledLaunchAtLoginService: LaunchAtLoginServicing {
    private(set) var status: LaunchAtLoginStatus

    init(status: LaunchAtLoginStatus = .notRegistered) {
        self.status = status
    }

    func register() throws {
        status = .enabled
    }

    func unregister() throws {
        status = .notRegistered
    }

    func openSystemSettings() {}
}

@MainActor
enum CodexAccountPresentation {
    static func accounts(for state: CollectionState, order: [String] = []) -> [ProviderAccountSnapshot] {
        let accounts = ordered(state.snapshot?.accounts ?? [], order: order)
        let failure: CollectionError
        let failedAt: Date?
        switch state {
        case let .stale(_, error, date):
            failure = error
            failedAt = date
        case let .authenticationActionRequired(_, error):
            failure = error
            failedAt = nil
        default:
            return accounts
        }
        return accounts.map { account in
            ProviderAccountSnapshot(
                sourceID: account.sourceID,
                quotas: account.quotas,
                refreshedAt: account.refreshedAt,
                accountEmail: account.accountEmail,
                plan: account.plan,
                failure: failure,
                failedAt: failedAt
            )
        }
    }

    /// Accounts the user arranged (`order`) first in that order, then the rest: the default
    /// sign-in, the historical secondary Codex home, then others by source ID.
    static func ordered(_ accounts: [ProviderAccountSnapshot], order: [String] = []) -> [ProviderAccountSnapshot] {
        let positions = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return accounts.sorted { lhs, rhs in
            let lhsKey = (positions[lhs.sourceID] ?? Int.max, rank(for: lhs.sourceID))
            let rhsKey = (positions[rhs.sourceID] ?? Int.max, rank(for: rhs.sourceID))
            if lhsKey == rhsKey {
                return lhs.sourceID < rhs.sourceID
            }
            return lhsKey < rhsKey
        }
    }

    /// Accounts shown as separate cards: every Codex account, and other providers only when
    /// more than one sign-in was found (a single sign-in keeps the provider-level layout).
    static func cardAccounts(
        providerID: ProviderID,
        state: CollectionState,
        order: [String] = []
    ) -> [ProviderAccountSnapshot] {
        let count = state.snapshot?.accounts.count ?? 0
        guard providerID == .codex ? count > 0 : count > 1 else { return [] }
        return accounts(for: state, order: order)
    }

    static func identity(for account: ProviderAccountSnapshot, locale: Locale) -> String {
        let email = account.accountEmail ?? fallbackLabel(for: account.sourceID, locale: locale)
        return [email, account.plan].compactMap { $0 }.joined(separator: " · ")
    }

    static func localized(_ key: String, locale: Locale) -> String {
        appLanguageStrings(for: locale).localizedString(forKey: key, value: nil, table: nil)
    }

    private static func fallbackLabel(for sourceID: String, locale: Locale) -> String {
        if isDefaultSource(sourceID) { return localized("codex.account.default", locale: locale) }
        if sourceID == CodexAccountSource.secondary.id { return localized("codex.account.secondary", locale: locale) }
        return sourceID.split(separator: ".").last.map(String.init) ?? sourceID
    }

    private static func isDefaultSource(_ sourceID: String) -> Bool {
        sourceID == CodexAccountSource.primary.id
            || sourceID == ClaudeAccount.defaultSourceID
            || sourceID == AntigravityAccount.defaultSourceID
    }

    private static func rank(for sourceID: String) -> Int {
        if isDefaultSource(sourceID) { return 0 }
        if sourceID == CodexAccountSource.secondary.id { return 1 }
        return 2
    }
}

@MainActor
final class AppModel: ObservableObject {
    /// Collected states without disabled accounts; `rawStates` keeps what was collected.
    @Published private(set) var states: [ProviderID: CollectionState]
    private var rawStates: [ProviderID: CollectionState]
    private var collectionFilterUpdate: Task<Void, Never>?
    @Published private(set) var preferences = UserPreferences()
    @Published var language: AppLanguage {
        didSet { languageDefaults.set(language.rawValue, forKey: "appLanguage") }
    }
    var locale: Locale { language.locale }
    private let languageDefaults: UserDefaults
    @Published private(set) var isRefreshing = false
    @Published private(set) var credentialErrorCodes: [ProviderID: String] = [:]
    @Published private(set) var canCheckForUpdates = false
    @Published private(set) var updaterError = false
    @Published private(set) var launchAtLoginStatus: LaunchAtLoginStatus
    @Published private(set) var launchAtLoginError: Error?
    @Published private var automaticUpdateChecksEnabled: Bool
    var automaticallyChecksForUpdates: Bool {
        get { automaticUpdateChecksEnabled }
        set {
            guard !isStopping, automaticUpdateChecksEnabled != newValue else { return }
            updater?.automaticallyChecksForUpdates = newValue
            automaticUpdateChecksEnabled = updater?.automaticallyChecksForUpdates ?? newValue
        }
    }
    @Published private var credentialDrafts: [String: String] = [:]

    let credentialGroups: [CredentialGroup] = []

    private let sourceDescriptors: [ProviderID: ProviderSourceDescriptor]
    private let credentialStore: any AppCredentialStore
    private let preferencesStore: any PreferencesStore
    private let coordinator: RefreshCoordinator
    private let diagnostics: any DiagnosticsSink
    private struct CredentialOperation {
        let id: UUID
        let task: Task<Void, Never>
    }
    private var started = false
    private var streamTask: Task<Void, Never>?
    private var preferenceSaveTask: Task<Void, Never>?
    private var credentialOperations: [ProviderID: CredentialOperation] = [:]
    private var refreshOperations: [UUID: Task<Void, Never>] = [:]
    private var isStopping = false
    private var lastLoggedStateCodes: [ProviderID: String] = [:]
    private let updater: (any AppUpdating)?
    private var updaterStartAttempted = false
    private let launchAtLoginService: any LaunchAtLoginServicing
    private var applicationActivationObserver: AnyCancellable?
    private let accountSignInService: any AccountSignInServicing
    /// Folders whose official CLI sign-in is open in Terminal, oldest first.
    @Published private(set) var pendingSignIns: [AccountDirectory] = []
    /// Folders whose finished sign-in is not listed because it is the same account as one
    /// already shown; discovery lists each account once.
    @Published private(set) var duplicateSignIns: [AccountDirectory] = []
    private var signInWatches: [String: Task<Void, Never>] = [:]

    init(
        adapters suppliedAdapters: [any ProviderAdapter]? = nil,
        credentialStore suppliedCredentialStore: (any AppCredentialStore)? = nil,
        preferencesStore suppliedPreferencesStore: (any PreferencesStore)? = nil,
        context suppliedContext: CollectionContext? = nil,
        languageDefaults: UserDefaults = .standard,
        updater suppliedUpdater: (any AppUpdating)? = nil,
        launchAtLoginService suppliedLaunchAtLoginService: (any LaunchAtLoginServicing)? = nil,
        accountSignInService: any AccountSignInServicing = TerminalAccountSignInService()
    ) {
        self.languageDefaults = languageDefaults
        self.accountSignInService = accountSignInService
        let resolvedLaunchAtLoginService: any LaunchAtLoginServicing = {
            if let suppliedLaunchAtLoginService { return suppliedLaunchAtLoginService }
            #if UITEST
            let initialStatus: LaunchAtLoginStatus =
                ProcessInfo.processInfo.environment["TOKENTANK_UI_LOGIN_ITEM_STATUS"] == "notFound"
                    ? .notFound
                    : .notRegistered
            return DisabledLaunchAtLoginService(status: initialStatus)
            #else
            guard
                suppliedContext == nil,
                NSClassFromString("XCTestCase") == nil,
                ProcessInfo.processInfo.environment["TOKENTANK_DISABLE_AUTOSTART"] != "1"
            else {
                return DisabledLaunchAtLoginService()
            }
            return SMAppLaunchAtLoginService()
            #endif
        }()
        self.launchAtLoginService = resolvedLaunchAtLoginService
        self._launchAtLoginStatus = Published(initialValue: resolvedLaunchAtLoginService.status)
        self._launchAtLoginError = Published(initialValue: nil)
        let resolvedUpdater: (any AppUpdating)? = {
            if let suppliedUpdater { return suppliedUpdater }
            #if UITEST
            return nil
            #else
            guard
                suppliedContext == nil,
                NSClassFromString("XCTestCase") == nil,
                ProcessInfo.processInfo.environment["TOKENTANK_DISABLE_AUTOSTART"] != "1"
            else { return nil }
            return AppUpdater()
            #endif
        }()
        self.updater = resolvedUpdater
        self._canCheckForUpdates = Published(initialValue: resolvedUpdater?.canCheckForUpdates ?? false)
        self._updaterError = Published(initialValue: false)
        self._automaticUpdateChecksEnabled = Published(
            initialValue: resolvedUpdater?.automaticallyChecksForUpdates ?? true
        )
        self.language = languageDefaults.string(forKey: "appLanguage").flatMap(AppLanguage.init(rawValue:))
            ?? AppLanguage.preferred(Locale.preferredLanguages)
        let defaultAdapters = TokenTankProviderRegistry.defaultAdapters()
        let adapterList = suppliedAdapters ?? defaultAdapters
        self.sourceDescriptors = Dictionary(
            uniqueKeysWithValues: defaultAdapters.map { ($0.id, $0.sourceDescriptor) }
        )
        let initialStates = Dictionary(
            uniqueKeysWithValues: ProviderID.allCases.map { ($0, CollectionState.neverLoaded) }
        )
        self.states = initialStates
        self.rawStates = initialStates

        if let suppliedContext {
            self.credentialStore = suppliedCredentialStore ?? suppliedContext.credentials
            self.preferencesStore = suppliedPreferencesStore ?? UserDefaultsPreferencesStore()
            self.diagnostics = suppliedContext.diagnostics
            self.coordinator = RefreshCoordinator(adapters: adapterList, context: suppliedContext)
        } else {
            let credentials = suppliedCredentialStore ?? KeychainCredentialStore()
            let diagnostics: any DiagnosticsSink = UnifiedDiagnostics()
            let filesystemPolicy = FilesystemAccessPolicy()
            let network = URLSessionNetworkClient()
            let clock = SystemClock()
            let context = CollectionContext(
                network: network,
                credentials: credentials,
                externalSessions: filesystemPolicy,
                sqlite: SQLiteExternalSessionReader(policy: filesystemPolicy),
                codexAccount: CodexAppServerUsageReader(),
                doubaoPlan: ArkCLIPlanUsageReader(),
                grokSession: GrokOAuthSessionProvider(clock: clock),
                claudeSession: ClaudeCodeSessionProvider(clock: clock),
                antigravityUsage: AgyCLIUsageReader(),
                clock: clock,
                diagnostics: diagnostics
            )
            self.credentialStore = credentials
            self.preferencesStore = suppliedPreferencesStore ?? UserDefaultsPreferencesStore()
            self.coordinator = RefreshCoordinator(
                adapters: adapterList,
                context: context,
                activity: SystemActivityMonitor()
            )
            self.diagnostics = diagnostics
        }
        resolvedUpdater?.onCanCheckForUpdatesChanged = { [weak self] canCheckForUpdates in
            guard let self, !self.isStopping, !self.updaterError else { return }
            self.canCheckForUpdates = canCheckForUpdates
        }
        applicationActivationObserver = NotificationCenter.default
            .publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshLaunchAtLoginStatus()
                }
            }
    }

    deinit {
        streamTask?.cancel()
        preferenceSaveTask?.cancel()
        for operation in credentialOperations.values { operation.task.cancel() }
        for task in refreshOperations.values { task.cancel() }
        for task in signInWatches.values { task.cancel() }
    }

    func ensureStarted() {
        guard !started, !isStopping else { return }
        started = true
        if !updaterStartAttempted, let updater {
            updaterStartAttempted = true
            do {
                try updater.start()
                canCheckForUpdates = updater.canCheckForUpdates
            } catch {
                updaterError = true
                canCheckForUpdates = false
            }
        }
        let coordinator = coordinator
        let preferencesStore = preferencesStore
        let diagnostics = diagnostics
        streamTask = Task { [weak self, coordinator, preferencesStore, diagnostics] in
            await diagnostics.record(
                DiagnosticEvent(level: .info, category: "lifecycle", code: "lifecycle.started")
            )
            let preferredLanguage = Locale.preferredLanguages.first?
                .split(whereSeparator: { $0 == "-" || $0 == "_" })
                .first?
                .lowercased() ?? "en"
            let localizationCode = ["en", "ko"].contains(preferredLanguage)
                ? "localization.supported"
                : "localization.english-fallback"
            await diagnostics.record(
                DiagnosticEvent(level: .info, category: "localization", code: localizationCode)
            )
            let loadedPreferences = await preferencesStore.load()
            if Task.isCancelled { return }
            self?.preferences = loadedPreferences
            await coordinator.setDisabledAccountSourceIDs(loadedPreferences.excludedAccountSourceIDs)
            await coordinator.setDisabledProviders(loadedPreferences.hiddenProviderIDs)
            let stream = await coordinator.stateStream()
            await coordinator.start()
            for await nextStates in stream {
                if Task.isCancelled { break }
                await self?.apply(states: nextStates)
            }
            await coordinator.stop()
        }
    }

    func stop() async {
        guard !isStopping else { return }
        isStopping = true
        let runningStreamTask = streamTask
        streamTask = nil
        runningStreamTask?.cancel()

        let pendingPreferenceTask = preferenceSaveTask
        preferenceSaveTask = nil
        pendingPreferenceTask?.cancel()
        let pendingRefreshOperations = Array(refreshOperations.values)
        refreshOperations.removeAll(keepingCapacity: false)
        for operation in pendingRefreshOperations {
            operation.cancel()
        }

        let pendingCredentialOperations = Array(credentialOperations.values)
        credentialOperations.removeAll(keepingCapacity: false)
        for operation in pendingCredentialOperations {
            operation.task.cancel()
        }
        let pendingSignInWatches = Array(signInWatches.values)
        signInWatches.removeAll(keepingCapacity: false)
        pendingSignIns.removeAll(keepingCapacity: false)
        duplicateSignIns.removeAll(keepingCapacity: false)
        for watch in pendingSignInWatches {
            watch.cancel()
        }

        await runningStreamTask?.value
        await pendingPreferenceTask?.value
        for operation in pendingRefreshOperations {
            await operation.value
        }
        for operation in pendingCredentialOperations {
            await operation.task.value
        }
        for watch in pendingSignInWatches {
            await watch.value
        }

        if started {
            do {
                try await preferencesStore.save(preferences)
            } catch {
                await recordPreferenceSaveFailure()
            }
        }
        credentialDrafts.removeAll(keepingCapacity: false)
        credentialErrorCodes.removeAll(keepingCapacity: false)
        await coordinator.clearProcessLifetimeSnapshots()
        states = Dictionary(uniqueKeysWithValues: ProviderID.allCases.map { ($0, .neverLoaded) })
        rawStates = states
        isRefreshing = false
        lastLoggedStateCodes.removeAll(keepingCapacity: false)
        canCheckForUpdates = false
        if started {
            await diagnostics.record(
                DiagnosticEvent(level: .info, category: "lifecycle", code: "lifecycle.stopped")
            )
        }
        started = false
    }

    func refreshAll() {
        guard !isStopping else { return }
        ensureStarted()
        guard started else { return }
        startRefresh()
    }

    func refresh(_ providerID: ProviderID) {
        guard !isStopping else { return }
        ensureStarted()
        guard started else { return }
        startRefresh(providerID: providerID)
    }

    /// The usage window or menu-bar panel became visible.
    func usageSurfaceDidOpen() {
        guard !isStopping, started else { return }
        let operationID = UUID()
        let coordinator = coordinator
        refreshOperations[operationID] = Task { [weak self, coordinator] in
            await coordinator.refreshStaleProviders()
            self?.finishRefreshOperation(operationID)
        }
    }

    func checkForUpdates() {
        guard
            started,
            !isStopping,
            canCheckForUpdates,
            let updater,
            updater.canCheckForUpdates
        else { return }
        updater.checkForUpdates()
    }
    var isLaunchAtLoginEnabled: Bool {
        launchAtLoginStatus.isRegistered
    }

    func refreshLaunchAtLoginStatus() {
        guard !isStopping else { return }
        launchAtLoginStatus = launchAtLoginService.status
        launchAtLoginError = nil
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        guard !isStopping else { return }
        refreshLaunchAtLoginStatus()
        guard launchAtLoginStatus.isRegistered != enabled else { return }

        do {
            if enabled {
                try launchAtLoginService.register()
            } else {
                try launchAtLoginService.unregister()
            }
        } catch {
            launchAtLoginError = error
            launchAtLoginStatus = launchAtLoginService.status
            return
        }
        refreshLaunchAtLoginStatus()
    }

    func openLaunchAtLoginSettings() {
        guard !isStopping else { return }
        launchAtLoginService.openSystemSettings()
    }

    func menuValue(for preference: ProviderPreference) -> String {
        if let first = accounts(for: preference.providerID).first,
           let quota = menuQuota(for: first, preference: preference),
           let remaining = QuotaDisplayFormatter.remainingPercentage(quota.percentage) {
            return "\(Self.roundedPercent(remaining))%"
        }
        guard
            let quota = menuQuota(for: preference),
            let remaining = QuotaDisplayFormatter.remainingPercentage(quota.percentage)
        else { return "—" }
        return "\(Self.roundedPercent(remaining))%"
    }

    func menuQuota(for preference: ProviderPreference) -> RawQuotaItem? {
        if let first = accounts(for: preference.providerID).first {
            return menuQuota(for: first, preference: preference)
        }
        let quotas = states[preference.providerID]?.snapshot?.quotas ?? []
        return menuQuota(in: quotas, preference: preference)
    }

    private func menuQuota(
        for account: ProviderAccountSnapshot,
        preference: ProviderPreference
    ) -> RawQuotaItem? {
        menuQuota(in: account.quotas, preference: preference)
    }

    private func menuQuota(
        in quotas: [RawQuotaItem],
        preference: ProviderPreference
    ) -> RawQuotaItem? {
        if preference.providerID == .codex {
            return QuotaDisplayFormatter.defaultCodexQuota(quotas)
        }
        if let selectedID = preference.representativeQuotaID {
            return quotas.first(where: { $0.id == selectedID })
        }
        let displayed = QuotaDisplayFormatter.displayedQuotas(quotas, providerID: preference.providerID)
        if preference.providerID == .claude {
            // Accounts differ in whether they have a five-hour limit; weekly keeps every account comparable.
            return displayed.first { $0.originalName == "weekly_all" || $0.originalName == "seven_day" }
                ?? displayed.first
        }
        return displayed.first
    }

    /// Per-account cards of a provider, in display order; empty for a single-sign-in provider.
    func accounts(for providerID: ProviderID) -> [ProviderAccountSnapshot] {
        CodexAccountPresentation.cardAccounts(
            providerID: providerID,
            state: states[providerID] ?? .neverLoaded,
            order: preferences.accountOrder
        )
    }

    func codexAccounts() -> [ProviderAccountSnapshot] {
        accounts(for: .codex)
    }

    func codexMenuValues(
        for preference: ProviderPreference,
        now: Date = Date()
    ) -> [CodexAccountMenuValue] {
        guard preference.providerID == .codex else { return [] }
        return accountMenuValues(for: preference, now: now)
    }

    /// One menu value per account, each using the provider's representative-quota choice.
    func accountMenuValues(
        for preference: ProviderPreference,
        now: Date = Date()
    ) -> [CodexAccountMenuValue] {
        accounts(for: preference.providerID).map { account in
            let quota = menuQuota(for: account, preference: preference)
            let value = quota.flatMap {
                QuotaDisplayFormatter.remainingPercentage($0.percentage).map {
                    "\(Self.roundedPercent($0))%"
                }
            } ?? "—"
            return CodexAccountMenuValue(
                sourceID: account.sourceID,
                value: value,
                isStale: account.isStale,
                isResetImminent: quota.map { QuotaDisplayFormatter.isResetImminent($0, now: now) } ?? false
            )
        }
    }

    func isMenuResetImminent(for preference: ProviderPreference, now: Date = Date()) -> Bool {
        guard let quota = menuQuota(for: preference) else { return false }
        return QuotaDisplayFormatter.isResetImminent(quota, now: now)
    }

    func menuSummaryText(for preference: ProviderPreference, now: Date = Date()) -> String {
        let staleLabel = CodexAccountPresentation.localized("state.stale", locale: locale)
        let resetSoonLabel = CodexAccountPresentation.localized("state.reset_soon", locale: locale)
        let values = accountMenuValues(for: preference, now: now)
        if !values.isEmpty {
            let accounts = values.map { value in
                let notes = [
                    value.isStale ? staleLabel : nil,
                    value.isResetImminent ? resetSoonLabel : nil,
                ].compactMap { $0 }
                let suffix = notes.isEmpty ? "" : " (\(notes.joined(separator: ", ")))"
                return "\(value.value)\(suffix)"
            }.joined(separator: " · ")
            return "\(preference.providerID.displayName) \(accounts)"
        }

        var value = "\(preference.providerID.displayName) \(menuValue(for: preference))"
        let notes = [
            states[preference.providerID]?.isStale == true ? staleLabel : nil,
            isMenuResetImminent(for: preference, now: now) ? resetSoonLabel : nil,
        ].compactMap { $0 }
        if !notes.isEmpty {
            value += " (\(notes.joined(separator: ", ")))"
        }
        return value
    }

    func menuBarSummaryItems(now: Date = Date()) -> [MenuBarSummaryItem] {
        preferences.visibleProviders.map { preference in
            let text: String
            let isResetImminent: Bool
            let values = accountMenuValues(for: preference, now: now)
            if !values.isEmpty {
                text = values.map {
                    "\($0.value)\($0.isStale ? "*" : "")"
                }.joined(separator: " · ")
                isResetImminent = values.contains(where: \.isResetImminent)
            } else {
                text = menuValue(for: preference)
                isResetImminent = isMenuResetImminent(for: preference, now: now)
            }
            return MenuBarSummaryItem(
                providerID: preference.providerID,
                text: menuBarDisplayText(text),
                isResetImminent: isResetImminent
            )
        }
    }

    private static func roundedPercent(_ value: Decimal) -> Int {
        var rounded = Decimal()
        var source = value
        NSDecimalRound(&rounded, &source, 0, .plain)
        return NSDecimalNumber(decimal: rounded).intValue
    }

    func menuBarLabelText(forDisplay: Bool = false, now: Date = Date()) -> String {
        let text = preferences.visibleProviders
            .map { menuSummaryText(for: $0, now: now) }
            .joined(separator: "  ")
        return forDisplay ? menuBarDisplayText(text) : text
    }

    private func menuBarDisplayText(_ text: String) -> String {
        preferences.showsMenuBarPercentSign ? text : text.replacingOccurrences(of: "%", with: "")
    }

    var orderedPreferences: [ProviderPreference] {
        preferences.providers.sorted { lhs, rhs in
            if lhs.order == rhs.order { return lhs.providerID.rawValue < rhs.providerID.rawValue }
            return lhs.order < rhs.order
        }
    }

    private func apply(states nextStates: [ProviderID: CollectionState]) async {
        rawStates = nextStates.merging(
            Dictionary(uniqueKeysWithValues: ProviderID.allCases.map { ($0, .neverLoaded) })
        ) { current, _ in current }
        applyAccountFilter()
        isRefreshing = states.values.contains {
            if case .refreshing = $0 { return true }
            return false
        }
        for (providerID, state) in states {
            let code = diagnosticStateCode(state)
            guard lastLoggedStateCodes[providerID] != code else { continue }
            lastLoggedStateCodes[providerID] = code
            await diagnostics.record(
                DiagnosticEvent(
                    level: .debug,
                    category: "ui-state",
                    code: code,
                    providerID: providerID
                )
            )
        }
    }

    private func applyAccountFilter() {
        let excluded = preferences.excludedAccountSourceIDs
        states = rawStates.mapValues { $0.excludingAccounts(excluded) }
    }

    /// Account rows for providers that collect several sign-ins (Codex, Claude, Antigravity): every known
    /// account, so removing one leaves the others listed. The last enabled account cannot be
    /// turned off or removed; turning the provider off is the provider toggle's job. A
    /// disabled account is always listed so it can be turned back on; a removed account is
    /// never listed.
    func accountToggles(for providerID: ProviderID) -> [AccountToggle] {
        guard AccountDirectory.providers.contains(providerID) else { return [] }
        let removed = preferences.removedAccountSourceIDs
        let disabled = preferences.disabledAccounts.filter { $0.providerID == providerID }
        let disabledIDs = Set(disabled.map(\.sourceID))
        let collected = (rawStates[providerID]?.snapshot?.accounts ?? [])
            .filter { !disabledIDs.contains($0.sourceID) && !removed.contains($0.sourceID) }
        let placeholders = disabled.map {
            ProviderAccountSnapshot(sourceID: $0.sourceID, quotas: [], accountEmail: $0.accountEmail)
        }
        let accounts = CodexAccountPresentation.ordered(collected + placeholders, order: preferences.accountOrder)
        return accounts.map { account in
            let isEnabled = !disabledIDs.contains(account.sourceID)
            let canToggle = !isEnabled || collected.count > 1
            let directory = AccountDirectory(providerID: providerID, sourceID: account.sourceID)
            return AccountToggle(
                sourceID: account.sourceID,
                label: CodexAccountPresentation.identity(for: account, locale: locale),
                isEnabled: isEnabled,
                canToggle: canToggle,
                canRemove: directory != nil && canToggle,
                directoryName: directory?.directoryName
            )
        }
    }

    /// Turns an account on or off. Off hides it at once and stops collecting it; on collects
    /// the provider again so the account returns without waiting for the schedule.
    func setAccountEnabled(_ enabled: Bool, providerID: ProviderID, sourceID: String) {
        guard
            !isStopping,
            let toggle = accountToggles(for: providerID).first(where: { $0.sourceID == sourceID }),
            toggle.canToggle,
            toggle.isEnabled != enabled
        else { return }
        var next = preferences
        if enabled {
            next.disabledAccounts.removeAll { $0.sourceID == sourceID }
        } else {
            next.disabledAccounts.append(DisabledAccount(
                providerID: providerID,
                sourceID: sourceID,
                accountEmail: rawStates[providerID]?.snapshot?.account(for: sourceID)?.accountEmail
            ))
        }
        preferences = next.normalized()
        persistPreferences()
        applyAccountFilter()
        updateCollectionFilters(recollect: enabled ? providerID : nil)
    }

    /// Moves an account one place up (`offset` -1) or down (+1) among its provider's accounts in
    /// Settings. The popup cards and menu bar values follow the same order, so the first account
    /// also supplies the provider's single menu value.
    func moveAccount(providerID: ProviderID, sourceID: String, offset: Int) {
        guard !isStopping else { return }
        var sourceIDs = accountToggles(for: providerID).map(\.sourceID)
        guard let index = sourceIDs.firstIndex(of: sourceID) else { return }
        let target = index + offset
        guard sourceIDs.indices.contains(target) else { return }
        sourceIDs.swapAt(index, target)
        var next = preferences
        // Same-provider accounts not listed now (signed out for a moment) stay after the arranged ones.
        next.accountOrder = sourceIDs + next.accountOrder.filter { !sourceIDs.contains($0) }
        preferences = next.normalized()
        persistPreferences()
    }

    /// Removes a `~/.codex-<name>`, `~/.claude-<name>` or `~/.agy-<name>` account from the list. Its sign-in
    /// files stay untouched; adding the same name again lists it again.
    func removeAccount(providerID: ProviderID, sourceID: String) {
        guard
            !isStopping,
            let toggle = accountToggles(for: providerID).first(where: { $0.sourceID == sourceID }),
            toggle.canRemove
        else { return }
        signInWatches.removeValue(forKey: sourceID)?.cancel()
        pendingSignIns.removeAll { $0.sourceID == sourceID }
        duplicateSignIns.removeAll { $0.sourceID == sourceID }
        var next = preferences
        next.disabledAccounts.removeAll { $0.sourceID == sourceID }
        next.removedAccountSourceIDs.insert(sourceID)
        preferences = next.normalized()
        persistPreferences()
        applyAccountFilter()
        updateCollectionFilters()
    }

    /// Adds `~/.codex-<name>`, `~/.claude-<name>` or `~/.agy-<name>`. A removed account that is still signed in
    /// is listed again. A missing or empty folder, or a signed-in folder that is not listed
    /// because it duplicated another account, gets the official CLI sign-in in Terminal; the
    /// provider is collected again as soon as that sign-in lands.
    func addAccount(providerID: ProviderID, name: String) async -> AddAccountResult {
        guard !isStopping, let directory = AccountDirectory(providerID: providerID, name: name) else {
            return .invalidName
        }
        switch accountSignInService.folderState(of: directory) {
        case .signedIn where preferences.removedAccountSourceIDs.contains(directory.sourceID):
            duplicateSignIns.removeAll { $0.sourceID == directory.sourceID }
            restoreRemovedAccount(directory, recollect: true)
            return .restored
        case .signedIn where isListed(directory):
            return .alreadyAdded
        case .inUse:
            return .folderInUse
        case .signedIn, .missing, .empty:
            let signInStart = Date()
            do {
                try await accountSignInService.startSignIn(directory, locale: locale)
            } catch {
                return .signInFailed
            }
            guard !isStopping else { return .signInFailed }
            duplicateSignIns.removeAll { $0.sourceID == directory.sourceID }
            restoreRemovedAccount(directory, recollect: false)
            watchSignIn(directory, since: signInStart)
            return .signInStarted
        }
    }

    private func isListed(_ directory: AccountDirectory) -> Bool {
        rawStates[directory.providerID]?.snapshot?.account(for: directory.sourceID) != nil
            || preferences.disabledAccounts.contains { $0.sourceID == directory.sourceID }
    }

    private func restoreRemovedAccount(_ directory: AccountDirectory, recollect: Bool) {
        guard preferences.removedAccountSourceIDs.contains(directory.sourceID) else { return }
        var next = preferences
        next.removedAccountSourceIDs.remove(directory.sourceID)
        preferences = next.normalized()
        persistPreferences()
        applyAccountFilter()
        updateCollectionFilters(recollect: recollect ? directory.providerID : nil)
    }

    /// Stops waiting for a Terminal sign-in; the Terminal window and any finished sign-in stay.
    func cancelSignIn(sourceID: String) {
        signInWatches.removeValue(forKey: sourceID)?.cancel()
        pendingSignIns.removeAll { $0.sourceID == sourceID }
    }

    func dismissDuplicateSignIn(sourceID: String) {
        duplicateSignIns.removeAll { $0.sourceID == sourceID }
    }

    /// Waits for the Terminal sign-in, collects the provider, and flags the folder when that
    /// collection succeeded without it: discovery shows an account signed in twice only once.
    private func watchSignIn(_ directory: AccountDirectory, since started: Date) {
        signInWatches.removeValue(forKey: directory.sourceID)?.cancel()
        pendingSignIns.removeAll { $0.sourceID == directory.sourceID }
        pendingSignIns.append(directory)
        let service = accountSignInService
        let coordinator = coordinator
        signInWatches[directory.sourceID] = Task { [weak self, service, coordinator] in
            let signedIn = await service.waitForSignIn(directory, since: started)
            guard !Task.isCancelled, let self else { return }
            if signedIn {
                await self.updateCollectionFilters(recollect: directory.providerID)?.value
                guard !Task.isCancelled else { return }
                let state = await coordinator.state(for: directory.providerID)
                guard !Task.isCancelled else { return }
                if case .fresh(let snapshot) = state, snapshot.account(for: directory.sourceID) == nil {
                    self.duplicateSignIns.removeAll { $0.sourceID == directory.sourceID }
                    self.duplicateSignIns.append(directory)
                }
            }
            self.signInWatches.removeValue(forKey: directory.sourceID)
            self.pendingSignIns.removeAll { $0.sourceID == directory.sourceID }
        }
    }

    /// Hands hidden providers and excluded accounts to the coordinator in call order, then
    /// collects `providerID` again so a provider or account turned back on shows at once.
    /// Returns that collection, if one was started.
    @discardableResult
    private func updateCollectionFilters(recollect providerID: ProviderID? = nil) -> Task<Void, Never>? {
        let excludedAccounts = preferences.excludedAccountSourceIDs
        let hiddenProviders = preferences.hiddenProviderIDs
        let coordinator = coordinator
        let previousUpdate = collectionFilterUpdate
        let update = Task { [coordinator] in
            await previousUpdate?.value
            await coordinator.setDisabledAccountSourceIDs(excludedAccounts)
            await coordinator.setDisabledProviders(hiddenProviders)
        }
        collectionFilterUpdate = update
        guard let providerID, started else { return nil }
        let operationID = UUID()
        let collection = Task { [weak self, coordinator] in
            await update.value
            await coordinator.recollect(providerID)
            self?.finishRefreshOperation(operationID)
        }
        refreshOperations[operationID] = collection
        return collection
    }

    private func diagnosticStateCode(_ state: CollectionState) -> String {
        switch state {
        case .neverLoaded: "ui-state.never-loaded"
        case .refreshing: "ui-state.refreshing"
        case .fresh: "ui-state.fresh"
        case .stale: "ui-state.stale"
        case .authenticationActionRequired: "ui-state.authentication-required"
        }
    }

    func preference(for providerID: ProviderID) -> ProviderPreference {
        preferences.preference(for: providerID)
    }

    func updatePreference(_ preference: ProviderPreference) {
        guard !isStopping else { return }
        let wasVisible = preferences.preference(for: preference.providerID).isVisible
        var next = preferences
        if let index = next.providers.firstIndex(where: { $0.providerID == preference.providerID }) {
            next.providers[index] = preference
        } else {
            next.providers.append(preference)
        }
        preferences = next.normalized()
        persistPreferences()
        guard preference.isVisible != wasVisible else { return }
        updateCollectionFilters(recollect: preference.isVisible ? preference.providerID : nil)
    }

    /// Providers shown in the usage window, in the Settings order the menu bar also uses;
    /// hidden ones are left out.
    var visibleProviderIDs: [ProviderID] {
        preferences.visibleProviders.map(\.providerID)
    }

    func setShowsMenuBarPercentSign(_ value: Bool) {
        guard !isStopping, preferences.showsMenuBarPercentSign != value else { return }
        preferences.showsMenuBarPercentSign = value
        persistPreferences()
    }

    func move(_ providerID: ProviderID, offset: Int) {
        guard !isStopping else { return }
        var ordered = orderedPreferences
        guard
            let sourceIndex = ordered.firstIndex(where: { $0.providerID == providerID }),
            ordered.indices.contains(sourceIndex + offset)
        else { return }
        ordered.swapAt(sourceIndex, sourceIndex + offset)
        for index in ordered.indices { ordered[index].order = index }
        var next = preferences
        next.providers = ordered
        preferences = next.normalized()
        persistPreferences()
    }

    func isFirst(_ providerID: ProviderID) -> Bool {
        orderedPreferences.first?.providerID == providerID
    }

    func isLast(_ providerID: ProviderID) -> Bool {
        orderedPreferences.last?.providerID == providerID
    }

    func quotas(for providerID: ProviderID) -> [RawQuotaItem] {
        guard let snapshot = states[providerID]?.snapshot else { return [] }
        let quotas: [RawQuotaItem]
        if snapshot.quotas.isEmpty, !snapshot.accounts.isEmpty {
            var seen: Set<RawQuotaID> = []
            quotas = CodexAccountPresentation.ordered(snapshot.accounts, order: preferences.accountOrder)
                .flatMap(\.quotas)
                .filter { seen.insert($0.id).inserted }
        } else {
            quotas = snapshot.quotas
        }
        if providerID == .claude {
            return quotas.filter { !QuotaDisplayFormatter.isResetCredit($0) }
        }
        guard providerID == .codex else { return quotas }
        return QuotaDisplayFormatter.displayedQuotas(quotas, providerID: .codex)
    }

    func sourceDescriptor(for providerID: ProviderID) -> ProviderSourceDescriptor? {
        sourceDescriptors[providerID]
    }

    #if UITEST
    func installUITestStates() {
        let now = Date()
        func snapshot(
            _ providerID: ProviderID,
            originalName: String,
            used: Decimal?,
            remaining: Decimal?,
            percentage: Decimal?,
            meaning: PercentageMeaning,
            resetsAt: Date?,
            sourceFields: [String: String] = [:],
            accountEmail: String? = nil
        ) -> ProviderSnapshot {
            let quota = RawQuotaItem(
                id: RawQuotaID(rawValue: "ui-test.\(providerID.rawValue)"),
                originalName: originalName,
                used: used.map {
                    SourceValue(
                        value: $0,
                        rawText: NSDecimalNumber(decimal: $0).stringValue,
                        unit: "tokens"
                    )
                },
                remaining: remaining.map {
                    SourceValue(
                        value: $0,
                        rawText: NSDecimalNumber(decimal: $0).stringValue,
                        unit: "tokens"
                    )
                },
                percentage: percentage.map {
                    SourcePercentage(
                        value: $0,
                        rawText: NSDecimalNumber(decimal: $0).stringValue,
                        meaning: meaning
                    )
                } ?? .missing(meaning: meaning),
                resetsAt: resetsAt,
                sourceFields: sourceFields
            )
            var quotas = [quota]
            if providerID == .codex {
                quotas.append(RawQuotaItem(
                    id: "ui-test.codex.spark", originalName: "Spark", used: nil, remaining: nil,
                    percentage: SourcePercentage(value: 0, rawText: "0", meaning: .used), resetsAt: nil,
                    sourceFields: ["limitId": "codex_spark", "window": "primary", "windowDurationMins": "300"]
                ))
                quotas.append(RawQuotaItem(
                    id: "rateLimitResetCredits", originalName: "tickets", used: nil,
                    remaining: SourceValue(value: 2, rawText: "2", unit: "credits"),
                    percentage: .missing(meaning: .remaining), resetsAt: nil
                ))
                for index in 1...2 {
                    quotas.append(RawQuotaItem(
                        id: RawQuotaID(rawValue: "rateLimitResetCredit.\(index)"), originalName: "ticket",
                        used: nil, remaining: nil, percentage: .missing(meaning: .remaining),
                        resetsAt: now.addingTimeInterval(Double(index) * 3600)
                    ))
                }
            }
            if providerID == .claude {
                quotas.insert(RawQuotaItem(
                    id: "ui-test.claude.session", originalName: "session", used: nil, remaining: nil,
                    percentage: SourcePercentage(value: 7, rawText: "7", meaning: .used),
                    resetsAt: now.addingTimeInterval(3600)
                ), at: 0)
                quotas.append(RawQuotaItem(
                    id: "ui-test.claude.fable",
                    originalName: "weekly_scoped.Fable",
                    used: nil,
                    remaining: nil,
                    percentage: SourcePercentage(value: 44, rawText: "44", meaning: .used),
                    resetsAt: nil
                ))
                quotas.append(RawQuotaItem(
                    id: "rateLimitResetCredits", originalName: "tickets", used: nil,
                    remaining: SourceValue(value: 3, rawText: "3", unit: "credits"),
                    percentage: .missing(meaning: .remaining), resetsAt: nil,
                    sourceFields: ["item": "cedar_ember"]
                ))
                quotas.append(RawQuotaItem(
                    id: "rateLimitResetCredit.claude-promotion", originalName: "Reset", used: nil,
                    remaining: SourceValue(value: 2, rawText: "2", unit: "credits"),
                    percentage: .missing(meaning: .remaining),
                    resetsAt: now.addingTimeInterval(30 * 86400),
                    sourceFields: ["item": "cedar_ember.grant", "clears": "seven_day,seven_day_overage_included"]
                ))
                quotas.append(RawQuotaItem(
                    id: "rateLimitResetCredit.claude-fable", originalName: "Fable reset", used: nil,
                    remaining: SourceValue(value: 1, rawText: "1", unit: "credits"),
                    percentage: .missing(meaning: .remaining),
                    resetsAt: now.addingTimeInterval(90 * 86400),
                    sourceFields: ["item": "cedar_ember.grant", "clears": "seven_day_overage_included"]
                ))
            }
            return ProviderSnapshot(
                providerID: providerID,
                source: sourceDescriptors[providerID]!,
                quotas: quotas,
                refreshedAt: now.addingTimeInterval(-30),
                accountEmail: accountEmail
            )
        }

        let baseCodex = snapshot(
            .codex,
            originalName: "Primary window",
            used: 0,
            remaining: 100,
            percentage: 0,
            meaning: .used,
            resetsAt: now.addingTimeInterval(3_600),
            sourceFields: ["limitId": "codex", "window": "primary", "windowDurationMins": "10080"],
            accountEmail: "codex@example.com"
        )
        let codex: ProviderSnapshot
        if ProcessInfo.processInfo.environment["TOKENTANK_UI_CODEX_ACCOUNTS"] == "1" {
            let primary = snapshot(
                .codex,
                originalName: "Codex",
                used: 26,
                remaining: nil,
                percentage: 26,
                meaning: .used,
                resetsAt: now.addingTimeInterval(3_600),
                sourceFields: [
                    "limitId": "codex",
                    "limitName": "Codex",
                    "window": "primary",
                    "windowDurationMins": "10080"
                ],
                accountEmail: "work@example.com"
            )
            let secondary = snapshot(
                .codex,
                originalName: "Codex",
                used: 2,
                remaining: nil,
                percentage: 2,
                meaning: .used,
                resetsAt: now.addingTimeInterval(7_200),
                sourceFields: [
                    "limitId": "codex",
                    "limitName": "Codex",
                    "window": "primary",
                    "windowDurationMins": "10080"
                ],
                accountEmail: "personal@example.com"
            )
            codex = ProviderSnapshot(
                providerID: .codex,
                source: sourceDescriptors[.codex]!,
                accounts: [
                    ProviderAccountSnapshot(
                        sourceID: CodexAccountSource.primary.id,
                        quotas: primary.quotas,
                        refreshedAt: primary.refreshedAt,
                        accountEmail: "work@example.com",
                        plan: "Plus"
                    ),
                    ProviderAccountSnapshot(
                        sourceID: CodexAccountSource.secondary.id,
                        quotas: secondary.quotas,
                        refreshedAt: secondary.refreshedAt,
                        accountEmail: "personal@example.com",
                        plan: "Plus",
                        failure: ProcessInfo.processInfo.environment["TOKENTANK_UI_CODEX_SECONDARY_FAILURE"] == "1"
                            ? CollectionError(kind: .authenticationRejected, diagnosticCode: "ui-test.codex.secondary.auth", recoveryAction: .signInSourceApp) : nil,
                        failedAt: ProcessInfo.processInfo.environment["TOKENTANK_UI_CODEX_SECONDARY_FAILURE"] == "1" ? now : nil
                    ),
                ],
                refreshedAt: now.addingTimeInterval(-30)
            )
        } else {
            codex = baseCodex
        }
        let claude = snapshot(
            .claude,
            originalName: "weekly_all",
            used: 10,
            remaining: nil,
            percentage: 10,
            meaning: .used,
            resetsAt: nil,
            accountEmail: "claude.long.account.name.for.compact.layout@example.com"
        )
        let claudeState: CollectionState
        let isClaudeRefreshing = ProcessInfo.processInfo.environment["TOKENTANK_UI_CLAUDE_REFRESHING"] == "1"
        if ProcessInfo.processInfo.environment["TOKENTANK_UI_CLAUDE_AUTH_FAILURE"] == "1" {
            claudeState = .authenticationActionRequired(
                snapshot: claude,
                failure: CollectionError(
                    kind: .authenticationRejected,
                    diagnosticCode: "ui-test.claude.authentication",
                    recoveryAction: .signInSourceApp
                )
            )
        } else if ProcessInfo.processInfo.environment["TOKENTANK_UI_CLAUDE_REFRESH_REQUIRED"] == "1" {
            claudeState = .authenticationActionRequired(
                snapshot: claude,
                failure: CollectionError(
                    kind: .authenticationRejected,
                    diagnosticCode: "claude.session.refresh-required",
                    recoveryAction: .runSourceCLI
                )
            )
        } else if isClaudeRefreshing {
            claudeState = .refreshing(previous: claude)
        } else if ProcessInfo.processInfo.environment["TOKENTANK_UI_CLAUDE_FRESH"] == "1" {
            claudeState = .fresh(claude)
        } else {
            claudeState = .stale(
                snapshot: claude,
                failure: CollectionError(
                    kind: .offline,
                    diagnosticCode: "ui-test.claude.offline"
                ),
                failedAt: now
            )
        }
        let doubao = snapshot(
            .doubao,
            originalName: "5h",
            used: nil,
            remaining: ProcessInfo.processInfo.environment["TOKENTANK_UI_MISSING_QUOTA"] == "1" ? nil : 0,
            percentage: nil,
            meaning: .remaining,
            resetsAt: nil
        )
        rawStates = [
            .codex: .fresh(codex),
            .claude: claudeState,
            .grok: .authenticationActionRequired(
                snapshot: nil,
                failure: CollectionError(
                    kind: .authenticationRejected,
                    diagnosticCode: "ui-test.grok.authentication",
                    recoveryAction: .signInSourceApp
                )
            ),
            .cursor: .stale(
                snapshot: nil,
                failure: CollectionError(
                    kind: .permissionDenied,
                    diagnosticCode: "ui-test.cursor.permission"
                ),
                failedAt: now
            ),
            .doubao: .fresh(doubao),
        ]
        applyAccountFilter()
        preferences.providers = preferences.providers.map { preference in
            var selected = preference
            selected.representativeQuotaID = preference.providerID == .grok
                ? "ui-test.vanished"
                : states[preference.providerID]?.snapshot?.quotas.first?.id
            return selected
        }
        isRefreshing = false
    }
    #endif

    func credentialDraft(_ id: String) -> String {
        credentialDrafts[id] ?? ""
    }

    func updateCredentialDraft(_ value: String, id: String) {
        guard !isStopping else { return }
        credentialDrafts[id] = value
    }

    func hasCredentialDrafts(for providerID: ProviderID) -> Bool {
        credentialGroups
            .first(where: { $0.providerID == providerID })?
            .fields
            .contains(where: { !(credentialDrafts[$0.id] ?? "").isEmpty }) == true
    }

    func saveCredentials(for providerID: ProviderID) {
        guard !isStopping else { return }
        guard let fields = credentialGroups.first(where: { $0.providerID == providerID })?.fields else { return }
        let pending = fields.compactMap { field -> (CredentialField, String)? in
            let value = (credentialDrafts[field.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : (field, value)
        }
        guard !pending.isEmpty else { return }

        let operationID = UUID()
        let previousTask = credentialOperations.removeValue(forKey: providerID)?.task
        previousTask?.cancel()
        let task = Task { [weak self, credentialStore, coordinator] in
            if let previousTask {
                await previousTask.value
            }
            guard !Task.isCancelled, let self else { return }
            defer { finishCredentialOperation(providerID: providerID, operationID: operationID) }
            do {
                for (field, value) in pending {
                    try Task.checkCancellation()
                    try await credentialStore.write(value, for: field.credentialID)
                    try Task.checkCancellation()
                    credentialDrafts.removeValue(forKey: field.id)
                }
                credentialErrorCodes.removeValue(forKey: providerID)
                try Task.checkCancellation()
                await coordinator.refresh(providerID)
            } catch is CancellationError {
                return
            } catch let error as CollectionError {
                credentialErrorCodes[providerID] = error.diagnosticCode
            } catch {
                credentialErrorCodes[providerID] = "keychain.untyped-error"
            }
        }
        credentialOperations[providerID] = CredentialOperation(id: operationID, task: task)
    }

    func deleteCredentials(for providerID: ProviderID) {
        guard !isStopping else { return }
        guard let fields = credentialGroups.first(where: { $0.providerID == providerID })?.fields else { return }
        let operationID = UUID()
        let previousTask = credentialOperations.removeValue(forKey: providerID)?.task
        previousTask?.cancel()
        let task = Task { [weak self, credentialStore, coordinator] in
            if let previousTask {
                await previousTask.value
            }
            guard !Task.isCancelled, let self else { return }
            defer { finishCredentialOperation(providerID: providerID, operationID: operationID) }
            do {
                for field in fields {
                    try Task.checkCancellation()
                    try await credentialStore.delete(field.credentialID)
                    try Task.checkCancellation()
                    credentialDrafts.removeValue(forKey: field.id)
                }
                credentialErrorCodes.removeValue(forKey: providerID)
                try Task.checkCancellation()
                await coordinator.refresh(providerID)
            } catch is CancellationError {
                return
            } catch let error as CollectionError {
                credentialErrorCodes[providerID] = error.diagnosticCode
            } catch {
                credentialErrorCodes[providerID] = "keychain.untyped-error"
            }
        }
        credentialOperations[providerID] = CredentialOperation(id: operationID, task: task)
    }

    private func startRefresh(providerID: ProviderID? = nil) {
        guard !isStopping else { return }
        let operationID = UUID()
        let coordinator = coordinator
        let task = Task { [weak self, coordinator] in
            if let providerID {
                await coordinator.refresh(providerID, userInitiated: true)
            } else {
                await coordinator.refreshAll(userInitiated: true)
            }
            self?.finishRefreshOperation(operationID)
        }
        refreshOperations[operationID] = task
    }

    private func finishRefreshOperation(_ operationID: UUID) {
        refreshOperations.removeValue(forKey: operationID)
    }
    private func finishCredentialOperation(providerID: ProviderID, operationID: UUID) {
        guard credentialOperations[providerID]?.id == operationID else { return }
        credentialOperations.removeValue(forKey: providerID)
    }

    private func persistPreferences() {
        guard !isStopping else { return }
        preferenceSaveTask?.cancel()
        let value = preferences
        let store = preferencesStore
        preferenceSaveTask = Task { [weak self, store, value] in
            do {
                try await Task.sleep(for: .milliseconds(75))
                try Task.checkCancellation()
                try await store.save(value)
            } catch is CancellationError {
                return
            } catch {
                await self?.recordPreferenceSaveFailure()
            }
        }
    }

    private func recordPreferenceSaveFailure() async {
        await diagnostics.record(
            DiagnosticEvent(level: .error, category: "preferences", code: "preferences.save-failed")
        )
    }
}
