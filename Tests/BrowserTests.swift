#if os(iOS)
import XCTest
import WebKit
@testable import PrePro

final class BrowserTests: XCTestCase {
    @MainActor func testTransfersLivePageWithoutRecreatingIt() async throws {
        let session = WebSession()
        XCTAssertEqual(WebSession.url("example.org")?.host,"example.org")
        XCTAssertEqual(WebSession.url("film lighting")?.host,"www.google.com")
        XCTAssertNil(WebSession.url("file:///private"))
        let plane = BrowserHost(frame:CGRect(x:0,y:0,width:530,height:250))
        let sheet = BrowserHost(frame:CGRect(x:0,y:0,width:390,height:620))
        plane.mount(session.view)
        session.view.navigationDelegate = nil
        session.view.loadHTMLString("<html><body><input id='title' value='Scene 14'></body></html>",baseURL:nil)
        for _ in 0..<80 {
            if !session.view.isLoading { break }
            try await Task.sleep(for:.milliseconds(100))
        }
        let script = "document.getElementById('title').value"
        let title = try await session.view.evaluateJavaScript(script)
        XCTAssertEqual(title as? String,"Scene 14")
        sheet.mount(session.view)
        plane.detach()
        XCTAssertTrue(session.view.superview === sheet)
        _ = try await session.view.evaluateJavaScript(script + " = 'Scene 15'")
        plane.mount(session.view)
        sheet.detach()
        XCTAssertTrue(session.view.superview === plane)
        let result = try await session.view.evaluateJavaScript(script)
        XCTAssertEqual(result as? String,"Scene 15")
        XCTAssertEqual(session.view.bounds.size,plane.bounds.size)
    }
}
#endif
