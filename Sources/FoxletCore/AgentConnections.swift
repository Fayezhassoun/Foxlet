import Foundation
import Darwin

/// Known local agent formats. No workspace/project settings, hosted hooks or
/// bot credentials. One-click installation is deliberately lifecycle-only.
public enum AgentProvider:String, CaseIterable, Identifiable, Codable, Sendable {
    case codex, claude, antigravity, cursor
    public var id:String { rawValue }
    public var name:String {
        switch self {
        case .codex: return "Codex"
        case .claude: return "Claude Code"
        case .cursor: return "Cursor"
        case .antigravity: return "Antigravity"
        }
    }
    public var relativePath:String {
        switch self {
        case .codex: return ".codex/hooks.json"
        case .claude: return ".claude/settings.json"
        case .cursor: return ".cursor/hooks.json"
        case .antigravity: return ".gemini/config/hooks.json"
        }
    }
    public var events:[String] {
        switch self {
        case .codex: return ["UserPromptSubmit","Stop","Interrupt"]
        case .claude: return ["UserPromptSubmit","Stop","StopFailure","SessionEnd"]
        case .cursor: return ["beforeSubmitPrompt","stop"]
        case .antigravity: return ["PreInvocation","Stop"]
        }
    }
    var section:String { self == .antigravity ? "foxlet-status" : "hooks" }
    public static func quoted(_ binary:String) -> String {
        "'" + binary.replacingOccurrences(of:"'",with:"'\\''") + "'"
    }
    public func command(_ binary:String) -> String { "\(Self.quoted(binary)) hook \(rawValue)" }
    func entry(_ event:String,binary:String,flags:String = "") -> [String:Any] {
        let timeout = flags.isEmpty ? (["SessionEnd","Interrupt"].contains(event) ? 3 : 5) : 55
        var item:[String:Any] = ["command":command(binary)+flags,"timeout":timeout]
        if self == .cursor {
            if flags == " --follow-up" { item["loop_limit"] = 1 }
            return item
        }
        item["type"] = "command"
        if self == .antigravity { return item }
        return ["hooks":[item]]
    }
    public func configuration(binary:String,permissions:Bool = false,followUp:Bool = false,
                              toolUpdates:Bool = false) -> String {
        var hooks:[String:Any] = [:]
        var names = events
        if toolUpdates {
            if self == .cursor { names += ["preToolUse","postToolUse"] }
            else { names += ["SessionStart","PreToolUse","PostToolUse"] }
        }
        if permissions && (self == .codex || self == .claude) { names.append("PermissionRequest") }
        for name in names {
            let wait = name.lowercased() == "stop" && self != .antigravity && followUp
            let flag = name == "PermissionRequest" ? " --approval" : (wait ? " --follow-up" : "")
            hooks[name] = [entry(name,binary:binary,flags:flag)]
        }
        var config:[String:Any] = [section:hooks]
        if self == .cursor { config["version"] = 1 }
        guard let bytes = try? JSONSerialization.data(withJSONObject:config,options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes])
        else { return "" }
        return String(decoding: bytes,as:UTF8.self)
    }
}

public struct AgentConnections:Codable,Equatable,Sendable {
    public struct Client:Codable,Equatable,Sendable,Identifiable {
        public var provider:AgentProvider
        public var id:String { provider.id }
        public var helper:String
        /// Only entries we inserted are eligible for removal.
        public var inserted:[String]
        public var addedSection:Bool
        public var addedVersion:Bool
        public var createdFile:Bool
        public var backup:UUID?
        public init(provider:AgentProvider,helper:String,inserted:[String] = [],addedSection:Bool = false,
                    addedVersion:Bool = false,createdFile:Bool = false,backup:UUID? = nil) {
            self.provider = provider; self.helper = helper; self.inserted = inserted
            self.addedSection = addedSection; self.addedVersion = addedVersion
            self.createdFile = createdFile; self.backup = backup
        }
    }
    public var version = 1
    public var hermes:[HermesProfile] = []
    public var clients:[Client] = []
    public var count:Int { hermes.count + clients.count }
    public init() {}
}

