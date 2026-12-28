import Foundation
import Observation
import ReelFinchDomain
import ReelFinchProviders

enum NamingProfile: String, CaseIterable, Identifiable {
    case standard, plex, jellyfin, custom
    var id: String { rawValue }
    var displayName: String { self == .custom ? "Custom" : (NamingPreset(rawValue: rawValue)?.displayName ?? "Standard") }
    var title: String { displayName }
}

enum SettingsDestination: Hashable {
    case general, appearance, providers, naming, privacy
}

@MainActor @Observable
final class SettingsModel {
    var settingsDestination: SettingsDestination = .general
    var providerID: ProviderID {
        didSet {
            preferences.set(providerID.rawValue, forKey: "provider")
            if providerID != oldValue { onPosterReset?() }
            invalidateConnectionTest()
            changed()
        }
    }
    var showCatalogPosters: Bool {
        didSet {
            preferences.set(showCatalogPosters, forKey: "showCatalogPosters")
            if !showCatalogPosters { onPosterReset?() }
            else if !oldValue { onPosterEnabled?() }
        }
    }
    var musicProviderID: ProviderID { didSet { preferences.set(musicProviderID.rawValue, forKey: "musicProvider"); invalidateConnectionTest(); changed() } }
    var musicBrainzContact: String { didSet { musicBrainzContactChanged() } }
    var namingProfile: NamingProfile { didSet { applyNamingProfile() } }
    var language: String { didSet { preferences.set(language, forKey: "language"); invalidateConnectionTest(); changed() } }
    var includeSubfolders: Bool { didSet { preferences.set(includeSubfolders, forKey: "recursive"); changed() } }
    var movieTemplate: String { didSet { if movieTemplate != oldValue { preferences.set(movieTemplate, forKey: "movieTemplate"); templateChanged() } } }
    var episodeTemplate: String { didSet { if episodeTemplate != oldValue { preferences.set(episodeTemplate, forKey: "episodeTemplate"); templateChanged() } } }
    var musicTemplate: String { didSet { if musicTemplate != oldValue { preferences.set(musicTemplate, forKey: "musicTemplate"); templateChanged() } } }
    var episodeOrder: EpisodeOrder { didSet { preferences.set(episodeOrder.rawValue, forKey: "episodeOrder"); changed() } }
    private enum CredentialAccount { case tmdb, tvdb }
    private(set) var tmdbCredential = CredentialPresence.pending
    private(set) var tvdbCredential = CredentialPresence.pending
    var hasTMDbCredential: Bool { tmdbCredential == .saved }
    var hasTVDBCredential: Bool { tvdbCredential == .saved }
    private(set) var isCheckingCredentials = false
    private(set) var isSavingCredentials = false
    var isLocked = false
    private(set) var credentialStatus = "Credentials are stored only in Keychain."
    private(set) var isTestingConnection = false
    private(set) var connectionStatus = ""
    private(set) var movieTemplateExample = ""
    private(set) var episodeTemplateExample = ""
    private(set) var musicTemplateExample = ""
    private(set) var multiDiscTemplateExample = ""
    private(set) var namingBasePreset: NamingPreset
    var errorMessage: String?
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored var onCredentialsWillChange: (() -> Void)?
    @ObservationIgnored var onPosterReset: (() -> Void)?
    @ObservationIgnored var onPosterEnabled: (() -> Void)?
    @ObservationIgnored private let preferences: UserDefaults
    @ObservationIgnored private let credentials: CredentialStore
    @ObservationIgnored private var tmdb: TMDbProvider?
    @ObservationIgnored private var tvdb: TVDBProvider?
    @ObservationIgnored private var musicBrainz: MusicBrainzProvider?
    @ObservationIgnored private var iTunes: ITunesProvider?
    @ObservationIgnored private var isApplyingPreset = false
    @ObservationIgnored private var credentialRevision = UUID()
    @ObservationIgnored private var presenceRequest = UUID()
    @ObservationIgnored private var connectionTask: Task<Void, Never>?
    @ObservationIgnored private var templateTask: Task<Void, Never>?
    @ObservationIgnored private let templateWorker = AppStorageWorker()

