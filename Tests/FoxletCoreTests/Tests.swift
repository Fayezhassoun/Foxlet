import XCTest
@testable import FoxletCore
import Foundation

final class LibraryTests:XCTestCase {
    private var paths:StorePaths!
    override func setUpWithError() throws {
        paths = StorePaths(base:FileManager.default.temporaryDirectory.appendingPathComponent("FoxletTest-\(UUID())"))
        try paths.prepare()
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at:paths.base) }
    func testFreshInstall() throws {
        XCTAssertTrue(try paths.load().notes.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath:paths.clips.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath:paths.legacyClips.path))
    }
    func testRoundTrip() throws {
        var library = Library()
        library.notes = [Note("A note 📎\n小狐狸\nAnother word.")]
        library.selectedNote = library.notes.first?.id
        library.tasks = [Todo("One"),Todo("Two")]
        library.tasks[0].done = true
        library.cards = [Card(front:"What?",back:"Yes")]
        library.addFiles([paths.clips,paths.library])
        library.addFiles([paths.exports],toCaptures:true)
        library.addColor("bcd")
        library.timer.start()
        library.prompter = "One\nTwo"
        try paths.save(library)
        let copy = try paths.load()
        XCTAssertEqual(library.notes,copy.notes)
        XCTAssertEqual(copy.notes[0].title,"A note 📎")
        XCTAssertEqual(copy.notes[0].words,6)
        XCTAssertEqual(copy.selectedNote,copy.notes[0].id)
        XCTAssertEqual(library.tasks,copy.tasks)
        XCTAssertEqual(library.cards,copy.cards)
        XCTAssertEqual(library.shelf,copy.shelf)
        XCTAssertEqual(library.timer,copy.timer)
        XCTAssertEqual(library.captures,copy.captures)
        XCTAssertEqual(copy.palette,["#BBCCDD"])
        XCTAssertEqual(copy.prompter,"One\nTwo")
        let attributes = try FileManager.default.attributesOfItem(atPath:paths.library.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue,0o600)
        XCTAssertEqual((try FileManager.default.attributesOfItem(atPath:paths.base.path)[.posixPermissions] as? NSNumber)?.intValue,0o700)
    }
    func testCorruptInputDoesNotReset() throws {
        let bytes = Data("bad json".utf8)
        try StorePaths.write(bytes,to:paths.library)
        XCTAssertThrowsError(try paths.load())
        XCTAssertEqual(try Data(contentsOf:paths.library),bytes)
    }
    func testOutputNamesAreLocalAndUnique() {
        let a = paths.output("../../A:B/C",ext:"txt")
        XCTAssertEqual(a.deletingLastPathComponent().standardizedFileURL,paths.exports.standardizedFileURL)
        XCTAssertNotEqual(a,paths.output("../../A:B/C",ext:"txt"))
        XCTAssertEqual(paths.output("Test",ext:"png",capture:true).pathExtension,"png")
    }
    func testShelfOrderingAndNonDestructiveRemoval() throws {
        var library = Library()
        try paths.save(library)
        library.addFiles([paths.captures,paths.library])
        library.addFiles([paths.library,URL(string:"https://example.com")!])
        XCTAssertEqual(library.shelf.map(\.url),[paths.library,paths.captures])
        library.shelf.removeAll()
        XCTAssertTrue(FileManager.default.fileExists(atPath:paths.library.path))
    }
    func testMultipleHistoryTypesSurviveReload() throws {
        var history = ClipHistory()
        history.insert(Clip(text:"Fox",source:"Tests"))
        history.insert(Clip(text:"#00d",source:"Tests"))
        history.insert(Clip(text:"https://example.org",source:"Tests"))
        history.insert(Clip(text:"file",source:"Tests",urls:[paths.base]))
        history.insert(Clip(text:"photo",source:"Tests",image:Data([1,2,3])))
        let archive = try ClipArchive(paths: paths)
        try archive.importSession(history)
        let reopened = try ClipArchive(paths: paths)
        XCTAssertEqual(try reopened.page().items.map { try reopened.original($0.id) },history.items)
        XCTAssertEqual(history.items.map(\.type),[.image,.files,.link,.color,.text])
    }
    func testClipsDeduplicatePreservingPins() {
        var history = ClipHistory()
        var a = Clip(text:"apple",source:"one")
        a.pinned = true
        history.insert(a)
        history.insert(Clip(text:"pear",source:"two"))
        history.insert(Clip(text:"apple",source:"three"))
        XCTAssertEqual(history.items.count,2)
        XCTAssertEqual(history.items.first?.id,a.id)
        XCTAssertEqual(history.items.first?.source,"three")
        XCTAssertTrue(history.items.first!.pinned)
        XCTAssertEqual(history.filtered(by:"APPLE").count,1)
        XCTAssertEqual(history.filtered(by:"",pins:true).count,1)
        XCTAssertEqual(history.filtered(by:"two").first?.text,"pear")
        XCTAssertTrue(history.filtered(by:"",type:.link).isEmpty)
    }
    func testSessionHistoryNeverEvictsOlderCopies() {
        var history = ClipHistory()
        var key = Clip(text:"keep",source:"source")
        key.pinned = true
        history.insert(key)
        for value in 1...150 { history.insert(Clip(text:"\(value)",source:"Test")) }
        XCTAssertEqual(history.items.count,151)
        XCTAssertEqual(history.items.last?.id,key.id)
        XCTAssertEqual(history.items.first?.text,"150")
        XCTAssertEqual(history.items[149].text,"1")
        XCTAssertFalse(history.insert(Clip(text:"",source:"Test")))
        let bytes = Data(repeating:1,count:9*1024*1024)
        for i in 0..<6 { XCTAssertTrue(history.insert(Clip(text:"image \(i)",source:"Test",image:bytes))) }
        XCTAssertEqual(history.items.count,157)
        XCTAssertEqual(history.items[155].text,"1")
    }
    func testPrivacyExclusions() {
        for t in ClipPrivacy.blocked { XCTAssertFalse(ClipPrivacy.accepts(types:[t.uppercased()],source:nil,exclusions:[])) }
        for app in ["com.1password.1password","com.apple.Passwords","com.bitwarden.desktop","KeePassXC"] {
            XCTAssertFalse(ClipPrivacy.accepts(types:["public.utf8-plain-text"],source:app,exclusions:[]))
        }
        XCTAssertTrue(ClipPrivacy.accepts(types:["public.utf8-plain-text"],source:"TextEdit",exclusions:[""]))
        XCTAssertFalse(ClipPrivacy.accepts(types:[],source:"com.example.Custom",exclusions:[" cusTom "]))
    }
    func testClipClassification() {
        for s in ["#fg7","fff","https://","Example https://x.org","ftp://x.org","https://x.org y"] {
            XCTAssertEqual(Clip(text:s,source:"").type,.text)
        }
        XCTAssertEqual(Clip(text:"  #e5a  ",source:"").type,.color)
        XCTAssertEqual(Clip(text:"https://example.com/?a=b",source:"").type,.link)
    }
}

