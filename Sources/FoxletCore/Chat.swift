import Foundation

/// A route is always selected from the bridge's saved roster. A session returned
/// by one route is never reused for another, even for two Hermes profiles.
public enum ChatRoute: Equatable, Hashable, Sendable, Identifiable {
    case hermes(String)
    case coding(AgentProvider)
    public var id:String {
        switch self {
        case .hermes(let id): return "hermes-" + id
        case .coding(let p): return p.id
        }
    }
    public var service:String {
        switch self {
        case .hermes: return "Hermes"
        case .coding(.cursor): return "Grok Build"
        case .coding(let p): return p.name
        }
    }
    public var mode:String {
        switch self {
        case .hermes: return "Hermes · Chat"
        case .coding(.codex): return "Read-only workspace"
        case .coding(.claude): return "Chat · Tools off"
        case .coding(.antigravity): return "Plan mode"
        case .coding(.cursor): return "Grok CLI · Chat"
        }
    }
    public var commandName:String {
        switch self {
        case .hermes: return "hermes"
        case .coding(.codex): return "codex"
        case .coding(.cursor): return "grok"
        case .coding(.claude): return "claude"
        case .coding(.antigravity): return "agy"
        }
    }
    public var installHint:String {
        switch self {
        case .hermes: return "Install Hermes Agent and start its local gateway."
        case .coding(.codex): return "Install the ChatGPT desktop app or Codex CLI."
        case .coding(.claude): return "Install Claude Code or open Code in the Claude desktop app."
        case .coding(.antigravity): return "Install the Antigravity CLI (agy)."
        case .coding(.cursor): return "Install the Grok Build CLI (grok) and sign in."
        }
    }

    /// Avoid the desktop editor wrappers which open a window or install other software.
    /// No executable path is read from the agent configuration or a chat message.
    public func installed(home:URL = FileManager.default.homeDirectoryForCurrentUser,
                          base:URL = StorePaths().base, system:Bool = true) -> URL? {
        let fm = FileManager.default
        var urls:[URL] = []
        if system {
            switch self {
            case .hermes: urls.append(URL(fileURLWithPath:"/Applications/Hermes Agent.app/Contents/Resources/agent-payload/bin/hermes"))
            case .coding(.codex):
                urls += [
                    URL(fileURLWithPath:"/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"),
                    URL(fileURLWithPath:"/Applications/Codex.app/Contents/Resources/codex")
                ]
            default: break
            }
        }
        urls.append(home.appendingPathComponent(".local/bin/\(commandName)"))
        if system {
            for prefix in ["/opt/homebrew/bin","/usr/local/bin"] {
                urls.append(URL(fileURLWithPath:prefix).appendingPathComponent(commandName))
            }
        }
        if self == .coding(.cursor) {
            urls.append(home.appendingPathComponent(".grok/bin/grok"))
            urls.append(base.appendingPathComponent("Clients/grok"))
        }
        if self == .coding(.claude) {
            let code = home.appendingPathComponent("Library/Application Support/Claude/claude-code",isDirectory:true)
            let versions = ((try? fm.contentsOfDirectory(atPath:code.path)) ?? [])
                .filter { $0.range(of:"^[0-9]+([.][0-9]+)+$",options:.regularExpression) != nil }
                .sorted { $0.compare($1,options:.numeric) == .orderedDescending }
            for version in versions.prefix(12) {
                let folder = code.appendingPathComponent(version)
                let builds = ((try? fm.contentsOfDirectory(atPath:folder.path)) ?? []).sorted()
                for build in builds.prefix(16) where build.range(of:"^[A-Za-z0-9_-]+$",options:.regularExpression) != nil {
                    urls.append(folder.appendingPathComponent(build+"/claude.app/Contents/MacOS/claude"))
                }
            }
        }
        return urls.first { url in
            var directory:ObjCBool = false
            return fm.fileExists(atPath:url.path,isDirectory:&directory) && !directory.boolValue &&
                fm.isExecutableFile(atPath:url.path)
        }
    }

    public static let maxBytes = 32_768
    public static func accepts(session:String) -> Bool {
        guard (1...180).contains(session.utf8.count),
              let first = session.utf8.first, (48...57).contains(first) || (65...90).contains(first) || (97...122).contains(first),
              !["latest","last","current"].contains(session.lowercased()) else { return false }
        return session.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || [45,46,58,95].contains($0)
        }
    }
}

