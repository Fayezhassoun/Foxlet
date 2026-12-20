import XCTest
import FoxletCore

final class UsageTests:XCTestCase {
    func testCodexTrustCheckIsSpecificToUserFileAndEvents() throws {
        let config = URL(fileURLWithPath:"/tmp/cli/hooks.json")
        var hooks:[[String:Any]] = ["userPromptSubmit","stop","interrupt"].map {
            ["source":"user","sourcePath":config.path,"eventName":$0,"trustStatus":"trusted","enabled":true]
        }
        func check() throws -> CodexHookCheck { try CodexHookCheck(result:["data":[["hooks":hooks]]],config:config) }
        XCTAssertTrue(try check().trusted)
        hooks[2]["trustStatus"] = "modified"
        XCTAssertTrue(try check().enabled)
        XCTAssertFalse(try check().trusted)
        hooks[2]["trustStatus"] = "trusted"
        hooks[1]["enabled"] = false
        XCTAssertFalse(try check().enabled)
        XCTAssertFalse(try check().trusted)
        hooks[1]["source"] = "project"
        XCTAssertThrowsError(try check())
        hooks[1]["source"] = "user"
        hooks[0]["sourcePath"] = "/other/hooks.json"
        XCTAssertThrowsError(try check())
    }
    func testCodexBucketIsPreferred() throws {
        let limits = try CodexLimits(result:[
            "rateLimits":["primary":["usedPercent":76]],
            "rateLimitsByLimitId":["codex":["primary":["usedPercent":23,"windowDurationMins":300,"resetsAt":1767234937],
                                               "secondary":["usedPercent":94,"windowDurationMins":10080]]]
        ])
        XCTAssertEqual(limits.summary,"5h 23% · 7d 94%")
        XCTAssertEqual(limits.windows.first?.resets,Date(timeIntervalSince1970:1767234937))
    }
    func testUsageWithoutWeeklyLimit() throws {
        let other = try CodexLimits(result:["rateLimits":["primary":["usedPercent":0,"windowDurationMins":15],"secondary":NSNull()]])
        XCTAssertEqual(other.summary,"15m 0%")
        let unlabelled = try CodexLimits(result:["rateLimits":["primary":["usedPercent":100]]])
        XCTAssertEqual(unlabelled.summary,"Primary 100%")
        XCTAssertNil(unlabelled.windows.first?.resets)
    }
    func testNoFabricatedReading() {
        for invalid:Any in [true,-3,101,NSNull(),"unknown"] {
            XCTAssertThrowsError(try CodexLimits(result:["rateLimits":["primary":["usedPercent":invalid]]]))
        }
        XCTAssertThrowsError(try CodexLimits(result:[:]))
    }
}
