import CoreGraphics
import XCTest
@testable import PlugbackKit

/// 창 목록 조회 실패는 「창 없음」이 아니다 (O05·O07). 화면 재구성 직후 AX 조회가 실제로 한도를 넘긴다.
@MainActor
final class EnumerationFailureTests: XCTestCase {
    private let external = ScreenInfo(id: "EXT", name: "Ext", frame: CGRect(x: 1000, y: 0, width: 1000, height: 1000), isBuiltin: false)
    private nonisolated let dir = temporaryDirectory("enumeration")

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
        super.tearDown()
    }

    private func controller(_ gateway: FakeWindowGateway) -> PlugbackController {
        let screens = FakeScreenProvider()
        screens.screensList = [external]
        let saved = WorkspaceSnapshot.flat(screen: external, apps: [("com.app", UnitRect(x: 0.5, y: 0.5, width: 0.4, height: 0.4))])
        try! ProfileStore(directory: dir).save([saved.key: .with(saved)])
        return PlugbackController(gateway: gateway, screenProvider: screens, store: ProfileStore(directory: dir),
                                  defaults: UserDefaults(suiteName: "enumeration-\(UUID())")!)
    }

    private func gatewayWithWindow() -> FakeWindowGateway {
        let gateway = FakeWindowGateway()
        gateway.runningBundleIDs = ["com.app"]
        gateway.windowsList = [WindowInfo(id: 1, appBundleID: "com.app", appName: "App",
                                          frame: CGRect(x: 1100, y: 100, width: 300, height: 300), windowServerID: 11)]
        gateway.failedBundleIDs = ["com.app"]
        return gateway
    }

    func testPersistentEnumerationFailureStaysOpenForResume() async {
        let gateway = gatewayWithWindow()
        let c = controller(gateway)
        guard case .restored(let results) = await c.restoreNow() else { return XCTFail("복원이 시작되지 않았다") }
        XCTAssertEqual(results.first?.entries.first?.outcome, .needsConfirmation(.windowsUnreadable),
                       "조회 실패를 「창이 없어 건너뜀」으로 끝내면 안 된다")
        XCTAssertTrue(c.hasOpenRestoreItems, "조회 실패 항목은 「남은 창 복원」으로 다시 판정할 수 있어야 한다")
        XCTAssertTrue(gateway.moveCalls.isEmpty)
    }

    func testTransientEnumerationFailureRecoversWithinRequest() async {
        let gateway = gatewayWithWindow()
        gateway.failingEnumerationCount = 1
        let c = controller(gateway)
        guard case .restored(let results) = await c.restoreNow() else { return XCTFail("복원이 시작되지 않았다") }
        XCTAssertEqual(results.first?.entries.first?.outcome, .moved, "같은 요청에서 다시 읽어 복원해야 한다")
    }

    func testEnumerationFailurePlansNoWindowCreation() {
        let placement = WindowPlacement(bundleID: "com.app", displayName: "App", screenID: external.id, space: nil,
                                        unitRect: UnitRect(x: 0, y: 0, width: 0.5, height: 0.5))
        let key = WorkspaceKey(screenIDs: [external.id])
        let plan = RestoreEngine.plan(RestoreEngine.Input(
            source: WorkspaceSnapshot(key: key, screens: [ScreenRecord(id: external.id, name: "Ext")], placements: [placement]),
            enabled: { _ in true }, closedPlacementIDs: [], screens: [external], windows: [],
            unavailableBundleIDs: ["com.app"], snapshot: nil, spaceObservationEnabled: false,
            links: [placement.id: .init(bundleID: "com.app", windowServerID: 11, status: .lost(in: WorkspaceKey(screenIDs: ["OTHER"])))],
            userChoices: [:], runningBundleIDs: ["com.app"],
            options: RestoreOptions(reopenClosedApps: true, reviveWindowlessApps: true, openMissingWindows: true),
            creationAttempted: []))
        XCTAssertNil(plan.creations["com.app"], "창 목록을 못 읽은 앱에 새 창 열기를 계획했다")
        XCTAssertEqual(plan.decisions[placement.id], .outcome(.needsConfirmation(.windowsUnreadable)))
    }
}
