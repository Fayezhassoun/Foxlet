import Foundation
import SQLite3
import XCTest
@testable import FoxletCore

final class ClipArchiveTests: XCTestCase {
    private var paths: StorePaths!

    override func setUpWithError() throws {
        paths = StorePaths(base: FileManager.default.temporaryDirectory
            .appendingPathComponent("FoxletArchiveTests-\(UUID())", isDirectory: true))
        try paths.prepare()
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: paths.base)
    }

    private func legacy(_ history: ClipHistory) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try StorePaths.write(encoder.encode(history), to: paths.legacyClips)
    }

    func testOlderUnpinnedCopiesSurviveCountAndSizeBoundaries() throws {
        let first = Clip(text: "First unpinned item", source: "Original")
        let bytes = 9 * 1024 * 1024
        var pictures = [UUID]()
        do {
            let store = try ClipArchive(paths: paths)
            try store.record(first)
            for i in 1...250 {
                try store.record(Clip(text: "Text \(i)", source: "Synthetic"))
            }
            for i in 1...6 {
                // Same label and same byte count, different actual payloads.
                let clip = Clip(text: "Image", source: "Synthetic", image: Data(repeating: UInt8(i), count: bytes))
                pictures.append(try store.record(clip))
            }
            XCTAssertEqual(try store.page().total, 257)
        }
        let store = try ClipArchive(paths: paths)
        let size = try paths.clips.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        XCTAssertGreaterThan(size, 50 * 1024 * 1024)
        XCTAssertEqual(try store.original(first.id), first)
        XCTAssertEqual(try store.page(query: "ORIGINAL").items.map(\.id), [first.id])
        let firstPage = try store.page()
        XCTAssertEqual(firstPage.total, 257)
        XCTAssertEqual(firstPage.items.count, 64)
        XCTAssertTrue(firstPage.items.allSatisfy { $0.image == nil })
        XCTAssertEqual(try store.page(type: .image).items.map(\.id), pictures.reversed())
        for (i, id) in pictures.enumerated() {
            let data = try XCTUnwrap(store.original(id).image)
            XCTAssertTrue(data == Data(repeating: UInt8(i + 1), count: bytes))
        }
        var seen = [UUID]()
        while seen.count < firstPage.total {
            let next = try store.page(offset: seen.count, count: 37)
            guard !next.items.isEmpty else { return XCTFail("Missing page") }
            seen += next.items.map(\.id)
        }
        XCTAssertEqual(Set(seen).count, 257)
        XCTAssertEqual(seen.last, first.id)
        XCTAssertTrue(try store.page(offset: 257).items.isEmpty)
    }

    func testDuplicatePinRecallAndManualDeletionAcrossLaunches() throws {
        var pinned = Clip(text: "café", source: "Test")
        pinned.pinned = true
        let remove = Clip(text: "Delete only this", source: "Test")
        let unpinned = Clip(text: "Unpinned", source: "Test")
        do {
            let store = try ClipArchive(paths: paths)
            try store.record(pinned)
            try store.record(remove)
            let duplicate = Clip(text: "cafe\u{301}", source: "Duplicate")
            XCTAssertEqual(try store.record(duplicate), pinned.id)
            try store.record(unpinned)
            XCTAssertEqual(try store.page().total, 3)
            XCTAssertEqual(try store.page(query: "CAFÉ", pins: true).items.first?.source, "Duplicate")
            XCTAssertEqual(try store.page().items.first?.id, pinned.id)
            XCTAssertEqual(try store.recent().first?.id, unpinned.id)
            try store.touch(remove.id)
            XCTAssertEqual(try store.recent().first?.id, remove.id)
            try store.remove(remove.id)
        }
        do {
            let store = try ClipArchive(paths: paths)
            XCTAssertThrowsError(try store.original(remove.id))
            XCTAssertEqual(try store.page().total, 2)
            XCTAssertTrue(try store.hasUnpinned)
            try store.clearUnpinned()
            XCTAssertFalse(try store.hasUnpinned)
        }
        do {
            let store = try ClipArchive(paths: paths)
            XCTAssertEqual(try store.page().items.map(\.id), [pinned.id])
            XCTAssertTrue(try store.original(pinned.id).pinned)
            try store.setPinned(false, id: pinned.id)
        }
        do {
            let store = try ClipArchive(paths: paths)
            XCTAssertFalse(try store.original(pinned.id).pinned)
            try store.remove(pinned.id)
        }
        XCTAssertEqual(try ClipArchive(paths: paths).page().total, 0)
    }

    func testMigrationPreservesOrderPinsOriginalsAndPermissions() throws {
        var old = ClipHistory()
        old.insert(Clip(text: "A copy dating back years", source: "First"))
        old.items[0].added = Date(timeIntervalSince1970: 1)
        old.insert(Clip(text: "#fc0", source: "Colors"))
        old.insert(Clip(text: "Image", source: "Photos", image: Data([0, 1, 200, 3, 5])))
        old.items[0].pinned = true
        old.insert(Clip(text: "https://example.com", source: "Browser"))
        old.insert(Clip(text: "Files", source: "Finder", urls: [paths.library, paths.base]))
        try legacy(old)
        do {
            let store = try ClipArchive(paths: paths)
            XCTAssertFalse(FileManager.default.fileExists(atPath: paths.legacyClips.path))
            XCTAssertEqual(try store.recent().map(\.id), old.items.prefix(3).map(\.id))
            XCTAssertEqual(try store.page().items.map { try store.original($0.id) }, old.filtered(by: ""))
            let fileMode = try FileManager.default.attributesOfItem(atPath: paths.clips.path)[.posixPermissions] as? Int
            XCTAssertEqual(fileMode, 0o600)
        }
        // Simulate exit after the migration committed and before the plist was retired.
        try legacy(old)
        do {
            let store = try ClipArchive(paths: paths)
            XCTAssertFalse(FileManager.default.fileExists(atPath: paths.legacyClips.path))
            XCTAssertEqual(try store.page().total, 5)
            try store.remove(old.items[2].id)
        }
        let reopened = try ClipArchive(paths: paths)
        XCTAssertEqual(try reopened.page().total, 4)
        XCTAssertThrowsError(try reopened.original(old.items[2].id))
    }

    func testCorruptOrConflictingLegacyCopiesAreNeverRetired() throws {
        let invalid = Data("invalid legacy file".utf8)
        try StorePaths.write(invalid, to: paths.legacyClips)
        XCTAssertThrowsError(try ClipArchive(paths: paths))
        XCTAssertEqual(try Data(contentsOf: paths.legacyClips), invalid)
        var old = ClipHistory()
        old.insert(Clip(text: "Recovered", source: "Test"))
        try legacy(old)
        do {
            let store = try ClipArchive(paths: paths)
            XCTAssertEqual(try store.page().total, 1)
            try store.remove(old.items[0].id)
        }
        try legacy(old)
        XCTAssertThrowsError(try ClipArchive(paths: paths))
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.legacyClips.path))
        try FileManager.default.removeItem(at: paths.legacyClips)
        XCTAssertEqual(try ClipArchive(paths: paths).page().total, 0)
    }

    func testMalformedImportRollsBackAllRowsAndKeepsOriginals() throws {
        let valid = Clip(text: "valid", source: "Test")
        var invalid = Clip(text: "invalid", source: "Test")
        invalid.id = valid.id
        var old = ClipHistory()
        old.items = [invalid, valid]
        try legacy(old)
        let data = try Data(contentsOf: paths.legacyClips)
        XCTAssertThrowsError(try ClipArchive(paths: paths))
        XCTAssertEqual(try Data(contentsOf: paths.legacyClips), data)
        try FileManager.default.removeItem(at: paths.legacyClips)
        let store = try ClipArchive(paths: paths)
        XCTAssertEqual(try store.page().total, 0)
        XCTAssertThrowsError(try store.importSession(old))
        XCTAssertEqual(try store.page().total, 0)
    }

    func testBrokenDatabaseIsNotReplacedOrFollowed() throws {
        let invalid = Data("invalid database".utf8)
        try StorePaths.write(invalid, to: paths.clips)
        XCTAssertThrowsError(try ClipArchive(paths: paths))
        XCTAssertEqual(try Data(contentsOf: paths.clips), invalid)
        try FileManager.default.moveItem(at: paths.clips, to: paths.library)
        try FileManager.default.createSymbolicLink(at: paths.clips, withDestinationURL: paths.library)
        XCTAssertThrowsError(try ClipArchive(paths: paths))
        XCTAssertEqual(try Data(contentsOf: paths.library), invalid)
    }

    func testUnknownVersionDoesNotOverwriteExistingStorage() throws {
        var connection: OpaquePointer?
        XCTAssertEqual(sqlite3_open(paths.clips.path, &connection), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(connection, "PRAGMA user_version=999", nil, nil, nil), SQLITE_OK)
        sqlite3_close(connection)
        let before = try Data(contentsOf: paths.clips)
        XCTAssertThrowsError(try ClipArchive(paths: paths))
        XCTAssertEqual(try Data(contentsOf: paths.clips), before)
    }

    func testLongClipboardSearchAndRecallAreLossless() throws {
        let text = String(repeating: "🤍", count: 4096) + "\0مرحبا\nÉcrire_%'\"🦊"
        let clip = Clip(text: text, source: "Résumé")
        do {
            let store = try ClipArchive(paths: paths)
            try store.record(clip)
            let result = try store.page(query: "éCRIRE_%'")
            XCTAssertEqual(result.total, 1)
            XCTAssertEqual(result.items.first?.text.count, 500)
            XCTAssertEqual(try store.page(query: "مرحبا").items.first?.id, clip.id)
            XCTAssertEqual(try store.page(query: "RÉSUMÉ").items.first?.id, clip.id)
            XCTAssertEqual(try store.page(query: "' OR 1 = 1 --").total, 0)
            XCTAssertEqual(try store.page(query: "🦊", type: .files).total, 0)
        }
        XCTAssertEqual(try ClipArchive(paths: paths).original(clip.id), clip)
    }

    func testOptOutCannotUnlinkAReplacementFile() throws {
        let store = try ClipArchive(paths: paths)
        try store.record(Clip(text: "Keep", source: "Test"))
        let moved = paths.base.appendingPathComponent("Moved.sqlite3")
        try FileManager.default.moveItem(at: paths.clips, to: moved)
        let data = Data("Do not remove".utf8)
        try StorePaths.write(data, to: paths.clips)
        XCTAssertThrowsError(try store.deleteArchive())
        XCTAssertEqual(try Data(contentsOf: paths.clips), data)
        XCTAssertTrue(FileManager.default.fileExists(atPath: moved.path))
    }

    func testExplicitOptOutRemovesStorageAndReenableIsEmpty() throws {
        let store = try ClipArchive(paths: paths)
        let id = try store.record(Clip(text: "Dismiss", source: "Test"))
        try store.setPinned(true, id: id)
        try store.deleteArchive()
        for suffix in ["", "-journal", "-wal", "-shm"] {
            XCTAssertFalse(FileManager.default.fileExists(atPath: paths.clips.path + suffix))
        }
        XCTAssertThrowsError(try store.original(id))
        XCTAssertEqual(try ClipArchive(paths: paths).page().total, 0)
    }
}
