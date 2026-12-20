import AVFoundation
import SwiftUI
import AppKit
import FoxletCore

@MainActor @Observable
final class SoundDesk:NSObject {
    enum Input { case tuner, speech }
    @ObservationIgnored weak var owner:Workspace?
    @ObservationIgnored private var recorder:AVAudioRecorder?
    @ObservationIgnored private var inputEngine:AVAudioEngine?
    @ObservationIgnored private var request = UUID()
    @ObservationIgnored private var metroTask:Task<Void,Never>?
    @ObservationIgnored private var high:NSSound?
    @ObservationIgnored private var low:NSSound?
    var memoStart:Date?
    var asking = false
    var micError:String?
    var input:Input?
    var meter = 0.0
    var activeSpeech = Date.distantPast
    var pitch:Pitch?
    var bpm:Double = 100
    var beats = 4
    var beat = 0
    var beating = false
    var muted = false
    var tickSoundEnabled = true

    private func ask(_ then:@escaping ()throws->Void) {
        guard !asking, let app = owner else { return }
        guard memoStart == nil else { micError = "Finish your current voice memo first."; return }
        stopInput()
        let id = UUID(); request = id
        micError = nil; asking = true
        Task { @MainActor in
            defer { if id == request { asking = false } }
            guard AVCaptureDevice.default(for:.audio) != nil else { micError = "No microphone connected."; return }
            app.dialogOpen = true
            let granted = await AVCaptureDevice.requestAccess(for:.audio)
            app.dialogOpen = false
            guard id == request else { return }
            guard granted else { micError = "Allow the microphone in System Settings to use this tool."; return }
            do { try then() } catch { stopInput(); micError = error.localizedDescription }
        }
    }
    func startMemo() {
        ask { [weak self] in
            guard let self, let app = self.owner, app.expanded, app.tool == .memo else { return }
            let url = app.paths.output("Voice memo",ext:"m4a",capture:true)
            let settings:[String:Any] = [AVFormatIDKey:kAudioFormatMPEG4AAC,AVSampleRateKey:44100.0,
                                        AVNumberOfChannelsKey:1, AVEncoderAudioQualityKey:AVAudioQuality.high.rawValue]
            let recorder = try AVAudioRecorder(url:url,settings:settings)
            recorder.delegate = self
            recorder.isMeteringEnabled = true
            guard recorder.prepareToRecord(), recorder.record() else { throw ToolError("Could not start recording.") }
            self.recorder = recorder; self.memoStart = Date(); app.host?.relayout()
        }
    }
    func memoLevel() -> Double {
        guard let recorder else { return 0 }
        recorder.updateMeters()
        return min(1,max(0,(Double(recorder.averagePower(forChannel:0))+55)/55))
    }
    func stopMemo() {
        guard let recorder else { return }
        recorder.stop()
        memoStart = nil
        self.recorder = nil
        if FileManager.default.fileExists(atPath:recorder.url.path) {
            owner?.data.addFiles([recorder.url],toCaptures:true)
            owner?.notify("Voice memo saved","waveform")
        }
        owner?.host?.relayout()
    }
    func listen(_ mode:Input) {
        ask { [weak self] in
            guard let self, let app = self.owner, app.expanded else { return }
            let engine = AVAudioEngine()
            let source = engine.inputNode
            let format = source.outputFormat(forBus:0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw ToolError("No audio input available.") }
            let generation = self.request
            let rate = format.sampleRate
            source.installTap(onBus:0,bufferSize:4096,format:format) { [weak self] buffer,_ in
                guard let p = buffer.floatChannelData?[0],buffer.frameLength > 0 else { return }
                let s = Array(UnsafeBufferPointer(start:p,count:Int(buffer.frameLength)))
                let energy = s.reduce(Float(0)) { $0 + $1*$1 } / Float(s.count)
                let level = min(1,max(0,Double(energy.squareRoot())*8))
                let pitch = mode == .tuner ? Pitch.detect(samples:s,rate:rate) : nil
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.request == generation else { return }
                    self.meter = level
                    if level > 0.10 { self.activeSpeech = Date() }
                    self.pitch = pitch
                }
            }
            self.inputEngine = engine
            engine.prepare(); try engine.start()
            self.input = mode
        }
    }
    func stopInput() {
        request = UUID(); asking = false
        if let engine = inputEngine {
            engine.stop(); engine.inputNode.removeTap(onBus:0); inputEngine = nil
        }
        meter = 0; input = nil; pitch = nil; activeSpeech = .distantPast
    }
    func toggleMetronome() {
        if beating { stopBeat() } else { startBeat() }
    }
    func startBeat() {
        metroTask?.cancel()
        if high == nil { high = NSSound(named:"Tink"); low = NSSound(named:"Pop") }
        high?.volume = 0.65; low?.volume = 0.5
        beating = true; beat = beats-1; owner?.host?.relayout()
        metroTask = Task { @MainActor [weak self] in
            let clock = ContinuousClock()
            var next = clock.now
            while !Task.isCancelled {
                guard let self, self.beating else { return }
                self.beat = (self.beat+1) % max(1,self.beats)
                if !self.muted && self.owner?.isolated != true {
                    let sound = self.beat == 0 ? self.high : self.low
                    if sound?.isPlaying == true { sound?.stop() }
                    sound?.play()
                }
                next += .seconds(60.0/max(20,self.bpm))
                if next < clock.now { next = clock.now + .seconds(60.0/max(20,self.bpm)) }
                try? await Task.sleep(until:next,tolerance:.milliseconds(1),clock:clock)
            }
        }
    }
    func stopBeat() {
        metroTask?.cancel(); metroTask = nil; beating = false; beat = 0; owner?.host?.relayout()
    }
    func shutdown() { stopInput(); stopMemo(); stopBeat() }
}

