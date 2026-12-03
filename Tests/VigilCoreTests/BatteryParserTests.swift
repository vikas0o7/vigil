import Testing
@testable import VigilCore

@Suite("BatteryParserTests")
struct BatteryParserTests {
    @Test func parsesDischargingBatteryAtThreshold() {
        let output = """
        Now drawing from 'Battery Power'
         -InternalBattery-0 (id=1234567)\t15%; discharging; 0:42 remaining present: true
        """
        let status = SystemBatteryReader.parsePmsetOutput(output)
        #expect(status.isAvailable == true)
        #expect(status.percentage == 15)
        #expect(status.isCharging == false)
        #expect(status.isPluggedIn == false)
        #expect(status.sourceDescription == "Battery Power")
    }

    @Test func parsesDischargingBatteryAboveThreshold() {
        let output = """
        Now drawing from 'Battery Power'
         -InternalBattery-0 (id=1234567)\t84%; discharging; 5:12 remaining present: true
        """
        let status = SystemBatteryReader.parsePmsetOutput(output)
        #expect(status.isAvailable == true)
        #expect(status.percentage == 84)
        #expect(status.isCharging == false)
        #expect(status.isPluggedIn == false)
        #expect(status.sourceDescription == "Battery Power")
    }

    @Test func parsesACChargingBattery() {
        let output = """
        Now drawing from 'AC Power'
         -InternalBattery-0 (id=1234567)\t12%; charging; 1:45 remaining present: true
        """
        let status = SystemBatteryReader.parsePmsetOutput(output)
        #expect(status.isAvailable == true)
        #expect(status.percentage == 12)
        #expect(status.isCharging == true)
        #expect(status.isPluggedIn == true)
        #expect(status.sourceDescription == "AC Power")
    }

    @Test func parsesACChargedBattery() {
        let output = """
        Now drawing from 'AC Power'
         -InternalBattery-0 (id=1234567)\t100%; charged; 0:00 remaining present: true
        """
        let status = SystemBatteryReader.parsePmsetOutput(output)
        #expect(status.isAvailable == true)
        #expect(status.percentage == 100)
        #expect(status.isCharging == false)
        #expect(status.isPluggedIn == true)
        #expect(status.sourceDescription == "AC Power")
    }

    @Test func parsesDesktopWithoutBattery() {
        let output = """
        Now drawing from 'AC Power'
        """
        let status = SystemBatteryReader.parsePmsetOutput(output)
        #expect(status.isAvailable == false)
        #expect(status.isPluggedIn == true)
        #expect(status.sourceDescription == "AC Power")
    }
}
