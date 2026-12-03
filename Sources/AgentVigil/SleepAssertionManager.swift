import Foundation
import IOKit.pwr_mgt

/// Manages an IOKit power management assertion while at least one Antigravity agent is active.
public final class SleepAssertionManager {
    public enum Mode: Equatable {
        case none
        case displayAndSystem
        case systemOnly
    }

    private var assertionID: IOPMAssertionID = 0
    public private(set) var currentMode: Mode = .none
    private let dryRun: Bool

    public init(dryRun: Bool = false) {
        self.dryRun = dryRun
    }

    deinit {
        release()
    }

    public func update(activeCount: Int, keepDisplayAwake: Bool) {
        let targetMode: Mode
        if activeCount <= 0 {
            targetMode = .none
        } else {
            targetMode = keepDisplayAwake ? .displayAndSystem : .systemOnly
        }

        guard targetMode != currentMode else { return }

        release()
        guard targetMode != .none else { return }

        if dryRun {
            currentMode = targetMode
            return
        }

        let assertionType: CFString = (targetMode == .displayAndSystem)
            ? kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString
            : kIOPMAssertionTypePreventUserIdleSystemSleep as CFString

        let reason = "AgentVigil: Antigravity AI agent is working" as CFString
        var newID: IOPMAssertionID = 0
        let status = IOPMAssertionCreateWithName(assertionType, IOPMAssertionLevel(kIOPMAssertionLevelOn), reason, &newID)
        if status == kIOReturnSuccess {
            assertionID = newID
            currentMode = targetMode
        }
    }

    public func release() {
        guard currentMode != .none else { return }
        if !dryRun && assertionID != 0 {
            IOPMAssertionRelease(assertionID)
        }
        assertionID = 0
        currentMode = .none
    }
}
