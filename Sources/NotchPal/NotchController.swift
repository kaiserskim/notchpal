import AppKit
import NotchPalCore
import Observation
import SwiftUI

@MainActor
enum NotchedScreen {
    /// Lets the app be developed and tested on a Mac without a notch.
    static let simulatesNotch = ProcessInfo.processInfo.environment["NOTCHPAL_SIMULATE_NOTCH"] == "1"

    static func find() -> (screen: NSScreen, geometry: NotchGeometry)? {
        for screen in NSScreen.screens {
            if let geometry = NotchGeometry(
                screenFrame: screen.frame, topInset: screen.safeAreaInsets.top,
                leftAreaWidth: screen.auxiliaryTopLeftArea?.width,
                rightAreaWidth: screen.auxiliaryTopRightArea?.width) {
                return (screen, geometry)
            }
        }
        if simulatesNotch, let screen = NSScreen.screens.first,
           let geometry = NotchGeometry(screenFrame: screen.frame, topInset: 32, leftAreaWidth: nil, rightAreaWidth: nil) {
            return (screen, geometry)
        }
        return nil
    }
}

/// Only takes the keyboard away from the app the user is working in while there
/// is something to type in.
final class NotchPanel: NSPanel {
    var acceptsTyping = false
    override var canBecomeKey: Bool { acceptsTyping }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        // A click on a button is not enough, it has to be a text field.
        becomesKeyOnlyIfNeeded = true
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
        // This app is never the active one.
        allowsToolTipsWhenApplicationIsInactive = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        // Like the notch itself, whatever the system appearance.
        appearance = NSAppearance(named: .darkAqua)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }

    // The default implementation pushes windows below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Decides what the notch shows, based on where the mouse is and what it drags.
@MainActor
final class NotchController {
    private let model = NotchModel()
    private let features: Features
    private let settings: Preferences
    private let openSettings: () -> Void

    private let panel = NotchPanel()
    private let preview = SnapPreview()
    private let windows = WindowMover()
    private var geometry: NotchGeometry?
    private var screen: NSScreen?

    private var monitors: [Any] = []
    private var pollTimer: Timer?
    private var activeTimer: Timer?
    private var hoverTask: Task<Void, Never>?

    // Drag in progress in another app.
    private var dragStart: CGPoint?
    private var dragPasteboardCount = 0
    private var draggedWindow: WindowInfo?

    // While open.
    private var openedByDrag = false
    private var pressBeganInside = false
    private var wasPressed = false
    private var outsideSince: Date?
    private var isTrackingMenu = false

    var hasNotch: Bool { geometry != nil }

    init(features: Features, openSettings: @escaping () -> Void) {
        self.features = features
        settings = features.settings
        self.openSettings = openSettings
        features.levels.hasNotch = { [weak self] in self?.hasNotch == true }
    }

