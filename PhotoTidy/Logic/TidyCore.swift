import Foundation

/// Pure logic for PhotoTidy. No UIKit, no PhotoKit, no network.
/// Everything here is deterministic and covered by unit tests.
public enum TidyCore {

    // MARK: - Exact duplicates

    /// Only photos with the same pixel size can be byte-identical copies.
    /// Returns the ids of photos whose size appears more than once.
    public static func duplicateCandidates(_ photos: [(id: String, width: Int, height: Int)]) -> [String] {
        var bySize: [String: [String]] = [:]
        for p in photos {
            bySize["\(p.width)x\(p.height)", default: []].append(p.id)
        }
        var result: [String] = []
        for ids in bySize.values where ids.count > 1 {
            result.append(contentsOf: ids)
        }
        return result.sorted()
    }

    /// Groups ids that share a content hash (for example SHA-256 of the file bytes).
    /// Returns only groups with two or more members, sorted inside each group.
    public static func groupByHash(_ items: [(id: String, hash: String)]) -> [[String]] {
        var byHash: [String: [String]] = [:]
        for item in items {
            byHash[item.hash, default: []].append(item.id)
        }
        return byHash.values.filter { $0.count > 1 }.map { $0.sorted() }
    }

    // MARK: - Look-alike fingerprint

    /// Difference hash (dHash). The grayscale image is reduced to a 9x8 grid of
    /// block averages, then each pixel is compared with its right neighbour.
    /// 64 comparisons -> one UInt64. Equal pictures give equal hashes.
    public static func differenceHash(gray: [UInt8], width: Int, height: Int) -> UInt64? {
        guard width >= 9, height >= 8, gray.count == width * height else { return nil }
        let cols = 9
        let rows = 8
        var grid = [Double](repeating: 0, count: cols * rows)
        for r in 0..<rows {
            let y0 = r * height / rows
            let y1 = max(y0 + 1, (r + 1) * height / rows)
            for c in 0..<cols {
                let x0 = c * width / cols
                let x1 = max(x0 + 1, (c + 1) * width / cols)
                var sum = 0
                var count = 0
                for y in y0..<min(y1, height) {
                    for x in x0..<min(x1, width) {
                        sum += Int(gray[y * width + x])
                        count += 1
                    }
                }
                grid[r * cols + c] = count > 0 ? Double(sum) / Double(count) : 0
            }
        }
        var bits: UInt64 = 0
        for r in 0..<rows {
            for c in 0..<(cols - 1) {
                bits <<= 1
                if grid[r * cols + c] > grid[r * cols + c + 1] {
                    bits |= 1
                }
            }
        }
        return bits
    }

    /// Number of different bits between two fingerprints (0 = same, 64 = opposite).
    public static func hammingDistance(_ a: UInt64, _ b: UInt64) -> Int {
        return (a ^ b).nonzeroBitCount
    }

    public struct LookAlikeItem: Equatable {
        public let id: String
        public let fingerprint: UInt64
        public let takenAt: TimeInterval
        public let sharpness: Double
        public let pixelCount: Int

        public init(id: String, fingerprint: UInt64, takenAt: TimeInterval, sharpness: Double, pixelCount: Int) {
            self.id = id
            self.fingerprint = fingerprint
            self.takenAt = takenAt
            self.sharpness = sharpness
            self.pixelCount = pixelCount
        }
    }

    /// Groups look-alike photos. Two photos join the same group when they were
    /// taken within `maxGap` seconds of each other and their fingerprints differ
    /// in at most `maxDistance` bits. Groups are transitive (union-find).
    public static func groupLookAlikes(
        _ items: [LookAlikeItem],
        maxDistance: Int = 8,
        maxGap: TimeInterval = 900
    ) -> [[String]] {
        guard items.count > 1 else { return [] }
        let sorted = items.sorted { ($0.takenAt, $0.id) < ($1.takenAt, $1.id) }
        var parent = Array(0..<sorted.count)

        func find(_ start: Int) -> Int {
            var x = start
            while parent[x] != x {
                parent[x] = parent[parent[x]]
                x = parent[x]
            }
            return x
        }
        func union(_ a: Int, _ b: Int) {
            let ra = find(a)
            let rb = find(b)
            if ra != rb { parent[rb] = ra }
        }

        for i in 0..<sorted.count {
            var j = i + 1
            while j < sorted.count {
                if sorted[j].takenAt - sorted[i].takenAt > maxGap { break }
                if hammingDistance(sorted[i].fingerprint, sorted[j].fingerprint) <= maxDistance {
                    union(i, j)
                }
                j += 1
            }
        }

        var clusters: [Int: [String]] = [:]
        for i in 0..<sorted.count {
            clusters[find(i), default: []].append(sorted[i].id)
        }
        return clusters.values.filter { $0.count > 1 }.map { $0.sorted() }
    }

    public struct KeeperPick: Equatable {
        public let keep: String
        public let remove: [String]
    }

