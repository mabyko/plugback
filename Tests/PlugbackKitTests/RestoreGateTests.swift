import CoreGraphics
import XCTest
@testable import PlugbackKit

private final class UnavailableSpaceReader: SpaceReading, @unchecked Sendable {
    func stableSnapshot(windowServerIDs: [CGWindowID]) async -> SpaceSnapshotAvailability { .unavailable }
}

/// 복원을 시작·재개하는 모든 경로가 같은 게이트를 지난다 — D6 공유 Spaces, 잠자기 억제, 종료 취소.
@MainActor
final class RestoreGateTests: XCTestCase {
    private let builtin = ScreenInfo(id: "BUILTIN", name: "Built-in", frame: CGRect(x: 0, y: 0, width: 1000, height: 1000), isBuiltin: true)
    private let external = ScreenInfo(id: "EXT", name: "Ext", frame: CGRect(x: 1000, y: 0, width: 1000, height: 1000), isBuiltin: false)
    private nonisolated let dir = temporaryDirectory("gates")

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
        super.tearDown()
    }

    private func setUp(screens: [ScreenInfo], reader: SpaceReading?) -> (PlugbackController, FakeWindowGateway, FakeScreenProvider) {
        let gateway = FakeWindowGateway()
        gateway.runningBundleIDs = ["com.app"]
        gateway.windowsList = [WindowInfo(id: 1, appBundleID: "com.app", appName: "App",
                                          frame: CGRect(x: 1100, y: 100, width: 300, height: 300), windowServerID: 11)]
        let provider = FakeScreenProvider()
        provider.screensList = screens
        let saved = WorkspaceSnapshot.flat(screen: external, apps: [("com.app", UnitRect(x: 0.5, y: 0.5, width: 0.4, height: 0.4))])
        try! ProfileStore(directory: dir).save([saved.key: .with(saved)])
        let controller = PlugbackController(gateway: gateway, screenProvider: provider, store: ProfileStore(directory: dir),
                                            defaults: UserDefaults(suiteName: "gates-\(UUID())")!, spaceReader: reader,
                                            activeSpaceDebounceInterval: 0)
        return (controller, gateway, provider)
    }

    func testAutomaticRestoreHonorsSharedSpacesGate() async {
        let (c, gateway, provider) = setUp(screens: [builtin], reader: UnavailableSpaceReader())
        c.spacesPreferenceCheck = { .sharedSpaces }
        _ = await c.restoreNow()
        provider.screensList = [builtin, external]
        let viaButton = await c.restoreNow()
        XCTAssertEqual(viaButton, .spacesUnsupported(.sharedSpaces), "버튼 경로는 거부한다")
        await c.workspaceChanged(automaticRestore: true)
        XCTAssertTrue(gateway.moveCalls.isEmpty, "공유 Spaces인데 자동 복원이 창을 옮겼다: \(gateway.moveCalls.map(\.target))")
    }

    func testResumeAfterSpacesTurnedOffCancelsWithSpacesReason() async {
        let (c, gateway, _) = setUp(screens: [builtin, external], reader: UnavailableSpaceReader())
        c.lockStateCheck = { .locked }
        _ = await c.restoreNow()
        XCTAssertTrue(c.hasOpenRestoreItems, "잠금 보류 항목이 남아야 한다")
        c.spacesPreferenceCheck = { .sharedSpaces }
        c.lockStateCheck = { .unlocked }
        await c.screenUnlocked()
        XCTAssertTrue(gateway.moveCalls.isEmpty, "공유 Spaces인데 잠금 해제 재개가 창을 옮겼다")
        XCTAssertEqual(c.lastResults.first?.entries.first?.outcome, .cancelled(.spacesUnsupported))
    }

    func testRemovalOnlySettleHonorsWakeSuppression() async {
        let a = ScreenInfo(id: "A", name: "A", frame: CGRect(x: 1000, y: 0, width: 1000, height: 1000), isBuiltin: false)
        let b = ScreenInfo(id: "B", name: "B", frame: CGRect(x: 2000, y: 0, width: 1000, height: 1000), isBuiltin: false)
        let provider = FakeScreenProvider()
        provider.screensList = [builtin, a, b]
        var settles: [DisplayWatcher.Settle] = []
        let watcher = DisplayWatcher(provider: provider, debounceInterval: 0.05, wakeSuppressionInterval: 10,
                                     isLocked: { false }, onSettled: { settles.append($0) }, onExternalScreensAppeared: {})
        watcher.systemDidWake()
        provider.screensList = [builtin, a] // 깨어날 때 B가 늦게 붙는다
        watcher.screenParametersChanged()
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(settles, [.changed(automaticRestore: false)], "깨어난 직후인데 자동 복원이 허용됐다")
    }

    func testCancelledQuitKeepsOpenRestoreItems() async {
        let (c, _, _) = setUp(screens: [builtin, external], reader: nil)
        c.lockStateCheck = { .locked }
        _ = await c.restoreNow()
        XCTAssertTrue(c.hasOpenRestoreItems, "잠금 보류 항목이 남아야 한다")
        _ = c.prepareForTermination() // 이후 저장 실패 대화상자에서 「취소」를 눌러 앱은 계속 실행된다
        XCTAssertTrue(c.hasOpenRestoreItems, "종료를 취소했는데 잠금 보류 항목이 사라졌다: \(c.lastResults)")
    }
}