    func start() {
        let container = DropContainerView(frame: .zero)
        container.onDragChange = { [weak self] inside in
            self?.model.isDropTarget = inside
            if inside { self?.settings.selectedTab = .files }
        }
        container.onDrop = { [weak self] pasteboard in
            guard let self, self.settings.showFiles else { return false }
            self.openedByDrag = false
            return self.features.shelf.add(from: pasteboard)
        }
        let root = RootView(model: model, features: features, close: { [weak self] in
            self?.close()
        }, openSettings: { [weak self] in
            self?.close()
            self?.openSettings()
        })
        let hosting = ClickThroughHostingView(rootView: root)
        hosting.sizingOptions = []
        hosting.safeAreaRegions = []
        container.addSubview(hosting)
        panel.contentView = container

        observe(NSApplication.didChangeScreenParametersNotification) { $0.updateScreen() }
        observe(NSApplication.didBecomeActiveNotification) { $0.watchPointerWhileActive() }
        observe(NSApplication.didResignActiveNotification) { $0.stopWatchingPointer() }
        observe(NSMenu.didBeginTrackingNotification) { $0.isTrackingMenu = true }
        observe(NSMenu.didEndTrackingNotification) { $0.isTrackingMenu = false }
        updateScreen()
        trackContent()
        if NSApp.isActive { watchPointerWhileActive() }

        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            self?.handle(event.type)
        }) {
            monitors.append(monitor)
        }
    }

    private func observe(_ name: Notification.Name, _ action: @escaping @MainActor @Sendable (NotchController) -> Void) {
        _ = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                if let self { action(self) }
            }
        }
    }

    // MARK: Screen

    private func updateScreen() {
        geometry = nil
        screen = nil
        if let found = NotchedScreen.find() {
            geometry = found.geometry
            screen = found.screen
        }
        close()
        guard let geometry else {
            // Lid closed, or a Mac without a notch.
            panel.orderOut(nil)
            return
        }
        model.notchSize = geometry.notch.size
        model.picker = SnapPicker(notchHeight: geometry.notch.height, canRestore: true)
        // The panel always has room for the largest state; SwiftUI animates inside it.
        let picker = SnapPicker(notchHeight: geometry.notch.height, canRestore: true, showsAll: true).size
        let size = CGSize(width: max(picker.width, model.openWidth) + 80,
                          height: max(picker.height, geometry.notch.height + NotchModel.bodyHeight + NotchModel.noteHeight) + 50)
        panel.setFrame(geometry.contentFrame(size: size), display: true)
        panel.orderFrontRegardless()
    }

    /// Keeps the notch in step with what there is to show.
    private func trackContent() {
        apply(withObservationTracking { content() } onChange: { [weak self] in
            Task { @MainActor in self?.trackContent() }
        })
    }

    private struct Content {
        let wings: Bool
        let tabs: [NotchTab]
        let tab: NotchTab
        let level: Level?
        let note: Bool
        let isRenaming: Bool
    }

    private func content() -> Content {
        let tabs = settings.tabs
        let tab = tabs.contains(settings.selectedTab) ? settings.selectedTab : tabs.first ?? settings.selectedTab
        return Content(
            wings: settings.showMusic && settings.showMusicInNotch && features.media.nowPlaying?.isPlaying == true,
            tabs: tabs, tab: tab, level: features.levels.level, note: features.status.isShown(on: tab),
            isRenaming: features.arrangements.renaming != nil)
    }

    private func apply(_ content: Content) {
        if model.showsWings != content.wings { model.showsWings = content.wings }
        if model.level != content.level {
            // Only coming and going moves the notch, not every step in between.
            let isStep = (model.level == nil) == (content.level == nil)
            withAnimation(isStep ? nil : .spring(response: 0.3, dampingFraction: 0.85)) { model.level = content.level }
        }
        if model.tabs != content.tabs { model.tabs = content.tabs }
        if model.tab != content.tab { model.tab = content.tab }
        if model.showsNote != content.note { model.showsNote = content.note }
        updateTyping(content.tab == .notes || (content.tab == .windows && content.isRenaming))
        if content.tabs.isEmpty, model.mode == .open { close() }
    }

    // MARK: Typing

    private var isTyping: Bool { panel.isKeyWindow }

    private func updateTyping(_ isWanted: Bool) {
        let isWanted = isWanted && model.mode == .open
        guard panel.acceptsTyping != isWanted else { return }
        panel.acceptsTyping = isWanted
        if !isWanted {
            returnKeyboard()
        } else if model.tab == .windows {
            // Renaming was asked for, so there is no need to click the name again.
            panel.makeKey()
        }
    }

    /// Gives the keyboard back to the window that had it before.
    private func returnKeyboard() {
        guard panel.isKeyWindow else { return }
        panel.makeFirstResponder(nil)
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }

    private func contentFrame(_ mode: NotchModel.Mode? = nil) -> CGRect {
        geometry?.contentFrame(size: model.contentSize(for: mode ?? model.mode)) ?? .zero
    }

    // MARK: Pointer while NotchPal is active

    /// The event monitor only sees events sent to other apps. While this app is
    /// active, as it is after Settings was opened, look for the pointer instead.
    private func watchPointerWhileActive() {
        activeTimer?.invalidate()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerMoved(NSEvent.mouseLocation) }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        activeTimer = timer
    }

    private func stopWatchingPointer() {
        activeTimer?.invalidate()
        activeTimer = nil
    }

    // MARK: Mouse events in other apps

    private func handle(_ type: NSEvent.EventType) {
        guard geometry != nil else { return }
        let location = NSEvent.mouseLocation
        switch type {
        case .mouseMoved:
            // The button is up, so a window drag ended without us noticing.
            if model.mode == .windows { close() }
            pointerMoved(location)
        case .leftMouseDown:
            dragStart = location
            dragPasteboardCount = NSPasteboard(name: .drag).changeCount
            // Before the drag moves it, because this is the frame to go back to.
            draggedWindow = settings.windowSnapping ? windows.window(at: location) : nil
            if model.mode == .closed, !model.tabs.isEmpty, NotchGeometry.hitArea(contentFrame()).contains(location) { open(byDrag: false) }
        case .leftMouseDragged:
            pointerDragged(location)
        case .leftMouseUp:
            finishWindowDrag()
            dragStart = nil
        default:
            break
        }
    }

    private func pointerMoved(_ location: CGPoint) {
        guard geometry != nil, model.mode == .closed, settings.openOnHover, !model.tabs.isEmpty else { return }
        guard NotchGeometry.hitArea(contentFrame()).contains(location) else {
            hoverTask?.cancel()
            hoverTask = nil
            return
        }
        guard hoverTask == nil else { return }
        // A short delay so that crossing the menu bar does not open the notch.
        hoverTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(self?.settings.hoverDelay ?? 0))
            guard !Task.isCancelled, let self else { return }
            self.hoverTask = nil
            if self.model.mode == .closed,
               NotchGeometry.hitArea(self.contentFrame()).contains(NSEvent.mouseLocation) {
                self.open(byDrag: false)
            }
        }
    }

    private func pointerDragged(_ location: CGPoint) {
        guard let geometry, dragStart != nil else { return }

        if model.mode == .windows {
            updateHoveredLayout(location)
            return
        }
        guard model.mode == .closed, geometry.fileTrigger.contains(location) else { return }

        let pasteboard = NSPasteboard(name: .drag)
        if pasteboard.changeCount != dragPasteboardCount {
            if settings.showFiles, DropContainerView.canAccept(pasteboard) { open(byDrag: true) }
        } else if geometry.windowTrigger.contains(location), let window = draggedWindow, let now = windows.currentInfo(of: window),
                  WindowMotion.classify(from: window.frame, to: now.frame) == .moved {
            model.picker = SnapPicker(notchHeight: geometry.notch.height, canRestore: windows.canRestore(window),
                                      showsAll: settings.showAllLayouts)
            model.canMoveWindows = WindowMover.isTrusted
            setMode(.windows)
            updateHoveredLayout(location)
        }
    }

    // MARK: Window snapping

    private func updateHoveredLayout(_ location: CGPoint) {
        let frame = contentFrame(.windows)
        guard NotchGeometry.hitArea(frame, side: 30, below: 30).contains(location) else {
            preview.hide()
            setMode(.closed)
            return
        }
        guard model.canMoveWindows else { return }
        let point = CGPoint(x: location.x - frame.minX, y: frame.maxY - location.y)
        let layout = model.picker.layout(at: point)
        guard layout != model.hoveredLayout else { return }
        model.hoveredLayout = layout
        if let layout, let target = targetFrame(for: layout) {
            if settings.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
            preview.show(ScreenSpace.flip(target, primaryHeight: WindowMover.primaryHeight), below: panel)
        } else {
            preview.hide()
        }
    }

    /// In Accessibility coordinates (top-left origin).
    private func targetFrame(for layout: SnapLayout) -> CGRect? {
        guard let visible = visibleArea, let window = draggedWindow else { return nil }
        return layout.frame(in: visible, gap: settings.windowGap) ?? windows.restoreFrame(for: window)
    }

    private var visibleArea: CGRect? {
        screen.map { ScreenSpace.flip($0.visibleFrame, primaryHeight: WindowMover.primaryHeight) }
    }

    private func finishWindowDrag() {
        guard model.mode == .windows else { return }
        let layout = model.hoveredLayout
        let needsPermission = !model.canMoveWindows
        preview.hide()
        setMode(.closed)
        if needsPermission {
            WindowMover.requestAccess()
        } else if let layout, let target = targetFrame(for: layout), let window = draggedWindow, let visibleArea {
            windows.move(window, to: target, within: visibleArea, isRestore: layout == .restore)
        }
    }

    // MARK: Opening and closing

    private func open(byDrag: Bool) {
        hoverTask?.cancel()
        hoverTask = nil
        openedByDrag = byDrag
        if byDrag { settings.selectedTab = .files } else if let tab = settings.openingTab { settings.selectedTab = tab }
        pressBeganInside = false
        wasPressed = NSEvent.pressedMouseButtons != 0
        outsideSince = nil
        features.shelf.refresh()
        features.notes.tidy()
        features.arrangements.refresh()
        features.levels.updateTap()
        setMode(.open)
        apply(content())
        if settings.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now) }

        // Polling only while open is simpler and more reliable than tracking
        // areas, which a panel that never becomes key does not always get.
        pollTimer?.invalidate()
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        // Lets the system combine this with other work.
        timer.tolerance = 0.025
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
        poll()
    }

    private func close() {
        pollTimer?.invalidate()
        pollTimer = nil
        preview.hide()
        setMode(.closed)
    }

    private func setMode(_ mode: NotchModel.Mode) {
        model.hoveredLayout = nil
        model.isDropTarget = false
        if mode != .open { panel.ignoresMouseEvents = true }
        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { model.mode = mode }
        if mode != .open { updateTyping(false) }
    }

    private func poll() {
        guard model.mode == .open else { return }
        let location = NSEvent.mouseLocation
        let inside = NotchGeometry.hitArea(contentFrame(), side: openedByDrag ? 24 : 6, below: openedByDrag ? 24 : 6)
            .contains(location)
        let pressed = NSEvent.pressedMouseButtons != 0
        if pressed && !wasPressed {
            pressBeganInside = inside
            // While typing the pointer may be anywhere, until it is used elsewhere.
            if isTyping && !inside && !isTrackingMenu { return close() }
        }
        wasPressed = pressed

        // Let clicks beside the visible content reach whatever is behind it.
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }

        // Stay open during a menu, or while dragging a file out or scrubbing.
        if inside || isTyping || isTrackingMenu || (pressed && pressBeganInside) {
            outsideSince = nil
        } else if let since = outsideSince {
            if Date().timeIntervalSince(since) > 0.3 { close() }
        } else {
            outsideSince = Date()
        }
    }
}

/// Accepts the first click even though the panel is never the key window.
final class ClickThroughHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
