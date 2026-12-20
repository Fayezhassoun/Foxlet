import SwiftUI
import FoxletCore

enum Page: String, CaseIterable, Identifiable {
    case home = "Home", tools = "Tools", clipboard = "Clipboard", notes = "Notes", tasks = "Tasks"
    case cards = "Cards", prompter = "Prompter", shelf = "Shelf", captures = "Captures", agents = "Agents"
    case settings = "Settings"
    var id: String { rawValue }
    static let tabs = allCases.filter { $0 != .settings }
    var symbol: String {
        switch self {
        case .home: "house.fill"
        case .tools: "square.grid.2x2.fill"
        case .clipboard: "clipboard"
        case .notes: "note.text"
        case .tasks: "checklist"
        case .cards: "rectangle.stack"
        case .prompter: "text.rectangle"
        case .shelf: "tray"
        case .captures: "photo.on.rectangle"
        case .agents: "terminal"
        case .settings: "gearshape"
        }
    }
}

enum Grouping: String, CaseIterable {
    case capture = "Capture", focus = "Focus", make = "Create", text = "Text", music = "Music", system = "System"
    var color: Color {
        switch self {
        case .capture: .sky
        case .focus: .peach
        case .make: .lilac
        case .text: .honey
        case .music: .rose
        case .system: .minty
        }
    }
}

enum Tool: String, CaseIterable, Identifiable, Codable {
    case screenshot = "Screenshot", record = "Record screen", picker = "Pick color", measure = "Measure", mirror = "Mirror", memo = "Voice memo"
    case timer = "Focus timer", awake = "Keep awake", event = "Up next", prompter = "Prompter"
    case palette = "Palette", image = "Image tools", video = "Video tools", pdf = "PDF tools", qr = "QR code", reference = "Reference", shelf = "File shelf"
    case transform = "Transform", generate = "Generate", define = "Dictionary", translate = "Translate", clipboard = "Clipboard", notes = "Notes"
    case metronome = "Metronome", tuner = "Tuner", transpose = "Transpose", player = "Now playing"
    case speed = "Speed test", stats = "System stats", battery = "Battery"
    var id: String { rawValue }
    var group: Grouping {
        switch self {
        case .screenshot,.record,.picker,.measure,.mirror,.memo: .capture
        case .timer,.awake,.event,.prompter: .focus
        case .palette,.image,.video,.pdf,.qr,.reference,.shelf: .make
        case .transform,.generate,.define,.translate,.clipboard,.notes: .text
        case .metronome,.tuner,.transpose,.player: .music
        case .speed,.stats,.battery: .system
        }
    }
    var color: Color {
        switch self {
        case .picker: .lilac
        case .awake: .minty
        case .memo: .rose
        case .clipboard: .sky
        default: group.color
        }
    }
    var short: String {
        switch self {
        case .screenshot: "Capture"
        case .record: "Record"
        case .picker: "Color"
        case .timer: "Timer"
        case .awake: "Awake"
        case .memo: "Memo"
        case .stats: "Stats"
        case .player: "Music"
        case .define: "Define"
        case .image: "Image"
        case .video: "Video"
        case .pdf: "PDF"
        case .shelf: "Shelf"
        case .speed: "Speed"
        default: rawValue
        }
    }
    var symbol: String {
        switch self {
        case .screenshot: "camera.viewfinder"
        case .record: "record.circle"
        case .picker: "eyedropper.halffull"
        case .measure: "ruler"
        case .mirror: "web.camera"
        case .memo: "waveform"
        case .timer: "timer"
        case .awake: "cup.and.saucer.fill"
        case .event: "calendar"
        case .prompter: Page.prompter.symbol
        case .palette: "paintpalette.fill"
        case .image: "photo"
        case .video: "film"
        case .pdf: "doc.richtext"
        case .qr: "qrcode"
        case .reference: "rectangle.on.rectangle.angled"
        case .shelf: Page.shelf.symbol
        case .transform: "textformat"
        case .generate: "wand.and.stars"
        case .define: "book.closed"
        case .translate: "character.bubble"
        case .clipboard: Page.clipboard.symbol
        case .notes: "square.and.pencil"
        case .metronome: "metronome"
        case .tuner: "tuningfork"
        case .transpose: "music.note.list"
        case .player: "play.circle"
        case .speed: "speedometer"
        case .stats: "chart.xyaxis.line"
        case .battery: "battery.75percent"
        }
    }
    var keywords: String {
        switch self {
        case .screenshot: "capture screen shot window region snip"
        case .picker: "pixel colour hex eyedropper"
        case .event: "calendar agenda meetings"
        case .prompter: "teleprompter script reader"
        case .awake: "caffeine coffee sleep"
        case .timer: "pomodoro break countdown"
        case .mirror: "camera webcam"
        case .memo: "record audio microphone"
        case .palette: "colour color RGB contrast WCAG hex"
        case .image: "remove background resize convert jpeg png shrink"
        case .video: "compress MOV MP4 GIF"
        case .pdf: "merge combine extract text"
        case .qr: "barcode scan"
        case .reference: "float pose pin picture"
        case .transform: "convert case JSON base64 URL text slug Unix format"
        case .generate: "UUID password lorem timestamp date text"
        case .define: "define meaning word"
        case .clipboard: "paste history copies"
        case .notes: "scratchpad jot"
        case .player: "music Spotify skip pause"
        case .metronome: "tempo beats BPM"
        case .tuner: "pitch frequency hz"
        case .transpose: "chords key semitone"
        case .speed: "network internet connection"
        case .stats: "CPU storage disk RAM memory"
        case .battery: "charge power"
        default: group.rawValue
        }
    }
    var page: Page? {
        switch self {
        case .clipboard: .clipboard
        case .notes: .notes
        case .prompter: .prompter
        case .shelf: .shelf
        default: nil
        }
    }
    var shortcut: String? {
        switch self {
        case .screenshot: "S"
        case .picker: "P"
        case .timer: "M"
        case .awake: "K"
        case .prompter: "R"
        case .clipboard: "V"
        case .notes: "N"
        case .shelf: "F"
        default: nil
        }
    }
}

