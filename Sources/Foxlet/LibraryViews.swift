import SwiftUI
import AppKit
import FoxletCore
import UniformTypeIdentifiers

struct ClipboardView:View {
    @Environment(Workspace.self) var app
    @State private var confirm = false
    var body: some View {
        @Bindable var model = app
        let clips = app.visibleClips
        let count = app.clipArchive == nil ? clips.count : app.savedCount
        VStack(spacing:9) {
            HStack(spacing:8) {
                SearchBox(prompt:"Search text, files or apps",query:$model.clipQuery,focus:app.keyboardFocus) { app.recallSelected() }
                ChipMenu(title:app.activeClipType?.rawValue ?? "All types",icon:"line.3.horizontal.decrease") {
                    Button("All types") { app.activeClipType = nil }
                    ForEach(ClipType.allCases,id:\.self) { type in
                        Button(type.rawValue,systemImage:type.symbol) { app.activeClipType = type }
                    }
                }
                IconButton(app.clipPins ? "pin.fill" : "pin","Only pinned copies",color:app.clipPins ? app.accent : .subtle,
                           size:30,fill:.white.opacity(0.06)) { app.clipPins.toggle() }
                ActionButton(app.prefs.clipEnabled ? "Pause" : "Enable",app.prefs.clipEnabled ? "pause.fill" : "play.fill",
                             tint:app.prefs.clipEnabled ? nil : app.accent) { app.setMonitoring(!app.prefs.clipEnabled) }
                IconButton("trash","Clear unpinned history",size:28) { confirm = true }
                    .disabled(!app.canClearClips)
            }
            if confirm {
                Surface {
                    PromptView("trash","Clear all unpinned copies?","This includes copies outside the current search. Pins and the system clipboard stay intact.",tint:.rose)
                        .frame(height:172)
                        .frame(maxWidth:.infinity)
                        .overlay(alignment:.bottom) {
                            HStack {
                                ActionButton("Cancel") { confirm = false }
                                ActionButton("Clear copies",tint:.rose) { app.clearRecent(); confirm = false }
                            }.offset(y:32)
                        }
                }
            } else if app.recentClips.isEmpty {
                Surface(10,tint:.sky) {
                    if app.prefs.clipEnabled {
                        PromptView("doc.on.clipboard","Ready for your next copy","Copy text, links, colors, images or files. Select an item here to copy it again.",tint:.sky)
                    } else {
                        PromptView("lock.shield","Keep a local clipboard history","Capture new copies. Foxlet skips concealed items and common password managers. Set how copies are saved in Privacy.",tint:app.accent,button:"Enable history") {
                            app.setMonitoring(true)
                        }
                    }
                }
            } else if clips.isEmpty && app.clipSearching {
                Surface {
                    ProgressView("Searching saved copies…")
                        .controlSize(.small).frame(maxWidth:.infinity,maxHeight:.infinity)
                }
            } else if clips.isEmpty {
                Surface { PromptView("magnifyingglass","No matching copies","Try a different search or remove the filters.",button:"Reset filters") {
                    app.clipQuery = ""; app.activeClipType = nil; app.clipPins = false
                } }
            } else {
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(spacing:3) {
                            ForEach(clips) { clip in
                                CopyRow(clip:clip,selected:(app.selectedClip ?? clips.first?.id) == clip.id).id(clip.id)
                            }
                            if clips.count < count {
                                ActionButton("Show earlier copies", "chevron.down", small:true) {
                                    app.loadEarlierClips()
                                }.disabled(app.clipSearching).padding(.vertical,6)
                            }
                        }
                    }.onChange(of:app.selectedClip) { _,id in if let id { reader.scrollTo(id) } }
                }
                HStack(spacing:6) {
                    Circle().fill(app.prefs.clipEnabled ? Color.minty : .faint).frame(width:5,height:5)
                    Text(app.prefs.clipEnabled ? "\(count) \(count == 1 ? "copy" : "copies")" : "Paused")
                    Text("·  " + app.clipStorageLabel)
                    Spacer()
                    Text("↑↓ Choose     ↩ Copy     ⌘V Paste in your app")
                }.font(.ui(11)).foregroundStyle(Color.subtle).padding(.horizontal,7)
            }
        }
    }
}

