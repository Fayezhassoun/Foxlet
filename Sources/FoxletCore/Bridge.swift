import Foundation
import Darwin

/// Only explicitly installed hooks talk to the listener. Never opens a network port or reads transcripts.
public struct AgentEvent: Sendable, Codable, Identifiable {
    public enum Phase: String, Sendable, Codable { case running, completed, stopped, approval, question, followUp, ready }
    public var id = UUID()
    public var client: String
    public var session: String
    public var project: String
    public var phase: Phase
    public var summary: String
    public var details: String
    public var date = Date()
    public var waits: Bool { phase == .approval || phase == .question || phase == .followUp }
    public var key: String { client + "/" + session }
    public init(client: String, session: String, project: String, phase: Phase, summary: String, details: String = "") {
        self.client = String(client.prefix(50))
        self.session = String(session.prefix(180))
        self.project = String(project.prefix(160))
        self.phase = phase
        self.summary = String(summary.prefix(200))
        self.details = details
    }
    public static func hook(data: Data, client: String, followUp: Bool = false) throws -> AgentEvent {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String:Any],
              let event = object["hook_event_name"] as? String ?? object["hookEventName"] as? String ?? object["event"] as? String else {
            throw ToolError("Invalid hook data.")
        }
        let roots = object["workspace_roots"] as? [String] ?? object["workspacePaths"] as? [String]
        let cwd = (object["cwd"] as? String ?? "").or(roots?.first ?? "")
        let project = (cwd as NSString).lastPathComponent.or(client)
        let session = ["session_id","conversation_id","conversationId","thread_id"]
            .compactMap { object[$0] as? String }.first(where:{ !$0.isEmpty }) ?? project
        let call = object["toolCall"] as? [String:Any]
        let tool = (object["tool_name"] as? String ?? call?["name"] as? String ?? "").or("Tool")
        let phase: Phase
        let title: String
        var details = ""
        switch event.lowercased() {
        case "sessionstart": phase = .ready; title = "Session started"
        case "stop":
            let firstTurn = ["Codex","Claude Code"].contains(client) && object["stop_hook_active"] as? Bool == false
            let cursor = client == "Cursor" && object["status"] as? String == "completed" && object["loop_count"] as? Int == 0
            if followUp && (firstTurn || cursor) {
                phase = .followUp
                title = "Turn complete · Follow up?"
                let last = (object["last_assistant_message"] as? String ?? "").trimmed
                if last.isEmpty { details = "The turn is complete. Send one more instruction or finish." }
                else if last.utf8.count > 12000 { details = "… Final excerpt\n\n" + String(decoding:last.utf8.suffix(12000),as:UTF8.self) }
                else { details = last }
            } else if client == "Cursor" && ["aborted","error"].contains(object["status"] as? String ?? "") {
                phase = .stopped; title = "Turn stopped"
            } else { phase = .completed; title = "Turn complete" }
        case "subagentstop": phase = .completed; title = "Subagent finished"
        case "sessionend", "interrupt", "stopfailure": phase = .stopped; title = "Session stopped"
        case "userpromptsubmit", "beforesubmitprompt", "preinvocation": phase = .running; title = "Working"
        case "posttooluse", "aftershellexecution": phase = .running; title = "Finished \(tool)"
        case "permissionrequest":
            guard ["Codex", "Claude Code"].contains(client), let input = object["tool_input"],
                  JSONSerialization.isValidJSONObject(input), !cwd.isEmpty else { throw ToolError("Review in the agent.") }
            let bytes = try JSONSerialization.data(withJSONObject: input, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            guard bytes.count < 24000, cwd.utf8.count < 2048 else { throw ToolError("Review large inputs in the agent.") }
            phase = .approval
            title = "Use \(tool)?"
            details = "\(cwd)\n\n\(tool)\n\(String(decoding: bytes, as: UTF8.self))"
            // Do not display ambiguous bidirectional controls in approval text.
            if details.unicodeScalars.contains(where: { $0.properties.generalCategory == .format }) {
                throw ToolError("Review formatted inputs in the agent.")
            }
        default: phase = .running; title = tool == "Tool" ? event : tool
        }
        return AgentEvent(client: client, session: session, project: project, phase: phase, summary: title, details: details)
    }
}

