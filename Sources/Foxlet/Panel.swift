import AppKit
import SwiftUI
import Carbon.HIToolbox
import FoxletCore

final class FoxPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    // AppKit would otherwise move a borderless panel below the menu bar.
    // PanelController computes the top edge and camera inset for the chosen display.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override func cancelOperation(_ sender: Any?) { goBack?() }
    var goBack: (()->Void)?
    @discardableResult override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let changed = super.makeFirstResponder(responder)
        // Preserve literal input for code, QR payloads, notes and file names.
        if let text = firstResponder as? NSTextView {
            text.isAutomaticQuoteSubstitutionEnabled = false
            text.isAutomaticDashSubstitutionEnabled = false
            text.isAutomaticTextReplacementEnabled = false
            text.isAutomaticSpellingCorrectionEnabled = false
            text.isAutomaticLinkDetectionEnabled = false
        }
        return changed
    }
}

@MainActor
final class PanelController: NSObject {
    let app: Workspace
    let panel: FoxPanel
    let geometry = GeometryState()
    let content: NSHostingView<AnyView>
    var hiding:Task<Void,Never>?
    private var monitors: [Any] = []
    private var displayToken:NSObjectProtocol?
    private var keyToken:NSObjectProtocol?
    var showingModal: Bool { app.dialogOpen || NSApp.modalWindow != nil || panel.attachedSheet != nil }
    var display:NSScreen? {
        NSScreen.screens.first(where: { $0.number == app.prefs.displayID }) ?? NSScreen.screens.first ?? NSScreen.main
    }
    init(app:Workspace) {
        self.app = app
        panel = FoxPanel(contentRect:.init(x:0,y:0,width:150,height:30),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        content = NSHostingView(rootView:AnyView(PanelView().environment(app).environment(geometry)))
        super.init()
        app.host = self
        panel.title = "Foxlet"
        panel.identifier = NSUserInterfaceItemIdentifier("FoxletPanel")
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.appearance = NSAppearance(named:.darkAqua)
        panel.hasShadow = true
        panel.level = NSWindow.Level(rawValue:NSWindow.Level.statusBar.rawValue+1)
        panel.collectionBehavior = [.canJoinAllSpaces,.stationary,.fullScreenAuxiliary,.ignoresCycle]
        panel.animationBehavior = .none
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isMovable = false
        panel.isFloatingPanel = true
        panel.acceptsMouseMovedEvents = true
        panel.isExcludedFromWindowsMenu = true
        panel.goBack = { [weak app] in app?.back() }
        content.sizingOptions = []
        content.safeAreaRegions = []
        panel.contentView = content
        relayout()
        if let m = NSEvent.addLocalMonitorForEvents(matching:.keyDown,handler:{ [weak self] e in
            let used = MainActor.assumeIsolated { self?.key(e) == true }
            return used ? nil : e
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.otherMouseDown],handler:{ [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.app.expanded, !self.app.pinned, !self.showingModal, !self.app.isolated else { return }
                self.hide()
            }
        }) { monitors.append(m) }
        displayToken = NotificationCenter.default.addObserver(forName:NSApplication.didChangeScreenParametersNotification,object:nil,queue:.main) { [weak self] _ in
            MainActor.assumeIsolated { self?.relayout() }
        }
        keyToken = NotificationCenter.default.addObserver(forName:NSWindow.didResignKeyNotification,object:panel,queue:.main) { [weak app] _ in
            MainActor.assumeIsolated { app?.editShortcut(nil) }
        }
    }
    func dispose() {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        if let displayToken { NotificationCenter.default.removeObserver(displayToken) }
        if let keyToken { NotificationCenter.default.removeObserver(keyToken) }
        monitors = []; hiding?.cancel(); panel.orderOut(nil)
    }
    func relayout() {
        guard let screen = display else { return }
        let screenFrame = screen.frame
        var m = PanelMetrics()
        if screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            m.notch = max(0,right.minX-left.maxX)+4
            m.top = screen.safeAreaInsets.top
        }
        m.statusHeight = max(m.top, min(29, max(24,screenFrame.maxY-screen.visibleFrame.maxY-2)))
        m.compactHeight = m.statusHeight
        let recording = app.sound.memoStart != nil || app.capture.recordStart != nil
        let timing = app.data.timer.isRunning || app.data.timer.isPaused
        var compact: CGFloat = m.notch == 0 ? 110 : 92
        if timing || recording {
            let long = recording || app.seconds >= 3600
            compact = m.notch > 0 ? (long ? 166 : 124) : (long ? 125 : 110)
        }
        if let n = app.alert, !recording {
            if m.notch == 0 { compact = min(360,max(125,CGFloat(n.text.count)*7+55)) }
            else { m.compactHeight += 24 }
        }
        m.centerWidth = compact + m.notch
        (m.left,m.right) = app.compactBadges
        m.bodyHeight = app.pageHeight
        m.layout = app.prefs.layout
        m.width = min(760,screenFrame.width)
        if geometry.metrics != m { geometry.metrics = m }
        let large = geometry.isLarge
        let frame = m.frame(in:screenFrame,expanded:large)
        if panel.frame != frame {
            panel.setFrame(frame,display:true,animate:false)
            panel.invalidateShadow()
        }
        if app.concealed || (!large && !app.prefs.showPill && app.alert == nil && app.capture.recordStart == nil && app.sound.memoStart == nil) {
            panel.orderOut(nil)
        } else if !panel.isVisible { panel.orderFrontRegardless() }
    }
    func show() {
        guard !app.concealed else { return }
        hiding?.cancel()
        let animate = app.animate && !app.expanded
        geometry.isLarge = true
        relayout()
        if animate { content.layoutSubtreeIfNeeded() }
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        if animate {
            withAnimation(.spring(duration:0.28,bounce:0.10)) { app.expanded = true }
        } else { app.expanded = true }
        DispatchQueue.main.async { [weak self] in self?.panel.invalidateShadow() }
    }
    func hide(immediate:Bool = false) {
        guard app.expanded || geometry.isLarge else { relayout(); return }
        hiding?.cancel()
        app.leaveTransientTools()
        app.infoCard = false
        panel.makeFirstResponder(nil)
        panel.resignKey()
        if immediate || !app.animate {
            app.expanded = false; geometry.isLarge = false; relayout()
        } else {
            withAnimation(.easeIn(duration:0.14)) { app.expanded = false }
            hiding = Task { @MainActor [weak self] in
                try? await Task.sleep(for:.milliseconds(150))
                guard let self, !Task.isCancelled, !self.app.expanded else { return }
                self.geometry.isLarge = false
                self.relayout()
            }
        }
    }
    func toggle() {
        if app.expanded { hide() }
        else if app.sound.memoStart != nil { app.openTool(.memo) }
        else if app.capture.recordStart != nil { app.openTool(.record) }
        else if !app.agents.pending.isEmpty { app.navigate(.agents) }
        else if app.agents.nextUnread != nil { app.agents.openChatBadge() }
        else if app.agents.waitingCount > 0 || (app.page == .agents && app.agents.showingChat) { app.navigate(.agents) }
        else { app.navigate(app.prefs.activeTab) }
    }
    func key(_ event:NSEvent) -> Bool {
        guard !showingModal, !app.concealed else { return false }
        let flags = event.modifierFlags.intersection([.command,.option,.control,.shift])
        // A key event routed directly to the app can bypass the system hot-key handler.
        if app.shortcutRecording == nil, let chord = ShortcutChord(keyCode:Int(event.keyCode),modifiers:flags),
           app.dispatchBoundKey?(chord,event.isARepeat) == true { return true }
        guard app.expanded, panel.isKeyWindow, event.window == nil || event.window == panel else { return false }
        if app.shortcutRecording != nil {
            if !event.isARepeat { app.readShortcut(Int(event.keyCode),flags) }
            return true
        }
        if flags == .command {
            let code = ShortcutChord.command(event.charactersIgnoringModifiers,code:Int(event.keyCode))
            switch code {
            case "k": app.navigate(.tools)
            case "j": app.agents.quickChat()
            case ",": app.navigate(.settings)
            case "w": hide()
            case "q": NSApp.terminate(nil)
            case "n":
                if app.page == .notes { app.addNote() }
                else { app.navigate(.notes); app.addNote() }
            case "f":
                if app.page == .clipboard || app.page == .tools { app.keyboardFocus = UUID() } else { return false }
            default:
                if let n = Int(code), (0...9).contains(n) { app.navigate(app.tabs[n == 0 ? 9 : n-1]) }
                else { return false }
            }
            return true
        }
        if flags.isEmpty, !app.infoCard, app.tool == nil {
            if app.page == .tools {
                switch Int(event.keyCode) {
                case kVK_UpArrow: app.selectTool(-5); return true
                case kVK_DownArrow: app.selectTool(5); return true
                case kVK_RightArrow where app.toolQuery.isEmpty: app.selectTool(1); return true
                case kVK_LeftArrow where app.toolQuery.isEmpty: app.selectTool(-1); return true
                case kVK_Return: app.activateTool(); return true
                default: break
                }
            }
            if app.page == .clipboard {
                switch Int(event.keyCode) {
                case kVK_UpArrow: app.moveClip(-1); return true
                case kVK_DownArrow: app.moveClip(1); return true
                case kVK_Return: app.recallSelected(); return true
                default: break
                }
            }
        }
        if flags.isEmpty && event.keyCode == kVK_Escape {
            if app.page == .tools && app.tool == nil && !app.toolQuery.isEmpty { app.toolQuery = "" }
            else if app.page == .clipboard && !app.clipQuery.isEmpty { app.clipQuery = "" }
            else { app.back() }
            return true
        }
        if flags.isEmpty && event.keyCode == kVK_Space && !app.infoCard && (app.page == .home || app.tool == .timer) && !(panel.firstResponder is NSTextView) {
            app.toggleTimer(); return true
        }
        return false
    }
}
extension NSScreen {
    var number:Int { (deviceDescription[.init("NSScreenNumber")] as? NSNumber)?.intValue ?? 0 }
}

