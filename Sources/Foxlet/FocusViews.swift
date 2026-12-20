import SwiftUI
import AppKit
import FoxletCore
import EventKit

struct TimerView:View {
    @Environment(Workspace.self) var app
    @State private var minutes = ""
    @State private var seconds = ""
    var body:some View {
        HStack(spacing:10) {
            FocusScene(big:true).frame(width:350)
            Surface(14,tint:app.accent) {
                VStack(alignment:.leading,spacing:11) {
                    HStack {
                        SectionLabel("Sessions","timer",color:app.accent)
                        Spacer()
                        Text("\(app.focusCount) today").font(.ui(12)).foregroundStyle(Color.subtle)
                    }
                    HStack(spacing:5) {
                        ForEach([15,25,45,60],id:\.self) { m in
                            FilterChip("\(m)m",selected:app.data.timer.duration == m*60 && app.data.timer.label == "Focus",tint:app.accent) { app.preset(m*60) }
                        }
                    }
                    HStack(spacing:5) {
                        ForEach([5,10,20],id:\.self) { m in
                            FilterChip("\(m)m break",selected:app.data.timer.duration == m*60 && app.data.timer.label == "Break",tint:.minty) {
                                app.preset(m*60,label:"Break")
                            }
                        }
                    }
                    Divider()
                    Text("Custom countdown").font(.ui(12)).foregroundStyle(Color.subtle)
                    HStack(spacing:6) {
                        InlineField(hint:"Minutes",text:$minutes,onSubmit:set)
                        Text(":").foregroundStyle(Color.subtle)
                        InlineField(hint:"Seconds",text:$seconds,onSubmit:set)
                        ActionButton("Set",tint:app.accent,action:set).disabled(value == nil)
                    }
                }
            }
        }
    }
    var value:Int? {
        guard let m = Int(minutes.trimmed.or("0")), let s = Int(seconds.trimmed.or("0")), (0...1439).contains(m), (0...59).contains(s),
              m+s > 0 else { return nil }
        return m*60+s
    }
    func set() { if let value { app.preset(value,label:"Timer"); minutes = ""; seconds = "" } }
}

