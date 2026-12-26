import SwiftUI
import ReelFinchDomain

@MainActor
struct AnimeMappingSheet: View {
    @Bindable var model: AnimeMappingModel
    let library: LibraryModel
    @Environment(\.dismiss) private var dismiss
    @State private var saveError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    AnimeMappingHeader(currentName: model.currentName, selection: model.originalSelection)
                        .padding(20)
                    Divider()
                    AnimeMappingFields(model: model)
                        .padding(20)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Catalog Episodes → Target Episodes").font(.headline)
                        Text("Keep each catalog episode attached to its target number. Edit the numbers below or use Target Episodes above; every source episode needs one distinct, ascending target number.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 10)
                    AnimeMappingTable(model: model, rows: model.rows)
                        .frame(height: 260)
                        .accessibilityIdentifier("animeMappingTable")
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Unknown titles and filler/recap flags stay unknown. Missing titles can block a filename template that requires them; a confirmed mapping does not fill in catalog facts.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let message = saveError ?? model.validationMessage {
                            HStack(spacing: 6) {
                                Image(systemName: "exclamationmark.circle.fill")
                                    .foregroundStyle(.orange)
                                Text(message)
                                    .font(.callout)
                                    .foregroundStyle(.primary)
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                            .accessibilityIdentifier("animeMappingValidation")
                        }
                        Toggle("I checked the series and episode mapping against my library's episode ordering.", isOn: $model.userReviewed)
                            .toggleStyle(.checkbox)
                            .accessibilityIdentifier("animeMappingReviewed")
                        Text("This confirms metadata only. Review Changes… will still show the final filenames and folders before changing files.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(20)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                Button("Cancel", role: .cancel, action: cancel)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Confirm Episode Mapping", action: confirm)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.canConfirm)
                    .accessibilityIdentifier("confirmAnimeMapping")
            }
            .padding(20)
        }
        .frame(minWidth: 700, idealWidth: 780, minHeight: 660, idealHeight: 750)
    }

    private func cancel() {
        model.cancel()
        dismiss()
    }

    private func confirm() {
        saveError = library.confirmAnimeMapping()
        if saveError == nil { dismiss() }
    }
}

private struct AnimeMappingHeader: View {
    let currentName: String
    let selection: MetadataSelection

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Map Anime Episodes").font(.title2.bold())
            Text(currentName).font(.callout.monospaced()).textSelection(.enabled)
            Text("Original Catalog Evidence").font(.headline)
            HStack {
                Text("MyAnimeList entry: \(selection.title)")
                Spacer()
                if let catalogURL = selection.catalogURL { Link("View Catalog Entry", destination: catalogURL) }
            }
            .font(.callout)
            if case .catalog(let identity, _) = selection.provenance {
                CatalogRecordDetails(identity: identity, music: nil, showsEpisodeIDs: false)
            }
            LabeledContent("Catalog Entry Year") {
                if let year = selection.year { Text(year, format: .number.grouping(.never)) }
                else { Text("Unknown") }
            }
            .font(.caption)
            Text("MyAnimeList numbers episodes within an entry, which may cover a season or cour. Choose the target series and numbering yourself; ReelFinch does not convert to TMDb or TVDB aired/DVD order.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

@MainActor
private struct AnimeMappingFields: View {
    @Bindable var model: AnimeMappingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Your Library's Target Mapping").font(.headline)
            Form {
                TextField("Target Series", text: $model.targetTitle)
                    .accessibilityIdentifier("animeTargetTitle")
                TextField("Series Premiere Year", text: $model.year, prompt: Text("Unknown if left blank"))
                    .accessibilityIdentifier("animeTargetYear")
                TextField("Target Season", text: $model.season, prompt: Text("Required; 0 for specials"))
                    .accessibilityIdentifier("animeTargetSeason")
                HStack(spacing: 8) {
                    TextField("Target Episodes", text: $model.episodes, prompt: Text("One number per catalog episode, separated by commas"))
                        .accessibilityIdentifier("animeTargetEpisodes")
                    Button("Fill Sequential") {
                        let count = model.rows.count
                        if count > 0 {
                            model.episodes = (1...count).map(String.init).joined(separator: ", ")
                        }
                    }
                    .controlSize(.small)
                    .help("Fill target episode numbers sequentially (1, 2, 3…)")
                }
            }
            .textFieldStyle(.roundedBorder)
            if model.usesCurrentTarget {
                Text("Your previous reviewed target title, year, season and episode numbers are loaded for editing. The catalog evidence above is unchanged. Check every target again and renew the review below.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if model.ignoredCurrentTarget {
                Text("The previous target no longer matches this catalog evidence. This draft starts from the original entry; enter and review the target mapping again.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("The initial title, year and episode numbers are catalog hints for the target. A later season's entry year may differ from your series' premiere year. Enter the season and check every target before confirming.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("Leave the year blank when it is unknown. Naming or organizing folders may still require a verified series premiere year.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if model.hasTargetTitleOverrides {
                Text("Manual episode-title overrides are retained with their catalog episode IDs, including deliberately cleared titles. Catalog Episode Title shows the original text; manual target titles appear beside the target numbers.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

@MainActor
private struct AnimeMappingTable: View {
    let model: AnimeMappingModel
    let rows: [AnimeMappingRow]

    var body: some View {
        Table(rows) {
            TableColumn("MyAnimeList Episode") { row in
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.sourceNumber, format: .number.grouping(.never))
                        .monospacedDigit()
                    if let sourceID = row.sourceID {
                        Text(sourceID).font(.caption.monospaced()).foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .help("Exact catalog episode ID: \(sourceID)")
                    } else {
                        Text("ID unknown").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
                .width(min: 120, ideal: 145)
            TableColumn("Catalog Episode Title") { row in
                if let title = row.title {
                    Text(title)
                        .help(title)
                        .textSelection(.enabled)
                } else {
                    Text("Title unknown")
                        .foregroundStyle(.secondary)
                        .help("The catalog did not provide a title. A template requiring episode titles may block naming.")
                }
            }
            TableColumn("Catalog Flags") { row in
                VStack(alignment: .leading, spacing: 2) {
                    if let filler = row.isFiller { Text(filler ? "Filler" : "Not marked filler") }
                    else { Text("Filler unknown") }
                    if let recap = row.isRecap { Text(recap ? "Recap" : "Not marked recap") }
                    else { Text("Recap unknown") }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .width(min: 105, ideal: 125)
            TableColumn("Target Episode") { row in
                VStack(alignment: .leading, spacing: 3) {
                    TextField("Target Episode", text: Binding(
                        get: { model.targetEpisodeText(for: row.sourceNumber) },
                        set: { model.setTargetEpisodeText($0, for: row.sourceNumber) }
                    ), prompt: Text("Required"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .monospacedDigit()
                        .accessibilityLabel("Target episode for MyAnimeList episode \(row.sourceNumber)")
                        .accessibilityIdentifier("animeTargetEpisode-\(row.sourceNumber)")
                        .help("Target library number for MyAnimeList episode \(row.sourceNumber). Editing any target requires a renewed review.")
                    if row.hasTitleOverride {
                        if let title = row.targetTitle {
                            Text("Manual title: \(title)")
                                .font(.caption)
                                .lineLimit(2)
                                .help(title)
                                .textSelection(.enabled)
                        } else {
                            Text("Title manually cleared")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .width(min: 150, ideal: 180)
        }
    }
}
