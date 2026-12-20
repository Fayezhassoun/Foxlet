import Foundation

/// A display-only subset. Intentionally omit account identity, tokens and credit operations.
public struct CodexLimits:Equatable, Sendable {
    public struct Window:Equatable, Sendable {
        public let used:Int
        public let duration:Int?
        public let resets:Date?
        public let name:String
        fileprivate init?(object:Any?,label:String) {
            guard let obj = object as? [String:Any], let value = obj["usedPercent"] as? NSNumber,
                  CFGetTypeID(value) != CFBooleanGetTypeID(),value.doubleValue.isFinite,(0...100).contains(value.doubleValue) else { return nil }
            used = Int(value.doubleValue.rounded())
            let minutes = obj["windowDurationMins"] as? Int ?? 0
            duration = minutes > 0 ? minutes : nil
            if minutes <= 0 { name = label }
            else if minutes % 1440 == 0 { name = "\(minutes/1440)d" }
            else if minutes % 60 == 0 { name = "\(minutes/60)h" }
            else { name = "\(minutes)m" }
            if let epoch = obj["resetsAt"] as? NSNumber, CFGetTypeID(epoch) != CFBooleanGetTypeID(),
               (1...253402300799).contains(epoch.doubleValue) {
                resets = Date(timeIntervalSince1970:epoch.doubleValue)
            } else { resets = nil }
        }
    }
    public let windows:[Window]
    public let date:Date
    public var summary:String { windows.map{ "\($0.name) \($0.used)%" }.joined(separator:" · ") }
    public init(result:[String:Any],date:Date = Date()) throws {
        let map = result["rateLimitsByLimitId"] as? [String:Any]
        guard let bucket = (map?["codex"] ?? result["rateLimits"]) as? [String:Any] else {
            throw ToolError("No Codex limits returned for this account.")
        }
        windows = [Window(object:bucket["primary"],label:"Primary"),Window(object:bucket["secondary"],label:"Secondary")].compactMap { $0 }
        guard !windows.isEmpty else { throw ToolError("This account has no time-based limits to display.") }
        self.date = date
    }
}

/// A diagnostic for the three user-level lifecycle events only. Never grants trust.
/// If the user also has hooks on these events, be conservative until all are trusted.
public struct CodexHookCheck:Sendable,Equatable {
    public let enabled:Bool
    public let trusted:Bool
    public var label:String { !enabled ? "Disabled in Codex" : trusted ? "Trusted by Codex" : "Review /hooks" }
    public init(result:[String:Any],config:URL) throws {
        let expected = ["userPromptSubmit","stop","interrupt"]
        guard let entries = result["data"] as? [[String:Any]],let entry = entries.first,
              let hooks = entry["hooks"] as? [[String:Any]] else { throw ToolError("Codex could not list hooks.") }
        let matching = hooks.filter { hook in
            guard let source = hook["sourcePath"] as? String,hook["source"] as? String == "user",
                  let name = hook["eventName"] as? String,expected.contains(name) else { return false }
            return URL(fileURLWithPath:source).standardizedFileURL == config.standardizedFileURL
        }
        guard Set(matching.compactMap { $0["eventName"] as? String }) == Set(expected) else {
            throw ToolError("Codex did not list all three events. Review /hooks for this environment.")
        }
        enabled = matching.allSatisfy { $0["enabled"] as? Bool == true }
        trusted = enabled && matching.allSatisfy { $0["trustStatus"] as? String == "trusted" }
    }
}
