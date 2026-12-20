import SwiftUI
import AppKit
import FoxletCore

struct CurrentPage:View {
    @Environment(Workspace.self) var app
    var body:some View {
        if let tool = app.tool { ToolDetail(tool:tool) }
        else {
            switch app.page {
            case .home: HomeView()
            case .tools: ToolsView()
            case .clipboard: ClipboardView()
            case .notes: NotesView()
            case .tasks: TasksView()
            case .cards: CardsView()
            case .prompter: ScriptView()
            case .shelf: FilesPage(captures:false)
            case .captures: FilesPage(captures:true)
            case .agents: AgentsView()
            case .settings: SettingsView()
            }
        }
    }
}

struct ToolDetail:View {
    var tool:Tool
    var body:some View {
        switch tool {
        case .screenshot,.record,.picker,.measure,.mirror: CaptureView(tool:tool)
        case .timer: TimerView()
        case .awake: AwakeView()
        case .event: EventsView()
        case .palette: PaletteView()
        case .qr: QRView()
        case .reference,.image,.pdf,.video: MediaToolView(tool:tool)
        case .transform: TextTool()
        case .generate: GenerateView()
        case .translate: TranslateView()
        case .define: DefinitionView()
        case .memo,.tuner,.metronome: AudioView(tool:tool)
        case .transpose: ChordView()
        case .player: PlayerView()
        case .speed,.stats,.battery: StatsView(tool:tool)
        case .prompter: ScriptView()
        case .shelf: FilesPage(captures:false)
        case .clipboard: ClipboardView()
        case .notes: NotesView()
        }
    }
}

extension Workspace {
    var matchingTools:[Tool] {
        let q = toolQuery.trimmed.lowercased()
        let order = prefs.quick + Tool.allCases.filter { !prefs.quick.contains($0) }
        let matches = order.filter { t in
            guard toolGroup == nil || t.group == toolGroup else { return false }
            let search = "\(t.rawValue) \(t.short) \(t.group.rawValue) \(t.keywords)".lowercased()
            return q.split(whereSeparator:\.isWhitespace).allSatisfy { search.contains($0) }
        }
        if q.isEmpty { return matches }
        return matches.sorted { a,b in
            a.rawValue.lowercased().hasPrefix(q) && !b.rawValue.lowercased().hasPrefix(q)
        }
    }
    func selectTool(_ delta:Int) {
        let count = matchingTools.count
        if count > 0 { toolIndex = max(0,min(count-1,toolIndex+delta)) }
    }
    func activateTool() {
        let items = matchingTools
        if items.indices.contains(toolIndex) { openTool(items[toolIndex]) }
    }
}

struct ToolsView:View {
    @Environment(Workspace.self) var app
    var body:some View {
        @Bindable var model = app
        let matches = app.matchingTools
        VStack(spacing:11) {
            HStack(spacing:10) {
                SearchBox(prompt:"Search 30 tools by name or action",query:$model.toolQuery,focus:app.keyboardFocus) { app.activateTool() }
                HStack(spacing:5) {
                    Keycap("↑↓"); Text("Choose"); Keycap("↩"); Text("Open")
                }.font(.ui(11)).foregroundStyle(Color.subtle)
            }
            HStack(spacing:12) {
                VStack(spacing:4) {
                    category(nil)
                    ForEach(Grouping.allCases,id:\.self) { group in category(group) }
                    Spacer(minLength:0)
                }.frame(width:121)
                if matches.isEmpty {
                    Surface { PromptView("magnifyingglass","No matching tools","Try another term or choose All tools.",button:"Reset search") {
                        app.toolQuery = ""; app.toolGroup = nil
                    } }
                } else {
                    ScrollViewReader { reader in
                        ScrollView {
                            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:7),count:5),spacing:7) {
                                ForEach(Array(matches.enumerated()),id:\.element) { index,t in
                                    ToolTile(tool:t,selected:index == app.toolIndex) { app.openTool(t) }
                                        .frame(height:82).id(t)
                                        .contextMenu {
                                            Button("Open \(t.rawValue)") { app.openTool(t) }
                                            Menu("Add to quick tools") {
                                                ForEach(0..<4,id:\.self) { i in Button("Replace \(app.prefs.quick[i].rawValue)") { app.assign(t,at:i) } }
                                            }
                                        }
                                }
                            }.padding(.trailing,2)
                        }.onChange(of:app.toolIndex) { _,i in
                            if matches.indices.contains(i) { reader.scrollTo(matches[i]) }
                        }.onChange(of:matches) { _,v in
                            app.toolIndex = 0
                            if let first = v.first { reader.scrollTo(first,anchor:.top) }
                        }
                    }
                }
            }
        }
    }
    func category(_ group:Grouping?) -> some View {
        let chosen = app.toolGroup == group
        return Button {
            app.toolGroup = group; app.toolIndex = 0
        } label: {
            HStack {
                if let group { Circle().fill(group.color).frame(width:6,height:6) }
                Text(group?.rawValue ?? "All tools").font(.ui(12.5,.semibold))
                Spacer()
                Text("\(Tool.allCases.filter { group == nil || group == $0.group }.count)").font(.rounded(11,.medium)).foregroundStyle(Color.faint)
            }.foregroundStyle(chosen ? Color.white : .subtle)
                .padding(.horizontal,10).frame(height:32).rowWash(chosen,.white,radius:9)
        }.buttonStyle(HoverButton()).accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

extension Workspace {
    func assign(_ t:Tool,at index:Int) {
        if let i = prefs.quick.firstIndex(of:t) { prefs.quick.swapAt(i,index) }
        else { prefs.quick[index] = t }
    }
}
