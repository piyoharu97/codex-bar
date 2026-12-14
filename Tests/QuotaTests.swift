import Foundation
@main struct QuotaTests {
    static func main() throws {
        func parse(_ json: String) throws -> Snapshot {
            try JSONDecoder().decode(LimitsResponse.self, from: Data(json.utf8)).snapshot()
        }
        let reversed = try parse(#"{"rateLimitsByLimitId":{"codex":{"primary":{"usedPercent":40,"windowDurationMins":10080,"resetsAt":1900000000},"secondary":{"usedPercent":12.5,"windowDurationMins":300}}}}"#)
        assert(reversed.fiveHour?.remaining == 87.5)
        assert(reversed.weekly?.remaining == 60)
        assert(reversed.weekly?.reset == Date(timeIntervalSince1970: 1900000000))
        let weekly = try parse(#"{"rateLimits":{"primary":{"usedPercent":100,"windowDurationMins":10080},"secondary":null}}"#)
        assert(weekly.fiveHour == nil && weekly.weekly?.remaining == 0)
        assert(weekly.visibleWindows.count == 1 && weekly.visibleWindows[0].title == "週間")
        assert(reversed.visibleWindows.count == 2 && reversed.visibleWindows[0].title == "5時間")
        let pro = try parse(#"{"rateLimits":{"planType":"prolite","primary":{"usedPercent":12,"windowDurationMins":10080},"secondary":null}}"#)
        assert(pro.planName == "Pro" && pro.visibleWindows.count == 1)
        let plus = try parse(#"{"rateLimits":{"planType":"plus","primary":{"usedPercent":25,"windowDurationMins":300},"secondary":{"usedPercent":40,"windowDurationMins":10080}}}"#)
        assert(plus.planName == "Plus" && plus.visibleWindows.count == 2)
        let proTwoWindows = try parse(#"{"rateLimits":{"planType":"prolite","primary":{"usedPercent":25,"windowDurationMins":300},"secondary":{"usedPercent":40,"windowDurationMins":10080}}}"#)
        assert(proTwoWindows.visibleWindows.count == 2) // The actual windows, not the plan name, determine the layout.
        let oldCache = try JSONDecoder().decode(Snapshot.self, from: Data(#"{"fiveHour":null,"weekly":{"usedPercent":35,"windowDurationMins":10080}}"#.utf8))
        assert(oldCache.visibleWindows.count == 1 && oldCache.planName == nil)
        let newCache = try JSONDecoder().decode(Snapshot.self, from: JSONEncoder().encode(pro))
        assert(newCache.planName == "Pro" && newCache.visibleWindows.count == 1)
        let unrecognizedPlan = Snapshot(planType: "future_plan")
        assert(unrecognizedPlan.planName == "Future Plan")
        assert(Snapshot(planType: "pro").planName == "Pro (More)")
        assert(Snapshot(planType: "promax").planName == "Pro (Max)")
        let unknown = try parse(#"{"rateLimits":{"primary":{"usedPercent":0,"windowDurationMins":15}}}"#)
        assert(unknown.fiveHour == nil && unknown.weekly == nil)
        assert(unknown.visibleWindows.count == 1 && unknown.visibleWindows[0].title == "15分")
        do {
            _ = try parse(#"{"rateLimitsByLimitId":{"other":{"primary":{"usedPercent":3,"windowDurationMins":300}}}}"#)
            fatalError("Must not substitute a model bucket")
        } catch FetchError.unsupported { }
        do {
            _ = try parse(#"{"rateLimits":{"primary":{"usedPercent":101,"windowDurationMins":300}}}"#)
            fatalError("Invalid percentage must fail")
        } catch FetchError.protocolError { }
        assert(Snapshot(updatedAt: Date(timeIntervalSince1970: 0)).stale(at: Date(timeIntervalSince1970: 1801)))
        if CommandLine.arguments.count > 1 {
            let url = URL(fileURLWithPath: CommandLine.arguments[1])
            let snapshot = try CodexClient(executable: url).fetch(timeout: 2)
            assert(snapshot.fiveHour?.remaining == 75 && snapshot.weekly?.remaining == 60)
            assert(snapshot.planName == "Pro")
            let cached = String(data: try JSONEncoder().encode(snapshot), encoding: .utf8)!
            assert(!cached.contains("email") && !cached.contains("not-stored"))
        }
        print("PASS: window mapping, missing windows, timestamp, bucket selection, validation, stale state, RPC fixture")
    }
}