    init(preferences: UserDefaults = .standard, credentials: CredentialStore = CredentialStore()) {
        self.preferences = preferences
        self.credentials = credentials
        showCatalogPosters = preferences.bool(forKey: "showCatalogPosters")
        let storedVideoProvider = ProviderID(rawValue: preferences.string(forKey: "provider") ?? "") ?? .tmdb
        providerID = [.tmdb, .tvdb, .jikan].contains(storedVideoProvider) ? storedVideoProvider : .tmdb
        let storedMusicProvider = ProviderID(rawValue: preferences.string(forKey: "musicProvider") ?? "") ?? .iTunes
        musicProviderID = [.musicBrainz, .iTunes].contains(storedMusicProvider) ? storedMusicProvider : .iTunes
        musicBrainzContact = preferences.string(forKey: "musicBrainzContact") ?? ""
        language = preferences.string(forKey: "language") ?? "en"
        includeSubfolders = preferences.object(forKey: "recursive") == nil ? true : preferences.bool(forKey: "recursive")
        let initialMovie = preferences.string(forKey: "movieTemplate") ?? NamingTemplate.movie.source
        let initialEpisode = preferences.string(forKey: "episodeTemplate") ?? NamingTemplate.episode.source
        let initialMusic = preferences.string(forKey: "musicTemplate") ?? NamingTemplate.music.source
        movieTemplate = initialMovie
        episodeTemplate = initialEpisode
        musicTemplate = initialMusic
        let defaultProfile: NamingProfile = initialMovie == NamingTemplate.movie.source && initialEpisode == NamingTemplate.episode.source && initialMusic == NamingTemplate.music.source ? .standard : .custom
        let initialProfile = NamingProfile(rawValue: preferences.string(forKey: "namingProfile") ?? "") ?? defaultProfile
        namingProfile = initialProfile
        namingBasePreset = NamingPreset(rawValue: preferences.string(forKey: "namingPresetBase") ?? "") ?? NamingPreset(rawValue: initialProfile.rawValue) ?? .standard
        episodeOrder = EpisodeOrder(rawValue: preferences.string(forKey: "episodeOrder") ?? "") ?? .aired
        updateTemplateExamples()
    }

    var namingPolicy: NamingPolicy {
        NamingPolicy(movieTemplate: NamingTemplate(source: movieTemplate), episodeTemplate: NamingTemplate(source: episodeTemplate),
                     musicTemplate: NamingTemplate(source: musicTemplate), preset: namingBasePreset == .standard ? nil : namingBasePreset)
    }

    func selectSettings(_ destination: SettingsDestination) {
        settingsDestination = destination
    }

    func namingProfileRequiresConfirmation(_ profile: NamingProfile) -> Bool {
        guard profile != namingProfile, profile != .custom else { return false }
        let base = namingBasePreset.policy
        return movieTemplate != base.movieTemplate.source || episodeTemplate != base.episodeTemplate.source ||
            musicTemplate != (base.musicTemplate ?? .music).source
    }

    func selectNamingProfile(_ profile: NamingProfile) {
        guard !isLocked, profile != namingProfile else { return }
        namingProfile = profile
    }

    func providerServiceNotice(for providerID: ProviderID) -> String? {
        guard providerID == .jikan else { return nil }
        return String(localized: "ReelFinch retired Jikan search after its announced 1 October 2026 cutoff. Reviewed matches keep their MyAnimeList IDs and numbering. Use Edit Metadata or choose another video catalog.")
    }

    func providerErrorMessage(_ error: any Error, for providerID: ProviderID) -> String {
        switch (providerID, error as? ProviderError) {
        case (.jikan, .jikanRetired):
            return providerServiceNotice(for: providerID) ?? error.localizedDescription
        case (.jikan, .unavailable):
            return String(localized: "Jikan could not complete this request. You can enter metadata manually.")
        case (.jikan, .timedOut):
            return String(localized: "The Jikan request timed out. You can enter metadata manually.")
        case (.jikan, .accessDenied):
            return String(localized: "Jikan denied this request. Jikan does not require a user account or API key. You can enter metadata manually.")
        case (.iTunes, .accessDenied):
            return String(localized: "iTunes denied this request. iTunes catalog search does not require a user account or API key. You can enter metadata manually.")
        default:
            return error.localizedDescription
        }
    }

