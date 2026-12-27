import AppKit
import SwiftUI

/// Transparent window that floats above everything, including full-screen games,
/// and never takes focus or clicks unless it is being moved.
@MainActor
final class OverlayPanel: NSPanel {
    private static let panelSize = NSSize(width: 260, height: 450)
    private static let positionKey = "overlayTopLeft"
    private let state: VoiceState
    private let content = DragView(frame: NSRect(origin: .zero, size: panelSize))
    var onKeepPosition: (() -> Void)?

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

        let hosting = NSHostingView(rootView: OverlayView(state: state))
        hosting.sizingOptions = []
        hosting.frame = content.bounds
        hosting.autoresizingMask = [.width, .height]
        content.addSubview(hosting)
        content.addSubview(content.button)
        content.button.target = self
        content.button.action = #selector(keepPosition)
        contentView = content
        restorePosition()
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func setPlacing(_ placing: Bool) {
        state.isPlacing = placing
        ignoresMouseEvents = !placing
        content.button.isHidden = !placing
        if !placing { savePosition() }
    }

    @objc private func keepPosition() { onKeepPosition?() }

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

/// Lets the whole panel be dragged, except for the button; only receives clicks while the panel accepts them.
private final class DragView: NSView {
    let button: NSButton

    override init(frame: NSRect) {
        button = NSButton(title: tr("Keep This Position"), target: nil, action: nil)
        super.init(frame: frame)
        button.controlSize = .large
        button.bezelColor = .controlAccentColor
        button.sizeToFit()
        button.setFrameOrigin(NSPoint(x: (frame.width - button.frame.width) / 2, y: 14))
        button.isHidden = true
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? {
        !button.isHidden && button.frame.contains(convert(point, from: superview)) ? button : self
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
}
