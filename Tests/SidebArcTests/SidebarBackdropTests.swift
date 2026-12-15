import AppKit
import Testing
@testable import SidebArcCore

/// The window root: a behind-window blur that stays active when
/// the sidebar isn't key, with the main view filling it.
@MainActor
@Suite struct SidebarBackdropTests {
    init() {
        _ = NSApplication.shared
    }

    @Test func blurStaysActiveBehindTheWindowWithTheContentFillingIt() throws {
        let content = NSViewController()
        content.view = NSView()
        let backdrop = SidebarBackdropViewController(content: content, onResizeEnd: { _ in })

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 500),
                              styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.backgroundColor = .clear
        window.contentViewController = backdrop
        window.setContentSize(NSSize(width: 300, height: 500))
        backdrop.view.layoutSubtreeIfNeeded()

        let blur = try #require(backdrop.view as? NSVisualEffectView)
        #expect(blur.blendingMode == .behindWindow)
        #expect(blur.state == .active)
        #expect(content.view.superview === blur)
        #expect(content.view.frame == blur.bounds)
        #expect(backdrop.children.contains(content))
    }

    @Test func edgeDragsResizeTowardTheDraggedEdgeWithinTheSizeLimits() {
        let frame = NSRect(x: 100, y: 100, width: 340, height: 680)
        let minSize = NSSize(width: 280, height: 420)
        let maxSize = NSSize(width: 520, height: 10000)
        func resized(_ edges: WindowResizeEdgeView.Edges, _ dx: CGFloat, _ dy: CGFloat) -> NSRect {
            WindowResizeEdgeView.resizedFrame(
                from: frame, edges: edges, delta: NSPoint(x: dx, y: dy), minSize: minSize, maxSize: maxSize)
        }

        // The left edge moves; the right edge stays put.
        #expect(resized(.left, -50, 0) == NSRect(x: 50, y: 100, width: 390, height: 680))
        #expect(resized(.right, 50, 0) == NSRect(x: 100, y: 100, width: 390, height: 680))
        // The bottom edge moves; the top edge stays put.
        #expect(resized([.bottom], 0, -40) == NSRect(x: 100, y: 60, width: 340, height: 720))
        // Past the limits the window stops growing or shrinking, still anchored.
        #expect(resized(.left, -500, 0) == NSRect(x: -80, y: 100, width: 520, height: 680))
        #expect(resized(.right, -500, 0) == NSRect(x: 100, y: 100, width: 280, height: 680))
        #expect(resized([.bottom], 0, 500) == NSRect(x: 100, y: 360, width: 340, height: 420))
    }

    @Test func resizeHandlesTrackInactiveWindowsAndCompleteDrags() throws {
        let content = NSViewController()
        content.view = NSView()
        var completedWindows: [NSWindow] = []
        let backdrop = SidebarBackdropViewController(content: content) { completedWindows.append($0) }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 500),
                              styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.contentViewController = backdrop
        backdrop.view.layoutSubtreeIfNeeded()

        let edge = try #require(backdrop.view.subviews.compactMap { $0 as? WindowResizeEdgeView }.first)
        edge.updateTrackingAreas()
        let area = try #require(edge.trackingAreas.first)
        #expect(area.options.contains(.activeAlways))
        #expect(area.options.contains(.mouseEnteredAndExited))
        #expect(!area.options.contains(.cursorUpdate))

        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(
                with: type, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        edge.mouseDown(with: try event(.leftMouseDown))
        edge.mouseUp(with: try event(.leftMouseUp))
        #expect(completedWindows.isEmpty)
        edge.mouseDown(with: try event(.leftMouseDown))
        edge.mouseDragged(with: try event(.leftMouseDragged))
        edge.mouseUp(with: try event(.leftMouseUp))
        edge.mouseUp(with: try event(.leftMouseUp))
        #expect(completedWindows.count == 1)
        #expect(completedWindows.first === window)
    }

    /// While attached the height follows the browser: the bottom strip and corners
    /// go away (no cursor, no drag), and the side strips still reach the bottom.
    @Test func heightHandlesAreOffWhileHeightResizeIsNotAllowed() throws {
        let content = NSViewController()
        content.view = NSView()
        let backdrop = SidebarBackdropViewController(content: content) { _ in }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 500),
                              styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.contentViewController = backdrop
        window.setContentSize(NSSize(width: 300, height: 500))
        backdrop.view.layoutSubtreeIfNeeded()

        /// The edges of the handle under `point` (backdrop coordinates), or nil.
        func handle(at point: NSPoint) -> WindowResizeEdgeView.Edges? {
            let root = backdrop.view
            let inSuperview = root.superview.map { root.convert(point, to: $0) } ?? point
            return (root.hitTest(inSuperview) as? WindowResizeEdgeView)?.edges
        }
        let bottomMiddle = NSPoint(x: 150, y: 2)
        let bottomLeft = NSPoint(x: 2, y: 2)
        let leftMiddle = NSPoint(x: 2, y: 250)

        #expect(handle(at: bottomMiddle) == [.bottom])
        if #available(macOS 15.0, *) {
            #expect(handle(at: bottomLeft) == [.left, .bottom])
        }

        backdrop.allowsHeightResize = false
        #expect(handle(at: bottomMiddle) == nil)
        #expect(handle(at: bottomLeft) == [.left])
        #expect(handle(at: leftMiddle) == [.left])

        backdrop.allowsHeightResize = true
        #expect(handle(at: bottomMiddle) == [.bottom])
    }

    /// The handles stay in the window padding, so they never cover (and swallow
    /// clicks on) the content, such as the outer space bar buttons.
    @Test func resizeHandlesStayWithinTheWindowPadding() throws {
        let content = NSViewController()
        content.view = NSView()
        let backdrop = SidebarBackdropViewController(content: content) { _ in }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 500),
                              styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.contentViewController = backdrop
        // A bare content view has no size of its own, so set the window's after
        // attaching it, or every handle collapses into a 1x1 view.
        window.setContentSize(NSSize(width: 300, height: 500))
        backdrop.view.layoutSubtreeIfNeeded()
        #expect(backdrop.view.bounds.size == NSSize(width: 300, height: 500))

        let handles = backdrop.view.subviews.compactMap { $0 as? WindowResizeEdgeView }
        try #require(!handles.isEmpty)
        let contentArea = backdrop.view.bounds.insetBy(dx: LayoutConstants.windowPadding,
                                                       dy: LayoutConstants.windowPadding)
        for handle in handles {
            #expect(!handle.frame.intersects(contentArea), "\(handle.edges) handle at \(handle.frame)")
        }
    }
}
