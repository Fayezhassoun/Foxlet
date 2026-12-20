import AppKit
import Carbon.HIToolbox

struct ShortcutChord: Equatable {
    let code:UInt32
    let mask:UInt32
    let label:String
    static let keys:[String:Int] = {
        let codes = [kVK_ANSI_A,kVK_ANSI_B,kVK_ANSI_C,kVK_ANSI_D,kVK_ANSI_E,kVK_ANSI_F,kVK_ANSI_G,
                     kVK_ANSI_H,kVK_ANSI_I,kVK_ANSI_J,kVK_ANSI_K,kVK_ANSI_L,kVK_ANSI_M,kVK_ANSI_N,
                     kVK_ANSI_O,kVK_ANSI_P,kVK_ANSI_Q,kVK_ANSI_R,kVK_ANSI_S,kVK_ANSI_T,kVK_ANSI_U,
                     kVK_ANSI_V,kVK_ANSI_W,kVK_ANSI_X,kVK_ANSI_Y,kVK_ANSI_Z,kVK_ANSI_0,kVK_ANSI_1,
                     kVK_ANSI_2,kVK_ANSI_3,kVK_ANSI_4,kVK_ANSI_5,kVK_ANSI_6,kVK_ANSI_7,kVK_ANSI_8,kVK_ANSI_9]
        var map = Dictionary(uniqueKeysWithValues:zip("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789".map(String.init),codes))
        map["Space"] = kVK_Space
        return map
    }()
    static let flags:[(NSEvent.ModifierFlags,String,Int)] = [(.control,"⌃",controlKey),(.option,"⌥",optionKey),
                                                          (.shift,"⇧",shiftKey),(.command,"⌘",cmdKey)]
    /// Honor Latin layouts (including Dvorak). A non-Latin input source can
    /// supply different glyphs for the same Command shortcuts.
    static func command(_ characters:String?,code:Int) -> String {
        let literal = characters?.lowercased() ?? ""
        if let n = literal.first?.wholeNumberValue, literal.count == 1, (0...9).contains(n) { return String(n) }
        if literal.count == 1, let c = literal.first, c.isASCII, c.isLetter || c == "," { return literal }
        if code == kVK_ANSI_Comma { return "," }
        return keys.first(where:{ $0.value == code })?.key.lowercased() ?? literal
    }
    init?(keyCode:Int,modifiers:NSEvent.ModifierFlags) {
        guard let key = Self.keys.first(where: { $0.value == keyCode })?.key else { return nil }
        let symbols = Self.flags.filter { modifiers.contains($0.0) }
        guard symbols.count >= 2 else { return nil }
        code = UInt32(keyCode)
        mask = symbols.reduce(0) { $0 | UInt32($1.2) }
        label = symbols.map(\.1).joined() + key
    }
    init?(_ value:String) {
        let key = String(value.drop(while:{ "⌃⌥⇧⌘".contains($0) }))
        guard let code = Self.keys[key] else { return nil }
        var modifiers:NSEvent.ModifierFlags = []
        for f in Self.flags where value.contains(f.1) { modifiers.insert(f.0) }
        self.init(keyCode:code,modifiers:modifiers)
        guard label == value else { return nil }
    }
}

extension Preferences {
    func binding(_ id:String) -> String { bindings[id] ?? (id == "Chat" ? "" : "⌃⇧"+id) }
}

extension Workspace {
    func shownShortcut(_ id:String) -> String? {
        guard prefs.shortcuts && !shortcutFailures.contains(id) else { return nil }
        let label = prefs.binding(id)
        return label.isEmpty ? nil : label
    }
    func editShortcut(_ id:String?) {
        guard id != shortcutRecording else { return }
        shortcutRecording = id
        shortcutWarning = nil
        registerShortcuts?()
    }
    func readShortcut(_ code:Int,_ flags:NSEvent.ModifierFlags) {
        guard let id = shortcutRecording else { return }
        if code == kVK_Escape { editShortcut(nil); return }
        if code == kVK_Delete || code == kVK_ForwardDelete {
            prefs.bindings[id] = ""
        } else {
            guard let chord = ShortcutChord(keyCode:code,modifiers:flags) else {
                shortcutWarning = "Use two or more modifiers with a letter, a number, or Space."
                return
            }
            if let other = Hotkeys.map.firstIndex(where:{ $0.0 != id && prefs.binding($0.0) == chord.label }) {
                shortcutWarning = "Already used for \(Hotkeys.names[other]). Choose another combination."
                return
            }
            prefs.bindings[id] = chord.label
        }
        editShortcut(nil)
    }
}
