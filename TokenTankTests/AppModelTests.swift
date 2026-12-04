import Foundation
import AppKit
import XCTest
@testable import TokenTank
import TokenTankCore
import TokenTankDomain

@MainActor
final class AppModelTests: XCTestCase {
    func testClaudeCollectionsAlwaysAllowRecoveryWithoutChangingUserInitiation() async {
        let snapshot = makeSnapshot(providerID: .claude, percentage: 24)
        let adapter = TestAppAdapter(id: .claude, results: [
            .success(snapshot),
            .success(makeSnapshot(providerID: .claude, percentage: 25)),
            .success(makeSnapshot(providerID: .claude, percentage: 26)),
            .success(makeSnapshot(providerID: .claude, percentage: 27)),
        ])
        let credentials = InMemoryCredentialStore()
        let clock = OffsetClock()
        let model = AppModel(
            adapters: [adapter],
            credentialStore: credentials,
            preferencesStore: MemoryPreferencesStore(),
            context: makeContext(credentials: credentials, clock: clock)
        )
        model.ensureStarted()
        let loaded = await eventually {
            if case .fresh = model.states[.claude] { return true }
            return false
        }
        XCTAssertTrue(loaded)
        let startupUserInitiated = await adapter.userInitiatedValues
        let startupRecovery = await adapter.claudeRecoveryValues
        XCTAssertEqual(startupUserInitiated, [false])
        XCTAssertEqual(startupRecovery, [true])

        // Step past the 30-second manual-refresh floor so each manual refresh collects.
        clock.advance(by: 31)
        model.refresh(.claude)
        let singleRefreshed = await eventually {
            model.states[.claude]?.snapshot?.quotas.first?.percentage.value == 25
        }
        XCTAssertTrue(singleRefreshed)
        clock.advance(by: 31)
        model.refreshAll()
        let allRefreshed = await eventually {
            model.states[.claude]?.snapshot?.quotas.first?.percentage.value == 26
        }
        XCTAssertTrue(allRefreshed)
        let ordinaryUserInitiated = await adapter.userInitiatedValues
        let ordinaryRecovery = await adapter.claudeRecoveryValues
        XCTAssertEqual(ordinaryUserInitiated, [false, true, true])
        XCTAssertEqual(ordinaryRecovery, [true, true, true])
        await model.stop()
    }

    func testWholeProviderFailuresMarkEveryRetainedAccountStale() {
        let previous = makeSnapshot(providerID: .codex, percentage: 26)
        let accounts = [CodexAccountSource.primary, .secondary].map {
            ProviderAccountSnapshot(sourceID: $0.id, quotas: previous.quotas, refreshedAt: previous.refreshedAt)
        }
        let snapshot = ProviderSnapshot(providerID: .codex, source: previous.source, accounts: accounts, refreshedAt: previous.refreshedAt)
        for failure in [
            CollectionError(kind: .sourceUnavailable, diagnosticCode: "test.executable.missing"),
            CollectionError(kind: .authenticationRejected, diagnosticCode: "test.auth")
        ] {
            let state: CollectionState = failure.kind.requiresAuthenticationAction
                ? .authenticationActionRequired(snapshot: snapshot, failure: failure)
                : .stale(snapshot: snapshot, failure: failure, failedAt: previous.refreshedAt)
            let projected = CodexAccountPresentation.accounts(for: state)
            XCTAssertEqual(projected.map(\.failure), [failure, failure])
            XCTAssertEqual(projected.map(\.quotas), accounts.map(\.quotas))
            XCTAssertTrue(projected.allSatisfy(\.isStale))
        }
        XCTAssertTrue(CodexAccountPresentation.accounts(for: .fresh(snapshot)).allSatisfy { !$0.isStale })
    }

    func testCodexWeeklySelectionUsesDurationNotPrimaryPosition() {
        func quota(_ id: String, window: String, minutes: String?) -> RawQuotaItem {
            var fields = ["limitId": "codex", "window": window]
            fields["windowDurationMins"] = minutes
            return RawQuotaItem(id: RawQuotaID(rawValue: id), originalName: "Codex", used: nil, remaining: nil,
                                percentage: .missing(meaning: .used), resetsAt: nil, sourceFields: fields)
        }
        let short = quota("codex.primary", window: "primary", minutes: "300")
        let weekly = quota("codex.secondary", window: "secondary", minutes: "10080")
        XCTAssertEqual(QuotaDisplayFormatter.defaultCodexQuota([short, weekly])?.id, weekly.id)
        XCTAssertEqual(QuotaDisplayFormatter.name(for: short, locale: Locale(identifier: "en")), "5-hour")
        XCTAssertEqual(QuotaDisplayFormatter.name(for: weekly, locale: Locale(identifier: "ko")), "주간")
        let unknown = quota("unknown", window: "primary", minutes: nil)
        XCTAssertEqual(QuotaDisplayFormatter.name(for: unknown, locale: Locale(identifier: "en")), "Usage")
    }
    func testLanguageSelectionPersistsAndResolvesUnsupportedLanguages() throws {
        let suite = "TokenTankTests.language.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = AppModel(adapters: [], languageDefaults: defaults)
        model.language = .korean
        XCTAssertEqual(model.locale.language.languageCode?.identifier, "ko")

        let persistedKoreanDefaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        XCTAssertEqual(persistedKoreanDefaults.string(forKey: "appLanguage"), "ko")
        XCTAssertEqual(AppModel(adapters: [], languageDefaults: persistedKoreanDefaults).language, .korean)

        model.language = .english
        let persistedEnglishDefaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        XCTAssertEqual(persistedEnglishDefaults.string(forKey: "appLanguage"), "en")
        XCTAssertEqual(AppModel(adapters: [], languageDefaults: persistedEnglishDefaults).language, .english)
        XCTAssertEqual(AppLanguage.preferred(["ko-KR"]), .korean)
        XCTAssertEqual(AppLanguage.preferred(["en_US"]), .english)
        XCTAssertEqual(AppLanguage.preferred(["ja-JP"]), .english)
        XCTAssertEqual(AppLanguage.preferred([]), .english)
    }

#if UITEST
    func testUITestHostUsesIsolatedBundleIdentifier() {
        XCTAssertEqual(Bundle.main.bundleIdentifier, "com.tokentank.TokenTank.UITestHost")
        XCTAssertNotEqual(Bundle.main.bundleIdentifier, "com.tokentank.TokenTank")
    }
#endif

