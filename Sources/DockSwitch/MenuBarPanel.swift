import AppKit
import DockCore
import SwiftUI

struct MenuBarPanel: View {
    let store: DockStore
    let loginItem: LoginItem
    let edit: () -> Void
    @AppStorage(SwitcherController.visibleKey) private var showSwitcher = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 6) {
            ForEach(store.profiles) { profile in
                MenuBarRow(profile: profile, isActive: profile.id == store.activeID) {
                    dismiss()
                    Task { await store.activate(profile.id) }
                }
                .disabled(store.isApplying || (profile.id == store.activeID && !store.hasUnappliedEdits))
            }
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
                Label("Quit DockSwitch", systemImage: "power").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            .help("Also removes the switch button from the desktop")
        }
        .padding(10)
        .frame(width: 320)
        .onAppear {
            store.syncFromDock()
            loginItem.refresh()
        }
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

    private var icons: [DockTile] {
        Array((profile.contents.apps + profile.contents.others).filter { !$0.kind.isSpacer }.prefix(9))
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ProfileBadge(profile: profile, size: 34)
                VStack(alignment: .leading, spacing: 4) {
                    Text(profile.name).fontWeight(.medium).lineLimit(1)
                    HStack(spacing: 2) {
                        ForEach(icons) { tile in
                            Image(nsImage: IconCache.icon(for: tile)).resizable().scaledToFit().frame(width: 18, height: 18)
                        }
                    }
                }
                Spacer(minLength: 0)
                if isActive { Image(systemName: "checkmark.circle.fill").foregroundStyle(profile.color) }
            }
            .padding(8)
            .background(hovering || isActive ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 14))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(isActive ? "\(profile.name), in use" : "Switch to \(profile.name)")
    }
}