final class TimeTests:XCTestCase {
    func testPauseResumeAndFinish() {
        let now = Date(timeIntervalSince1970:100)
        var t = Countdown(seconds:12)
        t.start(at:now)
        t.start(at:now.addingTimeInterval(2))
        XCTAssertEqual(t.secondsLeft(at:now.addingTimeInterval(2.2)),10)
        t.pause(at:now.addingTimeInterval(4))
        XCTAssertTrue(t.isPaused)
        XCTAssertEqual(t.secondsLeft(at:now.addingTimeInterval(1000)),8)
        t.start(at:now.addingTimeInterval(1000))
        XCTAssertFalse(t.finishIfNeeded(at:now.addingTimeInterval(1007.9)))
        XCTAssertTrue(t.finishIfNeeded(at:now.addingTimeInterval(1008)))
        XCTAssertFalse(t.finishIfNeeded(at:now.addingTimeInterval(1009)))
        XCTAssertEqual(t.secondsLeft(at:now),0)
        t.reset()
        XCTAssertEqual(t.secondsLeft(at:now),12)
    }
    func testSleepAndRestart() throws {
        var t = Countdown(seconds:30); t.start(at:Date(timeIntervalSince1970:100))
        let data = try JSONEncoder().encode(t)
        var after = try JSONDecoder().decode(Countdown.self,from:data)
        XCTAssertTrue(after.finishIfNeeded(at:Date(timeIntervalSince1970:5000)))
        XCTAssertFalse(after.isRunning)
        XCTAssertFalse(after.isPaused)
        XCTAssertEqual(Countdown.clock(-1),"00:00")
        XCTAssertEqual(Countdown.clock(3955),"1:05:55")
        XCTAssertEqual(Countdown.clock(1500),"25:00")
    }
}