enum Pack: String, CaseIterable {
    case everyday = "Everyday", developer = "Developer", student = "Student", design = "Designer"
    case artist = "Artist", creator = "Creator", music = "Musician"
    var quick: [Tool] {
        switch self {
        case .everyday: [.screenshot, .picker, .notes, .awake]
        case .developer: [.transform,.generate,.stats,.awake]
        case .student: [.notes,.pdf,.define,.memo]
        case .design: [.picker,.palette,.measure,.image]
        case .artist: [.reference,.picker,.palette,.shelf]
        case .creator: [.record,.prompter,.memo,.mirror]
        case .music: [.tuner,.metronome,.transpose,.player]
        }
    }
    var accent: Accent {
        switch self {
        case .everyday: .apricot
        case .developer: .mint
        case .student: .blue
        case .design: .lilac
        case .artist: .rose
        case .creator: .honey
        case .music: .cyan
        }
    }
    var tabs: [Page] {
        let priority: [Page]
        switch self {
        case .everyday: priority = []
        case .developer: priority = [.agents,.clipboard,.shelf]
        case .student: priority = [.notes,.tasks,.cards]
        case .design: priority = [.shelf,.captures,.clipboard]
        case .artist: priority = [.captures,.shelf,.notes]
        case .creator: priority = [.prompter,.captures,.shelf]
        case .music: priority = [.prompter,.notes,.captures]
        }
        let first = [Page.home,.tools] + priority
        return first + Page.tabs.filter { !first.contains($0) }
    }
}

enum Accent: String, CaseIterable {
    case apricot = "Apricot", honey = "Honey", mint = "Mint", blue = "Sky", lilac = "Lilac", rose = "Rose", cyan = "Aqua"
    var color: Color {
        switch self {
        case .apricot: .peach
        case .honey: .honey
        case .mint: .minty
        case .blue: .sky
        case .lilac: .lilac
        case .rose: .rose
        case .cyan: Color(hex: "6DE1E8")
        }
    }
}

enum LayoutStyle: String, CaseIterable { case floating = "Floating", inset = "Inset", top = "Top" }

extension Color {
    init(hex: String) {
        let v = RGB(hex: hex) ?? RGB(hex: "FFFFFF")!
        self.init(.sRGB, red: Double(v.r)/255, green: Double(v.g)/255, blue: Double(v.b)/255, opacity: 1)
    }
    static let peach = Color(hex: "FFAD78")
    static let minty = Color(hex: "7BDFBA")
    static let honey = Color(hex: "FFD682")
    static let sky = Color(hex: "8CC9FF")
    static let lilac = Color(hex: "BFA2FF")
    static let rose = Color(hex: "FF96AA")
    static let ink = Color(hex: "111115")
    static let panel = Color(hex: "08080B")
    static let surface = Color(hex: "19191E")
    static let subtle = Color.white.opacity(0.61)
    static let faint = Color.white.opacity(0.46)
    static let rule = Color.white.opacity(0.085)
}
