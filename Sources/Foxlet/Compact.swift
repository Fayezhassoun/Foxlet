import SwiftUI
import FoxletCore

enum CompactBadge {
    case timer, music, beat, agents, review, chat, event, awake
    var width:CGFloat {
        switch self {
        case .timer: 92
        case .music: 41
        case .beat: 62
        case .agents,.chat: 51
        case .review: 80
        case .event: 68
        case .awake: 41
        }
    }
    var name:String {
        switch self {
        case .timer: "Focus timer"
        case .music: "Now playing"
        case .beat: "Metronome"
        case .agents: "Running agents"
        case .chat: "Open agent chat"
        case .review: "Waiting for your input"
        case .event: "Next calendar event"
        case .awake: "Keep Awake is on"
        }
    }
}

extension Workspace {
    var eventMinutes:Int? {
        guard calendar.enabled, let entry = calendar.entries.first(where: { $0.end > time }),
              entry.date.timeIntervalSince(time) <= 1800 else { return nil }
        return max(0,Int(ceil(entry.date.timeIntervalSince(time)/60)))
    }
    var compactBadges:(left:CompactBadge?,right:CompactBadge?) {
        var work:[CompactBadge] = [], audio:[CompactBadge] = []
        if agents.waitingCount > 0 { work.append(.review) }
        if agents.unreadChats > 0 || agents.sendingChats > 0 { work.append(.chat) }
        if eventMinutes != nil { work.append(.event) }
        if agents.waitingCount == 0 && agents.runningCount > 0 && agents.sendingChats == 0 { work.append(.agents) }
        if awake { work.append(.awake) }
        if (sound.memoStart != nil || capture.recordStart != nil) && (data.timer.isRunning || data.timer.isPaused) {
            audio.append(.timer)
        }
        if sound.beating { audio.append(.beat) }
        if player.linked && player.playing { audio.append(.music) }
        return (audio.first ?? work.dropFirst().first, work.first ?? audio.dropFirst().first)
    }
    func openBadge(_ badge:CompactBadge) {
        switch badge {
        case .agents,.review:
            if agents.pending.isEmpty { agents.closeChat() }
            navigate(.agents)
        case .chat: agents.openChatBadge()
        case .event: openTool(.event)
        case .awake: openTool(.awake)
        case .timer: openTool(.timer)
        case .music: openTool(.player)
        case .beat: openTool(.metronome)
        }
    }
}

