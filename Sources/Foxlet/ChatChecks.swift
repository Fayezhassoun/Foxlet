#if DEBUG
import AppKit
import FoxletCore
import Carbon.HIToolbox

extension IntegrationChecks {
    /// The debug app always uses synthetic clients in its *own* temporary home.
    static func prepareChatFixtures(_ app:Workspace) throws {
        guard app.isolated else { throw ToolError("A chat fixture needs a temporary home.") }
        let bin = app.agents.store.home.appendingPathComponent(".local/bin")
        try StorePaths.privateDirectory(bin)
        let script = #"""
        #!/bin/sh
        set -eu
        test -z "${CODEX_HOME:-}${HERMES_HOME:-}${ANTHROPIC_API_KEY:-}${OPENAI_API_KEY:-}${GROK_API_KEY:-}"
        prompt="$(cat)"
        case "$prompt" in
          hold) exec /bin/sleep 8 ;;
          error) echo "401 not logged in synthetic-secret" >&2; exit 1 ;;
          noid) printf '%s\n' '{"type":"result","exit_code":0,"text":"First reply only"}'; exit 0 ;;
        esac
        case "$0" in
        */hermes)
            test "$1" = "--profile" && test "$3" = "chat" && test "$6" = "-" || exit 4
            test "$(basename "$PWD")" = "hermes-$2" || exit 5
            case "$prompt" in
            "continue"*) test "${9}" = "--resume" && test "${10}" = "chat-$2" || exit 6 ;;
            *) test "${9}" = "--toolsets" && test -z "${10}" || exit 7 ;;
            esac
            printf '{"type":"system","subtype":"init","session_id":"chat-%s"}\n' "$2"
            printf '%s\n' '{"type":"text","text":"Thinking fixture"}'
            sleep 0.18
            printf '{"type":"result","exit_code":0,"session_id":"chat-%s","text":"Reply from %s"}\n' "$2" "$2" ;;
        */codex)
            test "$1" = exec && test "$4" = read-only || exit 8
            printf '%s\n' '{"type":"thread.started","thread_id":"thread-fixture"}' \
                '{"type":"item.completed","item":{"type":"agent_message","text":"Reply from Codex"}}' \
                '{"type":"turn.completed"}' ;;
        */claude)
            test "$1" = "--print" || exit 9
            printf '%s\n' '{"type":"result","subtype":"success","result":"Reply from Claude","session_id":"claude-fixture"}' ;;
        */agy)
            printf '%s' "$prompt" | grep -q '"event":"user"' || exit 10
            printf '%s\n' '{"event":"result","result":{"response":"Reply from Antigravity","conversation_id":"ag-fixture","status":"SUCCESS"}}' ;;
        */grok)
            test "$1" = --prompt-file && test "$2" = /dev/stdin || exit 11
            printf '%s\n' "Reply from Grok" ;;
        *) exit 12 ;;
        esac
        """#
        for name in ["hermes","codex","claude","agy","grok"] {
            let client = bin.appendingPathComponent(name)
            try StorePaths.write(Data(script.utf8),to:client)
            try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:client.path)
        }
    }
    static func chat(_ app:Workspace,host:PanelController) async throws {
        let hub = app.agents
        try prepareChatFixtures(app)
        hub.connect()
        defer { hub.disconnect(disable:true) }
        hub.roster.hermes = ["default","studio-ads","studio-finance","studio-health"].map { HermesProfile(id:$0) }
        hub.roster.clients = AgentProvider.allCases.map { AgentConnections.Client(provider:$0,helper:hub.binary) }
        let root = ChatRoute.hermes("default"), codex = ChatRoute.coding(.codex)
        func until(_ block:()->Bool) async throws {
            for _ in 0..<240 {
                if block() { return }
                try await Task.sleep(for:.milliseconds(20))
            }
            throw ToolError("Chat fixture timed out.")
        }
        let historyCount = app.history.items.count
        let blocks = ChatBlock.parse("**Quick example**\n\n```swift\nlet x = 1\n    let y = 2\n```\nDone.")
        try check(blocks.count == 3 && blocks[1] == .code(language:"swift",text:"let x = 1\n    let y = 2"),
                  "fenced code preserves whitespace and stays separate from formatted prose")
        let untrusted = "[Read more](file:///tmp/test) ![remote](https://example.org/a)"
        try check(ChatBlock.parse(untrusted) == [.words(AttributedString(untrusted))],"embedded links and images stay inert")
        app.navigate(.agents)
        hub.selectChat(.hermes("other"))
        try check(hub.chat == nil,"only saved chat routes can be opened")
        hub.selectChat(root)
        guard let main = hub.chat else { throw ToolError("Missing chat.") }
        try check(hub.chatRoutes.count == 8 && app.pageHeight > 320 && host.geometry.metrics.bodyHeight == app.pageHeight,
                  "eight chat destinations and expanded panel geometry")
        try await Task.sleep(for:.milliseconds(200))
        guard let field = host.panel.firstResponder as? ChatTextView else {
            throw ToolError("Chat editor did not acquire keyboard focus")
        }
        field.insertText("Hello",replacementRange:field.selectedRange())
        func key(_ flags:NSEvent.ModifierFlags = [],repeatKey:Bool = false) throws {
            guard let event = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:0,
                                              windowNumber:host.panel.windowNumber,context:nil,characters:"\r",
                                              charactersIgnoringModifiers:"\r",isARepeat:repeatKey,keyCode:UInt16(kVK_Return))
            else { throw ToolError("No Return fixture.") }
            field.keyDown(with:event)
        }
        try key(.shift)
        field.insertText("مرحبا 👋",replacementRange:field.selectedRange())
        try check(main.draft == "Hello\nمرحبا 👋" && !main.sending,"Shift Return and Unicode compose without sending")
        try key(repeatKey:true)
        try check(!main.sending,"key repeat does not submit a chat")
        try key()
        hub.sendChat(main)
        try check(main.sending && main.lines.count == 1 && main.draft.isEmpty,"Return sends exactly one turn")
        hub.selectChat(codex)
        guard let second = hub.chat else { throw ToolError("No second chat.") }
        second.draft = "Private draft"
        try await until { !main.sending }
        try check(main.session == "chat-default" && main.lines.last?.text == "Reply from default" && main.unread &&
                  app.compactBadges.right == .chat && second.lines.isEmpty && second.session == nil,
                  "unread background reply stays with its original profile")
        app.openBadge(.chat)
        try check(hub.chat === main && !main.unread && second.draft == "Private draft","badge opens the unread reply and keeps other drafts")
        main.draft = "continue this"
        hub.sendChat(main)
        host.hide(immediate:true)
        try await until { !main.sending }
        try check(main.lines.count == 4 && main.session == "chat-default" && main.unread && main.lines.last?.speaker == .agent,
                  "resume exact thread while the notch is collapsed")
        host.toggle()
        try check(app.expanded && app.page == .agents && hub.chat === main && !main.unread,"reopen recent reply from the notch")
        for route in hub.chatRoutes where route != root {
            hub.selectChat(route)
            guard let other = hub.chat else { throw ToolError("No chat for \(route.id)") }
            other.draft = "offline-test-\(route.id)"
            hub.sendChat(other)
            try await until { !other.sending }
            try check(other.lines.count == 2 && other.lines.last?.speaker == .agent &&
                other.lines.last?.text.hasPrefix("Reply from ") == true && other.session != nil && other.session != main.session,
                "isolated client response for \(route.id)")
            if case .hermes(let id) = route {
                other.draft = "continue \(id)"
                hub.sendChat(other)
                try await until { !other.sending }
                try check(other.session == "chat-\(id)" && other.lines.last?.text == "Reply from \(id)",
                          "resume stays in Hermes profile \(id)")
            }
        }
        hub.selectChat(root)
        main.draft = "hold"
        hub.sendChat(main)
        try await Task.sleep(for:.milliseconds(90))
        hub.stopChat(main)
        try check(!main.sending && main.lines.last?.speaker == .notice,"stop cancels the owned turn")
        main.clear()
        main.draft = "error"; hub.sendChat(main)
        try await until { !main.sending }
        try check(main.lines.count == 2 && main.lines.last?.text.contains("Sign in") == true &&
                  !main.lines.last!.text.contains("synthetic-secret"),"errors stay private and cancelled replies cannot overwrite a later turn")
        main.draft = "noid"; hub.sendChat(main)
        try await until { !main.sending }
        main.draft = "do not send"
        hub.sendChat(main)
        try check(main.needsNewChat && !main.sending && main.lines.count == 4,"missing context never silently starts a second session")
        main.clear()
        try check(main.lines.isEmpty && main.session == nil && !main.needsNewChat && second.lines.count == 2,"new chat clears only this thread")
        main.draft = "stay here"
        let question = AgentEvent(client:"Test",session:"fixture",project:"Chat",phase:.question,summary:"Wait",details:"Fixture question")
        hub.receive(question,reply:{ _ in })
        hub.sendChat(main)
        try check(!hub.showingChat && app.pageHeight == 320 && !main.sending,"pending review takes priority over chat")
        hub.resolve(question.id,BridgeReply(.deferToHost))
        try check(hub.showingChat && main.draft == "stay here","return to preserved draft after review")
        app.back()
        try check(hub.chat == nil && app.expanded && app.pageHeight == 320,"Escape exits chat to the directory")
        app.navigate(.home)
        hub.quickChat()
        try check(app.page == .agents && hub.chat === main && main.draft == "stay here","quick chat returns to the last draft from any tab")
        host.hide(immediate:true)
        host.toggle()
        try check(app.expanded && hub.chat === main && app.page == .agents,"compact activation restores the active conversation")
        host.hide(immediate:true)
        hub.openChat(codex)
        try check(app.expanded && hub.chat === second && main.draft == "stay here","compact chat menu opens the selected agent directly")
        hub.openChat(root)
        hub.roster.hermes.removeFirst()
        try check(hub.chat == nil && main.draft == "" && hub.chats[root] == nil,"removing a profile forgets its chat")
        host.hide(immediate:true)
        hub.openChat(root)
        try check(!app.expanded && hub.chat == nil,"stale menu selections cannot switch to another agent")
        hub.selectChat(codex)
        second.draft = "hold"
        hub.sendChat(second)
        hub.disconnect(disable:true)
        try check(hub.chats.isEmpty && hub.chatRoute == nil && !second.sending && second.lines.isEmpty &&
                  app.history.items.count == historyCount,"disconnect cancels all turns and no messages enter clipboard history")
    }
}
#endif
