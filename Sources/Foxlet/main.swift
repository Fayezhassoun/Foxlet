import AppKit
import SwiftUI
import FoxletCore

@MainActor
final class AppDelegate:NSObject,NSApplicationDelegate,NSMenuDelegate {
    private var workspace:Workspace!
    private var host:PanelController!
    private var status:NSStatusItem!
    private let keys = Hotkeys()
    private var isolated = false
    private var isDuplicate = false
    private var isolatedRoot:URL?

    func applicationDidFinishLaunching(_ notification:Notification) {
        let args = CommandLine.arguments
        #if DEBUG
        isolated = args.contains("--isolated")
        #endif
        if let identifier = Bundle.main.bundleIdentifier,
           let other = NSRunningApplication.runningApplications(withBundleIdentifier:identifier)
            .first(where:{ $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && !$0.isTerminated }),
           !isolated {
            isDuplicate = true
            other.activate(options:[])
            NSApp.terminate(nil)
            return
        }
        let d:UserDefaults
        if isolated {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("FoxletQA-\(UUID().uuidString.prefix(12))",isDirectory:true)
            isolatedRoot = folder
            d = UserDefaults(suiteName:"local.fox.Foxlet.isolated")!
            d.removePersistentDomain(forName:"local.fox.Foxlet.isolated")
            workspace = Workspace(paths:StorePaths(base:folder),defaults:d,isolated:true)
        } else { d = .standard; workspace = Workspace() }
        installMainMenu()
        status = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        if let b = status.button {
            let renderer = ImageRenderer(content:FoxMark(mono:true).frame(width:19,height:19))
            renderer.scale = 3
            if let image = renderer.nsImage {
                image.isTemplate = true
                b.image = image
            } else { b.title = "F" }
            b.toolTip = "Foxlet"
            b.target = self; b.action = #selector(clickStatus)
            b.sendAction(on:[.leftMouseUp,.rightMouseUp])
        }
        host = PanelController(app:workspace)
        workspace.registerShortcuts = { [weak self] in
            if let self { self.keys.register(self.workspace) }
        }
        workspace.dispatchBoundKey = { [weak self] chord,repeating in
            self?.keys.handleLocal(chord,repeating:repeating) ?? false
        }
        keys.register(workspace)
        workspace.start()
        if isolated || !ProcessInfo.processInfo.arguments.contains("--background") {
            workspace.navigate(workspace.prefs.activeTab)
        }
        #if DEBUG
        if isolated && args.contains("--checks") {
            Task { @MainActor in
                do { try await IntegrationChecks.run(workspace,host:host) }
                catch { print("FAIL  " + error.localizedDescription) }
                NSApp.terminate(nil)
            }
        }
        if isolated, let index = args.firstIndex(of:"--render"), args.indices.contains(index+1) {
            let dir = URL(fileURLWithPath:args[index+1],isDirectory:true)
            Task { @MainActor in
                do { try await QA.render(app:workspace,host:host,to:dir) }
                catch { FileHandle.standardError.write(Data("QA failed \(error)\n".utf8)) }
                NSApp.terminate(nil)
            }
        }
        #endif
    }

