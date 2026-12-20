import SwiftUI
import Foundation
import FoxletCore

@MainActor @Observable
final class AgentHub {
    @ObservationIgnored weak var owner: Workspace?
    @ObservationIgnored private var listener: BridgeListener?
    @ObservationIgnored private var replies: [UUID:(BridgeReply)->Void] = [:]
    var events: [AgentEvent] = []
    var pending: [AgentEvent] = []
    var selected: UUID?
    var connected = false
    var issue: String?
    @ObservationIgnored var socketPath: String?
    var chats:[ChatRoute:ChatThread] = [:]
    var chatRoute:ChatRoute?
    var lastChatRoute:ChatRoute?
    var roster = AgentConnections() {
        didSet { if oldValue != roster { pruneChats() } }
    }
    var live:[String:HermesActivity] = [:]
    var verifiedClients:Set<AgentProvider> = []
    var firstReading = true
    var syncIssue:String?
    var changedSettings = false
    var loading = false
    var hookCheck:CodexHookCheck?
    var checkingHooks = false
    @ObservationIgnored private var checkTask:Task<CodexHookCheck,Error>?
    @ObservationIgnored private var loadTask:Task<Void,Never>?
    @ObservationIgnored private var gatewayTask:Task<HermesGateway.Snapshot?,Never>?
    @ObservationIgnored private var lastReading:HermesGateway.Snapshot?
    @ObservationIgnored private var lastFull = Date.distantPast
    @ObservationIgnored private var lastRefresh = Date.distantPast
    @ObservationIgnored private var lastConfig = Date.distantPast
    var runningCount:Int { events.filter { $0.phase == .running }.count + live.values.reduce(0){ $0+$1.running } }
    var waitingCount:Int { pending.count + live.values.reduce(0){ $0+$1.waiting } }
    var activeHermes:HermesProfile? {
        roster.hermes.first { (live[$0.id]?.waiting ?? 0) > 0 } ?? roster.hermes.first { (live[$0.id]?.count ?? 0) > 0 }
    }
    var selectedEvent: AgentEvent? { pending.first(where: { $0.id == selected }) ?? pending.first }
    func clearActivity() {
        events.removeAll { $0.phase != .running && !($0.client == "Hermes" && $0.phase == .ready) }
    }