@MainActor
final class Hotkeys {
    private var tokens: [EventHotKeyRef] = []
    private var handler:EventHandlerRef?
    private weak var app:Workspace?
    private var registered:[String:Int] = [:]
    private var lastAction:(index:Int,time:TimeInterval)?
    static let map:[(String,Int)] = [("Space",kVK_Space),("C",kVK_ANSI_C),("V",kVK_ANSI_V),("N",kVK_ANSI_N),("F",kVK_ANSI_F),
                                      ("S",kVK_ANSI_S),("P",kVK_ANSI_P),("M",kVK_ANSI_M),("R",kVK_ANSI_R),("K",kVK_ANSI_K),("Chat",kVK_ANSI_J)]
    static let names = ["Toggle Foxlet","Find a tool","Clipboard","Notes","Shelf","Take screenshot","Pick color","Focus timer","Prompter","Toggle Keep Awake","Agent chat"]
    func register(_ app:Workspace) {
        clear()
        self.app = app
        app.shortcutFailures = []
        guard app.prefs.shortcuts && !app.isolated && app.shortcutRecording == nil else { return }
        var eventType = EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(),{ _,event,context in
            guard let context, let event else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let status = GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),nil,
                                           MemoryLayout<EventHotKeyID>.size,nil,&key)
            guard status == noErr, key.signature == 0x464F584C else { return OSStatus(eventNotHandledErr) }
            let target = Unmanaged<Hotkeys>.fromOpaque(context).takeUnretainedValue()
            let i = Int(key.id)
            MainActor.assumeIsolated { target.activate(i) }
            return noErr
        },1,&eventType,Unmanaged.passUnretained(self).toOpaque(),&handler)
        guard status == noErr else { app.shortcutFailures = Self.map.map(\.0); return }
        for (i,key) in Self.map.enumerated() {
            let label = app.prefs.binding(key.0)
            if label.isEmpty { continue }
            guard let chord = ShortcutChord(label) else { app.shortcutFailures.append(key.0); continue }
            var token:EventHotKeyRef?
            let id = EventHotKeyID(signature:0x464F584C,id:UInt32(i))
            let result = RegisterEventHotKey(chord.code, chord.mask, id, GetApplicationEventTarget(), 0, &token)
            if result == noErr, let token {
                tokens.append(token); registered[chord.label] = i
            } else { app.shortcutFailures.append(key.0) }
        }
    }
    func handleLocal(_ chord:ShortcutChord,repeating:Bool) -> Bool {
        guard let index = registered[chord.label] else { return false }
        if !repeating { activate(index) }
        return true
    }
    func activate(_ index:Int) {
        guard let app, !app.dialogOpen, !app.concealed else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if let lastAction, lastAction.index == index, now-lastAction.time < 0.12 { return }
        lastAction = (index,now)
        switch index {
        case 0: app.host?.toggle()
        case 1: app.navigate(.tools)
        case 2: app.navigate(.clipboard)
        case 3: app.navigate(.notes)
        case 4: app.navigate(.shelf)
        case 5: app.openTool(.screenshot,immediate:true)
        case 6: app.openTool(.picker,immediate:true)
        case 7: app.openTool(.timer)
        case 8: app.navigate(.prompter)
        case 9: app.openTool(.awake,immediate:true)
        case 10: app.agents.quickChat()
        default: break
        }
    }
    func clear() {
        for token in tokens { UnregisterEventHotKey(token) }
        tokens = []; registered = [:]; lastAction = nil
        if let handler { RemoveEventHandler(handler); self.handler = nil }
    }
}
