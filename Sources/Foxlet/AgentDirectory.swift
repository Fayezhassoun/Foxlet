import SwiftUI
import AppKit
import FoxletCore

@MainActor
enum AgentApps {
    static func locate(_ path:String) -> URL? {
        for base in [URL(fileURLWithPath:"/Applications"),FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")] {
            let url = base.appendingPathComponent(path+".app")
            if FileManager.default.fileExists(atPath:url.path) { return url }
        }
        return nil
    }
    static let hermes = locate("Hermes Agent")
    static let grok = locate("Grok Build")
    static let urls:[AgentProvider:URL] = [
        .codex:locate("ChatGPT") ?? locate("Codex"),
        .claude:locate("Claude"),
        .cursor:grok ?? locate("Cursor"),
        .antigravity:locate("Antigravity")
    ].compactMapValues { $0 }
    static let icons = urls.mapValues { NSWorkspace.shared.icon(forFile:$0.path) }
    static func label(_ p:AgentProvider) -> String { p == .cursor && grok != nil ? "Grok Build" : p.name }
    static func style(_ profile:HermesProfile) -> (String,Color) {
        let id = profile.id.lowercased()
        if id.contains("ads") || id.contains("marketing") { return ("megaphone.fill",.sky) }
        if id.contains("financ") || id.contains("money") { return ("chart.line.uptrend.xyaxis",.minty) }
        if id.contains("health") || id.contains("wellness") { return ("heart.fill",.rose) }
        return ("sparkles",.lilac)
    }
}

struct AgentDirectory:View {
    @Environment(Workspace.self) var app
    let manage:(String)->Void
    let activity:()->Void
    var hub:AgentHub { app.agents }

    var body:some View {
        VStack(spacing:8) {
            HStack(spacing:10) {
                Surface(12,tint:.minty) { hermes }
                Surface(12,tint:.lilac) { coding }
            }
            HStack(spacing:7) {
                Image(systemName:"clock.arrow.circlepath").foregroundStyle(Color.subtle)
                if let recent = hub.events.first {
                    Text(recent.project).lineLimit(1).font(.ui(12,.semibold))
                    Text(recent.summary).foregroundStyle(Color.subtle).lineLimit(1)
                    Text(age(recent.date,now:app.time)).foregroundStyle(Color.faint)
                } else {
                    Text("Choose an agent to chat here in the notch.")
                        .foregroundStyle(Color.subtle).lineLimit(1)
                }
                Spacer(minLength:3)
                ActionButton("Activity","list.bullet",small:true,action:activity)
            }.font(.ui(11.5)).padding(.horizontal,4).frame(height:27)
        }
    }

    var hermes:some View {
        VStack(alignment:.leading,spacing:6) {
            HStack(spacing:5) {
                SectionLabel("Hermes","waveform.path.ecg",color:.minty)
                Spacer()
                if !hub.roster.hermes.isEmpty {
                    Text(hub.firstReading ? "Checking…" : "\(hub.live.count) of \(hub.roster.hermes.count) online")
                        .foregroundStyle(hub.live.isEmpty ? Color.subtle : Color.minty).font(.ui(11.5,.medium))
                    IconButton("arrow.clockwise","Refresh agent status",size:23) { hub.refresh(force:true) }.disabled(hub.loading)
                }
            }.frame(height:23)
            if hub.roster.hermes.isEmpty {
                PromptView("waveform.path.ecg","Local profiles","View activity from your Hermes gateway.",tint:.minty,button:"Add Hermes") { manage("hermes") }
            } else {
                ScrollView {
                    VStack(spacing:3) {
                        ForEach(hub.roster.hermes) { profile in
                            let state = hub.live[profile.id]
                            let color = state == nil ? Color.faint : (state?.waiting ?? 0) > 0 ? app.accent : .minty
                            line(.hermes(profile.id),status:state?.label ?? (hub.firstReading ? "Checking…" : "Offline"),color:color)
                        }
                    }
                }
            }
        }
    }
    var coding:some View {
        VStack(alignment:.leading,spacing:6) {
            HStack(spacing:6) {
                SectionLabel("Coding agents","terminal",color:.lilac)
                Spacer()
                if !hub.roster.clients.isEmpty {
                    Button { hub.quickChat() } label: {
                        HStack(spacing:5) {
                            Text("Quick chat").font(.ui(11.5)).foregroundStyle(Color.subtle)
                            Keycap("⌘J")
                        }.padding(.horizontal,4).frame(height:23)
                    }.buttonStyle(HoverButton()).help("Open the latest or first available chat")
                }
                IconButton("plus","Add a coding agent",size:23) { manage("codex") }
            }.frame(height:23)
            if hub.roster.clients.isEmpty {
                PromptView("terminal","Add an agent","See when a coding session starts or finishes.",tint:.lilac,button:"Choose a client") { manage("codex") }
            } else {
                ScrollView {
                    VStack(spacing:3) {
                        ForEach(hub.roster.clients) { client in
                            codingRow(client.provider)
                        }
                    }
                }
            }
        }
    }
    func codingRow(_ provider:AgentProvider) -> some View {
        let active = hub.events.filter { $0.client == provider.name && $0.phase == .running }.count
        let latest = hub.events.first { $0.client == provider.name }
        let installed = hub.verifiedClients.contains(provider)
        let review = installed && provider == .codex && hub.hookCheck?.trusted == false
        let status = !installed ? "Check setup" : active > 0 ? (active == 1 ? "Working" : "\(active) running")
            : review ? (hub.hookCheck?.label ?? "Review /hooks")
            : latest != nil ? "Idle" : (provider == .codex && hub.hookCheck?.trusted == true ? "Hooks trusted" : "Hooks installed")
        let color = !installed || review ? app.accent : active > 0 ? Color.minty : .lilac
        return line(.coding(provider),status:status,color:color)
    }
    func line(_ route:ChatRoute,status:String,color:Color) -> some View {
        let name = hub.title(route)
        let chat = hub.supportsChat(route)
        let action = chat ? "Chat with \(name)" : "Open \(name)"
        let thread = hub.chats[route]
        let badge = thread?.unread == true ? "Unread" : thread?.sending == true ? "Replying…" : status
        let tint = badge == status ? color : app.accent
        return Button {
            if chat { hub.selectChat(route) }
            else if case .coding(let p) = route {
                if let url = AgentApps.urls[p] { app.open(url) } else { manage(p.id) }
            }
        } label: {
            HStack(spacing:8) {
                AgentAvatar(route:route,size:28)
                Text(name).font(.ui(13,.semibold)).foregroundStyle(Color.white).lineLimit(1)
                Spacer(minLength:1)
                HStack(spacing:5) {
                    Circle().fill(tint).frame(width:5,height:5)
                    Text(badge).font(.ui(11.5,.medium)).foregroundStyle(tint).lineLimit(1)
                }
                Image(systemName:!chat ? "arrow.up.right" : thread?.unread == true ? "bubble.left.fill" : "bubble.left")
                    .font(.ui(12,.medium)).foregroundStyle(thread?.unread == true ? app.accent : .subtle).frame(width:16)
            }.padding(.horizontal,9).frame(height:45)
                .background(Color.white.opacity(0.042),in:RoundedRectangle(cornerRadius:9))
                .contentShape(Rectangle())
        }.buttonStyle(HoverButton()).help(action).accessibilityLabel(action).accessibilityValue(badge)
    }
}
