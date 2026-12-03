import Foundation

public struct InstallStatus: Equatable, Sendable {
    public var hooksInstalled: Bool
    public var pauseSkillInstalled: Bool
    public var hookBinaryPath: String?
    public var hookBinaryExists: Bool

    public init(
        hooksInstalled: Bool,
        pauseSkillInstalled: Bool,
        hookBinaryPath: String? = nil,
        hookBinaryExists: Bool
    ) {
        self.hooksInstalled = hooksInstalled
        self.pauseSkillInstalled = pauseSkillInstalled
        self.hookBinaryPath = hookBinaryPath
        self.hookBinaryExists = hookBinaryExists
    }

    public var isFullyReady: Bool {
        hooksInstalled && pauseSkillInstalled && hookBinaryExists
    }
}

public enum AntigravityInstaller {
    public static let hookKey = "agent-vigil"

    public static var defaultConfigDir: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".gemini", isDirectory: true)
            .appendingPathComponent("config", isDirectory: true)
    }

    public static func checkStatus(configDir: URL = defaultConfigDir) -> InstallStatus {
        let hooksURL = configDir.appendingPathComponent("hooks.json")
        let skillURL = configDir.appendingPathComponent("skills/pause/SKILL.md")

        var hooksInstalled = false
        var binaryPath: String?
        if let data = try? Data(contentsOf: hooksURL),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let entry = root[hookKey] as? [String: Any] {
            hooksInstalled = true
            if let sessionStart = entry["SessionStart"] as? [[String: Any]],
               let cmd = sessionStart.first?["command"] as? String {
                let parts = cmd.split(separator: " ")
                if let first = parts.first {
                    binaryPath = String(first).replacingOccurrences(of: "\"", with: "")
                }
            }
        }

        let skillInstalled = FileManager.default.fileExists(atPath: skillURL.path)
        let binaryExists = binaryPath.map { FileManager.default.isExecutableFile(atPath: $0) } ?? false

        return InstallStatus(
            hooksInstalled: hooksInstalled,
            pauseSkillInstalled: skillInstalled,
            hookBinaryPath: binaryPath,
            hookBinaryExists: binaryExists
        )
    }

    public static func install(hookBinaryPath: String, configDir: URL = defaultConfigDir) throws {
        try FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)

        let hooksURL = configDir.appendingPathComponent("hooks.json")
        var root: [String: Any] = [:]

        if FileManager.default.fileExists(atPath: hooksURL.path) {
            let existingData = try Data(contentsOf: hooksURL)
            // Always create a timestamped backup before modifying existing hooks.json
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyyMMdd-HHmmss"
            let backupURL = configDir.appendingPathComponent("hooks.json.bak.\(formatter.string(from: Date()))")
            try? existingData.write(to: backupURL, options: .atomic)

            if let existingObj = try JSONSerialization.jsonObject(with: existingData) as? [String: Any] {
                root = existingObj
            }
        }

        let quotedPath = hookBinaryPath.contains(" ") ? "\"\(hookBinaryPath)\"" : hookBinaryPath
        let entry: [String: Any] = [
            "enabled": true,
            "SessionStart": [
                ["type": "command", "command": "\(quotedPath) session-start", "timeout": 10],
            ],
            "PreInvocation": [
                ["type": "command", "command": "\(quotedPath) pre-invocation", "timeout": 15],
            ],
            "PostToolUse": [
                [
                    "matcher": "*",
                    "hooks": [
                        ["type": "command", "command": "\(quotedPath) post-tool-use", "timeout": 10],
                    ],
                ],
            ],
            "Stop": [
                ["type": "command", "command": "\(quotedPath) stop", "timeout": 15],
            ],
        ]
        root[hookKey] = entry

        let jsonData = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try jsonData.write(to: hooksURL, options: .atomic)

        // Install /pause skill
        let pauseSkillDir = configDir
            .appendingPathComponent("skills", isDirectory: true)
            .appendingPathComponent("pause", isDirectory: true)
        try FileManager.default.createDirectory(at: pauseSkillDir, withIntermediateDirectories: true)

        let skillURL = pauseSkillDir.appendingPathComponent("SKILL.md")
        let skillMarkdown = """
        ---
        name: pause
        description: Pause active agent work, save a structured resume checkpoint in .agents/CHECKPOINT.md, and optionally allow the Mac to go to sleep.
        ---

        # Pause & Checkpoint

        When the user asks to pause work, checkpoint progress, or pause and sleep:

        1. Finish only the single atomic edit currently in progress so files are not left broken or half-written.
        2. Write `.agents/CHECKPOINT.md` in the active workspace with:
           - **Goal & Current Status**
           - **Completed Work & Modified Files**
           - **Verification / Test Status**
           - **Exact Next Steps to Resume**
        3. If the user also asked to sleep the laptop (e.g. "pause and sleep"), run:
           `\(quotedPath) pause --sleep --checkpoint-written`
        4. End your turn immediately without starting further work.
        """
        try skillMarkdown.write(to: skillURL, atomically: true, encoding: .utf8)
    }

    public static func uninstall(configDir: URL = defaultConfigDir) throws {
        let hooksURL = configDir.appendingPathComponent("hooks.json")
        guard FileManager.default.fileExists(atPath: hooksURL.path) else { return }

        let data = try Data(contentsOf: hooksURL)
        guard var root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        root.removeValue(forKey: hookKey)

        let jsonData = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try jsonData.write(to: hooksURL, options: .atomic)
    }
}
