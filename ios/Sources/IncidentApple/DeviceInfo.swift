import Foundation

enum DeviceInfo {
    static func snapshot() -> [String: Any] {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        #if os(iOS)
        let os = "iOS"
        #else
        let os = "macOS"
        #endif
        #if arch(arm64)
        let arch = "arm64"
        #else
        let arch = "x86_64"
        #endif
        #if targetEnvironment(simulator)
        let simulator = true
        #else
        let simulator = false
        #endif
        return [
            "model": model(),
            "os": os,
            "os_version": "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)",
            "arch": arch,
            "simulator": simulator,
        ]
    }

    private static func model() -> String {
        // On the simulator utsname reports the host CPU; the environment holds the simulated device.
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
    }
}
