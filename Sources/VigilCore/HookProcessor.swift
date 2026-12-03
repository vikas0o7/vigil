import Foundation

public final class HookProcessor {
    private let storage: VigilStorage
    private let batteryReader: BatteryReading

    public init(storage: VigilStorage = VigilStorage(), batteryReader: BatteryReading = SystemBatteryReader()) {
        self.storage = storage
        self.batteryReader = batteryReader
    }

    public func handleSessionStart(_ input: HookInput, now: Date = Date()) throws -> HookOutput {
        let config = storage.loadConfig()
        let conversationId = resolvedConversationId(input)
        let workspace = input.resolvedWorkspaceURL

        try storage.mutateState { state in
            _ = state.pruneStaleSessions(ttlSeconds: config.heartbeatTTLSeconds, now: now)
            var quota = state.quota
            if QuotaManager.applyResetsIfExpired(&quota, now: now) {
                state.quota = quota
            }
            state.activeSessions[conversationId] = AgentSession(
                conversationId: conversationId,
                cwd: workspace?.path ?? FileManager.default.currentDirectoryPath,
                modelName: input.modelName ?? "auto",
                startedAt: now,
                lastHeartbeat: now,
                invocationCount: 0,
                checkpointRequestedAt: nil,
                graceInvocationsRemaining: config.maxGraceInvocations,
                pauseReason: nil,
                transcriptPath: input.transcriptPath
            )
        }

        if config.autoInjectCheckpointOnResume,
           let workspace,
           let checkpointText = CheckpointManager.consumeCheckpointForResume(workspace: workspace, archive: true, now: now) {
            let message = """
            [AgentVigil] Resuming from saved checkpoint (.agents/CHECKPOINT.md, archived to .agents/checkpoints/). Continue from where the previous session paused:

            \(checkpointText)
            """
            return HookOutput(injectSteps: [InjectedStep(systemMessage: InjectedSystemMessage(systemMessage: message))])
        }

        return .empty
    }