struct ActivityButton:View {
    @Environment(Workspace.self) var app
    let side:CompactBadge
    let height:CGFloat
    @State private var hovering = false
    var body:some View {
        Button { app.openBadge(side) } label: {
            HStack(spacing:4) {
                switch side {
                case .timer:
                    Image(systemName:"timer")
                    Text(app.timerText)
                case .music:
                    Image(systemName:"waveform").font(.ui(13,.semibold)).foregroundStyle(Color.rose)
                case .beat:
                    Image(systemName:"metronome").foregroundStyle(app.sound.beat == 0 ? .white : app.accent)
                    Text("\(Int(app.sound.bpm))")
                case .agents:
                    Image(systemName:"terminal").foregroundStyle(Color.minty)
                    Text("\(min(99,app.agents.runningCount))")
                case .chat:
                    Image(systemName:app.agents.unreadChats > 0 ? "bubble.left.fill" : "ellipsis.bubble")
                        .foregroundStyle(app.agents.unreadChats > 0 ? app.accent : .minty)
                    Text("\(max(1,app.agents.unreadChats > 0 ? app.agents.unreadChats : app.agents.sendingChats))")
                case .review:
                    Image(systemName:"text.bubble.fill").foregroundStyle(app.accent)
                    Text("Review")
                case .event:
                    let minutes = app.eventMinutes ?? 0
                    Image(systemName:"calendar").foregroundStyle(Color.sky)
                    Text(minutes == 0 ? "Now" : "\(minutes)m")
                case .awake:
                    Image(systemName:"cup.and.saucer.fill").foregroundStyle(Color.minty)
                }
            }.font(.rounded(11,.semibold)).monospacedDigit().foregroundStyle(.white).lineLimit(1)
                .frame(width:side.width,height:min(24,height-3))
                .background(.black,in:Capsule())
                .overlay(Capsule().strokeBorder(hovering ? app.accent : .white.opacity(0.20)))
                .frame(height:height).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .help(side.name).accessibilityLabel(side.name)
            .onHover { hovering = $0 }
    }
}

struct CompactPill: View {
    @Environment(Workspace.self) var app
    @Environment(GeometryState.self) var window
    var hovered:Bool
    var drop:Bool
    var recording:Date? { app.capture.recordStart ?? app.sound.memoStart }
    var timing:Bool { app.data.timer.isRunning || app.data.timer.isPaused }
    var body: some View {
        let m = window.metrics
        let wings = m.notch > 0
        VStack(spacing:0) {
            if let notice = app.alert, !wings && !drop && recording == nil {
                message(notice).padding(.horizontal,15).frame(height:m.statusHeight)
            } else {
                HStack(spacing:wings ? 0 : 6) {
                    if wings {
                        leading.frame(width:(m.centerWidth-m.notch)/2)
                        Color.clear.frame(width:m.notch)
                        trailing.frame(width:(m.centerWidth-m.notch)/2)
                    } else { leading; trailing }
                }.frame(height:m.statusHeight)
                if let notice = app.alert, wings && !drop && recording == nil {
                    message(notice).padding(.bottom,5).padding(.horizontal,12)
                }
            }
        }.font(.rounded(12,.semibold)).monospacedDigit().lineLimit(1)
            .frame(maxWidth:.infinity,maxHeight:.infinity)
            .background(NotchShape(top:6,bottom:12).fill(Color.black))
            .overlay(NotchShape(top:6,bottom:12).stroke(drop ? app.accent : .white.opacity(0.15),lineWidth:1))
    }
    func message(_ notice:Notice) -> some View {
        HStack(spacing:6) {
            Image(systemName:notice.symbol).foregroundStyle(notice.error ? Color.rose : app.accent)
            Text(notice.text).minimumScaleFactor(0.88)
        }.help(notice.text)
    }
    @ViewBuilder var leading:some View {
        if recording != nil {
            Circle().fill(Color.rose).frame(width:9,height:9)
        } else if drop {
            Image(systemName:"tray.and.arrow.down.fill").foregroundStyle(app.accent)
        } else if timing {
            ZStack {
                Circle().stroke(.white.opacity(0.2),lineWidth:2)
                Circle().trim(from:0,to:max(0.035,1-app.data.timer.fraction(at:app.time)))
                    .stroke(app.accent,style:StrokeStyle(lineWidth:2,lineCap:.round)).rotationEffect(.degrees(-90))
                if !app.data.timer.isRunning { Image(systemName:"pause.fill").font(.ui(6,.bold)) }
            }.frame(width:14,height:14)
        } else {
            FoxMark(asleep:!(hovered || app.awake)).frame(width:19,height:19)
                .rotationEffect(.degrees(hovered && app.animate ? -9 : 0))
                .animation(app.animate ? .spring(duration:0.28) : nil,value:hovered)
        }
    }
    @ViewBuilder var trailing:some View {
        if let start = recording {
            Text(Countdown.clock(max(0,Int(app.time.timeIntervalSince(start))))).foregroundStyle(Color.rose)
        } else if drop {
            Text("Shelf").foregroundStyle(app.accent)
        } else if timing {
            Text(app.timerText).foregroundStyle(app.data.timer.isRunning ? app.accent : .subtle)
        } else {
            HStack(spacing:6) {
                if window.metrics.notch == 0 { Text("Foxlet").foregroundStyle(.white.opacity(0.9)) }
                Image(systemName:"chevron.down").font(.ui(9,.bold)).foregroundStyle(Color.faint)
            }
        }
    }
}
