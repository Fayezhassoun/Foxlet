import Foundation
import FoxletCore

let args = Array(CommandLine.arguments.dropFirst())
let hook = args.first == "hook"
let usage = """
foxlet-bridge status|done|ask PROJECT MESSAGE
foxlet-bridge hook codex|claude|cursor|antigravity [--approval|--follow-up]   (JSON on stdin)
foxlet-bridge connect hermes [--default-name NAME]
foxlet-bridge connect codex|claude|cursor|antigravity
foxlet-bridge remove hermes|codex|claude|cursor|antigravity
foxlet-bridge inspect

Connect installs local status only. Inspect checks settings and current Hermes availability.
For activity, open Foxlet and enable the local bridge under Agents.
No hook returns an approval without an explicit decision from the panel.
"""

func connections(_ operation:String) throws {
    let url = URL(fileURLWithPath:CommandLine.arguments[0]).resolvingSymlinksInPath().standardizedFileURL
    let store = ConnectionStore(helper:url.path)
    if operation == "inspect" {
        guard args.count == 1 else { throw ToolError(usage) }
        let roster = try store.load()
        var failures = 0
        if !roster.hermes.isEmpty {
            let result = try? HermesGateway().snapshot(for:roster.hermes.map(\.id))
            for profile in roster.hermes {
                let state = result?.active[profile.id]
                if state == nil { failures += 1 }
                print("Hermes • \(profile.name) • \(state?.label ?? "Unavailable")")
            }
        }
        for client in roster.clients {
            let installed = store.installed(client)
            if !installed { failures += 1 }
            print("\(client.provider.name) • \(installed ? "Status hooks installed" : "Check settings")")
        }
        if roster.count == 0 { print("No saved connections.") }
        if failures > 0 { throw ToolError("Check \(failures) connections.") }
        return
    }
    guard args.count >= 2 else { throw ToolError(usage) }
    let add = operation == "connect"
    if args[1] == "hermes" {
        guard args.count == 2 || (add && args.count == 4 && args[2] == "--default-name") else { throw ToolError(usage) }
        if add {
            let snapshot = try HermesGateway().snapshot()
            let current = try store.load().hermes
            guard !snapshot.active.isEmpty,snapshot.active.count == snapshot.names.count else {
                throw ToolError("Hermes did not confirm every profile. No changes were made.")
            }
            let profiles = snapshot.names.map { id in
                let oldName = current.first(where:{ $0.id == id })?.name
                return HermesProfile(id:id,alias:id == "default" && args.count == 4 ? args[3] : oldName)
            }
            try store.setHermes(profiles)
            print("Added \(profiles.count) Hermes profiles. Read-only status.")
        } else {
            try store.setHermes([])
            print("Removed Hermes from Foxlet.")
        }
    } else {
        guard args.count == 2,let provider = AgentProvider(rawValue:args[1]) else { throw ToolError(usage) }
        let bundle = url.deletingLastPathComponent().deletingLastPathComponent()
        guard !add || (url.lastPathComponent == "foxlet-bridge" &&
            url.deletingLastPathComponent().lastPathComponent == "Helpers" &&
            FileManager.default.isExecutableFile(atPath:bundle.appendingPathComponent("MacOS/Foxlet").path)) else {
            throw ToolError("Use the helper in your installed Foxlet.app bundle.")
        }
        let roster = try store.set(provider,enabled:add)
        if add {
            guard let c = roster.clients.first(where:{ $0.provider == provider }),store.installed(c) else {
                throw ToolError("Check status hooks in ~/\(provider.relativePath).")
            }
            print("\(provider.name) • installed \(provider.events.count) status hooks. Review them in the client.")
        } else { print("Removed \(provider.name) from Foxlet.") }
    }
}

func run() throws {
    if let operation = args.first,["connect","remove","inspect"].contains(operation) {
        try connections(operation)
        return
    }
    let event: AgentEvent
    if hook {
        guard args.count == 2 || (args.count == 3 && ["--approval","--follow-up"].contains(args[2])),
              let name = AgentProvider(rawValue:args[1])?.name else { throw ToolError(usage) }
        var data = Data()
        while let chunk = try FileHandle.standardInput.read(upToCount: 65536), !chunk.isEmpty {
            guard data.count + chunk.count <= 4_194_304 else { throw ToolError("Large hook payload.") }
            data.append(chunk)
        }
        event = try AgentEvent.hook(data: data, client: name,followUp:args.last == "--follow-up")
        if event.phase == .approval && args.last != "--approval" { return }
    } else {
        guard args.count >= 3, ["status","done","ask"].contains(args[0]) else { throw ToolError(usage) }
        let message = args.dropFirst(2).joined(separator:" ")
        event = AgentEvent(client:"Terminal", session:args[1], project:args[1],
                           phase:args[0] == "ask" ? .question : (args[0] == "done" ? .completed : .running),
                           summary:message, details:message)
    }
    let folder = URL(fileURLWithPath:CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
    let app = folder.deletingLastPathComponent().appendingPathComponent("MacOS/Foxlet")
    var path = BridgeSocket.path
    #if DEBUG
    if let temporary = ProcessInfo.processInfo.environment["FOXLET_TEST_SOCKET"] { path = temporary }
    #endif
    let reply = try BridgeSocket.request(event,at:path,expectedApp:app)
    if hook {
        if let output = reply.hookOutput(for: event) { print(output) }
    } else if event.phase == .question {
        guard reply.decision == .reply else { throw ToolError("Question dismissed or expired.") }
        print(reply.text)
    } else if reply.decision != .received { throw ToolError("Foxlet did not receive the event.") }
}

if args == ["--help"] || args == ["-h"] { print(usage); exit(0) }
do { try run() }
catch {
    // No decision sends approval back to the client's own permission flow.
    if hook { exit(0) }
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
