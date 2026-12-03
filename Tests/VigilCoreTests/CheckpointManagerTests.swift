import Foundation
import Testing
@testable import VigilCore

@Suite("CheckpointManagerTests")
struct CheckpointManagerTests {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("vigil-cp-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func writesFallbackCheckpointWithGitAndTranscriptContext() throws {
        let workspace = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: workspace) }

        // Create a git repo with a modified file
        let initProc = Process()
        initProc.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        initProc.currentDirectoryURL = workspace
        initProc.arguments = ["init"]
        try initProc.run()
        initProc.waitUntilExit()

        try "hello\n".write(to: workspace.appendingPathComponent("README.md"), atomically: true, encoding: .utf8)

        let transcriptURL = workspace.appendingPathComponent("transcript.jsonl")
        let lines = [
            #"{"role":"user","text":"Implement safe transfer engine"}"#,
            #"{"role":"assistant","text":"Added TransferQueue.swift and updated tests"}"#,
        ].joined(separator: "\n")
        try lines.write(to: transcriptURL, atomically: true, encoding: .utf8)

        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let summary = CheckpointManager.writeFallbackCheckpoint(
            workspace: workspace,
            conversationId: "conv-42",
            transcriptPath: transcriptURL.path,
            reason: "5h quota exhausted",
            error: "HTTP 429",
            now: now
        )

        #expect(summary.mode == .fallback)
        #expect(summary.workspaceName == workspace.lastPathComponent)
        let content = try String(contentsOf: CheckpointManager.checkpointURL(for: workspace), encoding: .utf8)
        #expect(content.contains("5h quota exhausted"))
        #expect(content.contains("conv-42"))
        #expect(content.contains("README.md"))
        #expect(content.contains("Implement safe transfer engine"))
        #expect(content.contains("Added TransferQueue.swift"))
    }

    @Test func worksInNonGitDirectory() throws {
        let workspace = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: workspace) }

        let summary = CheckpointManager.writeFallbackCheckpoint(
            workspace: workspace,
            conversationId: "conv-nongit",
            transcriptPath: nil,
            reason: "Battery at 15%",
            error: nil,
            now: Date()
        )
        #expect(summary.mode == .fallback)
        let content = try String(contentsOf: CheckpointManager.checkpointURL(for: workspace), encoding: .utf8)
        #expect(content.contains("Not a git repository"))
    }

    @Test func detectsUpdatedCheckpointAndArchivesOnConsume() throws {
        let workspace = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: workspace) }

        let before = Date().addingTimeInterval(-10)
        #expect(CheckpointManager.hasUpdatedCheckpoint(in: workspace, after: before) == false)

        let cpURL = CheckpointManager.checkpointURL(for: workspace)
        try FileManager.default.createDirectory(at: cpURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "# Checkpoint\nNext: run tests\n".write(to: cpURL, atomically: true, encoding: .utf8)

        #expect(CheckpointManager.hasUpdatedCheckpoint(in: workspace, after: before) == true)

        let consumed = CheckpointManager.consumeCheckpointForResume(workspace: workspace, archive: true, now: Date())
        #expect(consumed?.contains("Next: run tests") == true)
        #expect(!FileManager.default.fileExists(atPath: cpURL.path))

        let secondConsume = CheckpointManager.consumeCheckpointForResume(workspace: workspace, archive: true, now: Date())
        #expect(secondConsume == nil)

        let archivesDir = workspace.appendingPathComponent(".agents/checkpoints", isDirectory: true)
        let archivedFiles = try FileManager.default.contentsOfDirectory(atPath: archivesDir.path)
        #expect(archivedFiles.count == 1)
    }
}
