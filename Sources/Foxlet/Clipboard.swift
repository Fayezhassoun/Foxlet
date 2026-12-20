import AppKit
import FoxletCore
import SwiftUI
import UniformTypeIdentifiers

extension Workspace {
    func setMonitoring(_ enabled: Bool) {
        prefs.clipEnabled = enabled
        monitorClipboard()
    }
    func monitorClipboard() {
        pasteTimer?.invalidate()
        guard prefs.clipEnabled else { pasteTimer = nil; return }
        // Skip any item already on the system clipboard when capture is enabled.
        pasteChange = board.changeCount
        let t = Timer(timeInterval:0.65,repeats:true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkClipboard() }
        }
        t.tolerance = 0.1
        RunLoop.main.add(t,forMode:.common)
        pasteTimer = t
    }
    func checkClipboard() {
        guard prefs.clipEnabled, board.changeCount != pasteChange else { return }
        pasteChange = board.changeCount
        let app = isolated ? nil : NSWorkspace.shared.frontmostApplication
        let source = app?.localizedName ?? "Clipboard"
        let items = board.pasteboardItems ?? []
        let types = (board.types ?? []) + items.flatMap(\.types)
        let exclusions = prefs.exclusions.components(separatedBy:",")
        let id = (app?.bundleIdentifier ?? "") + " " + source
        guard ClipPrivacy.accepts(types:types.map(\.rawValue), source:id, exclusions:exclusions) else { return }
        // A clipboard relay can preserve an originating bundle ID even after focus changes.
        let origin = NSPasteboard.PasteboardType("org.nspasteboard.source")
        for item in items where item.types.contains(origin) {
            guard ClipPrivacy.accepts(types:[],source:item.string(forType:origin),exclusions:exclusions) else { return }
        }
        if let clip = readClip(source:source), clip.size <= 12*1024*1024, board.changeCount == pasteChange {
            recordClip(clip)
        }
    }
    func readClip(source: String) -> Clip? {
        let types = board.types ?? []
        if types.contains(.fileURL),
           let files = board.readObjects(forClasses:[NSURL.self], options:[.urlReadingFileURLsOnly:true]) as? [URL],
           !files.isEmpty {
            return Clip(text:files.map(\.path).joined(separator:"\n"), source:source, urls:files)
        }
        if types.contains(.png) || types.contains(.tiff) {
            if let bytes = board.data(forType:.png) ?? board.data(forType:.tiff),
               bytes.count < 64*1024*1024,
               let sourceImage = CGImageSourceCreateWithData(bytes as CFData,nil),
               let props = CGImageSourceCopyPropertiesAtIndex(sourceImage,0,nil) as? [CFString:Any],
               let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int,
               w > 0, h > 0, w < 32000, h < 32000, w*h <= 24000000 {
                var png = bytes
                if CGImageSourceGetType(sourceImage) as String? != UTType.png.identifier {
                    guard let image = CGImageSourceCreateImageAtIndex(sourceImage,0,nil),
                          let converted = NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:]) else { return nil }
                    png = converted
                }
                return Clip(text:"\(w) × \(h) · \(ByteCountFormatter.string(fromByteCount:Int64(png.count),countStyle:.file))",
                            source:source, image:png)
            }
        }
        if let text = board.string(forType:.string) ?? board.string(forType:.URL), !text.trimmed.isEmpty, text.utf8.count <= 1_000_000 {
            return Clip(text:text,source:source)
        }
        return nil
    }
    func pasteText() -> String {
        guard let value = board.string(forType:.string), !value.isEmpty else { notify("Copy some text first", "clipboard"); return "" }
        return value
    }
    private var keepOwnCopies:Bool {
        prefs.clipEnabled && ClipPrivacy.accepts(types:[],source:"local.fox.Foxlet Foxlet",exclusions:prefs.exclusions.components(separatedBy:","))
    }
    func copy(_ text: String, sensitive: Bool = false, message: String = "Copied") {
        guard !text.isEmpty else { return }
        board.clearContents()
        if sensitive {
            let item = NSPasteboardItem()
            item.setString(text, forType:.string)
            item.setData(Data(),forType:NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
            board.writeObjects([item])
        } else {
            board.setString(text,forType:.string)
            if keepOwnCopies && text.utf8.count <= 1_000_000 {
                recordClip(Clip(text:text,source:"Foxlet"))
            }
        }
        pasteChange = board.changeCount
        notify(message, "checkmark.circle.fill")
    }
    func copyImage(_ data: Data) {
        board.clearContents()
        board.setData(data, forType:.png)
        pasteChange = board.changeCount
        if keepOwnCopies, data.count <= 12*1024*1024 {
            recordClip(Clip(text:"Image · \(ByteCountFormatter.string(fromByteCount:Int64(data.count),countStyle:.file))",source:"Foxlet",image:data))
        }
        notify("Image copied","photo")
    }
    func copyURLs(_ files: [URL]) {
        guard !files.isEmpty else { return }
        board.clearContents()
        board.writeObjects(files.map { $0 as NSURL })
        pasteChange = board.changeCount
        if keepOwnCopies {
            recordClip(Clip(text:files.map(\.path).joined(separator:"\n"),source:"Foxlet",urls:files))
        }
        notify(files.count == 1 ? "File copied" : "Files copied","doc.on.doc.fill")
    }
    func recall(_ preview: Clip) {
        guard let clip = originalClip(preview) else { return }
        if let bytes = clip.image {
            board.clearContents(); board.setData(bytes,forType:.png)
        } else if !clip.urls.isEmpty {
            guard clip.urls.allSatisfy({ FileManager.default.fileExists(atPath:$0.path) }) else {
                notify("A file has moved or is missing", "exclamationmark.triangle",error:true); return
            }
            board.clearContents(); board.writeObjects(clip.urls.map { $0 as NSURL })
        } else {
            board.clearContents(); board.setString(clip.text,forType:.string)
        }
        pasteChange = board.changeCount
        if let clipArchive {
            changeArchive { try clipArchive.touch(clip.id) }
        } else {
            var recent = clip
            recent.added = Date()
            history.insert(recent)
        }
        if prefs.dismissCopy && !pinned { collapse() }
        notify("Copied", "doc.on.doc.fill")
    }
    func clipToShelf(_ preview: Clip) {
        guard let clip = originalClip(preview) else { return }
        if let bytes = clip.image {
            let url = paths.output("Clipboard",ext:"png")
            do { try StorePaths.write(bytes,to:url); addFiles([url]) } catch { fail(error) }
        } else { addFiles(clip.urls) }
    }
    // MARK: - History

    var recentClips: [Clip] {
        clipArchive == nil ? Array(history.items.prefix(3)) : savedRecent
    }
    var visibleClips: [Clip] {
        clipArchive == nil ? history.filtered(by: clipQuery, type: activeClipType, pins: clipPins) : savedResults
    }
    var canClearClips: Bool {
        clipArchive == nil ? history.items.contains { !$0.pinned } : savedHasUnpinned
    }
    var clipStorageLabel: String {
        if clipArchive != nil { return "Kept until deleted" }
        return prefs.persistClips ? "Save unavailable" : "Cleared on quit"
    }

    func openClipArchive() throws {
        let archive = try ClipArchive(paths: paths)
        try archive.importSession(history)
        try refreshClips(from: archive, reset: true)
        clipArchive = archive
        history = ClipHistory()
    }

    func setPersistence(_ value: Bool) {
        do {
            if value {
                if clipArchive == nil { try openClipArchive() }
            } else if let archive = clipArchive {
                try archive.deleteArchive()
                cancelClipSearch()
                clipArchive = nil
                savedResults = []
                savedRecent = []
                savedCount = 0
                savedHasUnpinned = false
                selectedClip = nil
            } else if prefs.persistClips {
                // Refuse to erase a store that could not be opened safely.
                throw ClipArchive.Failure.damaged
            }
            prefs.persistClips = value
        } catch { storageError = error.localizedDescription }
    }

    func recordClip(_ clip: Clip) {
        if let clipArchive {
            changeArchive { try clipArchive.record(clip) }
        } else {
            history.insert(clip)
        }
    }

    func originalClip(_ preview: Clip) -> Clip? {
        guard let clipArchive else { return preview }
        do { return try clipArchive.original(preview.id) }
        catch { storageError = error.localizedDescription; return nil }
    }

    @discardableResult
    private func changeArchive(_ change: () throws -> Void) -> Bool {
        guard let clipArchive else { return false }
        cancelClipSearch()
        do {
            try change()
            try refreshClips(from: clipArchive)
            return true
        } catch {
            try? refreshClips(from: clipArchive, reset: true)
            storageError = error.localizedDescription
            return false
        }
    }

    private func refreshClips(from archive: ClipArchive, reset: Bool = false) throws {
        savedRecent = try archive.recent()
        savedHasUnpinned = try archive.hasUnpinned
        let count = reset ? 64 : max(64, savedResults.count)
        if !clipQuery.trimmed.isEmpty {
            startClipSearch(count: count, reset: reset)
            return
        }
        let results = try archive.page(type: activeClipType, pins: clipPins, count: count)
        savedResults = results.items
        savedCount = results.total
    }

    func resetClipFilter() {
        cancelClipSearch()
        selectedClip = nil
        guard let clipArchive else { return }
        do { try refreshClips(from: clipArchive, reset: true) }
        catch { storageError = error.localizedDescription }
    }

    private func cancelClipSearch() {
        clipSearchTask?.cancel()
        clipSearchTask = nil
        clipSearching = false
        recallAfterSearch = false
    }

    private func startClipSearch(count: Int, reset: Bool, offset: Int = 0, selectNext: Bool = false) {
        cancelClipSearch()
        if reset { savedResults = []; savedCount = 0 }
        clipSearching = true
        let query = clipQuery, type = activeClipType, pins = clipPins
        clipSearchTask = Task { [weak self, clipSearch, paths] in
            do {
                if reset { try await Task.sleep(for: .milliseconds(90)) }
                let page = try await clipSearch.page(in: paths, query: query, type: type, pins: pins,
                                                     offset: offset, count: count)
                guard !Task.isCancelled, let self else { return }
                if offset == 0 { savedResults = page.items }
                else { savedResults.append(contentsOf: page.items) }
                savedCount = page.total
                clipSearching = false
                if selectNext, let first = page.items.first { selectedClip = first.id }
                let shouldRecall = recallAfterSearch && self.page == .clipboard && expanded
                recallAfterSearch = false
                if shouldRecall { recallSelected() }
            } catch {
                guard !Task.isCancelled, let self else { return }
                clipSearching = false
                recallAfterSearch = false
                storageError = error.localizedDescription
            }
        }
    }

    func loadEarlierClips(selectNext: Bool = false) {
        guard let clipArchive, !clipSearching, savedResults.count < savedCount else { return }
        if !clipQuery.trimmed.isEmpty {
            startClipSearch(count: 64, reset: false, offset: savedResults.count, selectNext: selectNext)
            return
        }
        do {
            let page = try clipArchive.page(type: activeClipType, pins: clipPins, offset: savedResults.count)
            savedResults.append(contentsOf: page.items)
            savedCount = page.total
            if selectNext, let first = page.items.first { selectedClip = first.id }
        } catch { storageError = error.localizedDescription }
    }

    func togglePin(_ clip: Clip) {
        if let clipArchive {
            changeArchive { try clipArchive.setPinned(!clip.pinned, id: clip.id) }
        } else if let i = history.items.firstIndex(where: { $0.id == clip.id }) {
            history.items[i].pinned.toggle()
        }
    }

    func removeClip(_ id: UUID) {
        if let clipArchive {
            guard changeArchive({ try clipArchive.remove(id) }) else { return }
        } else { history.items.removeAll { $0.id == id } }
        if selectedClip == id { selectedClip = nil }
    }

    func clearRecent() {
        if let clipArchive {
            guard changeArchive({ try clipArchive.clearUnpinned() }) else { return }
        } else { history.items.removeAll { !$0.pinned } }
        selectedClip = nil
        notify("Unpinned copies cleared", "trash")
    }
}