    func resetTemplate(for kind: MediaKind) {
        guard !isLocked else { return }
        let policy = namingBasePreset.policy
        switch kind {
        case .movie:
            if movieTemplate != policy.movieTemplate.source { movieTemplate = policy.movieTemplate.source }
        case .episode:
            if episodeTemplate != policy.episodeTemplate.source { episodeTemplate = policy.episodeTemplate.source }
        case .music:
            let source = (policy.musicTemplate ?? .music).source
            if musicTemplate != source { musicTemplate = source }
        default: return
        }
    }

    func useEpisodeTemplate(includingTitles: Bool) {
        guard !isLocked else { return }
        let source = namingBasePreset.policy.episodeTemplate.source
        let template = includingTitles ? source : source.replacingOccurrences(of: " - {episodeTitle}", with: "")
        if episodeTemplate != template { episodeTemplate = template }
    }

    func effectiveProvider(for kind: MediaKind) -> ProviderID { kind == .music ? musicProviderID : providerID }

    var hasMusicBrainzContact: Bool { MusicBrainzProvider.isValidContact(musicBrainzContact) }

    func languageMessage(for providerID: ProviderID) -> String? {
        guard !CatalogSearchRequest.acceptsLanguage(language, for: providerID) else { return nil }
        return String(localized: "Enter a valid catalog language for \(providerID.displayName) in Settings, such as en or en-US.")
    }

    private func credentialWarning(for providerID: ProviderID) -> String? {
        guard providerID == .tmdb || providerID == .tvdb else { return nil }
        let status = providerID == .tmdb ? tmdbCredential : tvdbCredential
        if status == .pending {
            return String(localized: "Checking Keychain for \(providerID.displayName)…")
        }
        guard status == .unavailable else { return nil }
        return String(localized: "Keychain couldn’t check the saved credential for \(providerID.displayName). Retry in Settings → Providers or enter metadata manually.")
    }

    func providerSetupMessage(for providerID: ProviderID) -> String? {
        if let notice = providerServiceNotice(for: providerID) { return notice }
        if let warning = credentialWarning(for: providerID) { return warning }
        if let warning = languageMessage(for: providerID) { return warning }
        return switch providerID {
        case .tmdb:
            hasTMDbCredential ? nil : String(localized: "Add a TMDb API Read Access Token in Settings → Providers, or enter metadata manually.")
        case .tvdb:
            hasTVDBCredential ? nil : String(localized: "Add a TheTVDB API key in Settings → Providers, or enter metadata manually.")
        case .musicBrainz:
            hasMusicBrainzContact ? nil : String(localized: "Add a valid contact email or HTTPS website in Settings → Providers to search MusicBrainz. Manual metadata works offline.")
        case .iTunes, .jikan:
            nil
        }
    }

    func loadCredentialPresence(retrying: Bool = false) async {
        if retrying {
            guard !isLocked, !isCheckingCredentials, !isSavingCredentials,
                  tmdbCredential == .unavailable || tvdbCredential == .unavailable else { return }
        }
        await checkCredentials(checkTMDb: !retrying || tmdbCredential == .unavailable,
                               checkTVDB: !retrying || tvdbCredential == .unavailable)
    }

    private func checkCredentials(checkTMDb: Bool, checkTVDB: Bool) async {
        // A startup read may finish after a save or removal. Only the newest
        // read can publish readiness, independently of catalog/language edits.
        let request = UUID()
        presenceRequest = request
        isCheckingCredentials = true
        defer { if request == presenceRequest { isCheckingCredentials = false } }
        if checkTMDb {
            let status = await credentials.presence(of: "tmdb.token")
            guard request == presenceRequest else { return }
            tmdbCredential = status
            if status != .saved { tmdb = nil }
        }
        if checkTVDB {
            let status = await credentials.presence(of: "tvdb.apikey")
            guard request == presenceRequest else { return }
            tvdbCredential = status
            // A presence check must never delete a stored session. Only an
            // explicit credential change invalidates the backing token store.
            if status != .saved { tvdb = nil }
        }
    }