extension SoundDesk:AVAudioRecorderDelegate {
    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder:AVAudioRecorder,error:Error?) {
        Task { @MainActor in
            self.micError = "Recording was interrupted. Check the microphone and available storage."
            self.stopMemo()
        }
    }
}

@MainActor @Observable
final class Playback {
    enum Target:String,CaseIterable { case music = "Music", spotify = "Spotify", local = "Local files"
        var id:String { self == .spotify ? "com.spotify.client" : "com.apple.Music" }
    }
    enum Command { case refresh, playPause, next, previous, seek(Double) }
    var target:Target = .music
    var linked = false
    var title = ""
    var artist = ""
    var position = 0.0
    var duration = 0.0
    var playing = false
    var issue:String?
    var working = false
    var seeking = false
    @ObservationIgnored private var last = Date.distantPast
    @ObservationIgnored private var player:AVAudioPlayer?
    @ObservationIgnored private var queue:[URL] = []
    @ObservationIgnored private var index = 0
    @ObservationIgnored private var connectionID = UUID()
    @ObservationIgnored private let automation = DispatchQueue(label:"local.fox.Foxlet.playback")

    func disconnect() {
        connectionID = UUID()
        player?.stop(); player = nil; linked = false; playing = false; title = ""; artist = ""; duration = 0; position = 0; issue = nil
    }
    func load(_ files:[URL]) {
        queue = files; index = 0
        localFile(start:false)
    }
    private func localFile(start:Bool) {
        guard queue.indices.contains(index) else { return }
        do {
            let item = queue[index]
            player?.stop()
            let audio = try AVAudioPlayer(contentsOf:item)
            audio.prepareToPlay()
            player = audio; duration = audio.duration; position = 0
            title = item.deletingPathExtension().lastPathComponent
            artist = "Track \(index+1) of \(queue.count)"
            linked = true; playing = start && audio.play(); issue = nil
        } catch { issue = error.localizedDescription }
    }
    func pollIfNeeded(visible:Bool = true) {
        let interval:TimeInterval = visible || target == .local ? 0.75 : 6
        if linked && !seeking && !working && Date().timeIntervalSince(last) > interval { send(.refresh) }
    }
    func send(_ command:Command) {
        last = Date()
        if target == .local {
            guard let player else { return }
            switch command {
            case .playPause: if player.isPlaying { player.pause() } else { player.play() }
            case .previous,.next:
                guard !queue.isEmpty else { return }
                if case .next = command { index = (index+1)%queue.count }
                else { index = (index+queue.count-1)%queue.count }
                localFile(start:true); return
            case .seek(let x): player.currentTime = min(max(0,x),duration)
            case .refresh: break
            }
            playing = player.isPlaying; position = player.currentTime
            return
        }
        guard !working else { return }
        guard !NSRunningApplication.runningApplications(withBundleIdentifier:target.id).isEmpty else {
            issue = "Open \(target.rawValue) and start a track first."; linked = false; return
        }
        let line:String
        switch command {
        case .playPause: line = "playpause"
        case .next: line = "next track"
        case .previous: line = "previous track"
        case .refresh: line = ""
        case .seek(let x): line = "set player position to \(Int(min(max(0,x),duration)))"
        }
        let service = target, activeConnection = connectionID
        // Only a fixed application ID, fixed verbs and bounded integer positions go into this script.
        let source = """
        with timeout of 4 seconds
            tell application id "\(service.id)"
                \(line)
                return {name of current track as text, artist of current track as text, duration of current track as real, player position as real, (player state is playing)}
            end tell
        end timeout
        """
        working = true
        automation.async { [weak self] in
            var error:NSDictionary?
            let response = NSAppleScript(source:source)?.executeAndReturnError(&error)
            let name = response?.atIndex(1)?.stringValue
            let artist = response?.atIndex(2)?.stringValue ?? ""
            let duration = (response?.atIndex(3)?.doubleValue ?? 0) / (service == .spotify ? 1000 : 1)
            let position = response?.atIndex(4)?.doubleValue ?? 0
            let state = response?.atIndex(5)?.booleanValue ?? false
            let problem = error?[NSAppleScript.errorNumber] as? Int
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.working = false
                guard self.target == service, self.connectionID == activeConnection else { return }
                guard let name, problem == nil else {
                    self.issue = problem == -1743 ? "Allow playback control in System Settings → Privacy & Security → Automation." : "Choose a track in \(service.rawValue), then reconnect."
                    self.linked = false
                    return
                }
                self.title = name; self.artist = artist; self.duration = max(0,duration); self.position = max(0,position)
                self.playing = state; self.linked = true; self.issue = nil
            }
        }
    }
}