struct AwakeView:View {
    @Environment(Workspace.self) var app
    @State private var minutes = 60
    var body:some View {
        HStack(spacing:10) {
            Surface(tint:.minty) {
                VStack(spacing:12) {
                    Image(systemName:app.awake ? "cup.and.saucer.fill" : "moon.stars.fill")
                        .font(.ui(34,.medium)).foregroundStyle(app.awake ? Color.minty : .lilac)
                    Text(app.awake ? "Staying awake" : "Normal sleep").font(.rounded(22,.bold))
                    if let until = app.awakeUntil {
                        Text(Countdown.clock(Int(ceil(until.timeIntervalSince(app.time))))+" left").monospacedDigit().foregroundStyle(Color.minty)
                    } else { Text(app.awake ? "Until you stop it" : "Your usual settings apply").foregroundStyle(Color.subtle) }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }.frame(width:267)
            Surface(18) {
                VStack(alignment:.leading,spacing:12) {
                    SectionLabel("Keep the Mac and display awake")
                    Text("Prevents idle sleep while Foxlet runs. Closing a laptop lid or choosing Sleep still works.")
                        .font(.ui(12.5,.regular)).foregroundStyle(Color.subtle).fixedSize(horizontal:false,vertical:true)
                    HStack(spacing:5) {
                        ForEach([15,30,60,120,0],id:\.self) { m in
                            FilterChip([0:"Until off",60:"1h",120:"2h"][m] ?? "\(m)m",selected:m == minutes,tint:.minty) {
                                minutes = m
                                if app.awake { app.setAwake(true,minutes:m == 0 ? nil : m) }
                            }
                        }
                    }
                    Spacer()
                    ActionButton(app.awake ? "Allow sleep" : "Keep awake",app.awake ? "moon" : "cup.and.saucer.fill",tint:.minty) {
                        app.setAwake(!app.awake,minutes:minutes == 0 ? nil : minutes)
                    }
                }
            }
        }.onAppear { if app.awake && app.awakeUntil == nil { minutes = 0 } }
    }
}

struct EventsView:View {
    @Environment(Workspace.self) var app
    var body:some View {
        let c = app.calendar
        Surface(13,tint:.sky) {
            if !c.enabled {
                PromptView("calendar","Up next",c.issue ?? "See upcoming timed events for the next seven days. Foxlet reads your calendar for this session and never edits it.",
                           tint:.sky,button:c.loading ? "Connecting…" : "Connect Calendar") { c.authorize() }
            } else {
                VStack(spacing:9) {
                    HStack {
                        SectionLabel("Next seven days","calendar",color:.sky)
                        Spacer()
                        IconButton("arrow.clockwise","Refresh events",size:24) { c.refreshIfNeeded(force:true) }
                        ActionButton("Disconnect",small:true) { c.disconnect() }
                    }
                    if c.entries.isEmpty { Text("No timed events this week.").foregroundStyle(Color.subtle).frame(maxWidth:.infinity,maxHeight:.infinity) }
                    ScrollView {
                        VStack(spacing:6) {
                            ForEach(c.entries) { e in
                                HStack(spacing:10) {
                                    Capsule().fill(e.color).frame(width:4,height:31)
                                    VStack(alignment:.leading,spacing:3) {
                                        Text(e.title).font(.ui(13,.semibold)).lineLimit(1)
                                        Text(e.calendar).font(.ui(11)).foregroundStyle(Color.subtle)
                                    }
                                    Spacer()
                                    Text(e.date.formatted(.dateTime.weekday().hour().minute())+" – "+e.end.formatted(date:.omitted,time:.shortened)).monospacedDigit().font(.ui(12))
                                    if let link = e.link { ActionButton("Open link","arrow.up.right",small:true) { app.open(link) } }
                                }.padding(7).background(.white.opacity(0.06),in:RoundedRectangle(cornerRadius:10))
                            }
                        }
                    }
                }
            }
        }
    }
}

struct ScriptView:View {
    @Environment(Workspace.self) var app
    @State private var rolling = false
    @State private var playing = false
    @State private var offset = 0.0
    @State private var speed = 42.0
    @State private var font = 26.0
    @State private var textHeight = 0.0
    @State private var mirror = false
    @State private var lastTick = Date()
    @State private var countdown = 0
    @State private var follow = false
    @State private var previousPin = false
    @State private var goAt:Date?
    var body:some View {
        @Bindable var model = app
        VStack(spacing:10) {
            if rolling {
                ZStack {
                    GeometryReader { geo in
                        Text(app.data.prompter)
                            .font(.system(size:font,weight:.semibold,design:.rounded))
                            .lineSpacing(10).multilineTextAlignment(.center)
                            .frame(width:geo.size.width-80)
                            .fixedSize(horizontal:false,vertical:true)
                            .background(GeometryReader { proxy in
                                Color.clear.onChange(of:proxy.size.height,initial:true) { _,v in textHeight = v }
                            })
                            .offset(x:40,y:geo.size.height*0.36-offset)
                            .scaleEffect(x:mirror ? -1 : 1,y:1,anchor:.center)
                            .frame(width:geo.size.width,alignment:.leading)
                    }.clipped()
                        .mask(LinearGradient(stops:[.init(color:.clear,location:0),.init(color:.black,location:0.14),
                                                     .init(color:.black,location:0.78),.init(color:.clear,location:1)],startPoint:.top,endPoint:.bottom))
                    HStack {
                        Image(systemName:"arrowtriangle.right.fill")
                        Spacer()
                        Image(systemName:"arrowtriangle.left.fill")
                    }.foregroundStyle(app.accent).padding(.horizontal,12)
                    if countdown > 0 { Text("\(countdown)").font(.rounded(56,.bold)).frame(width:98,height:98).background(Color.black.opacity(0.92),in:Circle()) }
                }.background(.black,in:RoundedRectangle(cornerRadius:17)).frame(maxHeight:.infinity)
                    .contentShape(Rectangle()).onTapGesture { playing.toggle() }
                    .task {
                        lastTick = Date()
                        while !Task.isCancelled {
                            let now = Date(), dt = min(0.12,now.timeIntervalSince(lastTick))
                            lastTick = now
                            if let goAt { countdown = max(0,Int(ceil(goAt.timeIntervalSince(now)))) }
                            if playing && countdown == 0 && (!follow || now.timeIntervalSince(app.sound.activeSpeech)<0.48) {
                                offset += speed*dt
                                if offset > textHeight+55 { playing = false; offset = 0 }
                            }
                            if follow && app.sound.micError != nil { follow = false; playing = false }
                            try? await Task.sleep(for:.milliseconds(25))
                        }
                    }
                HStack(spacing:9) {
                    ActionButton("Edit","pencil",small:true) { stop() }
                    IconButton(playing ? "pause.fill" : "play.fill","Play or pause",color:.ink,size:30,fill:app.accent) { playing.toggle() }
                    IconButton("arrow.counterclockwise","Restart",size:25) { offset = 0; countdown = 0; goAt = nil }
                    Text("Speed").foregroundStyle(Color.subtle)
                    Slider(value:$speed,in:12...130).frame(width:107)
                    Text("\(Int(speed))").font(.code(11)).frame(width:23)
                    IconButton("textformat.size.smaller","Smaller",size:25) { font = max(16,font-2) }
                    IconButton("textformat.size.larger","Larger",size:25) { font = min(52,font+2) }
                    Spacer()
                    if follow && app.sound.input == .speech {
                        Circle().fill(app.sound.meter > 0.1 ? Color.minty : Color.subtle).frame(width:8,height:8)
                    }
                    ActionButton(follow ? "Voice on" : "Voice pace","mic",tint:follow ? .minty : nil,small:true) {
                        follow.toggle()
                        if follow { app.sound.listen(.speech) } else { app.sound.stopInput() }
                    }
                    IconButton("arrow.left.and.right.righttriangle.left.righttriangle.right","Mirror text",color:mirror ? app.accent : .subtle) { mirror.toggle() }
                }
                if let problem = app.sound.micError { Text(problem).foregroundStyle(Color.rose).font(.ui(11)) }
            } else {
                Surface(15,tint:.lilac) {
                    VStack(alignment:.leading,spacing:10) {
                        HStack {
                            SectionLabel("Script","text.rectangle",color:.lilac)
                            Spacer()
                            Text("\(app.data.prompter.split(whereSeparator:\.isWhitespace).count) words").font(.ui(11)).foregroundStyle(Color.subtle)
                            IconButton("doc.on.doc","Copy script",size:25) { app.copy(app.data.prompter) }.disabled(app.data.prompter.isEmpty)
                        }
                        WritingPad(text:$model.data.prompter,prompt:"Write or paste your script here…",size:17,autoFocus:app.keyboardFocus)
                        HStack {
                            ActionButton("Transpose","music.note",small:true) { app.openTool(.transpose) }
                            Text("Voice pace scrolls while the mic hears sound.").font(.ui(11.5,.regular)).foregroundStyle(Color.subtle).lineLimit(2)
                            Spacer()
                            ActionButton("Start reading","play.fill",tint:app.accent) {
                                previousPin = app.pinned; app.pinned = true
                                offset = 0; countdown = 3; goAt = Date().addingTimeInterval(3)
                                rolling = true; playing = true
                            }.disabled(app.data.prompter.trimmed.isEmpty)
                        }
                    }
                }
            }
        }.onDisappear { if rolling { stop() } }
    }
    func stop() { rolling = false; playing = false; follow = false; app.sound.stopInput(); app.pinned = previousPin }
}

struct ChordView:View {
    @Environment(Workspace.self) var app
    @State private var text = ""
    @State private var amount = 2
    @State private var flats = false
    var result:String { Chords.transpose(text,by:amount,useFlats:flats) }
    var body:some View {
        VStack(spacing:10) {
            HStack(spacing:9) {
                IconButton("minus","Transpose down",size:28,fill:.white.opacity(0.1)) { amount = max(-12,amount-1) }
                Text("\(amount >= 0 ? "+" : "")\(amount) semitones").monospacedDigit().frame(width:108)
                IconButton("plus","Transpose up",size:28,fill:.white.opacity(0.1)) { amount = min(12,amount+1) }
                Toggle("Flats",isOn:$flats).controlSize(.small)
                Spacer()
                ActionButton("Copy","doc.on.doc",small:true) { app.copy(result) }.disabled(text.isEmpty)
                ActionButton("Use in Prompter","text.rectangle",tint:app.accent,small:true) {
                    if !app.data.prompter.trimmed.isEmpty && app.data.prompter != result {
                        app.data.notes.append(Note(app.data.prompter)); app.notify("Original saved in Notes","note.text")
                    }
                    app.data.prompter = result; app.navigate(.prompter)
                }.disabled(text.isEmpty)
            }
            HStack(spacing:10) {
                Surface { WritingPad(text:$text,prompt:"Enter chords like C G Am F or [C]Words with [G]chords.",mono:true) }
                Surface(tint:.rose) { ScrollView { Text(result.or("Transposed chords")).font(.code(14)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading) } }
            }
            Text("Use chord-only lines or wrap chords in square brackets within lyrics.").font(.ui(11.5)).foregroundStyle(Color.subtle)
        }.onAppear { text = app.data.prompter }
    }
}