public struct BridgeReply: Sendable, Codable {
    public enum Decision: String, Sendable, Codable { case received, allow, deny, reply, deferToHost }
    public var decision: Decision
    public var text: String
    public init(_ decision: Decision, text: String = "") { self.decision = decision; self.text = text }
    public func hookOutput(for event: AgentEvent) -> String? {
        if event.phase == .followUp, decision == .reply, !text.trimmed.isEmpty, text.utf8.count <= 8000,
           ["Codex","Claude Code","Cursor"].contains(event.client) {
            let output = event.client == "Cursor" ? ["followup_message":text] : ["decision":"block","reason":text]
            guard let data = try? JSONSerialization.data(withJSONObject:output) else { return nil }
            return String(decoding:data,as:UTF8.self)
        }
        guard event.phase == .approval, decision == .allow || decision == .deny else { return nil }
        var detail = ["behavior":decision.rawValue]
        if decision == .deny { detail["message"] = "Denied by user in Foxlet." }
        let object: [String:Any] = ["hookSpecificOutput":["hookEventName":"PermissionRequest","decision":detail] as [String:Any]]
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}

public enum BridgeSocket {
    public static let lifetime: TimeInterval = 45
    public static var path: String { StorePaths().bridge.appendingPathComponent("agent.sock").path }
    static func address(_ path: String, operation: (UnsafePointer<sockaddr>,socklen_t)->Int32) throws -> Int32 {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8) + [0]
        guard bytes.count <= MemoryLayout.size(ofValue: addr.sun_path) else { throw ToolError("Socket path too long.") }
        withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: bytes) }
        let length = socklen_t(MemoryLayout<sockaddr_un>.size)
        addr.sun_len = UInt8(length)
        return withUnsafePointer(to: &addr) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { operation($0,length) }
        }
    }
    static func configure(_ fd: Int32, timeout: Int) {
        var time = timeval(tv_sec: timeout, tv_usec: 0), enabled: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &time, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &time, socklen_t(MemoryLayout<timeval>.size))
        _ = fcntl(fd,F_SETFD,FD_CLOEXEC)
    }
    static func sameUser(_ fd: Int32) -> Bool {
        var uid: uid_t = 0, gid: gid_t = 0
        return getpeereid(fd, &uid, &gid) == 0 && uid == geteuid()
    }
    static func matchesPeer(_ fd: Int32, expected: URL?) -> Bool {
        guard sameUser(fd) else { return false }
        guard let expected else { return true }
        var pid: pid_t = -1
        var n = socklen_t(MemoryLayout<pid_t>.size)
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &n) == 0, pid > 0 else { return false }
        var bytes = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &bytes, 4096) > 0 else { return false }
        let peer = URL(fileURLWithPath:String(cString:bytes)).resolvingSymlinksInPath().standardizedFileURL
        return peer == expected.resolvingSymlinksInPath().standardizedFileURL
    }
    static func send<T: Encodable>(_ value: T, to fd: Int32) throws {
        var data = try JSONEncoder().encode(value)
        data.append(10)
        guard data.count <= 65000 else { throw ToolError("Message too long.") }
        try data.withUnsafeBytes { p in
            var pos = 0
            while pos < p.count {
                let sent = Darwin.send(fd, p.baseAddress!.advanced(by: pos), p.count-pos, 0)
                guard sent > 0 else { throw ToolError("Could not send message.") }
                pos += sent
            }
        }
    }
    static func receive<T: Decodable>(_ type: T.Type, from fd: Int32) throws -> T {
        var bytes = [UInt8](repeating: 0, count: 8192), data = Data()
        while data.count <= 65000 {
            let count = Darwin.read(fd, &bytes, bytes.count)
            guard count > 0 else { throw ToolError("No reply from Foxlet.") }
            data.append(contentsOf: bytes[..<count])
            if let newline = data.firstIndex(of: 10) {
                return try JSONDecoder().decode(T.self, from: data.prefix(upTo: newline))
            }
        }
        throw ToolError("Message too long.")
    }
    public static func request(_ event: AgentEvent, at path: String = path, expectedApp: URL? = nil) throws -> BridgeReply {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw ToolError("Socket unavailable.") }
        defer { close(fd) }
        configure(fd, timeout: event.waits ? Int(lifetime)+2 : 3)
        let status = try address(path) { connect(fd,$0,$1) }
        guard status == 0, matchesPeer(fd, expected:expectedApp) else { throw ToolError("Open Foxlet and enable the bridge in Agents.") }
        try send(event, to: fd)
        return try receive(BridgeReply.self, from: fd)
    }
}

