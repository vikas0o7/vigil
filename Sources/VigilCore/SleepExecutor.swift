import Foundation

public protocol SleepExecuting: Sendable {
    func sleepNow() throws
}

public enum SleepExecutorError: Error, LocalizedError {
    case commandFailed(Int32, String)

    public var errorDescription: String? {
        switch self {
        case let .commandFailed(code, stderr):
            return "pmset sleepnow failed (\(code)): \(stderr)"
        }
    }
}

public struct SystemSleepExecutor: SleepExecuting {
    public init() {}

    public func sleepNow() throws {
        if ProcessInfo.processInfo.environment["AGENT_VIGIL_DRY_RUN_SLEEP"] == "1" {
            FileHandle.standardError.write(Data("[AgentVigil] DRY RUN: skipped pmset sleepnow\n".utf8))
            return
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["sleepnow"]

        let stderrPipe = Pipe()
        process.standardError = stderrPipe
        try process.run()
        process.waitUntilExit()

        if process.terminationStatus != 0 {
            let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            let errText = String(data: errData, encoding: .utf8) ?? ""
            throw SleepExecutorError.commandFailed(process.terminationStatus, errText)
        }
    }
}
