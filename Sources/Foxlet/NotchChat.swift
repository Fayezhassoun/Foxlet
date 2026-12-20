import Foundation
import SwiftUI
import FoxletCore

struct ChatLine: Identifiable, Equatable {
    enum Speaker { case me, agent, notice }
    let id = UUID()
    let speaker:Speaker
    let text:String
    let blocks:[ChatBlock]
    let date = Date()
    init(_ speaker:Speaker,_ text:String) {
        self.speaker = speaker; self.text = text
        self.blocks = speaker == .agent ? ChatBlock.parse(text) : []
    }
}

/// One in-memory thread and one unfinished turn at most per saved profile.
/// The CLI owns its own history. Nothing here is encoded into Foxlet's library.
@MainActor @Observable
final class ChatThread {
    let route:ChatRoute
    var draft = ""
    var lines:[ChatLine] = []
    var session:String?
    var unread = false
    var needsNewChat = false
    var partial = ""
    var sending:Bool { turn != nil }
    var turn:UUID?
    var focus = UUID()
    var editorID = UUID()
    @ObservationIgnored var worker:Task<ChatAnswer,Error>?
    init(_ route:ChatRoute) { self.route = route }

    var hasContent:Bool { !lines.isEmpty || !draft.isEmpty }
    var overLimit:Bool { draft.utf8.count > ChatRoute.maxBytes || draft.utf8.contains(0) }
    var canSend:Bool { !sending && !needsNewChat && !overLimit && !draft.trimmed.isEmpty }
    func add(_ speaker:ChatLine.Speaker,_ text:String) {
        lines.append(ChatLine(speaker,text))
        // Bound in-memory display history without changing the provider's context.
        if lines.count > 120 { lines.removeFirst(lines.count - 120) }
    }
    func clear() {
        turn = nil
        worker?.cancel(); worker = nil
        lines = []; draft = ""; partial = ""; session = nil
        needsNewChat = false; unread = false; focus = UUID(); editorID = UUID()
    }
}

extension AgentHub {
    func supportsChat(_ route:ChatRoute) -> Bool {
        // A standalone Cursor status hook must never be treated as consent to
        // send messages to Grok, which shares the Agents Window hook format.
        route != .coding(.cursor) || owner?.isolated == true || AgentApps.grok != nil
    }
    var chatRoutes:[ChatRoute] {
        roster.hermes.map { .hermes($0.id) } + roster.clients.map { ChatRoute.coding($0.provider) }.filter(supportsChat)
    }
    var chat:ChatThread? { chatRoute.flatMap { chats[$0] } }
    var showingChat:Bool { connected && pending.isEmpty && chat != nil }
    var unreadChats:Int { chats.values.filter(\.unread).count }
    var sendingChats:Int { chats.values.filter(\.sending).count }
    var nextUnread:ChatRoute? { chatRoutes.first { chats[$0]?.unread == true } }
    var nextSending:ChatRoute? { chatRoutes.first { chats[$0]?.sending == true } }
    func title(_ route:ChatRoute) -> String {
        switch route {
        case .hermes(let id): return roster.hermes.first { $0.id == id }?.name ?? "Hermes"
        case .coding(let p): return AgentApps.label(p)
        }
    }
    func client(_ route:ChatRoute) -> URL? {
        guard let owner,supportsChat(route) else { return nil }
        // The isolated app can only discover clients in its own temporary home.
        return route.installed(home:store.home,base:store.base,system:!owner.isolated)
    }
    func pruneChats() {
        let routes = Set(chatRoutes)
        for key in Array(chats.keys) where !routes.contains(key) {
            chats.removeValue(forKey:key)?.clear()
        }
        if let route = lastChatRoute,!routes.contains(route) { lastChatRoute = nil }
        if let route = chatRoute,!routes.contains(route) { closeChat() }
    }
    func selectChat(_ route:ChatRoute) {
        guard connected,chatRoutes.contains(route) else { return }
        if chats[route] == nil { chats[route] = ChatThread(route) }
        chatRoute = route; lastChatRoute = route
        if pending.isEmpty { chat?.unread = false }
        chat?.focus = UUID()
        owner?.host?.relayout()
    }
    func closeChat() {
        chatRoute = nil
        owner?.host?.relayout()
    }
    // Menus can outlive a roster refresh. Resolve by the stable route, never
    // by a row index or a display name shared by two different profiles.
    func openChat(_ route:ChatRoute) {
        guard connected, chatRoutes.contains(route) else { return }
        selectChat(route)
        owner?.navigate(.agents)
    }
    func openChatBadge() {
        if let route = nextUnread ?? nextSending { selectChat(route) }
        owner?.navigate(.agents)
    }
    func quickChat() {
        if pending.isEmpty,let route = nextUnread ?? lastChatRoute ?? chatRoutes.first {
            selectChat(route)
        }
        owner?.navigate(.agents)
    }
    func stopChat(_ thread:ChatThread) {
        guard thread.sending, chats[thread.route] === thread else { return }
        thread.turn = nil; thread.worker?.cancel(); thread.worker = nil
        if !thread.partial.isEmpty { thread.add(.agent,thread.partial) }
        thread.partial = ""
        thread.add(.notice,"Stopped waiting. The agent may still finish in its own app.")
        thread.focus = UUID()
        owner?.host?.relayout()
    }
    func sendChat(_ thread:ChatThread) {
        guard let owner, connected, showingChat, thread === chat, thread.canSend,
              chatRoutes.contains(thread.route) else { return }
        let route = thread.route
        guard let url = client(route) else {
            owner.fail(ToolError(route.installHint)); return
        }
        let request:ChatRequest
        do {
            request = try ChatRequest(route:route,executable:url,
                workspace:owner.paths.base.appendingPathComponent("Chat Workspaces",isDirectory:true),
                message:thread.draft,resume:thread.session)
        } catch { owner.fail(error); return }
        let turn = UUID(), home = store.home
        thread.turn = turn; thread.unread = false; thread.partial = ""
        thread.add(.me,thread.draft)
        thread.draft = ""; thread.focus = UUID()
        let worker = Task.detached(priority:.userInitiated) { [weak thread] in
            try ChatTransport.run(request,home:home) { [weak thread] text in
                Task { @MainActor [weak thread] in
                    guard let thread,thread.turn == turn else { return }
                    thread.partial = text
                }
            }
        }
        thread.worker = worker
        owner.host?.relayout()
        Task { @MainActor [weak self,weak thread] in
            let result = await worker.result
            guard let self,let thread,thread.turn == turn,self.chats[route] === thread,
                  self.connected,let owner = self.owner else { return }
            thread.turn = nil; thread.worker = nil; thread.partial = ""
            let visible = owner.expanded && owner.page == .agents && !owner.infoCard &&
                self.showingChat && self.chatRoute == route
            thread.unread = !visible
            let name = self.title(route)
            switch result {
            case .success(let answer):
                thread.session = answer.session
                thread.add(.agent,answer.text)
                thread.needsNewChat = answer.session == nil
                if !visible { owner.notify("\(name) replied","bubble.left.fill") }
            case .failure(let error):
                thread.add(.notice,(error as? ToolError)?.localizedDescription ?? "The chat client closed. Check its setup.")
                if !visible { owner.notify("Check your \(name) chat","exclamationmark.bubble.fill",error:true) }
            }
            owner.host?.relayout()
        }
    }
}
