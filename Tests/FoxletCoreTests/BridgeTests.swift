import XCTest
import Foundation
@testable import FoxletCore

final class BridgeTests: XCTestCase {
    let path = "/tmp/foxlet-test-\(UUID().uuidString)/s"
    override func tearDownWithError() throws {
        let url = URL(fileURLWithPath:path).deletingLastPathComponent()
        if FileManager.default.fileExists(atPath:url.path) { try FileManager.default.removeItem(at:url) }
    }
    private func parse(_ json:String, client:String = "Codex") throws -> AgentEvent {
        try AgentEvent.hook(data:Data(json.utf8),client:client)
    }
    func testStopIsStatusOnlyUntilEnabled() throws {
        let json = #"{"hook_event_name":"Stop","session_id":"fixture","stop_hook_active":false,"last_assistant_message":"private final message"}"#
        let reply = BridgeReply(.reply,text:"Use \"Blue\".\nThanks.")
        for client in ["Codex","Claude Code"] {
            let normal = try parse(json,client:client)
            XCTAssertEqual(normal.phase,.completed)
            XCTAssertFalse(normal.waits)
            XCTAssertTrue(normal.details.isEmpty)
            XCTAssertNil(reply.hookOutput(for:normal))
            let optIn = try AgentEvent.hook(data:Data(json.utf8),client:client,followUp:true)
            XCTAssertEqual(optIn.phase,.followUp)
            XCTAssertEqual(optIn.details,"private final message")
            XCTAssertTrue(optIn.waits)
            XCTAssertNil(BridgeReply(.allow).hookOutput(for:optIn))
            XCTAssertNil(BridgeReply(.deferToHost).hookOutput(for:optIn))
            XCTAssertNil(BridgeReply(.reply,text:"  ").hookOutput(for:optIn))
            XCTAssertNil(BridgeReply(.reply,text:String(repeating:"A",count:8001)).hookOutput(for:optIn))
            let result = try XCTUnwrap(reply.hookOutput(for:optIn))
            let output = try JSONSerialization.jsonObject(with:Data(result.utf8)) as? [String:String]
            XCTAssertEqual(output,["decision":"block","reason":reply.text])
        }
    }
    func testNoRepeatedContinuationOrSubagentFollowup() throws {
        for json in [
            #"{"hook_event_name":"Stop","stop_hook_active":true}"#,
            #"{"hook_event_name":"SubagentStop","stop_hook_active":false}"#,
            #"{"hook_event_name":"Stop"}"#
        ] {
            let e = try AgentEvent.hook(data:Data(json.utf8),client:"Codex",followUp:true)
            XCTAssertFalse(e.waits)
            XCTAssertNil(BridgeReply(.reply,text:"More").hookOutput(for:e))
        }
        for status in ["completed","aborted","error"] {
            for count in 0...1 {
                let json = #"{"hook_event_name":"stop","status":"\#(status)","loop_count":\#(count)}"#
                let e = try AgentEvent.hook(data:Data(json.utf8),client:"Cursor",followUp:true)
                XCTAssertEqual(e.waits,status == "completed" && count == 0)
                let result = BridgeReply(.reply,text:"More").hookOutput(for:e)
                if e.waits { XCTAssertTrue(result?.contains("followup_message") == true) }
                else { XCTAssertNil(result) }
            }
        }
    }
    func testAntigravityNativeStatusFields() throws {
        let json = #"{"hookEventName":"PostToolUse","conversationId":"abcdef","workspacePaths":["/workspace/Alpine"],"cwd":"","lastUserInput":"private","toolCall":{"name":"run_command","args":{"cmd":"private"}},"result":"private"}"#
        let e = try parse(json,client:"Antigravity")
        XCTAssertEqual(e.session,"abcdef")
        XCTAssertEqual(e.project,"Alpine")
        XCTAssertEqual(e.summary,"Finished run_command")
        XCTAssertFalse(e.waits)
        XCTAssertFalse(String(decoding:try JSONEncoder().encode(e),as:UTF8.self).contains("private"))
    }
    func testStatusExcludesPromptsCommandsAndPaths() throws {
        let raw = #"{"hook_event_name":"PreToolUse","session_id":"abc","tool_name":"Bash","cwd":"/private/example/project","prompt":"should never be included","tool_input":{"command":"echo private"}} "#
        let e = try parse(raw)
        XCTAssertEqual(e.phase,.running)
        XCTAssertEqual(e.client,"Codex")
        XCTAssertEqual(e.summary,"Bash")
        XCTAssertEqual(e.project,"project")
        XCTAssertEqual(e.session,"abc")
        XCTAssertTrue(e.details.isEmpty)
        let encoded = String(decoding:try JSONEncoder().encode(e),as:UTF8.self)
        XCTAssertFalse(encoded.contains("private"))
        XCTAssertNil(BridgeReply(.allow).hookOutput(for:e))
    }
    func testPermissionRequiresFullExplicitEvent() throws {
        let raw = #"{"hook_event_name":"PermissionRequest","session_id":"abc","tool_name":"Bash","cwd":"/tmp/test","tool_input":{"command":"echo test","description":"Example"}} "#
        for client in ["Codex","Claude Code"] {
            let e = try parse(raw,client:client)
            XCTAssertTrue(e.waits)
            XCTAssertTrue(e.details.contains("echo test"))
            XCTAssertTrue(e.details.contains("Example"))
            XCTAssertTrue(e.details.contains("/tmp/test"))
            XCTAssertNil(BridgeReply(.deferToHost).hookOutput(for:e))
            XCTAssertNil(BridgeReply(.received).hookOutput(for:e))
            XCTAssertNil(BridgeReply(.reply,text:"allow").hookOutput(for:e))
            for decision in [BridgeReply.Decision.allow,.deny] {
                let out = try XCTUnwrap(BridgeReply(decision).hookOutput(for:e))
                let obj = try JSONSerialization.jsonObject(with:Data(out.utf8)) as? [String:Any]
                let hook = obj?["hookSpecificOutput"] as? [String:Any]
                XCTAssertEqual(hook?["hookEventName"] as? String,"PermissionRequest")
                XCTAssertEqual((hook?["decision"] as? [String:String])?["behavior"],decision.rawValue)
            }
        }
        XCTAssertThrowsError(try parse(raw,client:"Cursor"))
        XCTAssertThrowsError(try parse(#"{"hook_event_name":"PermissionRequest"}"#))
        XCTAssertThrowsError(try parse(raw.replacingOccurrences(of:"echo test",with:String(repeating:"x",count:25000))))
        XCTAssertThrowsError(try parse(raw.replacingOccurrences(of:"echo test",with:"echo\u{202e}test")))
    }
    func testThirdPartyEvents() throws {
        let e = try parse(#"{"hook_event_name":"stop","conversation_id":"uuid","workspace_roots":["/tmp/demo"]}"#,client:"Cursor")
        XCTAssertEqual(e.phase,.completed)
        XCTAssertEqual(e.project,"demo")
        XCTAssertFalse(e.waits)
        XCTAssertEqual(e.session,"uuid")
        XCTAssertThrowsError(try parse("garbage"))
    }
    func testRoundTripAndDuplicateListener() async throws {
        let listener = BridgeListener(path:path)
        try listener.start { e,reply in
            XCTAssertEqual(e.summary,"What name?")
            reply(BridgeReply(.reply,text:"Cedar"))
            reply(BridgeReply(.deny))
        }
        defer { listener.stop() }
        XCTAssertThrowsError(try BridgeListener(path:path).start { _,_ in XCTFail() })
        let event = AgentEvent(client:"Terminal",session:"abc",project:"project",phase:.question,summary:"What name?",details:"What name?")
        let response = try BridgeSocket.request(event,at:path)
        XCTAssertEqual(response.decision,.reply)
        XCTAssertEqual(response.text,"Cedar")
        let attrs = try FileManager.default.attributesOfItem(atPath:path)
        XCTAssertEqual((attrs[.posixPermissions] as? NSNumber)?.intValue,0o600)
        listener.stop()
        XCTAssertThrowsError(try BridgeSocket.request(event,at:path))
    }
    func testRejectedPeers() async throws {
        let wrong = URL(fileURLWithPath:"/invalid/foxlet-peer")
        let listener = BridgeListener(path:path,expectedHelper:wrong)
        try listener.start { _,_ in XCTFail("Untrusted client reached handler") }
        defer { listener.stop() }
        let event = AgentEvent(client:"Terminal",session:"test",project:"project",phase:.running,summary:"Checking")
        XCTAssertThrowsError(try BridgeSocket.request(event,at:path))
        XCTAssertThrowsError(try BridgeSocket.request(event,at:path,expectedApp:wrong))
    }
    func testSocketCannotReplaceFileOrFollowSymlink() throws {
        let folder = URL(fileURLWithPath:path).deletingLastPathComponent()
        try StorePaths.privateDirectory(folder)
        let regular = folder.appendingPathComponent("file")
        try StorePaths.write(Data("unchanged".utf8),to:regular)
        try FileManager.default.createSymbolicLink(at:URL(fileURLWithPath:path),withDestinationURL:regular)
        XCTAssertThrowsError(try BridgeListener(path:path).start { _,_ in XCTFail() })
        XCTAssertEqual(try String(contentsOf:regular,encoding:.utf8),"unchanged")
    }
    func testOversizedSocketPathIsRejected() {
        let long = "/tmp/foxlet-test-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath:long) }
        XCTAssertThrowsError(try BridgeListener(path:long+"/"+String(repeating:"x",count:150)).start { _,_ in XCTFail() })
    }
    func testConcurrentEventsKeepSeparateReplies() async throws {
        let listener = BridgeListener(path:path)
        try listener.start { event,reply in reply(BridgeReply(.reply,text:event.summary)) }
        defer { listener.stop() }
        let endpoint = path
        let results = try await withThrowingTaskGroup(of:String.self) { g -> [String] in
            for i in 1...8 {
                g.addTask {
                    let e = AgentEvent(client:"Terminal",session:"\(i)",project:"Project",phase:.question,summary:"Question \(i)")
                    return try BridgeSocket.request(e,at:endpoint).text
                }
            }
            var replies:[String] = []
            for try await reply in g { replies.append(reply) }
            return replies
        }
        XCTAssertEqual(Set(results),Set((1...8).map { "Question \($0)" }))
    }
}
