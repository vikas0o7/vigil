import Foundation
import Testing
@testable import VigilCore

@Suite("QuotaManagerTests")
struct QuotaManagerTests {
    @Test func detectsFiveHourQuotaError() {
        let match = QuotaManager.detectQuotaError("RESOURCE_EXHAUSTED: 5-hour usage limit reached, try again later.")
        #expect(match == .fiveHour)
    }

    @Test func detectsWeeklyQuotaError() {
        let match = QuotaManager.detectQuotaError("HTTP 429: weekly quota limit exceeded for this account.")
        #expect(match == .weekly)
    }

    @Test func detectsGenericRateLimitError() {
        let match = QuotaManager.detectQuotaError("Too many requests: rate limit exceeded (429)")
        #expect(match == .unspecified)
    }

    @Test func ignoresNormalToolErrors() {
        let match = QuotaManager.detectQuotaError("Build failed: missing semicolon on line 42")
        #expect(match == nil)
    }

    @Test func appliesWindowResetsWhenExpired() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        var quota = QuotaState(
            fiveHourRemainingPct: 0,
            fiveHourResetAt: now.addingTimeInterval(-60),
            fiveHourSource: .exhausted,
            weeklyRemainingPct: 18,
            weeklyResetAt: now.addingTimeInterval(3600),
            weeklySource: .synced,
            lastUpdatedAt: now.addingTimeInterval(-3600),
            lastErrorMessage: "5h limit"
        )

        let changed = QuotaManager.applyResetsIfExpired(&quota, now: now)
        #expect(changed == true)
        #expect(quota.fiveHourRemainingPct == 100)
        #expect(quota.fiveHourSource == .synced)
        #expect(quota.fiveHourResetAt == nil)
        #expect(quota.weeklyRemainingPct == 18)
        #expect(quota.lastErrorMessage == nil)
    }

    @Test func parsesProbeJSONPayload() {
        let json = """
        {"fiveHourRemainingPct": 42.5, "weeklyRemainingPct": 61.0}
        """
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        var quota = QuotaState()
        let updated = QuotaManager.applyProbeJSON(Data(json.utf8), to: &quota, now: now)
        #expect(updated == true)
        #expect(quota.fiveHourRemainingPct == 42.5)
        #expect(quota.weeklyRemainingPct == 61.0)
        #expect(quota.fiveHourSource == .probe)
        #expect(quota.weeklySource == .probe)
    }

    @Test func handlesInvalidProbeJSONGracefully() {
        var quota = QuotaState()
        let updated = QuotaManager.applyProbeJSON(Data("not json".utf8), to: &quota, now: Date())
        #expect(updated == false)
        #expect(quota.fiveHourRemainingPct == nil)
    }
}
