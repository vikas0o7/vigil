import Foundation
import IOKit.ps

public protocol BatteryReading: Sendable {
    func readStatus() -> BatteryStatus
}

public struct SystemBatteryReader: BatteryReading {
    public init() {}

    public func readStatus() -> BatteryStatus {
        if let ioStatus = readFromIOKit() {
            return ioStatus
        }
        return readFromPmset()
    }

    private func readFromIOKit() -> BatteryStatus? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
            return nil
        }

        let sourceType = (IOPSGetProvidingPowerSourceType(blob)?.takeRetainedValue() as String?) ?? "AC Power"
        let isPluggedIn = sourceType == kIOPSACPowerValue

        for item in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, item)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            let type = desc[kIOPSTypeKey] as? String
            guard type == kIOPSInternalBatteryType else { continue }

            let current = desc[kIOPSCurrentCapacityKey] as? Int ?? 0
            let maxCap = desc[kIOPSMaxCapacityKey] as? Int ?? 100
            let pct = maxCap > 0 ? min(100, max(0, Int((Double(current) / Double(maxCap) * 100.0).rounded()))) : current
            let isCharging = (desc[kIOPSIsChargingKey] as? Bool) ?? false
            let powerState = desc[kIOPSPowerSourceStateKey] as? String
            let plugged = powerState == kIOPSACPowerValue || isPluggedIn

            return BatteryStatus(
                percentage: pct,
                isCharging: isCharging,
                isPluggedIn: plugged,
                sourceDescription: plugged ? "AC Power" : "Battery Power",
                isAvailable: true
            )
        }

        // No internal battery present (e.g., Mac mini / Mac Studio)
        return BatteryStatus(
            percentage: 100,
            isCharging: false,
            isPluggedIn: isPluggedIn,
            sourceDescription: isPluggedIn ? "AC Power" : "Battery Power",
            isAvailable: false
        )
    }

    private func readFromPmset() -> BatteryStatus {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-g", "batt"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let output = String(data: data, encoding: .utf8) ?? ""
            return Self.parsePmsetOutput(output)
        } catch {
            return .unavailable
        }
    }

    public static func parsePmsetOutput(_ output: String) -> BatteryStatus {
        let lines = output.components(separatedBy: .newlines)
        var sourceDescription = "AC Power"
        var isPluggedIn = true

        if let header = lines.first(where: { $0.contains("Now drawing from") }) {
            if header.contains("Battery Power") {
                sourceDescription = "Battery Power"
                isPluggedIn = false
            } else if header.contains("AC Power") {
                sourceDescription = "AC Power"
                isPluggedIn = true
            }
        }

        for line in lines where line.contains("InternalBattery") {
            let lower = line.lowercased()
            var pct = 100
            if let matchRange = line.range(of: #"\b(\d{1,3})%"#, options: .regularExpression) {
                let raw = line[matchRange].dropLast()
                if let parsed = Int(raw) {
                    pct = min(100, max(0, parsed))
                }
            }
            let isCharging = lower.contains("; charging;") || lower.contains("finishing charge")
            if lower.contains("; discharging;") {
                isPluggedIn = false
                sourceDescription = "Battery Power"
            } else if lower.contains("; charging;") || lower.contains("; charged;") || lower.contains("; ac attached;") {
                isPluggedIn = true
                sourceDescription = "AC Power"
            }

            return BatteryStatus(
                percentage: pct,
                isCharging: isCharging,
                isPluggedIn: isPluggedIn,
                sourceDescription: sourceDescription,
                isAvailable: true
            )
        }

        return BatteryStatus(
            percentage: 100,
            isCharging: false,
            isPluggedIn: isPluggedIn,
            sourceDescription: sourceDescription,
            isAvailable: false
        )
    }
}
