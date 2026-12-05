import AppKit
import RephraseCore

/// A small non-activating panel next to the mouse pointer: a spinner while Rephrase works, and
/// notices for about 5 s. It shows only fixed text or `Notice.message`, never draft or result.
final class FeedbackHUD {
    private static let noticeDuration: Duration = .seconds(5)
    private static let fadeDuration: TimeInterval = 0.12

    private var state = HUDState()
    private let panel = HUDPanel()
    private let stack = NSStackView()
    private var expiry: Task<Void, Never>?
    /// Pointer position when the HUD last left `.hidden`; not tracked afterwards.
    private var anchor: CGPoint?
    private var contentSize = CGSize.zero

    init() {
        let effect = NSVisualEffectView()
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        // A mask image also shapes the window shadow; a layer corner radius would not.
        let radius: CGFloat = 10, edge = radius * 2 + 1
        let mask = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        mask.resizingMode = .stretch
        effect.maskImage = mask

        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        // Without this, the stack drops its vertical insets next to a wrapping label.
        stack.setHuggingPriority(.defaultHigh, for: .vertical)
        stack.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            stack.topAnchor.constraint(equalTo: effect.topAnchor),
            stack.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
        ])
        panel.contentView = effect
    }

    func runStarted() {
        // A run's hint belongs at the current pointer, even if a notice is still showing.
        expiry?.cancel()
        expiry = nil
        apply(reanchor: true) { $0.runStarted() }
    }

    func runEnded() {
        apply { $0.runEnded() }
    }

    func noticeArrived(_ text: String) {
        apply { $0.noticeArrived(text) }
        expiry?.cancel()
        expiry = Task { [weak self] in
            try? await Task.sleep(for: Self.noticeDuration)
            guard !Task.isCancelled, let self else { return }
            self.apply { $0.noticeExpired() }
        }
    }

    // MARK: - Rendering

    private func apply(reanchor: Bool = false, _ change: (inout HUDState) -> Void) {
        let wasHidden = state.content == .hidden
        change(&state)
        render(wasHidden: wasHidden, reanchor: reanchor)
    }

    private func render(wasHidden: Bool, reanchor: Bool) {
        switch state.content {
        case .hidden:
            hide()
        case .working:
            let spinner = NSProgressIndicator()
            spinner.style = .spinning
            spinner.controlSize = .small
            spinner.isIndeterminate = true
            spinner.startAnimation(nil)
            setContent([spinner, label("Rephrase arbeitet …")])
            show(wasHidden: wasHidden, reanchor: reanchor)
        case .notice(let text):
            let icon = NSImageView(image: NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil) ?? NSImage())
            icon.contentTintColor = .systemYellow
            icon.setContentHuggingPriority(.required, for: .horizontal)
            let message = label(text)
            message.maximumNumberOfLines = 0
            message.lineBreakMode = .byWordWrapping
            message.preferredMaxLayoutWidth = 360
            setContent([icon, message])
            show(wasHidden: wasHidden, reanchor: reanchor)
        }
    }

    private func label(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: NSFont.systemFontSize)
        field.textColor = .labelColor
        return field
    }

    private func setContent(_ views: [NSView]) {
        for old in stack.arrangedSubviews {
            stack.removeArrangedSubview(old)
            old.removeFromSuperview()
        }
        for view in views { stack.addArrangedSubview(view) }
        stack.layoutSubtreeIfNeeded()
        contentSize = stack.fittingSize
    }

    private func show(wasHidden: Bool, reanchor: Bool) {
        if wasHidden || reanchor || anchor == nil { anchor = NSEvent.mouseLocation }
        let mouse = anchor ?? NSEvent.mouseLocation
        // NSMouseInRect includes the top edge, where the pointer sits on a screen's top pixel row.
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        var origin = panel.frame.origin
        if let visibleFrame = screen?.visibleFrame {
            origin = HUDPlacement.origin(size: contentSize, mouse: mouse, visibleFrame: visibleFrame)
        }
        // One frame change, then refresh the shadow for the new shape.
        panel.setFrame(NSRect(origin: origin, size: contentSize), display: true)
        panel.invalidateShadow()
        if wasHidden {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Self.fadeDuration
                panel.animator().alphaValue = 1
            }
        } else {
            panel.alphaValue = 1
            panel.orderFrontRegardless()
        }
    }

    private func hide() {
        expiry?.cancel()
        expiry = nil
        anchor = nil
        for case let spinner as NSProgressIndicator in stack.arrangedSubviews { spinner.stopAnimation(nil) }
        panel.orderOut(nil)
        panel.alphaValue = 1
    }
}

/// Never key, never main, never activates the app: the target window keeps focus, so the
/// target guard sees no window change and ⌘V lands where the selection was.
private final class HUDPanel: NSPanel {
    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        level = .statusBar
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
