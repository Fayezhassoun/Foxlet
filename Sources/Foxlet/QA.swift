#if DEBUG
import AppKit
import FoxletCore
import SwiftUI

@MainActor
enum QA {
    static func render(app:Workspace,host:PanelController,to dir:URL) async throws {
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        app.prefs.animate = false
        app.prefs.chime = false
        app.pinned = false
        func snapshot(_ name:String) async throws {
            try await Task.sleep(for:.milliseconds(220))
            host.content.layoutSubtreeIfNeeded()
            let rect = host.content.bounds
            guard let rep = host.content.bitmapImageRepForCachingDisplay(in:rect) else { throw ToolError("No bitmap.") }
            host.content.cacheDisplay(in:rect,to:rep)
            guard let data = rep.representation(using:.png,properties:[:]) else { throw ToolError("No PNG.") }
            try data.write(to:dir.appendingPathComponent(name + ".png"))
        }
        try await Task.sleep(for:.seconds(1))
        try await snapshot("Home")
        host.hide(immediate:true)
        try await snapshot("Compact")
        app.preset(1500)
        app.toggleTimer()
        app.sound.beating = true
        app.agents.receive(AgentEvent(client:"Terminal",session:"Fixture",project:"Demo",phase:.running,summary:"Exporting a film"),reply:{ _ in })
        host.relayout()
        try await snapshot("Activities")
        app.resetTimer()
        // Simulate a camera exclusion on a display without a physical notch.
        let current = host.geometry.metrics, frame = host.panel.frame
        var cutout = current
        cutout.top = 38; cutout.notch = 190; cutout.statusHeight = 38
        cutout.compactHeight = 38; cutout.centerWidth = 314
        cutout.left = .beat; cutout.right = .agents
        app.toggleTimer()
        host.geometry.metrics = cutout
        host.panel.setFrame(cutout.frame(in:host.display?.frame ?? frame,expanded:false),display:true)
        try await snapshot("Camera-Simulation")
        host.geometry.metrics = current
        host.panel.setFrame(frame,display:true)
        app.agents.disconnect()
        app.sound.beating = false
        app.resetTimer()
        app.prefs.clipEnabled = true
        for i in 1...250 {
            app.history.insert(Clip(text:"Design note \(i)", source:"Notes"))
        }
        app.addNote("Launch notes\n\n• Polish the panel animation\n• Try the shelf with two files\n• Run a 25-minute focus session")
        app.data.tasks = [Todo("Check the new icon"),Todo("Record a walkthrough"),Todo("Pack a release")]
        app.data.cards = [Card(front:"How do I open all tools?",back:"Press ⌘K in the panel.")]
        app.data.prompter = "Here is the draft for the next recording.\n\nLet’s take a quick tour of the new workspace."
        app.data.addColor("#E08E5D"); app.data.addColor("#503B69")
        let image = app.paths.output("Portfolio link",ext:"png")
        let document = app.paths.output("Print proof",ext:"pdf")
        let png = try Files.encode(Files.qr("https://example.org/portfolio"),format:.png,quality:1)
        app.history.insert(Clip(text:"Send the print proof on Friday",source:"Notes"))
        app.history.insert(Clip(text:"Portfolio QR code",source:"Preview",image:png))
        app.history.insert(Clip(text:"#FFC789",source:"Figma"))
        app.history.insert(Clip(text:"https://developer.apple.com/swift",source:"Safari"))
        app.history.insert(Clip(text:"Launch checklist",source:"Notes"))
        app.history.items[0].pinned = true
        app.setPersistence(true)
        try StorePaths.write(png,to:image)
        try StorePaths.write(Files.merge([image]),to:document)
        app.data.addFiles([image,document])
        app.data.addFiles([image],toCaptures:true)
        for p in Page.allCases {
            app.navigate(p)
            try await snapshot("Page-" + p.rawValue)
        }
        for t in Tool.allCases where t.page == nil {
            app.openTool(t)
            try await snapshot("Tool-" + t.rawValue)
        }
        for name in ["Appearance","Privacy","Shortcuts"] {
            app.selectedSettings = name; app.navigate(.settings)
            try await snapshot("Settings-" + name)
        }
        app.agents.connect()
        if app.agents.connected {
            app.agents.roster.hermes = [HermesProfile(id:"default",alias:"Scout"),HermesProfile(id:"studio-ads"),
                HermesProfile(id:"studio-finance"),HermesProfile(id:"studio-health")]
            app.agents.roster.clients = AgentProvider.allCases.map { AgentConnections.Client(provider:$0,helper:app.agents.binary) }
            app.agents.verifiedClients = Set(AgentProvider.allCases)
            app.agents.updateHermes(["default":HermesActivity(count:0),"studio-ads":HermesActivity(count:1),
                                     "studio-finance":HermesActivity(count:0),"studio-health":HermesActivity(count:1,waiting:1)])
            app.alert = nil; app.navigate(.agents)
            try await snapshot("AgentDirectory")
            try IntegrationChecks.prepareChatFixtures(app)
            app.agents.selectChat(.hermes("default"))
            try await snapshot("ChatEmpty")
            if let thread = app.agents.chat {
                thread.add(.me,"What should go in a 30-second product demo?")
                thread.add(.agent,"Show the problem first, then one action that solves it. Save the last five seconds for the result.")
                thread.add(.me,"Can you give me an opening line?")
                thread.add(.agent,"“You have six windows open. Which one has the link you just copied?”")
                thread.draft = "Try one with a little more humor."
                try await snapshot("AgentChat")
                thread.draft = ""
                thread.add(.notice,"Sign in to Hermes in its command-line client, then try again.")
                try await snapshot("ChatError")
            }
            app.agents.selectChat(.coding(.codex))
            if let thread = app.agents.chat {
                thread.add(.me,"How can I format a date in Swift?")
                thread.add(.agent,"Use **Date.formatted** and choose a style.\n\n```swift\nlet today = Date.now\nprint(today.formatted(date: .abbreviated, time: .omitted))\n```\nThe output follows the user’s locale.")
                try await snapshot("ChatCode")
            }
            app.agents.closeChat()
            app.agents.receive(AgentEvent(client:"Terminal",session:"Example",project:"Preview",phase:.question,summary:"Choose a format",details:"Which format should I use for the export?"),reply:{ _ in })
            app.alert = nil; app.navigate(.agents)
            try await snapshot("Question")
            app.agents.disconnect(disable:true)
        }
        app.navigate(.home); app.infoCard = true; try await snapshot("Guide")
        app.guide.show(app)
        try await Task.sleep(for:.milliseconds(220))
        if let view = NSApp.windows.first(where:{ $0.title == "Foxlet Guide" })?.contentView,
           let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds) {
            view.cacheDisplay(in:view.bounds,to:rep)
            try rep.representation(using:.png,properties:[:])?.write(to:dir.appendingPathComponent("Manual.png"))
        }
        app.guide.close()
    }
}
#endif
