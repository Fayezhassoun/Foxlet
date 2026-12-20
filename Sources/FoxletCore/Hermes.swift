import Foundation
import Darwin

/// Only liveness and counts. No chat, session ids, tool arguments, or access tokens.
public struct HermesProfile: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public var name: String
    public static func accepts(_ value: String) -> Bool {
        guard (1...64).contains(value.utf8.count), value.first != "-" else { return false }
        return value.utf8.allSatisfy { (97...122).contains($0) || (65...90).contains($0) ||
            (48...57).contains($0) || $0 == 45 || $0 == 95 }
    }
    public init(id: String, alias: String? = nil) {
        self.id = id
        let label = (alias ?? "").trimmed
        let valid = !label.isEmpty && label.count <= 40 && !label.unicodeScalars.contains {
            $0.properties.generalCategory == .format || CharacterSet.controlCharacters.contains($0)
        }
        let pretty = id.replacingOccurrences(of:"-",with:" ").replacingOccurrences(of:"_",with:" ").capitalized
        name = valid ? label : (id == "default" ? "Hermes" : pretty)
    }
}

public struct HermesActivity: Equatable, Sendable {
    public let count: Int
    public let waiting: Int
    public var running: Int { count - waiting }
    public init(count:Int, waiting:Int = 0) {
        self.count = max(count,0)
        self.waiting = min(max(waiting,0),self.count)
    }
    public var label: String {
        if waiting > 0 { return running == 0 ? "Needs input" : "\(running) active · \(waiting) waiting" }
        return count == 0 ? "Online" : count == 1 ? "Working" : "\(count) running"
    }
}

/// Read-only Hermes Agent protocol v1. The sole command asks for per-profile
/// counts. Decoder deliberately has no fields for chat identifiers or text.
public struct HermesGateway: Sendable {
    public let root: URL
    public init(home:URL = FileManager.default.homeDirectoryForCurrentUser) {
        root = home.appendingPathComponent(".hermes", isDirectory:true)
    }
    private struct State:Decodable {
        let pid: Int32
        let gateway_state: String
        let served_profiles: [String]?
        let active_agents: Int?
    }
    struct Request:Encodable {
        let verb = "active-work"
        let id = 1
        let `protocol` = 1
        let params:[String:String]
        init(_ profile:String) { params = ["profile":profile] }
    }
    struct Response:Decodable {
        let ok:Bool
        let `protocol`:Int
        struct Work:Decodable { let waiting_for_user:Bool? }
        struct Result:Decodable {
            let pid:Int32
            let profile:String
            let active_agents:Int
            let active_work:[Work]
        }
        let result:Result?
        func activity(profile:String, pid:Int32) throws -> HermesActivity {
            guard ok, self.protocol == 1, let r = result, r.profile == profile, r.pid == pid,
                  (0...10_000).contains(r.active_agents), r.active_work.count == r.active_agents
            else { throw ToolError("Hermes did not confirm the requested profile.") }
            return HermesActivity(count:r.active_agents,waiting:r.active_work.filter { $0.waiting_for_user == true }.count)
        }
    }
    public struct Snapshot:Sendable {
        public var names:[String]
        public var active:[String:HermesActivity]
        public var total:Int?
        public var pid:Int32
        public init(names:[String] = [],active:[String:HermesActivity] = [:],total:Int? = nil,pid:Int32 = 0) {
            self.names = names; self.active = active; self.total = total; self.pid = pid
        }
    }

    private func ready() throws -> State {
        let state = root.appendingPathComponent("gateway_state.json")
        var info = stat()
        guard lstat(root.path,&info) == 0, info.st_uid == geteuid(), info.st_mode & S_IFMT == S_IFDIR,
              info.st_mode & 0o022 == 0,
              lstat(state.path,&info) == 0, info.st_uid == geteuid(), info.st_mode & S_IFMT == S_IFREG,
              info.st_size > 0, info.st_size <= 1_048_576,
              let header = try? JSONDecoder().decode(State.self,from:Data(contentsOf:state)),
              header.pid > 1, header.gateway_state == "running",
              lstat(socketPath,&info) == 0, info.st_uid == geteuid(), info.st_mode & S_IFMT == S_IFSOCK,
              info.st_mode & 0o077 == 0
        else { throw ToolError("Start the local Hermes gateway and try again.") }
        return header
    }
    private var socketPath: String { root.appendingPathComponent("gateway.sock").path }
    private func activity(_ profile:String, pid:Int32) throws -> HermesActivity {
        let fd = socket(AF_UNIX,SOCK_STREAM,0)
        guard fd >= 0 else { throw ToolError("Hermes is unavailable.") }
        defer { close(fd) }
        BridgeSocket.configure(fd,timeout:1)
        var peer:pid_t = -1
        var length = socklen_t(MemoryLayout<pid_t>.size)
        guard try BridgeSocket.address(socketPath,operation:{ connect(fd,$0,$1) }) == 0,
              BridgeSocket.sameUser(fd),
              getsockopt(fd,SOL_LOCAL,LOCAL_PEERPID,&peer,&length) == 0, peer == pid else {
            throw ToolError("Could not verify the local Hermes gateway.")
        }
        try BridgeSocket.send(Request(profile),to:fd)
        return try BridgeSocket.receive(Response.self,from:fd).activity(profile:profile,pid:pid)
    }
    /// Reuse a recently verified idle reading until the gateway's count changes.
    /// Always refresh active profiles, changed gateways and explicit manual refreshes.
    public func snapshot(for profiles:[String]? = nil,reusing idle:Snapshot? = nil) throws -> Snapshot {
        let state = try ready()
        var names:[String] = []
        for id in (state.served_profiles ?? ["default"]) where HermesProfile.accepts(id) && !names.contains(id) {
            if names.count == 32 { break }
            names.append(id)
        }
        var result = Snapshot(names:names,total:state.active_agents,pid:state.pid)
        let requested = names.filter { profiles?.contains($0) ?? true }
        if let idle, idle.pid == state.pid, state.active_agents == 0, idle.total == 0, idle.names == names,
           idle.active.count == requested.count, requested.allSatisfy({ idle.active[$0]?.count == 0 }) {
            result.active = idle.active
            return result
        }
        let deadline = ProcessInfo.processInfo.systemUptime + 2.5
        for profile in requested {
            if Task.isCancelled || ProcessInfo.processInfo.systemUptime > deadline { break }
            do { result.active[profile] = try activity(profile,pid:state.pid) }
            catch { if result.active.isEmpty { throw ToolError("Hermes did not return a local activity reading.") } }
        }
        return result
    }
}
