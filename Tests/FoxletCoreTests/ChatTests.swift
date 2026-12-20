import XCTest
import Foundation
import Darwin
@testable import FoxletCore

final class ChatTests:XCTestCase {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Chat fixtures \(UUID().uuidString)")
    var exe:URL { dir.appendingPathComponent("fake client") }
    var workspace:URL { dir.appendingPathComponent("Chat Workspaces") }
    let fox = ChatRoute.hermes("default")
    let code = ChatRoute.coding(.codex)
    var routes:[ChatRoute] { [fox,.hermes("other-fox")] + AgentProvider.allCases.map { .coding($0) } }
    override func setUpWithError() throws { try StorePaths.privateDirectory(dir) }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at:dir) }
    func write(_ source:String,to path:URL? = nil) throws {
        let path = path ?? exe
        try StorePaths.privateDirectory(path.deletingLastPathComponent())
        try StorePaths.write(Data(("#!/bin/sh\nset -eu\n"+source+"\n").utf8),to:path)
        try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:path.path)
    }
    func request(_ route:ChatRoute,_ prompt:String = "hello",_ resume:String? = nil) throws -> ChatRequest {
        try ChatRequest(route:route,executable:exe,workspace:workspace,message:prompt,resume:resume)
    }
    func decode(_ route:ChatRoute,_ lines:[String],code:Int32 = 0,diagnostic:String = "") throws -> ChatAnswer {
        var decoder = ChatDecoder(route:route)
        for record in lines { try decoder.consume(Data(record.utf8)) }
        return try decoder.finish(status:code,diagnostic:Data(diagnostic.utf8))
    }
    func testInputNeverBecomesArgumentsOrWorkingDirectory() throws {
        let untrusted = "--resume last\n$(echo 'not a command') مرحبا “test” 👋 \\ "
        var folders = Set<URL>()
        for route in routes {
            let item = try request(route,untrusted)
            XCTAssertFalse(item.arguments.joined().contains("not a command"))
            XCTAssertFalse(item.arguments.contains("--resume"))
            XCTAssertEqual(item.folder.deletingLastPathComponent().path,workspace.path)
            XCTAssertTrue(folders.insert(item.folder).inserted)
            if route == .coding(.antigravity) {
                let root = try XCTUnwrap(try JSONSerialization.jsonObject(with:item.input) as? [String:Any])
                XCTAssertEqual(root["event"] as? String,"user")
                XCTAssertEqual((root["message"] as? [String:String])?["content"],untrusted)
                XCTAssertEqual(item.input.filter{ $0 == 10 }.count,1)
            } else { XCTAssertEqual(item.input,Data(untrusted.utf8)) }
            let followUp = try request(route,"next","abc-123.4_xyz")
            XCTAssertTrue(followUp.arguments.contains("abc-123.4_xyz"))
            XCTAssertEqual(followUp.expectedID,"abc-123.4_xyz")
            XCTAssertFalse(followUp.arguments.contains("--last"))
        }
        XCTAssertEqual(try request(fox).arguments,["--profile","default","chat","--oneshot","--query-file","-","--format","stream-json","--toolsets",""])
        XCTAssertEqual(try request(fox,"next","session-1").arguments,["--profile","default","chat","--oneshot","--query-file","-","--format","stream-json","--resume","session-1"])
        XCTAssertTrue(try request(.hermes("other-fox")).arguments.contains("other-fox"))
        XCTAssertEqual(try request(code,"next","id").arguments.suffix(3),["resume","id","-"])
        XCTAssertTrue(try request(code).arguments.contains("read-only"))
        XCTAssertTrue(try request(code).arguments.contains("--no-subagents"))
        XCTAssertTrue(try request(.coding(.claude)).arguments.contains("dontAsk"))
        XCTAssertTrue(try request(.coding(.antigravity)).arguments.contains("--sandbox"))
        let grok = try request(.coding(.cursor))
        XCTAssertNotNil(grok.expectedID.flatMap(UUID.init(uuidString:)))
        XCTAssertNotEqual(try request(.coding(.cursor)).expectedID,grok.expectedID)
    }
    func testBadRoutesSessionsAndLimits() throws {
        for id in ["",".","-","--resume","a b","a/b","latest","LAST","current","id\n","🔑",String(repeating:"x",count:181)] {
            XCTAssertThrowsError(try request(fox,"hello",id))
        }
        for id in ["../path","-profile","a b","new\nname",""] {
            XCTAssertThrowsError(try request(.hermes(id)))
        }
        for prompt in [" \n\t","","a\0b",String(repeating:"🙂",count:8193)] {
            XCTAssertThrowsError(try request(code,prompt))
        }
        XCTAssertEqual(try request(code,String(repeating:"a",count:32768)).input.count,ChatRoute.maxBytes)
    }
    func testDiscoveryNeverFallsThroughToInstalledSystemClientsInIsolation() throws {
        for route in routes { XCTAssertNil(route.installed(home:dir,base:dir,system:false)) }
        let privateGrok = dir.appendingPathComponent("Clients/grok")
        try write("exit 0",to:privateGrok)
        XCTAssertEqual(ChatRoute.coding(.cursor).installed(home:dir,base:dir,system:false),privateGrok)
        let root = dir.appendingPathComponent("Library/Application Support/Claude/claude-code")
        let older = root.appendingPathComponent("2.1.9/one/claude.app/Contents/MacOS/claude")
        let newer = root.appendingPathComponent("2.1.10/two/claude.app/Contents/MacOS/claude")
        try write("exit 0",to:older)
        try write("exit 0",to:newer)
        XCTAssertEqual(ChatRoute.coding(.claude).installed(home:dir,base:dir,system:false)?.path,newer.path)
    }
    func testHermesStreamsAndFinalReplacesDeltas() throws {
        var d = ChatDecoder(route:fox)
        for s in [#"{"type":"system","subtype":"init","session_id":""}"#,
                  #"{"type":"tool_use","input":"PRIVATE"}"#,
                  #"{"type":"text","text":"First"}"#,
                  #"{"type":"text","text":" draft"}"#,
                  #"{"type":"tool_result","output":"PRIVATE"}"#] { try d.consume(Data(s.utf8)) }
        XCTAssertEqual(d.text,"First draft")
        XCTAssertThrowsError(try d.finish(status:0))
        try d.consume(Data(#"{"type":"result","exit_code":0,"session_id":"local_123","text":"Final 🦊"}"#.utf8))
        XCTAssertEqual(try d.finish(status:0),ChatAnswer(text:"Final 🦊",session:"local_123"))
    }
    func testCodexOnlyFinalAssistantMessage() throws {
        let answer = try decode(code,[
            "unstructured stderr",
            #"{"type":"thread.started","thread_id":"thread-fixture"}"#,
            #"{"type":"error","message":"reconnecting"}"#,
            #"{"type":"item.completed","item":{"type":"command_execution","aggregated_output":"PRIVATE"}}"#,
            #"{"type":"item.completed","item":{"type":"reasoning","text":"PRIVATE"}}"#,
            #"{"type":"item.completed","item":{"type":"agent_message","phase":"commentary","text":"PRIVATE"}}"#,
            #"{"type":"item.completed","item":{"type":"agent_message","phase":"final_answer","text":"OK"}}"#,
            #"{"type":"turn.completed","usage":{"input_tokens":10}}"#,
            #"{"type":"item.completed","item":{"type":"agent_message","text":"after"}}"#])
        XCTAssertEqual(answer,ChatAnswer(text:"OK",session:"thread-fixture"))
        XCTAssertThrowsError(try decode(code,[#"{"type":"item.completed","item":{"type":"agent_message","text":"partial"}}"#]))
    }
    func testClaudeFiltersAndFinalResult() throws {
        var d = ChatDecoder(route:.coding(.claude))
        for s in [#"{"type":"stream_event","event":{"type":"message_start"}}"#,
                  #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"thinking_delta","thinking":"private"}}}"#,
                  #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"OK"}}}"#] {
            try d.consume(Data(s.utf8))
        }
        XCTAssertEqual(d.text,"OK")
        try d.consume(Data(#"{"type":"assistant","message":{"content":[{"type":"thinking","text":"private"},{"type":"text","text":"Rendered"}]}}"#.utf8))
        XCTAssertEqual(d.text,"Rendered")
        try d.consume(Data(#"{"type":"result","subtype":"success","result":"Result","session_id":"abc"}"#.utf8))
        XCTAssertEqual(try d.finish(status:0),ChatAnswer(text:"Result",session:"abc"))
        XCTAssertThrowsError(try decode(.coding(.claude),[#"{"type":"result","is_error":true,"result":"fail"}"#]))
    }
    func testAntigravityAndGrok() throws {
        let answer = try decode(.coding(.antigravity),[
            #"{"event":"step_update","step_update":{"text_delta":"Part"}}"#,
            #"{"event":"result","result":{"response":"Done","conversation_id":"ag123","status":"COMPLETED"}}"#])
        XCTAssertEqual(answer,ChatAnswer(text:"Done",session:"ag123"))
        XCTAssertThrowsError(try decode(.coding(.antigravity),[#"{ "event":"result","result":{"response":"private","status":"ERROR"}}"#]))
        var plain = ChatDecoder(route:.coding(.cursor),session:"grok-123")
        for b in "A\n🦊B".utf8 { try plain.consume(Data([b])) }
        XCTAssertEqual(try plain.finish(status:0),ChatAnswer(text:"A\n🦊B",session:"grok-123"))
        XCTAssertThrowsError(try decode(.coding(.cursor),["Error: unauthorized"]))
    }
    func testErrorsAreActionableAndRedacted() throws {
        XCTAssertThrowsError(try decode(fox,[#"{"type":"result","exit_code":2,"error":"Unsupported gateway CLI options: --no-restore-cwd"}"#],code:2)) {
            XCTAssertTrue($0.localizedDescription.contains("option"))
            XCTAssertFalse($0.localizedDescription.contains("connection"))
        }
        XCTAssertEqual(try decode(fox,[#"{"type":"result","session_id":"x1","exit_code":0,"error":"","text":"OK"}"#]).text,"OK")
        for (detail,expected) in [("401 Login required","Sign in"),("429 quota","limit"),("timeout","connection"),
                                  ("session not found","new chat"),("approval required","permission"),
                                  ("unknown option","version"),("boom","exit 1")] {
            XCTAssertThrowsError(try decode(code,[#"{"type":"turn.failed","error":{"message":"PRIVATE"}}"#],code:1,diagnostic:detail+" TEXT_NOT_FOR_UI")) {
                XCTAssertTrue($0.localizedDescription.contains(expected),$0.localizedDescription)
                XCTAssertFalse($0.localizedDescription.contains("PRIVATE"))
                XCTAssertFalse($0.localizedDescription.contains("TEXT_NOT_FOR_UI"))
            }
        }
        XCTAssertThrowsError(try decode(fox,[#"{"type":"result","exit_code":1,"text":"not a reply","error":"private"}"#]))
    }

    func testProcessConsumesStdinHandlesStderrAndNoFinalNewline() throws {
        try write(#"""
        test "$2" = "default"
        test "$(basename "$PWD")" = "hermes-default"
        test "$(cat)" = "مرحبا 👋
        'literal input'" || exit 4
        /usr/bin/yes "discard me" | /usr/bin/head -c 100000 >&2
        printf '%s\n' "garbage ignored" '{"type":"text","text":"partial"}'
        printf '%s' '{"type":"result","exit_code":0,"session_id":"fixture-id","text":"Hello 👋"}'
        """#)
        let req = try request(fox,"مرحبا 👋\n'literal input'")
        let result = try ChatTransport.run(req,home:dir,timeout:4)
        XCTAssertEqual(result,ChatAnswer(text:"Hello 👋",session:"fixture-id"))
        for directory in [workspace,req.folder] {
            let attributes = try FileManager.default.attributesOfItem(atPath:directory.path)
            XCTAssertEqual(attributes[.posixPermissions] as? Int,0o700)
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath:req.folder.path),[])
    }
    func testPromptFileUsesOnlyStdin() throws {
        try write(#"""
        test "$1" = "--prompt-file" && test "$2" = "/dev/stdin"
        cat "$2"
        """#)
        let msg = "hi\n🦊🙂 '$PATH' --danger"
        let req = try request(.coding(.cursor),msg)
        let reply = try ChatTransport.run(req,home:dir,timeout:3)
        XCTAssertEqual(reply,ChatAnswer(text:msg,session:req.expectedID))
    }
    func testFullPromptAndReplyStreaming() throws {
        try write(#"""
        bytes="$(wc -c | tr -d ' ')"
        test "$bytes" = 32768 || exit 7
        printf '%s\n' '{"type":"text","text":"Partial answer"}'
        sleep 0.1
        printf '%s\n' '{"type":"result","text":"Finished","session_id":"tty1","exit_code":0}'
        """#)
        let seen = expectation(description:"partial streamed")
        let answer = try ChatTransport.run(request(fox,String(repeating:"a",count:32768)),home:dir,timeout:3) {
            if $0 == "Partial answer" { seen.fulfill() }
        }
        wait(for:[seen],timeout:1)
        XCTAssertEqual(answer.text,"Finished")
    }
    func testUnsafeWorkspaceBlockedBeforeClientLaunch() throws {
        try write(#"echo 'client should not run'"#)
        let link = workspace
        try FileManager.default.createSymbolicLink(at:link,withDestinationURL:dir)
        XCTAssertThrowsError(try ChatTransport.run(request(code),home:dir,timeout:2))
        XCTAssertFalse(FileManager.default.fileExists(atPath:dir.appendingPathComponent("codex").path))
    }
    func testTimeoutAndClosedInputDoNotHangOrCrash() throws {
        try write("exec /bin/sleep 8")
        let start = Date()
        XCTAssertThrowsError(try ChatTransport.run(request(code),home:dir,timeout:0.16)) {
            XCTAssertTrue($0.localizedDescription.contains("too long"))
        }
        XCTAssertLessThan(Date().timeIntervalSince(start),3)
        try write("exec 0<&-\nexit 9")
        XCTAssertThrowsError(try ChatTransport.run(request(code,String(repeating:"z",count:32768)),home:dir,timeout:3))
    }
    func testCancellationClearsOwnedClient() async throws {
        try write("exec /bin/sleep 8")
        let req = try request(code), home = dir
        let child = Task.detached { try ChatTransport.run(req,home:home,timeout:3) }
        try await Task.sleep(for:.milliseconds(120))
        child.cancel()
        switch await child.result {
        case .success: XCTFail("Cancelled run published a reply")
        case .failure(let e): XCTAssertTrue(e is CancellationError)
        }
    }
}
