import XCTest
import Foundation
import Darwin
@testable import FoxletCore

final class ConnectionTests:XCTestCase {
    let dir = URL(fileURLWithPath:"/tmp/fox-\(UUID().uuidString.prefix(9))",isDirectory:true)
    var store:ConnectionStore {
        ConnectionStore(base:dir.appendingPathComponent("Foxlet"),home:dir,
                        helper:dir.appendingPathComponent("Fox's app/foxlet-bridge").path)
    }
    override func setUpWithError() throws {
        for p in AgentProvider.allCases {
            try StorePaths.privateDirectory(store.configurationURL(p).deletingLastPathComponent())
        }
        let helper = URL(fileURLWithPath:store.helper)
        try StorePaths.privateDirectory(helper.deletingLastPathComponent())
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to:helper)
        try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:helper.path)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at:dir) }
    func mode(_ url:URL) throws -> Int { try XCTUnwrap(FileManager.default.attributesOfItem(atPath:url.path)[.posixPermissions] as? Int) }
    func testCleanSetupIsReversibleAndIdempotent() throws {
        XCTAssertEqual(try store.load().count,0)
        for provider in AgentProvider.allCases {
            let url = store.configurationURL(provider)
            let first = try store.set(provider,enabled:true)
            let raw = try Data(contentsOf:url)
            XCTAssertTrue(store.installed(try XCTUnwrap(first.clients.last)))
            let text = String(decoding:raw,as:UTF8.self)
            XCTAssertFalse(text.contains("PermissionRequest") || text.contains("ToolUse"))
            XCTAssertFalse(text.contains("--approval") || text.contains("--follow-up"))
            XCTAssertTrue(text.contains("Fox'\\\\''s app"))
            XCTAssertEqual(try mode(url),0o600)
            XCTAssertEqual(try store.set(provider,enabled:true),first)
            XCTAssertEqual(try Data(contentsOf:url),raw)
        }
        XCTAssertEqual(try mode(store.file),0o600)
        XCTAssertEqual(try store.load().count,4)
        for provider in AgentProvider.allCases {
            _ = try store.set(provider,enabled:false)
            XCTAssertFalse(FileManager.default.fileExists(atPath:store.configurationURL(provider).path))
            _ = try store.set(provider,enabled:false)
        }
        XCTAssertEqual(try store.load().count,0)
    }
    func testPreservesOtherHooksAndExactBackup() throws {
        let config = store.configurationURL(.claude)
        let raw = Data(#"{"setting":{"kept":[false,42,"persist"]},"hooks":{"Stop":[{"hooks":[{"type":"command","command":"other"}]}]}}"#.utf8)
        try raw.write(to:config)
        try FileManager.default.setAttributes([.posixPermissions:0o640],ofItemAtPath:config.path)
        let receipt = try store.set(.claude,enabled:true)
        XCTAssertEqual(try mode(config),0o640)
        let copy = store.backupFile(try XCTUnwrap(receipt.clients.first?.backup))
        XCTAssertEqual(try mode(copy),0o600)
        XCTAssertEqual(try mode(store.backups),0o700)
        XCTAssertEqual(try Data(contentsOf:copy),raw)
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:config)) as? [String:Any])
        let hooks = try XCTUnwrap(obj["hooks"] as? [String:[Any]])
        XCTAssertEqual(hooks["Stop"]?.count,2)
        XCTAssertNotNil(obj["setting"])
        XCTAssertFalse(String(decoding:try Data(contentsOf:store.file),as:UTF8.self).contains("persist"))
        _ = try store.set(.claude,enabled:false)
        XCTAssertEqual(try Data(contentsOf:config),raw)
        XCTAssertEqual(try mode(config),0o640)
    }
    func testUninstallKeepsFutureSettingsAndThirdPartyHook() throws {
        let url = store.configurationURL(.codex)
        _ = try store.set(.codex,enabled:true)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:url)) as? [String:Any])
        object["newKey"] = "untouched"
        var hooks = try XCTUnwrap(object["hooks"] as? [String:[[String:Any]]])
        let other = ["hooks":[["type":"command","command":"other"]]]
        hooks["Stop"]?.append(other)
        object["hooks"] = hooks
        try JSONSerialization.data(withJSONObject:object).write(to:url)
        _ = try store.set(.codex,enabled:false)
        let current = try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:url)) as? NSDictionary)
        XCTAssertTrue(current.isEqual(to:["newKey":"untouched","hooks":["Stop":[other]]] as [String:Any]))
    }
    func testExistingInstalledHooksAreNeverClaimed() throws {
        for p in AgentProvider.allCases {
            let data = Data(p.configuration(binary:store.helper).utf8)
            let url = store.configurationURL(p)
            try data.write(to:url)
            let saved = try store.set(p,enabled:true)
            XCTAssertEqual(saved.clients.first?.inserted,[])
            _ = try store.set(p,enabled:false)
            XCTAssertEqual(try Data(contentsOf:url),data)
        }
    }
    func testNonstandardDisabledAndLinkedFilesRemainUntouched() throws {
        let url = store.configurationURL(.claude)
        for value in ["{","[]",#"{"disableAllHooks":true}"#,#"{"hooks":"unrecognized"}"#,
                      #"{"hooks":{"Stop":[{"hooks":[{"command":"foxlet-bridge hook claude --follow-up"}]}]}}"#] {
            let data = Data(value.utf8)
            try data.write(to:url)
            XCTAssertThrowsError(try store.set(.claude,enabled:true))
            XCTAssertEqual(try Data(contentsOf:url),data)
        }
        try FileManager.default.createSymbolicLink(at:store.configurationURL(.cursor),withDestinationURL:url)
        XCTAssertThrowsError(try store.set(.cursor,enabled:true))
        XCTAssertFalse(FileManager.default.fileExists(atPath:store.file.path))
    }
    func testProfileSelectionAndSafeDisplayLabels() throws {
        let profiles = [HermesProfile(id:"default",alias:"Fox"),HermesProfile(id:"project-two")]
        let roster = try store.setHermes(profiles)
        XCTAssertEqual(roster.hermes.map(\.name),["Fox","Project Two"])
        XCTAssertEqual(try store.load(),roster)
        XCTAssertEqual(HermesProfile(id:"default",alias:"\u{202E}fake").name,"Hermes")
        for bad in ["","../etc",".deleted","/path","a:b","two words","-x",String(repeating:"x",count:80)] {
            XCTAssertThrowsError(try store.setHermes([HermesProfile(id:bad)]))
        }
        XCTAssertThrowsError(try store.setHermes(profiles+profiles))
        XCTAssertEqual(try store.load(),roster)
        XCTAssertThrowsError(try HermesGateway(home:dir).snapshot())
    }
    func testHermesPayloadIsScopedAndRedacted() throws {
        let raw = #"{"ok":true,"protocol":1,"result":{"pid":44,"profile":"one","active_agents":2,"active_work":[{"session":"private","waiting_for_user":true},{"current_tool":"private"}]}}"#
        let response = try JSONDecoder().decode(HermesGateway.Response.self,from:Data(raw.utf8))
        let reading = try response.activity(profile:"one",pid:44)
        XCTAssertEqual(reading.running,1)
        XCTAssertEqual(reading.waiting,1)
        XCTAssertFalse(String(describing:response).contains("private"))
        XCTAssertThrowsError(try response.activity(profile:"two",pid:44))
        XCTAssertThrowsError(try response.activity(profile:"one",pid:43))
        let request = try XCTUnwrap(JSONSerialization.jsonObject(with:JSONEncoder().encode(HermesGateway.Request("one"))) as? NSDictionary)
        XCTAssertTrue(request.isEqual(to:["id":1,"protocol":1,"verb":"active-work","params":["profile":"one"]] as [String:Any]))
    }
    func testReadOnlyGatewayEndToEnd() throws {
        let gateway = HermesGateway(home:dir)
        try StorePaths.privateDirectory(gateway.root)
        let path = gateway.root.appendingPathComponent("gateway.sock").path
        let server = socket(AF_UNIX,SOCK_STREAM,0)
        XCTAssertGreaterThanOrEqual(server,0)
        defer { close(server) }
        XCTAssertEqual(try BridgeSocket.address(path) { Darwin.bind(server,$0,$1) },0)
        XCTAssertEqual(chmod(path,0o600),0)
        XCTAssertEqual(listen(server,4),0)
        let state = gateway.root.appendingPathComponent("gateway_state.json")
        let info:[String:Any] = ["pid":getpid(),"gateway_state":"running","served_profiles":["one",".deleted","two"],"active_agents":1]
        try JSONSerialization.data(withJSONObject:info).write(to:state)
        let done = expectation(description:"gateway replied")
        DispatchQueue.global().async {
            defer { done.fulfill() }
            for name in ["one","two"] {
                var socketRead = pollfd(fd:server,events:Int16(POLLIN),revents:0)
                guard poll(&socketRead,1,2000) == 1 else { XCTFail("No request"); return }
                let fd = accept(server,nil,nil)
                guard fd >= 0 else { XCTFail("No client"); return }
                defer { close(fd) }
                BridgeSocket.configure(fd,timeout:1)
                var buffer = [UInt8](repeating:0,count:1024)
                let n = Darwin.read(fd,&buffer,buffer.count)
                guard n > 0 else { XCTFail("No request body"); return }
                let request = try? JSONSerialization.jsonObject(with:Data(buffer.prefix(n))) as? [String:Any]
                XCTAssertEqual(request?["verb"] as? String,"active-work")
                XCTAssertEqual(request?["params"] as? [String:String],["profile":name])
                let work = name == "one" ? [["waiting_for_user":true]] : []
                let data:[String:Any] = ["ok":true,"protocol":1,"result":["pid":getpid(),"profile":name,"active_agents":work.count,"active_work":work] as [String:Any]]
                if var bytes = try? JSONSerialization.data(withJSONObject:data) {
                    bytes.append(10)
                    _ = bytes.withUnsafeBytes { Darwin.write(fd,$0.baseAddress,bytes.count) }
                }
            }
        }
        let reading = try gateway.snapshot()
        wait(for:[done],timeout:3)
        XCTAssertEqual(reading.names,["one","two"])
        XCTAssertEqual(reading.active["one"]?.waiting,1)
        XCTAssertEqual(reading.active["two"]?.label,"Online")
        XCTAssertEqual(chmod(path,0o666),0)
        XCTAssertThrowsError(try gateway.snapshot())
    }
}
