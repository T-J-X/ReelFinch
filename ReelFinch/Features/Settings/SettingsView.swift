import SwiftUI
import ReelFinchDomain

@MainActor
struct SettingsView: View {
    @Bindable var model: SettingsModel
    let icons: AppIconPreferences

    var body: some View {
        TabView(selection: $model.settingsDestination) {
            Tab("General", systemImage: "gearshape", value: SettingsDestination.general) {
                GeneralSettingsView(model: model)
            }
            Tab("Appearance", systemImage: "paintpalette", value: SettingsDestination.appearance) {
                IconSettingsView(icons: icons)
            }
            Tab("Providers", systemImage: "network", value: SettingsDestination.providers) {
                ProviderSettingsView(model: model)
            }
            Tab("Naming", systemImage: "textformat", value: SettingsDestination.naming) {
                NamingSettingsView(model: model)
            }
            Tab("Privacy", systemImage: "hand.raised", value: SettingsDestination.privacy) {
                PrivacySettingsView(model: model)
            }
        }
        .frame(width: 610, height: 580)
        .disabled(model.isLocked)
        .overlay(alignment: .bottom) {
            if model.isLocked {
                Text("Settings are unavailable while a rename is in progress.")
                    .font(.callout)
                    .padding()
                    .background(.regularMaterial)
            }
        }
        .alert("Provider Settings", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

@MainActor
private struct GeneralSettingsView: View {
    @Bindable var model: SettingsModel

    var body: some View {
        Form {
            Section("Folder Scanning") {
                Toggle("Include subfolders", isOn: $model.includeSubfolders)
                Text("This setting applies when you choose or rescan a folder. Hidden files, packages, symbolic links, and unavailable cloud files are skipped.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Supported Media") {
                LabeledContent("Video", value: "MKV, MP4, M4V, MOV, AVI, WebM, MPG, MPEG, TS, M2TS, WMV")
                LabeledContent("Music", value: "MP3, FLAC, M4A, AAC, ALAC, AIFF, AIF, WAV, OGG, Opus")
                LabeledContent("Video companions", value: "SRT, ASS, SSA, VTT, SUB, IDX, NFO")
                Text("Renaming in place is the default. Choose a destination to review file moves on the same qualified local writable APFS volume and any missing library folders beneath the folder you grant.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("Existing folders stay in place. Embedded tags, artwork, lyrics, and media contents stay unchanged.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private enum ProviderSettingsSection: CaseIterable, Hashable, Identifiable {
    case catalogs, tmdb, tvdb, anime, music, status

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .catalogs: "Catalogs"
        case .tmdb: "TMDb"
        case .tvdb: "TheTVDB"
        case .anime: "Anime"
        case .music: "Music"
        case .status: "Status"
        }
    }

    var accessibilityIdentifier: String {
        switch self {
        case .catalogs: "providerSectionCatalogs"
        case .tmdb: "providerSectionTMDb"
        case .tvdb: "providerSectionTVDB"
        case .anime: "providerSectionAnime"
        case .music: "providerSectionMusic"
        case .status: "providerSectionStatus"
        }
    }
}

@MainActor
private struct ProviderSettingsView: View {
    @Bindable var model: SettingsModel
    @State private var section: ProviderSettingsSection = .catalogs
    @State private var tmdbToken = ""
    @State private var tvdbKey = ""
    @State private var tvdbPIN = ""

    var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                Picker("Section", selection: $section) {
                    ForEach(ProviderSettingsSection.allCases) { section in
                        Text(section.title)
                            .tag(section)
                            .accessibilityIdentifier(section.accessibilityIdentifier)
                    }
                }
                .pickerStyle(.segmented)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityIdentifier("providerSettingsSection")

                Picker("Section", selection: $section) {
                    ForEach(ProviderSettingsSection.allCases) { section in
                        Text(section.title)
                            .tag(section)
                            .accessibilityIdentifier(section.accessibilityIdentifier)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("providerSettingsSection")
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)

            Form {
                switch section {
                case .catalogs:
                    CatalogPreferencesSettings(model: model)
                    TMDbProviderSettings(model: model, tmdbToken: $tmdbToken, saveTMDb: saveTMDb)
                case .tmdb:
                    TMDbProviderSettings(model: model, tmdbToken: $tmdbToken, saveTMDb: saveTMDb)
                case .tvdb:
                    TVDBProviderSettings(model: model, tvdbKey: $tvdbKey, tvdbPIN: $tvdbPIN, saveTVDB: saveTVDB)
                case .anime:
                    PublicAnimeProviderSettings(model: model)
                case .music:
                    PublicMusicProviderSettings(model: model)
                case .status:
                    EmptyView()
                }
                ProviderConnectionStatusSettings(model: model)
            }
            .formStyle(.grouped)
        }
    }

    private func saveTMDb() {
        let token = tmdbToken
        tmdbToken = ""
        model.saveTMDbToken(token)
    }

    private func saveTVDB() {
        let key = tvdbKey
        let pin = tvdbPIN
        tvdbKey = ""
        tvdbPIN = ""
        model.saveTVDBCredentials(apiKey: key, pin: pin)
    }
}

@MainActor
private struct CatalogPreferencesSettings: View {
    @Bindable var model: SettingsModel

    var body: some View {
        Section("Catalog Preferences") {
            Text("Providers supply metadata. Choose filename formats separately in Naming. You can enter metadata manually for movies, TV, and music without setting up a provider.")
                .font(.callout)
            Picker("Movies & TV provider", selection: $model.providerID) {
                Text("TMDb").tag(ProviderID.tmdb)
                Text("TheTVDB").tag(ProviderID.tvdb)
                Text("Jikan (MyAnimeList) — Retired").tag(ProviderID.jikan).disabled(true)
            }
            Picker("Music provider", selection: $model.musicProviderID) {
                Text("iTunes Search").tag(ProviderID.iTunes)
                Text(model.hasMusicBrainzContact ? "MusicBrainz" : "MusicBrainz — Set Up Contact…").tag(ProviderID.musicBrainz)
            }
            .accessibilityIdentifier("musicProvider")
            TextField("Catalog language", text: $model.language, prompt: Text("en-US"))
                .accessibilityIdentifier("catalogLanguage")
            if model.providerID != .jikan, let warning = model.languageMessage(for: model.providerID) {
                Label(warning, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("catalogLanguageWarning")
            }
            Toggle("Show movie and TV posters", isOn: $model.showCatalogPosters)
                .accessibilityIdentifier("showCatalogPosters")
            Text("After a TMDb or TheTVDB search, ReelFinch can load posters from that catalog’s image service. It sends no media, file paths or API keys to that service. Posters stay in memory for this session. Choose Local Poster works offline.")
                .font(.caption)
                .foregroundStyle(.secondary)
            LabeledContent("Episode numbering") {
                if model.providerID == .jikan {
                    Text("MyAnimeList entry numbering")
                        .accessibilityIdentifier("settingsEpisodeOrder")
                } else {
                    HStack(spacing: 8) {
                        Text(model.episodeOrder.displayName)
                            .accessibilityIdentifier("settingsEpisodeOrder")
                        if model.episodeOrder != .aired {
                            Button("Use Aired") { model.episodeOrder = .aired }
                                .accessibilityIdentifier("settingsUseAiredOrder")
                        }
                    }
                }
            }
            Text(model.providerID == .jikan
                 ? "MyAnimeList uses numbering within each anime title. Review its mapping to your library's series, season, and episode numbers."
                 : "Catalog matching supports aired order. Episode numbers are kept with each file; other numbering can be entered manually.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Existing matches keep their catalog and numbering until you explicitly choose a new match.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

@MainActor
private struct TMDbProviderSettings: View {
    let model: SettingsModel
    @Binding var tmdbToken: String
    let saveTMDb: () -> Void

    var body: some View {
        Section("TMDb") {
            Image("TMDbLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 108, height: 25, alignment: .leading)
                .accessibilityLabel("TMDb")
            CredentialStatusView(status: model.tmdbCredential, model: model)
                .accessibilityIdentifier("tmdbCredentialStatus")
            SecureField("API Read Access Token", text: $tmdbToken)
                .accessibilityIdentifier("tmdbToken")
            HStack {
                Button(model.hasTMDbCredential ? "Replace Token" : "Save Token", action: saveTMDb)
                    .disabled(tmdbToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                              model.isSavingCredentials || !model.tmdbCredential.allowsSaving)
                    .accessibilityIdentifier("saveTMDbToken")
                Button("Remove Credential", role: .destructive, action: model.removeTMDbCredential)
                    .disabled(!model.hasTMDbCredential || model.isSavingCredentials)
                    .accessibilityIdentifier("removeTMDbCredential")
                Button("Test Connection") { model.testConnection(.tmdb) }
                    .disabled(!model.hasTMDbCredential || model.isSavingCredentials || model.isTestingConnection)
                    .accessibilityIdentifier("testTMDbConnection")
            }
            Link("Get a Token", destination: URL(string: "https://www.themoviedb.org/settings/api")!)
            Text("This product uses the TMDB API but is not endorsed or certified by TMDB.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

@MainActor
private struct TVDBProviderSettings: View {
    let model: SettingsModel
    @Binding var tvdbKey: String
    @Binding var tvdbPIN: String
    let saveTVDB: () -> Void

    var body: some View {
        Section("TheTVDB") {
            CredentialStatusView(status: model.tvdbCredential, model: model)
                .accessibilityIdentifier("tvdbCredentialStatus")
            SecureField("API Key", text: $tvdbKey)
                .accessibilityIdentifier("tvdbKey")
            SecureField("Subscriber PIN (if required)", text: $tvdbPIN)
                .accessibilityIdentifier("tvdbPIN")
            HStack {
                Button(model.hasTVDBCredential ? "Replace Credentials" : "Save Credentials", action: saveTVDB)
                    .disabled(tvdbKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                              model.isSavingCredentials || !model.tvdbCredential.allowsSaving)
                    .accessibilityIdentifier("saveTVDBCredentials")
                Button("Remove Credential", role: .destructive, action: model.removeTVDBCredential)
                    .disabled(!model.hasTVDBCredential || model.isSavingCredentials)
                    .accessibilityIdentifier("removeTVDBCredential")
                Button("Test Connection") { model.testConnection(.tvdb) }
                    .disabled(!model.hasTVDBCredential || model.isSavingCredentials || model.isTestingConnection)
                    .accessibilityIdentifier("testTVDBConnection")
            }
            Link("Account & Access", destination: URL(string: "https://thetvdb.com/api-information")!)
            Link("TV information and artwork are provided by TheTVDB.", destination: URL(string: "https://thetvdb.com")!)
                .font(.caption)
        }
    }
}

@MainActor
private struct ProviderConnectionStatusSettings: View {
    let model: SettingsModel

    var body: some View {
        Section {
            Text("Search terms, selected catalog IDs, and episode numbers are sent to the provider selected for that media type. File contents and complete local paths stay on your Mac. TMDb and TheTVDB credentials are stored in Keychain.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if !model.credentialStatus.isEmpty {
                Text(model.credentialStatus)
                    .font(.callout)
                    .accessibilityIdentifier("credentialStatus")
            }
            if model.isTestingConnection { ProgressView("Testing connection…") }
            if !model.connectionStatus.isEmpty {
                Text(model.connectionStatus)
                    .font(.callout)
                    .accessibilityIdentifier("connectionStatus")
            }
            Text("Test Connection sends a public sample-title search only to the chosen provider.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

@MainActor
private struct PublicAnimeProviderSettings: View {
    let model: SettingsModel

    var body: some View {
        Section("Anime Catalog") {
            Label(ProviderID.jikan.displayName, systemImage: "tv")
                .font(.callout)
            if let notice = model.providerServiceNotice(for: .jikan) {
                Label {
                    Text(notice)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
                .font(.callout)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("jikanServiceNotice")
            }
            Text("MyAnimeList can list seasons, parts and specials as separate entries. Verify each saved mapping before naming episodes for Plex or Jellyfin.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Link("MyAnimeList", destination: URL(string: "https://myanimelist.net")!)
        }
    }
}

@MainActor
private struct PublicMusicProviderSettings: View {
    @Bindable var model: SettingsModel

    var body: some View {
        Section("Music Catalogs") {
            Label("iTunes Search needs no setup", systemImage: "music.note.list")
                .font(.callout)
            Text("Review the exact recording, album/release, track, and disc before choosing a match. Catalog metadata is used for filename proposals; audio tags are unchanged.")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField("MusicBrainz Contact", text: $model.musicBrainzContact, prompt: Text("Contact email or HTTPS website"))
                .autocorrectionDisabled()
                .accessibilityIdentifier("musicBrainzContact")
            Text("MusicBrainz needs a real contact you intend to share. It is saved on this Mac and sent only to MusicBrainz in its request User-Agent. No account or API key is needed.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if !model.musicBrainzContact.isEmpty, model.providerSetupMessage(for: .musicBrainz) != nil {
                Label("Enter a valid email or public HTTPS website, without spaces.", systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button("Test MusicBrainz") { model.testConnection(.musicBrainz) }
                    .accessibilityIdentifier("testMusicBrainzConnection")
                    .disabled(model.providerSetupMessage(for: .musicBrainz) != nil)
                Button("Test iTunes Search") { model.testConnection(.iTunes) }
                    .accessibilityIdentifier("testITunesConnection")
            }
            .disabled(model.isTestingConnection || model.isSavingCredentials)
            Link("Music metadata from MusicBrainz", destination: URL(string: "https://musicbrainz.org")!)
            Link("Explore the Apple Music catalog", destination: URL(string: "https://music.apple.com")!)
        }
    }
}

@MainActor
private struct CredentialStatusView: View {
    let status: CredentialPresence
    let model: SettingsModel

    var body: some View {
        if status == .pending {
            Label("Checking Keychain…", systemImage: "key")
                .font(.callout)
                .foregroundStyle(.secondary)
        } else if status == .unavailable {
            VStack(alignment: .leading, spacing: 6) {
                Label("Couldn’t check this credential. Unlock your login keychain and try again.",
                      systemImage: "lock.trianglebadge.exclamationmark")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Retry Keychain") {
                    Task { await model.loadCredentialPresence(retrying: true) }
                }
                .disabled(model.isCheckingCredentials || model.isSavingCredentials)
                .accessibilityIdentifier("retryKeychain")
            }
        } else {
            Label(status == .saved ? "Credential saved in Keychain" : "Set up this provider to search its catalog",
                  systemImage: status == .saved ? "key.fill" : "key")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

private enum NamingSettingsSection: CaseIterable, Hashable, Identifiable {
    case profile, movies, tv, music, help

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .profile: "Profile"
        case .movies: "Movies"
        case .tv: "TV"
        case .music: "Music"
        case .help: "Help"
        }
    }

    var accessibilityIdentifier: String {
        switch self {
        case .profile: "namingSectionProfile"
        case .movies: "namingSectionMovies"
        case .tv: "namingSectionTV"
        case .music: "namingSectionMusic"
        case .help: "namingSectionHelp"
        }
    }
}

@MainActor
private struct NamingSettingsView: View {
    @Bindable var model: SettingsModel
    @State private var section: NamingSettingsSection = .profile

    var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                Picker("Section", selection: $section) {
                    ForEach(NamingSettingsSection.allCases) { section in
                        Text(section.title)
                            .tag(section)
                            .accessibilityIdentifier(section.accessibilityIdentifier)
                    }
                }
                .pickerStyle(.segmented)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityIdentifier("namingSettingsSection")

                Picker("Section", selection: $section) {
                    ForEach(NamingSettingsSection.allCases) { section in
                        Text(section.title)
                            .tag(section)
                            .accessibilityIdentifier(section.accessibilityIdentifier)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("namingSettingsSection")
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)

            Form {
                switch section {
                case .profile:
                    NamingProfileSettings(model: model)
                    EpisodeTemplateSettings(model: model)
                    MovieTemplateSettings(model: model)
                case .movies:
                    MovieTemplateSettings(model: model)
                case .tv:
                    EpisodeTemplateSettings(model: model)
                case .music:
                    MusicTemplateSettings(model: model)
                case .help:
                    TemplateReference()
                    ServerNamingGuidance(preset: model.namingBasePreset)
                }
            }
            .formStyle(.grouped)
        }
    }
}

@MainActor
private struct NamingProfileSettings: View {
    @Bindable var model: SettingsModel

    var body: some View {
        Section("Naming Profile") {
            NamingProfilePicker(model: model, title: "Filename format")
                .accessibilityIdentifier("namingPreset")
            Text("Profiles format your reviewed metadata. Your selected catalog and confirmed matches stay the same.")
                .font(.callout)
            if model.namingProfile == .custom {
                LabeledContent("Base conventions", value: model.namingBasePreset.displayName)
                    .accessibilityIdentifier("namingBasePreset")
                Text("Custom keeps its base profile’s character, edition, split-part, and episode-range rules.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("Choosing a preset replaces all three templates. Customized templates require confirmation before replacement. Editing a template selects Custom. Changes require a new review before renaming.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

@MainActor
struct NamingProfilePicker: View {
    @Bindable var model: SettingsModel
    let title: LocalizedStringKey
    @State private var pendingProfile: NamingProfile?

    var body: some View {
        Picker(title, selection: Binding(get: { model.namingProfile }, set: requestProfile)) {
            ForEach(NamingProfile.allCases) { profile in
                Text(profile.displayName).tag(profile)
            }
        }
        .pickerStyle(.menu)
        .accessibilityValue(model.namingProfile.displayName)
        .accessibilityHint("Choosing a preset replaces the movie, TV episode, and music templates. Customized templates require confirmation.")
        .alert("Replace Customized Templates?", isPresented: Binding(
            get: { pendingProfile != nil },
            set: { if !$0 { pendingProfile = nil } }
        ), presenting: pendingProfile) { profile in
            Button("Replace Templates", role: .destructive) {
                pendingProfile = nil
                model.selectNamingProfile(profile)
            }
            .accessibilityIdentifier("confirmNamingPresetReplacement")
            Button("Cancel", role: .cancel) { pendingProfile = nil }
                .accessibilityIdentifier("cancelNamingPresetReplacement")
        } message: { profile in
            Text("Replace your movie, TV episode, and music templates with \(profile.displayName)? Your customized text will be lost. Your catalog choices and reviewed metadata are retained. Changes require a new review before renaming.")
        }
        .onChange(of: model.isLocked) { _, isLocked in
            if isLocked { pendingProfile = nil }
        }
        .onChange(of: model.namingProfile) { _, _ in pendingProfile = nil }
        .onChange(of: model.namingPolicy) { _, _ in pendingProfile = nil }
        .onDisappear { pendingProfile = nil }
    }

    private func requestProfile(_ profile: NamingProfile) {
        guard !model.isLocked else { return }
        if model.namingProfileRequiresConfirmation(profile) {
            pendingProfile = profile
        } else {
            pendingProfile = nil
            model.selectNamingProfile(profile)
        }
    }
}

@MainActor
private struct MovieTemplateSettings: View {
    @Bindable var model: SettingsModel

    var body: some View {
        Section("Movies") {
            TextField("Template", text: $model.movieTemplate, axis: .vertical)
                .font(.system(.body, design: .monospaced))
                .accessibilityLabel("Movie filename template")
                .accessibilityHint("Editing selects Custom. The original file extension is preserved.")
                .accessibilityIdentifier("movieTemplate")
            TemplateFilenameGuidance()
            HStack {
                Button("Use \(model.namingBasePreset.displayName) Template") { model.resetTemplate(for: .movie) }
                TemplateTokenMenu(template: $model.movieTemplate, kind: .movie)
            }
            TemplateExample(title: "Example: film released in 2020", value: model.movieTemplateExample,
                accessibilityID: "movieTemplateExample")
            Text("Default movie names need a title and release year. Edition and split-part details are optional; their separators are included automatically.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

@MainActor
private struct EpisodeTemplateSettings: View {
    @Bindable var model: SettingsModel

    var body: some View {
        Section("TV Episodes") {
            TextField("Template", text: $model.episodeTemplate, axis: .vertical)
                .font(.system(.body, design: .monospaced))
                .accessibilityLabel("TV episode filename template")
                .accessibilityHint("Editing selects Custom. The original file extension is preserved.")
                .accessibilityIdentifier("episodeTemplate")
            TemplateFilenameGuidance()
            HStack {
                Menu("Use Preset Template") {
                    Button("Include Episode Titles") { model.useEpisodeTemplate(includingTitles: true) }
                    Button("Omit Episode Titles") { model.useEpisodeTemplate(includingTitles: false) }
                }
                .accessibilityIdentifier("Use Preset Template")
                .help("Replace this template using the current base profile. Plex and Jellyfin retain the series year.")
                TemplateTokenMenu(template: $model.episodeTemplate, kind: .episode)
            }
            TemplateExample(title: "Example: series from 2022, season 1, episode 2", value: model.episodeTemplateExample,
                accessibilityID: "episodeTemplateExample")
            Text("Use the series premiere year for {year}. Default templates need every episode title; deliberately choose Omit Episode Titles if those titles are unknown.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Every episode proposal requires a confirmed season and distinct ordered episode numbers, even when their tokens are omitted.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Match the server’s episode order to the confirmed numbering. Plex and Jellyfin ranges require consecutive episodes; specials use season 0.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

@MainActor
private struct MusicTemplateSettings: View {
    @Bindable var model: SettingsModel

    var body: some View {
        Section("Music") {
            TextField("Template", text: $model.musicTemplate, axis: .vertical)
                .font(.system(.body, design: .monospaced))
                .accessibilityLabel("Music filename template")
                .accessibilityHint("Editing selects Custom. The original file extension is preserved.")
                .accessibilityIdentifier("musicTemplate")
            TemplateFilenameGuidance()
            HStack {
                Button("Use \(model.namingBasePreset.displayName) Template") { model.resetTemplate(for: .music) }
                TemplateTokenMenu(template: $model.musicTemplate, kind: .music)
            }
            TemplateExample(title: "Example: track 3, single-disc album", value: model.musicTemplateExample,
                accessibilityID: "musicTemplateExample")
            TemplateExample(title: "Example: track 3, disc 2 of 2", value: model.multiDiscTemplateExample,
                accessibilityID: "multiDiscTemplateExample")
            Text("For filenames, Standard needs the track artist and title. Plex and Jellyfin need the title and exact track number. Album and album artist are required only when their tokens are used. Organize Library Folders always requires both album and album artist, regardless of the filename template.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Supplied track and disc numbers must be positive, and Disc cannot exceed Total Discs, even when their tokens are omitted.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("If Disc or Total Discs is greater than 1, {discPrefix} adds the unpadded disc number. A known multi-disc release needs its actual disc number; unknown disc details are never guessed.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private extension EpisodeOrder {
    var displayName: LocalizedStringKey {
        switch self {
        case .aired: "Aired"
        case .dvd: "DVD"
        case .absolute: "Absolute"
        }
    }
}

private struct TemplateFilenameGuidance: View {
    var body: some View {
        Text("Enter a filename without an extension or folder path. The original extension is added automatically.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct TemplateExample: View {
    let title: LocalizedStringKey
    let value: String
    let accessibilityID: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.callout, design: .monospaced))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(accessibilityID)
        }
    }
}

private struct TemplateReference: View {
    var body: some View {
        Section("Template Help") {
            Text("Templates format filenames. Choose Destination separately for reviewed file moves and missing library folders. The original extension is added automatically. Supply each required token’s value or deliberately remove that token. Episode numbering and reviewed anime mapping are still required; preview shows missing values and conflicts.")
                .font(.caption)
                .foregroundStyle(.secondary)
            DisclosureGroup("Token Reference") {
                LabeledContent("Common") {
                    Text(verbatim: "{title}  {year}")
                }
                LabeledContent("Movies") {
                    Text(verbatim: "{edition}  {part}")
                }
                LabeledContent("TV episodes") {
                    Text(verbatim: "{series}  {season:02}  {episode:02}  {episodeTitle}")
                }
                LabeledContent("Music") {
                    Text(verbatim: "{artist}  {album}  {albumArtist}  {track:02}  {disc:02}  {discPrefix}")
                }
                Text("{year} uses the movie or music release year, or the TV series premiere year. {episodeTitle} requires a title for every episode in the file. Unknown values stay unknown.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("{track} and {disc} require actual positive numbers. Use :02 only on season, episode, track, or disc for a minimum of two digits; padding never supplies missing numbers. Optional edition, part, and nonapplicable discPrefix may be empty.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("Advanced: {providerID} is the raw catalog record ID, with no server wrapper. For TV it is the series record, not an episode ID. Manual metadata has no provider ID. Literal braces and folder paths are unsupported.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .textSelection(.enabled)
        }
    }
}

private struct ServerNamingGuidance: View {
    let preset: NamingPreset

    var body: some View {
        Section("Plex & Jellyfin Setup") {
            Text("Use separate movie, TV, and music libraries. Rename in place, or choose Organize Library Folders in Destination to review movie, show/season, and artist/album folders on the same local APFS volume. Matching existing folders are reused; missing folders are created only when you apply the reviewed changes.")
                .font(.callout)
            DisclosureGroup("Library Folder Examples") {
                Text(verbatim: """
                Movies/Example Film (2020)/
                  Example Film (2020).mkv
                TV Shows/Example Series (2022)/Season 01/
                  Example Series (2022) - S01E02 - Second Steps.mkv
                Music/Example Artist/Example Album/
                  03 - Blue Hour.flac
                """)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
            }
            Text("Music matching relies on embedded artist, album, track, and disc tags. Keep one album per folder. Filename changes do not update tags, artwork, or external lyrics, and cannot guarantee a server match.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if preset == .plex {
                Text("Plex editions require the appropriate movie agent and Plex Pass. Multi-disc names such as 103 and 203 still need accurate disc tags.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if preset == .jellyfin {
                Text("Jellyfin movie-version names must start with the exact parent folder name. Check that folder separately; a filename preset cannot repair it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Link("Plex Movies", destination: URL(string: "https://support.plex.tv/articles/naming-and-organizing-your-movie-media-files/")!)
                Link("Plex TV", destination: URL(string: "https://support.plex.tv/articles/naming-and-organizing-your-tv-show-files/")!)
                Link("Plex Music", destination: URL(string: "https://support.plex.tv/articles/200265296-adding-music-media-from-folders/")!)
            }
            HStack {
                Link("Jellyfin Movies", destination: URL(string: "https://jellyfin.org/docs/general/server/media/movies/")!)
                Link("Jellyfin TV", destination: URL(string: "https://jellyfin.org/docs/general/server/media/shows/")!)
                Link("Jellyfin Music", destination: URL(string: "https://jellyfin.org/docs/general/server/media/music/")!)
            }
        }
    }
}

private struct TemplateTokenMenu: View {
    @Binding var template: String
    let kind: MediaKind

    var body: some View {
        Menu("Append Token") {
            if kind == .episode {
                Button("Series") { template += "{series}" }
                Button("Series Premiere Year") { template += "{year}" }
                Button("Season (01)") { template += "{season:02}" }
                Button("Episode (02)") { template += "{episode:02}" }
                Button("Episode Title") { template += "{episodeTitle}" }
            } else {
                Button("Title") { template += "{title}" }
                Button("Year") { template += "{year}" }
            }
            if kind == .music {
                Button("Artist") { template += "{artist}" }
                Button("Album") { template += "{album}" }
                Button("Album Artist") { template += "{albumArtist}" }
                Button("Track (03)") { template += "{track:02}" }
                Button("Disc (01)") { template += "{disc:02}" }
                Button("Conditional Disc Prefix") { template += "{discPrefix}" }
            }
            if kind == .movie {
                Button("Edition") { template += "{edition}" }
                Button("Part") { template += "{part}" }
            }
            Menu("Advanced") {
                Button("Raw Catalog Record ID") { template += "{providerID}" }
            }
        }
        .accessibilityLabel(tokenMenuLabel)
        .help("Append a token to this template. See Token Reference for required metadata and catalog ID limits.")
    }

    private var tokenMenuLabel: LocalizedStringKey {
        switch kind {
        case .movie: "Append movie template token"
        case .episode: "Append TV episode template token"
        case .music: "Append music template token"
        default: "Append template token"
        }
    }
}

@MainActor
private struct PrivacySettingsView: View {
    let model: SettingsModel

    var body: some View {
        Form {
            Section("On Your Mac") {
                Label("Media contents stay local", systemImage: "internaldrive")
                Text("Folder scanning and manual naming work offline. ReelFinch does not upload video, audio, subtitles, or complete local paths.")
                Label("You choose when to search", systemImage: "network")
                Text("Choosing or dropping files does not contact a catalog. Match and Search send title, artist, album, year, or episode search terms to your selected provider for that media type.")
            }
            Section("Credentials & History") {
                Text("Provider credentials are stored in macOS Keychain. Remove them from the Providers pane.")
                Text("Rename journals remain on this Mac so you can inspect completed and interrupted operations. Undo checks the files and original names again before making any change.")
                Button("Clear Metadata Cache", action: model.clearMetadataCache)
                    .accessibilityIdentifier("clearMetadataCache")
                Text("Clears cached catalog responses and online posters. Reviewed metadata, local poster selections and rename history are preserved.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Acknowledgments") {
                Link("TMDb API Terms", destination: URL(string: "https://www.themoviedb.org/api-terms-of-use")!)
                Link("TheTVDB API Information", destination: URL(string: "https://thetvdb.com/api-information")!)
                Link("Jikan — Unofficial MyAnimeList API", destination: URL(string: "https://jikan.moe")!)
                Link("MyAnimeList Terms", destination: URL(string: "https://myanimelist.net/about/terms_of_use")!)
                Link("MusicBrainz Data License", destination: URL(string: "https://musicbrainz.org/doc/About/Data_License")!)
                Link("Apple Search API Information", destination: URL(string: "https://developer.apple.com/library/archive/documentation/AudioVideo/Conceptual/iTuneSearchAPI/index.html")!)
            }
        }
        .formStyle(.grouped)
    }
}