    func testResetCountdownUsesElapsedDaysAndHours() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let cases: [(TimeInterval, String, String)] = [
            (-1, "Reset pending", "리셋 대기 중"),
            (0, "Reset pending", "리셋 대기 중"),
            (1, "<1h", "1시간 미만"),
            (3_599, "<1h", "1시간 미만"),
            (3_600, "1h", "1시간"),
            (86_399, "23h", "23시간"),
            (86_400, "1d 0h", "1일 0시간"),
            (183_600, "2d 3h", "2일 3시간"),
            (691_200, "8d 0h", "8일 0시간"),
        ]
        for (seconds, english, korean) in cases {
            for (language, expected) in [("en", english), ("ko", korean)] {
                XCTAssertEqual(QuotaDisplayFormatter.resetCountdown(
                    now.addingTimeInterval(seconds), relativeTo: now, locale: Locale(identifier: language)
                ), expected)
            }
        }
    }

    func testResetTicketsShowOnlyNearestUnexpiredDate() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func summary(_ count: Decimal?) -> RawQuotaItem {
            RawQuotaItem(id: "rateLimitResetCredits", originalName: "tickets", used: nil,
                         remaining: count.map { SourceValue(value: $0, rawText: "\($0)", unit: "credits") },
                         percentage: .missing(meaning: .remaining), resetsAt: nil)
        }
        let tickets = [-1.0, 7200, 3600].enumerated().map { index, seconds in
            RawQuotaItem(id: RawQuotaID(rawValue: "rateLimitResetCredit.\(index)"), originalName: "ticket",
                         used: nil, remaining: nil, percentage: .missing(meaning: .remaining),
                         resetsAt: now.addingTimeInterval(seconds))
        }
        let result = QuotaDisplayFormatter.resetCredits([summary(2)] + tickets, now: now)
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result.expiresAt, now.addingTimeInterval(3600))
        XCTAssertFalse(QuotaDisplayFormatter.ticketExpiry(result.expiresAt).contains("\n"))
        XCTAssertNil(QuotaDisplayFormatter.resetCredits([summary(0)] + tickets, now: now).expiresAt)
        XCTAssertNil(QuotaDisplayFormatter.resetCredits([summary(2)], now: now).expiresAt)
        XCTAssertNil(QuotaDisplayFormatter.resetCredits([summary(2)] + tickets, now: now.addingTimeInterval(7200)).expiresAt)
        XCTAssertNil(QuotaDisplayFormatter.resetCredits([], now: now).count)
        XCTAssertEqual(QuotaDisplayFormatter.ticketExpiry(nil), "—")
    }

    func testClaudeResetTicketsPreservePublishedCountsRegardlessOfLocalDates() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let summary = RawQuotaItem(
            id: "rateLimitResetCredits", originalName: "tickets", used: nil,
            remaining: SourceValue(value: 20, rawText: "20", unit: "credits"),
            percentage: .missing(meaning: .remaining), resetsAt: nil,
            sourceFields: ["item": "cedar_ember"]
        )
        func grant(_ id: String, count: Decimal, expiry: TimeInterval?, start: TimeInterval? = nil) -> RawQuotaItem {
            var fields = ["item": "cedar_ember.grant", "paused": "true", "usable_now": "false"]
            if let start {
                let formatter = ISO8601DateFormatter()
                formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                fields["starts_at"] = formatter.string(from: now.addingTimeInterval(start))
            }
            return RawQuotaItem(
                id: RawQuotaID(rawValue: "rateLimitResetCredit.\(id)"), originalName: id, used: nil,
                remaining: SourceValue(value: count, rawText: "\(count)", unit: "credits"),
                percentage: .missing(meaning: .remaining), resetsAt: expiry.map { now.addingTimeInterval($0) },
                sourceFields: fields
            )
        }
        let grants = [
            grant("spent", count: 0, expiry: 100),
            grant("expired", count: 9, expiry: 0),
            grant("future", count: 8, expiry: 7200, start: 1),
            grant("active", count: 2, expiry: 3600, start: 0),
            grant("undated", count: 1, expiry: nil),
        ]
        let rows = [summary] + grants
        let result = QuotaDisplayFormatter.resetCredits(rows, now: now)
        XCTAssertEqual(result.count, 20)
        XCTAssertEqual(result.expiresAt, now.addingTimeInterval(3600))
        XCTAssertEqual(QuotaDisplayFormatter.resetCredits(rows, now: now.addingTimeInterval(1)).count, 20)
        let expired = QuotaDisplayFormatter.resetCredits(rows, now: now.addingTimeInterval(7200))
        XCTAssertEqual(expired.count, 20)
        XCTAssertNil(expired.expiresAt)
        XCTAssertEqual(QuotaDisplayFormatter.resetCredits([summary], now: now).count, 20)
        XCTAssertNil(QuotaDisplayFormatter.resetCredits([], now: now).count)
        XCTAssertTrue(QuotaDisplayFormatter.displayedQuotas(rows, providerID: .claude).isEmpty)
        let extra = RawQuotaItem(id: "extra", originalName: "extra_usage", used: nil, remaining: nil,
                                 percentage: .missing(meaning: .used), resetsAt: nil)
        XCTAssertEqual(QuotaDisplayFormatter.displayedQuotas(rows + [extra], providerID: .claude), [extra])
    }

    func testClaudeRowsPairUsageWithTicketsAndShowFiveHourOnlyWhenProvided() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func usage(_ name: String) -> RawQuotaItem {
            RawQuotaItem(id: RawQuotaID(rawValue: name), originalName: name, used: nil, remaining: nil,
                         percentage: .missing(meaning: .used), resetsAt: nil)
        }
        let quotas = [usage("five_hour"), usage("session"), usage("weekly_all"), usage("weekly_scoped.Fable")]
        let rows = QuotaDisplayFormatter.claudeQuotaRows(quotas, isFresh: false, now: now)
        XCTAssertEqual(rows.map(\.usage.originalName), ["five_hour", "weekly_all", "weekly_scoped.Fable"])
        // Five-hour has no tickets; a stale weekly row keeps a "—" ticket column; Fable shows none without Fable grants.
        XCTAssertNil(rows[0].tickets)
        XCTAssertNotNil(rows[1].tickets)
        XCTAssertNil(rows[1].tickets?.count)
        XCTAssertNil(rows[2].tickets)
        XCTAssertEqual(QuotaDisplayFormatter.name(for: rows[2].usage, locale: Locale(identifier: "ko_KR")), "Fable")
        // An account without the five-hour limit omits it at the source, so no row appears.
        let withoutFiveHour = QuotaDisplayFormatter.claudeQuotaRows(Array(quotas.dropFirst(2)), isFresh: false, now: now)
        XCTAssertEqual(withoutFiveHour.map(\.usage.originalName), ["weekly_all", "weekly_scoped.Fable"])
    }

    func testClaudeResetTicketsNeverDisplayRetainedCountsAsCurrent() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let summary = RawQuotaItem(
            id: "rateLimitResetCredits", originalName: "tickets", used: nil,
            remaining: SourceValue(value: 2, rawText: "2", unit: "credits"),
            percentage: .missing(meaning: .remaining), resetsAt: nil,
            sourceFields: ["item": "cedar_ember"]
        )
        XCTAssertEqual(QuotaDisplayFormatter.claudeResetCredits(
            [summary], scope: .weekly, isFresh: true, now: now
        )?.count, 2)
        let stale = QuotaDisplayFormatter.claudeResetCredits([summary], scope: .weekly, isFresh: false, now: now)
        XCTAssertNotNil(stale)
        XCTAssertNil(stale?.count)
        XCTAssertNil(stale?.expiresAt)
    }

    func testClaudeResetTicketsSplitBetweenWeeklyAndFable() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let weekly = RawQuotaItem(id: "weekly", originalName: "weekly_all", used: nil, remaining: nil,
                                  percentage: .missing(meaning: .used), resetsAt: nil)
        let fable = RawQuotaItem(id: "fable", originalName: "weekly_scoped.Fable", used: nil, remaining: nil,
                                 percentage: .missing(meaning: .used), resetsAt: nil)
        let summary = RawQuotaItem(
            id: "rateLimitResetCredits", originalName: "tickets", used: nil,
            remaining: SourceValue(value: 2, rawText: "2", unit: "credits"),
            percentage: .missing(meaning: .remaining), resetsAt: nil,
            sourceFields: ["item": "cedar_ember"]
        )
        func grant(_ id: String, clears: String, expiry: TimeInterval) -> RawQuotaItem {
            RawQuotaItem(
                id: RawQuotaID(rawValue: "rateLimitResetCredit.\(id)"), originalName: id, used: nil,
                remaining: SourceValue(value: 1, rawText: "1", unit: "credits"),
                percentage: .missing(meaning: .remaining), resetsAt: now.addingTimeInterval(expiry),
                sourceFields: ["item": "cedar_ember.grant", "clears": clears]
            )
        }
        // Shapes observed on 2026-11-15: a weekly reset clears both limits, a Fable reset only the scoped one.
        let quotas = [
            weekly, fable, summary,
            grant("full-reset-2611", clears: "seven_day,seven_day_overage_included", expiry: 3600),
            grant("launch-2610-fable", clears: "seven_day_overage_included", expiry: 7200),
        ]
        let rows = QuotaDisplayFormatter.claudeQuotaRows(quotas, isFresh: true, now: now)
        XCTAssertEqual(rows.map(\.usage.id), [weekly.id, fable.id])
        XCTAssertEqual(rows[0].tickets, .init(count: 1, expiresAt: now.addingTimeInterval(3600)))
        XCTAssertEqual(rows[1].tickets, .init(count: 1, expiresAt: now.addingTimeInterval(7200)))
        XCTAssertNil(QuotaDisplayFormatter.claudeResetCredits(
            Array(quotas.dropLast()), scope: .scoped, isFresh: true, now: now))
        // An expired Fable grant leaves the Fable row and is still carved out of the weekly summary.
        let later = now.addingTimeInterval(7200)
        XCTAssertNil(QuotaDisplayFormatter.claudeResetCredits(quotas, scope: .scoped, isFresh: true, now: later))
        XCTAssertEqual(QuotaDisplayFormatter.claudeResetCredits(quotas, scope: .weekly, isFresh: true, now: later)?.count, 1)
        // weekly_all and seven_day are aliases: only one weekly row.
        let alias = RawQuotaItem(id: "seven", originalName: "seven_day", used: nil, remaining: nil,
                                 percentage: .missing(meaning: .used), resetsAt: nil)
        XCTAssertEqual(QuotaDisplayFormatter.claudeQuotaRows(quotas + [alias], isFresh: true, now: now).map(\.usage.id),
                       [weekly.id, fable.id])
    }

    func testClaudeResetTicketsNeverBecomeRepresentativeUsageQuotas() async {
        let usage = makeSnapshot(providerID: .claude, percentage: 24)
        let ticket = RawQuotaItem(
            id: "rateLimitResetCredits", originalName: "tickets", used: nil,
            remaining: SourceValue(value: 2, rawText: "2", unit: "credits"),
            percentage: .missing(meaning: .remaining), resetsAt: nil,
            sourceFields: ["item": "cedar_ember"]
        )
        let snapshot = ProviderSnapshot(
            providerID: .claude, source: usage.source, quotas: [ticket] + usage.quotas,
            refreshedAt: usage.refreshedAt
        )
        let credentials = InMemoryCredentialStore()
        let model = AppModel(
            adapters: [TestAppAdapter(id: .claude, results: [.success(snapshot)])],
            credentialStore: credentials, preferencesStore: MemoryPreferencesStore(),
            context: makeContext(credentials: credentials)
        )
        model.ensureStarted()
        let loaded = await eventually { model.states[.claude]?.snapshot != nil }
        XCTAssertTrue(loaded)
        XCTAssertEqual(model.quotas(for: .claude), usage.quotas)
        XCTAssertEqual(model.menuValue(for: model.preference(for: .claude)), "76%")
        await model.stop()
    }

    func testMenuBarFlagsSelectedQuotaWhoseResetIsImminent() async {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func quota(
            _ name: String,
            used: Decimal = 40,
            resetIn seconds: TimeInterval?,
            fields: [String: String] = [:]
        ) -> RawQuotaItem {
            RawQuotaItem(
                id: RawQuotaID(rawValue: name), originalName: name, used: nil, remaining: nil,
                percentage: SourcePercentage(
                    value: used, rawText: NSDecimalNumber(decimal: used).stringValue, meaning: .used
                ),
                resetsAt: seconds.map { now.addingTimeInterval($0) },
                sourceFields: fields
            )
        }
        func imminent(_ quota: RawQuotaItem) -> Bool {
            QuotaDisplayFormatter.isResetImminent(quota, now: now)
        }

        XCTAssertTrue(imminent(quota("five_hour", resetIn: 3_600)))
        XCTAssertFalse(imminent(quota("five_hour", resetIn: 3_601)))
        XCTAssertTrue(imminent(quota("seven_day", resetIn: 86_400)))
        XCTAssertFalse(imminent(quota("seven_day", resetIn: 86_401)))
        XCTAssertTrue(imminent(quota("pro.weekly", resetIn: 600)))
        XCTAssertFalse(imminent(quota("five_hour", used: 100, resetIn: 600)), "Nothing left to use")
        XCTAssertFalse(imminent(quota("five_hour", used: 99.6, resetIn: 600)), "Displayed as 0%")
        XCTAssertTrue(imminent(quota("five_hour", used: 99.5, resetIn: 600)), "Displayed as 1%")
        XCTAssertFalse(imminent(quota("weekly_scoped.Fable", resetIn: 600)), "Not named Weekly")
        XCTAssertFalse(imminent(quota("five_hour", resetIn: 0)), "Reset already pending")
        XCTAssertFalse(imminent(quota("five_hour", resetIn: nil)))
        XCTAssertFalse(imminent(quota("pro.monthly", resetIn: 600)), "Unknown window")
        XCTAssertTrue(imminent(quota(
            "codex.primary", resetIn: 1_800,
            fields: ["limitId": "codex", "window": "primary", "windowDurationMins": "300"]
        )))
        XCTAssertFalse(imminent(quota(
            "codex.secondary", resetIn: 2 * 86_400,
            fields: ["limitId": "codex", "window": "secondary", "windowDurationMins": "10080"]
        )))

        let source = makeSnapshot(providerID: .claude, percentage: 0).source
        let snapshot = ProviderSnapshot(
            providerID: .claude, source: source,
            quotas: [quota("five_hour", resetIn: 1_800), quota("seven_day", resetIn: 3 * 86_400)],
            refreshedAt: now
        )
        let credentials = InMemoryCredentialStore()
        let model = AppModel(
            adapters: [TestAppAdapter(id: .claude, results: [.success(snapshot)])],
            credentialStore: credentials, preferencesStore: MemoryPreferencesStore(),
            context: makeContext(credentials: credentials)
        )
        model.ensureStarted()
        let loaded = await eventually { model.states[.claude]?.snapshot != nil }
        XCTAssertTrue(loaded)
        // Settings offers the five-hour limit as a representative choice when the source returns it.
        XCTAssertEqual(model.quotas(for: .claude).map(\.originalName), ["five_hour", "seven_day"])
        let resetSoon = CodexAccountPresentation.localized("state.reset_soon", locale: model.locale)
        func claudeItem() -> MenuBarSummaryItem? {
            model.menuBarSummaryItems(now: now).first { $0.providerID == .claude }
        }

        var preference = model.preference(for: .claude)
        preference.representativeQuotaID = "seven_day"
        model.updatePreference(preference)
        XCTAssertEqual(claudeItem(), MenuBarSummaryItem(providerID: .claude, text: "60%"))
        XCTAssertFalse(model.menuBarLabelText(now: now).contains(resetSoon))

        preference.representativeQuotaID = "five_hour"
        model.updatePreference(preference)
        XCTAssertEqual(
            claudeItem(),
            MenuBarSummaryItem(providerID: .claude, text: "60%", isResetImminent: true)
        )
        XCTAssertTrue(model.menuBarLabelText(now: now).contains("Claude 60% (\(resetSoon))"))

        // Without a choice the weekly limit is the default, even when a five-hour limit comes first.
        preference.representativeQuotaID = nil
        model.updatePreference(preference)
        XCTAssertEqual(claudeItem(), MenuBarSummaryItem(providerID: .claude, text: "60%"))

        let plain = MenuBarSummaryRenderer.compose(
            summaryItems: [MenuBarSummaryItem(providerID: .claude, text: "60%")]
        )
        let flagged = MenuBarSummaryRenderer.compose(
            summaryItems: [MenuBarSummaryItem(providerID: .claude, text: "60%", isResetImminent: true)]
        )
        XCTAssertEqual(flagged?.isTemplate, true)
        XCTAssertGreaterThan(flagged?.size.width ?? 0, plain?.size.width ?? 0)
        await model.stop()
    }

    func testResetTicketExpirationUsesSelectedLocaleAndTimeZone() {
        let date = ISO8601DateFormatter().date(from: "2030-10-23T18:00:00Z")!
        let korean = QuotaDisplayFormatter.ticketExpiry(
            date, locale: Locale(identifier: "ko_KR"), timeZone: TimeZone(identifier: "Asia/Seoul")!
        )
        let english = QuotaDisplayFormatter.ticketExpiry(
            date, locale: Locale(identifier: "en_US"), timeZone: TimeZone(secondsFromGMT: 0)!
        )
        XCTAssertTrue(korean.contains("24"), korean)
        XCTAssertTrue(korean.contains("3:00"), korean)
        XCTAssertTrue(english.contains("23"), english)
        XCTAssertTrue(english.contains("18:00"), english)
        XCTAssertNotEqual(korean, english)
    }

    func testFreshnessUsesLastSuccessAndMinuteBoundaries() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        for (seconds, en, ko) in [(0.0, "now", "방금"), (59, "now", "방금"), (60, "1m ago", "1분 전"),
                                  (179, "2m ago", "2분 전"), (3600, "60m ago", "60분 전"), (-1, "now", "방금")] {
            let date = now.addingTimeInterval(-seconds)
            XCTAssertEqual(QuotaDisplayFormatter.refreshAge(date, now: now, locale: Locale(identifier: "en")), en)
            XCTAssertEqual(QuotaDisplayFormatter.refreshAge(date, now: now, locale: Locale(identifier: "ko")), ko)
        }
        XCTAssertEqual(QuotaDisplayFormatter.refreshAge(nil, now: now), "—")
    }

    func testAccountIdentityUsesEmailAndPlanWithoutAlias() {
        let account = ProviderAccountSnapshot(sourceID: "codex.primary", quotas: [], accountEmail: "work@example.com", plan: "pro")
        XCTAssertEqual(CodexAccountPresentation.identity(for: account, locale: Locale(identifier: "en")), "work@example.com · pro")
    }
    func testRepresentativeQuotaRequiresExplicitSelection() async throws {
        let snapshot = makeSnapshot(providerID: .claude, percentage: 37.5)
        let adapter = TestAppAdapter(id: .claude, results: [.success(snapshot)])
        let preferences = MemoryPreferencesStore()
        let credentials = InMemoryCredentialStore()
        let model = AppModel(
            adapters: [adapter],
            credentialStore: credentials,
            preferencesStore: preferences,
            context: makeContext(credentials: credentials)
        )

        model.ensureStarted()
        let becameFresh = await eventually {
            if case .fresh = model.states[.claude] { return true }
            return false
        }
        XCTAssertTrue(becameFresh)
        var preference = model.preference(for: .claude)
        XCTAssertEqual(model.menuValue(for: preference), "63%")

        preference.representativeQuotaID = "primary"
        model.updatePreference(preference)
        XCTAssertEqual(model.menuValue(for: preference), "63%")

        preference.representativeQuotaID = "vanished"
        model.updatePreference(preference)
        XCTAssertEqual(model.menuValue(for: preference), "—")
        await model.stop()
    }

    func testMenuValueFallsBackToPopupQuotaWhenUnselected() async throws {
        let snapshot = ProviderSnapshot(
            providerID: .codex,
            source: ProviderSourceDescriptor(
                id: "test.codex",
                name: "Test source",
                kind: .officialAPI,
                credentialOwnership: .tokenTank,
                documentationURL: nil,
                detail: "Test source"
            ),
            quotas: [
                RawQuotaItem(
                    id: "codex.primary",
                    originalName: "Codex",
                    used: SourceValue(value: 37.5, rawText: "37.5", unit: "%"),
                    remaining: nil,
                    percentage: SourcePercentage(value: 37.5, rawText: "37.5", meaning: .used),
                    resetsAt: nil,
                    sourceFields: ["limitId": "codex", "window": "primary", "windowDurationMins": "10080"]
                ),
            ],
            refreshedAt: Date()
        )
        let credentials = InMemoryCredentialStore()
        let model = AppModel(
            adapters: [TestAppAdapter(id: .codex, results: [.success(snapshot)])],
            credentialStore: credentials,
            preferencesStore: MemoryPreferencesStore(),
            context: makeContext(credentials: credentials)
        )
        model.ensureStarted()
        let becameFresh = await eventually {
            if case .fresh = model.states[.codex] { return true }
            return false
        }
        XCTAssertTrue(becameFresh)
        XCTAssertEqual(model.menuValue(for: model.preference(for: .codex)), "63%")
        await model.stop()
    }

    func testMenuValueShowsIntegerRemainingPercentageOnly() async throws {
        let usedPercent = makeSnapshot(providerID: .codex, percentage: 37.5)
        let remainingPercent = makeSnapshot(
            providerID: .claude,
            percentage: 18,
            percentageMeaning: .remaining
        )
        let missingPercent = makeSnapshot(
            providerID: .grok,
            used: SourceValue(value: 10, rawText: "10", unit: "tokens")
        )
        let credentials = InMemoryCredentialStore()
        let model = AppModel(
            adapters: [
                TestAppAdapter(id: .codex, results: [.success(usedPercent)]),
                TestAppAdapter(id: .claude, results: [.success(remainingPercent)]),
                TestAppAdapter(id: .grok, results: [.success(missingPercent)]),
            ],
            credentialStore: credentials,
            preferencesStore: MemoryPreferencesStore(),
            context: makeContext(credentials: credentials)
        )

        model.ensureStarted()
        let allFresh = await eventually {
            if case .fresh = model.states[.codex],
               case .fresh = model.states[.claude],
               case .fresh = model.states[.grok] {
                return true
            }
            return false
        }
        XCTAssertTrue(allFresh)

        var codexPreference = model.preference(for: .codex)
        codexPreference.representativeQuotaID = "primary"
        model.updatePreference(codexPreference)
        XCTAssertEqual(model.menuValue(for: codexPreference), "63%")

        var claudePreference = model.preference(for: .claude)
        claudePreference.representativeQuotaID = "primary"
        model.updatePreference(claudePreference)
        XCTAssertEqual(model.menuValue(for: claudePreference), "18%")

        var grokPreference = model.preference(for: .grok)
        grokPreference.representativeQuotaID = "primary"
        model.updatePreference(grokPreference)
        XCTAssertEqual(model.menuValue(for: grokPreference), "—")
        let withSymbols = model.menuBarSummaryItems()
        model.setShowsMenuBarPercentSign(false)
        XCTAssertEqual(model.menuBarSummaryItems().map(\.text), ["63", "18", "—", "—", "—", "—"])
        XCTAssertEqual(model.menuValue(for: claudePreference), "18%")
        XCTAssertFalse(model.menuBarLabelText(forDisplay: true).contains("%"))
        XCTAssertTrue(model.menuBarLabelText().contains("18%"))
        model.setShowsMenuBarPercentSign(true)
        XCTAssertEqual(model.menuBarSummaryItems(), withSymbols)

        await model.stop()
    }

    func testPercentSignTogglePreservesZeroFullAndMissingValues() async {
        let credentials = InMemoryCredentialStore()
        let model = AppModel(
            adapters: [
                TestAppAdapter(id: .codex, results: [.success(makeSnapshot(providerID: .codex, percentage: 100))]),
                TestAppAdapter(id: .claude, results: [.success(makeSnapshot(providerID: .claude, percentage: 0))]),
            ],
            credentialStore: credentials,
            preferencesStore: MemoryPreferencesStore(),
            context: makeContext(credentials: credentials)
        )
        model.ensureStarted()
        let loaded = await eventually {
            if case .fresh = model.states[.codex], case .fresh = model.states[.claude] { return true }
            return false
        }
        XCTAssertTrue(loaded)
        model.setShowsMenuBarPercentSign(false)
        XCTAssertEqual(model.menuBarSummaryItems().map(\.text), ["0", "100", "—", "—", "—", "—"])
        XCTAssertEqual(model.menuValue(for: model.preference(for: .codex)), "0%")
        XCTAssertEqual(model.menuValue(for: model.preference(for: .claude)), "100%")
        model.setShowsMenuBarPercentSign(true)
        XCTAssertEqual(model.menuBarSummaryItems().map(\.text), ["0%", "100%", "—", "—", "—", "—"])
        await model.stop()
    }
    func testMenuBarLabelJoinsEveryVisibleProvider() async throws {
        let credentials = InMemoryCredentialStore()
        let model = AppModel(
            adapters: [],
            credentialStore: credentials,
            preferencesStore: MemoryPreferencesStore(),
            context: makeContext(credentials: credentials)
        )

        XCTAssertEqual(model.menuBarLabelText(), "Codex —  Claude —  Grok —  Cursor —  Doubao —  Antigravity —")

        var cursor = model.preference(for: .cursor)
        cursor.isVisible = false
        model.updatePreference(cursor)
        var claude = model.preference(for: .claude)
        claude.representativeQuotaID = "primary"
        model.updatePreference(claude)
        XCTAssertEqual(model.menuBarLabelText(), "Codex —  Claude —  Grok —  Doubao —  Antigravity —")

        await model.stop()
    }
    func testUsageWindowFollowsSettingsProviderOrder() async throws {
        let credentials = InMemoryCredentialStore()
        let model = AppModel(
            adapters: [],
            credentialStore: credentials,
            preferencesStore: MemoryPreferencesStore(),
            context: makeContext(credentials: credentials)
        )

        model.move(.grok, offset: -1)
        model.move(.grok, offset: -1)
        var cursor = model.preference(for: .cursor)
        cursor.isVisible = false
        model.updatePreference(cursor)

        XCTAssertEqual(model.visibleProviderIDs, [.grok, .codex, .claude, .doubao, .antigravity])
        XCTAssertEqual(model.menuBarLabelText(), "Grok —  Codex —  Claude —  Doubao —  Antigravity —")

        await model.stop()
    }
    func testCodexMenuUsesIndependentAccountValuesInStableSourceOrder() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let primary = makeSnapshot(providerID: .codex, percentage: 26)
        let secondary = makeSnapshot(providerID: .codex, percentage: 2)
        let snapshot = ProviderSnapshot(
            providerID: .codex,
            source: primary.source,
            accounts: [
                ProviderAccountSnapshot(
                    sourceID: CodexAccountSource.secondary.id,
                    quotas: secondary.quotas,
                    refreshedAt: now,
                    accountEmail: "personal@example.com",
                    plan: "Plus"
                ),
                ProviderAccountSnapshot(
                    sourceID: CodexAccountSource.primary.id,
                    quotas: primary.quotas,
                    refreshedAt: now,
                    accountEmail: "work@example.com",
                    plan: "Plus"
                ),
            ],
            refreshedAt: now
        )
        let credentials = InMemoryCredentialStore()
        let model = AppModel(
            adapters: [TestAppAdapter(id: .codex, results: [.success(snapshot)])],
            credentialStore: credentials,
            preferencesStore: MemoryPreferencesStore(),
            context: makeContext(credentials: credentials)
        )

        model.ensureStarted()
        let becameFresh = await eventually {
            if case .fresh = model.states[.codex] { return true }
            return false
        }
        XCTAssertTrue(becameFresh)

        var preference = model.preference(for: .codex)
        preference.representativeQuotaID = "primary"
        model.updatePreference(preference)

        let values = model.codexMenuValues(for: preference)
        XCTAssertEqual(values.map(\.sourceID), [
            CodexAccountSource.primary.id,
            CodexAccountSource.secondary.id,
        ])
        XCTAssertEqual(values.map(\.value), ["74%", "98%"])
        XCTAssertEqual(model.menuValue(for: preference), "74%")
        XCTAssertTrue(model.menuBarLabelText().hasPrefix("Codex 74% · 98%"))
        XCTAssertEqual(model.menuBarSummaryItems().first?.text, "74% · 98%")
        XCTAssertFalse(model.menuBarLabelText().contains("172%"))
        model.setShowsMenuBarPercentSign(false)
        XCTAssertEqual(model.menuBarSummaryItems().first?.text, "74 · 98")
        XCTAssertTrue(model.menuBarLabelText(forDisplay: true).hasPrefix("Codex 74 · 98"))
        XCTAssertTrue(model.menuBarLabelText().hasPrefix("Codex 74% · 98%"))
        XCTAssertEqual(model.codexMenuValues(for: preference).map(\.value), ["74%", "98%"])
        model.setShowsMenuBarPercentSign(true)
        XCTAssertEqual(model.menuBarSummaryItems().first?.text, "74% · 98%")

        await model.stop()
    }

    func testCodexAccountsCanBeTurnedOffAndOnInSettings() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let primary = makeSnapshot(providerID: .codex, percentage: 26)
        let secondary = makeSnapshot(providerID: .codex, percentage: 2)
        let snapshot = ProviderSnapshot(
            providerID: .codex,
            source: primary.source,
            accounts: [
                ProviderAccountSnapshot(
                    sourceID: CodexAccountSource.primary.id,
                    quotas: primary.quotas,
                    refreshedAt: now,
                    accountEmail: "work@example.com"
                ),
                ProviderAccountSnapshot(
                    sourceID: CodexAccountSource.secondary.id,
                    quotas: secondary.quotas,
                    refreshedAt: now,
                    accountEmail: "personal@example.com"
                ),
            ],
            refreshedAt: now
        )
        let disabledSecondary = DisabledAccount(
            providerID: .codex,
            sourceID: CodexAccountSource.secondary.id,
            accountEmail: "personal@example.com"
        )
        let preferences = MemoryPreferencesStore(UserPreferences(disabledAccounts: [disabledSecondary]))
        let adapter = TestAppAdapter(id: .codex, results: [.success(snapshot), .success(snapshot)])
        let credentials = InMemoryCredentialStore()
        let model = AppModel(
            adapters: [adapter],
            credentialStore: credentials,
            preferencesStore: preferences,
            context: makeContext(credentials: credentials)
        )

        model.ensureStarted()
        let becameFresh = await eventually {
            if case .fresh = model.states[.codex] { return true }
            return false
        }
        XCTAssertTrue(becameFresh)
        let firstDisabled = await adapter.disabledAccountValues
        XCTAssertEqual(firstDisabled, [[CodexAccountSource.secondary.id]])
        let codex = model.preference(for: .codex)
        XCTAssertEqual(model.codexMenuValues(for: codex).map(\.sourceID), [CodexAccountSource.primary.id])
        XCTAssertEqual(
            model.accountToggles(for: .codex),
            [
                AccountToggle(
                    sourceID: CodexAccountSource.primary.id,
                    label: "work@example.com",
                    isEnabled: true,
                    canToggle: false
                ),
                AccountToggle(
                    sourceID: CodexAccountSource.secondary.id,
                    label: "personal@example.com",
                    isEnabled: false,
                    canToggle: true,
                    canRemove: true,
                    directoryName: ".codex-secondary"
                ),
            ]
        )
        XCTAssertTrue(model.accountToggles(for: .grok).isEmpty)

        model.setAccountEnabled(false, providerID: .codex, sourceID: CodexAccountSource.primary.id)
        XCTAssertEqual(model.preferences.disabledAccounts, [disabledSecondary])

        model.setAccountEnabled(true, providerID: .codex, sourceID: CodexAccountSource.secondary.id)
        XCTAssertTrue(model.preferences.disabledAccounts.isEmpty)
        XCTAssertEqual(model.codexMenuValues(for: codex).count, 2)
        let refreshedWithBoth = await eventually { await adapter.fetchCount == 2 }
        XCTAssertTrue(refreshedWithBoth)
        let disabledValues = await adapter.disabledAccountValues
        XCTAssertEqual(disabledValues.last, [])

        model.setAccountEnabled(false, providerID: .codex, sourceID: CodexAccountSource.secondary.id)
        XCTAssertEqual(model.codexMenuValues(for: codex).map(\.sourceID), [CodexAccountSource.primary.id])
        await model.stop()
        let saved = await preferences.load()
        XCTAssertEqual(saved.disabledAccounts, [disabledSecondary])
    }

    func testDisabledAccountStaysListedWithoutCollectedAccounts() async throws {
        let work = DisabledAccount(
            providerID: .claude,
            sourceID: "claude.oauth.claude-work",
            accountEmail: "work@example.com"
        )
        let preferences = MemoryPreferencesStore(UserPreferences(disabledAccounts: [work]))
        let model = AppModel(
            adapters: [],
            credentialStore: InMemoryCredentialStore(),
            preferencesStore: preferences,
            context: makeContext(credentials: InMemoryCredentialStore())
        )
        model.ensureStarted()
        let loaded = await eventually { model.preferences.disabledAccounts == [work] }
        XCTAssertTrue(loaded)

        XCTAssertEqual(model.accountToggles(for: .claude), [
            AccountToggle(
                sourceID: work.sourceID,
                label: "work@example.com",
                isEnabled: false,
                canToggle: true,
                canRemove: true,
                directoryName: ".claude-work"
            ),
        ])
        model.setAccountEnabled(true, providerID: .claude, sourceID: work.sourceID)
        XCTAssertTrue(model.preferences.disabledAccounts.isEmpty)
        XCTAssertTrue(model.accountToggles(for: .claude).isEmpty)
        await model.stop()
    }

    func testHiddenProviderLeavesUsageWindowAndCollectionUntilShownAgain() async throws {
        var hiddenClaude = UserPreferences()
        hiddenClaude.providers = hiddenClaude.providers.map {
            var preference = $0
            preference.isVisible = $0.providerID != .claude
            return preference
        }
        let codex = TestAppAdapter(id: .codex, results: [.success(makeSnapshot(providerID: .codex, percentage: 10))])
        let claude = TestAppAdapter(id: .claude, results: [.success(makeSnapshot(providerID: .claude, percentage: 20))])
        let credentials = InMemoryCredentialStore()
        let model = AppModel(
            adapters: [codex, claude],
            credentialStore: credentials,
            preferencesStore: MemoryPreferencesStore(hiddenClaude),
            context: makeContext(credentials: credentials)
        )

        model.ensureStarted()
        let codexFetched = await eventually { await codex.fetchCount == 1 }
        XCTAssertTrue(codexFetched)
        XCTAssertFalse(model.visibleProviderIDs.contains(.claude))
        model.refresh(.claude)
        model.refreshAll()
        for _ in 0..<50 { await Task.yield() }
        let hiddenFetches = await claude.fetchCount
        XCTAssertEqual(hiddenFetches, 0)

        var shown = model.preference(for: .claude)
        shown.isVisible = true
        model.updatePreference(shown)
        XCTAssertTrue(model.visibleProviderIDs.contains(.claude))
        let claudeFetched = await eventually { await claude.fetchCount == 1 }
        XCTAssertTrue(claudeFetched)
        await model.stop()
    }

    func testManagedAccountsCanBeRemovedRestoredAndSignedIn() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let quotas = makeSnapshot(providerID: .codex, percentage: 10).quotas
        let snapshot = ProviderSnapshot(
            providerID: .codex,
            source: makeSnapshot(providerID: .codex).source,
            accounts: [
                ProviderAccountSnapshot(sourceID: CodexAccountSource.primary.id, quotas: quotas, refreshedAt: now, accountEmail: "main@example.com"),
                ProviderAccountSnapshot(sourceID: "codex.home.work", quotas: quotas, refreshedAt: now, accountEmail: "work@example.com"),
            ],
            refreshedAt: now
        )
        let adapter = TestAppAdapter(id: .codex, results: Array(repeating: .success(snapshot), count: 4))
        let signIn = TestAccountSignInService()
        let preferences = MemoryPreferencesStore()
        let credentials = InMemoryCredentialStore()
        let model = AppModel(
            adapters: [adapter],
            credentialStore: credentials,
            preferencesStore: preferences,
            context: makeContext(credentials: credentials),
            accountSignInService: signIn
        )
        model.ensureStarted()
        let loaded = await eventually { model.accountToggles(for: .codex).count == 2 }
        XCTAssertTrue(loaded)
        let toggles = model.accountToggles(for: .codex)
        XCTAssertEqual(toggles.map(\.canRemove), [false, true])
        XCTAssertEqual(toggles.map(\.directoryName), [nil, ".codex-work"])

        model.removeAccount(providerID: .codex, sourceID: CodexAccountSource.primary.id)
        XCTAssertTrue(model.preferences.removedAccountSourceIDs.isEmpty)
        model.removeAccount(providerID: .codex, sourceID: "codex.home.work")
        XCTAssertEqual(model.preferences.removedAccountSourceIDs, ["codex.home.work"])
        let remaining = model.accountToggles(for: .codex)
        XCTAssertEqual(remaining.map(\.sourceID), [CodexAccountSource.primary.id])
        XCTAssertEqual(remaining.map(\.canToggle), [false])
        XCTAssertEqual(remaining.map(\.canRemove), [false])
        XCTAssertEqual(model.codexAccounts().map(\.sourceID), [CodexAccountSource.primary.id])

        let invalidName = await model.addAccount(providerID: .codex, name: "Work!")
        XCTAssertEqual(invalidName, .invalidName)
        let unsupported = await model.addAccount(providerID: .grok, name: "work")
        XCTAssertEqual(unsupported, .invalidName)
        signIn.setState(.inUse)
        let inUse = await model.addAccount(providerID: .codex, name: "work")
        XCTAssertEqual(inUse, .folderInUse)

        signIn.setState(.signedIn)
        let restored = await model.addAccount(providerID: .codex, name: " WORK ")
        XCTAssertEqual(restored, .restored)
        XCTAssertTrue(model.preferences.removedAccountSourceIDs.isEmpty)
        let recollected = await eventually { await adapter.fetchCount == 2 }
        XCTAssertTrue(recollected)
        let lastExcluded = await adapter.disabledAccountValues.last
        XCTAssertEqual(lastExcluded, [])
        let alreadyAdded = await model.addAccount(providerID: .codex, name: "work")
        XCTAssertEqual(alreadyAdded, .alreadyAdded)

        signIn.setState(.missing)
        let started = await model.addAccount(providerID: .codex, name: "new")
        XCTAssertEqual(started, .signInStarted)
        XCTAssertEqual(signIn.startedSourceIDs, ["codex.home.new"])
        XCTAssertEqual(model.pendingSignIns.map(\.sourceID), ["codex.home.new"])
        signIn.finishSignIn()
        let signedIn = await eventually { await adapter.fetchCount == 3 }
        XCTAssertTrue(signedIn)
        let flagged = await eventually {
            model.pendingSignIns.isEmpty && model.duplicateSignIns.map(\.sourceID) == ["codex.home.new"]
        }
        XCTAssertTrue(flagged, "a sign-in the collection did not list is the same account as a listed one")

        signIn.setState(.signedIn)
        let again = await model.addAccount(providerID: .codex, name: "new")
        XCTAssertEqual(again, .signInStarted, "an unlisted signed-in folder can be signed in again")
        XCTAssertEqual(signIn.startedSourceIDs, ["codex.home.new", "codex.home.new"])
        XCTAssertTrue(model.duplicateSignIns.isEmpty)
        model.cancelSignIn(sourceID: "codex.home.new")
        signIn.setState(.missing)

        let later = await model.addAccount(providerID: .codex, name: "later")
        XCTAssertEqual(later, .signInStarted)
        model.cancelSignIn(sourceID: "codex.home.later")
        XCTAssertTrue(model.pendingSignIns.isEmpty)
        signIn.finishSignIn()
        for _ in 0..<50 { await Task.yield() }
        let fetchesAfterCancel = await adapter.fetchCount
        XCTAssertEqual(fetchesAfterCancel, 3)

        signIn.failsToStart = true
        let failed = await model.addAccount(providerID: .codex, name: "other")
        XCTAssertEqual(failed, .signInFailed)
        await model.stop()
        let saved = await preferences.load()
        XCTAssertTrue(saved.removedAccountSourceIDs.isEmpty)
    }

    func testAccountDirectoriesMatchDiscoveredSourceIDs() {
        XCTAssertEqual(AccountDirectory(providerID: .codex, name: "secondary")?.sourceID, CodexAccountSource.secondary.id)
        XCTAssertEqual(AccountDirectory(providerID: .claude, name: "Work")?.sourceID, "claude.oauth.claude-work")
        XCTAssertEqual(AccountDirectory(providerID: .claude, name: "work")?.directoryName, ".claude-work")
        XCTAssertNil(AccountDirectory(providerID: .claude, name: String(repeating: "a", count: 58)))
        XCTAssertNotNil(AccountDirectory(providerID: .codex, name: String(repeating: "a", count: 58)))
        XCTAssertNil(AccountDirectory(providerID: .codex, name: "a/b"))
        XCTAssertNil(AccountDirectory(providerID: .codex, sourceID: CodexAccountSource.primary.id))
        XCTAssertNil(AccountDirectory(providerID: .codex, sourceID: "codex.env.1234abcd"))
        XCTAssertNil(AccountDirectory(providerID: .claude, sourceID: ClaudeAccount.defaultSourceID))
        XCTAssertNil(AccountDirectory(providerID: .claude, sourceID: "claude.oauth.dir-1234abcd"))
        XCTAssertEqual(AccountDirectory(providerID: .claude, sourceID: "claude.oauth.claude-work")?.name, "work")
        XCTAssertEqual(AccountDirectory(providerID: .antigravity, name: "Work")?.sourceID, "antigravity.home.work")
        XCTAssertEqual(AccountDirectory(providerID: .antigravity, name: "work")?.directoryName, ".agy-work")
        XCTAssertNil(AccountDirectory(providerID: .antigravity, name: "a/b"))
        XCTAssertNil(AccountDirectory(providerID: .antigravity, sourceID: AntigravityAccount.defaultSourceID))
        XCTAssertEqual(AccountDirectory(providerID: .antigravity, sourceID: "antigravity.home.work")?.name, "work")
        XCTAssertNil(AccountDirectory(providerID: .antigravity, sourceID: "claude.oauth.claude-work"))
        XCTAssertTrue(AccountDirectory.providers.contains(.antigravity))
        XCTAssertEqual(TerminalAccountSignInService.shellQuoted("it's"), #"'it'\''s'"#)
    }

    func testAgyFolderStateFollowsTheSignInFileWithoutSymlinks() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("TokenJarAgyFolder-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let service = TerminalAccountSignInService(homeDirectory: home)
        let work = try XCTUnwrap(AccountDirectory(providerID: .antigravity, name: "work"))
        let folder = home.appendingPathComponent(".agy-work", isDirectory: true)

        XCTAssertEqual(service.folderState(of: work), .missing)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        XCTAssertEqual(service.folderState(of: work), .empty)
        let cli = folder.appendingPathComponent(".gemini/antigravity-cli", isDirectory: true)
        try FileManager.default.createDirectory(at: cli, withIntermediateDirectories: true)
        XCTAssertEqual(service.folderState(of: work), .inUse, "agy files without a sign-in")
        let token = cli.appendingPathComponent("antigravity-oauth-token")
        try Data("synthetic".utf8).write(to: token)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: token.path)
        XCTAssertEqual(service.folderState(of: work), .signedIn)

        let linked = try XCTUnwrap(AccountDirectory(providerID: .antigravity, name: "linked"))
        let linkedFolder = home.appendingPathComponent(".agy-linked", isDirectory: true)
        try FileManager.default.createDirectory(at: linkedFolder, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: linkedFolder.appendingPathComponent(".gemini"),
            withDestinationURL: folder.appendingPathComponent(".gemini")
        )
        XCTAssertEqual(service.folderState(of: linked), .inUse, "a sign-in reached through a symlink is not this folder's")
    }

    func testAntigravityAccountsCanBeAddedAndToggledInSettings() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let quotas = makeSnapshot(providerID: .antigravity, percentage: 10).quotas
        let snapshot = ProviderSnapshot(
            providerID: .antigravity,
            source: makeSnapshot(providerID: .antigravity).source,
            accounts: [
                ProviderAccountSnapshot(sourceID: AntigravityAccount.defaultSourceID, quotas: quotas, refreshedAt: now),
                ProviderAccountSnapshot(sourceID: "antigravity.home.work", quotas: quotas, refreshedAt: now),
            ],
            refreshedAt: now
        )
        let adapter = TestAppAdapter(id: .antigravity, results: Array(repeating: .success(snapshot), count: 4))
        let signIn = TestAccountSignInService()
        let credentials = InMemoryCredentialStore()
        let model = AppModel(
            adapters: [adapter],
            credentialStore: credentials,
            preferencesStore: MemoryPreferencesStore(),
            context: makeContext(credentials: credentials),
            accountSignInService: signIn
        )
        model.ensureStarted()
        let loaded = await eventually { model.accountToggles(for: .antigravity).count == 2 }
        XCTAssertTrue(loaded)
        let toggles = model.accountToggles(for: .antigravity)
        XCTAssertEqual(toggles.map(\.sourceID), [AntigravityAccount.defaultSourceID, "antigravity.home.work"])
        XCTAssertEqual(toggles.map(\.canRemove), [false, true])
        XCTAssertEqual(toggles.map(\.directoryName), [nil, ".agy-work"])
        XCTAssertEqual(model.accounts(for: .antigravity).count, 2)

        model.setAccountEnabled(false, providerID: .antigravity, sourceID: "antigravity.home.work")
        XCTAssertEqual(model.preferences.disabledAccountSourceIDs, ["antigravity.home.work"])
        XCTAssertEqual(model.accounts(for: .antigravity).count, 0, "one account left keeps the provider-level layout")

        signIn.setState(.missing)
        let started = await model.addAccount(providerID: .antigravity, name: "new")
        XCTAssertEqual(started, .signInStarted)
        XCTAssertEqual(signIn.startedSourceIDs, ["antigravity.home.new"])
        XCTAssertEqual(model.pendingSignIns.map(\.directoryName), [".agy-new"])
        model.cancelSignIn(sourceID: "antigravity.home.new")
        await model.stop()
    }

    func testAccountsCanBeReorderedInSettings() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let source = makeSnapshot(providerID: .antigravity).source
        let snapshot = ProviderSnapshot(
            providerID: .antigravity,
            source: source,
            accounts: [
                ProviderAccountSnapshot(
                    sourceID: AntigravityAccount.defaultSourceID,
                    quotas: makeSnapshot(providerID: .antigravity, percentage: 10).quotas,
                    refreshedAt: now
                ),
                ProviderAccountSnapshot(
                    sourceID: "antigravity.home.jp",
                    quotas: makeSnapshot(providerID: .antigravity, percentage: 70).quotas,
                    refreshedAt: now
                ),
            ],
            refreshedAt: now
        )
        let adapter = TestAppAdapter(id: .antigravity, results: Array(repeating: .success(snapshot), count: 4))
        let credentials = InMemoryCredentialStore()
        let store = MemoryPreferencesStore()
        let model = AppModel(
            adapters: [adapter],
            credentialStore: credentials,
            preferencesStore: store,
            context: makeContext(credentials: credentials),
            accountSignInService: TestAccountSignInService()
        )
        model.ensureStarted()
        let loaded = await eventually { model.accountToggles(for: .antigravity).count == 2 }
        XCTAssertTrue(loaded)
        let preference = model.preferences.preference(for: .antigravity)
        let defaultFirst = model.accountMenuValues(for: preference).map(\.value)
        XCTAssertEqual(model.accounts(for: .antigravity).map(\.sourceID), [AntigravityAccount.defaultSourceID, "antigravity.home.jp"])
        XCTAssertNotEqual(defaultFirst.first, defaultFirst.last, "the two accounts show different values")

        model.moveAccount(providerID: .antigravity, sourceID: AntigravityAccount.defaultSourceID, offset: -1)
        XCTAssertTrue(model.preferences.accountOrder.isEmpty, "the first account cannot move up")

        model.moveAccount(providerID: .antigravity, sourceID: "antigravity.home.jp", offset: -1)
        let reordered = ["antigravity.home.jp", AntigravityAccount.defaultSourceID]
        XCTAssertEqual(model.accountToggles(for: .antigravity).map(\.sourceID), reordered)
        XCTAssertEqual(model.accounts(for: .antigravity).map(\.sourceID), reordered)
        XCTAssertEqual(model.accountMenuValues(for: preference).map(\.value), defaultFirst.reversed())
        let menuQuota = try XCTUnwrap(model.menuQuota(for: preference))
        XCTAssertTrue(
            snapshot.accounts[1].quotas.contains(menuQuota),
            "the first account supplies the provider's menu value"
        )

        model.setAccountEnabled(false, providerID: .antigravity, sourceID: AntigravityAccount.defaultSourceID)
        XCTAssertEqual(model.accountToggles(for: .antigravity).map(\.sourceID), reordered, "a disabled account keeps its place")
        await model.stop()
        let saved = await store.load()
        XCTAssertEqual(saved.accountOrder, reordered)
    }

    func testCodexMenuDistinguishesMissingAndStaleAccountValues() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let primarySnapshot = makeSnapshot(providerID: .codex, percentage: 10)
        let missingSnapshot = ProviderSnapshot(
            providerID: .codex,
            source: primarySnapshot.source,
            accounts: [
                ProviderAccountSnapshot(
                    sourceID: CodexAccountSource.primary.id,
                    quotas: primarySnapshot.quotas,
                    refreshedAt: now,
                    accountEmail: "work@example.com"
                ),
                ProviderAccountSnapshot(
                    sourceID: CodexAccountSource.secondary.id,
                    quotas: [],
                    refreshedAt: nil,
                    accountEmail: nil
                ),
            ],
            refreshedAt: now
        )
        let missingCredentials = InMemoryCredentialStore()
        let missingModel = AppModel(
            adapters: [TestAppAdapter(id: .codex, results: [.success(missingSnapshot)])],
            credentialStore: missingCredentials,
            preferencesStore: MemoryPreferencesStore(),
            context: makeContext(credentials: missingCredentials)
        )
        missingModel.ensureStarted()
        let missingBecameFresh = await eventually {
            if case .fresh = missingModel.states[.codex] { return true }
            return false
        }
        XCTAssertTrue(missingBecameFresh)
        let missingValues = missingModel.codexMenuValues(for: missingModel.preference(for: .codex))
        XCTAssertEqual(missingValues.map(\.value), ["90%", "—"])
        XCTAssertFalse(missingValues[1].isStale)
        await missingModel.stop()

        let staleSnapshot = ProviderSnapshot(
            providerID: .codex,
            source: primarySnapshot.source,
            accounts: [
                ProviderAccountSnapshot(
                    sourceID: CodexAccountSource.primary.id,
                    quotas: primarySnapshot.quotas,
                    refreshedAt: now,
                    accountEmail: "work@example.com"
                ),
                ProviderAccountSnapshot(
                    sourceID: CodexAccountSource.secondary.id,
                    quotas: primarySnapshot.quotas,
                    refreshedAt: now.addingTimeInterval(-600),
                    accountEmail: "personal@example.com",
                    failure: CollectionError(
                        kind: .offline,
                        diagnosticCode: "test.codex.secondary.offline"
                    ),
                    failedAt: now
                ),
            ],
            refreshedAt: now
        )
        let staleCredentials = InMemoryCredentialStore()
        let languageSuite = "TokenTankTests.staleLanguage.\(UUID().uuidString)"
        let languageDefaults = try XCTUnwrap(UserDefaults(suiteName: languageSuite))
        defer { languageDefaults.removePersistentDomain(forName: languageSuite) }
        languageDefaults.set(AppLanguage.english.rawValue, forKey: "appLanguage")
        let staleModel = AppModel(
            adapters: [TestAppAdapter(id: .codex, results: [.success(staleSnapshot)])],
            credentialStore: staleCredentials,
            preferencesStore: MemoryPreferencesStore(),
            context: makeContext(credentials: staleCredentials),
            languageDefaults: languageDefaults
        )
        staleModel.ensureStarted()
        let staleBecameFresh = await eventually {
            if case .fresh = staleModel.states[.codex] { return true }
            return false
        }
        XCTAssertTrue(staleBecameFresh)
        let stalePreference = staleModel.preference(for: .codex)
        let staleValues = staleModel.codexMenuValues(for: stalePreference)
        XCTAssertEqual(staleValues.map(\.value), ["90%", "90%"])
        XCTAssertFalse(staleValues[0].isStale)
        XCTAssertTrue(staleValues[1].isStale)
        XCTAssertTrue(staleModel.menuBarLabelText().contains("Stale"))
        XCTAssertEqual(staleModel.menuBarSummaryItems().first?.text, "90% · 90%*")
        staleModel.setShowsMenuBarPercentSign(false)
        XCTAssertEqual(staleModel.menuBarSummaryItems().first?.text, "90 · 90*")
        XCTAssertTrue(staleModel.menuBarLabelText(forDisplay: true).contains("Stale"))

        await staleModel.stop()
    }
    func testCodexPopupExcludesSparkAndNonWeeklyQuotas() {
        func quota(
            id: String,
            limitID: String,
            limitName: String,
            percentage: Decimal
        ) -> RawQuotaItem {
            RawQuotaItem(
                id: RawQuotaID(rawValue: id),
                originalName: limitName,
                used: nil,
                remaining: nil,
                percentage: SourcePercentage(
                    value: percentage,
                    rawText: NSDecimalNumber(decimal: percentage).stringValue,
                    meaning: .used
                ),
                resetsAt: nil,
                sourceFields: [
                    "limitId": limitID,
                    "limitName": limitName,
                    "window": "primary",
                    "windowDurationMins": limitID == "codex" ? "10080" : "300",
                ]
            )
        }

        let spark = quota(
            id: "codex_spark.primary",
            limitID: "codex_spark",
            limitName: "Spark",
            percentage: 12
        )
        let general = quota(
            id: "codex.primary",
            limitID: "codex",
            limitName: "Codex",
            percentage: 8
        )
        let displayed = QuotaDisplayFormatter.displayedQuotas(
            [spark, general],
            providerID: .codex
        )

        XCTAssertEqual(displayed.map(\.id.rawValue), ["codex.primary"])
        XCTAssertNil(QuotaDisplayFormatter.defaultCodexQuota([spark]))
        XCTAssertEqual(
            QuotaDisplayFormatter.name(for: displayed[0], locale: Locale(identifier: "en_US")),
            "Weekly"
        )
        XCTAssertTrue(QuotaDisplayFormatter.displayedQuotas([spark], providerID: .codex).isEmpty)
    }
    func testBrandIconsAreBundledAndMenuBarSummaryRenders() {
        for providerID in ProviderID.allCases {
            XCTAssertNotNil(
                BrandIcon.image(for: providerID, pointSize: 16, color: false),
                "Missing template mark for \(providerID.rawValue)"
            )
            if BrandIcon.hasColorVariant(providerID) {
                XCTAssertNotNil(
                    BrandIcon.image(for: providerID, pointSize: 16, color: true),
                    "Missing color mark for \(providerID.rawValue)"
                )
            } else {
                XCTAssertEqual(
                    BrandIcon.resourceName(for: providerID, color: true),
                    BrandIcon.resourceName(for: providerID, color: false)
                )
            }
        }

        let tints = ProviderID.allCases.map(BrandIcon.tint(for:))
        XCTAssertEqual(Set(tints.map(\.description)).count, ProviderID.allCases.count)

        let image = MenuBarSummaryRenderer.compose(
            items: [
                (.codex, "63%"),
                (.claude, "90%"),
                (.grok, "—"),
            ]
        )
        XCTAssertNotNil(image)
        XCTAssertEqual(image?.isTemplate, true)
        XCTAssertGreaterThan(image?.size.width ?? 0, 40)
        XCTAssertEqual(image?.size.height, 16)
        let dualImage = MenuBarSummaryRenderer.compose(
            summaryItems: [
                MenuBarSummaryItem(providerID: .codex, text: "CDX Work 74% · Personal 98%"),
            ]
        )
        XCTAssertNotNil(dualImage)
        XCTAssertEqual(dualImage?.isTemplate, true)
        XCTAssertGreaterThan(dualImage?.size.width ?? 0, image?.size.width ?? 0)
    }

    func testVisibilityOrderingAndPercentSignPersist() async throws {
        let preferences = MemoryPreferencesStore()
        let model = AppModel(
            adapters: [],
            credentialStore: InMemoryCredentialStore(),
            preferencesStore: preferences,
            context: makeContext(credentials: InMemoryCredentialStore())
        )
        model.ensureStarted()
        let loadedPreferences = await eventually { await preferences.loadCount > 0 }
        XCTAssertTrue(loadedPreferences)

        var codex = model.preference(for: .codex)
        codex.isVisible = false
        model.setShowsMenuBarPercentSign(false)
        model.updatePreference(codex)
        XCTAssertFalse(model.preferences.showsMenuBarPercentSign)
        model.move(.doubao, offset: -1)
        try await Task.sleep(for: .milliseconds(100))
        let backgroundSaveCount = await preferences.saveCount
        XCTAssertEqual(backgroundSaveCount, 1)

        await model.stop()
        let saved = await preferences.load()
        XCTAssertEqual(saved.preference(for: .codex).isVisible, false)
        XCTAssertFalse(saved.showsMenuBarPercentSign)
        XCTAssertEqual(model.orderedPreferences.count, ProviderID.allCases.count)
    }


    func testStopRejectsLaterManualRefresh() async throws {
        let adapter = TestAppAdapter(
            id: .codex,
            results: [.success(makeSnapshot(providerID: .codex, percentage: 10))]
        )
        let model = AppModel(
            adapters: [adapter],
            credentialStore: InMemoryCredentialStore(),
            preferencesStore: MemoryPreferencesStore(),
            context: makeContext(credentials: InMemoryCredentialStore())
        )

        await model.stop()
        model.refresh(.codex)
        model.refreshAll()
        var postStopPreference = model.preference(for: .codex)
        postStopPreference.isVisible = false
        model.updatePreference(postStopPreference)
        model.setShowsMenuBarPercentSign(false)
        model.updateCredentialDraft("blocked", id: "doubao.secret-access-key")
        try await Task.sleep(for: .milliseconds(25))

        let fetchCount = await adapter.fetchCount
        XCTAssertEqual(fetchCount, 0)
        XCTAssertEqual(model.states[.codex], .neverLoaded)
        XCTAssertFalse(model.isRefreshing)
        XCTAssertTrue(model.preference(for: .codex).isVisible)
        XCTAssertTrue(model.preferences.showsMenuBarPercentSign)
        XCTAssertFalse(model.hasCredentialDrafts(for: .doubao))
    }

    func testReviewedSourcesAndOwnedCredentialsAreExposed() {
        let model = AppModel(
            adapters: [],
            credentialStore: InMemoryCredentialStore(),
            preferencesStore: MemoryPreferencesStore(),
            context: makeContext(credentials: InMemoryCredentialStore())
        )

        XCTAssertEqual(model.credentialGroups.map(\.providerID), [])
        for providerID in ProviderID.allCases {
            XCTAssertNotNil(model.sourceDescriptor(for: providerID))
        }
    }
    func testEnglishKoreanCatalogCoversEveryPresentationKey() throws {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let catalogURL = repositoryRoot
            .appendingPathComponent("TokenTankApp/Resources/Localizable.xcstrings")
        let catalogData = try Data(contentsOf: catalogURL)
        let catalog = try XCTUnwrap(
            JSONSerialization.jsonObject(with: catalogData) as? [String: Any]
        )
        XCTAssertEqual(catalog["sourceLanguage"] as? String, "en")
        let strings = try XCTUnwrap(catalog["strings"] as? [String: Any])

        func localizedValue(_ key: String, locale: String) throws -> String {
            let entry = try XCTUnwrap(strings[key] as? [String: Any], "Missing catalog key \(key)")
            let localizations = try XCTUnwrap(entry["localizations"] as? [String: Any])
            XCTAssertEqual(Set(localizations.keys), ["en", "ko"], "Unexpected locales for \(key)")
            let localization = try XCTUnwrap(localizations[locale] as? [String: Any])
            let unit = try XCTUnwrap(localization["stringUnit"] as? [String: Any])
            XCTAssertEqual(unit["state"] as? String, "translated")
            return try XCTUnwrap(unit["value"] as? String)
        }

        for key in strings.keys {
            XCTAssertFalse(try localizedValue(key, locale: "en").isEmpty)
            XCTAssertFalse(try localizedValue(key, locale: "ko").isEmpty)
        }

        let keyPattern = try NSRegularExpression(
            pattern: "\"((?:action|credential|detail|error|field|menu|quota|settings|source|state)\\\\.[A-Za-z0-9_.]+)\""
        )
        var presentationKeys = Set<String>()
        for relativePath in [
            "TokenTankApp/App/AppModel.swift",
            "TokenTankApp/UI/Views.swift",
            "TokenTankApp/UI/BrandIcons.swift",
        ] {
            let source = try String(
                contentsOf: repositoryRoot.appendingPathComponent(relativePath),
                encoding: .utf8
            )
            let range = NSRange(source.startIndex..<source.endIndex, in: source)
            for match in keyPattern.matches(in: source, range: range) {
                guard let keyRange = Range(match.range(at: 1), in: source) else { continue }
                presentationKeys.insert(String(source[keyRange]))
            }
        }
        XCTAssertTrue(
            presentationKeys.isSubset(of: Set(strings.keys)),
            "Missing catalog keys: \(presentationKeys.subtracting(strings.keys))"
        )

        let frozen: [String: (en: String, ko: String)] = [
            "detail.title": ("Token Jar", "토큰 항아리"),
            "action.quit": ("Quit Token Jar", "토큰 항아리 종료"),
            "field.not_provided": ("Not provided", "제공 안 됨"),
            "state.stale": ("Stale", "오래됨"),
            "error.network": ("Network error", "네트워크 오류"),
            "error.offline": ("Offline", "오프라인"),
            "error.rate_limited": ("Rate limited", "요청 한도 초과"),
            "error.schema": ("Data format changed", "데이터 형식 변경됨"),
            "error.permission": ("Permission required", "권한 필요"),
            "error.keychain": ("Keychain unavailable", "키체인을 사용할 수 없음"),
            "action.retry": ("Retry", "다시 시도"),
            "action.wait": ("Wait for next refresh", "다음 갱신까지 대기"),
            "action.sign_in_source": ("Sign in again in the source app, then Refresh", "원본 앱에서 다시 로그인한 뒤 새로고침"),
            "action.sign_in_token_tank": ("Sign in to Token Jar", "토큰 항아리에서 로그인"),
            "action.allow_system_settings": ("Allow access in System Settings", "시스템 설정에서 접근 허용"),
            "state.selected_unavailable": ("Selected quota unavailable", "선택한 할당량을 사용할 수 없음"),
            "state.claude_refreshing": ("Refreshing Claude usage…", "Claude 사용량 갱신 중…"),
            "state.claude_refreshing.instruction": ("Keep Claude Code signed in. Token Jar lets Claude Code renew an expired session automatically.", "Claude Code 로그인 상태를 유지하세요. 세션이 만료되면 Claude Code가 자동으로 갱신합니다."),
            "settings.representative.none": ("Choose another", "다시 선택"),
        ]
        for (key, expected) in frozen {
            XCTAssertEqual(try localizedValue(key, locale: "en"), expected.en)
            XCTAssertEqual(try localizedValue(key, locale: "ko"), expected.ko)
        }

        let infoData = try Data(
            contentsOf: repositoryRoot.appendingPathComponent("TokenTankApp/Supporting/Info.plist")
        )
        let info = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: infoData, format: nil) as? [String: Any]
        )
        XCTAssertEqual(info["CFBundleDevelopmentRegion"] as? String, "en")
        XCTAssertEqual(info["CFBundleLocalizations"] as? [String], ["en", "ko"])
        for (locale, expectedName) in [("en", "Token Jar"), ("ko", "토큰 항아리")] {
            let infoPlistStringsURL = repositoryRoot
                .appendingPathComponent("TokenTankApp/Resources/\(locale).lproj/InfoPlist.strings")
            let infoPlistStrings = try String(contentsOf: infoPlistStringsURL, encoding: .utf8)
            XCTAssertTrue(
                infoPlistStrings.contains("CFBundleDisplayName = \"\(expectedName)\";"),
                "Missing \(locale) CFBundleDisplayName localization"
            )
            XCTAssertTrue(
                infoPlistStrings.contains("CFBundleName = \"\(expectedName)\";"),
                "Missing \(locale) CFBundleName localization"
            )
        }
    }

    func testQuotaDisplayNamesHideRawSourceKeys() {
        let quota = RawQuotaItem(
            id: "cursor-plan-auto",
            originalName: "individualUsage.plan.autoPercentUsed",
            used: nil,
            remaining: nil,
            percentage: .missing(meaning: .used),
            resetsAt: nil
        )
        let codexWindow = RawQuotaItem(
            id: "codex-primary",
            originalName: "Codex",
            used: nil,
            remaining: nil,
            percentage: .missing(meaning: .used),
            resetsAt: nil,
            sourceFields: ["limitId": "codex", "window": "primary", "windowDurationMins": "10080"]
        )

        XCTAssertEqual(
            QuotaDisplayFormatter.name(for: quota, locale: Locale(identifier: "en_US")),
            "Cursor Models"
        )
        XCTAssertEqual(
            QuotaDisplayFormatter.name(for: quota, locale: Locale(identifier: "ko_KR")),
            "Cursor 모델"
        )
        XCTAssertEqual(
            QuotaDisplayFormatter.name(for: codexWindow, locale: Locale(identifier: "en_US")),
            "Weekly"
        )
        XCTAssertEqual(
            QuotaDisplayFormatter.name(for: codexWindow, locale: Locale(identifier: "ko_KR")),
            "주간"
        )
        let extraCodex = RawQuotaItem(
            id: "codex_other.primary",
            originalName: "codex_other",
            used: nil,
            remaining: nil,
            percentage: .missing(meaning: .used),
            resetsAt: nil,
            sourceFields: ["limitId": "codex_other", "window": "primary"]
        )
        let secondary = RawQuotaItem(
            id: "codex.secondary",
            originalName: "Codex",
            used: nil,
            remaining: nil,
            percentage: .missing(meaning: .used),
            resetsAt: nil,
            sourceFields: ["limitId": "codex", "window": "secondary"]
        )
        let resetCredits = RawQuotaItem(
            id: "rateLimitResetCredits",
            originalName: "rateLimitResetCredits",
            used: nil,
            remaining: SourceValue(value: 2, rawText: "2", unit: "credits"),
            percentage: .missing(meaning: .remaining),
            resetsAt: nil
        )
        let resetCredit = RawQuotaItem(
            id: "rateLimitResetCredit.credit-1",
            originalName: "Rate-limit reset",
            used: nil,
            remaining: nil,
            percentage: .missing(meaning: .remaining),
            resetsAt: nil,
            sourceFields: ["expiresAt": "1800000400"]
        )
        XCTAssertEqual(
            QuotaDisplayFormatter.displayedQuotas(
                [codexWindow, extraCodex, secondary, resetCredits],
                providerID: .codex
            ).map(\.id.rawValue),
            ["codex-primary"]
        )
        XCTAssertEqual(QuotaDisplayFormatter.resetCredits(
            [resetCredits, resetCredit], now: Date(timeIntervalSince1970: 1_800_000_000)
        ).count, 2)
        XCTAssertEqual(
            QuotaDisplayFormatter.displayedQuotas(
                [
                    RawQuotaItem(
                        id: "session",
                        originalName: "session",
                        used: nil,
                        remaining: nil,
                        percentage: .missing(meaning: .used),
                        resetsAt: nil
                    ),
                    RawQuotaItem(
                        id: "weekly_scoped",
                        originalName: "weekly_scoped.Fable",
                        used: nil,
                        remaining: nil,
                        percentage: .missing(meaning: .used),
                        resetsAt: nil
                    ),
                    RawQuotaItem(
                        id: "weekly_all",
                        originalName: "weekly_all",
                        used: nil,
                        remaining: nil,
                        percentage: .missing(meaning: .used),
                        resetsAt: nil
                    ),
                ],
                providerID: .claude
            ).map(\.originalName),
            ["session", "weekly_all"]
        )
        let weeklyAll = RawQuotaItem(
            id: "weekly_all",
            originalName: "weekly_all",
            used: nil,
            remaining: nil,
            percentage: SourcePercentage(value: 22, rawText: "22", meaning: .used),
            resetsAt: nil
        )
        let fable = RawQuotaItem(
            id: "weekly_scoped",
            originalName: "weekly_scoped.Fable",
            used: nil,
            remaining: nil,
            percentage: SourcePercentage(value: 44, rawText: "44", meaning: .used),
            resetsAt: nil
        )
        let rows = QuotaDisplayFormatter.claudeQuotaRows([weeklyAll, fable], isFresh: true, now: Date())
        XCTAssertEqual(rows.map(\.usage.id), [weeklyAll.id, fable.id])
        XCTAssertEqual(QuotaDisplayFormatter.name(for: fable, locale: Locale(identifier: "en_US")), "Fable")
        XCTAssertEqual(QuotaDisplayFormatter.remainingPercentage(fable.percentage), 56)
        XCTAssertEqual(
            QuotaDisplayFormatter.name(
                for: RawQuotaItem(
                    id: "auto",
                    originalName: "individualUsage.plan.autoPercentUsed",
                    used: nil,
                    remaining: nil,
                    percentage: .missing(meaning: .used),
                    resetsAt: nil
                ),
                locale: Locale(identifier: "en_US")
            ),
            "Cursor Models"
        )
        XCTAssertEqual(
            QuotaDisplayFormatter.displayedQuotas(
                [
                    RawQuotaItem(
                        id: "plan",
                        originalName: "individualUsage.plan",
                        used: nil,
                        remaining: nil,
                        percentage: .missing(meaning: .used),
                        resetsAt: nil
                    ),
                    RawQuotaItem(
                        id: "auto",
                        originalName: "individualUsage.plan.autoPercentUsed",
                        used: nil,
                        remaining: nil,
                        percentage: SourcePercentage(value: 8, rawText: "8", meaning: .used),
                        resetsAt: nil
                    ),
                    RawQuotaItem(
                        id: "api",
                        originalName: "individualUsage.plan.apiPercentUsed",
                        used: nil,
                        remaining: nil,
                        percentage: SourcePercentage(value: 43, rawText: "43", meaning: .used),
                        resetsAt: nil
                    ),
                ],
                providerID: .cursor
            ).map(\.originalName),
            ["individualUsage.plan.autoPercentUsed", "individualUsage.plan.apiPercentUsed"]
        )
        let doubao = RawQuotaItem(
            id: "arkcli-agent-weekly",
            originalName: "agent-plan.personal.weekly",
            used: nil,
            remaining: nil,
            percentage: .missing(meaning: .used),
            resetsAt: nil,
            sourceFields: ["path": "agent-plan.personal", "level": "weekly", "tier": "medium"]
        )
        XCTAssertEqual(
            QuotaDisplayFormatter.name(for: doubao, locale: Locale(identifier: "en_US")),
            "Weekly"
        )
        XCTAssertEqual(
            QuotaDisplayFormatter.planName(
                for: .cursor,
                quotas: [
                    RawQuotaItem(
                        id: "auto",
                        originalName: "individualUsage.plan.autoPercentUsed",
                        used: nil,
                        remaining: nil,
                        percentage: .missing(meaning: .used),
                        resetsAt: nil,
                        sourceFields: ["membershipType": "pro"]
                    ),
                ],
                locale: Locale(identifier: "en_US")
            ),
            "Pro"
        )
        XCTAssertEqual(
            QuotaDisplayFormatter.planName(
                for: .doubao,
                quotas: [doubao],
                locale: Locale(identifier: "en_US")
            ),
            "Agent plan · Personal · Medium"
        )
        XCTAssertNil(
            QuotaDisplayFormatter.planName(
                for: .claude,
                quotas: [
                    RawQuotaItem(
                        id: "weekly_all",
                        originalName: "weekly_all",
                        used: nil,
                        remaining: nil,
                        percentage: .missing(meaning: .used),
                        resetsAt: nil
                    ),
                ]
            )
        )
        XCTAssertEqual(
            QuotaDisplayFormatter.displayedQuotas(
                [
                    doubao,
                    RawQuotaItem(
                        id: "monthly",
                        originalName: "agent-plan.personal.monthly",
                        used: nil,
                        remaining: nil,
                        percentage: .missing(meaning: .used),
                        resetsAt: nil
                    ),
                ],
                providerID: .doubao
            ).map(\.originalName),
            ["agent-plan.personal.weekly"]
        )
        XCTAssertEqual(
            QuotaDisplayFormatter.name(for: doubao, locale: Locale(identifier: "ko_KR")),
            "주간"
        )
        let doubaoFiveHour = RawQuotaItem(
            id: "arkcli-agent-5h",
            originalName: "agent-plan.personal.5h",
            used: nil,
            remaining: nil,
            percentage: .missing(meaning: .used),
            resetsAt: nil
        )
        XCTAssertEqual(
            QuotaDisplayFormatter.name(for: doubaoFiveHour, locale: Locale(identifier: "en_US")),
            "5-hour"
        )
        XCTAssertEqual(
            QuotaDisplayFormatter.name(for: doubaoFiveHour, locale: Locale(identifier: "ko_KR")),
            "5시간"
        )
    }

    func testAntigravityQuotasNameTheirModelGroup() {
        func quota(_ id: String, _ name: String, group: String) -> RawQuotaItem {
            RawQuotaItem(
                id: RawQuotaID(rawValue: id),
                originalName: name,
                used: nil,
                remaining: nil,
                percentage: SourcePercentage(value: 40, rawText: "40", meaning: .remaining),
                resetsAt: nil,
                sourceFields: ["antigravityGroup": group, "window": String(name.split(separator: ".").last!)]
            )
        }
        let quotas = [
            quota("gemini-5h", "gemini.5h", group: "Gemini"),
            quota("gemini-weekly", "gemini.weekly", group: "Gemini"),
            quota("3p-5h", "3p.5h", group: "Claude/GPT"),
            quota("3p-weekly", "3p.weekly", group: "Claude/GPT"),
        ]
        let english = Locale(identifier: "en_US")
        XCTAssertEqual(
            QuotaDisplayFormatter.displayedQuotas(quotas, providerID: .antigravity).map { QuotaDisplayFormatter.name(for: $0, locale: english) },
            ["Gemini 5-hour", "Gemini Weekly", "Claude/GPT 5-hour", "Claude/GPT Weekly"]
        )
        XCTAssertEqual(QuotaDisplayFormatter.name(for: quotas[3], locale: Locale(identifier: "ko_KR")), "Claude/GPT 주간")
        XCTAssertEqual(QuotaDisplayFormatter.resetWindow(for: quotas[0]), .fiveHour)
        XCTAssertEqual(QuotaDisplayFormatter.resetWindow(for: quotas[1]), .weekly)
        let argon = quota("argon-weekly", "argon.weekly", group: "Gemini 4 Argon")
        let geminiDaily = quota("gemini-daily", "gemini.daily", group: "Gemini")
        XCTAssertEqual(
            QuotaDisplayFormatter.quotaRows(Array(quotas.prefix(2)) + [geminiDaily] + Array(quotas.suffix(2)) + [argon])
                .map { $0.map(\.id.rawValue) },
            [["gemini-5h", "gemini-weekly"], ["gemini-daily"], ["3p-5h", "3p-weekly"], ["argon-weekly"]]
        )
        XCTAssertEqual(QuotaDisplayFormatter.antigravityWindowName(for: quotas[2], locale: english), "5-hour")
        XCTAssertEqual(QuotaDisplayFormatter.antigravityWindowName(for: quotas[3], locale: Locale(identifier: "ko_KR")), "주간")
    }

    func testQuotaDisplayValuesUseReadableNumbersAndUnits() {
        let locale = Locale(identifier: "en_US")
        let tokens = SourceValue(value: 1_234_567.5, rawText: "1234567.5000", unit: "tokens")
        let cents = SourceValue(value: 125, rawText: "125", unit: "cents")
        let percentage = SourcePercentage(value: 42.50, rawText: "42.50", meaning: .used)

        XCTAssertEqual(QuotaDisplayFormatter.value(tokens, locale: locale), "1,234,567.5 tokens")
        XCTAssertEqual(QuotaDisplayFormatter.value(cents, locale: locale), "$1.25")
        XCTAssertEqual(QuotaDisplayFormatter.percentage(percentage, locale: locale), "42.5%")
        XCTAssertEqual(QuotaDisplayFormatter.remainingPercentage(percentage), 57.5)
        XCTAssertEqual(
            QuotaDisplayFormatter.remainingPercentage(
                SourcePercentage(value: 18, rawText: "18", meaning: .remaining)
            ),
            18
        )
        XCTAssertEqual(
            QuotaDisplayFormatter.remainingPercentage(
                SourcePercentage(value: 120, rawText: "120", meaning: .used)
            ),
            0
        )
        XCTAssertNil(
            QuotaDisplayFormatter.remainingPercentage(.missing(meaning: .remaining))
        )
        XCTAssertNil(QuotaDisplayFormatter.value(nil, locale: locale))
    }
    func testUpdaterLifecycleStartsOnceAndForwardsChecksAndPreferenceChanges() async {
        let updater = TestAppUpdater(canCheckForUpdates: true, automaticallyChecksForUpdates: true)
        let credentials = InMemoryCredentialStore()
        let model = AppModel(
            adapters: [],
            credentialStore: credentials,
            preferencesStore: MemoryPreferencesStore(),
            context: makeContext(credentials: credentials),
            updater: updater
        )

        model.ensureStarted()
        model.ensureStarted()
        XCTAssertEqual(updater.startCount, 1)
        XCTAssertTrue(model.canCheckForUpdates)

        model.checkForUpdates()
        XCTAssertEqual(updater.checkCount, 1)

        updater.publishCanCheckForUpdates(false)
        model.checkForUpdates()
        XCTAssertEqual(updater.checkCount, 1)

        updater.publishCanCheckForUpdates(true)
        model.checkForUpdates()
        XCTAssertEqual(updater.checkCount, 2)

        model.automaticallyChecksForUpdates = false
        XCTAssertFalse(updater.automaticallyChecksForUpdates)
        model.automaticallyChecksForUpdates = true
        XCTAssertTrue(updater.automaticallyChecksForUpdates)

        await model.stop()
    }

    func testUpdaterCanCheckChangesArePublished() async {
        let updater = TestAppUpdater(canCheckForUpdates: true, automaticallyChecksForUpdates: true)
        let credentials = InMemoryCredentialStore()
        let model = AppModel(
            adapters: [],
            credentialStore: credentials,
            preferencesStore: MemoryPreferencesStore(),
            context: makeContext(credentials: credentials),
            updater: updater
        )

        model.ensureStarted()
        XCTAssertTrue(model.canCheckForUpdates)

        updater.publishCanCheckForUpdates(false)
        XCTAssertFalse(model.canCheckForUpdates)
        updater.publishCanCheckForUpdates(true)
        XCTAssertTrue(model.canCheckForUpdates)

        await model.stop()
    }

    func testInjectedCollectionContextDoesNotConstructUpdater() async {
        let credentials = InMemoryCredentialStore()
        let model = AppModel(
            adapters: [],
            credentialStore: credentials,
            preferencesStore: MemoryPreferencesStore(),
            context: makeContext(credentials: credentials)
        )

        XCTAssertFalse(model.canCheckForUpdates)
        XCTAssertTrue(model.automaticallyChecksForUpdates)
        model.ensureStarted()
        model.checkForUpdates()
        XCTAssertFalse(model.updaterError)

        await model.stop()
    }

    func testUpdaterStartupFailureIsPublishedAndBlocksChecksAndLateCallbacks() async {
        let updater = TestAppUpdater(canCheckForUpdates: false, automaticallyChecksForUpdates: true)
        updater.shouldFailToStart = true
        let credentials = InMemoryCredentialStore()
        let model = AppModel(
            adapters: [],
            credentialStore: credentials,
            preferencesStore: MemoryPreferencesStore(),
            context: makeContext(credentials: credentials),
            updater: updater
        )

        model.ensureStarted()
        XCTAssertEqual(updater.startCount, 1)
        XCTAssertTrue(model.updaterError)
        XCTAssertFalse(model.canCheckForUpdates)

        updater.publishCanCheckForUpdates(true)
        XCTAssertFalse(model.canCheckForUpdates)
        model.checkForUpdates()
        XCTAssertEqual(updater.checkCount, 0)

        await model.stop()
    }

    func testUpdaterRejectsChecksAndChangesAfterStop() async {
        let updater = TestAppUpdater(canCheckForUpdates: true, automaticallyChecksForUpdates: true)
        let credentials = InMemoryCredentialStore()
        let model = AppModel(
            adapters: [],
            credentialStore: credentials,
            preferencesStore: MemoryPreferencesStore(),
            context: makeContext(credentials: credentials),
            updater: updater
        )

        model.ensureStarted()
        model.checkForUpdates()
        XCTAssertEqual(updater.checkCount, 1)

        await model.stop()
        XCTAssertFalse(model.canCheckForUpdates)

        updater.publishCanCheckForUpdates(true)
        model.checkForUpdates()
        XCTAssertEqual(updater.checkCount, 1)

        model.automaticallyChecksForUpdates = false
        XCTAssertTrue(model.automaticallyChecksForUpdates)
        XCTAssertTrue(updater.automaticallyChecksForUpdates)
    }

    func testLaunchAtLoginEnableAndDisableUseInjectedService() {
        let service = TestLaunchAtLoginService(status: .notRegistered)
        let model = makeLaunchAtLoginModel(service)

        XCTAssertEqual(model.launchAtLoginStatus, .notRegistered)
        XCTAssertFalse(model.isLaunchAtLoginEnabled)

        model.setLaunchAtLogin(true)
        XCTAssertEqual(service.registerCount, 1)
        XCTAssertEqual(model.launchAtLoginStatus, .enabled)
        XCTAssertTrue(model.isLaunchAtLoginEnabled)
        model.setLaunchAtLogin(true)
        XCTAssertEqual(service.registerCount, 1)

        model.setLaunchAtLogin(false)
        XCTAssertEqual(service.unregisterCount, 1)
        XCTAssertEqual(model.launchAtLoginStatus, .notRegistered)
        XCTAssertFalse(model.isLaunchAtLoginEnabled)
    }
    func testLaunchAtLoginNotFoundCanRegisterOnExplicitEnable() {
        let service = TestLaunchAtLoginService(status: .notFound)
        let model = makeLaunchAtLoginModel(service)

        XCTAssertEqual(model.launchAtLoginStatus, .notFound)
        XCTAssertFalse(model.isLaunchAtLoginEnabled)

        model.setLaunchAtLogin(true)

        XCTAssertEqual(service.registerCount, 1)
        XCTAssertEqual(model.launchAtLoginStatus, .enabled)
        XCTAssertTrue(model.isLaunchAtLoginEnabled)
        XCTAssertNil(model.launchAtLoginError)
    }

    func testLaunchAtLoginRegisterFailureLeavesNotFoundStatusAndPublishesError() {
        let service = TestLaunchAtLoginService(status: .notFound)
        service.registerError = .register
        let model = makeLaunchAtLoginModel(service)

        model.setLaunchAtLogin(true)

        XCTAssertEqual(service.registerCount, 1)
        XCTAssertEqual(model.launchAtLoginStatus, .notFound)
        XCTAssertFalse(model.isLaunchAtLoginEnabled)
        XCTAssertNotNil(model.launchAtLoginError)
    }

    func testLaunchAtLoginErrorsStayReconciledWithServiceStatus() {
        let service = TestLaunchAtLoginService(status: .notRegistered)
        let model = makeLaunchAtLoginModel(service)

        service.registerError = .register
        model.setLaunchAtLogin(true)
        XCTAssertEqual(model.launchAtLoginStatus, .notRegistered)
        XCTAssertNotNil(model.launchAtLoginError)

        service.registerError = nil
        service.status = .enabled
        model.refreshLaunchAtLoginStatus()
        XCTAssertEqual(model.launchAtLoginStatus, .enabled)
        XCTAssertNil(model.launchAtLoginError)

        service.unregisterError = .unregister
        model.setLaunchAtLogin(false)
        XCTAssertEqual(model.launchAtLoginStatus, .enabled)
        XCTAssertNotNil(model.launchAtLoginError)

        service.unregisterError = nil
        service.status = .notFound
        model.refreshLaunchAtLoginStatus()
        XCTAssertEqual(model.launchAtLoginStatus, .notFound)
        XCTAssertFalse(model.isLaunchAtLoginEnabled)
        XCTAssertNil(model.launchAtLoginError)
    }

    func testLaunchAtLoginApprovalOpensLoginItemsSettings() {
        let service = TestLaunchAtLoginService(status: .requiresApproval)
        let model = makeLaunchAtLoginModel(service)

        model.refreshLaunchAtLoginStatus()
        XCTAssertEqual(model.launchAtLoginStatus, .requiresApproval)
        XCTAssertTrue(model.isLaunchAtLoginEnabled)

        model.openLaunchAtLoginSettings()
        XCTAssertEqual(service.openSettingsCount, 1)

        model.setLaunchAtLogin(true)
        XCTAssertEqual(service.registerCount, 0)
        XCTAssertEqual(model.launchAtLoginStatus, .requiresApproval)

        model.setLaunchAtLogin(false)
        XCTAssertEqual(service.unregisterCount, 1)
        XCTAssertEqual(model.launchAtLoginStatus, .notRegistered)
        XCTAssertFalse(model.isLaunchAtLoginEnabled)
    }

    func testLaunchAtLoginRefreshesWhenApplicationBecomesActive() async {
        let service = TestLaunchAtLoginService(status: .notRegistered)
        let model = makeLaunchAtLoginModel(service)

        model.refreshLaunchAtLoginStatus()
        XCTAssertEqual(model.launchAtLoginStatus, .notRegistered)

        service.status = .enabled
        NotificationCenter.default.post(
            name: NSApplication.didBecomeActiveNotification,
            object: nil
        )

        let refreshed = await eventually {
            model.launchAtLoginStatus == .enabled
        }
        XCTAssertTrue(refreshed)
    }

    private func makeLaunchAtLoginModel(_ service: any LaunchAtLoginServicing) -> AppModel {
        let credentials = InMemoryCredentialStore()
        return AppModel(
            adapters: [],
            credentialStore: credentials,
            preferencesStore: MemoryPreferencesStore(),
            context: makeContext(credentials: credentials),
            launchAtLoginService: service
        )
    }
    private func makeContext(
        credentials: any AppCredentialStore,
        clock: any TokenTankClock = SystemClock()
    ) -> CollectionContext {
        CollectionContext(
            network: UnavailableNetworkClient(),
            credentials: credentials,
            externalSessions: NoExternalSessionReader(),
            sqlite: NoSQLiteReader(),
            codexAccount: NoCodexAccountUsageReader(),
            doubaoPlan: NoDoubaoPlanUsageReader(),
            grokSession: NoGrokSessionProvider(),
            claudeSession: NoClaudeSessionProvider(),
            clock: clock,
            diagnostics: NoDiagnostics()
        )
    }

    private func makeSnapshot(
        providerID: ProviderID,
        percentage: Decimal? = nil,
        percentageMeaning: PercentageMeaning = .used,
        used: SourceValue? = nil,
        remaining: SourceValue? = nil
    ) -> ProviderSnapshot {
        ProviderSnapshot(
            providerID: providerID,
            source: ProviderSourceDescriptor(
                id: "test.\(providerID.rawValue)",
                name: "Test source",
                kind: .officialAPI,
                credentialOwnership: .tokenTank,
                documentationURL: nil,
                detail: "Test source"
            ),
            quotas: [
                RawQuotaItem(
                    id: "primary",
                    originalName: "Primary",
                    used: used,
                    remaining: remaining,
                    percentage: percentage.map {
                        SourcePercentage(
                            value: $0,
                            rawText: NSDecimalNumber(decimal: $0).stringValue,
                            meaning: percentageMeaning
                        )
                    } ?? .missing(meaning: .used),
                    resetsAt: nil,
                    sourceFields: providerID == .codex ? ["limitId": "codex", "window": "primary", "windowDurationMins": "10080"] : [:]
                ),
            ],
            refreshedAt: Date()
        )
    }

    private func eventually(
        attempts: Int = 300,
        condition: () async -> Bool
    ) async -> Bool {
        for _ in 0..<attempts {
            if await condition() { return true }
            await Task.yield()
        }
        return false
    }
}

