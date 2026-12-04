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

    /// 다른 환경에서 닫힌 창의 앱이 창 없이 실행 중이다 — 「실행 중인 앱 창 되살리기」 대상. 처음 몇 번은 창 목록 조회가 실패한다.
    private func reviveSession(failingEnumerations: Int) async -> (RestoreSession, FakeWindowGateway, UUID) {
        let gateway = FakeWindowGateway()
        let snapshot = WorkspaceSnapshot.flat(screen: external, apps: [("com.app", UnitRect(x: 0.5, y: 0.5, width: 0.4, height: 0.4))])
        let library = makeLibrary(directory: dir, records: [.with(snapshot)])
        let placementID = snapshot.placements[0].id
        library.confirmLink(placementID: placementID, bundleID: "com.app", windowServerID: 500)
        library.noteAppTerminated("com.app", currentKey: WorkspaceKey(screenIDs: ["elsewhere"]))
        gateway.runningBundleIDs = ["com.app"]
        gateway.failedBundleIDs = ["com.app"]
        gateway.failingEnumerationCount = failingEnumerations
        gateway.windowOnReopen["com.app"] = WindowInfo(id: 2, appBundleID: "com.app", appName: "App",
                                                       frame: CGRect(x: 1100, y: 100, width: 300, height: 300), windowServerID: 12)
        let session = RestoreSession(observation: DesktopObservation(gateway: gateway, spaceReader: nil),
                                     gateway: gateway, library: library)
        _ = await session.start(origin: .user, key: snapshot.key, screens: [external], environment: .init(
            options: { RestoreOptions(reopenClosedApps: true, reviveWindowlessApps: true) }, spaceObservationEnabled: false))
        return (session, gateway, placementID)
    }

    func testEnumerationRetryKeepsTheCreationPass() async {
        let (session, gateway, placementID) = await reviveSession(failingEnumerations: 1)
        XCTAssertEqual(gateway.openWindowCalls, ["com.app"])
        XCTAssertEqual(session.outcome(of: placementID), .moved)
    }

    func testRepeatedEnumerationFailureNeverEndsAsNoWindow() async {
        let (session, _, placementID) = await reviveSession(failingEnumerations: 2)
        XCTAssertTrue(session.hasOpenItems, "생성할 기회를 잃은 자리를 종결 결과로 끝내면 「남은 창 복원」으로 다시 시도할 수 없다: \(String(describing: session.outcome(of: placementID)))")
    }

    func testOtherAppsCreationsDoNotUseUpTheRetriedAppsCreation() async {
        // B를 실행하고(창 없음) 되살리는 두 회차 동안 A의 조회가 실패한다. 세 번째 샘플에서 A의 되살리기를 계획한다.
        let gateway = FakeWindowGateway()
        let snapshot = WorkspaceSnapshot.flat(screen: external, apps: [("com.a", UnitRect(x: 0, y: 0, width: 0.4, height: 0.4)),
                                                                        ("com.b", UnitRect(x: 0.5, y: 0.5, width: 0.4, height: 0.4))])
        let library = makeLibrary(directory: dir, records: [.with(snapshot)])
        for (index, placement) in snapshot.placements.enumerated() {
            library.confirmLink(placementID: placement.id, bundleID: placement.bundleID, windowServerID: CGWindowID(500 + index))
            library.noteAppTerminated(placement.bundleID, currentKey: WorkspaceKey(screenIDs: ["elsewhere"]))
        }
        gateway.runningBundleIDs = ["com.a"]
        gateway.failedBundleIDs = ["com.a"]
        gateway.failingEnumerationCount = 2
        gateway.launchable = ["com.b"]
        gateway.windowOnReopen["com.a"] = WindowInfo(id: 2, appBundleID: "com.a", appName: "A",
                                                     frame: CGRect(x: 1000, y: 0, width: 400, height: 400), windowServerID: 12)
        gateway.windowOnReopen["com.b"] = WindowInfo(id: 3, appBundleID: "com.b", appName: "B",
                                                     frame: CGRect(x: 1500, y: 500, width: 400, height: 400), windowServerID: 13)
        let session = RestoreSession(observation: DesktopObservation(gateway: gateway, spaceReader: nil),
                                     gateway: gateway, library: library)
        _ = await session.start(origin: .user, key: snapshot.key, screens: [external], environment: .init(
            options: { RestoreOptions(reopenClosedApps: true, reviveWindowlessApps: true) }, spaceObservationEnabled: false))
        XCTAssertEqual(gateway.launchCalls, ["com.b"])
        XCTAssertEqual(Set(gateway.openWindowCalls), ["com.a", "com.b"], "다른 앱의 생성이 A의 되살리기 기회를 썼다")
        XCTAssertNotEqual(session.outcome(of: snapshot.placements[0].id), .skipped(.noWindow), "A의 자리가 종결 결과로 끝났다")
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