public struct ChatRequest:Sendable {
    public let route:ChatRoute
    public let executable:URL
    public let folder:URL
    public let arguments:[String]
    public let input:Data
    public let resume:String?
    public let expectedID:String?
    public init(route:ChatRoute,executable:URL,workspace:URL,message:String,resume:String? = nil) throws {
        guard !message.trimmed.isEmpty, !message.utf8.contains(0), message.utf8.count <= ChatRoute.maxBytes else {
            throw ToolError("Enter a message up to 32 KB.")
        }
        if let resume,!ChatRoute.accepts(session:resume) { throw ToolError("Start a new chat. This session ID is invalid.") }
        self.route = route; self.executable = executable; self.resume = resume
        var data = Data(message.utf8)
        var args:[String]
        var identifier = resume
        switch route {
        case .hermes(let id):
            guard HermesProfile.accepts(id) else { throw ToolError("Invalid Hermes profile.") }
            // The local Hermes client turns an explicit empty toolset string into [].
            // Resume only by the exact ID returned to this profile's previous turn.
            // The gateway freezes cwd at creation from Process.currentDirectoryURL.
            // Its parser advertises --no-restore-cwd, but gateway mode rejects it
            // before reading stdin. No directory override is needed on resume.
            args = ["--profile",id,"chat","--oneshot","--query-file","-","--format","stream-json"]
            if let resume { args += ["--resume",resume] }
            else { args += ["--toolsets",""] }
        case .coding(.codex):
            args = ["exec","--json","--sandbox","read-only","--no-subagents","--skip-git-repo-check"]
            if let resume { args += ["resume",resume] }
            args.append("-")
        case .coding(.claude):
            args = ["--print","--input-format","text","--output-format","stream-json","--verbose",
                    "--include-partial-messages","--disable-slash-commands","--strict-mcp-config",
                    "--permission-mode","dontAsk","--permission-prompts","none","--tools",""]
            if let resume { args += ["--resume",resume] }
        case .coding(.antigravity):
            args = ["--input-format","stream-json","--output-format","stream-json","--mode","plan",
                    "--disable-slash-commands","--sandbox"]
            if let resume { args += ["--conversation",resume] }
            data = try JSONSerialization.data(withJSONObject:["event":"user","message":["content":message]] as [String:Any])
            data.append(10)
        case .coding(.cursor):
            // Grok's prompt-file adapter reads the inherited pipe. Nothing is written to a prompt file.
            args = ["--prompt-file","/dev/stdin","--verbatim","--output-format","plain","--no-subagents",
                    "--disable-web-search","--permission-mode","dontAsk","--tools",""]
            if let resume { args += ["--resume",resume] }
            else {
                let fresh = UUID().uuidString.lowercased()
                identifier = fresh
                args += ["--session-id",fresh]
            }
        }
        self.arguments = args; self.input = data; self.expectedID = identifier
        self.folder = workspace.appendingPathComponent(route.id,isDirectory:true)
    }
}

public struct ChatAnswer:Sendable,Equatable {
    public let text:String
    public let session:String?
    public init(text:String,session:String?) { self.text = text; self.session = session }
}

