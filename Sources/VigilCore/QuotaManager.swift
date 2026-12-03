import Foundation

public enum QuotaErrorMatch: Equatable, Sendable {
    case fiveHour
    case weekly
    case unspecified
}

public struct QuotaProbePayload: Codable, Sendable {
    public var fiveHourRemainingPct: Double?
    public var weeklyRemainingPct: Double?
    public var fiveHourResetAt: Date?
    public var weeklyResetAt: Date?
}

public enum QuotaManager {
    private static let quotaKeywords = [
        "quota",
        "rate limit",
        "rate_limit",
        "ratelimit",
        "resource_exhausted",
        "429",
        "too many requests",
        "usage limit",
        "capacity",
    ]

    public static func detectQuotaError(_ message: String) -> QuotaErrorMatch? {
        let lower = message.lowercased()
        let matchesQuota = quotaKeywords.contains { lower.contains($0) }
        guard matchesQuota else { return nil }

        if lower.contains("week") || lower.contains("7-day") || lower.contains("7d") {
            return .weekly
        }
        if lower.contains("5-hour") || lower.contains("5 hour") || lower.contains("5hr") || lower.contains("5h") {
            return .fiveHour
        }
        return .unspecified
    }

    @discardableResult
    public static func applyResetsIfExpired(_ quota: inout QuotaState, now: Date = Date()) -> Bool {
        var changed = false

        if let reset5h = quota.fiveHourResetAt, reset5h <= now {
            quota.fiveHourResetAt = nil
            quota.fiveHourRemainingPct = 100
            quota.fiveHourSource = .synced
            quota.lastErrorMessage = nil
            quota.lastUpdatedAt = now
            changed = true
        }

        if let reset1w = quota.weeklyResetAt, reset1w <= now {
            quota.weeklyResetAt = nil
            quota.weeklyRemainingPct = 100
            quota.weeklySource = .synced
            quota.lastErrorMessage = nil
            quota.lastUpdatedAt = now
            changed = true
        }

        return changed
    }

    public static func recordExhaustion(_ match: QuotaErrorMatch, message: String, in quota: inout QuotaState, now: Date = Date()) {
        quota.lastErrorMessage = message
        quota.lastUpdatedAt = now

        switch match {
        case .fiveHour:
            quota.fiveHourRemainingPct = 0
            quota.fiveHourSource = .exhausted
            if quota.fiveHourResetAt == nil {
                quota.fiveHourResetAt = now.addingTimeInterval(5 * 3600)
            }
        case .weekly:
            quota.weeklyRemainingPct = 0
            quota.weeklySource = .exhausted
            if quota.weeklyResetAt == nil {
                quota.weeklyResetAt = now.addingTimeInterval(7 * 24 * 3600)
            }
        case .unspecified:
            quota.fiveHourRemainingPct = 0
            quota.fiveHourSource = .exhausted
            if quota.fiveHourResetAt == nil {
                quota.fiveHourResetAt = now.addingTimeInterval(5 * 3600)
            }
        }
    }

    @discardableResult
    public static func applyProbeJSON(_ data: Data, to quota: inout QuotaState, now: Date = Date()) -> Bool {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let payload = try? decoder.decode(QuotaProbePayload.self, from: data) else {
            return false
        }

        var updated = false
        if let five = payload.fiveHourRemainingPct {
            quota.fiveHourRemainingPct = min(100, max(0, five))
            quota.fiveHourSource = .probe
            updated = true
        }
        if let reset5 = payload.fiveHourResetAt {
            quota.fiveHourResetAt = reset5
        }
        if let week = payload.weeklyRemainingPct {
            quota.weeklyRemainingPct = min(100, max(0, week))
            quota.weeklySource = .probe
            updated = true
        }
        if let reset1w = payload.weeklyResetAt {
            quota.weeklyResetAt = reset1w
        }
        if updated {
            quota.lastUpdatedAt = now
            quota.lastErrorMessage = nil
        }
        return updated
    }

    @discardableResult
    public static func runProbeIfConfigured(command: String, quota: inout QuotaState, now: Date = Date()) -> Bool {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", trimmed]

        let outPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return false
        }

        let deadline = Date().addingTimeInterval(5.0)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if process.isRunning {
            process.terminate()
            return false
        }

        guard process.terminationStatus == 0 else { return false }
        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        return applyProbeJSON(data, to: &quota, now: now)
    }
}
