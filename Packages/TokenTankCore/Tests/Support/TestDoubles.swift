import Foundation
import TokenTankCore
import TokenTankDomain

public actor QueueNetworkClient: NetworkClient {
    private var results: [Result<NetworkResponse, CollectionError>]
    public private(set) var requests: [NetworkRequest] = []

    public init(results: [Result<NetworkResponse, CollectionError>]) {
        self.results = results
    }

    public func send(_ request: NetworkRequest) throws -> NetworkResponse {
        requests.append(request)
        guard !results.isEmpty else {
            throw CollectionError(kind: .sourceUnavailable, diagnosticCode: "test.network.empty-queue")
        }
        return try results.removeFirst().get()
    }
}

public actor MemoryExternalSessionReader: ExternalSessionReader {
    private var files: [ExternalFileRequest: Data]

    public init(files: [ExternalFileRequest: Data] = [:]) {
        self.files = files
    }

    public func exists(_ request: ExternalFileRequest) -> Bool {
        files[request] != nil
    }

    public func read(_ request: ExternalFileRequest) throws -> Data {
        guard let data = files[request] else {
            throw CollectionError(kind: .externalSessionMissing, diagnosticCode: "test.external.missing")
        }
        return data
    }

    public func set(_ data: Data?, for request: ExternalFileRequest) {
        files[request] = data
    }
}

public actor MemoryGrokSessionProvider: GrokSessionProviding {
    private var results: [Result<GrokSession, CollectionError>]
    public private(set) var rejectedAccessTokens: [String?] = []

    public init(results: [Result<GrokSession, CollectionError>]) {
        self.results = results
    }

    public func session(rejectedAccessToken: String?) throws -> GrokSession {
        rejectedAccessTokens.append(rejectedAccessToken)
        guard !results.isEmpty else {
            throw CollectionError(kind: .sourceUnavailable, diagnosticCode: "test.grok-session.empty-queue")
        }
        return try results.removeFirst().get()
    }
}
public actor MemoryClaudeSessionProvider: ClaudeSessionProviding {
    private var results: [Result<ClaudeSession, CollectionError>]
    public private(set) var allowsRefreshRequests: [Bool] = []
    public private(set) var rejectedAccessTokens: [String?] = []

    public init(results: [Result<ClaudeSession, CollectionError>]) {
        self.results = results
    }

    public func session(allowsRefresh: Bool, rejectedAccessToken: String?) throws -> ClaudeSession {
        allowsRefreshRequests.append(allowsRefresh)
        return try next(rejectedAccessToken: rejectedAccessToken)
    }

    private func next(rejectedAccessToken: String?) throws -> ClaudeSession {
        rejectedAccessTokens.append(rejectedAccessToken)
        guard !results.isEmpty else {
            throw CollectionError(
                kind: .sourceUnavailable,
                diagnosticCode: "test.claude-session.empty-queue"
            )
        }
        return try results.removeFirst().get()
    }
}

public actor MemorySQLiteReader: ReadOnlySQLiteReader {
    private var storedValues: [String: String]

    public init(values: [String: String] = [:]) {
        self.storedValues = values
    }

    public func values(
        in request: ExternalFileRequest,
        table: String,
        keyColumn: String,
        valueColumn: String,
        keys: [String]
    ) -> [String: String] {
        storedValues.filter { keys.contains($0.key) }
    }

    public func set(_ value: String?, for key: String) {
        storedValues[key] = value
    }
}

public actor MemoryCodexAccountUsageReader: CodexAccountUsageReader {
    private var results: [Result<[CodexAccountRead], CollectionError>]

    public init(results: [Result<[CodexAccountRead], CollectionError>]) {
        self.results = results
    }

    public func readAccounts() async throws -> [CodexAccountRead] {
        guard !results.isEmpty else {
            throw CollectionError(kind: .sourceUnavailable, diagnosticCode: "test.codex.empty-queue")
        }
        return try results.removeFirst().get()
    }
}
public actor MemoryDoubaoPlanUsageReader: DoubaoPlanUsageReader {
    private var results: [Result<Data, CollectionError>]

    public init(results: [Result<Data, CollectionError>]) {
        self.results = results
    }

    public func readPlanUsage() throws -> Data {
        guard !results.isEmpty else {
            throw CollectionError(kind: .sourceUnavailable, diagnosticCode: "test.doubao.empty-queue")
        }
        return try results.removeFirst().get()
    }
}
public actor MemoryAntigravityUsageReader: AntigravityUsageReader {
    private var results: [Result<[AntigravityAccountRead], CollectionError>]
    public private(set) var excludedSourceIDs: [Set<String>] = []

    /// One read per call of the default sign-in only.
    public init(results: [Result<Data, CollectionError>]) {
        self.results = results.map { result in
            switch result {
            case let .success(data):
                .success([.success(sourceID: AntigravityAccount.defaultSourceID, data: data)])
            case let .failure(error):
                .success([.failed(sourceID: AntigravityAccount.defaultSourceID, failure: error)])
            }
        }
    }

    /// One set of account reads (or a whole-read failure) per call; excluded accounts are dropped.
    public init(accountResults: [Result<[AntigravityAccountRead], CollectionError>]) {
        self.results = accountResults
    }

    public func readAccounts(excluding sourceIDs: Set<String>) throws -> [AntigravityAccountRead] {
        excludedSourceIDs.append(sourceIDs)
        guard !results.isEmpty else {
            throw CollectionError(kind: .sourceUnavailable, diagnosticCode: "test.antigravity.empty-queue")
        }
        return try results.removeFirst().get().filter { !sourceIDs.contains($0.sourceID) }
    }
}

