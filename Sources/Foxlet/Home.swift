import SwiftUI
import FoxletCore

struct HomeView: View {
    @Environment(Workspace.self) var app
    var body: some View {
        VStack(spacing:8) {
            HStack(spacing:10) {
                FocusScene().frame(width:285)
                HomeClipboard()
                QuickTools().frame(width:177)
            }.frame(height:171)
            HStack(spacing:9) {
                Button {
                    if app.agents.nextUnread != nil { app.agents.openChatBadge() }
                    else { app.navigate(.agents) }
                } label: {
                    HStack(spacing:7) {
                        Image(systemName:"bubble.left.and.bubble.right").font(.ui(12,.semibold))
                        if let e = app.agents.pending.first {
                            Circle().fill(app.accent).frame(width:6,height:6)
                            Text("\(e.client) needs you").foregroundStyle(app.accent)
                        } else if let route = app.agents.nextUnread {
                            Text("New reply from \(app.agents.title(route))").foregroundStyle(app.accent).lineLimit(1)
                        } else if let profile = app.agents.activeHermes,let state = app.agents.live[profile.id] {
                            Circle().fill(state.waiting > 0 ? app.accent : Color.minty).frame(width:6,height:6)
                            Text(profile.name).lineLimit(1)
                            Text(state.label).foregroundStyle(Color.subtle).lineLimit(1)
                        } else if let last = app.agents.events.first {
                            Circle().fill(last.phase == .running ? Color.minty : Color.subtle).frame(width:6,height:6)
                            Text(last.project).lineLimit(1)
                            Text(last.summary).foregroundStyle(Color.faint).lineLimit(1)
                        } else {
                            Text(app.agents.connected ? (app.agents.roster.count > 0 ? "Chat with \(app.agents.roster.count) agents" : "Agents listening") : "Connect agents")
                            if !app.agents.live.isEmpty {
                                Text("·  \(app.agents.live.count) online").foregroundStyle(Color.minty)
                            }
                            Image(systemName:"chevron.right").font(.ui(9,.bold))
                        }
                    }.frame(height:26).padding(.horizontal,7)
                }.buttonStyle(HoverButton())
                Spacer(minLength:0)
                if app.sound.memoStart != nil || app.capture.recordStart != nil {
                    Button { app.openTool(app.sound.memoStart != nil ? .memo : .record) } label: {
                        Label("Recording",systemImage:"record.circle").foregroundStyle(Color.rose)
                            .padding(.horizontal,6).frame(height:24)
                    }.buttonStyle(HoverButton())
                } else if let e = app.calendar.entries.first {
                    Button { app.openTool(.event) } label: {
                        Label(e.title + " · " + e.date.formatted(date:.omitted,time:.shortened),systemImage:"calendar")
                            .lineLimit(1).frame(maxWidth:210).frame(height:24)
                    }.buttonStyle(HoverButton())
                }
                SystemLine()
            }.font(.ui(11.5,.medium)).foregroundStyle(Color.subtle).padding(.horizontal,2).frame(height:30)
        }
    }
}

struct SystemLine: View {
    @Environment(Workspace.self) var app
    var body: some View {
        let s = app.stats
        HStack(spacing:7) {
            Button { app.openTool(.stats) } label: {
                HStack(spacing:9) {
                    Image(systemName:"cpu")
                    Text(s.cpu.map { "CPU \(Int(round($0*100)))%" } ?? "CPU …")
                    Rectangle().fill(Color.rule).frame(width:1,height:12)
                    Image(systemName:"memorychip")
                    Text(String(format:"%.1f GB",s.ram))
                    if s.battery == nil {
                        Rectangle().fill(Color.rule).frame(width:1,height:12)
                        Image(systemName:"internaldrive")
                        Text("\(Int(s.diskFree)) GB free")
                    }
                }.monospacedDigit().frame(height:26).padding(.horizontal,7)
            }.buttonStyle(HoverButton()).help("System stats")
            if let level = s.battery {
                Button { app.openTool(.battery) } label: {
                    Label("\(level)%",systemImage:s.charging ? "battery.100percent.bolt" : "battery.\((level+12)/25*25)percent")
                        .frame(height:26).padding(.horizontal,7)
                }.buttonStyle(HoverButton())
            }
        }.fixedSize()
    }
}