    func provider(_ providerID: ProviderID) async throws -> any MetadataProvider {
        guard !isSavingCredentials else { throw CancellationError() }
        if let warning = credentialWarning(for: providerID) { throw AppModelError.message(warning) }
        let revision = credentialRevision
        switch providerID {
        case .tmdb:
            guard hasTMDbCredential else { throw AppModelError.message("Set up TMDb in Settings to search its catalog.") }
            if let tmdb { return tmdb }
            let value = try await credentials.read("tmdb.token")
            guard revision == credentialRevision, hasTMDbCredential else { throw CancellationError() }
            guard let token = value, !token.isEmpty else {
                tmdbCredential = .missing
                throw AppModelError.message("Set up TMDb in Settings to search its catalog.")
            }
            if let tmdb { return tmdb }
            let provider = TMDbProvider(token: token)
            tmdb = provider
            return provider
        case .tvdb:
            guard hasTVDBCredential else { throw AppModelError.message("Set up TheTVDB in Settings to search its catalog.") }
            if let tvdb { return tvdb }
            let value = try await credentials.read("tvdb.apikey")
            guard revision == credentialRevision, hasTVDBCredential else { throw CancellationError() }
            guard let apiKey = value, !apiKey.isEmpty else {
                tvdbCredential = .missing
                throw AppModelError.message("Set up TheTVDB in Settings to search its catalog.")
            }
            let pin = try await credentials.read("tvdb.pin")
            guard revision == credentialRevision, hasTVDBCredential else { throw CancellationError() }
            if let tvdb { return tvdb }
            let provider = TVDBProvider(apiKey: apiKey, pin: pin, tokenStore: KeychainProviderTokenStore(store: credentials))
            tvdb = provider
            return provider
        case .jikan:
            throw ProviderError.jikanRetired
        case .musicBrainz:
            if let musicBrainz { return musicBrainz }
            let contact = musicBrainzContact.trimmingCharacters(in: .whitespacesAndNewlines)
            let provider = MusicBrainzProvider(userAgentContact: contact.isEmpty ? nil : contact)
            musicBrainz = provider
            return provider
        case .iTunes:
            if let iTunes { return iTunes }
            let provider = ITunesProvider()
            iTunes = provider
            return provider
        }
    }

    func saveTMDbToken(_ token: String) {
        let value = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { errorMessage = CredentialError.empty.localizedDescription; return }
        changeCredentials(for: .tmdb) {
            try await self.credentials.write(value, account: "tmdb.token")
        }
    }

    func saveTVDBCredentials(apiKey: String, pin: String) {
        let value = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { errorMessage = CredentialError.empty.localizedDescription; return }
        changeCredentials(for: .tvdb) {
            // A partial Keychain update must never pair the new key with
            // a previous session, even if no provider has been created yet.
            try await self.credentials.remove("tvdb.session")
            try await self.credentials.remove("tvdb.pin")
            try await self.credentials.write(value, account: "tvdb.apikey")
            let pin = pin.trimmingCharacters(in: .whitespacesAndNewlines)
            if !pin.isEmpty { try await self.credentials.write(pin, account: "tvdb.pin") }
        }
    }

    func removeTMDbCredential() {
        changeCredentials(for: .tmdb) { try await self.credentials.remove("tmdb.token") }
    }

    func removeTVDBCredential() {
        changeCredentials(for: .tvdb) {
            try await self.credentials.remove("tvdb.session")
            try await self.credentials.remove("tvdb.apikey")
            try await self.credentials.remove("tvdb.pin")
        }
    }

    func clearMetadataCache() {
        guard !isLocked else { return }
        onPosterReset?()
        Task {
            await tmdb?.clearCache()
            await tvdb?.clearCache()
            await musicBrainz?.clearCache()
            await iTunes?.clearCache()
            credentialStatus = "Cached catalog responses cleared. Reviewed metadata and rename history are retained."
        }
    }

    func testConnection(_ providerID: ProviderID) {
        guard !isLocked, !isSavingCredentials, !isTestingConnection else { return }
        if let notice = providerServiceNotice(for: providerID) { connectionStatus = notice; return }
        if let warning = languageMessage(for: providerID) { connectionStatus = warning; return }
        let revision = credentialRevision
        isTestingConnection = true
        connectionStatus = "Testing \(providerID.displayName)…"
        connectionTask = Task {
            defer { isTestingConnection = false; connectionTask = nil }
            do {
                let provider = try await provider(providerID)
                try Task.checkCancellation()
                guard revision == credentialRevision else { return }
                try await provider.testConnection(language: language)
                try Task.checkCancellation()
                guard revision == credentialRevision else { return }
                connectionStatus = "\(providerID.displayName) connection succeeded."
            } catch is CancellationError {
                guard revision == credentialRevision else { return }
                connectionStatus = "Connection test cancelled."
            } catch {
                guard revision == credentialRevision else { return }
                connectionStatus = providerErrorMessage(error, for: providerID)
            }
        }
    }