public actor ManualClock: TokenTankClock {
    private struct Waiter {
        let deadline: Date
        let continuation: CheckedContinuation<Void, Error>
    }

    private var date: Date
    private var monotonic: Duration = .zero
    private var waiters: [UUID: Waiter] = [:]

    public init(now: Date = Date(timeIntervalSince1970: 1_800_000_000)) {
        self.date = now
    }

    public func now() -> Date { date }
    public func monotonicNow() -> Duration { monotonic }
    public var waitingCount: Int { waiters.count }

    public func sleep(for duration: Duration) async throws {
        let deadline = date.addingTimeInterval(duration.timeInterval)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                waiters[UUID()] = Waiter(deadline: deadline, continuation: continuation)
            }
        } onCancel: {
            Task { await self.cancelWaiters() }
        }
    }

    public func advance(by duration: Duration) {
        date = date.addingTimeInterval(duration.timeInterval)
        monotonic += duration
        let ready = waiters.filter { $0.value.deadline <= date }
        for id in ready.keys {
            waiters.removeValue(forKey: id)?.continuation.resume()
        }
    }

    private func cancelWaiters() {
        let pending = waiters.values
        waiters.removeAll()
        for waiter in pending {
            waiter.continuation.resume(throwing: CancellationError())
        }
    }
}

private extension Duration {
    var timeInterval: TimeInterval {
        let components = self.components
        return TimeInterval(components.seconds) + TimeInterval(components.attoseconds) / 1_000_000_000_000_000_000
    }
}

public actor RecordingDiagnostics: DiagnosticsSink {
    public private(set) var events: [DiagnosticEvent] = []

    public init() {}

    public func record(_ event: DiagnosticEvent) {
        events.append(event)
    }
}

public struct CollectionContextFlags: Equatable, Sendable {
    public let isUserInitiated: Bool
    public let allowsClaudeRecovery: Bool
    public let disabledAccountSourceIDs: Set<String>

    public init(
        isUserInitiated: Bool,
        allowsClaudeRecovery: Bool,
        disabledAccountSourceIDs: Set<String> = []
    ) {
        self.isUserInitiated = isUserInitiated
        self.allowsClaudeRecovery = allowsClaudeRecovery
        self.disabledAccountSourceIDs = disabledAccountSourceIDs
    }

    public init(context: CollectionContext) {
        self.isUserInitiated = context.isUserInitiated
        self.allowsClaudeRecovery = context.allowsClaudeRecovery
        self.disabledAccountSourceIDs = context.disabledAccountSourceIDs
    }
}

public actor QueueProviderAdapter: ProviderAdapter {
    public nonisolated let id: ProviderID
    public nonisolated let displayName: String
    public nonisolated let defaultAbbreviation: String
    public nonisolated let sourceDescriptor: ProviderSourceDescriptor

    private var availability: ProviderAvailability
    private var results: [Result<ProviderSnapshot, CollectionError>]
    public private(set) var fetchCount = 0
    public private(set) var contexts: [CollectionContextFlags] = []

    public init(
        id: ProviderID,
        availability: ProviderAvailability? = nil,
        results: [Result<ProviderSnapshot, CollectionError>]
    ) {
        let descriptor = ProviderSourceDescriptor(
            id: "test.\(id.rawValue)",
            name: "Test \(id.displayName)",
            kind: .officialAPI,
            credentialOwnership: .tokenTank,
            documentationURL: nil,
            detail: "Test source"
        )
        self.id = id
        self.displayName = id.displayName
        self.defaultAbbreviation = id.defaultAbbreviation
        self.sourceDescriptor = descriptor
        self.availability = availability ?? .available(descriptor)
        self.results = results
    }

    public func probeAvailability(context: CollectionContext) -> ProviderAvailability {
        availability
    }

    public func fetchSnapshot(context: CollectionContext) throws -> ProviderSnapshot {
        fetchCount += 1
        contexts.append(CollectionContextFlags(context: context))
        guard !results.isEmpty else {
            throw CollectionError(kind: .sourceUnavailable, diagnosticCode: "test.adapter.empty-queue")
        }
        return try results.removeFirst().get()
    }
}

