import SwiftUI
import AppKit
import FoxletCore

struct AgentsView:View {
    @Environment(Workspace.self) var app
    @State private var setup = false
    @State private var history = false
    @State private var usage = false
    @State private var provider = "codex"
    @State private var permissions = false
    @State private var followUp = false
    @State private var toolUpdates = false
    @State private var confirming = false
    @State private var draft = ""
    @State private var reviewed:UUID?
    var hub:AgentHub { app.agents }
    var hasRoster:Bool { hub.roster.count > 0 }
    func manage(_ value:String) {
        provider = value
        setup = true; history = false; usage = false
        permissions = false; followUp = false; toolUpdates = false; confirming = false
    }
    var body:some View {
        if hub.showingChat,let thread = hub.chat {
            ChatPanel(thread:thread)
                .onAppear { setup = false; history = false; usage = false }
        } else { statusBody }
    }
    var statusBody:some View {
        VStack(spacing:10) {
            HStack(spacing:7) {
                Circle().fill(hub.connected ? Color.minty : Color.faint).frame(width:7,height:7)
                Text(hub.connected ? "Local bridge on" : "Local bridge off").font(.ui(12,.semibold))
                if hub.connected {
                    Text("·  \(hub.runningCount) running  ·  \(hub.waitingCount) waiting").font(.ui(12)).foregroundStyle(Color.subtle)
                }
                Spacer()
                ActionButton(usage ? "Back" : app.usage.value?.summary ?? "Codex usage",usage ? "chevron.left" : "chart.bar",small:true) {
                    usage.toggle()
                }.help("Codex limits, percent used")
                if usage {
                    if hub.connected && !hub.pending.isEmpty {
                        ActionButton("Review",tint:app.accent,small:true) { usage = false; setup = false }
                    }
                } else if hub.connected {
                    if history && hasRoster && hub.pending.isEmpty {
                        ActionButton("My agents","chevron.left",small:true) { history = false }
                    } else {
                        ActionButton(setup ? (hasRoster ? "My agents" : "Sessions") : hasRoster ? "Manage" : "Connect an agent",
                                     setup ? "chevron.left" : hasRoster ? "slider.horizontal.3" : "plus",small:true) {
                            if setup { setup = false; history = false } else { manage(hasRoster && !hub.roster.hermes.isEmpty ? "hermes" : "codex") }
                        }
                    }
                    IconButton("power","Disconnect",size:26) { hub.disconnect(disable:true); setup = false; history = false }
                        .disabled(hub.changedSettings)
                } else {
                    ActionButton("Enable bridge","bolt",tint:app.accent,small:true) { hub.connect() }
                }
            }.padding(.horizontal,4).frame(height:27)
            if usage { UsageView() }
            else if !hub.connected {
                Surface(12,tint:.lilac) {
                    PromptView("bubble.left.and.bubble.right","Chat with your agents",hub.issue ?? "Connect your local agents to chat here and see their activity. Only the agent you message receives your text.",tint:.lilac,button:"Enable and set up") {
                        hub.connect()
                    }
                }
            } else if setup {
                configure
            } else if hasRoster && !history && hub.pending.isEmpty {
                AgentDirectory(manage:manage,activity:{ history = true })
            } else {
                HStack(spacing:10) {
                    Surface(10) {
                        VStack(alignment:.leading,spacing:9) {
                            SectionLabel("Activity","terminal",color:.minty)
                            if hub.events.isEmpty && hub.pending.isEmpty {
                                Text("No sessions yet.").foregroundStyle(Color.subtle).font(.ui(12)).padding(5)
                            }
                            ScrollView {
                                LazyVStack(spacing:4) {
                                    ForEach(hub.pending) { event in
                                        Button { hub.selected = event.id; draft = ""; reviewed = nil } label: {
                                            row(event).rowWash(hub.selectedEvent?.id == event.id,app.accent)
                                        }.buttonStyle(HoverButton())
                                    }
                                    ForEach(hub.events) { e in row(e) }
                                }
                            }
                            if hub.events.contains(where:{ $0.phase != .running && !($0.client == "Hermes" && $0.phase == .ready) }) {
                                ActionButton("Clear activity","trash",small:true) { hub.clearActivity() }.help("Remove inactive sessions")
                            }
                        }
                    }.frame(width:235)
                    Surface(13,tint:.lilac) {
                        if let event = hub.selectedEvent { request(event).id(event.id) }
                        else {
                            PromptView("bubble.left.and.bubble.right",hub.syncIssue == nil ? "No questions waiting" : "Check your connections",
                                       hub.syncIssue ?? "New events stay in memory. Manage saved connections or add an agent.",tint:.minty,button:hasRoster ? "My agents" : "Connection guide") {
                                if hasRoster { history = false } else { manage("codex") }
                            }
                        }
                    }
                }
            }
        }.onAppear { hub.refresh(force:true) }
            .onChange(of:hub.selectedEvent?.id) { _,_ in reviewed = nil; draft = "" }
            .onChange(of:hub.pending.count) { _,count in if count > 0 { setup = false; usage = false } }
    }
    func row(_ e:AgentEvent) -> some View {
        HStack(spacing:7) {
            Circle().fill(e.waits ? app.accent : e.phase == .running || (e.client == "Hermes" && e.phase == .ready) ? Color.minty : Color.faint).frame(width:6,height:6)
            VStack(alignment:.leading,spacing:3) {
                Text(e.project).lineLimit(1).font(.ui(12.5,.semibold))
                Text((e.client == "Cursor" ? AgentApps.label(.cursor) : e.client)+" · "+e.summary)
                    .lineLimit(1).font(.ui(11)).foregroundStyle(Color.subtle)
            }
            Spacer(minLength:0)
            Text(age(e.date,now:app.time)).font(.ui(10)).foregroundStyle(Color.faint)
        }.padding(7)
    }
    @ViewBuilder func request(_ e:AgentEvent) -> some View {
        let remain = max(0,Int(BridgeSocket.lifetime-app.time.timeIntervalSince(e.date)-1))
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Text(e.client).font(.rounded(13,.bold)).foregroundStyle(app.accent)
                Text(e.phase == .approval ? "Permission request" : e.phase == .followUp ? "Turn complete" : "Question").font(.ui(12.5))
                Text(e.project).lineLimit(1).foregroundStyle(Color.subtle).font(.ui(11.5))
                Spacer()
                Text("\(remain)s").monospacedDigit().foregroundStyle(Color.subtle)
            }
            ScrollView {
                Text(e.details).font(.code(12)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
            }.padding(10).background(Color.black.opacity(0.35),in:RoundedRectangle(cornerRadius:10))
            if e.phase == .approval {
                Text("Review the full input above. Defer if you don’t recognize this request.")
                    .font(.ui(11.5,.regular)).foregroundStyle(Color.subtle)
                HStack(spacing:7) {
                    ActionButton("Defer to app",small:true) { hub.resolve(e.id,BridgeReply(.deferToHost)) }
                    Spacer()
                    ActionButton("Deny",tint:.rose,small:true) { hub.resolve(e.id,BridgeReply(.deny)) }
                    if reviewed == e.id {
                        ActionButton("Confirm once","checkmark",tint:app.accent,small:true) { hub.resolve(e.id,BridgeReply(.allow)) }
                    } else { ActionButton("Allow once…",small:true) { reviewed = e.id } }
                }.disabled(remain < 1)
            } else {
                if e.phase == .followUp {
                    Text("Send one more instruction to this session or let the turn finish.")
                        .font(.ui(11.5,.regular)).foregroundStyle(Color.subtle)
                }
                HStack {
                    InlineField(hint:e.phase == .followUp ? "Your follow-up" : "Reply to the calling process",text:$draft)
                    ActionButton(e.phase == .followUp ? "Send" : "Reply","arrow.up",tint:app.accent) { hub.resolve(e.id,BridgeReply(.reply,text:draft)) }
                        .disabled(draft.trimmed.isEmpty || draft.utf8.count > 8000 || remain < 1)
                    if e.phase == .followUp {
                        ActionButton("Finish",small:true) { hub.resolve(e.id,BridgeReply(.deferToHost)) }
                    } else { IconButton("xmark","Dismiss") { hub.resolve(e.id,BridgeReply(.deferToHost)) } }
                }
                if draft.utf8.count > 8000 { Text("Shorten the reply to 8,000 bytes.").font(.ui(11)).foregroundStyle(Color.rose) }
            }
        }
    }
    var configure:some View {
        let client = AgentProvider(rawValue:provider)
        let terminal = provider == "shell"
        let available = provider == "codex" || provider == "claude"
        let path = "~/" + (client?.relativePath ?? "")
        let config = terminal ? """
        \(hub.quoted) status MyProject "Building"
        \(hub.quoted) ask MyProject "What should I name the file?"
        \(hub.quoted) done MyProject "Build complete"
        """ : hub.configuration(provider,permissions:permissions && available,followUp:followUp,toolUpdates:toolUpdates)
        return Surface(13) {
            VStack(alignment:.leading,spacing:9) {
                HStack(spacing:6) {
                    ForEach(["hermes","codex","claude","cursor","antigravity","shell"],id:\.self) { name in
                        FilterChip(AgentProvider(rawValue:name).map(AgentApps.label) ?? (name == "hermes" ? "Hermes" : "Terminal"),
                                   selected:provider == name,tint:app.accent) { manage(name) }
                    }
                    Spacer()
                }
                if provider == "hermes" {
                    hermesSetup
                } else {
                    if !terminal {
                        HStack(spacing:14) {
                            Toggle("Tool activity",isOn:$toolUpdates)
                            if available { Toggle("Include approval requests",isOn:$permissions) }
                            if available || provider == "cursor" { Toggle("Offer a follow-up at turn end",isOn:$followUp) }
                            Spacer()
                        }.controlSize(.small).font(.ui(11.5))
                    }
                    Text(terminal ? "Run a command in Terminal. Questions wait up to 45 seconds for a reply." :
                         setupHint(client,path:path))
                        .font(.ui(12,.regular)).foregroundStyle(Color.subtle).fixedSize(horizontal:false,vertical:true)
                    ScrollView {
                        Text(config).font(.code(11.5)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                    }.padding(9).background(.black.opacity(0.3),in:RoundedRectangle(cornerRadius:9))
                    HStack {
                        if let client,!manual {
                            let saved = hub.roster.clients.contains(where:{ $0.provider == client })
                            if saved {
                                if !hub.verifiedClients.contains(client) {
                                    ActionButton("Repair",tint:app.accent,small:true) { hub.change(client,add:true) }
                                } else if client == .codex && !confirming {
                                    ActionButton(hub.checkingHooks ? "Checking…" : "Check trust","checkmark.shield",tint:app.accent,small:true) { hub.checkCodex() }
                                        .disabled(hub.checkingHooks)
                                }
                                removeButton(client)
                                if FileManager.default.fileExists(atPath:hub.store.configurationURL(client).path) {
                                    ActionButton("Show in Finder","folder",small:true) { app.reveal(hub.store.configurationURL(client)) }
                                }
                            } else {
                                ActionButton("Add status hooks","plus",tint:app.accent,small:true) { hub.change(client,add:true) }
                            }
                        } else if !terminal {
                            Text(followUp || permissions ? "Review before adding. Sensitive text may appear in Foxlet." : "Use the manual JSON to show tool activity.")
                                .font(.ui(11)).foregroundStyle(Color.subtle).lineLimit(2)
                        }
                        Spacer()
                        ActionButton(terminal ? "Copy examples" : "Copy JSON","doc.on.doc",small:true) { app.copy(config) }
                        ActionButton("Done",small:true) { setup = false; history = false }
                    }.disabled(hub.changedSettings)
                }
            }
        }
    }
    var manual:Bool { followUp || permissions || toolUpdates }
    func setupHint(_ provider:AgentProvider?,path:String) -> String {
        if manual { return "Manual setup only. Merge the JSON into \(path) and review any additional permissions in your agent." }
        if let provider,hub.roster.clients.contains(where:{ $0.provider == provider }) {
            if confirming { return "Remove only the status hooks Foxlet added to \(path)? Other settings stay in place." }
            if provider == .codex {
                if let state = hub.hookCheck {
                    if state.trusted { return "Codex trusts the three status events in \(path). Start a new session to see activity." }
                    return "\(state.label). Check UserPromptSubmit, Stop and Interrupt for Foxlet in the Codex CLI, then check trust again."
                }
                return "Open /hooks in the Codex CLI. Review and trust Foxlet’s UserPromptSubmit, Stop and Interrupt hooks in \(path)."
            }
            return "Status hooks in \(path). Start a new session to see activity. Review any prompts in the original app."
        }
        return "Add local activity updates to \(path). Foxlet backs up existing settings and leaves approvals in your agent."
    }
    func removeButton(_ client:AgentProvider?) -> some View {
        HStack(spacing:5) {
            ActionButton(confirming ? "Confirm removal" : "Remove…",tint:confirming ? .rose : nil,small:true) {
                if confirming { hub.change(client,add:false) }
                confirming.toggle()
            }
            if confirming { ActionButton("Cancel",small:true) { confirming = false } }
        }
    }
    var hermesSetup:some View {
        VStack(alignment:.leading,spacing:10) {
            Text("Local Hermes gateway").font(.rounded(15,.semibold))
            Text("Choose a profile in My agents to chat. The bridge checks activity locally. Approvals stay in Hermes, and Foxlet leaves your Hermes settings unchanged.")
                .font(.ui(12,.regular)).foregroundStyle(Color.subtle).fixedSize(horizontal:false,vertical:true)
            ScrollView {
                VStack(spacing:5) {
                    if hub.roster.hermes.isEmpty {
                        Text("Start Hermes Agent, then choose Add profiles.").font(.ui(12)).foregroundStyle(Color.subtle)
                            .frame(maxWidth:.infinity,alignment:.leading).padding(5)
                    }
                    ForEach(hub.roster.hermes) { profile in
                        HStack(spacing:10) {
                            Circle().fill(hub.live[profile.id] == nil ? Color.faint : Color.minty).frame(width:6,height:6)
                            Text(profile.name).font(.ui(12,.semibold))
                            Text(profile.id).font(.code(11)).foregroundStyle(Color.subtle)
                            Spacer()
                            Text(hub.live[profile.id]?.label ?? "Offline").font(.ui(11.5)).foregroundStyle(Color.subtle)
                        }.padding(.horizontal,4)
                    }
                }
            }.padding(8).background(.black.opacity(0.22),in:RoundedRectangle(cornerRadius:9))
            HStack {
                if !confirming {
                    ActionButton(hub.roster.hermes.isEmpty ? "Add profiles" : "Refresh profiles","arrow.clockwise",tint:app.accent,small:true) { hub.change(nil,add:true) }
                }
                if !hub.roster.hermes.isEmpty { removeButton(nil) }
                Spacer()
                if let url = AgentApps.hermes { ActionButton("Open Hermes","arrow.up.right",small:true) { app.open(url) } }
                ActionButton("Done",small:true) { setup = false; history = false }
            }.disabled(hub.changedSettings)
        }
    }
}
