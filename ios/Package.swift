// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "IncidentApple",
    platforms: [.iOS(.v15), .macOS(.v10_15)],
    products: [
        .library(name: "IncidentApple", targets: ["IncidentApple"]),
    ],
    dependencies: [
        .package(url: "https://github.com/microsoft/plcrashreporter.git", exact: "1.12.0"),
    ],
    targets: [
        .target(
            name: "IncidentApple",
            dependencies: [.product(name: "CrashReporter", package: "plcrashreporter")],
            resources: [.copy("PrivacyInfo.xcprivacy")]
        ),
        // Crashes on purpose so the capture test can run it as a child process.
        .executableTarget(name: "IncidentCrashProbe", dependencies: ["IncidentApple"]),
        .testTarget(name: "IncidentAppleTests", dependencies: ["IncidentApple", "IncidentCrashProbe"]),
    ],
    swiftLanguageVersions: [.v5]
)