/// Manages only the explicitly selected clients. The receipt contains no other
/// app settings. File backups stay local in a 0700 directory outside the bundle.
public struct ConnectionStore:Sendable {
    public let base:URL
    public let home:URL
    public let helper:String
    public var file:URL { base.appendingPathComponent("Connections.json") }
    public var backups:URL { base.appendingPathComponent("Agent Backups",isDirectory:true) }
    public init(base:URL = StorePaths().base,home:URL = FileManager.default.homeDirectoryForCurrentUser,helper:String) {
        self.base = base; self.home = home; self.helper = helper
    }
    public func configurationURL(_ provider:AgentProvider) -> URL {
        home.appendingPathComponent(provider.relativePath)
    }
    private func checkedDirectory(_ url:URL) throws {
        var s = stat()
        guard lstat(url.path,&s) == 0, s.st_uid == geteuid(), s.st_mode & S_IFMT == S_IFDIR,
              s.st_mode & 0o022 == 0 else { throw ToolError("Check folder ownership and permissions at \(url.path).") }
    }
    private func checkLocation(_ provider:AgentProvider) throws {
        var url = home
        for part in provider.relativePath.split(separator:"/").dropLast() {
            url.appendPathComponent(String(part),isDirectory:true)
            try checkedDirectory(url)
        }
    }
    private struct Original {
        var bytes:Data?
        var mode:mode_t = 0o600
    }
    private func read(_ url:URL) throws -> Original {
        var info = stat()
        guard lstat(url.path,&info) == 0 else {
            if errno == ENOENT { return Original() }
            throw ToolError("Cannot check \(url.lastPathComponent).")
        }
        guard info.st_uid == geteuid(),info.st_mode & S_IFMT == S_IFREG,info.st_nlink == 1,
              info.st_size <= 2_097_152,info.st_mode & 0o022 == 0 else {
            throw ToolError("Use a regular, privately owned settings file under 2 MB.")
        }
        let fd = open(url.path,O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw ToolError("Cannot open \(url.lastPathComponent).") }
        let handle = FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer { try? handle.close() }
        var opened = stat()
        guard fstat(fd,&opened) == 0,opened.st_ino == info.st_ino,opened.st_dev == info.st_dev else {
            throw ToolError("Settings changed while reading. Try again.")
        }
        let bytes = try handle.read(upToCount:2_097_153) ?? Data()
        guard bytes.count <= 2_097_152, bytes.count == info.st_size else { throw ToolError("Check the size of the settings file.") }
        return Original(bytes:bytes,mode:info.st_mode & 0o777)
    }
    private func replace(_ url:URL,was:Original,with bytes:Data?) throws {
        guard bytes != was.bytes else { return }
        let temp = url.deletingLastPathComponent().appendingPathComponent(".foxlet-\(UUID().uuidString).tmp")
        if let bytes {
            let fd = open(temp.path,O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW,0o600)
            guard fd >= 0 else { throw ToolError("Cannot prepare the settings file.") }
            let handle = FileHandle(fileDescriptor:fd,closeOnDealloc:true)
            do {
                try handle.write(contentsOf:bytes)
                guard fchmod(fd,was.mode) == 0 else { throw ToolError("Cannot preserve the settings permissions.") }
                try handle.synchronize()
                try handle.close()
            } catch { try? handle.close(); unlink(temp.path); throw error }
        }
        defer { if bytes != nil { unlink(temp.path) } }
        let current = try read(url)
        guard current.bytes == was.bytes,current.mode == was.mode else {
            throw ToolError("Settings changed during setup. Review the current file and retry.")
        }
        if bytes == nil {
            guard unlink(url.path) == 0 else { throw ToolError("Could not remove the empty Foxlet hook file.") }
        } else if was.bytes == nil {
            guard link(temp.path,url.path) == 0 else { throw ToolError("Could not create \(url.lastPathComponent).") }
        } else {
            guard rename(temp.path,url.path) == 0 else { throw ToolError("Could not update \(url.lastPathComponent).") }
        }
    }
    private func decode(_ original:Original) throws -> AgentConnections {
        guard let bytes = original.bytes else { return AgentConnections() }
        guard let value = try? JSONDecoder().decode(AgentConnections.self,from:bytes),value.version == 1,
              Set(value.clients.map(\.provider)).count == value.clients.count,
              value.hermes.count <= 32, Set(value.hermes.map(\.id)).count == value.hermes.count,
              value.hermes.allSatisfy({ HermesProfile.accepts($0.id) && $0 == HermesProfile(id:$0.id,alias:$0.name) }) else {
            throw ToolError("Foxlet’s connection list is unreadable. Check Connections.json.")
        }
        return value
    }
    public func load() throws -> AgentConnections { try decode(read(file)) }
    private func encoded(_ value:AgentConnections) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]
        return try encoder.encode(value)
    }
    private func backup(_ bytes:Data) throws -> UUID {
        try StorePaths.privateDirectory(backups)
        try checkedDirectory(backups)
        let id = UUID()
        try replace(backupFile(id),was:Original(),with:bytes)
        return id
    }
    public func backupFile(_ id:UUID) -> URL { backups.appendingPathComponent(id.uuidString+".json") }
    @discardableResult public func setHermes(_ profiles:[HermesProfile]) throws -> AgentConnections {
        try StorePaths.privateDirectory(base)
        try checkedDirectory(base)
        let before = try read(file)
        var roster = try decode(before)
        roster.hermes = profiles
        let data = try encoded(roster)
        _ = try decode(Original(bytes:data))
        try replace(file,was:before,with:data)
        return roster
    }
    typealias Object = [String:Any]
    private func json(_ data:Data?) throws -> Object {
        guard let data else { return [:] }
        guard let object = (try? JSONSerialization.jsonObject(with:data)) as? Object else {
            throw ToolError("The existing settings aren’t a JSON object. Use the manual setup instead.")
        }
        return object
    }
    private func settings(_ provider:AgentProvider,_ config:Object,adding:Bool) throws -> Object {
        if adding && config["disableAllHooks"] as? Bool == true { throw ToolError("Hooks are disabled in this client.") }
        if provider == .cursor,let version = config["version"], String(describing:version) != "1" || !(version is NSNumber) {
            throw ToolError("Unsupported Cursor hook format.")
        }
        if let value = config[provider.section] {
            guard let section = value as? Object, !adding || section["enabled"] as? Bool != false else {
                throw ToolError("That hook section is disabled or uses a different format.")
            }
            return section
        }
        return [:]
    }
    private func same(_ lhs:Object,_ rhs:Object) -> Bool { NSDictionary(dictionary:lhs).isEqual(to:rhs) }
    private func matching(_ obj:Object,_ event:String,provider:AgentProvider,binary:String) -> Bool {
        same(obj,provider.entry(event,binary:binary))
    }
    public func installed(_ client:AgentConnections.Client) -> Bool {
        let p = client.provider
        do {
            try checkLocation(p)
            let config = try json(read(configurationURL(p)).bytes)
            let hooks = try settings(p,config,adding:true)
            return client.helper == helper && (p != .cursor || config["version"] as? Int == 1) &&
                p.events.allSatisfy { event in
                    (hooks[event] as? [Object])?.contains { matching($0,event,provider:p,binary:helper) } == true
                }
        } catch { return false }
    }
    @discardableResult public func set(_ provider:AgentProvider,enabled:Bool) throws -> AgentConnections {
        try StorePaths.privateDirectory(base)
        try checkedDirectory(base)
        try checkLocation(provider)
        let url = configurationURL(provider)
        let receipt = try read(file)
        var roster = try decode(receipt)
        let original = try read(url)
        var object = try json(original.bytes)
        let initial = object
        let old = roster.clients.first(where:{ $0.provider == provider })
        if !enabled && old == nil { return roster }
        var hooks = try settings(provider,object,adding:enabled)
        var client = old ?? AgentConnections.Client(provider:provider,helper:helper,
            addedSection:object[provider.section] == nil,addedVersion:provider == .cursor && object["version"] == nil,
            createdFile:original.bytes == nil)
        if enabled {
            guard client.helper == helper else { throw ToolError("Remove the old connection before moving the helper.") }
            guard helper.hasPrefix("/"), !helper.contains("\n"), !helper.contains("\r"),
                  FileManager.default.isExecutableFile(atPath:helper) else { throw ToolError("Foxlet’s helper is missing.") }
            if provider == .cursor { object["version"] = 1 }
            for event in provider.events {
                let current = hooks[event] ?? []
                guard var list = current as? [Object] else { throw ToolError("Use the manual setup for these existing hooks.") }
                if list.contains(where:{ matching($0,event,provider:provider,binary:helper) }) { continue }
                let commands = list.flatMap { [$0] + ($0["hooks"] as? [Object] ?? []) }
                if commands.contains(where:{ ($0["command"] as? String)?.contains("foxlet-bridge") == true }) {
                    throw ToolError("This agent already has a custom Foxlet command. Review it before adding another.")
                }
                list.append(provider.entry(event,binary:helper))
                hooks[event] = list
                if !client.inserted.contains(event) { client.inserted.append(event) }
            }
            object[provider.section] = hooks
        } else {
            for event in client.inserted where provider.events.contains(event) {
                guard var list = hooks[event] as? [Object],let index = list.firstIndex(where:{
                    matching($0,event,provider:provider,binary:client.helper)
                }) else { continue }
                list.remove(at:index)
                if list.isEmpty { hooks.removeValue(forKey:event) } else { hooks[event] = list }
            }
            if hooks.isEmpty && client.addedSection { object.removeValue(forKey:provider.section) }
            else if object[provider.section] != nil { object[provider.section] = hooks }
            if client.addedVersion && hooks.isEmpty && object["version"] as? Int == 1 { object.removeValue(forKey:"version") }
        }
        var updated = original.bytes
        if !same(initial,object) {
            if let bytes = original.bytes {
                let id = try backup(bytes)
                if enabled && client.backup == nil { client.backup = id }
            }
            if !enabled,client.createdFile,object.isEmpty {
                updated = nil
            } else if !enabled,let id = client.backup,let prior = try? read(backupFile(id)).bytes,
                      let content = try? json(prior),same(content,object) {
                updated = prior
            } else {
                var bytes = try JSONSerialization.data(withJSONObject:object,options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes])
                bytes.append(10)
                guard bytes.count <= 2_097_152,try same(json(bytes),object) else { throw ToolError("Cannot preserve all settings.") }
                updated = bytes
            }
        }
        if let index = roster.clients.firstIndex(where:{ $0.provider == provider }) {
            if enabled { roster.clients[index] = client } else { roster.clients.remove(at:index) }
        } else if enabled { roster.clients.append(client) }
        let newReceipt = try encoded(roster)
        try replace(url,was:original,with:updated)
        do {
            try replace(file,was:receipt,with:newReceipt)
        } catch {
            do {
                try replace(url,was:Original(bytes:updated,mode:updated == nil ? 0o600 : original.mode),with:original.bytes)
            } catch { throw ToolError("Settings changed during setup. Check the agent backups before retrying.") }
            throw error
        }
        return roster
    }
}
