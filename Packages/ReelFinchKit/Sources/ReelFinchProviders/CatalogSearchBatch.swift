import Foundation
import ReelFinchDomain

/// One explicit search can cover multiple episodes. Group the exact submitted
/// query once, in first-seen order. File IDs stay local and never enter a
/// request. Nothing here chooses a match or copies a review between files.
public struct CatalogSearchBatch: Sendable {
    public struct Group: Sendable {
        public let request: CatalogSearchRequest
        public fileprivate(set) var fileIDs: [UUID]
    }

    public private(set) var groups: [Group] = []
    private var index: [CatalogSearchRequest: Int] = [:]
    private var queued: Set<UUID> = []

    public init() {}

    public mutating func append(_ request: CatalogSearchRequest, for file: UUID) throws {
        guard queued.insert(file).inserted else { throw ProviderError.invalidRequest }
        if let position = index[request] {
            groups[position].fileIDs.append(file)
        } else {
            index[request] = groups.count
            groups.append(Group(request: request, fileIDs: [file]))
        }
    }
}

public extension ProviderError {
    /// Do not retry retirement, account, network or quota errors once per remaining file.
    /// Another provider in the batch can still run. A user retry starts fresh.
    var pausesCatalogBatch: Bool {
        switch self {
        case .missingCredential, .invalidCredential, .rateLimited, .missingProviderContact,
             .offline, .invalidated, .jikanRetired: true
        default: false
        }
    }
}
