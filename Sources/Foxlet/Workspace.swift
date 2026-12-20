import SwiftUI
import AppKit
import FoxletCore
import UniformTypeIdentifiers
import ServiceManagement

@MainActor @Observable
final class Preferences {
    @ObservationIgnored private let defaults: UserDefaults
    var pack: Pack { didSet { defaults.set(pack.rawValue, forKey:"pack") } }
    var accent: Accent { didSet { defaults.set(accent.rawValue, forKey:"accent") } }
    var quick: [Tool] { didSet { defaults.set(quick.map(\.rawValue), forKey:"quick") } }
    var layout: LayoutStyle { didSet { defaults.set(layout.rawValue, forKey:"layout") } }
    var glass: Bool { didSet { defaults.set(glass, forKey:"glass") } }
    var hover: Bool { didSet { defaults.set(hover, forKey:"hover") } }
    var showPill: Bool { didSet { defaults.set(showPill, forKey:"pill") } }
    var chime: Bool { didSet { defaults.set(chime, forKey:"chime") } }
    var animate: Bool { didSet { defaults.set(animate, forKey:"animate") } }
    var clipEnabled: Bool { didSet { defaults.set(clipEnabled, forKey:"clipEnabled") } }
    var persistClips: Bool { didSet { defaults.set(persistClips, forKey:"persistClips") } }
    var dismissCopy: Bool { didSet { defaults.set(dismissCopy, forKey:"dismissCopy") } }
    var exclusions: String { didSet { defaults.set(exclusions, forKey:"exclusions") } }
    var shortcuts: Bool { didSet { defaults.set(shortcuts, forKey:"shortcuts") } }
    var bindings:[String:String] { didSet { defaults.set(bindings,forKey:"bindings") } }
    var bridgeEnabled: Bool { didSet { defaults.set(bridgeEnabled, forKey:"bridgeEnabled") } }
    var batteryAlert: Bool { didSet { defaults.set(batteryAlert, forKey:"batteryAlert") } }
    var displayID: Int { didSet { defaults.set(displayID, forKey:"displayID") } }
    var colorFormat: String { didSet { defaults.set(colorFormat, forKey:"colorFormat") } }
    var activeTab: Page { didSet { defaults.set(activeTab.rawValue, forKey:"activeTab") } }

    init(_ d: UserDefaults) {
        defaults = d
        d.register(defaults:["chime":true,"animate":true,"shortcuts":true,"pill":true,"dismissCopy":true])
        pack = Pack(rawValue: d.string(forKey:"pack") ?? "") ?? .everyday
        accent = Accent(rawValue: d.string(forKey:"accent") ?? "") ?? .apricot
        let q = (d.stringArray(forKey:"quick") ?? []).compactMap(Tool.init(rawValue:))
        quick = q.count == 4 ? q : Pack.everyday.quick
        layout = LayoutStyle(rawValue: d.string(forKey:"layout") ?? "") ?? .floating
        glass = d.bool(forKey:"glass")
        hover = d.bool(forKey:"hover")
        showPill = d.bool(forKey:"pill")
        chime = d.bool(forKey:"chime")
        animate = d.bool(forKey:"animate")
        clipEnabled = d.bool(forKey:"clipEnabled")
        persistClips = d.bool(forKey:"persistClips")
        dismissCopy = d.bool(forKey:"dismissCopy")
        shortcuts = d.bool(forKey:"shortcuts")
        bindings = d.dictionary(forKey:"bindings") as? [String:String] ?? [:]
        exclusions = d.string(forKey:"exclusions") ?? ""
        bridgeEnabled = d.bool(forKey:"bridgeEnabled")
        batteryAlert = d.bool(forKey:"batteryAlert")
        displayID = d.integer(forKey:"displayID")
        colorFormat = d.string(forKey:"colorFormat") ?? "HEX"
        activeTab = Page(rawValue: d.string(forKey:"activeTab") ?? "") ?? .home
    }
    func select(_ p: Pack) {
        pack = p; quick = p.quick; accent = p.accent
    }
}

struct Notice: Identifiable {
    let id = UUID()
    var text: String
    var symbol: String
    var error: Bool
}

