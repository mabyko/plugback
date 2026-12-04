import CoreGraphics
import XCTest
@testable import PlugbackKit

/// Space identity는 opaque name 하나다. 순서 힌트는 표시용이라 Mission Control에서 순서를 바꿔도 같은 Space다 (DSK04).
@MainActor
final class SpaceIdentityTests: XCTestCase {
    private let external = ScreenInfo(id: "EXT", name: "Ext", frame: CGRect(x: 1000, y: 0, width: 1000, height: 1000), isBuiltin: false)
    private var key: WorkspaceKey { WorkspaceKey(screenIDs: [external.id]) }

    private func placement(id: UUID = UUID(), order: Int) -> WindowPlacement {
        WindowPlacement(id: id, bundleID: "com.app", displayName: "App", screenID: external.id,
                        space: SpaceHint(opaqueName: "X", localOrderHint: order),
                        unitRect: UnitRect(x: 0, y: 0, width: 0.5, height: 0.5))
    }

    func testSpaceGroupIDsStayUniqueAfterReorder() {
        // 순서를 바꾼 뒤 수집은 화면의 Space 목록을 새 순서로 갱신하지만, 관찰하지 못한 자리는 옛 순서 힌트를 유지한다.
        let screen = ScreenRecord(id: external.id, name: "Ext",
                                  regularSpaces: [SpaceHint(opaqueName: "Y", localOrderHint: 1), SpaceHint(opaqueName: "X", localOrderHint: 2)])
        let record = WorkspaceRecord(key: key, saved: WorkspaceSnapshot(key: key, screens: [screen], placements: [placement(order: 1)]))
        let groups = PlugbackController.spaceGroups(record: record, screenID: external.id, snapshot: nil,
                                                    targetConnected: false, outcomes: [:], labels: [:])
        XCTAssertEqual(groups.map(\.id), ["regular:Y", "regular:X"], "중복 그룹 id")
        XCTAssertEqual(groups.last?.apps.count, 1, "X Space 그룹에 앱이 보이지 않는다")
    }

    func testOrderHintAloneIsNotAContentChange() {
        let screen = ScreenRecord(id: external.id, name: "Ext")
        let id = UUID()
        let before = placement(id: id, order: 1)
        let after = placement(id: id, order: 2)
        XCTAssertTrue(WorkspaceSnapshot(key: key, screens: [screen], placements: [before])
            .contentEquals(WorkspaceSnapshot(key: key, screens: [screen], placements: [after])),
                      "같은 Space의 순서 힌트만 달라도 자동 저장할 변경으로 봤다")
    }
}
