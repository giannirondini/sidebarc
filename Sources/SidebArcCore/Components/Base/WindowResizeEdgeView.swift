import AppKit

/// A thin transparent strip along a window edge or corner: shows the resize cursor
/// and resizes the window by dragging. The system's own resize zone is thin and lies
/// mostly outside the window, so the cursor rarely changed at its edges.
final class WindowResizeEdgeView: NSView {
    struct Edges: OptionSet {
        let rawValue: Int
        static let left = Edges(rawValue: 1)
        static let right = Edges(rawValue: 2)
        static let bottom = Edges(rawValue: 4)
    }

    let edges: Edges
    private let onResizeEnd: (NSWindow) -> Void
    private var dragStartFrame: NSRect = .zero
    private var dragStartMouse: NSPoint = .zero
    private var isDragging = false

    init(edges: Edges, onResizeEnd: @escaping (NSWindow) -> Void) {
        self.edges = edges
        self.onResizeEnd = onResizeEnd
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// The window frame after dragging `edges` by `delta` (AppKit coordinates, y up) from
    /// `frame`, clamped to the size limits; the opposite edges stay where they are.
    static func resizedFrame(
        from frame: NSRect, edges: Edges, delta: NSPoint, minSize: NSSize, maxSize: NSSize
    ) -> NSRect {
        var result = frame
        if edges.contains(.left) {
            result.size.width = min(max(frame.width - delta.x, minSize.width), maxSize.width)
            result.origin.x = frame.maxX - result.width
        } else if edges.contains(.right) {
            result.size.width = min(max(frame.width + delta.x, minSize.width), maxSize.width)
        }
        if edges.contains(.bottom) {
            result.size.height = min(max(frame.height - delta.y, minSize.height), maxSize.height)
            result.origin.y = frame.maxY - result.height
        }
        return result
    }

    private var cursor: NSCursor {
        let horizontal = edges.contains(.left) || edges.contains(.right)
        let vertical = edges.contains(.bottom)
        if horizontal && vertical {
            if #available(macOS 15.0, *) {
                let position: NSCursor.FrameResizePosition = edges.contains(.left) ? .bottomLeft : .bottomRight
                return NSCursor.frameResize(position: position, directions: .all)
            }
            return .arrow
        }
        return horizontal ? .resizeLeftRight : .resizeUpDown
    }

    // The sidebar is rarely the key window: cursor rects would not apply to it.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    override func mouseEntered(with event: NSEvent) {
        updateCursorAtMouseLocation()
    }

    override func mouseExited(with event: NSEvent) {
        updateCursorAtMouseLocation()
    }

    private func updateCursorAtMouseLocation() {
        guard let window, let content = window.contentView else {
            NSCursor.arrow.set()
            return
        }
        let point = content.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        if let edge = content.hitTest(point) as? WindowResizeEdgeView {
            edge.cursor.set()
        } else {
            NSCursor.arrow.set()
            window.invalidateCursorRects(for: content)
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        dragStartFrame = window.frame
        dragStartMouse = NSEvent.mouseLocation
        isDragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window else { return }
        isDragging = true
        let mouse = NSEvent.mouseLocation
        let frame = Self.resizedFrame(
            from: dragStartFrame,
            edges: edges,
            delta: NSPoint(x: mouse.x - dragStartMouse.x, y: mouse.y - dragStartMouse.y),
            minSize: window.minSize,
            maxSize: window.maxSize
        )
        window.setFrame(frame, display: true)
    }

    override func mouseUp(with event: NSEvent) {
        if isDragging, let window {
            isDragging = false
            onResizeEnd(window)
        }
        updateCursorAtMouseLocation()
    }

    /// Adds the left, right and bottom strips and the two bottom corners on top of `host`,
    /// and returns them.
    @discardableResult
    static func install(in host: NSView, onResizeEnd: @escaping (NSWindow) -> Void) -> [WindowResizeEdgeView] {
        var installed: [WindowResizeEdgeView] = []
        let thickness = ThemeConstants.Sizing.windowResizeEdgeThickness
        let corner = ThemeConstants.Sizing.windowResizeCornerSize

        func add(_ edges: Edges, _ constraints: (WindowResizeEdgeView) -> [NSLayoutConstraint]) {
            let view = WindowResizeEdgeView(edges: edges, onResizeEnd: onResizeEnd)
            view.translatesAutoresizingMaskIntoConstraints = false
            host.addSubview(view)
            NSLayoutConstraint.activate(constraints(view))
            installed.append(view)
        }

        // The corners go on top of the strips, so they win where they overlap.
        add(.left) {
            [$0.leadingAnchor.constraint(equalTo: host.leadingAnchor),
             $0.topAnchor.constraint(equalTo: host.topAnchor),
             $0.bottomAnchor.constraint(equalTo: host.bottomAnchor),
             $0.widthAnchor.constraint(equalToConstant: thickness)]
        }
        add(.right) {
            [$0.trailingAnchor.constraint(equalTo: host.trailingAnchor),
             $0.topAnchor.constraint(equalTo: host.topAnchor),
             $0.bottomAnchor.constraint(equalTo: host.bottomAnchor),
             $0.widthAnchor.constraint(equalToConstant: thickness)]
        }
        add(.bottom) {
            [$0.leadingAnchor.constraint(equalTo: host.leadingAnchor),
             $0.trailingAnchor.constraint(equalTo: host.trailingAnchor),
             $0.bottomAnchor.constraint(equalTo: host.bottomAnchor),
             $0.heightAnchor.constraint(equalToConstant: thickness)]
        }
        if #available(macOS 15.0, *) {
            add([.left, .bottom]) {
                [$0.leadingAnchor.constraint(equalTo: host.leadingAnchor),
                 $0.bottomAnchor.constraint(equalTo: host.bottomAnchor),
                 $0.widthAnchor.constraint(equalToConstant: corner),
                 $0.heightAnchor.constraint(equalToConstant: corner)]
            }
            add([.right, .bottom]) {
                [$0.trailingAnchor.constraint(equalTo: host.trailingAnchor),
                 $0.bottomAnchor.constraint(equalTo: host.bottomAnchor),
                 $0.widthAnchor.constraint(equalToConstant: corner),
                 $0.heightAnchor.constraint(equalToConstant: corner)]
            }
        }
        return installed
    }
}
