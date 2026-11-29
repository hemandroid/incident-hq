#if canImport(UIKit)
import UIKit
import XCTest
@_spi(Testing) @testable import IncidentApple

/// The manual-report context (screens, breadcrumbs, device) is covered end to end in
/// `CrashCaptureTests.testReportUploadsManualIncidentWithTraceAndContext`; this file adds UIKit screen capture.
final class ContextCaptureTests: XCTestCase {
    func testViewControllersAreRecordedExceptUIKitContainers() throws {
        let (incident, _) = try firstUpload {
            CheckoutViewController().viewDidAppear(false)
            UINavigationController().viewDidAppear(false)
            IncidentSDK.report(CouponError.unavailable)
        }
        let context = try XCTUnwrap(incident["context"] as? [String: Any])
        XCTAssertEqual((context["routes"] as? [[String: String]])?.map { $0["screen"] }, ["CheckoutViewController"])
    }
}

private final class CheckoutViewController: UIViewController {}
#endif