    private func installMainMenu() {
        let main = NSMenu()
        let root = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle:"Quit Foxlet",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        main.addItem(root); main.setSubmenu(appMenu,for:root)
        let edit = NSMenuItem(), editMenu = NSMenu(title:"Edit")
        let commands:[(String,String,String)] = [("Undo","undo:","z"),("Redo","redo:","Z"),("Cut","cut:","x"),("Copy","copy:","c"),
                                                ("Paste","paste:","v"),("Select All","selectAll:","a")]
        for (title,action,key) in commands { editMenu.addItem(withTitle:title,action:NSSelectorFromString(action),keyEquivalent:key) }
        main.addItem(edit); main.setSubmenu(editMenu,for:edit)
        let windows = NSMenuItem(), windowMenu = NSMenu(title:"Window")
        windowMenu.addItem(withTitle:"Close",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        main.addItem(windows); main.setSubmenu(windowMenu,for:windows)
        NSApp.mainMenu = main
    }
    @objc func clickStatus() {
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            let menu = NSMenu()
            menu.delegate = self
            let hub = workspace.agents
            if hub.connected && !hub.chatRoutes.isEmpty {
                let chat = menu.addItem(withTitle:"Chat with",action:nil,keyEquivalent:"")
                chat.image = NSImage(systemSymbolName:"bubble.left.and.bubble.right",accessibilityDescription:"Agent chat")
                let choices = NSMenu(title:"Chat with")
                for route in hub.chatRoutes {
                    let item = choices.addItem(withTitle:hub.title(route),action:#selector(chatAction(_:)),keyEquivalent:"")
                    item.target = self; item.representedObject = route.id
                }
                chat.submenu = choices
                menu.addItem(.separator())
            }
            for page in [Page.home,.tools,.clipboard,.notes,.shelf,.captures,.agents,.settings] {
                let item = menu.addItem(withTitle:page.rawValue,action:#selector(itemAction(_:)),keyEquivalent:"")
                item.target = self; item.representedObject = page.rawValue
                item.image = NSImage(systemSymbolName:page.symbol,accessibilityDescription:page.rawValue)
            }
            menu.addItem(.separator())
            let guide = menu.addItem(withTitle:"Foxlet Guide",action:#selector(helpAction),keyEquivalent:""); guide.target = self
            let toggle = menu.addItem(withTitle:workspace.prefs.clipEnabled ? "Pause history" : "Enable clipboard history",action:#selector(toggleClips),keyEquivalent:"")
            toggle.target = self
            if workspace.capture.recordStart != nil || workspace.sound.memoStart != nil {
                let stop = menu.addItem(withTitle:"Stop recording",action:#selector(stopRecording),keyEquivalent:""); stop.target = self
            }
            menu.addItem(.separator())
            menu.addItem(withTitle:"Quit Foxlet",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
            status.menu = menu
            status.button?.performClick(nil)
        } else { host.toggle() }
    }
    func menuDidClose(_ menu:NSMenu) { status.menu = nil }
    @objc func chatAction(_ sender:NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let route = workspace.agents.chatRoutes.first(where:{ $0.id == id }) else { return }
        workspace.agents.openChat(route)
    }
    @objc func itemAction(_ sender:NSMenuItem) {
        if let raw = sender.representedObject as? String, let p = Page(rawValue:raw) { workspace.navigate(p) }
    }
    @objc func toggleClips() { workspace.setMonitoring(!workspace.prefs.clipEnabled) }
    @objc func helpAction() { workspace.guide.show(workspace) }
    @objc func stopRecording() { workspace.sound.stopMemo(); workspace.capture.stopRecording() }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        workspace?.navigate(.home); return true
    }
    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
        if !isDuplicate, let app = workspace, app.capture.recordStart != nil || app.sound.memoStart != nil || app.busy != nil || app.capture.renderingGIF {
            if app.sound.memoStart != nil { app.sound.stopMemo() }
            if app.capture.recordStart != nil { app.capture.stopRecording() }
            app.notify("Finishing your file. Quit again when saved.","hourglass")
            return .terminateCancel
        }
        return .terminateNow
    }
    func applicationWillTerminate(_ notification:Notification) {
        guard !isDuplicate else { return }
        keys.clear()
        host?.dispose()
        workspace?.stop()
        if let isolatedRoot { try? FileManager.default.removeItem(at:isolatedRoot) }
        if isolated { UserDefaults(suiteName:"local.fox.Foxlet.isolated")?.removePersistentDomain(forName:"local.fox.Foxlet.isolated") }
    }
}

MainActor.assumeIsolated {
    let application = NSApplication.shared
    let delegate = AppDelegate()
    application.setActivationPolicy(.accessory)
    application.delegate = delegate
    withExtendedLifetime(delegate) { application.run() }
}