private final class TestAccountSignInService: AccountSignInServicing, @unchecked Sendable {
    private let lock = NSLock()
    private var state: AccountFolderState = .missing
    private var started: [String] = []
    private var shouldFail = false
    private let signIns = AsyncStream<Bool>.makeStream()

    var startedSourceIDs: [String] { lock.withLock { started } }
    var failsToStart: Bool {
        get { lock.withLock { shouldFail } }
        set { lock.withLock { shouldFail = newValue } }
    }

    func setState(_ value: AccountFolderState) {
        lock.withLock { state = value }
    }

    func finishSignIn() {
        signIns.continuation.yield(true)
    }

    func folderState(of directory: AccountDirectory) -> AccountFolderState {
        lock.withLock { state }
    }

    func startSignIn(_ directory: AccountDirectory, locale: Locale) async throws {
        try lock.withLock {
            if shouldFail { throw CocoaError(.fileWriteUnknown) }
            started.append(directory.sourceID)
        }
    }

    func waitForSignIn(_ directory: AccountDirectory, since: Date) async -> Bool {
        for await signedIn in signIns.stream { return signedIn }
        return false
    }
}

private actor MemoryPreferencesStore: PreferencesStore {
    private var value: UserPreferences
    private(set) var loadCount = 0
    private(set) var saveCount = 0

    init(_ value: UserPreferences = UserPreferences()) {
        self.value = value
    }

    func load() -> UserPreferences {
        loadCount += 1
        return value
    }

    func save(_ preferences: UserPreferences) {
        saveCount += 1
        value = preferences
    }
}

