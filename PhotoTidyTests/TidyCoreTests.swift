import XCTest
@testable import PhotoTidy

final class TidyCoreTests: XCTestCase {

    // MARK: - Exact duplicates

    func testDuplicateCandidatesKeepsOnlySharedSizes() {
        let photos: [(id: String, width: Int, height: Int)] = [
            ("a", 100, 100),
            ("b", 100, 100),
            ("c", 200, 100),
            ("d", 200, 100),
            ("e", 50, 50)
        ]
        XCTAssertEqual(TidyCore.duplicateCandidates(photos), ["a", "b", "c", "d"])
    }

    func testDuplicateCandidatesEmptyWhenAllUnique() {
        let photos: [(id: String, width: Int, height: Int)] = [
            ("a", 100, 100),
            ("b", 200, 100)
        ]
        XCTAssertEqual(TidyCore.duplicateCandidates(photos), [])
    }

    func testGroupByHashGroupsOnlyRepeats() {
        let items: [(id: String, hash: String)] = [
            ("a", "aa"), ("b", "aa"), ("c", "bb"), ("d", "cc"), ("e", "cc")
        ]
        let groups = TidyCore.groupByHash(items).map { $0.sorted() }.sorted { ($0.first ?? "") < ($1.first ?? "") }
        XCTAssertEqual(groups, [["a", "b"], ["d", "e"]])
    }

    // MARK: - Fingerprint