    private func changed() { updateTemplateExamples(); onChange?() }

    private func templateChanged() {
        guard !isApplyingPreset else { return }
        if namingProfile != .custom { namingProfile = .custom }
        else { changed() }
    }

    private func invalidateConnectionTest() {
        connectionTask?.cancel()
        credentialRevision = UUID()
        connectionStatus = ""
    }

    private func musicBrainzContactChanged() {
        preferences.set(musicBrainzContact, forKey: "musicBrainzContact")
        invalidateConnectionTest()
        let previousProvider = musicBrainz
        musicBrainz = nil
        Task { await previousProvider?.invalidate() }
        changed()
    }

    private func applyNamingProfile() {
        preferences.set(namingProfile.rawValue, forKey: "namingProfile")
        if let preset = NamingPreset(rawValue: namingProfile.rawValue) {
            namingBasePreset = preset
            preferences.set(preset.rawValue, forKey: "namingPresetBase")
            isApplyingPreset = true
            movieTemplate = preset.policy.movieTemplate.source
            episodeTemplate = preset.policy.episodeTemplate.source
            musicTemplate = (preset.policy.musicTemplate ?? .music).source
            isApplyingPreset = false
        }
        changed()
    }

    private func updateTemplateExamples() {
        templateTask?.cancel()
        let policy = namingPolicy
        templateTask = Task {
            do {
                try await Task.sleep(for: .milliseconds(120))
                let examples = try await templateWorker.run {
                    func render(_ metadata: MetadataSelection, fileExtension suffix: String) -> String {
                        do {
                            let leaf = try NamingEngine.basename(metadata: metadata, policy: policy) + "." + suffix
                            try NamingEngine.validateLeaf(leaf, maximumNameBytes: policy.maximumNameBytes)
                            return leaf
                        } catch { return error.localizedDescription }
                    }
                    let movie = render(MetadataSelection(kind: .movie, title: "Example Film", year: 2020), fileExtension: "mkv")
                    let episode = render(MetadataSelection(kind: .episode, title: "Example Series", year: 2022, season: 1,
                        episodes: [EpisodeMetadata(number: 2, title: "Second Steps")]), fileExtension: "mkv")
                    let music = render(MetadataSelection(kind: .music, title: "Blue Hour", year: 2024,
                        music: MusicMetadata(artist: "Example Artist", album: "Example Album", albumArtist: "Example Artist",
                            trackNumber: 3, discNumber: 1, discCount: 1)), fileExtension: "flac")
                    let multiDisc = render(MetadataSelection(kind: .music, title: "Blue Hour", year: 2024,
                        music: MusicMetadata(artist: "Example Artist", album: "Example Album", albumArtist: "Example Artist",
                            trackNumber: 3, discNumber: 2, discCount: 2)), fileExtension: "flac")
                    return (movie, episode, music, multiDisc)
                }
                try Task.checkCancellation()
                movieTemplateExample = examples.0
                episodeTemplateExample = examples.1
                musicTemplateExample = examples.2
                multiDiscTemplateExample = examples.3
            } catch is CancellationError { }
            catch { errorMessage = error.localizedDescription }
        }
    }

    private func changeCredentials(for account: CredentialAccount, _ operation: @escaping @MainActor () async throws -> Void) {
        guard !isSavingCredentials else { return }
        isSavingCredentials = true
        presenceRequest = UUID()
        isCheckingCredentials = false
        invalidateConnectionTest()
        onCredentialsWillChange?()
        Task {
            defer { isSavingCredentials = false }
            switch account {
            case .tmdb:
                await tmdb?.invalidate()
                tmdb = nil
            case .tvdb:
                await tvdb?.invalidate()
                tvdb = nil
            }
            do {
                try await operation()
                credentialStatus = "Keychain updated."
            } catch {
                credentialStatus = ""
                errorMessage = error.localizedDescription
            }
            await checkCredentials(checkTMDb: account == .tmdb || tmdbCredential == .pending,
                                   checkTVDB: account == .tvdb || tvdbCredential == .pending)
        }
    }
}