struct CopyRow:View {
    @Environment(Workspace.self) var app
    var clip:Clip
    var selected:Bool
    @State private var hover = false
    var body:some View {
        HStack(spacing:3) {
            Button { app.recall(clip) } label: {
                HStack(spacing:11) {
                    ClipBadge(clip:clip,size:31)
                    VStack(alignment:.leading,spacing:3) {
                        Text(clip.displayText).font(clip.type == .color ? .code(13,.medium) : .ui(13)).lineLimit(1)
                        HStack(spacing:5) {
                            Text(clip.source).lineLimit(1)
                            Text("·")
                            Text(age(clip.added,now:app.time))
                        }.font(.ui(10.5)).foregroundStyle(Color.subtle)
                    }
                    Spacer(minLength:0)
                }.padding(.leading,9).frame(height:48).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .onDrag {
                    guard let original = app.originalClip(clip) else { return NSItemProvider() }
                    if let image = original.image, let decoded = NSImage(data:image) { return NSItemProvider(object:decoded) }
                    if let file = original.urls.first { return NSItemProvider(object:file as NSURL) }
                    return NSItemProvider(object:original.text as NSString)
                }
            if selected || hover || clip.pinned {
                IconButton(clip.pinned ? "pin.fill" : "pin",clip.pinned ? "Unpin" : "Pin",color:clip.pinned ? app.accent : .subtle,size:25) { app.togglePin(clip) }
            }
            if hover || selected {
                Menu {
                    Button("Copy") { app.recall(clip) }
                    if clip.type == .files || clip.type == .image {
                        Button("Add to shelf") { app.clipToShelf(clip) }
                        if clip.type == .image {
                            Button("Read text from image") {
                                if let bytes = app.originalClip(clip)?.image { app.media.ocr(bytes) }
                            }
                        }
                    } else {
                        Button("Save as note") { withText { app.addNote($0); app.navigate(.notes) } }
                        Button("Transform text") { withText { app.openTool(.transform,input:$0) } }
                        Button("Create QR code") { withText { app.openTool(.qr,input:$0) } }
                        if clip.type == .color { Button("Add to palette") { withText { app.data.addColor($0); app.openTool(.palette) } } }
                        if clip.type == .link {
                            Button("Open link") { withText { if let url = URL(string:$0.trimmed) { app.open(url) } } }
                        }
                    }
                    Divider()
                    Button("Remove from history",role:.destructive) { app.removeClip(clip.id) }
                } label: {
                    Image(systemName:"ellipsis").frame(width:25,height:25).foregroundStyle(Color.subtle)
                }.menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain).fixedSize().accessibilityLabel("Copy actions")
            }
        }.padding(.trailing,8).frame(height:48).rowWash(selected || hover,selected ? app.accent : .white)
            .onHover { hover = $0 }
    }
    private func withText(_ use: (String) -> Void) {
        if let text = app.originalClip(clip)?.text { use(text) }
    }
}

extension Workspace {
    func recallSelected() {
        let list = visibleClips
        if clipSearching && list.isEmpty { recallAfterSearch = true; return }
        if let item = list.first(where: { $0.id == selectedClip }) ?? list.first { recall(item) }
    }
    func moveClip(_ delta:Int) {
        let list = visibleClips
        guard !list.isEmpty else { return }
        let current = list.firstIndex(where:{ $0.id == selectedClip }) ?? 0
        if current + delta >= list.count && list.count < savedCount {
            loadEarlierClips(selectNext:true)
            return
        }
        selectedClip = list[(current+delta+list.count)%list.count].id
    }
}