/// System time shifted by a test-controlled offset; sleeps and monotonic time stay real.
private final class OffsetClock: TokenTankClock, @unchecked Sendable {
    private let lock = NSLock()
    private var offset: TimeInterval = 0
    private let system = SystemClock()

    func advance(by seconds: TimeInterval) {
        lock.withLock { offset += seconds }
    }

    func now() async -> Date {
        Date().addingTimeInterval(lock.withLock { offset })
    }

    func monotonicNow() async -> Duration {
        await system.monotonicNow()
    }

    func sleep(for duration: Duration) async throws {
        try await system.sleep(for: duration)
    }
}

private actor BlockingCredentialStore: AppCredentialStore {
    private(set) var writeStarted = false
    private(set) var cancellationCount = 0
    private var values: [CredentialID: String] = [:]

    func read(_ id: CredentialID) -> String? {
        values[id]
    }

    func write(_ value: String, for id: CredentialID) async throws {
        writeStarted = true
        do {
            try await Task.sleep(for: .seconds(60))
            values[id] = value
        } catch is CancellationError {
            cancellationCount += 1
            throw CancellationError()
        }
    }

    func delete(_ id: CredentialID) {
        values.removeValue(forKey: id)
    }
}
private actor TestAppAdapter: ProviderAdapter {
    nonisolated let id: ProviderID
    nonisolated let displayName: String
    nonisolated let defaultAbbreviation: String
    nonisolated let sourceDescriptor: ProviderSourceDescriptor
    private var results: [Result<ProviderSnapshot, CollectionError>]
    private(set) var fetchCount = 0
    private(set) var userInitiatedValues: [Bool] = []
    private(set) var claudeRecoveryValues: [Bool] = []
    private(set) var disabledAccountValues: [Set<String>] = []

    init(id: ProviderID, results: [Result<ProviderSnapshot, CollectionError>]) {
        let descriptor = ProviderSourceDescriptor(
            id: "test.\(id.rawValue)",
            name: "Test source",
            kind: .officialAPI,
            credentialOwnership: .tokenTank,
            documentationURL: nil,
            detail: "Test source"
        )
        self.id = id
        self.displayName = id.displayName
        self.defaultAbbreviation = id.defaultAbbreviation
        self.sourceDescriptor = descriptor
        self.results = results
    }

    func probeAvailability(context: CollectionContext) -> ProviderAvailability {
        .available(sourceDescriptor)
    }

    func fetchSnapshot(context: CollectionContext) throws -> ProviderSnapshot {
        fetchCount += 1
        userInitiatedValues.append(context.isUserInitiated)
        claudeRecoveryValues.append(context.allowsClaudeRecovery)
        disabledAccountValues.append(context.disabledAccountSourceIDs)
        guard !results.isEmpty else {
            throw CollectionError(kind: .sourceUnavailable, diagnosticCode: "test.no-result")
        }
        return try results.removeFirst().get()
    }
}

