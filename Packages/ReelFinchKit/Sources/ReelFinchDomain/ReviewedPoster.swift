import Foundation

/// Session-only association. A file rename can preserve its poster, but a
/// different source, replaced file or different catalog selection cannot.
public struct ReviewedPoster: Sendable {
    private let source: FileSnapshot
    private let record: CatalogIdentity
    private let poster: CatalogPoster

    public init?(file: FileSnapshot, candidate: MetadataCandidate, selection: MetadataSelection) {
        guard file.kind == .video, file.identity.linkCount == 1, selection.confirmed,
              case .catalog(let identity, _) = selection.provenance, let poster = candidate.poster,
              selection.kind == identity.kind,
              candidate.identity.provider == identity.provider,
              candidate.identity.recordID == identity.recordID, poster.belongs(to: identity) else { return nil }
        switch (candidate.identity.kind, identity.kind) {
        case (.movie, .movie): break
        case (.series, .episode) where identity.seriesID == candidate.identity.recordID: break
        default: return nil
        }
        self.source = file
        self.record = identity
        self.poster = poster
    }

    public func artwork(for file: FileSnapshot, metadata: MetadataSelection?, activeCatalog: ProviderID) -> CatalogPoster? {
        guard file.id == source.id, file.rootID == source.rootID, file.kind == .video,
              file.identity.matchesContent(source.identity, allowDeviceChange: true),
              activeCatalog == record.provider, let metadata, metadata.confirmed,
              metadata.kind == record.kind, case .catalog(let identity, _) = metadata.provenance,
              identity == record else { return nil }
        return poster
    }
}