@MainActor @Observable
final class Workspace {
    let paths: StorePaths
    let prefs: Preferences
    let isolated: Bool
    var data: Library { didSet { scheduleSave() } }
    // In-memory history is used only while local persistence is disabled.
    var history = ClipHistory()
    var clipArchive: ClipArchive?
    var savedRecent = [Clip]()
    var savedResults = [Clip]()
    var savedCount = 0
    var savedHasUnpinned = false
    var clipSearching = false
    @ObservationIgnored let clipSearch = ClipSearch()
    @ObservationIgnored var clipSearchTask: Task<Void,Never>?
    @ObservationIgnored var recallAfterSearch = false
    var page: Page = .home
    var tool: Tool?
    var previous: Page = .home
    var expanded = false
    var pinned = false
    var targeting = false
    var concealed = false
    var alert: Notice?
    var storageError: String?
    var shortcutFailures: [String] = []
    var shortcutRecording:String?
    var shortcutWarning:String?
    var time = Date()
    var awakeUntil: Date?
    var awake = false
    var keyboardFocus = UUID()
    var toolQuery = ""
    var toolIndex = 0
    var toolGroup: Grouping?
    var clipQuery = "" { didSet { if oldValue != clipQuery { resetClipFilter() } } }
    var activeClipType: ClipType? { didSet { if oldValue != activeClipType { resetClipFilter() } } }
    var clipPins = false { didSet { if oldValue != clipPins { resetClipFilter() } } }
    var selectedClip: UUID?
    var activeNote: UUID? { get { data.selectedNote } set { data.selectedNote = newValue } }
    var busy: String?
    var dialogOpen = false
    var toolInput = ""
    var selectedSettings = "General"
    var saved = true
    var infoCard = false
    var playerShowing = false
    let stats = SystemStats()
    let agents = AgentHub()
    let usage = UsageState()
    let sound = SoundDesk()
    let media = MediaDeck()
    let calendar = Agenda()
    let capture = CaptureService()
    let player = Playback()
    @ObservationIgnored let guide = GuideWindow()
    @ObservationIgnored weak var host: PanelController?
    @ObservationIgnored var registerShortcuts: (()->Void)?
    @ObservationIgnored var dispatchBoundKey: ((ShortcutChord,Bool)->Bool)?
    @ObservationIgnored private var saveTask: Task<Void,Never>?
    @ObservationIgnored private var noticeTask: Task<Void,Never>?
    @ObservationIgnored private var ticker: Timer?
    @ObservationIgnored var pasteTimer: Timer?
    @ObservationIgnored private var wakeToken: NSObjectProtocol?
    @ObservationIgnored private var lastStats = Date.distantPast
    @ObservationIgnored private var lastBattery: Int?
    @ObservationIgnored private var tickWake: NSObjectProtocol?
    @ObservationIgnored var board: NSPasteboard
    @ObservationIgnored var pasteChange: Int = 0
    @ObservationIgnored private var libraryWritable = true
    @ObservationIgnored private var startupIssue: String?
    @ObservationIgnored private let writer = DispatchQueue(label: "local.fox.Foxlet.library", qos: .utility)

