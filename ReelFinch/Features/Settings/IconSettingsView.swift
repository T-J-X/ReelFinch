import SwiftUI

@MainActor
struct IconSettingsView: View {
    @Bindable var icons: AppIconPreferences

    var body: some View {
        Form {
            Section("Dock Icon") {
                Text("Choose a look for ReelFinch. Each style follows your Mac’s light or dark appearance.")
                    .font(.callout)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                    ForEach(AppIconStyle.allCases) { style in
                        IconStyleButton(style: style, selection: $icons.style)
                    }
                }
                .padding(.vertical, 4)
                Text("Changes the Dock icon. Finder uses the icon included with the installed app.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if icons.isUsingDefaultFallback {
                    Label("This artwork is unavailable. The system default icon is shown.", systemImage: "exclamationmark.circle")
                        .font(.callout)
                }
                Button("Use System Default") { icons.style = .system }
                    .disabled(icons.style == .system)
                    .accessibilityIdentifier("restoreSystemAppIcon")
            }
            Section("Menu Bar") {
                Toggle("Show ReelFinch in the menu bar", isOn: $icons.showMenuBarIcon)
                    .accessibilityIdentifier("showMenuBarIcon")
                Text("While ReelFinch is running, open the workspace and quick actions from the menu bar.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

@MainActor
private struct IconStyleButton: View {
    let style: AppIconStyle
    @Binding var selection: AppIconStyle

    private var isSelected: Bool { selection == style }

    var body: some View {
        Button {
            withAnimation(.snappy(duration: 0.25)) {
                selection = style
            }
        } label: {
            VStack(spacing: 6) {
                Image(style.assetName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 76, height: 76)
                    .accessibilityHidden(true)
                HStack(spacing: 4) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                        .accessibilityHidden(true)
                    Text(style.title)
                        .font(.caption.weight(.semibold))
                }
                Text(style.detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(minHeight: 28, alignment: .top)
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .background(isSelected ? Color.accentColor.opacity(0.10) : Color.clear, in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(isSelected ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: isSelected ? 2 : 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .help(Text(style.detail))
        .accessibilityLabel(Text(style.title))
        .accessibilityValue(isSelected ? Text("Selected") : Text("Not Selected"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("appIcon.\(style.rawValue)")
    }
}
