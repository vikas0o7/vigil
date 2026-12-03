import Foundation
import Testing
@testable import VigilCore

@Suite("InstallerTests")
struct InstallerTests {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("vigil-inst-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func mergesHooksWithoutClobberingExistingAndCreatesBackup() throws {
        let configDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: configDir) }

        let hooksURL = configDir.appendingPathComponent("hooks.json")
        let existingJSON = """
        {
          "lint-checker": {
            "PostToolUse": [
              {
                "matcher": "run_command",
                "hooks": [
                  {
                    "type": "command",
                    "command": "./lint.sh"
                  }
                ]
              }
            ]
          }
        }
        """
        try existingJSON.write(to: hooksURL, atomically: true, encoding: .utf8)

        try AntigravityInstaller.install(
            hookBinaryPath: "/Applications/AgentVigil.app/Contents/Helpers/agent-vigil-hook",
            configDir: configDir
        )

        let data = try Data(contentsOf: hooksURL)
        let parsed = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        #expect(parsed?["lint-checker"] != nil)
        #expect(parsed?["agent-vigil"] != nil)

        // Check backup was created
        let contents = try FileManager.default.contentsOfDirectory(atPath: configDir.path)
        #expect(contents.contains { $0.hasPrefix("hooks.json.bak.") })

        // Check /pause skill was created
        let skillURL = configDir.appendingPathComponent("skills/pause/SKILL.md")
        #expect(FileManager.default.fileExists(atPath: skillURL.path))
        let skillText = try String(contentsOf: skillURL, encoding: .utf8)
        #expect(skillText.contains("name: pause"))
        #expect(skillText.contains(".agents/CHECKPOINT.md"))

        // Check status reports installed (binaryCheck false unless file exists, hooks & skill true)
        let status = AntigravityInstaller.checkStatus(configDir: configDir)
        #expect(status.hooksInstalled == true)
        #expect(status.pauseSkillInstalled == true)

        // Uninstall preserves lint-checker and removes agent-vigil
        try AntigravityInstaller.uninstall(configDir: configDir)
        let afterData = try Data(contentsOf: hooksURL)
        let afterParsed = try JSONSerialization.jsonObject(with: afterData) as? [String: Any]
        #expect(afterParsed?["lint-checker"] != nil)
        #expect(afterParsed?["agent-vigil"] == nil)
    }
}
