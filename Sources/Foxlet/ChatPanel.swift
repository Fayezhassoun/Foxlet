import SwiftUI
import AppKit
import FoxletCore

struct AgentAvatar:View {
    let route:ChatRoute
    let size:CGFloat
    var body:some View {
        Group {
            switch route {
            case .hermes("default"):
                FoxMark().padding(size*0.035)
            case .hermes(let id):
                let style = AgentApps.style(HermesProfile(id:id))
                mark(style.0,style.1)
            case .coding(let p):
                if let icon = AgentApps.icons[p] {
                    Image(nsImage:icon).resizable().interpolation(.high)
                } else { mark("terminal.fill",.lilac) }
            }
        }.frame(width:size,height:size).accessibilityHidden(true)
    }
    func mark(_ symbol:String,_ color:Color) -> some View {
        Image(systemName:symbol).font(.ui(size*0.5,.semibold))
            .foregroundStyle(color).frame(width:size,height:size)
            .background(color.opacity(0.13),in:RoundedRectangle(cornerRadius:size*0.3))
    }
}

struct ChatPanel:View {
    @Environment(Workspace.self) var app
    let thread:ChatThread
    var hub:AgentHub { app.agents }

    var body:some View {
        HStack(spacing:10) {
            Surface(9,tint:.lilac) {
                VStack(alignment:.leading,spacing:6) {
                    Button { hub.closeChat() } label: {
                        HStack(spacing:7) {
                            Image(systemName:"chevron.left").font(.ui(11,.bold)).foregroundStyle(app.accent)
                            Text("My agents").font(.rounded(13,.semibold))
                            Spacer()
                            Text("\(hub.chatRoutes.count)").font(.ui(11)).foregroundStyle(Color.subtle)
                        }.padding(.horizontal,8).frame(height:28).contentShape(Rectangle())
                    }.buttonStyle(HoverButton()).help("All agents and activity  ·  Esc")
                        .accessibilityLabel("Back to my agents")
                    Rectangle().fill(Color.rule).frame(height:1)
                    ScrollViewReader { reader in
                        ScrollView {
                            VStack(alignment:.leading,spacing:2) {
                                if !hub.roster.hermes.isEmpty {
                                    heading("Hermes")
                                    ForEach(hub.roster.hermes) { p in row(.hermes(p.id)) }
                                }
                                let coding = hub.roster.clients.filter { hub.supportsChat(.coding($0.provider)) }
                                if !coding.isEmpty {
                                    heading("Coding")
                                    ForEach(coding) { c in row(.coding(c.provider)) }
                                }
                            }.padding(.trailing,2)
                        }.onAppear { reader.scrollTo(thread.route) }
                    }
                }
            }.frame(width:178)
            ChatConversation(thread:thread).id(thread.route)
        }.onAppear { markRead() }
            .onChange(of:app.expanded) { markRead() }
            .onChange(of:app.infoCard) { markRead() }
    }
    func markRead() {
        if app.expanded && !app.infoCard && app.page == .agents && hub.showingChat {
            thread.unread = false
        }
    }
    func heading(_ title:String) -> some View {
        Text(title.uppercased()).font(.rounded(10,.bold)).tracking(1.05).foregroundStyle(Color.faint)
            .padding(.horizontal,8).frame(height:22)
    }
    func row(_ route:ChatRoute) -> some View {
        let chosen = route == thread.route
        let state = hub.chats[route]
        let label = hub.title(route)
        return Button { hub.selectChat(route) } label: {
            HStack(spacing:7) {
                AgentAvatar(route:route,size:23)
                Text(label).font(.ui(12.5,chosen ? .semibold : .medium))
                    .foregroundStyle(Color.white.opacity(chosen ? 1 : 0.83)).lineLimit(1)
                Spacer(minLength:0)
                if state?.sending == true {
                    Image(systemName:"ellipsis.bubble").font(.ui(12)).foregroundStyle(Color.minty)
                } else if state?.unread == true {
                    Circle().fill(app.accent).frame(width:7,height:7)
                } else if let state,!chosen,!state.draft.isEmpty {
                    Image(systemName:"pencil").font(.ui(11)).foregroundStyle(Color.subtle)
                }
            }.padding(.horizontal,8).frame(height:35)
                .background(chosen ? app.accent.opacity(0.17) : Color.clear,in:RoundedRectangle(cornerRadius:10))
                .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(chosen ? app.accent.opacity(0.16) : .clear))
                .contentShape(Rectangle())
        }.buttonStyle(HoverButton()).id(route).help("Chat with \(label)")
            .accessibilityLabel("Chat with \(label)")
            .accessibilityValue(state?.unread == true ? "Unread reply" : state?.sending == true ? "Responding" : "")
            .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

struct ChatConversation:View {
    @Environment(Workspace.self) var app
    @Bindable var thread:ChatThread
    @State private var newChat = false
    @State private var available = true
    @State private var inputHeight:CGFloat = 22
    @State private var following = true
    var hub:AgentHub { app.agents }
    var route:ChatRoute { thread.route }
    var name:String { hub.title(route) }
    var external:URL? {
        switch route {
        case .hermes: return AgentApps.hermes
        case .coding(let p): return AgentApps.urls[p]
        }
    }
    var body:some View {
        Surface(0,tint:.clear) {
            VStack(spacing:0) {
                HStack(spacing:9) {
                    AgentAvatar(route:route,size:32)
                    VStack(alignment:.leading,spacing:2) {
                        Text(name).font(.rounded(15,.bold)).lineLimit(1)
                        Text(thread.sending ? "Responding…" : route.mode)
                            .font(.ui(11.5)).foregroundStyle(thread.sending ? Color.minty : .subtle).lineLimit(1)
                    }
                    Spacer(minLength:1)
                    if let external {
                        IconButton("arrow.up.right.square","Open \(route.service)",size:26) { app.open(external) }
                    }
                    ActionButton("New chat","square.and.pencil",small:true) {
                        if thread.hasContent { newChat.toggle() } else { thread.focus = UUID() }
                    }.disabled(thread.sending)
                }.padding(.horizontal,14).frame(height:54)
                Rectangle().fill(Color.rule).frame(height:1)
                if newChat {
                    HStack(spacing:7) {
                        Text("Clear this chat and draft from Foxlet?").font(.ui(12)).fixedSize(horizontal:false,vertical:true)
                        Spacer(minLength:0)
                        ActionButton("Cancel",small:true) { newChat = false; thread.focus = UUID() }
                        ActionButton("Clear",tint:.rose,small:true) { thread.clear(); newChat = false; following = true }
                    }.padding(.horizontal,14).padding(.vertical,9).background(Color.rose.opacity(0.09))
                }
                if thread.lines.isEmpty { welcome }
                else { transcript }
                if thread.needsNewChat {
                    Text("No session ID was returned. Start a new chat for your next message.")
                        .font(.ui(11.5)).foregroundStyle(app.accent).padding(.bottom,10)
                }
                composer
            }
        }.onAppear { available = hub.client(route) != nil }
            .onChange(of:app.expanded) { if app.expanded { available = hub.client(route) != nil } }
    }
    var welcome:some View {
        VStack(spacing:10) {
            ZStack {
                Circle().fill(app.accent.opacity(0.065)).frame(width:86,height:86)
                Circle().fill(app.accent.opacity(0.085)).frame(width:66,height:66)
                AgentAvatar(route:route,size:42)
            }
            Text(available ? "Chat with \(name)" : "Connect \(name)").font(.rounded(19,.bold)).lineLimit(1)
            Text(available ?
                "This chat uses your \(route.service) account. Messages may appear in its history and count toward your plan." :
                route.installHint)
                .font(.ui(12.5,.regular)).foregroundStyle(Color.subtle).lineSpacing(2)
                .multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true).frame(maxWidth:342)
            if !available {
                ActionButton("Check again","arrow.clockwise",small:true) {
                    available = hub.client(route) != nil
                    if available { thread.focus = UUID() }
                    else { app.notify("Client unavailable","exclamationmark.triangle",error:true) }
                }
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    var transcript:some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment:.leading,spacing:13) {
                    ForEach(thread.lines) { line in
                        if line.speaker == .notice { problem(line) }
                        else { ChatBubble(line:line,route:route,name:name) }
                    }
                    if thread.sending {
                        HStack(alignment:.top,spacing:9) {
                            AgentAvatar(route:route,size:23)
                            if thread.partial.isEmpty {
                                HStack(spacing:8) {
                                    ProgressView().controlSize(.small).scaleEffect(0.8)
                                    Text("Waiting for \(name)…").foregroundStyle(Color.subtle).font(.ui(12))
                                }.frame(height:23)
                            } else {
                                Text(verbatim:thread.partial).textSelection(.enabled).font(.ui(13.5,.regular))
                                    .lineSpacing(3).fixedSize(horizontal:false,vertical:true).padding(.top,3)
                            }
                        }
                    }
                    Color.clear.frame(height:1).id("end")
                }.padding(.horizontal,14).padding(.top,14)
            }.defaultScrollAnchor(.top,for:.alignment)
                .onScrollGeometryChange(for:Bool.self) { g in
                    g.contentSize.height - g.visibleRect.maxY < 48
                } action: { _, nearBottom in
                    if nearBottom { following = true }
                }
                .onScrollPhaseChange { _,phase,ctx in
                    if phase == .idle {
                        let g = ctx.geometry
                        following = g.contentSize.height - g.visibleRect.maxY < 48
                    } else if phase == .interacting { following = false }
                }
                .overlay(alignment:.bottomTrailing) {
                    if !following {
                        IconButton("arrow.down","Jump to latest reply",color:.white,size:26,fill:.ink) {
                            following = true; reader.scrollTo("end",anchor:.bottom)
                        }.padding(8)
                    }
                }
                .onAppear { reader.scrollTo("end",anchor:.bottom) }
                .onChange(of:thread.lines.last?.id) {
                    if thread.lines.last?.speaker == .me { following = true }
                    if following { reader.scrollTo("end",anchor:.bottom) }
                }
                .onChange(of:thread.partial) { if following { reader.scrollTo("end",anchor:.bottom) } }
                .onChange(of:inputHeight) { if following { reader.scrollTo("end",anchor:.bottom) } }
        }
    }
    func problem(_ line:ChatLine) -> some View {
        HStack(alignment:.top,spacing:7) {
            Image(systemName:"info.circle").font(.ui(13)).foregroundStyle(app.accent)
            VStack(alignment:.leading,spacing:6) {
                Text(line.text).font(.ui(12)).lineSpacing(2).fixedSize(horizontal:false,vertical:true)
                    .foregroundStyle(Color.white.opacity(0.83))
                if route == .coding(.cursor),line.text.hasPrefix("Sign in"),let url = hub.client(route) {
                    ActionButton("Copy login command","terminal",small:true) {
                        app.copy(AgentProvider.quoted(url.path)+" login",sensitive:true,message:"Login command copied")
                    }.help("Paste the command into Terminal and sign in directly with Grok")
                }
            }
            Spacer(minLength:0)
            if line.id == thread.lines.last?.id,let earlier = thread.lines.last(where:{ $0.speaker == .me }) {
                ActionButton("Edit","pencil",small:true) {
                    thread.draft = earlier.text; thread.focus = UUID()
                }.disabled(!thread.draft.isEmpty).help("Move your last message back into an empty draft")
            }
        }.padding(10).background(app.accent.opacity(0.075),in:RoundedRectangle(cornerRadius:12))
    }
    var composer:some View {
        VStack(spacing:7) {
            HStack(alignment:.bottom,spacing:8) {
                ZStack(alignment:.topLeading) {
                    if thread.draft.isEmpty {
                        Text("Message \(name)…").foregroundStyle(Color.faint).font(.ui(13.5,.regular))
                            .lineLimit(1).padding(.top,2).allowsHitTesting(false)
                    }
                    ChatEditor(text:$thread.draft,height:$inputHeight,focus:thread.focus,
                               active:app.expanded && !app.infoCard && !newChat,
                               label:"Message \(name)",accent:app.accent) { submit() }
                        .id(thread.editorID).frame(height:inputHeight)
                }.padding(.vertical,4)
                if thread.sending {
                    IconButton("stop.fill","Stop reply",color:.white,size:30,fill:.white.opacity(0.19)) {
                        hub.stopChat(thread)
                    }
                } else {
                    IconButton("arrow.up","Send to \(name)",color:.ink,size:30,fill:app.accent) { submit() }
                        .disabled(!canSend)
                }
            }.padding(.leading,13).padding(.trailing,8).padding(.vertical,8)
                .background(Color.white.opacity(0.07),in:RoundedRectangle(cornerRadius:16))
                .overlay(RoundedRectangle(cornerRadius:16).strokeBorder(thread.overLimit ? Color.rose : .white.opacity(0.14)))
            HStack(spacing:4) {
                if thread.overLimit {
                    Text("Use plain text up to 32 KB").foregroundStyle(Color.rose)
                } else {
                    Image(systemName:"return")
                    Text("Send    ·    ⇧ Return for a new line")
                }
                Spacer()
                Text("In memory").help("Foxlet clears chats on quit. Your provider may keep its own history.")
            }.font(.ui(10.5)).foregroundStyle(Color.subtle).padding(.horizontal,4)
        }.padding(.horizontal,11).padding(.bottom,10).padding(.top,4)
    }
    var canSend:Bool { available && thread.canSend && !newChat }
    func submit() {
        guard canSend,app.expanded,!app.infoCard,app.page == .agents else { return }
        inputHeight = 22
        hub.sendChat(thread)
    }
}

