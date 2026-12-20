import SwiftUI
import Foundation
import Darwin
import FoxletCore

/// A one-shot stdio client. No login, token read, thread or task endpoints.
enum CodexUsageClient {
    static let candidates = [
        "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
        "/Applications/Codex.app/Contents/Resources/codex",
        "/opt/homebrew/bin/codex","/usr/local/bin/codex"
    ]
    static var installed:URL? {
        candidates.first(where:FileManager.default.isExecutableFile(atPath:)).map { URL(fileURLWithPath:$0) }
    }
    static func read(from executable:URL,timeout:Double = 12) throws -> CodexLimits {
        try CodexLimits(result:request(from:executable,timeout:timeout,limits:true))
    }
    static func checkHooks(from executable:URL,config:URL,timeout:Double = 10) throws -> CodexHookCheck {
        let value = try request(from:executable,timeout:timeout,limits:false)
        return try CodexHookCheck(result:value,config:config)
    }
    private static func request(from executable:URL,timeout:Double,limits:Bool) throws -> [String:Any] {
        let failure = ToolError(limits ? "Could not read usage. Check that the local Codex CLI is signed in to ChatGPT and supports the app server." : "Could not check the hooks. Review them in Codex with /hooks.")
        var sockets:[Int32] = [-1,-1]
        guard socketpair(AF_UNIX,SOCK_STREAM,0,&sockets) == 0 else { throw failure }
        let parent = FileHandle(fileDescriptor:sockets[0],closeOnDealloc:true)
        let child = FileHandle(fileDescriptor:sockets[1],closeOnDealloc:true)
        defer { try? parent.close(); try? child.close() }
        var yes:Int32 = 1
        guard setsockopt(parent.fileDescriptor,SOL_SOCKET,SO_NOSIGPIPE,&yes,socklen_t(MemoryLayout<Int32>.size)) == 0 else { throw failure }
        _ = fcntl(parent.fileDescriptor,F_SETFD,FD_CLOEXEC)
        let output = Pipe()
        let process = Process()
        process.executableURL = executable
        process.arguments = ["app-server","--listen","stdio://"]
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        process.environment = [
            "PATH":"/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin",
            "HOME":FileManager.default.homeDirectoryForCurrentUser.path,"TMPDIR":NSTemporaryDirectory(),"LANG":"en_US.UTF-8"
        ]
        process.standardOutput = output
        process.standardInput = child
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { throw failure }
        try? child.close()
        defer {
            _ = shutdown(parent.fileDescriptor,SHUT_WR)
            try? output.fileHandleForReading.close()
            if process.isRunning { process.terminate() }
        }
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        var buffer = Data()
        let fd = output.fileHandleForReading.fileDescriptor
        func send(_ line:String) throws {
            do { try parent.write(contentsOf:Data((line+"\n").utf8)) } catch { throw failure }
        }
        func reply(_ id:Int) throws -> [String:Any] {
            while ProcessInfo.processInfo.systemUptime < deadline {
                try Task.checkCancellation()
                if let newline = buffer.firstIndex(of:10) {
                    let bytes = buffer.prefix(upTo:newline)
                    buffer.removeSubrange(...newline)
                    guard let obj = (try? JSONSerialization.jsonObject(with:bytes)) as? [String:Any],
                          obj["id"] as? Int == id, obj["method"] == nil else { continue }
                    guard let result = obj["result"] as? [String:Any], obj["error"] == nil else { throw failure }
                    return result
                }
                var item = pollfd(fd:fd,events:Int16(POLLIN),revents:0)
                let ready = poll(&item,1,100)
                if ready == 0 || (ready < 0 && errno == EINTR) { continue }
                guard ready > 0 else { throw failure }
                var bytes = [UInt8](repeating:0,count:16384)
                let n = Darwin.read(fd,&bytes,bytes.count)
                guard n > 0, buffer.count+n <= 2_097_152 else { throw failure }
                buffer.append(contentsOf:bytes[..<n])
            }
            throw ToolError("Codex did not respond in time. Try again later.")
        }
        try send(#"{"method":"initialize","id":1,"params":{"clientInfo":{"name":"foxlet","title":"Foxlet","version":"1.3.0"}}}"#)
        _ = try reply(1)
        try send(#"{"method":"initialized","params":{}}"#)
        try send(limits ? #"{"method":"account/rateLimits/read","id":2}"# : #"{"method":"hooks/list","params":{"cwds":[]},"id":2}"#)
        return try reply(2)
    }
}

@Observable @MainActor
final class UsageState {
    var value:CodexLimits?
    var problem:String?
    var working = false
    @ObservationIgnored private var current:Task<CodexLimits,Error>?
    @ObservationIgnored private var identifier = UUID()
    func clear() {
        current?.cancel(); current = nil; identifier = UUID()
        value = nil; problem = nil; working = false
    }
    func update() {
        guard !working else { return }
        guard let executable = CodexUsageClient.installed else {
            problem = "Install the local Codex CLI or desktop app first."
            return
        }
        working = true; problem = nil
        let request = UUID()
        identifier = request
        let task = Task.detached(priority:.utility) { try CodexUsageClient.read(from:executable) }
        current = task
        Task { @MainActor in
            let result = await task.result
            guard identifier == request else { return }
            working = false
            current = nil
            switch result {
            case .success(let limits): value = limits
            case .failure(let error): problem = error.localizedDescription
            }
        }
    }
}

struct UsageView:View {
    @Environment(Workspace.self) var app
    var state:UsageState { app.usage }
    var body:some View {
        Surface(16,tint:.minty) {
            HStack(spacing:24) {
                VStack(alignment:.leading,spacing:10) {
                    SectionLabel("Codex usage","gauge.with.dots.needle.67percent",color:.minty)
                    Text("Ask your installed Codex CLI for a one-time reading. It uses its signed-in account and may contact OpenAI.")
                        .font(.ui(12.5,.regular)).foregroundStyle(Color.subtle).fixedSize(horizontal:false,vertical:true)
                    Text("Only the usage summary stays in memory. There is no background polling.")
                        .font(.ui(11.5,.regular)).foregroundStyle(Color.subtle).fixedSize(horizontal:false,vertical:true)
                    Spacer(minLength:0)
                    HStack {
                        ActionButton(state.working ? "Reading…" : (state.value == nil ? "Read limits" : "Refresh"),"arrow.clockwise",tint:.minty,small:true) {
                            state.update()
                        }.disabled(state.working || app.isolated)
                        if state.working || state.value != nil { ActionButton(state.working ? "Cancel" : "Clear",small:true) { state.clear() } }
                    }
                }.frame(width:250)
                Divider()
                VStack(alignment:.leading,spacing:12) {
                    if let limits = state.value {
                        ForEach(limits.windows.indices,id:\.self) { i in
                            let window = limits.windows[i]
                            VStack(alignment:.leading,spacing:6) {
                                HStack {
                                    Text(window.name + " window").font(.rounded(14,.bold))
                                    Spacer()
                                    Text("\(window.used)% used").monospacedDigit()
                                }
                                ProgressView(value:Double(window.used),total:100).tint(window.used >= 85 ? Color.rose : .minty)
                                if let date = window.resets {
                                    Text("Resets " + date.formatted(.dateTime.weekday().hour().minute()))
                                        .font(.ui(11)).foregroundStyle(Color.subtle)
                                }
                            }
                        }
                        if state.problem == nil {
                            Text("Read " + limits.date.formatted(date:.abbreviated,time:.shortened)).font(.ui(11.5)).foregroundStyle(Color.subtle)
                        }
                    } else if state.working { ProgressView().frame(maxWidth:.infinity) }
                    else if state.problem == nil {
                        PromptView("chart.bar","No reading yet","Available windows depend on your Codex plan.",tint:.minty)
                    }
                    if let error = state.problem { Text(error).font(.ui(12,.regular)).foregroundStyle(Color.rose).lineLimit(4) }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
        }
    }
}
