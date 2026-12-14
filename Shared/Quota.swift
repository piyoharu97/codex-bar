import Foundation

struct QuotaWindow: Codable, Sendable {
    let usedPercent: Double
    let windowDurationMins: Int?
    let resetsAt: Double?
    var remaining: Double { max(0, min(100, 100 - usedPercent)) }
    var title: String {
        guard let minutes = windowDurationMins, minutes > 0 else { return "利用枠" }
        if minutes == 10080 { return "週間" }
        if minutes % 1440 == 0 { return "\(minutes / 1440)日" }
        if minutes % 60 == 0 { return "\(minutes / 60)時間" }
        return "\(minutes)分"
    }
    var reset: Date? { resetsAt.map(Date.init(timeIntervalSince1970:)) }
}
struct QuotaBucket: Decodable {
    let planType: String?
    let limitId: String?
    let primary: QuotaWindow?
    let secondary: QuotaWindow?
}
struct LimitsResponse: Decodable {
    let rateLimits: QuotaBucket?
    let rateLimitsByLimitId: [String: QuotaBucket]?
    func snapshot(now: Date = Date()) throws -> Snapshot {
        // Never silently substitute a model-specific bucket for the Codex account bucket.
        let bucket: QuotaBucket?
        if let map = rateLimitsByLimitId, !map.isEmpty { bucket = map["codex"] }
        else if rateLimits?.limitId == nil || rateLimits?.limitId == "codex" { bucket = rateLimits }
        else { bucket = nil }
        guard let bucket else { throw FetchError.unsupported }
        let windows = [bucket.primary, bucket.secondary].compactMap { $0 }
        guard windows.allSatisfy({ $0.usedPercent.isFinite && (0...100).contains($0.usedPercent) }) else {
            throw FetchError.protocolError
        }
        return Snapshot(updatedAt: now,
                        fiveHour: windows.first { $0.windowDurationMins == 300 },
                        weekly: windows.first { $0.windowDurationMins == 10080 },
                        error: nil,
                        planType: bucket.planType, windows: windows)
    }
}
struct Snapshot: Codable, Sendable {
    var updatedAt: Date?
    var fiveHour: QuotaWindow?
    var weekly: QuotaWindow?
    var error: String?
    var planType: String? = nil
    var windows: [QuotaWindow]? = nil
    var visibleWindows: [QuotaWindow] {
        (windows ?? [fiveHour, weekly].compactMap { $0 })
            .sorted { ($0.windowDurationMins ?? Int.max) < ($1.windowDurationMins ?? Int.max) }
    }
    var planName: String? {
        guard let value = planType?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        let names = ["free": "Free", "go": "Go", "plus": "Plus", "prolite": "Pro", "pro": "Pro (More)", "promax": "Pro (Max)", "team": "Team",
                     "business": "Business", "enterprise": "Enterprise", "edu": "Edu"]
        return names[value.lowercased()] ?? String(value.prefix(48)).replacingOccurrences(of: "_", with: " ").capitalized
    }
    static let empty = Snapshot(error: "アプリを開いて初回更新")
    func stale(at date: Date) -> Bool { updatedAt.map { date.timeIntervalSince($0) > 1800 } ?? true }
}
enum FetchError: Error, LocalizedError {
    case executable, timeout, protocolError, unavailable, unsupported
    var errorDescription: String? {
        switch self {
        case .executable: return "Codex実行ファイルを選択してください"
        case .timeout: return "取得がタイムアウトしました。接続を確認"
        case .protocolError: return "Codexの応答形式を確認できません。CLIを更新"
        case .unavailable: return "取得できません。CodexのChatGPTログインと接続を確認"
        case .unsupported: return "Codex共通枠が返されません。このアカウントでは未提供"
        }
    }
}
