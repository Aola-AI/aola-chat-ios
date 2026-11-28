import XCTest
import WebKit
@testable import AolaChat

/// Catches the frame of a message the page posts, to get WebKit's own frame
/// and origin objects (they have no public initializer).
private final class FrameCatcher: NSObject, WKScriptMessageHandler {
    var frame: WKFrameInfo?
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        frame = message.frameInfo
    }
}

@available(iOS 15.0, *)
@MainActor private final class DecisionBox { var value: WKPermissionDecision? }

/// What the page may ask of the app: real WebKit, offline.
@MainActor
final class PagePermissionTests: XCTestCase {
    @available(iOS 15.0, *)
    func testCameraAndMicrophoneDenied() async throws {
        let page = OfflinePage(cardResult: nil)
        defer { page.close() }
        let catcher = FrameCatcher()
        let controller = page.vc.webView.configuration.userContentController
        controller.add(catcher, name: "frameProbe")
        defer { controller.removeScriptMessageHandler(forName: "frameProbe") }
        try await page.load("<p>hi</p>")
        await page.js("webkit.messageHandlers.frameProbe.postMessage(1); 1")
        try await page.waitUntil(3) { catcher.frame != nil }
        let frame = try XCTUnwrap(catcher.frame)
        let delegate = try XCTUnwrap(page.vc.webView.uiDelegate, "no uiDelegate: WebKit would prompt")
        for type in [WKMediaCaptureType.camera, .microphone, .cameraAndMicrophone] {
            let box = DecisionBox()
            delegate.webView?(page.vc.webView, requestMediaCapturePermissionFor: frame.securityOrigin,
                              initiatedByFrame: frame, type: type) { box.value = $0 }
            XCTAssertEqual(box.value, .deny, "\(type.rawValue)")
        }
    }

    /// Device motion and orientation sensors: turned down, like camera and microphone.
    @available(iOS 15.0, *)
    func testDeviceMotionAndOrientationDenied() async throws {
        let page = OfflinePage(cardResult: nil)
        defer { page.close() }
        let catcher = FrameCatcher()
        let controller = page.vc.webView.configuration.userContentController
        controller.add(catcher, name: "frameProbe")
        defer { controller.removeScriptMessageHandler(forName: "frameProbe") }
        try await page.load("<p>hi</p>")
        await page.js("webkit.messageHandlers.frameProbe.postMessage(1); 1")
        try await page.waitUntil(3) { catcher.frame != nil }
        let frame = try XCTUnwrap(catcher.frame)
        let delegate = try XCTUnwrap(page.vc.webView.uiDelegate, "no uiDelegate: WebKit would prompt")
        let box = DecisionBox()
        let responds = delegate.responds(to: #selector(WKUIDelegate.webView(_:requestDeviceOrientationAndMotionPermissionFor:initiatedByFrame:decisionHandler:)))
        XCTAssertTrue(responds, "delegate does not answer motion permission requests")
        delegate.webView?(page.vc.webView, requestDeviceOrientationAndMotionPermissionFor: frame.securityOrigin,
                          initiatedByFrame: frame) { box.value = $0 }
        XCTAssertEqual(box.value, .deny)
    }

    /// With the UI delegate in place, page script with no tap still opens no window:
    /// pop-ups never reach the policy or the delegate.
    func testScriptOpensNoWindow() async throws {
        let page = OfflinePage(cardResult: nil)
        defer { page.close() }
        try await page.load("""
            <a id=b href="tel:+10000000000" target=_blank>x</a>
            <form id=f action="tel:+10000000001" target=_blank></form>
            <script>setTimeout(() => {
              window.popup = String(window.open('tel:+10000000002') === null);
              document.getElementById('b').click();
              document.getElementById('f').submit();
            }, 200)</script>
            """)
        try await page.waitUntil(3) { false }
        let popup = await page.js("window.popup")
        XCTAssertEqual(popup, "true")
        await page.drain()
        XCTAssertTrue(page.opened.isEmpty, "\(page.opened.map(\.url))")
    }
}