public final class BridgeListener {
    public typealias Handler = (AgentEvent, @escaping (BridgeReply) -> Void) -> Void
    private var source: DispatchSourceRead?
    private let path: String
    private let queue = DispatchQueue(label: "local.fox.Foxlet.bridge")
    private let slots = DispatchSemaphore(value: 12)
    private let expectedHelper: URL?
    public init(path: String = BridgeSocket.path, expectedHelper: URL? = nil) {
        self.path = path
        self.expectedHelper = expectedHelper
    }
    public func start(_ handler: @escaping Handler) throws {
        guard source == nil else { return }
        let parent = URL(fileURLWithPath:path).deletingLastPathComponent()
        try StorePaths.privateDirectory(parent)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw ToolError("Socket unavailable.") }
        var bound = false
        defer { if !bound { close(fd) } }
        var sb = stat()
        if lstat(path, &sb) == 0 {
            guard sb.st_uid == geteuid(), sb.st_mode & S_IFMT == S_IFSOCK else { throw ToolError("Bridge path in use.") }
            let probe = socket(AF_UNIX, SOCK_STREAM, 0)
            guard probe >= 0 else { throw ToolError("Cannot check existing bridge.") }
            defer { close(probe) }
            guard try BridgeSocket.address(path, operation: { connect(probe,$0,$1) }) != 0, errno == ECONNREFUSED else {
                throw ToolError("Foxlet is already listening.")
            }
            unlink(path)
        }
        guard try BridgeSocket.address(path, operation: { bind(fd,$0,$1) }) == 0,
              chmod(path, 0o600) == 0, listen(fd, 16) == 0 else { throw ToolError("Cannot start the local bridge.") }
        bound = true
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        let slots = self.slots, helper = self.expectedHelper
        source.setEventHandler {
            let client = accept(fd, nil, nil)
            guard client >= 0 else { return }
            guard BridgeSocket.matchesPeer(client,expected:helper), slots.wait(timeout: .now()) == .success else { close(client); return }
            _ = fcntl(client, F_SETFL, 0)
            BridgeSocket.configure(client, timeout: 3)
            DispatchQueue.global(qos: .userInitiated).async {
                defer { slots.signal(); close(client) }
                guard let event = try? BridgeSocket.receive(AgentEvent.self, from: client) else { return }
                let pending = PendingReply()
                DispatchQueue.main.async { handler(event) { pending.set($0) } }
                let reply = pending.wait(event.waits ? BridgeSocket.lifetime : 2)
                try? BridgeSocket.send(reply, to: client)
            }
        }
        source.setCancelHandler { close(fd) }
        self.source = source
        source.resume()
    }
    public func stop() {
        guard let source else { return }
        unlink(path)
        source.cancel()
        self.source = nil
    }
    deinit { stop() }
}

private final class PendingReply {
    private let condition = NSCondition()
    private var reply: BridgeReply?
    func set(_ value: BridgeReply) {
        condition.lock()
        defer { condition.unlock() }
        if reply == nil { reply = value; condition.signal() }
    }
    func wait(_ timeout: TimeInterval) -> BridgeReply {
        let limit = Date().addingTimeInterval(timeout)
        condition.lock()
        defer { condition.unlock() }
        while reply == nil && condition.wait(until: limit) {}
        return reply ?? BridgeReply(.deferToHost)
    }
}
