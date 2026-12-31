import Foundation

struct PhotoItem: Identifiable, Equatable {
    let id: String
    let createdAt: Date?
    let width: Int
    let height: Int
    let sharpness: Double
    let brightness: Double
    let estimatedBytes: Int
    var exactBytes: Int?

    /// Real size when we hashed the file, otherwise an estimate.
    var sizeBytes: Int { exactBytes ?? estimatedBytes }
}

struct PhotoGroup: Identifiable {
    enum Kind {
        case exact
        case lookAlike

        var title: String {
            switch self {
            case .exact: return "Exact duplicate"
            case .lookAlike: return "Look-alike"
            }
        }

        var note: String {
            switch self {
            case .exact: return "Same file bytes"
            case .lookAlike: return "Similar picture, taken close in time"
            }
        }
    }

    let id: String
    let kind: Kind
    let keep: PhotoItem
    let others: [PhotoItem]
}

struct ScanRules {
    static let thumbnailSide = 256
    static let blurryThreshold = 80.0
    static let darkThreshold = 0.10
    static let lookAlikeMaxDistance = 8
    static let lookAlikeGapSeconds: TimeInterval = 15 * 60
}
