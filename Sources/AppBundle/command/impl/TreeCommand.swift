import AppKit
import Common

struct TreeCommand: Command {
    let args: TreeCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = false

    func run(_ env: CmdEnv, _ io: CmdIo) -> BinaryExitCode {
        JSONEncoder.aeroSpaceDefault.encodeToString(Workspace.all.map(WorkspaceDto.init)).map { .succ(io.out($0)) }
            ?? .fail(io.err("Failed to encode JSON"))
    }
}

// periphery:ignore - Encodable
private struct WorkspaceDto: Encodable {
    let workspace: String
    let rootContainer: TilingNodeDto
    var floatingWindows: [NonTilingWindowDto] = []
    var macosNativeFullscreenWindows: [NonTilingWindowDto] = []
    var macosNativeHiddenAppWindows: [NonTilingWindowDto] = []

    enum CodingKeys: String, CodingKey {
        case workspace
        case rootContainer = "root-container"
        case floatingWindows = "floating-windows"
        case macosNativeFullscreenWindows = "macos-native-fullscreen-windows"
        case macosNativeHiddenAppWindows = "macos-native-hidden-app-windows"
    }

    @MainActor
    init(_ workspace: Workspace) {
        self.workspace = workspace.name
        let rect = workspace.workspaceMonitorInfo.visibleRectPaddedByOuterGaps
        rootContainer = TilingNodeDto(workspace.rootTilingContainer, width: rect.width, height: rect.height)
        for child in workspace.children {
            switch child.nodeCases {
                case .tilingContainer: break // rootContainer
                case .floatingWindowsContainer: floatingWindows = child.nonTilingWindows
                case .macosFullscreenWindowsContainer: macosNativeFullscreenWindows = child.nonTilingWindows
                case .macosHiddenAppsWindowsContainer: macosNativeHiddenAppWindows = child.nonTilingWindows
                case .window,
                     .workspace,
                     .monitor,
                     .workspacesContainer,
                     .macosMinimizedWindowsContainer,
                     .macosPopupWindowsContainer:
                    illegalChildParentRelation(child: child, parent: workspace)
            }
        }
    }
}

// periphery:ignore - Encodable
private struct NonTilingWindowDto: Encodable {
    let windowId: OpaqueWindowId

    enum CodingKeys: String, CodingKey {
        case windowId = "window-id"
    }
}

extension TreeNode {
    fileprivate var nonTilingWindows: [NonTilingWindowDto] {
        allInhabitedLeafWindowsRecursive.map { NonTilingWindowDto(windowId: $0.windowId) }
    }
}

// periphery:ignore - Encodable
private struct TilingNodeDto: Encodable {
    let type: String
    /// The size that the next layout of the workspace assigns to the node, as if inner gaps were always zero
    let width: CGFloat
    let height: CGFloat
    var windowId: OpaqueWindowId? = nil
    var layout: String? = nil
    var orientation: String? = nil
    var children: [TilingNodeDto]? = nil

    enum CodingKeys: String, CodingKey {
        case type, width, height, layout, orientation, children
        case windowId = "window-id"
    }

    @MainActor
    init(_ node: TreeNode, width: CGFloat, height: CGFloat) {
        switch node.tilingTreeNodeCasesOrDie() {
            case .window(let window):
                type = "window"
                windowId = window.windowId
                self.width = width
                self.height = height
            case .tilingContainer(let container):
                let inhabitedChildren = container.inhabitedChildren
                if container.lifeStatus == .mustBeFlattened, let child = inhabitedChildren.singleOrNil() {
                    self = TilingNodeDto(child, width: width, height: height)
                    return
                }
                type = "container"
                self.width = width
                self.height = height
                layout = container.layout.rawValue
                orientation = switch container.orientation {
                    case .h: "horizontal"
                    case .v: "vertical"
                }
                // Weights are stale until the workspace is laid out. Keep the arithmetic in sync with layoutTiles
                let orientation = container.orientation
                let weights = inhabitedChildren.map { $0.getWeight(orientation) }
                let delta = ((orientation == .h ? width : height) - weights.reduce(0, +)).div(weights.count) ?? 0
                children = zip(inhabitedChildren, weights).map { child, weight in
                    switch container.layout {
                        case .tiles:
                            TilingNodeDto(
                                child,
                                width: orientation == .h ? weight + delta : width,
                                height: orientation == .v ? weight + delta : height,
                            )
                        case .accordion:
                            TilingNodeDto(child, width: width, height: height)
                    }
                }
        }
    }
}
