import Foundation
import Darwin

/// 运行一个外部命令并返回标准输出，在后台队列上同步调用。
/// 管道读取不会无界阻塞：超时后先 SIGTERM，宽限 1 秒后升级 SIGKILL，最后兜底关闭读端解除阻塞。
enum Shell {
    static func run(_ launchPath: String, _ arguments: [String], timeout: TimeInterval = 3) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        var env = ProcessInfo.processInfo.environment
        env["LC_ALL"] = "C"
        env["LANG"] = "C"
        env["TERM"] = "dumb"
        process.environment = env
        do {
            try process.run()
        } catch {
            return nil
        }

        let readHandle = pipe.fileHandleForReading
        let lock = NSLock()
        var buffer = Data()
        let eof = DispatchSemaphore(value: 0)
        readHandle.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                eof.signal()
            } else {
                lock.lock()
                buffer.append(chunk)
                lock.unlock()
            }
        }

        // 等待管道 EOF（等价于进程关闭输出并退出）
        if eof.wait(timeout: .now() + timeout) != .success {
            if process.isRunning { process.terminate() }
            if eof.wait(timeout: .now() + 1) != .success {
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                // 关闭读端解除可能残留的读取，随后 waitUntilExit 回收子进程
                readHandle.readabilityHandler = nil
                try? readHandle.close()
            }
        }
        process.waitUntilExit()
        readHandle.readabilityHandler = nil
        lock.lock()
        let data = buffer
        lock.unlock()
        return String(data: data, encoding: .utf8)
    }
}