final class UtilityTests:XCTestCase {
    func testColor() throws {
        let white = try XCTUnwrap(RGB(hex:"#FFF")),black = try XCTUnwrap(RGB(hex:"000000"))
        XCTAssertEqual(white.contrast(black),21,accuracy:0.0001)
        XCTAssertEqual(white.contrast(white),1)
        XCTAssertEqual(RGB(hex:"ff0000")?.hsl,"hsl(0, 100%, 50%)")
        XCTAssertEqual(RGB(hex:"#00ff00")?.css,"rgb(0, 255, 0)")
        XCTAssertEqual(RGB(hex:" #38e ")?.hex,"#3388EE")
        XCTAssertNil(RGB(hex:"##a33"))
    }
    func testJSON() throws {
        let source = #"{"fox":"🦊","date":7}"#
        let pretty = try Transform.pretty.apply(source)
        XCTAssertTrue(pretty.contains("\n"))
        XCTAssertEqual(try Transform.compact.apply(pretty),#"{"date":7,"fox":"🦊"}"#)
        XCTAssertEqual(try Transform.compact.apply("3"),"3")
        XCTAssertThrowsError(try Transform.pretty.apply("{broke"))
    }
    func testTransformations() throws {
        for source in ["a+b/c   d","فارسی","Test \n🦊 & ? #","\t"] {
            XCTAssertEqual(try Transform.unurl.apply(Transform.url.apply(source)),source)
            XCTAssertEqual(try Transform.decode.apply(Transform.base64.apply(source)),source)
        }
        XCTAssertEqual(try Transform.unique.apply("A\nA\nB"),"A\nB")
        XCTAssertEqual(try Transform.slug.apply("Café & Straße"),"cafe-strasse")
        XCTAssertEqual(try Transform.date.apply(Transform.timestamp.apply("10000")),"10000")
        XCTAssertEqual(try Transform.date.apply(Transform.timestamp.apply("1700000000000")),"1700000000")
        XCTAssertThrowsError(try Transform.timestamp.apply("nan"))
        XCTAssertThrowsError(try Transform.decode.apply("!!"))
    }
    func testGenerators() {
        XCTAssertNotNil(UUID(uuidString:Generator.uuid.generate()))
        XCTAssertNotNil(RGB(hex:Generator.color.generate()))
        let token = Generator.password.generate(length:32)
        XCTAssertEqual(token.count,32)
        XCTAssertTrue(token.contains(where:\.isLowercase))
        XCTAssertTrue(token.contains(where:\.isUppercase))
        XCTAssertTrue(token.contains(where:\.isNumber))
        XCTAssertTrue(token.contains { !$0.isLetter && !$0.isNumber })
    }
    func testChordsAndLyrics() {
        XCTAssertEqual(Chords.transpose("C G Am F",by:2),"D A Bm G")
        XCTAssertEqual(Chords.transpose("Cmaj7/G  Dm7  F#sus4",by:1,useFlats:true),"Dbmaj7/Ab  Ebm7  Gsus4")
        XCTAssertEqual(Chords.transpose("[C]A little [G]song\nA perfect day",by:-2,useFlats:true),"[Bb]A little [F]song\nA perfect day")
        XCTAssertEqual(Chords.transpose("F  Bb  Gm",by:12,useFlats:true),"F  Bb  Gm")
    }
    func testPitch() throws {
        for (f,n) in [(82.41,"E2"),(110,"A2"),(220,"A3"),(440,"A4"),(523.25,"C5"),(880,"A5")] {
            let samples = (0..<4096).map { Float(sin(2*Double.pi*f*Double($0)/48000.0))*0.55 }
            let pitch = try XCTUnwrap(Pitch.detect(samples:samples,rate:48000))
            XCTAssertEqual(pitch.note,n)
            XCTAssertLessThan(abs(pitch.cents),8)
        }
        XCTAssertNil(Pitch.detect(samples:Array(repeating:0,count:4096),rate:44100))
        XCTAssertNil(Pitch.detect(samples:[0,1,2],rate:0))
    }
}
