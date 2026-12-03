import Foundation

public enum CheckpointManager {
    public static func checkpointURL(for workspace: URL) -> URL {
        workspace
            .appendingPathComponent(".agents", isDirectory: true)
            .appendingPathComponent("CHECKPOINT.md", isDirectory: false)
    }

    public static func hasUpdatedCheckpoint(in workspace: URL, after date: Date) -> Bool {
        let url = checkpointURL(for: workspace)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let modDate = attrs[.modificationDate] as? Date else {
            return false
        }
        return modDate >= date
    }

    @discardableResult
    public static func writeFallbackCheckpoint(
        workspace: URL,
        conversationId: String,
        transcriptPath: String?,
        reason: String,
        error: String?,
        now: Date = Date()
    ) -> CheckpointSummary {
        let url = checkpointURL(for: workspace)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)

        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime]
        let timestamp = isoFormatter.string(from: now)

        let gitInfo = collectGitSummary(in: workspace)
        let transcriptEntries = extractTranscriptTail(path: transcriptPath, maxEntries: 8)

        var lines: [String] = []
        lines.append("# AgentVigil Resume Checkpoint")
        lines.append("")
        lines.append("- **Saved:** \(timestamp)")
        lines.append("- **Mode:** Automatic fallback (zero-LLM)")
        lines.append("- **Reason:** \(reason)")
        lines.append("- **Conversation ID:** `\(conversationId)`")
        if let error, !error.isEmpty {
            lines.append("- **Last Error:** `\(truncate(error, maxLength: 320))`")
        }
        lines.append("")
        lines.append("## Workspace & Git State")
        lines.append("")
        lines.append("- **Workspace:** `\(workspace.path)`")
        if let branch = gitInfo.branch {
            lines.append("- **Git Branch:** `\(branch)`")
            lines.append("")
            lines.append("### Modified / Untracked Files (`git status --short`)")
            lines.append("```text")
            lines.append(gitInfo.status.isEmpty ? "(clean working tree)" : gitInfo.status)
            lines.append("```")
            if !gitInfo.diffStat.isEmpty {
                lines.append("")
                lines.append("### Diff Summary (`git diff --stat`)")
                lines.append("```text")
                lines.append(gitInfo.diffStat)
                lines.append("```")
            }
        } else {
            lines.append("- **Git:** Not a git repository")
        }

        lines.append("")
        lines.append("## Recent Conversation Context")
        lines.append("")
        if transcriptEntries.isEmpty {
            lines.append("_No local transcript entries found._")
        } else {
            for entry in transcriptEntries {
                lines.append("- \(entry)")
            }
        }

        lines.append("")
        lines.append("## Resume Instructions")
        lines.append("")
        lines.append("1. Review the modified files and git status above.")
        lines.append("2. Continue from the last completed step without repeating finished edits.")

        let markdown = lines.joined(separator: "\n") + "\n"
        try? markdown.write(to: url, atomically: true, encoding: .utf8)

        return CheckpointSummary(
            path: url.path,
            workspaceName: workspace.lastPathComponent,
            createdAt: now,
            reason: reason,
            mode: .fallback
        )
    }

    public static func consumeCheckpointForResume(
        workspace: URL,
        archive: Bool = true,
        now: Date = Date()
    ) -> String? {
        let url = checkpointURL(for: workspace)
        guard FileManager.default.fileExists(atPath: url.path),
              let content = try? String(contentsOf: url, encoding: .utf8),
              !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        if archive {
            let archivesDir = workspace
                .appendingPathComponent(".agents", isDirectory: true)
                .appendingPathComponent("checkpoints", isDirectory: true)
            try? FileManager.default.createDirectory(at: archivesDir, withIntermediateDirectories: true)

            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd'T'HH-mm-ss"
            formatter.locale = Locale(identifier: "en_US_POSIX")
            let stamp = formatter.string(from: now)
            let dest = archivesDir.appendingPathComponent("CHECKPOINT-\(stamp)-\(UUID().uuidString.prefix(6)).md")
            try? FileManager.default.moveItem(at: url, to: dest)
        }

        return content
    }

    // MARK: - Helpers

    private struct GitSummary {
        var branch: String?
        var status: String
        var diffStat: String
    }

    private static func collectGitSummary(in workspace: URL) -> GitSummary {
        guard let inside = runGit(["rev-parse", "--is-inside-work-tree"], in: workspace),
              inside.trimmingCharacters(in: .whitespacesAndNewlines) == "true" else {
            return GitSummary(branch: nil, status: "", diffStat: "")
        }
        let branchOut = runGit(["symbolic-ref", "--short", "HEAD"], in: workspace)
            ?? runGit(["rev-parse", "--abbrev-ref", "HEAD"], in: workspace)
            ?? "HEAD"
        let branch = branchOut.trimmingCharacters(in: .whitespacesAndNewlines)
        let status = (runGit(["status", "--short"], in: workspace) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let diffStat = (runGit(["diff", "--stat"], in: workspace) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return GitSummary(branch: branch.isEmpty ? "HEAD" : branch, status: status, diffStat: diffStat)
    }

    private static func runGit(_ args: [String], in cwd: URL) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.currentDirectoryURL = cwd
        process.arguments = args

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }

    private static func extractTranscriptTail(path: String?, maxEntries: Int) -> [String] {
        guard let path, !path.isEmpty,
              let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let raw = String(data: data, encoding: .utf8) else {
            return []
        }

        let lines = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .suffix(maxEntries * 2)

        var extracted: [String] = []
        for line in lines {
            guard let lineData = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any] else {
                continue
            }

            let role = (obj["role"] as? String) ?? (obj["type"] as? String) ?? "entry"
            if let text = extractText(from: obj), !text.isEmpty {
                extracted.append("**\(role):** \(truncate(text, maxLength: 360))")
            }
        }
        return Array(extracted.suffix(maxEntries))
    }

    private static func extractText(from obj: [String: Any]) -> String? {
        for key in ["text", "content", "message", "summary"] {
            if let str = obj[key] as? String, !str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return str.replacingOccurrences(of: "\n", with: " ")
            }
            if let nested = obj[key] as? [String: Any], let inner = extractText(from: nested) {
                return inner
            }
            if let arr = obj[key] as? [[String: Any]] {
                let parts = arr.compactMap { extractText(from: $0) }
                if !parts.isEmpty {
                    return parts.joined(separator: " ")
                }
            }
        }
        return nil
    }

    private static func truncate(_ text: String, maxLength: Int) -> String {
        let singleLine = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        if singleLine.count <= maxLength {
            return singleLine
        }
        return String(singleLine.prefix(maxLength - 3)) + "..."
    }
}