    func connect() {
        guard !connected, let owner else { return }
        let path = owner.isolated ? owner.paths.base.appendingPathComponent("sock").path : BridgeSocket.path
        let socket = BridgeListener(path:path,expectedHelper:URL(fileURLWithPath:binary))
        do {
            try socket.start { [weak self] event, reply in
                MainActor.assumeIsolated {
                    guard let self, self.connected else { reply(BridgeReply(.deferToHost)); return }
                    self.receive(event, reply:reply)
                }
            }
            listener = socket; socketPath = path; connected = true; issue = nil; owner.prefs.bridgeEnabled = true
            refresh(force:true)
        } catch { issue = error.localizedDescription; owner.prefs.bridgeEnabled = false }
    }
    func disconnect(disable: Bool = false) {
        cancelRefresh()
        checkTask?.cancel(); checkTask = nil; hookCheck = nil; checkingHooks = false
        roster = AgentConnections(); live = [:]; verifiedClients = []; lastReading = nil; firstReading = true
        syncIssue = nil; lastConfig = .distantPast; lastRefresh = .distantPast
        listener?.stop(); listener = nil; socketPath = nil; connected = false
        for reply in replies.values { reply(BridgeReply(.deferToHost)) }
        pending = []; replies = [:]; events = []; selected = nil
        if disable { owner?.prefs.bridgeEnabled = false }
    }
    func receive(_ input: AgentEvent, reply: @escaping (BridgeReply)->Void) {
        var event = input
        event.date = Date()
        guard replies[event.id] == nil else { reply(BridgeReply(.deferToHost)); return }
        if event.waits {
            guard !event.details.isEmpty else { reply(BridgeReply(.deferToHost)); return }
            if event.phase == .followUp { events.removeAll { $0.key == event.key } }
            pending.append(event); replies[event.id] = reply
            if selected == nil { selected = event.id }
            owner?.notify("\(event.client) needs you","text.bubble.fill",duration:4)
        } else {
            event.details = ""
            events.removeAll { $0.key == event.key }
            events.insert(event,at:0)
            trimActivity()
            reply(BridgeReply(.received))
            if event.phase == .completed { owner?.notify("\(event.project) finished","checkmark.circle.fill") }
        }
        owner?.host?.relayout()
    }
    func resolve(_ id: UUID, _ reply: BridgeReply) {
        guard let event = pending.first(where: { $0.id == id }), let deliver = replies.removeValue(forKey:id) else { return }
        let expired = Date().timeIntervalSince(event.date) >= BridgeSocket.lifetime - 1
        deliver(expired ? BridgeReply(.deferToHost) : reply)
        if event.phase == .followUp, !events.contains(where:{ $0.key == event.key }) {
            var status = event
            let sent = !expired && reply.decision == .reply
            status.details = ""; status.phase = sent ? .running : .completed
            status.summary = sent ? "Follow-up sent" : "Turn complete"
            status.date = Date()
            events.insert(status,at:0)
            trimActivity()
        }
        pending.removeAll { $0.id == id }
        if selected == id { selected = pending.first?.id }
        owner?.host?.relayout()
    }
    func tick(_ time: Date) {
        if connected { refresh() }
        for e in pending where time.timeIntervalSince(e.date) >= BridgeSocket.lifetime-1 { resolve(e.id,BridgeReply(.deferToHost)) }
        if events.last.map({ time.timeIntervalSince($0.date) > 86400 }) == true {
            events.removeAll { time.timeIntervalSince($0.date) > 86400 && !($0.client == "Hermes" && $0.phase == .ready) }
        }
    }
    private func trimActivity() {
        // A busy profile should not push the other agents' running sessions off the panel.
        var ended = 0
        events = Array(events.filter {
            if $0.phase == .running || ($0.client == "Hermes" && $0.phase == .ready) { return true }
            ended += 1
            return ended <= 40
        }.prefix(256))
    }
    var binary: String {
        Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/foxlet-bridge").path
    }
    var quoted:String { AgentProvider.quoted(binary) }
    func configuration(_ provider:String,permissions:Bool,followUp:Bool = false,toolUpdates:Bool = false) -> String {
        AgentProvider(rawValue:provider)?.configuration(binary:binary,permissions:permissions,followUp:followUp,toolUpdates:toolUpdates) ?? ""
    }