struct NotesView:View {
    @Environment(Workspace.self) var app
    @State private var query = ""
    @State private var removing:UUID?
    var notes:[Note] {
        app.data.notes.filter { query.isEmpty || $0.text.localizedCaseInsensitiveContains(query) }
            .sorted { a,b in a.pinned != b.pinned ? a.pinned : a.modified > b.modified }
    }
    var body:some View {
        HStack(spacing:10) {
            VStack(spacing:9) {
                HStack(spacing:6) {
                    SearchBox(prompt:"Find a note",query:$query)
                    IconButton("plus","New note  ⌘N",color:.ink,size:30,fill:app.accent) { query = ""; app.addNote() }
                }
                ScrollView {
                    LazyVStack(spacing:4) {
                        ForEach(notes) { n in
                            Button { app.activeNote = n.id; app.keyboardFocus = UUID() } label: {
                                VStack(alignment:.leading,spacing:5) {
                                    HStack(spacing:4) {
                                        if n.pinned { Image(systemName:"pin.fill").font(.ui(10)).foregroundStyle(app.accent) }
                                        Text(n.title).font(.ui(13,.semibold)).lineLimit(1)
                                    }
                                    Text("\(n.modified.formatted(date:.abbreviated,time:.omitted))   ·   \(n.words) \(n.words == 1 ? "word" : "words")")
                                        .font(.ui(11)).foregroundStyle(Color.subtle).lineLimit(1)
                                }.padding(.horizontal,10).frame(maxWidth:.infinity,minHeight:52,alignment:.leading)
                                    .rowWash(app.activeNote == n.id,app.accent)
                            }.buttonStyle(HoverButton())
                        }
                    }
                    if notes.isEmpty && !query.isEmpty { Text("No matching notes").foregroundStyle(Color.subtle).padding() }
                }
            }.frame(width:213)
            if let id = app.activeNote, let index = app.data.notes.firstIndex(where:{ $0.id == id }) {
                let note = app.data.notes[index]
                Surface(13) {
                    VStack(alignment:.leading,spacing:8) {
                        HStack(spacing:5) {
                            if removing == id {
                                Text("Delete this note?").font(.ui(12,.semibold))
                                Spacer()
                                ActionButton("Cancel",small:true) { removing = nil }
                                ActionButton("Delete",tint:.rose,small:true) {
                                    app.data.notes.removeAll { $0.id == id }
                                    app.activeNote = notes.first?.id; removing = nil
                                }
                            } else {
                                Text(app.storageError != nil ? "Save unavailable" : app.saved ? "Saved on this Mac" : "Saving…")
                                    .font(.ui(11.5)).foregroundStyle(Color.subtle)
                                Spacer()
                                IconButton(note.pinned ? "pin.fill" : "pin","Pin note",color:note.pinned ? app.accent : .subtle,size:25) {
                                    app.data.notes[index].pinned.toggle()
                                }
                                IconButton("doc.on.doc","Copy note",size:25) { app.copy(note.text) }.disabled(note.text.isEmpty)
                                IconButton("text.rectangle","Open a copy in Prompter",size:25) {
                                    if app.data.prompter != note.text && !app.data.prompter.trimmed.isEmpty {
                                        let existing = Note(app.data.prompter)
                                        app.data.notes.append(existing)
                                        app.notify("Previous script saved in Notes","note.text")
                                    }
                                    app.data.prompter = note.text
                                    app.navigate(.prompter)
                                }.disabled(note.text.isEmpty)
                                IconButton("square.and.arrow.up","Export text file",size:25) {
                                    let url = app.paths.output(note.title,ext:"txt")
                                    do { try StorePaths.write(Data(note.text.utf8),to:url); app.addFiles([url]) } catch { app.fail(error) }
                                }
                                IconButton("trash","Delete note",size:25) { removing = id }
                            }
                        }.frame(height:26)
                        Divider()
                        WritingPad(text:Binding(get:{ app.data.notes.first(where:{ $0.id == id })?.text ?? "" },set:{ value in
                            guard let i = app.data.notes.firstIndex(where:{ $0.id == id }) else { return }
                            app.data.notes[i].text = value; app.data.notes[i].modified = Date()
                        }),prompt:"Start writing…",size:15,autoFocus:app.keyboardFocus).id(id)
                        Text("\(note.words) \(note.words == 1 ? "word" : "words")  ·  \(note.text.count) \(note.text.count == 1 ? "character" : "characters")").font(.ui(11)).foregroundStyle(Color.faint)
                    }
                }
            } else {
                Surface(12,tint:.honey) {
                    PromptView("square.and.pencil","A note within reach","The first line becomes the title. Your notes save automatically on this Mac.",tint:app.accent,button:"New note") {
                        query = ""; app.addNote()
                    }
                }
            }
        }
    }
}

