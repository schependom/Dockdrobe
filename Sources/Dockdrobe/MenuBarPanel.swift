import AppKit
import DockCore
import SwiftUI

struct MenuBarPanel: View {
    let store: DockStore
    let loginItem: LoginItem
    let edit: () -> Void
    @AppStorage(SwitcherController.visibleKey) private var showSwitcher = true
    @Environment(\.dismiss) private var dismiss
    private static let rowHeight: CGFloat = 90
    private static let rowSpacing: CGFloat = 6

    var body: some View {
        VStack(spacing: 6) {
            ScrollView {
                VStack(spacing: Self.rowSpacing) {
                    ForEach(store.profiles) { profile in
                        MenuBarRow(profile: profile, isActive: profile.id == store.activeID) {
                            dismiss()
                            guard profile.id != store.activeID || store.hasUnappliedEdits else { return }
                            Task { await store.activate(profile.id) }
                        }
                        .frame(height: Self.rowHeight)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(CGFloat(store.profiles.count), 5.5) * (Self.rowHeight + Self.rowSpacing) - Self.rowSpacing)
            .disabled(store.isApplying)
            Button {
                dismiss()
                edit()
            } label: {
                Label("Edit Docks…", systemImage: "slider.horizontal.3").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .padding(.top, 4)

            Divider().padding(.vertical, 6)
            option("Switch button on the desktop", $showSwitcher)
            option("Open at login", Binding(get: { loginItem.isEnabled }, set: { loginItem.set($0) }))
            if let problem = loginItem.problem {
                Text(problem).font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
            }

            Divider().padding(.vertical, 6)
            Button { NSApp.terminate(nil) } label: {
                Label("Quit Dockdrobe", systemImage: "power").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            .help("Also removes the switch button from the desktop")
        }
        .padding(10)
        .frame(width: width)
        .onAppear {
            store.syncFromDock()
            loginItem.refresh()
        }
    }

    /// Wide enough for the largest Dock, within reason. Beyond that its icons shrink.
    private var width: CGFloat {
        min(max((store.profiles.map { MiniDock.idealWidth($0.contents) }.max() ?? 0) + 36, 340), 640)
    }

    private func option(_ title: String, _ isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
            Spacer()
            Toggle(title, isOn: isOn).labelsHidden().toggleStyle(.switch).controlSize(.mini)
        }
        .padding(.horizontal, 4)
    }
}

private struct MenuBarRow: View {
    let profile: DockProfile
    let isActive: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                HStack(spacing: 10) {
                    ProfileBadge(profile: profile)
                    Text(profile.name).fontWeight(.medium).lineLimit(1)
                    Spacer(minLength: 0)
                    if isActive { Image(systemName: "checkmark.circle.fill").foregroundStyle(profile.color) }
                    PositionIcon(orientation: profile.contents.settings.orientation)
                }
                MiniDock(contents: profile.contents)
            }
            .padding(8)
            .background(hovering || isActive ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 14))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel((isActive ? "\(profile.name), in use" : "Switch to \(profile.name)")
            + ", \(PositionIcon.description(profile.contents.settings.orientation))")
    }
}

/// A small screen with the Dock on the edge where it sits.
private struct PositionIcon: View {
    let orientation: DockSettings.Orientation

    private var alignment: Alignment {
        switch orientation {
        case .left: .leading
        case .bottom: .bottom
        case .right: .trailing
        }
    }

    var body: some View {
        RoundedRectangle(cornerRadius: 4).strokeBorder(.secondary, lineWidth: 1.2)
            .frame(width: 26, height: 18)
            .overlay(alignment: alignment) {
                Capsule().fill(.primary)
                    .frame(width: orientation == .bottom ? 13 : 3, height: orientation == .bottom ? 3 : 9)
                    .padding(3)
            }
            .help(Self.description(orientation))
    }

    static func description(_ orientation: DockSettings.Orientation) -> String {
        switch orientation {
        case .left: "On the left"
        case .bottom: "At the bottom"
        case .right: "On the right"
        }
    }
}

/// The whole Dock in one line, as large as fits. It lies flat even when the Dock is on a side.
private struct MiniDock: View {
    let contents: DockContents

    var body: some View {
        GeometryReader { proxy in
            let model = Self.model(contents, in: proxy.size)
            DockView(model: model, settings: contents.settings, showsLabel: false, revealed: true)
                .offset(y: model.margin + model.thickness / 2 - proxy.size.height / 2)
        }
        .frame(height: 34)
    }

    static func idealWidth(_ contents: DockContents) -> CGFloat {
        let model = model(contents, in: CGSize(width: 10_000, height: 34))
        return (model.length + model.padding * 2) / 0.97
    }

    private static func model(_ contents: DockContents, in size: CGSize) -> DockModel {
        var flat = contents
        flat.settings.orientation = .bottom
        flat.settings.tileSize = 22
        return DockModel(contents: flat, stage: size, screen: size, focus: 0, amount: 0)
    }
}