    var store:ConnectionStore {
        let home = owner?.isolated == true ? owner!.paths.base.appendingPathComponent("TestHome") : FileManager.default.homeDirectoryForCurrentUser
        return ConnectionStore(base:owner?.paths.base ?? StorePaths().base,home:home,helper:binary)
    }
    private func cancelRefresh() {
        loadTask?.cancel(); loadTask = nil
        gatewayTask?.cancel(); gatewayTask = nil
        loading = false
    }
    func refresh(force:Bool = false) {
        guard connected,let owner,!owner.isolated,!changedSettings else { return }
        if force { cancelRefresh() }
        guard loadTask == nil else { return }
        let now = Date(), visible = owner.expanded && owner.page == .agents
        let configDue = force || now.timeIntervalSince(lastConfig) >= (visible ? 10 : 60)
        let interval:TimeInterval = visible || live.values.contains(where:{ $0.count > 0 }) ? 0.9 : 1.9
        guard configDue || (!roster.hermes.isEmpty && now.timeIntervalSince(lastRefresh) >= interval) else { return }
        lastRefresh = now
        let store = self.store
        let full = force || now.timeIntervalSince(lastFull) >= (visible ? 4 : 12)
        let cached = full ? nil : lastReading
        if configDue { lastConfig = now }
        if full { lastFull = now }
        if force { loading = true }
        loadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { self.loadTask = nil; self.gatewayTask = nil; self.loading = false } }
            if configDue {
                let read = Task.detached(priority:.utility) { () throws -> (AgentConnections,Set<AgentProvider>) in
                    let roster = try store.load()
                    let clients = Set(roster.clients.filter { store.installed($0) }.map(\.provider))
                    return (roster,clients)
                }
                do {
                    let (roster,clients) = try await read.value
                    guard !Task.isCancelled,self.connected else { return }
                    if self.roster != roster { self.roster = roster }
                    if self.verifiedClients != clients { self.verifiedClients = clients }
                    self.syncIssue = nil
                } catch {
                    guard !Task.isCancelled,self.connected else { return }
                    self.syncIssue = error.localizedDescription
                    self.roster = AgentConnections(); self.live = [:]; self.lastReading = nil
                    return
                }
            }
            guard !self.roster.hermes.isEmpty else {
                if !self.live.isEmpty { self.live = [:] }
                self.lastReading = nil; self.firstReading = true
                return
            }
            let ids = self.roster.hermes.map(\.id)
            let task = Task.detached(priority:.utility) { try? HermesGateway(home:store.home).snapshot(for:ids,reusing:cached) }
            self.gatewayTask = task
            let snapshot = await task.value
            guard !Task.isCancelled,self.connected else { return }
            self.lastReading = snapshot
            self.updateHermes(snapshot?.active ?? [:])
        }
    }

    func updateHermes(_ activity:[String:HermesActivity]) {
        let previous = live
        firstReading = false
        guard previous != activity else { return }
        live = activity
        for profile in roster.hermes {
            guard let reading = activity[profile.id], reading != previous[profile.id] else { continue }
            let session = "profile/" + profile.id
            let prior = previous[profile.id]
            // Loss of the gateway is never reported as a successful completion.
            guard reading.count > 0 || (prior?.count ?? 0) > 0 else { continue }
            let waiting = reading.waiting > 0
            let label = waiting ? "Needs input in Hermes" : reading.count == 0 ? "Idle" : reading.label
            let event = AgentEvent(client:"Hermes",session:session,project:profile.name,
                                   phase:reading.count == 0 ? .completed : .ready,summary:label)
            events.removeAll { $0.key == event.key }
            events.insert(event,at:0)
            if waiting && (prior?.waiting ?? 0) == 0 {
                owner?.notify("\(profile.name) needs input in Hermes","text.bubble.fill",duration:4)
            } else if reading.count == 0 {
                owner?.notify("\(profile.name) is idle","checkmark.circle.fill")
            }
        }
        let unavailable = Set(roster.hermes.filter { activity[$0.id] == nil }.map { "profile/" + $0.id })
        events.removeAll { $0.client == "Hermes" && unavailable.contains($0.session) && $0.phase == .ready }
        trimActivity()
        owner?.host?.relayout()
    }

    func change(_ provider:AgentProvider?,add:Bool) {
        guard connected,!changedSettings else { return }
        let store = self.store
        let previous = roster.hermes
        cancelRefresh()
        changedSettings = true
        Task { @MainActor [weak self] in
            let change = Task.detached(priority:.userInitiated) { () throws -> AgentConnections in
                if let provider { return try store.set(provider,enabled:add) }
                if !add { return try store.setHermes([]) }
                let snapshot = try HermesGateway(home:store.home).snapshot()
                guard snapshot.active.count == snapshot.names.count,!snapshot.active.isEmpty
                else { throw ToolError("Hermes did not confirm every profile. Try again when online.") }
                let profiles = snapshot.names.map { id in
                    HermesProfile(id:id,alias:previous.first(where:{ $0.id == id })?.name)
                }
                return try store.setHermes(profiles)
            }
            guard let self else { return }
            defer { self.changedSettings = false; self.refresh(force:true) }
            do {
                let value = try await change.value
                guard self.connected else { return }
                self.roster = value
                if provider == .codex { self.hookCheck = nil }
                if !add {
                    let name = provider?.name ?? "Hermes"
                    self.events.removeAll { $0.client == name }
                    if provider == nil { self.live = [:]; self.lastReading = nil }
                }
                self.owner?.notify(add ? (provider == nil ? "Hermes profiles added" : "Status hooks added") : "Connection removed")
            } catch { self.owner?.fail(error) }
        }
    }
    func checkCodex() {
        guard !checkingHooks,connected,owner?.isolated == false else { return }
        guard let executable = CodexUsageClient.installed else {
            owner?.fail(ToolError("Could not locate Codex.")); return
        }
        let config = store.configurationURL(.codex)
        let task = Task.detached(priority:.utility) { try CodexUsageClient.checkHooks(from:executable,config:config) }
        checkTask = task; checkingHooks = true
        Task { @MainActor [weak self] in
            let result = await task.result
            guard let self,!task.isCancelled,self.connected else { return }
            self.checkTask = nil; self.checkingHooks = false
            switch result {
            case .success(let check): self.hookCheck = check
            case .failure(let error): self.hookCheck = nil; self.owner?.fail(error)
            }
        }
    }
}
