import SwiftUI

struct ReelFinchBrandHeader: View {
    var body: some View {
        HStack(spacing: 20) {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color.accentColor.opacity(0.35), Color.clear],
                            center: .center,
                            startRadius: 10,
                            endRadius: 55
                        )
                    )
                    .frame(width: 100, height: 100)
                Image("ReelFinchMark")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 88, height: 88)
                    .foregroundStyle(.primary)
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text("ReelFinch")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                Text("Movies, TV, Anime, Motorsport & Music")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct ReelFinchWelcomeView: View {
    let chooseFolder: () -> Void
    let chooseFiles: () -> Void

    var body: some View {
        ContentUnavailableView {
            ReelFinchBrandHeader()
                .padding(.bottom, 8)
        } description: {
            VStack(spacing: 12) {
                Text("Give every file its proper name.")
                    .font(.headline)
                    .foregroundStyle(.primary)
                Text("Choose your media, confirm its metadata, and compare filenames before renaming.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                
                AdaptiveGlassContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        FeatureBadge(icon: "flag.checkered", text: "F1 & Motorsport")
                        FeatureBadge(icon: "server.rack", text: "Plex & Jellyfin")
                        FeatureBadge(icon: "lock.shield", text: "APFS In-Place Moves")
                        FeatureBadge(icon: "waveform", text: "Tags Untouched")
                    }
                }
                .padding(.top, 4)
            }
            .frame(maxWidth: 520)
        } actions: {
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    Button("Choose Folder…", systemImage: "folder.badge.plus", action: chooseFolder)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .accessibilityIdentifier("emptyChooseFolder")
                    Button("Choose Files…", systemImage: "doc.badge.plus", action: chooseFiles)
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .accessibilityIdentifier("emptyChooseFiles")
                }
                Text("Or drop one folder or media files from the same folder.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)
            }
        }
        .accessibilityIdentifier("reelfinchWelcome")
    }
}

private struct FeatureBadge: View {
    let icon: String
    let text: LocalizedStringKey

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.caption2)
                .foregroundStyle(Color.accentColor)
            Text(text)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .adaptiveGlass(in: Capsule())
    }
}