    /// Picks the best photo to keep in a group: the sharpest one, then the
    /// largest one, then the first id. The rest are suggested for delete.
    public static func pickKeeper(_ scores: [(id: String, sharpness: Double, pixelCount: Int)]) -> KeeperPick? {
        guard !scores.isEmpty else { return nil }
        let sorted = scores.sorted { a, b in
            if a.sharpness != b.sharpness { return a.sharpness > b.sharpness }
            if a.pixelCount != b.pixelCount { return a.pixelCount > b.pixelCount }
            return a.id < b.id
        }
        let keep = sorted[0].id
        let remove = sorted.dropFirst().map { $0.id }.sorted()
        return KeeperPick(keep: keep, remove: remove)
    }

    // MARK: - Image quality

    /// Variance of the Laplacian of a grayscale buffer (row-major, 0...255).
    /// Higher = more edge detail = sharper. A flat or blurry image is near 0.
    public static func laplacianVariance(gray: [UInt8], width: Int, height: Int) -> Double {
        guard width >= 3, height >= 3, gray.count == width * height else { return 0 }
        var sum = 0.0
        var sumSq = 0.0
        var n = 0.0
        for y in 1..<(height - 1) {
            let row = y * width
            for x in 1..<(width - 1) {
                let i = row + x
                let lap = 4.0 * Double(gray[i])
                    - Double(gray[i - 1])
                    - Double(gray[i + 1])
                    - Double(gray[i - width])
                    - Double(gray[i + width])
                sum += lap
                sumSq += lap * lap
                n += 1
            }
        }
        guard n > 0 else { return 0 }
        let mean = sum / n
        return (sumSq / n) - (mean * mean)
    }

    /// Average brightness of a grayscale buffer, 0 (black) ... 1 (white).
    public static func averageBrightness(gray: [UInt8]) -> Double {
        guard !gray.isEmpty else { return 0 }
        var sum = 0
        for v in gray { sum += Int(v) }
        return Double(sum) / Double(gray.count) / 255.0
    }

    // MARK: - Sizes and report

    /// Rough file size for a photo that has not been hashed yet.
    /// About 0.35 bytes per pixel, which is common for iPhone HEIC photos.
    public static func estimatedBytes(width: Int, height: Int) -> Int {
        let pixels = Double(max(0, width)) * Double(max(0, height))
        return Int(pixels * 0.35)
    }

    /// Decimal units (1 MB = 1,000,000 bytes), one decimal place.
    public static func formatBytes(_ bytes: Int) -> String {
        let value = Double(max(0, bytes))
        if value < 1000 { return "\(Int(value)) B" }
        let kb = value / 1000.0
        if kb < 1000 { return String(format: "%.1f KB", kb) }
        let mb = kb / 1000.0
        if mb < 1000 { return String(format: "%.1f MB", mb) }
        return String(format: "%.2f GB", mb / 1000.0)
    }

    public struct ScanSummary: Equatable {
        public var totalPhotos: Int
        public var exactGroups: Int
        public var exactExtraPhotos: Int
        public var lookAlikeGroups: Int
        public var lookAlikeExtraPhotos: Int
        public var blurryPhotos: Int
        public var darkPhotos: Int
        public var screenshots: Int
        public var estimatedFreeBytes: Int
        public var deletedPhotos: Int
        public var deletedBytes: Int

        public init(
            totalPhotos: Int = 0,
            exactGroups: Int = 0,
            exactExtraPhotos: Int = 0,
            lookAlikeGroups: Int = 0,
            lookAlikeExtraPhotos: Int = 0,
            blurryPhotos: Int = 0,
            darkPhotos: Int = 0,
            screenshots: Int = 0,
            estimatedFreeBytes: Int = 0,
            deletedPhotos: Int = 0,
            deletedBytes: Int = 0
        ) {
            self.totalPhotos = totalPhotos
            self.exactGroups = exactGroups
            self.exactExtraPhotos = exactExtraPhotos
            self.lookAlikeGroups = lookAlikeGroups
            self.lookAlikeExtraPhotos = lookAlikeExtraPhotos
            self.blurryPhotos = blurryPhotos
            self.darkPhotos = darkPhotos
            self.screenshots = screenshots
            self.estimatedFreeBytes = estimatedFreeBytes
            self.deletedPhotos = deletedPhotos
            self.deletedBytes = deletedBytes
        }
    }

    /// Plain text report. The user can share it from the app.
    public static func reportText(summary s: ScanSummary) -> String {
        var lines: [String] = []
        lines.append("PhotoTidy scan report")
        lines.append("Photos checked: \(s.totalPhotos)")
        lines.append("Exact duplicates: \(s.exactGroups) group(s), \(s.exactExtraPhotos) extra photo(s)")
        lines.append("Look-alikes: \(s.lookAlikeGroups) group(s), \(s.lookAlikeExtraPhotos) extra photo(s)")
        lines.append("Blurry photos: \(s.blurryPhotos)")
        lines.append("Dark shots: \(s.darkPhotos)")
        lines.append("Screenshots: \(s.screenshots)")
        lines.append("Estimated space from current selection: \(formatBytes(s.estimatedFreeBytes))")
        if s.deletedPhotos > 0 {
            lines.append("Moved to Recently Deleted: \(s.deletedPhotos) photo(s), about \(formatBytes(s.deletedBytes))")
        }
        lines.append("All checks ran on this iPhone. Nothing was uploaded.")
        lines.append("Sizes are estimates (about 0.35 bytes per pixel) except for exact duplicates, which use the real file size.")
        return lines.joined(separator: "\n")
    }
}