    public func handlePreInvocation(_ input: HookInput, now: Date = Date()) throws -> HookOutput {
        let config = storage.loadConfig()
        let conversationId = resolvedConversationId(input)
        let workspace = input.resolvedWorkspaceURL
        let battery = batteryReader.readStatus()

        return try storage.mutateState { state in
            _ = state.pruneStaleSessions(ttlSeconds: config.heartbeatTTLSeconds, now: now)

            var quota = state.quota
            _ = QuotaManager.applyResetsIfExpired(&quota, now: now)
            if !config.quotaProbeCommand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                _ = QuotaManager.runProbeIfConfigured(command: config.quotaProbeCommand, quota: &quota, now: now)
            }
            state.quota = quota

            var session = state.activeSessions[conversationId] ?? AgentSession(
                conversationId: conversationId,
                cwd: workspace?.path ?? FileManager.default.currentDirectoryPath,
                modelName: input.modelName ?? "auto",
                startedAt: now,
                lastHeartbeat: now,
                invocationCount: 0,
                checkpointRequestedAt: nil,
                graceInvocationsRemaining: config.maxGraceInvocations,
                pauseReason: nil,
                transcriptPath: input.transcriptPath
            )

            session.lastHeartbeat = now
            session.invocationCount += 1
            if let transcript = input.transcriptPath, !transcript.isEmpty {
                session.transcriptPath = transcript
            }
            if let model = input.modelName, !model.isEmpty {
                session.modelName = model
            }

            let checkpointModified: Bool
            if let workspace, let reqAt = session.checkpointRequestedAt {
                checkpointModified = CheckpointManager.hasUpdatedCheckpoint(in: workspace, after: reqAt)
            } else {
                checkpointModified = false
            }

            let decision = PolicyEngine.evaluate(
                config: config,
                battery: battery,
                quota: state.quota,
                session: session,
                manualPause: state.manualPauseRequested,
                manualPauseReason: state.manualPauseReason,
                checkpointFileModifiedAfterRequest: checkpointModified,
                now: now
            )

            switch decision {
            case .allow:
                state.activeSessions[conversationId] = session
                return .empty

            case let .requestGracefulCheckpoint(reason):
                session.checkpointRequestedAt = now
                session.graceInvocationsRemaining = config.maxGraceInvocations
                session.pauseReason = reason.displayText
                state.activeSessions[conversationId] = session

                let prompt = """
                [AgentVigil Pause Requested: \(reason.displayText)]
                Stop starting new work immediately. Finish only any single atomic file edit in progress, then write a concise resume checkpoint to `.agents/CHECKPOINT.md` containing:
                1. Current goal & status
                2. Completed work & modified files
                3. Exact tests run / pending
                4. Exact next step to resume
                After writing `.agents/CHECKPOINT.md`, finish your turn immediately without invoking more tools.
                """
                return HookOutput(injectSteps: [InjectedStep(systemMessage: InjectedSystemMessage(systemMessage: prompt))])

            case let .allowGraceStep(reason, remaining):
                session.graceInvocationsRemaining = remaining
                session.pauseReason = reason.displayText
                state.activeSessions[conversationId] = session
                return .empty

            case let .terminateCheckpointReady(reason):
                session.pauseReason = reason.displayText
                state.activeSessions[conversationId] = session
                if let workspace {
                    state.lastCheckpoint = CheckpointSummary(
                        path: CheckpointManager.checkpointURL(for: workspace).path,
                        workspaceName: workspace.lastPathComponent,
                        createdAt: now,
                        reason: reason.displayText,
                        mode: .agentGenerated
                    )
                }
                return HookOutput(terminationBehavior: "terminate")

            case let .terminateHardFailsafe(reason):
                session.pauseReason = reason.displayText
                state.activeSessions[conversationId] = session
                if let workspace {
                    let summary = CheckpointManager.writeFallbackCheckpoint(
                        workspace: workspace,
                        conversationId: conversationId,
                        transcriptPath: session.transcriptPath ?? input.transcriptPath,
                        reason: reason.displayText,
                        error: nil,
                        now: now
                    )
                    state.lastCheckpoint = summary
                }
                return HookOutput(
                    injectSteps: [
                        InjectedStep(
                            errorMessage: InjectedErrorMessage(
                                userMessage: "AgentVigil paused execution (\(reason.displayText)) and saved a fallback checkpoint to .agents/CHECKPOINT.md."
                            )
                        )
                    ],
                    terminationBehavior: "terminate"
                )
            }
        }
    }

    public func handlePostToolUse(_ input: HookInput, now: Date = Date()) throws -> HookOutput {
        let conversationId = resolvedConversationId(input)
        try storage.mutateState { state in
            if var session = state.activeSessions[conversationId] {
                session.lastHeartbeat = now
                state.activeSessions[conversationId] = session
            }
        }
        return .empty
    }

    public func handleStop(_ input: HookInput, now: Date = Date()) throws -> HookOutput {
        let config = storage.loadConfig()
        let conversationId = resolvedConversationId(input)
        let workspace = input.resolvedWorkspaceURL

        try storage.mutateState { state in
            let removedSession = state.activeSessions.removeValue(forKey: conversationId)
            let sessionPauseReason = removedSession?.pauseReason
            var shouldSleep = false
            var sleepReason: String?

            // 1. Check quota error on Stop
            if input.terminationReason == "ERROR", let errorMsg = input.error,
               let match = QuotaManager.detectQuotaError(errorMsg) {
                var quota = state.quota
                QuotaManager.recordExhaustion(match, message: errorMsg, in: &quota, now: now)
                state.quota = quota

                let reasonText: String
                switch match {
                case .fiveHour: reasonText = "5h quota exhausted"
                case .weekly: reasonText = "Weekly quota exhausted"
                case .unspecified: reasonText = "Quota / rate limit reached"
                }

                if let workspace {
                    let summary = CheckpointManager.writeFallbackCheckpoint(
                        workspace: workspace,
                        conversationId: conversationId,
                        transcriptPath: removedSession?.transcriptPath ?? input.transcriptPath,
                        reason: reasonText,
                        error: errorMsg,
                        now: now
                    )
                    state.lastCheckpoint = summary
                }
                shouldSleep = config.autoSleepOnPause
                sleepReason = reasonText
            } else if let pauseReason = sessionPauseReason {
                // 2. Ensure checkpoint exists when paused by threshold or manual pause
                if let workspace {
                    let cpURL = CheckpointManager.checkpointURL(for: workspace)
                    if let reqAt = removedSession?.checkpointRequestedAt,
                       CheckpointManager.hasUpdatedCheckpoint(in: workspace, after: reqAt) {
                        state.lastCheckpoint = CheckpointSummary(
                            path: cpURL.path,
                            workspaceName: workspace.lastPathComponent,
                            createdAt: now,
                            reason: pauseReason,
                            mode: .agentGenerated
                        )
                    } else if FileManager.default.fileExists(atPath: cpURL.path), state.manualPauseRequested {
                        state.lastCheckpoint = CheckpointSummary(
                            path: cpURL.path,
                            workspaceName: workspace.lastPathComponent,
                            createdAt: now,
                            reason: pauseReason,
                            mode: .agentGenerated
                        )
                    } else {
                        let summary = CheckpointManager.writeFallbackCheckpoint(
                            workspace: workspace,
                            conversationId: conversationId,
                            transcriptPath: removedSession?.transcriptPath ?? input.transcriptPath,
                            reason: pauseReason,
                            error: input.error,
                            now: now
                        )
                        state.lastCheckpoint = summary
                    }
                }
                shouldSleep = config.autoSleepOnPause || state.manualPauseSleepAfter
                sleepReason = pauseReason
            } else if state.manualPauseRequested {
                if let workspace, FileManager.default.fileExists(atPath: CheckpointManager.checkpointURL(for: workspace).path) {
                    state.lastCheckpoint = CheckpointSummary(
                        path: CheckpointManager.checkpointURL(for: workspace).path,
                        workspaceName: workspace.lastPathComponent,
                        createdAt: now,
                        reason: state.manualPauseReason ?? "Manual pause",
                        mode: .agentGenerated
                    )
                }
                shouldSleep = config.autoSleepOnPause || state.manualPauseSleepAfter
                sleepReason = state.manualPauseReason ?? "Manual pause"
            }

            if state.activeSessions.isEmpty {
                if shouldSleep, let sleepReason {
                    let scheduledFor = now.addingTimeInterval(Double(max(0, config.sleepCountdownSeconds)))
                    state.pendingSleep = PendingSleep(reason: sleepReason, requestedAt: now, scheduledFor: scheduledFor)
                }
                state.manualPauseRequested = false
                state.manualPauseSleepAfter = false
                state.manualPauseReason = nil
            }
        }

        return HookOutput(decision: "stop")
    }

    private func resolvedConversationId(_ input: HookInput) -> String {
        if let cid = input.conversationId, !cid.isEmpty {
            return cid
        }
        return "default-session"
    }
}
