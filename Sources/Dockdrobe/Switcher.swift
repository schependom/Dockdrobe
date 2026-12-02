import AppKit
import DockCore
import SwiftUI

/// A small glass button in the corner of the desktop that opens into a list of Docks.
final class SwitcherController: NSObject {
    static let visibleKey = "showSwitcher"

    @Observable final class State {
        var isExpanded = false
        var failed = false
    }

    private let store: DockStore
    private let state = State()
    private let panel: SwitcherPanel
    private var monitors: [Any] = []
    /// The window stays large until the closing animation is done.
    private var hasRoomForPopup = false

    init(store: DockStore) {
        self.store = store
        panel = SwitcherPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: false)
        super.init()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.title = "Switch Dock"
        let content = FirstClickHostingView(rootView: SwitcherView(
            store: store, state: state,
            toggle: { [weak self] in self?.toggle() },
            choose: { [weak self] in self?.choose($0) }))
        content.sizingOptions = []  // `place()` alone decides the window's size.
        panel.contentView = content

        UserDefaults.standard.register(defaults: [Self.visibleKey: true])
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(refresh),
                           name: NSApplication.didChangeScreenParametersNotification, object: nil)
        center.addObserver(self, selector: #selector(refresh), name: UserDefaults.didChangeNotification, object: nil)
        refresh()
    }

    @objc nonisolated private func refresh() {
        Task { @MainActor in
            guard UserDefaults.standard.bool(forKey: Self.visibleKey) else {
                collapse()
                panel.orderOut(nil)
                return
            }
            place()
            panel.orderFrontRegardless()
        }
    }

    /// Sits in the bottom trailing corner, in line with the Dock when that's at the bottom.
    private func place() {
        guard let screen = NSScreen.screens.first else { return }
        let dockHeight = screen.visibleFrame.minY - screen.frame.minY
        let outer = SwitcherView.buttonSize + SwitcherView.margin * 2
        let bottom = max(screen.frame.minY, screen.frame.minY + (dockHeight - outer) / 2)
        let size = hasRoomForPopup
            ? CGSize(width: SwitcherView.popupWidth + SwitcherView.margin * 2,
                     height: SwitcherView.popupHeight(store.profiles.count) + SwitcherView.margin * 2)
            : CGSize(width: outer, height: outer)
        let frame = NSRect(x: screen.visibleFrame.maxX - size.width, y: bottom, width: size.width, height: size.height)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    private func toggle() { state.isExpanded ? collapse() : expand() }

    private func expand() {
        guard !store.isApplying, !state.isExpanded else { return }
        store.syncFromDock()
        // Grow the window and settle its layout first. Otherwise the button's move to the larger
        // window's corner becomes part of the animation.
        hasRoomForPopup = true
        place()
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.makeKey()
        DispatchQueue.main.async { self.animate { self.state.isExpanded = true } }

        let outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.collapse() }
        }
        let inside = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { [weak self] event in
            let isKey = event.type == .keyDown
            let isEscape = isKey && event.keyCode == 53
            let window = event.windowNumber
            MainActor.assumeIsolated {
                guard let self else { return }
                if isEscape || (!isKey && window != self.panel.windowNumber) { self.collapse() }
            }
            return isEscape ? nil : event
        }
        monitors = [outside, inside].compactMap { $0 }
    }

    private func collapse() {
        guard state.isExpanded else { return }
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        animate { self.state.isExpanded = false } completion: {
            guard !self.state.isExpanded else { return }
            self.hasRoomForPopup = false
            self.place()
        }
    }

    private func choose(_ id: UUID) {
        collapse()
        Task {
            store.errorMessage = nil
            await store.activate(id)
            place()
            guard store.errorMessage != nil else { return }
            state.failed = true
            try? await Task.sleep(for: .seconds(2))
            state.failed = false
        }
    }

    private func animate(_ change: @escaping () -> Void, completion: @escaping () -> Void = {}) {
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(reduced ? .linear(duration: 0.15) : .smooth(duration: 0.2),
                      completionCriteria: .removed) {
            change()
        } completion: {
            completion()
        }
    }
}

private final class SwitcherPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Reacts to the first click even though the app isn't active.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct SwitcherView: View {
    static let buttonSize: CGFloat = 40
    static let margin: CGFloat = 10
    static let popupWidth: CGFloat = 270
    private static let rowHeight: CGFloat = 52
    static func popupHeight(_ count: Int) -> CGFloat { min(CGFloat(max(count, 1)) * rowHeight, rowHeight * 8) + 16 }

    let store: DockStore
    let state: SwitcherController.State
    let toggle: () -> Void
    let choose: (UUID) -> Void

    var body: some View {
        SwitcherGlass(
            progress: state.isExpanded ? 1 : 0,
            popupSize: CGSize(width: Self.popupWidth, height: Self.popupHeight(store.profiles.count)),
            buttonSize: Self.buttonSize,
            popup: popup, button: button)
            .padding(Self.margin)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    }

    private var button: some View {
        Button(action: toggle) {
            Image(systemName: state.failed ? "exclamationmark" : "arrow.left.arrow.right")
                .font(.system(size: 15, weight: .semibold))
                .frame(width: Self.buttonSize, height: Self.buttonSize)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help("Switch Dock")
        .accessibilityLabel("Switch Dock")
    }

    private var popup: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(store.profiles) { profile in
                    SwitcherRow(profile: profile, isActive: profile.id == store.activeID) {
                        if profile.id == store.activeID && !store.hasUnappliedEdits { toggle() } else { choose(profile.id) }
                    }
                    .frame(height: Self.rowHeight)
                }
            }
            .padding(8)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .frame(width: Self.popupWidth, height: Self.popupHeight(store.profiles.count))
    }
}

/// One piece of glass that grows out of its bottom trailing corner.
///
/// Everything follows `progress`, so the contents stay pinned to that corner on every frame instead
/// of SwiftUI animating their positions separately.
private struct SwitcherGlass<Popup: View, ButtonLabel: View>: View, @MainActor Animatable {
    var progress: Double
    let popupSize: CGSize
    let buttonSize: CGFloat
    let popup: Popup
    let button: ButtonLabel

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let width = buttonSize + (popupSize.width - buttonSize) * progress
        let height = buttonSize + (popupSize.height - buttonSize) * progress
        let shape = RoundedRectangle(cornerRadius: buttonSize / 2 + (24 - buttonSize / 2) * progress)
        ZStack(alignment: .bottomTrailing) {
            popup.opacity(progress).allowsHitTesting(progress > 0.5).accessibilityHidden(progress < 0.5)
            button.opacity(1 - progress).allowsHitTesting(progress <= 0.5).accessibilityHidden(progress >= 0.5)
        }
        .frame(width: width, height: height, alignment: .bottomTrailing)
        .clipShape(shape)
        .contentShape(shape)
        .glassEffect(.regular, in: shape)
    }
}

private struct SwitcherRow: View {
    let profile: DockProfile
    let isActive: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ProfileBadge(profile: profile, size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(profile.name).fontWeight(.medium).lineLimit(1)
                    Text(profile.summary).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if isActive { Image(systemName: "checkmark.circle.fill").foregroundStyle(profile.color) }
            }
            .padding(.horizontal, 10)
            .frame(maxHeight: .infinity)
            .background(hovering ? AnyShapeStyle(.primary.opacity(0.1)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 16))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(isActive ? "\(profile.name), in use" : "Switch to \(profile.name)")
    }
}
