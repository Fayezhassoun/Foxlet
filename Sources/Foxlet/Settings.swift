import SwiftUI
import AppKit
import ServiceManagement
import FoxletCore

struct SettingsView:View {
    @Environment(Workspace.self) var app
    @State private var login = false
    @State private var confirmStorage = false
    let items = [("General","slider.horizontal.3"),("Appearance","paintpalette"),("Privacy","hand.raised"),("Shortcuts","command")]
    var body:some View {
        HStack(spacing:11) {
            Surface(9) {
                VStack(spacing:5) {
                    ForEach(items,id:\.0) { name,symbol in
                        Button { app.selectedSettings = name } label: {
                            HStack(spacing:9) {
                                Image(systemName:symbol).frame(width:17).foregroundStyle(app.selectedSettings == name ? app.accent : .subtle)
                                Text(name).font(.ui(12.5,.semibold))
                                Spacer()
                            }.padding(.horizontal,10).frame(height:34).rowWash(app.selectedSettings == name,app.accent)
                        }.buttonStyle(HoverButton())
                    }
                    Spacer()
                    Button { app.guide.show(app) } label: {
                        HStack(spacing:8) { FoxMark().frame(width:23,height:23); Text("Foxlet guide"); Spacer() }
                            .frame(height:33).padding(.horizontal,6)
                    }.buttonStyle(HoverButton())
                    Button { NSApp.terminate(nil) } label: {
                        Label("Quit Foxlet",systemImage:"power").frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,10).frame(height:33)
                    }.buttonStyle(HoverButton()).foregroundStyle(Color.subtle)
                }
            }.frame(width:164)
            Surface(15) {
                switch app.selectedSettings {
                case "Appearance": appearance
                case "Privacy": privacy
                case "Shortcuts": shortcuts
                default: general
                }
            }
        }.onAppear { login = SMAppService.mainApp.status == .enabled }
    }
    var general:some View {
        @Bindable var p = app.prefs
        return VStack(alignment:.leading,spacing:9) {
            HStack {
                SectionLabel("Display","display")
                Spacer()
                ChipMenu(title:app.prefs.displayID == 0 ? "Primary display" : app.host?.display?.localizedName ?? "Primary display") {
                    Button("Primary display") { p.displayID = 0; app.host?.relayout() }
                    ForEach(NSScreen.screens,id:\.number) { screen in
                        Button(screen.localizedName) { p.displayID = screen.number; app.host?.relayout() }
                    }
                }
            }
            HStack {
                Text("Open to")
                Spacer()
                ChipMenu(title:p.activeTab.rawValue) {
                    ForEach(Page.tabs) { tab in Button(tab.rawValue) { p.activeTab = tab } }
                }
            }
            Divider()
            SwitchRow("Show the fox at the top of the screen",value:$p.showPill)
            SwitchRow("Expand after a short hover",value:$p.hover)
            SwitchRow("Play a sound when the timer ends",value:$p.chime)
            SwitchRow("Animate the panel",value:$p.animate)
            SwitchRow("Open at login",value:Binding(get:{ login },set:{ value in
                do {
                    if value { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                    login = SMAppService.mainApp.status == .enabled
                    if SMAppService.mainApp.status == .requiresApproval { app.notify("Approve Foxlet in Login Items","gearshape") }
                } catch { app.fail(error) }
            })).disabled(app.isolated)
            Spacer(minLength:0)
            Text("The menu bar icon stays available when the fox is hidden. Right-click it for actions.")
                .font(.ui(11.5,.regular)).foregroundStyle(Color.subtle).fixedSize(horizontal:false,vertical:true)
        }
    }
    var appearance:some View {
        @Bindable var p = app.prefs
        return VStack(alignment:.leading,spacing:11) {
            HStack {
                SectionLabel("Preset","square.grid.2x2",color:app.accent)
                Spacer()
                ChipMenu(title:p.pack.rawValue) {
                    ForEach(Pack.allCases,id:\.self) { pack in Button(pack.rawValue) { p.select(pack) } }
                }
            }
            HStack(spacing:10) {
                ForEach(Accent.allCases,id:\.self) { a in
                    Button { p.accent = a } label: {
                        Circle().fill(a.color).frame(width:22,height:22)
                            .overlay { if a == p.accent { Image(systemName:"checkmark").font(.ui(11,.bold)).foregroundStyle(Color.ink) } }
                            .padding(3).overlay(Circle().strokeBorder(a == p.accent ? a.color : .clear))
                    }.buttonStyle(.plain).help(a.rawValue).accessibilityLabel(a.rawValue)
                }
                Spacer()
                Text(p.accent.rawValue).font(.ui(12)).foregroundStyle(p.accent.color)
            }
            Divider()
            HStack(spacing:6) {
                Text("Tabs").frame(width:55,alignment:.leading)
                ForEach(LayoutStyle.allCases,id:\.self) { layout in
                    FilterChip(layout.rawValue,selected:p.layout == layout,tint:app.accent) { p.layout = layout; app.host?.relayout() }
                }
            }
            HStack(spacing:6) {
                Text("Look").frame(width:55,alignment:.leading)
                FilterChip("Black",selected:!p.glass,tint:app.accent) { p.glass = false }
                FilterChip("Frosted glass",selected:p.glass,tint:app.accent) { p.glass = true }
            }
            Divider()
            SectionLabel("Quick tools","bolt.fill",color:app.accent)
            HStack(spacing:6) {
                ForEach(0..<4,id:\.self) { i in
                    let current = p.quick[i]
                    Menu {
                        ForEach(Grouping.allCases,id:\.self) { group in
                            Menu(group.rawValue) {
                                ForEach(Tool.allCases.filter { $0.group == group }) { t in
                                    Button(t.rawValue,systemImage:t.symbol) { app.assign(t,at:i) }
                                }
                            }
                        }
                    } label: {
                        VStack(spacing:5) {
                            Image(systemName:current.symbol).foregroundStyle(current.color).font(.ui(17))
                            Text(current.short).font(.ui(11,.semibold)).lineLimit(1)
                        }.frame(width:107,height:57).background(.white.opacity(0.06),in:RoundedRectangle(cornerRadius:11))
                    }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("Quick tool \(i+1), \(current.rawValue)")
                }
            }
        }
    }
    var privacy:some View {
        @Bindable var p = app.prefs
        return VStack(alignment:.leading,spacing:9) {
            SwitchRow("Capture new clipboard items",value:Binding(get:{p.clipEnabled},set:{ app.setMonitoring($0) }))
            SwitchRow("Keep history after quitting",value:Binding(get:{p.persistClips},set:{ value in
                if !value { confirmStorage = true } else { app.setPersistence(true) }
            }))
            if confirmStorage {
                HStack {
                    Text("Delete all saved copies, including pins?").font(.ui(12))
                    Spacer()
                    ActionButton("Cancel",small:true) { confirmStorage = false }
                    ActionButton("Delete",tint:.rose,small:true) { app.setPersistence(false); confirmStorage = false }
                }
            } else if p.persistClips && app.clipArchive == nil {
                HStack {
                    Text("Saved history unavailable. New copies are temporary.").font(.ui(12))
                    Spacer()
                    ActionButton("Retry",small:true) { app.setPersistence(true) }
                }
            } else {
                Text(p.persistClips ? "Copies stay on this Mac, unencrypted, until you delete them." : "Copies remain in memory until you quit. No history is kept on disk.")
                    .font(.ui(11.5,.regular)).foregroundStyle(Color.subtle).fixedSize(horizontal:false,vertical:true)
            }
            SwitchRow("Close after copying from history",value:$p.dismissCopy)
            Divider()
            Text("Ignore copies from these apps").font(.ui(12.5,.semibold))
            InlineField(hint:"App names separated by commas",text:$p.exclusions)
            Text("Foxlet skips concealed items and common password managers. Other apps may still copy sensitive content. Pause history when needed.")
                .font(.ui(11.5,.regular)).foregroundStyle(Color.subtle).fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:0)
            HStack {
                ActionButton("Local files","folder",small:true) { app.open(app.paths.base) }
                ActionButton("Agent bridge","terminal",small:true) { app.navigate(.agents) }
                Spacer()
                Text("No analytics").font(.ui(11)).foregroundStyle(Color.subtle)
            }
        }
    }
    var shortcuts:some View {
        VStack(alignment:.leading,spacing:6) {
            HStack(spacing:18) {
                SwitchRow("Global shortcuts",value:Binding(get:{app.prefs.shortcuts},set:{ v in
                    app.editShortcut(nil); app.prefs.shortcuts = v; app.registerShortcuts?()
                }))
                ActionButton("Reset keys",small:true) {
                    app.editShortcut(nil); app.prefs.bindings = [:]; app.registerShortcuts?()
                }.disabled(app.prefs.bindings.isEmpty)
            }
            Divider()
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:3) {
                ForEach(0..<Hotkeys.map.count,id:\.self) { i in
                    let k = Hotkeys.map[i].0, blocked = app.shortcutFailures.contains(k)
                    let active = app.shortcutRecording == k
                    Button { app.editShortcut(active ? nil : k) } label: {
                        HStack(spacing:6) {
                            Keycap(active ? "Type…" : app.prefs.binding(k).or("Off"))
                            Text(Hotkeys.names[i]).font(.ui(12)).foregroundStyle(blocked ? Color.rose : .white)
                                .lineLimit(1).minimumScaleFactor(0.85)
                            Spacer(minLength:0)
                        }.padding(.horizontal,5).frame(height:25).rowWash(active,app.accent)
                    }.buttonStyle(HoverButton()).help("Change shortcut for "+Hotkeys.names[i])
                }
            }.opacity(app.prefs.shortcuts ? 1 : 0.5).disabled(!app.prefs.shortcuts)
            Group {
                if let warning = app.shortcutWarning { Text(warning).foregroundStyle(Color.rose) }
                else if app.shortcutRecording != nil { Text("Use two modifiers with a letter, digit or Space. Delete turns it off. Esc cancels.").foregroundStyle(app.accent) }
                else if !app.shortcutFailures.isEmpty { Text("Shortcuts in pink are unavailable. Click one to change it.").foregroundStyle(Color.rose) }
                else { Text("Click a shortcut to change it. Press Delete to disable it.").foregroundStyle(Color.subtle) }
            }.font(.ui(11.5,.regular)).frame(height:30,alignment:.leading).fixedSize(horizontal:false,vertical:true)
            Divider()
            Text("Inside Foxlet").font(.ui(12.5,.semibold))
            HStack(spacing:6) { Keycap("⌘K"); Text("Tools"); Keycap("⌘J"); Text("Agent chat"); Keycap("⌘1–0"); Text("Tabs"); Keycap("⌘N"); Text("New note"); Keycap("Esc"); Text("Back") }
                .font(.ui(11.5)).foregroundStyle(Color.subtle)
        }.onDisappear { app.editShortcut(nil) }
    }
}
struct SwitchRow:View {
    var text:String
    @Binding var value:Bool
    init(_ text:String,value:Binding<Bool>) { self.text = text; _value = value }
    var body:some View {
        HStack(spacing:8) {
            Text(text).font(.ui(13)).lineLimit(2)
            Spacer()
            Toggle(text,isOn:$value).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }.frame(minHeight:22)
    }
}
