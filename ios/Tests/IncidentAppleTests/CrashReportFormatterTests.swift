import XCTest
@testable import IncidentApple

final class CrashReportFormatterTests: XCTestCase {
    private let images = [
        CapturedImage(base: 0x102a34000, size: 0x100000, name: "NimbusDemo", arch: "arm64",
                      uuid: "01234567-89AB-CDEF-0123-456789ABCDEF"),
        CapturedImage(base: 0x180000000, size: 0x2000000, name: "UIKitCore", arch: "arm64",
                      uuid: "FEDCBA9876543210FEDCBA9876543210"),
        CapturedImage(base: 0x200000000, size: 0x1000, name: "NoUuid", arch: "arm64", uuid: nil),
    ]

    func testTraceMatchesExpectedTextExactly() {
        let report = CapturedReport(
            error: "NSRangeException: index 3 beyond bounds", section: "Last Exception Backtrace",
            frames: [0x102a34a10, 0x102a35c20, 0x180001234, 0x1], images: images)
        let expected = [
            "NSRangeException: index 3 beyond bounds",
            "Last Exception Backtrace:",
            "0   NimbusDemo                     0x0000000102a34a10 0x102a34000 + 2576",
            "1   NimbusDemo                     0x0000000102a35c20 0x102a34000 + 7200",
            "2   UIKitCore                      0x0000000180001234 0x180000000 + 4660",
            "3   ???                            0x0000000000000001",
            "",
            "Binary Images:",
            "0x102a34000 NimbusDemo arm64 <0123456789abcdef0123456789abcdef>",
            "0x180000000 UIKitCore arm64 <fedcba9876543210fedcba9876543210>",
        ].joined(separator: "\n")
        XCTAssertEqual(CrashReportFormatter.trace(report), expected)
    }

    func testImageWithoutUuidIsOmittedAndLongNamesAreNotTruncated() {
        let long = String(repeating: "L", count: 40)
        let report = CapturedReport(
            error: "e", section: "Thread 0 Crashed", frames: [0x200000010, 0x300000010],
            images: images + [CapturedImage(base: 0x300000000, size: 0x1000, name: long, arch: "x86_64", uuid: "AA")])
        let lines = CrashReportFormatter.trace(report).components(separatedBy: "\n")
        XCTAssertTrue(lines[3].hasPrefix("1   " + long + "  0x"))
        XCTAssertEqual(lines.last, "0x300000000 \(long) x86_64 <aa>")
        XCTAssertFalse(lines.contains { $0.contains("NoUuid <") })
    }

    func testTopFramesAreSystemOnlyWhenEveryTopFrameIsInASystemImage() {
        let app = CapturedImage(base: 0x1000, size: 0x1000, name: "App", arch: "arm64", uuid: nil)
        let sys = CapturedImage(base: 0x9000, size: 0x1000, name: "libsystem_kernel", arch: "arm64", uuid: nil, isSystem: true)
        func report(_ frames: [UInt64]) -> CapturedReport { CapturedReport(error: "", section: "", frames: frames, images: [app, sys]) }
        XCTAssertTrue(report([0x9010, 0x9020]).topFramesAreSystem(8))
        XCTAssertFalse(report([0x9010, 0x1010]).topFramesAreSystem(8), "an app frame in the top frames")
        XCTAssertTrue(report([0x9010, 0x1010]).topFramesAreSystem(1), "only the first frame is judged")
        XCTAssertFalse(report([0x5000]).topFramesAreSystem(8), "an unresolved frame is not called system")
        XCTAssertFalse(report([]).topFramesAreSystem(8))
    }
}
