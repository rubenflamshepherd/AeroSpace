@testable import AppBundle
import Common
import Foundation
import Testing

@MainActor
@Suite(.serializedGlobally)
struct TreeCommandTest {
    init() { setUpWorkspacesForTests() }

    @Test func testParse() {
        testParseSingleCommandSucc("tree", TreeCmdArgs(rawArgs: []))
        assertEquals(parseCommand("tree --json").errorOrNil, "ERROR: Unknown flag '--json'")
    }

    @Test func testNestedContainersOfInvisibleWorkspace() async {
        let workspace = Workspace.get(byName: "a")
        let (width, height) = workspace.size
        workspace.rootTilingContainer.apply {
            TestWindow.new(id: 1, parent: $0, adaptiveWeight: width * 0.25)
            TilingContainer(parent: $0, adaptiveWeight: width * 0.75, .v, .tiles, index: INDEX_BIND_LAST).apply {
                TestWindow.new(id: 2, parent: $0, adaptiveWeight: height * 0.5)
                TilingContainer(parent: $0, adaptiveWeight: height * 0.5, .h, .accordion, index: INDEX_BIND_LAST).apply {
                    TestWindow.new(id: 3, parent: $0)
                    TestWindow.new(id: 4, parent: $0)
                }
            }
        }
        check(!workspace.isVisible)

        let accordion = container("accordion", "horizontal", width * 0.75, height * 0.5, [
            window(3, width * 0.75, height * 0.5),
            window(4, width * 0.75, height * 0.5),
        ])
        let column = container("tiles", "vertical", width * 0.75, height, [
            window(2, width * 0.75, height * 0.5),
            accordion,
        ])
        let root = container("tiles", "horizontal", width, height, [window(1, width * 0.25, height), column])
        await assertTree(of: "a", root: root)
    }

    @Test func testSizesAreTheOnesTheNextLayoutWouldApply() async {
        let workspace = Workspace.get(byName: "a")
        let (width, height) = workspace.size
        workspace.rootTilingContainer.apply {
            TestWindow.new(id: 1, parent: $0, adaptiveWeight: width * 0.5)
            TestWindow.new(id: 2, parent: $0, adaptiveWeight: width * 0.25)
            TestWindow.new(id: 3, parent: $0, adaptiveWeight: width * 0.75)
        }

        // The weights exceed the container by half of its width. The layout takes the excess from the children equally
        let excess = width * 0.5 / 3
        let root = container("tiles", "horizontal", width, height, [
            window(1, width * 0.5 - excess, height),
            window(2, width * 0.25 - excess, height),
            window(3, width * 0.75 - excess, height),
        ])
        await assertTree(of: "a", root: root)
    }

    @Test func testNonTilingWindows() async {
        let workspace = Workspace.get(byName: "a")
        let (width, height) = workspace.size
        TestWindow.new(id: 1, parent: workspace.rootTilingContainer, adaptiveWeight: width)
        TestWindow.new(id: 2, parent: workspace.floatingWindowsContainer)
        TestWindow.new(id: 3, parent: workspace.macOsNativeFullscreenWindowsContainer)
        TestWindow.new(id: 4, parent: workspace.macOsNativeHiddenAppsWindowsContainer)

        await assertTree(
            of: "a",
            root: container("tiles", "horizontal", width, height, [window(1, width, height)]),
            floating: [2],
            macosNativeFullscreen: [3],
            macosNativeHiddenApp: [4],
        )
    }

    @Test func testTombstonesAreOmitted() async {
        let workspace = Workspace.get(byName: "a")
        let (width, height) = workspace.size
        workspace.rootTilingContainer.apply {
            TestWindow.new(id: 1, parent: $0, adaptiveWeight: width * 0.5)
            TestWindow.new(id: 2, parent: $0, adaptiveWeight: width * 0.25).lifeStatus = .invisible
            TilingContainer(parent: $0, adaptiveWeight: width * 0.25, .v, .tiles, index: INDEX_BIND_LAST).apply {
                TestWindow.new(id: 3, parent: $0).lifeStatus = .dead
                $0.lifeStatus = .deadOrInvisible
            }
            TilingContainer(parent: $0, adaptiveWeight: width * 0.5, .v, .tiles, index: INDEX_BIND_LAST).apply {
                TestWindow.new(id: 4, parent: $0)
                TestWindow.new(id: 5, parent: $0).lifeStatus = .dead
                $0.lifeStatus = .mustBeFlattened
            }
        }

        // The container of window 4 is transparent because it must be flattened
        let root = container("tiles", "horizontal", width, height, [
            window(1, width * 0.5, height),
            window(4, width * 0.5, height),
        ])
        await assertTree(of: "a", root: root)
    }

    @Test func testAllWorkspaces() async {
        TestWindow.new(id: 1, parent: Workspace.get(byName: "b").rootTilingContainer)
        TestWindow.new(id: 2, parent: Workspace.get(byName: "a").rootTilingContainer)

        let workspaces = await runTree().map { $0["workspace"] as? String }
        assertEquals(workspaces, ["a", "b", "setUpWorkspacesForTests"])
    }
}

extension Workspace {
    @MainActor fileprivate var size: (width: CGFloat, height: CGFloat) {
        let rect = workspaceMonitorInfo.visibleRectPaddedByOuterGaps
        return (rect.width, rect.height)
    }
}

private func window(_ id: Int, _ width: CGFloat, _ height: CGFloat) -> [String: Any] {
    ["type": "window", "window-id": id, "width": width, "height": height]
}

private func container(_ layout: String, _ orientation: String, _ width: CGFloat, _ height: CGFloat, _ children: [[String: Any]]) -> [String: Any] {
    ["type": "container", "layout": layout, "orientation": orientation, "width": width, "height": height, "children": children]
}

@MainActor
private func runTree() async -> [[String: Any]] {
    let result = await parseCommand("tree").cmdOrDie.run(.defaultEnv, .emptyStdin)
    assertEquals(result.exitCode.rawValue, 0)
    assertEquals(result.stderr, [])
    let json = try? JSONSerialization.jsonObject(with: Data(result.stdout.joined(separator: "\n").utf8))
    return json as? [[String: Any]] ?? dieT("tree must print a JSON array of objects")
}

@MainActor
private func assertTree(
    of workspace: String,
    root: [String: Any],
    floating: [Int] = [],
    macosNativeFullscreen: [Int] = [],
    macosNativeHiddenApp: [Int] = [],
    sourceLocation: SourceLocation = #_sourceLocation,
) async {
    let actual = await runTree().first { $0["workspace"] as? String == workspace }
    let expected: [String: Any] = [
        "workspace": workspace,
        "root-container": root,
        "floating-windows": floating.map { ["window-id": $0] },
        "macos-native-fullscreen-windows": macosNativeFullscreen.map { ["window-id": $0] },
        "macos-native-hidden-app-windows": macosNativeHiddenApp.map { ["window-id": $0] },
    ]
    // NSDictionary compares the trees by value, and it compares numbers numerically
    #expect(actual as NSDictionary? == expected as NSDictionary, sourceLocation: sourceLocation)
}
