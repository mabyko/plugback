import Combine
import XCTest
@testable import PlugbackKit

@MainActor
final class DiagnosticsTests: XCTestCase {
    /// 설정 창은 컨트롤러만 관찰한다 — 진단 기록이 늘면 컨트롤러가 바뀌었다고 알려야 건수가 갱신된다.
    func testRecordingADiagnosticNotifiesControllerObservers() {
        let controller = PlugbackController(gateway: FakeWindowGateway(), screenProvider: FakeScreenProvider(),
                                            store: ProfileStore(directory: temporaryDirectory("diagnostics")),
                                            defaults: UserDefaults(suiteName: "diagnostics-\(UUID())")!)
        var notified = 0
        let subscription = controller.objectWillChange.sink { notified += 1 }
        controller.diagnostics.record(DiagnosticEvent(kind: "held", reason: "screenLocked"))
        XCTAssertGreaterThan(notified, 0, "진단 기록이 늘어도 설정 창의 건수가 그대로다")
        subscription.cancel()
    }
}