    init(paths: StorePaths = StorePaths(), defaults: UserDefaults = .standard, isolated: Bool = false) {
        self.paths = paths; self.isolated = isolated; self.prefs = Preferences(defaults)
        board = isolated ? NSPasteboard.withUniqueName() : .general
        self.data = Library()
        do {
            try paths.prepare()
            data = try paths.load()
        } catch {
            libraryWritable = false
            startupIssue = "Library unavailable. Existing data was left intact. \(error.localizedDescription)"
        }
        if prefs.persistClips {
            do { try openClipArchive() }
            catch { startupIssue = "Saved history unavailable. New copies are temporary. " + error.localizedDescription }
        }
        if data.selectedNote == nil || !data.notes.contains(where: { $0.id == data.selectedNote }) {
            data.selectedNote = data.notes.first?.id
        }
        agents.owner = self; sound.owner = self; capture.owner = self; media.owner = self
    }
    var accent: Color { prefs.accent.color }
    var animate: Bool { prefs.animate && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    var seconds: Int { data.timer.secondsLeft(at: time) }
    var timerText: String { Countdown.clock(seconds) }
    var focusCount: Int { data.sessions.filter { Calendar.current.isDateInToday($0) }.count }
    var tabs: [Page] { prefs.pack.tabs }
    var pageHeight: CGFloat {
        if let tool {
            switch tool {
            case .timer,.awake,.speed,.stats,.battery,.metronome,.tuner,.memo,.player,.event,.screenshot,.record,.picker,.measure: return 224
            case .mirror,.qr,.transform,.translate,.reference,.transpose,.palette,.image,.pdf,.video: return 302
            default: return 255
            }
        }
        switch page {
        case .home: return 211
        case .tools: return 306
        case .settings: return 330
        case .notes,.prompter: return 320
        case .agents: return agents.showingChat ? 410 : 320
        default: return 294
        }
    }
    func start() {
        if let startupIssue { storageError = startupIssue }
        if prefs.clipEnabled { monitorClipboard() }
        if prefs.bridgeEnabled && !isolated { agents.connect() }
        tick()
        Task { @MainActor [weak self] in
            try? await Task.sleep(for:.milliseconds(650))
            self?.stats.refresh()
        }
        let t = Timer(timeInterval: 1, repeats:true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode:.common); ticker = t
        tickWake = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
                                                                     object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }
    func tick() {
        time = Date()
        if data.timer.isRunning && seconds == 0 && data.timer.finishIfNeeded(at:time) {
            if data.timer.label == "Focus" {
                data.sessions.removeAll { $0 < time.addingTimeInterval(-86400*31) }
                data.sessions.append(time)
            }
            if prefs.chime && !isolated { NSSound(named:"Glass")?.play() }
            notify("\(data.timer.label) complete", "checkmark.circle.fill", duration:7)
        }
        if let awakeUntil, time >= awakeUntil { setAwake(false); notify("Sleep restored", "moon.fill") }
        if time.timeIntervalSince(lastStats) >= (expanded ? 3 : 60) {
            stats.refresh()
            if let level = stats.battery, !stats.charging, prefs.batteryAlert,
               level <= 20, (lastBattery ?? 100) > 20 {
                notify("Battery at \(level)%", "battery.25percent", duration:6)
            }
            lastBattery = stats.battery
            lastStats = time
        }
        agents.tick(time)
        calendar.refreshIfNeeded()
        if player.linked { player.pollIfNeeded(visible:expanded && tool == .player) }
        if !expanded, let host {
            let pair = compactBadges, old = host.geometry.metrics
            if pair.left != old.left || pair.right != old.right { host.relayout() }
        }
    }
    func stop() {
        guide.close()
        clipSearchTask?.cancel()
        ticker?.invalidate(); pasteTimer?.invalidate()
        if let tickWake { NSWorkspace.shared.notificationCenter.removeObserver(tickWake) }
        setAwake(false)
        agents.disconnect()
        usage.clear()
        sound.shutdown()
        capture.shutdown()
        stats.cancelSpeed()
        saveTask?.cancel()
        writer.sync {}
        do {
            if libraryWritable { try paths.save(data) }
        } catch { storageError = error.localizedDescription }
        if isolated { board.releaseGlobally() }
    }
    func scheduleSave() {
        guard libraryWritable else { return }
        saved = false
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for:.milliseconds(220))
            guard !Task.isCancelled, let self else { return }
            let state = data, paths = paths
            writer.async { [weak self] in
                do { try paths.save(state); DispatchQueue.main.async { [weak self] in self?.saved = true } }
                catch { DispatchQueue.main.async { [weak self] in self?.storageError = "Save failed. \(error.localizedDescription)" } }
            }
        }
    }
    func notify(_ message: String, _ symbol: String = "checkmark.circle.fill", error: Bool = false, duration: Double = 2.2) {
        noticeTask?.cancel()
        alert = Notice(text:message, symbol:symbol, error:error)
        host?.relayout()
        noticeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for:.seconds(duration))
            guard !Task.isCancelled else { return }
            self?.alert = nil; self?.host?.relayout()
        }
    }
    func fail(_ error: Error) { notify(error.localizedDescription, "exclamationmark.triangle.fill", error:true, duration:5) }
    func navigate(_ page: Page, tool: Tool? = nil) {
        if self.tool != tool || self.page != page { leaveTransientTools() }
        if self.tool == nil && self.page != .settings && page != self.page { previous = self.page }
        if page == .tools && tool == nil { toolQuery = ""; toolGroup = nil; toolIndex = 0 }
        if page == .clipboard { clipQuery = ""; activeClipType = nil; clipPins = false; selectedClip = nil }
        self.page = page; self.tool = tool; infoCard = false; keyboardFocus = UUID()
        host?.show()
    }
    func openTool(_ t: Tool, immediate: Bool = false, input: String = "") {
        if let page = t.page { navigate(page); return }
        if immediate {
            switch t {
            case .screenshot: capture.screenshot(.selection); return
            case .picker: capture.pickColor(); return
            case .awake: setAwake(!awake); notify(awake ? "Keeping Mac awake" : "Sleep restored", awake ? "cup.and.saucer.fill" : "moon.fill"); return
            case .measure: capture.measure(); return
            default: break
            }
        }
        toolInput = input
        navigate(.tools, tool:t)
    }
    func leaveTransientTools() {
        editShortcut(nil)
        sound.stopInput()
        capture.stopMirror()
        playerShowing = false
    }
    func collapse() { host?.hide() }
    func back() {
        if infoCard { infoCard = false }
        else if tool != nil { navigate(.tools) }
        else if page == .settings { navigate(previous) }
        else if page == .agents && agents.showingChat { agents.closeChat() }
        else { collapse() }
    }
    func preset(_ seconds: Int, label: String = "Focus") {
        var next = Countdown(seconds: min(86399,max(1,seconds))); next.label = label
        data.timer = next
    }
    func toggleTimer() {
        time = Date()
        if data.timer.isRunning { data.timer.pause(at:time) }
        else { data.timer.start(at:time) }
        host?.relayout()
    }
    func resetTimer() { data.timer.reset(); host?.relayout() }
    func setAwake(_ on: Bool, minutes: Int? = nil) {
        if let wakeToken { ProcessInfo.processInfo.endActivity(wakeToken); self.wakeToken = nil }
        awake = on
        awakeUntil = nil
        if on {
            wakeToken = ProcessInfo.processInfo.beginActivity(options:[.idleSystemSleepDisabled,.idleDisplaySleepDisabled], reason:"User enabled Keep Awake in Foxlet")
            if let minutes { awakeUntil = Date().addingTimeInterval(Double(minutes)*60) }
        }
        host?.relayout()
    }
    func addNote(_ text: String = "") {
        let n = Note(text)
        data.notes.insert(n,at:0)
        data.selectedNote = n.id
        keyboardFocus = UUID()
    }
    func addFiles(_ urls: [URL], show: Bool = true) {
        let local = urls.filter(\.isFileURL)
        guard !local.isEmpty else { return }
        data.addFiles(local)
        if show { navigate(.shelf) }
        notify(local.count == 1 ? "Added to shelf" : "\(local.count) files added", "tray.and.arrow.down.fill")
    }
    func chooseFiles(_ types: [UTType] = [], directories: Bool = true, multiple: Bool = true, then: (([URL])->Void)? = nil) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = directories
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = multiple
        if !types.isEmpty { panel.allowedContentTypes = types }
        panel.prompt = "Add"
        dialogOpen = true
        NSApp.activate()
        panel.level = .init(rawValue: NSWindow.Level.statusBar.rawValue + 4)
        panel.begin { [weak self] result in
            guard let self else { return }
            self.dialogOpen = false
            self.host?.show()
            guard result == .OK else { return }
            if let then { then(panel.urls) } else { self.addFiles(panel.urls) }
        }
    }
    func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]); if !pinned { collapse() } }
    func open(_ url: URL) {
        guard NSWorkspace.shared.open(url) else { notify("Couldn’t open this item","exclamationmark.triangle",error:true); return }
        if !pinned { collapse() }
    }
}