    private func gradient(width: Int, height: Int) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                out[y * width + x] = UInt8((x * 255) / max(1, width - 1))
            }
        }
        return out
    }

    /// Alternating light and dark blocks, the same picture at any size.
    private func checker(width: Int, height: Int) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                let bx = x * 9 / width
                let by = y * 8 / height
                out[y * width + x] = (bx + by) % 2 == 0 ? 200 : 50
            }
        }
        return out
    }

    func testDifferenceHashIsDeterministic() {
        let gray = checker(width: 64, height: 64)
        let a = TidyCore.differenceHash(gray: gray, width: 64, height: 64)
        let b = TidyCore.differenceHash(gray: gray, width: 64, height: 64)
        XCTAssertNotNil(a)
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, UInt64(0))
    }

    func testDifferenceHashMatchesForSamePictureAtDifferentSize() {
        let small = checker(width: 64, height: 64)
        let big = checker(width: 180, height: 180)
        let hs = TidyCore.differenceHash(gray: small, width: 64, height: 64)
        let hb = TidyCore.differenceHash(gray: big, width: 180, height: 180)
        XCTAssertNotNil(hs)
        XCTAssertNotNil(hb)
        XCTAssertEqual(TidyCore.hammingDistance(hs!, hb!), 0)
    }

    func testDifferenceHashFlatGradientIsZero() {
        // A pure left-to-right ramp has no left/right difference in any row.
        let gray = gradient(width: 64, height: 64)
        XCTAssertEqual(TidyCore.differenceHash(gray: gray, width: 64, height: 64), 0)
    }

    func testDifferenceHashFlatImageIsZero() {
        let flat = [UInt8](repeating: 128, count: 64 * 64)
        XCTAssertEqual(TidyCore.differenceHash(gray: flat, width: 64, height: 64), 0)
    }

    func testDifferenceHashRejectsTinyImage() {
        XCTAssertNil(TidyCore.differenceHash(gray: [1, 2, 3], width: 3, height: 1))
    }

    func testHammingDistance() {
        XCTAssertEqual(TidyCore.hammingDistance(0, 0), 0)
        XCTAssertEqual(TidyCore.hammingDistance(UInt64.max, UInt64.max), 0)
        XCTAssertEqual(TidyCore.hammingDistance(0, UInt64.max), 64)
        XCTAssertEqual(TidyCore.hammingDistance(0b1010, 0b0011), 2)
    }

    // MARK: - Look-alike grouping

    func testLookAlikesPairWithinWindowAndDistance() {
        let items = [
            TidyCore.LookAlikeItem(id: "a", fingerprint: 0, takenAt: 1000, sharpness: 50, pixelCount: 100),
            TidyCore.LookAlikeItem(id: "b", fingerprint: 0b11, takenAt: 1010, sharpness: 90, pixelCount: 100),
            TidyCore.LookAlikeItem(id: "c", fingerprint: 0, takenAt: 5000, sharpness: 90, pixelCount: 100)
        ]
        let groups = TidyCore.groupLookAlikes(items, maxDistance: 4, maxGap: 60)
        XCTAssertEqual(groups, [["a", "b"]])
    }

    func testLookAlikesRespectDistanceLimit() {
        let items = [
            TidyCore.LookAlikeItem(id: "a", fingerprint: 0, takenAt: 1000, sharpness: 50, pixelCount: 100),
            TidyCore.LookAlikeItem(id: "b", fingerprint: UInt64.max, takenAt: 1005, sharpness: 50, pixelCount: 100)
        ]
        XCTAssertEqual(TidyCore.groupLookAlikes(items, maxDistance: 4, maxGap: 60), [])
    }

    func testLookAlikesChainAcrossWindow() {
        // a-b and b-c are linked; a-c are 100 seconds apart (over the 60s gap) but still one group.
        let items = [
            TidyCore.LookAlikeItem(id: "a", fingerprint: 0, takenAt: 0, sharpness: 50, pixelCount: 100),
            TidyCore.LookAlikeItem(id: "b", fingerprint: 0, takenAt: 50, sharpness: 50, pixelCount: 100),
            TidyCore.LookAlikeItem(id: "c", fingerprint: 0, takenAt: 100, sharpness: 50, pixelCount: 100)
        ]
        XCTAssertEqual(TidyCore.groupLookAlikes(items, maxDistance: 4, maxGap: 60), [["a", "b", "c"]])
    }

    func testLookAlikesNeedTwoPhotos() {
        let one = [TidyCore.LookAlikeItem(id: "a", fingerprint: 0, takenAt: 0, sharpness: 50, pixelCount: 100)]
        XCTAssertEqual(TidyCore.groupLookAlikes(one), [])
        XCTAssertEqual(TidyCore.groupLookAlikes([]), [])
    }

    // MARK: - Keeper

    func testPickKeeperChoosesSharpestThenLargest() {
        let scores: [(id: String, sharpness: Double, pixelCount: Int)] = [
            ("a", 100, 1000),
            ("b", 300, 1000),
            ("c", 300, 4000)
        ]
        let pick = TidyCore.pickKeeper(scores)
        XCTAssertEqual(pick?.keep, "c")
        XCTAssertEqual(pick?.remove, ["a", "b"])
    }

    func testPickKeeperNilForEmpty() {
        XCTAssertNil(TidyCore.pickKeeper([]))
    }

    // MARK: - Sharpness and brightness

    func testSharpnessEqualsZeroForFlatImage() {
        let flat = [UInt8](repeating: 100, count: 32 * 32)
        XCTAssertEqual(TidyCore.laplacianVariance(gray: flat, width: 32, height: 32), 0, accuracy: 0.0001)
    }

    func testSharpnessHigherForEdgesThanForBlur() {
        let w = 32
        let h = 32
        var sharp = [UInt8](repeating: 0, count: w * h)
        var soft = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                sharp[y * w + x] = x % 2 == 0 ? 0 : 255
                soft[y * w + x] = UInt8(120 + (x % 2 == 0 ? 0 : 15))
            }
        }
        let s = TidyCore.laplacianVariance(gray: sharp, width: w, height: h)
        let b = TidyCore.laplacianVariance(gray: soft, width: w, height: h)
        XCTAssertGreaterThan(s, b)
        XCTAssertGreaterThan(s, 1000)
    }

    func testSharpnessRejectsSmallBuffer() {
        XCTAssertEqual(TidyCore.laplacianVariance(gray: [1, 2, 3, 4], width: 2, height: 2), 0)
    }

    func testAverageBrightness() {
        XCTAssertEqual(TidyCore.averageBrightness(gray: [0, 0, 0]), 0, accuracy: 0.0001)
        XCTAssertEqual(TidyCore.averageBrightness(gray: [255, 255]), 1, accuracy: 0.0001)
        XCTAssertEqual(TidyCore.averageBrightness(gray: [0, 255]), 0.5, accuracy: 0.0001)
        XCTAssertEqual(TidyCore.averageBrightness(gray: []), 0, accuracy: 0.0001)
    }

    // MARK: - Sizes and format

    func testEstimatedBytes() {
        XCTAssertEqual(TidyCore.estimatedBytes(width: 1000, height: 1000), 350_000)
        XCTAssertEqual(TidyCore.estimatedBytes(width: 0, height: 10), 0)
    }

    func testFormatBytes() {
        XCTAssertEqual(TidyCore.formatBytes(0), "0 B")
        XCTAssertEqual(TidyCore.formatBytes(950), "950 B")
        XCTAssertEqual(TidyCore.formatBytes(1_000), "1.0 KB")
        XCTAssertEqual(TidyCore.formatBytes(1_500_000), "1.5 MB")
        XCTAssertEqual(TidyCore.formatBytes(2_340_000_000), "2.34 GB")
        XCTAssertEqual(TidyCore.formatBytes(-5), "0 B")
    }

    // MARK: - Report

    func testReportTextContainsKeyLines() {
        let summary = TidyCore.ScanSummary(
            totalPhotos: 1200,
            exactGroups: 2,
            exactExtraPhotos: 3,
            lookAlikeGroups: 4,
            lookAlikeExtraPhotos: 6,
            blurryPhotos: 5,
            darkPhotos: 2,
            screenshots: 30,
            estimatedFreeBytes: 1_500_000,
            deletedPhotos: 0,
            deletedBytes: 0
        )
        let text = TidyCore.reportText(summary: summary)
        XCTAssertTrue(text.contains("Photos checked: 1200"))
        XCTAssertTrue(text.contains("Exact duplicates: 2 group(s), 3 extra photo(s)"))
        XCTAssertTrue(text.contains("Look-alikes: 4 group(s), 6 extra photo(s)"))
        XCTAssertTrue(text.contains("Blurry photos: 5"))
        XCTAssertTrue(text.contains("Dark shots: 2"))
        XCTAssertTrue(text.contains("Screenshots: 30"))
        XCTAssertTrue(text.contains("1.5 MB"))
        XCTAssertTrue(text.contains("Nothing was uploaded"))
        XCTAssertFalse(text.contains("Recently Deleted"))
    }

    func testReportTextMentionsDeletedPhotos() {
        let summary = TidyCore.ScanSummary(deletedPhotos: 4, deletedBytes: 12_000_000)
        let text = TidyCore.reportText(summary: summary)
        XCTAssertTrue(text.contains("Moved to Recently Deleted: 4 photo(s), about 12.0 MB"))
    }
}