struct FocusScene: View {
    @Environment(Workspace.self) var app
    var big = false
    var body: some View {
        let running = app.data.timer.isRunning
        let progress = app.data.timer.fraction(at:app.time)
        ZStack(alignment:.topLeading) {
            Dusk(progress:progress)
            VStack(alignment:.leading,spacing:0) {
                Button { app.openTool(.timer) } label: {
                    HStack(spacing:6) {
                        Image(systemName:"timer").font(.ui(13,.semibold))
                        Text(app.data.timer.label).font(.rounded(13,.semibold))
                        if !big { Image(systemName:"chevron.right").font(.ui(9,.bold)).opacity(0.65) }
                    }.padding(.horizontal,5).frame(height:24)
                }.buttonStyle(HoverButton()).padding(.leading,-5)
                Spacer(minLength:2)
                Text(app.timerText).font(.rounded(app.seconds >= 3600 ? (big ? 43 : 33) : (big ? 56 : 46),.semibold))
                    .kerning(-1.6).monospacedDigit().contentTransition(.numericText(countsDown:true))
                    .shadow(color:.black.opacity(0.18),radius:3,y:1)
                    .lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength:4)
                HStack(spacing:7) {
                    Button { app.toggleTimer() } label: {
                        HStack(spacing:6) {
                            Image(systemName:running ? "pause.fill" : "play.fill").font(.ui(10,.bold))
                            Text(running ? "Pause" : app.data.timer.isPaused ? "Resume" : "Start")
                                .font(.rounded(13,.bold))
                        }.foregroundStyle(Color.ink).padding(.horizontal,15).frame(height:32)
                            .background(.white,in:Capsule())
                    }.buttonStyle(HoverButton(radius:16))
                    if running || app.data.timer.isPaused || app.seconds == 0 {
                        IconButton("arrow.counterclockwise","Reset timer",color:.white,size:31,fill:.white.opacity(0.16)) {
                            app.resetTimer()
                        }
                    } else {
                        Menu {
                            ForEach([5,10,15,25,30,45,50,60,90],id:\.self) { n in
                                Button("\(n) minutes") { app.preset(n*60) }
                            }
                            Divider()
                            Button("Custom timer…") { app.openTool(.timer) }
                        } label: {
                            Image(systemName:"slider.horizontal.3").font(.ui(13,.semibold)).foregroundStyle(.white)
                                .frame(width:31,height:31).background(.white.opacity(0.16),in:Circle())
                        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Timer presets").accessibilityLabel("Timer presets")
                    }
                }
            }.padding(.horizontal,big ? 24 : 18).padding(.vertical,big ? 22 : 15)
            if progress > 0 {
                GeometryReader { geo in
                    Capsule().fill(.white.opacity(0.24)).frame(height:3)
                        .overlay(alignment:.leading) { Capsule().fill(.white).frame(width:geo.size.width*progress) }
                        .frame(maxHeight:.infinity,alignment:.bottom)
                }.padding(.horizontal,19).padding(.bottom,5)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
            .clipShape(RoundedRectangle(cornerRadius:18,style:.continuous)).lineBorder(.white.opacity(0.12),radius:18)
    }
}

struct HomeClipboard: View {
    @Environment(Workspace.self) var app
    var body: some View {
        Surface(11) {
            VStack(alignment:.leading,spacing:6) {
                Button { app.navigate(.clipboard) } label: {
                    HStack(spacing:5) {
                        SectionLabel("Clipboard","clipboard",color:.sky)
                        Spacer()
                        if let key = app.shownShortcut("V") { Keycap(key) }
                        Image(systemName:"chevron.right").font(.ui(9,.bold)).foregroundStyle(Color.faint)
                    }.padding(.horizontal,4).frame(height:24)
                }.buttonStyle(HoverButton())
                if app.recentClips.isEmpty {
                    VStack(spacing:6) {
                        Image(systemName:app.prefs.clipEnabled ? "doc.on.clipboard" : "lock.shield")
                            .font(.ui(21,.medium)).foregroundStyle(Color.sky).padding(.bottom,1)
                        Text(app.prefs.clipEnabled ? "Ready for your next copy" : "History is off")
                            .font(.rounded(13,.semibold))
                        Text(app.prefs.clipEnabled ? "Copy text, links, images or files." : "Keep copies on this Mac.")
                            .foregroundStyle(Color.subtle).font(.ui(11.5,.regular))
                        if !app.prefs.clipEnabled {
                            ActionButton("Enable history",small:true) { app.setMonitoring(true) }.padding(.top,3)
                        }
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    VStack(spacing:2) {
                        ForEach(app.recentClips) { c in
                            Button { app.recall(c) } label: {
                                HStack(spacing:8) {
                                    ClipBadge(clip:c,size:26)
                                    Text(c.displayText).font(.ui(12.5,.medium)).lineLimit(1)
                                    Spacer(minLength:0)
                                    if c.pinned { Image(systemName:"pin.fill").font(.ui(10)).foregroundStyle(app.accent) }
                                    else { Text(age(c.added,now:app.time)).font(.ui(10.5)).foregroundStyle(Color.faint) }
                                }.padding(.horizontal,4).frame(height:36)
                            }.buttonStyle(HoverButton()).help("Copy again")
                        }
                    }
                    Spacer(minLength:0)
                }
            }
        }
    }
}

struct QuickTools: View {
    @Environment(Workspace.self) var app
    var body: some View {
        Grid(horizontalSpacing:8,verticalSpacing:8) {
            ForEach(0..<2,id:\.self) { y in
                GridRow {
                    ForEach(0..<2,id:\.self) { x in
                        let tool = app.prefs.quick[y*2+x]
                        ToolTile(tool:tool,quick:true) {
                            app.openTool(tool,immediate:true)
                        }
                        .contextMenu {
                            Button("Open \(tool.rawValue)") { app.openTool(tool) }
                            Button("Change quick tools…") { app.selectedSettings = "Appearance"; app.navigate(.settings) }
                        }
                    }
                }
            }
        }
    }
}

struct ToolTile: View {
    @Environment(Workspace.self) var app
    var tool:Tool
    var quick = false
    var selected = false
    var action:()->Void
    var active:Bool {
        switch tool {
        case .awake: app.awake
        case .timer: app.data.timer.isRunning
        case .record: app.capture.recordStart != nil
        case .memo: app.sound.memoStart != nil
        case .metronome: app.sound.beating
        default: false
        }
    }
    var body: some View {
        Button(action:action) {
            VStack(spacing:quick ? 8 : 6) {
                Image(systemName:tool.symbol).font(.ui(quick ? 21 : 18,.medium))
                    .foregroundStyle(tool.color).frame(height:quick ? 24 : 21)
                Text(quick ? tool.short : tool.rawValue).font(.rounded(quick ? 12 : 11.5,.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    .foregroundStyle(active ? tool.color : Color.white.opacity(0.88))
            }.padding(.horizontal,4).frame(maxWidth:.infinity,maxHeight:.infinity)
                .background(active ? tool.color.opacity(0.19) : .white.opacity(0.063),in:RoundedRectangle(cornerRadius:quick ? 16 : 13,style:.continuous))
                .lineBorder(active ? tool.color.opacity(0.45) : selected ? app.accent.opacity(0.85) : .white.opacity(0.06),radius:quick ? 16 : 13)
                .overlay(alignment:.topTrailing) {
                    if active { Circle().fill(tool.color).frame(width:6,height:6).padding(9) }
                    else if !quick, let id = tool.shortcut, let key = app.shownShortcut(id) {
                        Text(key).font(.rounded(9,.medium)).foregroundStyle(Color.faint).padding(6)
                    }
                }
        }.buttonStyle(HoverButton(radius:quick ? 16 : 13)).help(tool.rawValue)
            .accessibilityLabel(tool.rawValue)
    }
}
