import AppKit
import SwiftUI

/// Transparent window that floats above everything, including full-screen games,
/// and never takes focus or clicks unless it is being moved.
@MainActor
final class OverlayPanel: NSPanel {
    private static let panelSize = NSSize(width: 260, height: 420)
    private static let positionKey = "overlayTopLeft"
    private let state: VoiceState

    init(state: VoiceState) {
        self.state = state
        super.init(
            contentRect: NSRect(origin: .zero, size: Self.panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let content = DragView(frame: NSRect(origin: .zero, size: Self.panelSize))
        let hosting = NSHostingView(rootView: OverlayView(state: state))
        hosting.sizingOptions = []
        hosting.frame = content.bounds
        hosting.autoresizingMask = [.width, .height]
        content.addSubview(hosting)
        contentView = content
        restorePosition()
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func setPlacing(_ placing: Bool) {
        state.isPlacing = placing
        ignoresMouseEvents = !placing
        if !placing { savePosition() }
    }

    /// Uses the saved spot, or the top left of the main screen if that spot is no longer on any screen.
    func restorePosition() {
        if let saved = UserDefaults.standard.string(forKey: Self.positionKey) {
            let topLeft = NSPointFromString(saved)
            let frame = NSRect(x: topLeft.x, y: topLeft.y - Self.panelSize.height,
                               width: Self.panelSize.width, height: Self.panelSize.height)
            let firstRow = NSRect(x: topLeft.x, y: topLeft.y - 40, width: 80, height: 40)
            if NSScreen.screens.contains(where: { $0.frame.intersects(firstRow) }) {
                setFrameOrigin(frame.origin)
                return
            }
        }
        guard let screen = NSScreen.screens.first?.visibleFrame else { return }
        setFrameTopLeftPoint(NSPoint(x: screen.minX + 24, y: screen.maxY - 120))
    }

    private func savePosition() {
        UserDefaults.standard.set(NSStringFromPoint(NSPoint(x: frame.minX, y: frame.maxY)), forKey: Self.positionKey)
    }

    /// Borderless windows may sit anywhere, also under the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Lets the whole panel be dragged; only receives clicks while the panel accepts them.
private final class DragView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { self }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
}