public actor GatedProviderAdapter: ProviderAdapter {
    public nonisolated let id: ProviderID
    public nonisolated let displayName: String
    public nonisolated let defaultAbbreviation: String
    public nonisolated let sourceDescriptor: ProviderSourceDescriptor

    private var continuations: [CheckedContinuation<ProviderSnapshot, Error>] = []
    public private(set) var contexts: [CollectionContextFlags] = []
    public private(set) var maximumConcurrentFetches = 0
    public private(set) var cancellationCount = 0
    private var activeFetches = 0

    public init(id: ProviderID) {
        self.id = id
        self.displayName = id.displayName
        self.defaultAbbreviation = id.defaultAbbreviation
        self.sourceDescriptor = TestContextFactory.snapshot(providerID: id).source
    }

    public func probeAvailability(context: CollectionContext) -> ProviderAvailability {
        .available(sourceDescriptor)
    }

    public func fetchSnapshot(context: CollectionContext) async throws -> ProviderSnapshot {
        contexts.append(CollectionContextFlags(context: context))
        activeFetches += 1
        maximumConcurrentFetches = max(maximumConcurrentFetches, activeFetches)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                continuations.append(continuation)
            }
        } onCancel: {
            Task { await self.recordCancellation() }
        }
    }

    private func recordCancellation() {
        cancellationCount += 1
    }

    public func completeNext(with result: Result<ProviderSnapshot, CollectionError>) {
        guard !continuations.isEmpty else { return }
        let continuation = continuations.removeFirst()
        activeFetches -= 1
        switch result {
        case let .success(snapshot): continuation.resume(returning: snapshot)
        case let .failure(error): continuation.resume(throwing: error)
        }
    }
}

public enum TestContextFactory {
    public static func make(
        network: any NetworkClient = QueueNetworkClient(results: []),
        grokSession: any GrokSessionProviding = NoGrokSessionProvider(),
        claudeSession: any ClaudeSessionProviding = NoClaudeSessionProvider(),
        antigravityUsage: any AntigravityUsageReader = MemoryAntigravityUsageReader(results: []),
        credentials: any AppCredentialStore = InMemoryCredentialStore(),
        externalSessions: any ExternalSessionReader = MemoryExternalSessionReader(),
        sqlite: any ReadOnlySQLiteReader = MemorySQLiteReader(),
        codexAccount: any CodexAccountUsageReader = MemoryCodexAccountUsageReader(results: []),
        doubaoPlan: any DoubaoPlanUsageReader = MemoryDoubaoPlanUsageReader(results: []),
        clock: any TokenTankClock = ManualClock(),
        diagnostics: any DiagnosticsSink = RecordingDiagnostics(),
        isUserInitiated: Bool = false,
        allowsClaudeRecovery: Bool = false,
        disabledAccountSourceIDs: Set<String> = []
    ) -> CollectionContext {
        CollectionContext(
            network: network,
            credentials: credentials,
            externalSessions: externalSessions,
            sqlite: sqlite,
            codexAccount: codexAccount,
            doubaoPlan: doubaoPlan,
            grokSession: grokSession,
            claudeSession: claudeSession,
            antigravityUsage: antigravityUsage,
            clock: clock,
            diagnostics: diagnostics,
            isUserInitiated: isUserInitiated,
            allowsClaudeRecovery: allowsClaudeRecovery,
            disabledAccountSourceIDs: disabledAccountSourceIDs
        )
    }

    public static func snapshot(
        providerID: ProviderID,
        refreshedAt: Date = Date(timeIntervalSince1970: 1_800_000_000),
        percentage: Decimal = 25
    ) -> ProviderSnapshot {
        let source = ProviderSourceDescriptor(
            id: "test.\(providerID.rawValue)",
            name: "Test \(providerID.displayName)",
            kind: .officialAPI,
            credentialOwnership: .tokenTank,
            documentationURL: nil,
            detail: "Test source"
        )
        return ProviderSnapshot(
            providerID: providerID,
            source: source,
            quotas: [
                RawQuotaItem(
                    id: "primary",
                    originalName: "Primary",
                    used: SourceValue(value: percentage, rawText: "\(percentage)", unit: "%"),
                    remaining: nil,
                    percentage: SourcePercentage(value: percentage, rawText: "\(percentage)", meaning: .used),
                    resetsAt: nil
                ),
            ],
            refreshedAt: refreshedAt
        )
    }
}
