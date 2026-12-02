import DockCore
import SwiftUI

struct SettingsEditor: View {
    @Binding var settings: DockSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Settings").font(.title3.bold())
            HStack(alignment: .top, spacing: 16) {
                card { sizeAndPosition }
                card { behavior }
            }
        }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) { content() }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 18))
            .toggleStyle(.switch)
            .controlSize(.small)
    }

    @ViewBuilder private var sizeAndPosition: some View {
        row("Position") {
            Picker("Position", selection: $settings.orientation) {
                Text("Left").tag(DockSettings.Orientation.left)
                Text("Bottom").tag(DockSettings.Orientation.bottom)
                Text("Right").tag(DockSettings.Orientation.right)
            }
            .pickerStyle(.segmented).fixedSize()
        }
        slider("Size", $settings.tileSize)
        row("Magnification") { Toggle("Magnification", isOn: $settings.magnification) }
        slider("Magnified size", $settings.largeSize).disabled(!settings.magnification)
        row("Space after last app") {
            Picker("Space after last app", selection: $settings.trailingSpace) {
                Text("None").tag(DockSettings.TrailingSpace.none)
                Text("Small").tag(DockSettings.TrailingSpace.small)
                Text("Regular").tag(DockSettings.TrailingSpace.regular)
            }
            .pickerStyle(.segmented).fixedSize()
        }
        .help("Sets apart apps that are open but not kept in this Dock")
        row("Minimize effect") {
            Picker("Minimize effect", selection: $settings.minimizeEffect) {
                Text("Genie").tag(DockSettings.MinimizeEffect.genie)
                Text("Scale").tag(DockSettings.MinimizeEffect.scale)
                Text("Suck").tag(DockSettings.MinimizeEffect.suck)
            }
            .fixedSize()
        }
    }

    @ViewBuilder private var behavior: some View {
        row("Hide automatically") { Toggle("Hide automatically", isOn: $settings.autohide) }
        row("Delay before showing") { seconds("Delay before showing", $settings.autohideDelay, [0, 0.25, 0.5, 1]) }
            .disabled(!settings.autohide)
        row("Show and hide speed") { seconds("Show and hide speed", $settings.autohideDuration, [0, 0.25, 0.5, 1]) }
            .disabled(!settings.autohide)
        row("Minimize into app icon") { Toggle("Minimize into app icon", isOn: $settings.minimizeToApplication) }
        row("Bounce opening apps") { Toggle("Bounce opening apps", isOn: $settings.animateLaunch) }
        row("Dots under open apps") { Toggle("Dots under open apps", isOn: $settings.showIndicators) }
        row("Suggested and recent apps") { Toggle("Suggested and recent apps", isOn: $settings.showRecents) }
    }

    private func row<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack {
            Text(title).font(.body)
            Spacer()
            content().labelsHidden()
        }
        .frame(minHeight: 22)
    }

    private func slider(_ title: String, _ value: Binding<Double>) -> some View {
        row(title) {
            HStack {
                Slider(value: value, in: 16...128).frame(width: 150)
                    .accessibilityLabel(title)
                Text("\(Int(value.wrappedValue))").monospacedDigit().foregroundStyle(.secondary)
                    .frame(width: 30, alignment: .trailing)
            }
        }
    }

    private func seconds(_ title: String, _ value: Binding<Double?>, _ presets: [Double]) -> some View {
        // A value set outside the app stays selectable.
        let options = Set(presets + [value.wrappedValue].compactMap { $0 }).sorted()
        return Picker(title, selection: value) {
            Text("Default").tag(Double?.none)
            Divider()
            ForEach(options, id: \.self) { option in
                Text(option == 0 ? "Instant" : "\(option.formatted()) s").tag(Double?.some(option))
            }
        }
        .fixedSize()
    }
}
