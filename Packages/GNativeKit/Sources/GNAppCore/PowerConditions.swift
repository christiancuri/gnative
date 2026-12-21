import Foundation
import IOKit.ps

/// Whether the machine can spare power for work nobody asked for (the background prefetch of message bodies).
public enum PowerConditions {
    /// The battery level below which background downloads wait for the charger.
    public static let lowBatteryPercent = 20

    /// `false` in Low Power Mode, or on battery at or under `lowBatteryPercent`.
    public static func allowsBackgroundWork() -> Bool {
        if ProcessInfo.processInfo.isLowPowerModeEnabled { return false }
        guard let level = batteryPercentOnBattery() else { return true }
        return level > lowBatteryPercent
    }

    /// The charge, in percent, when the Mac runs on battery; `nil` on AC power or with no battery.
    private static func batteryPercentOnBattery() -> Int? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue,
                  let current = description[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
            return current * 100 / maximum
        }
        return nil
    }
}
