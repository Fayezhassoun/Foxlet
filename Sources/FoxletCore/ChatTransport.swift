import Foundation
import Darwin

/// A single, user-initiated turn. Call on a worker task, never on the main queue.
/// Prompts are written directly to stdin. No shell, clipboard, log, or prompt file.
public enum ChatTransport {
    public static let timeout:TimeInterval = 180
    public static func run(_ request:ChatRequest,home:URL = FileManager.default.homeDirectoryForCurrentUser,
                           timeout:TimeInterval = timeout,
                           onText:@escaping @Sendable(String)->Void = { _ in }) throws -> ChatAnswer {
        let process = Process()
        let fm = FileManager.default
        let unavailable = ToolError("Couldn’t open the \(request.route.service) client. \(request.route.installHint)")
        guard fm.isExecutableFile(atPath:request.executable.path) else { throw unavailable }
        try Task.checkCancellation()
        // Each route has a dedicated local work folder, separate from the user's projects.
        for directory in [request.folder.deletingLastPathComponent(),request.folder] {
            try StorePaths.privateDirectory(directory)
            var info = stat()
            guard lstat(directory.path,&info) == 0,info.st_uid == geteuid(),
                  info.st_mode & S_IFMT == S_IFDIR, info.st_mode & 0o077 == 0 else {
                throw ToolError("Foxlet’s chat workspace is unavailable. Check its folder permissions.")
            }
        }
        let output = Pipe(), errors = Pipe()
        var input:[Int32] = [-1,-1]
        guard socketpair(AF_UNIX,SOCK_STREAM,0,&input) == 0 else { throw unavailable }
        let sender = FileHandle(fileDescriptor:input[0],closeOnDealloc:true)
        let receiver = FileHandle(fileDescriptor:input[1],closeOnDealloc:true)
        let out = output.fileHandleForReading, err = errors.fileHandleForReading
        defer {
            try? sender.close(); try? receiver.close()
            try? out.close(); try? err.close()
        }
        let fd = sender.fileDescriptor
        var yes:Int32 = 1
        guard setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&yes,socklen_t(MemoryLayout<Int32>.size)) == 0 else { throw unavailable }
        for item in [fd,out.fileDescriptor,err.fileDescriptor] {
            guard fcntl(item,F_SETFD,FD_CLOEXEC) == 0,
                  fcntl(item,F_SETFL,fcntl(item,F_GETFL)|O_NONBLOCK) == 0 else { throw unavailable }
        }
        // Do not leak credentials, debug options, proxy variables, an enclosing
        // agent session, or executable search paths from the host into a client.
        process.environment = [
            "PATH":"/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin:\(home.path)/.local/bin",
            "HOME":home.path,"USER":NSUserName(),"LOGNAME":NSUserName(),
            "TMPDIR":NSTemporaryDirectory(),"LANG":"en_US.UTF-8","TERM":"dumb","NO_COLOR":"1",
            "SHELL":"/bin/zsh"
        ]
        process.executableURL = request.executable
        process.currentDirectoryURL = request.folder
        process.arguments = request.arguments
        process.standardOutput = output
        process.standardError = errors
        process.standardInput = receiver
        try Task.checkCancellation()
        do { try process.run() } catch { throw unavailable }
        try? receiver.close()
        try? output.fileHandleForWriting.close()
        try? errors.fileHandleForWriting.close()
        defer {
            if process.isRunning {
                // Stop only this owned child. Never signal other clients or the shared gateway.
                let pid = process.processIdentifier
                if pid > 1 {
                    _ = Darwin.kill(pid,SIGINT)
                    for _ in 0..<12 where process.isRunning { usleep(20_000) }
                    if process.isRunning { process.terminate() }
                    for _ in 0..<15 where process.isRunning { usleep(20_000) }
                    if process.isRunning { _ = Darwin.kill(pid,SIGKILL) }
                }
            }
        }
        var files = [pollfd(fd:fd,events:Int16(POLLOUT),revents:0),
                     pollfd(fd:out.fileDescriptor,events:Int16(POLLIN),revents:0),
                     pollfd(fd:err.fileDescriptor,events:Int16(POLLIN),revents:0)]
        var decoder = ChatDecoder(route:request.route,session:request.expectedID)
        var lines = Data(), diagnostics = Data(), bytes = [UInt8](repeating:0,count:32768)
        var sent = 0, lastText = "", lastUpdate = 0.0, exited:Double?
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        func closeInput() {
            if files[0].fd != -1 { _ = shutdown(fd,SHUT_WR); files[0].fd = -1 }
        }
        while true {
            try Task.checkCancellation()
            let now = ProcessInfo.processInfo.systemUptime
            if now > deadline {
                throw ToolError("\(request.route.service) took too long to reply. Check the original app before resending.")
            }
            if !process.isRunning {
                if exited == nil { exited = now }
                // A background child may have inherited a pipe. Drain final records
                // without waiting indefinitely for a whole process tree to exit.
                if (files[1].fd < 0 && files[2].fd < 0) || now - (exited ?? now) > 0.75 { break }
            }
            let ready = poll(&files,3,55)
            if ready < 0 {
                if errno == EINTR { continue }
                throw ToolError("The local client connection closed unexpectedly.")
            }
            if files[0].fd >= 0, files[0].revents != 0 {
                let n = request.input.withUnsafeBytes { p in
                    Darwin.send(fd,p.baseAddress!.advanced(by:sent),p.count-sent,0)
                }
                if n > 0 { sent += n }
                else if n == 0 || (errno != EAGAIN && errno != EINTR) { closeInput() }
                if sent == request.input.count { closeInput() }
            }
            for i in [1,2] where files[i].fd >= 0 && files[i].revents != 0 {
                let n = Darwin.read(files[i].fd,&bytes,bytes.count)
                if n <= 0 {
                    if n == 0 || (errno != EAGAIN && errno != EINTR) { files[i].fd = -1 }
                    continue
                }
                if i == 2 {
                    diagnostics.append(contentsOf:bytes[..<n])
                    if diagnostics.count > 16_384 { diagnostics = Data(diagnostics.suffix(16_384)) }
                } else if request.route == .coding(.cursor) {
                    try decoder.consume(Data(bytes[..<n]))
                } else {
                    lines.append(contentsOf:bytes[..<n])
                    while let split = lines.firstIndex(of:10) {
                        try decoder.consume(Data(lines.prefix(upTo:split)))
                        lines.removeSubrange(...split)
                    }
                    guard lines.count <= 4_194_304 else { throw ToolError("The agent sent an oversized event.") }
                }
            }
            if now - lastUpdate > 0.065,!decoder.text.isEmpty,decoder.text != lastText {
                lastUpdate = now; lastText = decoder.text
                onText(lastText)
            }
        }
        try Task.checkCancellation()
        if !lines.isEmpty { try decoder.consume(lines) }
        let value = try decoder.finish(status:process.terminationStatus,diagnostic:diagnostics)
        guard sent == request.input.count else { throw ToolError("The client closed before it received your whole message.") }
        return value
    }
}