@MainActor
private final class TestLaunchAtLoginService: LaunchAtLoginServicing {
    enum TestError: Error {
        case register
        case unregister
    }

    var status: LaunchAtLoginStatus
    var registerError: TestError?
    var unregisterError: TestError?
    private(set) var registerCount = 0
    private(set) var unregisterCount = 0
    private(set) var openSettingsCount = 0

    init(status: LaunchAtLoginStatus) {
        self.status = status
    }

    func register() throws {
        registerCount += 1
        if let registerError {
            throw registerError
        }
        status = .enabled
    }

    func unregister() throws {
        unregisterCount += 1
        if let unregisterError {
            throw unregisterError
        }
        status = .notRegistered
    }

    func openSystemSettings() {
        openSettingsCount += 1
    }
}
@MainActor
private final class TestAppUpdater: AppUpdating {
    enum TestError: Error {
        case startup
    }

    var canCheckForUpdates: Bool
    var automaticallyChecksForUpdates: Bool
    var onCanCheckForUpdatesChanged: (@MainActor @Sendable (Bool) -> Void)?
    var shouldFailToStart = false
    private(set) var startCount = 0
    private(set) var checkCount = 0

    init(canCheckForUpdates: Bool, automaticallyChecksForUpdates: Bool) {
        self.canCheckForUpdates = canCheckForUpdates
        self.automaticallyChecksForUpdates = automaticallyChecksForUpdates
    }

    func start() throws {
        startCount += 1
        if shouldFailToStart {
            throw TestError.startup
        }
    }

    func checkForUpdates() {
        checkCount += 1
    }

    func publishCanCheckForUpdates(_ value: Bool) {
        canCheckForUpdates = value
        onCanCheckForUpdatesChanged?(value)
    }
}