/// Accept visible assistant text only. Never return arbitrary stderr, tool payloads,
/// thinking blocks, environment dumps, usage records or prompts to the view.
public struct ChatDecoder {
    private let route:ChatRoute
    public private(set) var session:String?
    public private(set) var text = ""
    private var failure:String?
    private var finished = false
    private var plain = Data()
    private var received = 0
    private var terminalText:String?
    private var newMessage = false
    private typealias Object = [String:Any]
    public init(route:ChatRoute,session:String? = nil) {
        self.route = route; self.session = session
    }
    private mutating func record(_ candidate:Any?) {
        guard let id = candidate as? String,ChatRoute.accepts(session:id) else { return }
        session = id
    }
    private mutating func append(_ chunk:Any?) {
        if let part = chunk as? String,!part.isEmpty {
            if newMessage { text = ""; newMessage = false }
            text += part
        }
    }
    private mutating func error(_ raw:Any?) {
        if let value = raw as? String { failure = String(value.prefix(4096)) }
        else if let value = raw as? Object,let reason = value["message"] as? String { failure = String(reason.prefix(4096)) }
        else { failure = "error" }
    }
    public mutating func consume(_ data:Data) throws {
        received += data.count
        guard received <= 32*1024*1024 else { throw ToolError("This reply was too large. Ask for a shorter answer.") }
        if route == .coding(.cursor) {
            guard plain.count+data.count <= 1_048_576 else { throw ToolError("This reply was too large.") }
            plain.append(data)
            return
        }
        guard !finished,let obj = (try? JSONSerialization.jsonObject(with:data)) as? Object else { return }
        let type = obj["type"] as? String ?? ""
        switch route {
        case .hermes:
            switch type {
            case "system" where obj["subtype"] as? String == "init": record(obj["session_id"])
            case "text": append(obj["text"])
            case "result":
                record(obj["session_id"])
                if (obj["exit_code"] as? Int ?? 0) != 0 || !(obj["error"] as? String ?? "").isEmpty {
                    error(obj["error"])
                } else { terminalText = obj["text"] as? String }
                finished = true
            default: break
            }
        case .coding(.codex):
            switch type {
            case "thread.started": record(obj["thread_id"])
            case "item.completed":
                if let item = obj["item"] as? Object,item["type"] as? String == "agent_message",
                   item["phase"] as? String != "commentary",let value = item["text"] as? String {
                    text = value
                }
            case "turn.completed": finished = true; failure = nil
            case "turn.failed": error(obj["error"]); finished = true
            case "error": error(obj["message"])
            default: break
            }
        case .coding(.claude):
            switch type {
            case "system" where obj["subtype"] as? String == "init": record(obj["session_id"])
            case "stream_event":
                guard let e = obj["event"] as? Object else { return }
                if e["type"] as? String == "message_start" { newMessage = true }
                if e["type"] as? String == "content_block_delta",let delta = e["delta"] as? Object,
                   delta["type"] as? String == "text_delta" { append(delta["text"]) }
            case "assistant":
                if let message = obj["message"] as? Object,let parts = message["content"] as? [Object] {
                    let visible = parts.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator:"\n")
                    if !visible.isEmpty { text = visible }
                }
            case "result":
                record(obj["session_id"])
                if obj["is_error"] as? Bool == true || (obj["subtype"] as? String ?? "success") != "success" {
                    error(obj["result"] ?? obj["subtype"])
                } else { terminalText = obj["result"] as? String }
                finished = true
            default: break
            }
        case .coding(.antigravity):
            switch obj["event"] as? String {
            case "step_update":
                if let update = obj["step_update"] as? Object { append(update["text_delta"]) }
            case "result":
                guard let result = obj["result"] as? Object else { return }
                record(result["conversation_id"])
                let status = (result["status"] as? String ?? "").uppercased()
                if status.contains("ERROR") || status.contains("FAIL") || status.contains("CANCEL") ||
                    !(result["error"] as? String ?? "").isEmpty { error(result["error"]) }
                else { terminalText = result["response"] as? String }
                finished = true
            default: break
            }
        case .coding(.cursor): break
        }
        guard text.utf8.count <= 1_048_576 else { throw ToolError("This reply was too large.") }
    }

    public func finish(status:Int32,diagnostic:Data = Data()) throws -> ChatAnswer {
        let output = route == .coding(.cursor) ? String(decoding:plain,as:UTF8.self).trimmed :
            (terminalText?.trimmed.or(text.trimmed) ?? text.trimmed)
        let plainFailure = route == .coding(.cursor) && output.lowercased().hasPrefix("error:")
        guard status == 0,failure == nil,!plainFailure,finished || route == .coding(.cursor),
              !output.isEmpty,output.utf8.count <= 1_048_576 else {
            let hint = (failure ?? "") + " " + String(decoding:diagnostic.suffix(16_384),as:UTF8.self) +
                (plainFailure ? " " + String(output.prefix(1024)) : "")
            throw ToolError(Self.reason(hint,service:route.service,code:status))
        }
        return ChatAnswer(text:output,session:session)
    }
    static func reason(_ hint:String,service:String,code:Int32) -> String {
        let lower = hint.lowercased()
        func has(_ terms:[String]) -> Bool { terms.contains { lower.contains($0) } }
        if has(["not logged","not signed","sign in","log in","login required","unauthoriz","unauthenticated","authentication",
                "api key","api_key","api-key","credential","invalid token","401","no providers","no model configured","no auth","auth required"]) {
            return "Sign in to \(service) in its command-line client, then try again."
        }
        if has(["rate limit","quota","insufficient balance","credits","429"]) {
            return "\(service) is at its usage limit. Check your plan or try later."
        }
        if has(["input required","approval required","permission requested","permission denied"]) {
            return "\(service) needs permission or input. Review it in the original app."
        }
        if has(["no session","unknown session","session not found","not_found","no conversation","missing session","session id is invalid","no rollout"]) {
            return "This session is unavailable. Start a new chat with \(service)."
        }
        if has(["unsupported gateway cli options","gateway does not support creation options","unknown option","unrecognized argument","unexpected argument","unknown flag","invalid option","invalid value","usage:"]) {
            return "Check the installed \(service) CLI version. It rejected a chat option."
        }
        if has(["connection refused","gateway","timeout","timed out","network","offline","connect to","unreachable"]) {
            return "Couldn’t reach \(service). Check the connection and try again."
        }
        return code == 0 ? "\(service) returned no readable reply. Check its sign-in or start a new chat." :
            "\(service) couldn’t finish (exit \(code)). Check its command-line setup."
    }
}