struct TasksView:View {
    @Environment(Workspace.self) var app
    @State private var entry = ""
    @State private var view = "All"
    @State private var editing:UUID?
    @State private var edit = ""
    @State private var removed:[Todo] = []
    @FocusState private var focus:Bool
    var tasks:[Todo] {
        app.data.tasks.filter { item in
            view == "All" || (view == "Open" && !item.done) || (view == "Done" && item.done) || (view == "Starred" && item.starred)
        }.sorted { a,b in a.done != b.done ? !a.done : (a.starred && !b.starred) }
    }
    func add() {
        guard !entry.trimmed.isEmpty else { return }
        app.data.tasks.insert(Todo(entry.trimmed),at:0)
        entry = ""; view = "All"; focus = true
    }
    var body:some View {
        let done = app.data.tasks.filter(\.done).count
        VStack(spacing:10) {
            HStack {
                InlineField(hint:"Add a task and press Return",text:$entry,onSubmit:add).focused($focus)
                ActionButton("Add","plus",tint:app.accent,action:add).disabled(entry.trimmed.isEmpty)
            }
            HStack(spacing:5) {
                ForEach(["All","Open","Starred","Done"],id:\.self) { name in
                    FilterChip(name,selected:view == name,tint:app.accent) { view = name }
                }
                Spacer()
                if !removed.isEmpty {
                    ActionButton("Undo removal","arrow.uturn.backward",small:true) { app.data.tasks.append(contentsOf:removed); removed = [] }
                }
                if done > 0 {
                    ActionButton("Clear done",small:true) {
                        removed = app.data.tasks.filter(\.done)
                        app.data.tasks.removeAll(where:\.done)
                    }
                }
                Text("\(done) / \(app.data.tasks.count)").font(.rounded(12,.semibold)).foregroundStyle(Color.subtle)
            }
            if tasks.isEmpty {
                Surface(5) {
                    PromptView("checklist",app.data.tasks.isEmpty ? "What’s next?" : "Nothing here",
                               app.data.tasks.isEmpty ? "Add a task above. Star items to bring them to the top." : "Choose another filter to see your tasks.",tint:.minty)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing:5) {
                        ForEach(tasks) { task in
                            if let i = app.data.tasks.firstIndex(where:{ $0.id == task.id }) {
                                HStack(spacing:7) {
                                    IconButton(task.done ? "checkmark.circle.fill" : "circle",task.done ? "Mark open" : "Complete",
                                               color:task.done ? .minty : .subtle) { app.data.tasks[i].done.toggle() }
                                    if editing == task.id {
                                        InlineField(hint:"Edit task",text:$edit) { commit(task.id) }
                                        IconButton("checkmark","Save",color:.minty) { commit(task.id) }
                                        IconButton("xmark","Cancel") { editing = nil }
                                    } else {
                                        Button { editing = task.id; edit = task.label } label: {
                                            Text(task.label).strikethrough(task.done).lineLimit(2)
                                                .foregroundStyle(task.done ? Color.faint : .white)
                                                .frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,7).contentShape(Rectangle())
                                        }.buttonStyle(.plain).help("Edit task")
                                        IconButton(task.starred ? "star.fill" : "star","Star task",color:task.starred ? .honey : .faint,size:25) {
                                            app.data.tasks[i].starred.toggle()
                                        }
                                        IconButton("xmark","Remove task",size:22) { removed = [task]; app.data.tasks.removeAll { $0.id == task.id } }
                                    }
                                }.padding(.horizontal,9).frame(minHeight:43)
                                    .background(.white.opacity(0.06),in:RoundedRectangle(cornerRadius:11))
                            }
                        }
                    }
                }
            }
        }.onAppear { focus = true }
    }
    func commit(_ id:UUID) {
        if let i = app.data.tasks.firstIndex(where:{ $0.id == id }), !edit.trimmed.isEmpty { app.data.tasks[i].label = edit.trimmed }
        editing = nil
    }
}