private struct ChatBubble:View {
    @Environment(Workspace.self) var app
    let line:ChatLine
    let route:ChatRoute
    let name:String
    var mine:Bool { line.speaker == .me }
    var body:some View {
        HStack(alignment:.top,spacing:8) {
            if mine { Spacer(minLength:36) }
            else { AgentAvatar(route:route,size:24).padding(.top,1) }
            VStack(alignment:mine ? .trailing : .leading,spacing:4) {
                if !mine {
                    HStack(spacing:7) {
                        Text(name).font(.ui(12.5,.semibold))
                        Text(line.date,style:.time).font(.ui(10.5)).foregroundStyle(Color.faint)
                        copy
                    }.frame(height:23)
                }
                if mine {
                    Text(verbatim:line.text).font(.ui(13.5,.regular)).lineSpacing(3)
                        .textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                        .padding(.horizontal,12).padding(.vertical,9)
                        .background(app.accent.opacity(0.17),in:RoundedRectangle(cornerRadius:14))
                        .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(app.accent.opacity(0.13)))
                } else { ChatReply(blocks:line.blocks) }
            }
            if !mine { Spacer(minLength:4) }
        }.frame(maxWidth:.infinity,alignment:mine ? .trailing : .leading)
    }
    var copy:some View {
        IconButton("doc.on.doc","Copy reply",color:.subtle,size:22) {
            app.copy(line.text,sensitive:true,message:"Reply copied")
        }
    }
}
