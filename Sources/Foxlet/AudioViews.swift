import SwiftUI
import AppKit
import FoxletCore
import UniformTypeIdentifiers

struct AudioView:View {
    @Environment(Workspace.self) var app
    let tool:Tool
    @State private var taps = [Date]()
    var sound:SoundDesk { app.sound }
    var body:some View {
        switch tool {
        case .memo: memo
        case .metronome: metronome
        default: tuner
        }
    }
    var memo:some View {
        HStack(spacing:10) {
            Surface(tint:.rose) {
                VStack(spacing:13) {
                    if let start = sound.memoStart {
                        TimelineView(.periodic(from:.now,by:0.1)) { _ in
                            LevelBars(level:sound.memoLevel(),color:.rose)
                        }
                        Text(Countdown.clock(Int(app.time.timeIntervalSince(start)))).font(.rounded(32,.bold)).monospacedDigit()
                        ActionButton("Stop & save","stop.fill",tint:.rose) { sound.stopMemo() }
                    } else {
                        Image(systemName:"mic.fill").font(.ui(33)).foregroundStyle(Color.rose)
                        Text("Voice memo").font(.rounded(20,.bold))
                        ActionButton(sound.asking ? "Opening…" : "Record","record.circle",tint:.rose) { sound.startMemo() }.disabled(sound.asking)
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }.frame(width:290)
            Surface(16) {
                VStack(alignment:.leading,spacing:10) {
                    SectionLabel("Local recordings","waveform",color:.rose)
                    Text(sound.micError ?? "Recordings continue when you close the panel. Click the red indicator to finish and save an M4A in Captures.")
                        .font(.ui(12,.regular)).foregroundStyle(sound.micError == nil ? Color.subtle : .rose).fixedSize(horizontal:false,vertical:true)
                    if let memo = app.data.captures.first(where:{ $0.url.pathExtension == "m4a" }) {
                        Button { app.open(memo.url) } label: {
                            Label(memo.url.lastPathComponent,systemImage:"play.circle.fill").lineLimit(1).truncationMode(.middle).padding(7)
                        }.buttonStyle(HoverButton())
                    }
                    Spacer(minLength:0)
                    ActionButton("Open captures","photo.on.rectangle",small:true) { app.navigate(.captures) }
                }
            }
        }
    }
    var tuner:some View {
        let input = sound.input == .tuner
        let p = sound.pitch
        return HStack(spacing:10) {
            Surface(tint:.rose) {
                VStack(spacing:9) {
                    Text(p?.note ?? "—").font(.rounded(48,.bold))
                        .foregroundStyle(abs(p?.cents ?? 100) < 5 ? Color.minty : .white)
                    HStack(spacing:5) {
                        ForEach(-10...10,id:\.self) { i in
                            let active = p != nil && Int(round(Double(p?.cents ?? 0)/5)) == i
                            Capsule().fill(active ? abs(i) < 2 ? Color.minty : .rose : Color.white.opacity(i == 0 ? 0.6 : 0.20))
                                .frame(width:active ? 5 : 3,height:i == 0 ? 35 : (i%5 == 0 ? 24 : 14))
                        }
                    }.frame(height:36)
                    Text(p.map { String(format:"%.1f Hz  ·  %+d cents",$0.frequency,$0.cents) } ?? (input ? "Listening…" : "A4 = 440 Hz"))
                        .font(.code(12,.medium)).foregroundStyle(Color.subtle)
                    LevelBars(level:sound.meter,color:.minty)
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }.frame(width:320)
            Surface(17) {
                VStack(alignment:.leading,spacing:13) {
                    SectionLabel("Chromatic tuner","tuningfork",color:.rose)
                    Text(sound.micError ?? "Play a single sustained note. Aim for the center of the scale. Audio is analyzed live and discarded.")
                        .font(.ui(13,.regular)).foregroundStyle(sound.micError == nil ? Color.subtle : .rose).fixedSize(horizontal:false,vertical:true)
                    Spacer()
                    ActionButton(input ? "Stop listening" : "Start listening",input ? "stop.fill" : "mic.fill",tint:.rose) {
                        if input { sound.stopInput() } else { sound.listen(.tuner) }
                    }.disabled(sound.asking)
                }
            }
        }
    }
    var metronome:some View {
        @Bindable var s = app.sound
        return HStack(spacing:10) {
            Surface(tint:.rose) {
                VStack(spacing:17) {
                    HStack(alignment:.firstTextBaseline,spacing:5) {
                        Text("\(Int(s.bpm))").font(.rounded(44,.bold)).monospacedDigit()
                        Text("BPM").foregroundStyle(Color.subtle).font(.rounded(12,.semibold))
                    }
                    HStack(spacing:10) {
                        ForEach(0..<s.beats,id:\.self) { i in
                            Circle().fill(s.beating && s.beat == i ? (i == 0 ? Color.rose : .honey) : Color.white.opacity(0.15)).frame(width:18,height:18)
                        }
                    }
                    ActionButton(s.beating ? "Stop" : "Start",s.beating ? "stop.fill" : "play.fill",tint:.rose) { sound.toggleMetronome() }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }.frame(width:283)
            Surface(17) {
                VStack(alignment:.leading,spacing:12) {
                    HStack {
                        SectionLabel("Tempo","metronome")
                        Spacer()
                        ActionButton("Tap tempo","hand.tap",small:true) { tap() }
                        IconButton(s.muted ? "speaker.slash.fill" : "speaker.wave.2.fill","Toggle sound",color:s.muted ? .subtle : .rose) { s.muted.toggle() }
                    }
                    HStack {
                        IconButton("minus","Slower",size:25,fill:.white.opacity(0.07)) { s.bpm = max(30,s.bpm-1) }
                        Slider(value:$s.bpm,in:30...260,step:1).tint(.rose)
                        IconButton("plus","Faster",size:25,fill:.white.opacity(0.07)) { s.bpm = min(260,s.bpm+1) }
                    }
                    Text("Beats per bar").foregroundStyle(Color.subtle).font(.ui(12))
                    HStack(spacing:5) {
                        ForEach([2,3,4,5,6,7,8],id:\.self) { n in
                            FilterChip("\(n)",selected:s.beats == n,tint:.rose) { s.beats = n; if s.beating { s.startBeat() } }
                        }
                    }
                }
            }
        }
    }
    func tap() {
        let now = Date()
        if let t = taps.last, now.timeIntervalSince(t)>2 { taps = [] }
        taps.append(now); taps = Array(taps.suffix(6))
        if let start = taps.first, taps.count > 1 {
            sound.bpm = min(260,max(30,(60*Double(taps.count-1)/max(0.001,now.timeIntervalSince(start))).rounded()))
            if sound.beating { sound.startBeat() }
        }
    }
}

struct LevelBars:View {
    let level:Double
    var color:Color
    var body:some View {
        HStack(spacing:3) {
            ForEach(0..<26,id:\.self) { i in
                Capsule().fill(Double(i)/26 < level ? color : .white.opacity(0.12)).frame(width:4,height:13)
            }
        }
    }
}

struct PlayerView:View {
    @Environment(Workspace.self) var app
    var body:some View {
        @Bindable var p = app.player
        return HStack(spacing:10) {
            Surface(14,tint:.rose) {
                VStack(alignment:.leading,spacing:10) {
                    SectionLabel("Audio source","music.note",color:.rose)
                    ForEach(Playback.Target.allCases,id:\.self) { target in
                        Button {
                            if p.target != target { p.disconnect(); p.target = target }
                        } label: {
                            HStack {
                                Image(systemName:target == .local ? "folder" : "music.note")
                                Text(target.rawValue)
                                Spacer()
                                if p.target == target { Image(systemName:"checkmark").foregroundStyle(Color.rose) }
                            }.padding(.horizontal,9).frame(height:35).rowWash(p.target == target,.rose)
                        }.buttonStyle(HoverButton()).disabled(p.working)
                    }
                }
            }.frame(width:184)
            Surface(15) {
                if p.linked {
                    VStack(spacing:10) {
                        HStack(spacing:12) {
                            Image(systemName:"music.note").font(.ui(23,.semibold)).foregroundStyle(Color.rose)
                                .frame(width:56,height:56).background(Color.rose.opacity(0.13),in:RoundedRectangle(cornerRadius:13))
                            VStack(alignment:.leading,spacing:4) {
                                Text(p.title).font(.rounded(18,.bold)).lineLimit(1)
                                Text(p.artist).font(.ui(12)).foregroundStyle(Color.subtle).lineLimit(1)
                            }
                            Spacer()
                            IconButton("xmark","Disconnect") { p.disconnect() }
                        }
                        HStack {
                            Text(Countdown.clock(Int(p.position)))
                            Slider(value:$p.position,in:0...max(1,p.duration)) { active in
                                p.seeking = active
                                if !active { p.send(.seek(p.position)) }
                            }.tint(.rose)
                            Text(Countdown.clock(Int(p.duration)))
                        }.font(.code(11)).foregroundStyle(Color.subtle)
                        HStack(spacing:14) {
                            IconButton("backward.fill","Previous track",color:.white,size:32) { p.send(.previous) }
                            IconButton(p.playing ? "pause.fill" : "play.fill","Play or pause",color:.ink,size:43,fill:.rose) { p.send(.playPause) }
                            IconButton("forward.fill","Next track",color:.white,size:32) { p.send(.next) }
                        }
                    }.frame(maxHeight:.infinity)
                } else {
                    let local = p.target == .local
                    PromptView("music.note",p.target.rawValue,p.issue ?? (local ? "Choose one or more tracks on your Mac." : "Control a running player. macOS may ask to allow Automation."),
                               tint:.rose,button:p.working ? "Connecting…" : local ? "Choose audio…" : "Connect") {
                        if local { app.chooseFiles([.audio],directories:false) { p.load($0) } }
                        else { p.send(.refresh) }
                    }
                }
            }
        }
    }
}