struct CardsView:View {
    @Environment(Workspace.self) var app
    @State private var compose = false
    @State private var front = ""
    @State private var back = ""
    @State private var index = 0
    @State private var flipped = false
    @State private var editing:UUID?
    @State private var confirm = false
    var count:Int { app.data.cards.count }
    var body:some View {
        HStack(spacing:10) {
            Surface(15) {
                VStack(alignment:.leading,spacing:12) {
                    SectionLabel("Flashcards","rectangle.stack.fill",color:.lilac)
                    let known = app.data.cards.filter(\.known).count
                    Text("\(known) of \(count) learned").font(.rounded(17,.semibold))
                    ProgressView(value:Double(known),total:Double(max(1,count))).tint(.lilac)
                    Text("Flip a card to check your answer. Mark it learned or review it again.")
                        .font(.ui(12,.regular)).foregroundStyle(Color.subtle).lineSpacing(2).fixedSize(horizontal:false,vertical:true)
                    Spacer()
                    if count > 0 {
                        ActionButton("Shuffle","shuffle",small:true) { app.data.cards.shuffle(); index = 0; flipped = false; confirm = false }
                        ActionButton("New card","plus",tint:app.accent,small:true) { front = ""; back = ""; editing = nil; compose = true; confirm = false }
                    }
                }
            }.frame(width:190)
            Surface(16,tint:.lilac) {
                if compose || count == 0 {
                    VStack(spacing:10) {
                        HStack { SectionLabel(editing == nil ? "New card" : "Edit card"); Spacer() }
                        WritingPad(text:$front,prompt:"Question or term").padding(9).background(.white.opacity(0.06),in:RoundedRectangle(cornerRadius:10))
                        WritingPad(text:$back,prompt:"Answer or definition").padding(9).background(.white.opacity(0.06),in:RoundedRectangle(cornerRadius:10))
                        HStack {
                            Spacer()
                            if count > 0 { ActionButton("Cancel") { compose = false; editing = nil } }
                            ActionButton("Save card",tint:app.accent) {
                                if let editing,let i = app.data.cards.firstIndex(where:{ $0.id == editing }) {
                                    app.data.cards[i].front = front; app.data.cards[i].back = back; index = i
                                } else {
                                    app.data.cards.append(Card(front:front,back:back)); index = count-1
                                }
                                editing = nil; front = ""; back = ""; compose = false; flipped = false
                            }.disabled(front.trimmed.isEmpty || back.trimmed.isEmpty)
                        }
                    }
                } else if index < count {
                    let card = app.data.cards[index]
                    VStack(spacing:9) {
                        HStack {
                            Text("\(index+1) / \(count)  ·  \(flipped ? "Answer" : "Question")").foregroundStyle(Color.subtle)
                            if card.known { Image(systemName:"checkmark.circle.fill").foregroundStyle(Color.minty) }
                            Spacer()
                            if confirm {
                                ActionButton("Keep",small:true) { confirm = false }
                                ActionButton("Delete",tint:.rose,small:true) {
                                    app.data.cards.remove(at:index); index = max(0,min(count-1,index)); flipped = false; confirm = false
                                }
                            } else {
                                IconButton("pencil","Edit card",size:25) { front = card.front; back = card.back; editing = card.id; compose = true }
                                IconButton("trash","Delete card",size:25) { confirm = true }
                            }
                        }
                        ScrollView {
                            Text(flipped ? card.back : card.front).font(.rounded(21,.medium)).multilineTextAlignment(.center)
                                .frame(maxWidth:.infinity,minHeight:166).contentShape(Rectangle()).onTapGesture { flipped.toggle() }
                        }
                        HStack {
                            IconButton("chevron.left","Previous",fill:.white.opacity(0.1)) { change(-1) }
                            Spacer()
                            ActionButton("Flip","arrow.triangle.2.circlepath",tint:.lilac) { flipped.toggle() }
                            ActionButton(card.known ? "Review again" : "Learned","checkmark") {
                                app.data.cards[index].known.toggle(); change(1)
                            }
                            Spacer()
                            IconButton("chevron.right","Next",fill:.white.opacity(0.1)) { change(1) }
                        }
                    }
                }
            }
        }
    }
    func change(_ by:Int) { index = (index+by+count)%count; flipped = false; confirm = false }
}
