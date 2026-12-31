import Foundation
import Photos
import CryptoKit
import SwiftUI

@MainActor
final class ScanStore: ObservableObject {
    enum Phase {
        case idle
        case scanning
        case done
    }

    @Published var phase: Phase = .idle
    @Published var progress: Double = 0
    @Published var progressText = ""
    @Published var errorMessage: String?
    @Published var totalPhotos = 0
    @Published var exactGroups: [PhotoGroup] = []
    @Published var lookAlikeGroups: [PhotoGroup] = []
    @Published var blurry: [PhotoItem] = []
    @Published var dark: [PhotoItem] = []
    @Published var screenshots: [PhotoItem] = []
    @Published var selected: Set<String> = []
    @Published var selectedBytes = 0
    @Published var isDeleting = false
    @Published var deletedCount = 0
    @Published var deletedBytes = 0

    private var items: [String: PhotoItem] = [:]

    var isClean: Bool {
        exactGroups.isEmpty && lookAlikeGroups.isEmpty && blurry.isEmpty && dark.isEmpty && screenshots.isEmpty
    }

    // MARK: - Scan

    func scan() async {
        guard phase != .scanning else { return }
        errorMessage = nil
        phase = .scanning
        progress = 0
        progressText = "Checking photo access"
        exactGroups = []
        lookAlikeGroups = []
        blurry = []
        dark = []
        screenshots = []
        selected = []
        selectedBytes = 0
        items = [:]
        deletedCount = 0
        deletedBytes = 0

        let allowed = await PhotoLibrary.requestAccess()
        guard allowed else {
            phase = .idle
            errorMessage = PhotoLibraryError.accessDenied.errorDescription
            return
        }

        let assets = PhotoLibrary.fetchPhotos()
        totalPhotos = assets.count
        guard !assets.isEmpty else {
            progress = 1
            progressText = "No photos in your library."
            phase = .done
            return
        }

        var assetById: [String: PHAsset] = [:]
        var fingerprints: [String: UInt64] = [:]
        var order: [String] = []

        // 1. Read every photo once: small grayscale copy -> fingerprint + sharpness + brightness.
        for (index, asset) in assets.enumerated() {
            if index % 10 == 0 {
                progressText = "Reading photo \(index + 1) of \(assets.count)"
                progress = Double(index) / Double(assets.count)
                await Task.yield()
            }
            let id = asset.localIdentifier
            assetById[id] = asset
            guard let cg = await PhotoLibrary.thumbnail(for: asset, maxSide: CGFloat(ScanRules.thumbnailSide)),
                  let gray = PhotoLibrary.grayscale(from: cg, maxSide: ScanRules.thumbnailSide) else {
                continue
            }
            let sharpness = TidyCore.laplacianVariance(gray: gray.pixels, width: gray.width, height: gray.height)
            let brightness = TidyCore.averageBrightness(gray: gray.pixels)
            items[id] = PhotoItem(
                id: id,
                createdAt: asset.creationDate,
                width: asset.pixelWidth,
                height: asset.pixelHeight,
                sharpness: sharpness,
                brightness: brightness,
                estimatedBytes: TidyCore.estimatedBytes(width: asset.pixelWidth, height: asset.pixelHeight),
                exactBytes: nil
            )
            order.append(id)
            if let fp = TidyCore.differenceHash(gray: gray.pixels, width: gray.width, height: gray.height) {
                fingerprints[id] = fp
            }
        }

        // 2. Exact duplicates: only photos with the same pixel size can be byte-identical.
        let sameSize = TidyCore.duplicateCandidates(
            order.compactMap { items[$0] }.map { (id: $0.id, width: $0.width, height: $0.height) }
        )
        var hashes: [(id: String, hash: String)] = []
        for (index, id) in sameSize.enumerated() {
            if index % 5 == 0 {
                progress = Double(index) / Double(max(1, sameSize.count))
                progressText = "Hashing same-size photo \(index + 1) of \(sameSize.count)"
                await Task.yield()
            }
            guard let asset = assetById[id], let data = await PhotoLibrary.imageData(for: asset) else { continue }
            let digest = SHA256.hash(data: data)
            let hex = digest.map { String(format: "%02x", $0) }.joined()
            hashes.append((id: id, hash: hex))
            items[id]?.exactBytes = data.count
        }

        var exact: [PhotoGroup] = []
        var exactMembers = Set<String>()
        for ids in TidyCore.groupByHash(hashes) {
            let members = ids.compactMap { items[$0] }
                .sorted { ($0.createdAt ?? .distantPast) < ($1.createdAt ?? .distantPast) }
            guard let keep = members.first, members.count > 1 else { continue }
            exactMembers.formUnion(ids)
            exact.append(PhotoGroup(
                id: "exact-" + (ids.first ?? ""),
                kind: .exact,
                keep: keep,
                others: Array(members.dropFirst())
            ))
        }
        exactGroups = exact

        // 3. Look-alikes: close in time and close in fingerprint.
        progressText = "Looking for look-alike photos"
        await Task.yield()
        let lookItems: [TidyCore.LookAlikeItem] = order.compactMap { id in
            guard let item = items[id], let fp = fingerprints[id], let date = item.createdAt, !exactMembers.contains(id) else {
                return nil
            }
            return TidyCore.LookAlikeItem(
                id: id,
                fingerprint: fp,
                takenAt: date.timeIntervalSince1970,
                sharpness: item.sharpness,
                pixelCount: item.width * item.height
            )
        }
        let clusters = TidyCore.groupLookAlikes(
            lookItems,
            maxDistance: ScanRules.lookAlikeMaxDistance,
            maxGap: ScanRules.lookAlikeGapSeconds
        )
        var lookGroups: [PhotoGroup] = []
        for ids in clusters {
            let members = ids.compactMap { items[$0] }
            guard members.count > 1 else { continue }
            let scores = members.map { (id: $0.id, sharpness: $0.sharpness, pixelCount: $0.width * $0.height) }
            guard let pick = TidyCore.pickKeeper(scores), let keep = items[pick.keep] else { continue }
            let others = pick.remove.compactMap { items[$0] }
            if others.isEmpty { continue }
            lookGroups.append(PhotoGroup(
                id: "look-" + (ids.first ?? ""),
                kind: .lookAlike,
                keep: keep,
                others: others
            ))
        }
        lookAlikeGroups = lookGroups

        // 4. Simple lists.
        let all = order.compactMap { items[$0] }
        blurry = all
            .filter { !exactMembers.contains($0.id) && $0.sharpness < ScanRules.blurryThreshold }
            .sorted { $0.sharpness < $1.sharpness }
        let blurryIds = Set(blurry.map { $0.id })
        dark = all
            .filter { !exactMembers.contains($0.id) && !blurryIds.contains($0.id) && $0.brightness < ScanRules.darkThreshold }
            .sorted { $0.brightness < $1.brightness }
        screenshots = all.filter { assetById[$0.id]?.mediaSubtypes.contains(.photoScreenshot) == true }

        // 5. Default selection: the extra copies in every duplicate and look-alike group.
        var suggested = Set<String>()
        for group in exactGroups + lookAlikeGroups {
            for other in group.others { suggested.insert(other.id) }
        }
        selected = suggested
        recomputeSelectedBytes()

        progress = 1
        progressText = "Done"
        phase = .done
    }

    // MARK: - Selection

    func toggle(_ id: String) {
        if selected.contains(id) {
            selected.remove(id)
        } else {
            selected.insert(id)
        }
        recomputeSelectedBytes()
    }

    private func recomputeSelectedBytes() {
        var total = 0
        for id in selected {
            total += items[id]?.sizeBytes ?? 0
        }
        selectedBytes = total
    }

    // MARK: - Delete

    func deleteSelected() async {
        let ids = Array(selected)
        guard !ids.isEmpty, !isDeleting else { return }
        isDeleting = true
        errorMessage = nil
        do {
            let bytes = ids.reduce(0) { $0 + (items[$1]?.sizeBytes ?? 0) }
            try await PhotoLibrary.delete(ids: ids)
            let removed = Set(ids)
            exactGroups = groupsWithoutSelected(exactGroups, selected: removed)
            lookAlikeGroups = groupsWithoutSelected(lookAlikeGroups, selected: removed)
            blurry.removeAll { removed.contains($0.id) }
            dark.removeAll { removed.contains($0.id) }
            screenshots.removeAll { removed.contains($0.id) }
            for id in ids { items[id] = nil }
            selected.removeAll()
            selectedBytes = 0
            totalPhotos = max(0, totalPhotos - ids.count)
            deletedCount = ids.count
            deletedBytes = bytes
        } catch {
            errorMessage = error.localizedDescription
        }
        isDeleting = false
    }

    private func groupsWithoutSelected(_ groups: [PhotoGroup], selected set: Set<String>) -> [PhotoGroup] {
        var out: [PhotoGroup] = []
        for group in groups {
            let left = group.others.filter { !set.contains($0.id) }
            if !left.isEmpty {
                out.append(PhotoGroup(id: group.id, kind: group.kind, keep: group.keep, others: left))
            }
        }
        return out
    }

    // MARK: - Report

    var reportText: String {
        let exactExtra = exactGroups.reduce(0) { $0 + $1.others.count }
        let lookExtra = lookAlikeGroups.reduce(0) { $0 + $1.others.count }
        let summary = TidyCore.ScanSummary(
            totalPhotos: totalPhotos,
            exactGroups: exactGroups.count,
            exactExtraPhotos: exactExtra,
            lookAlikeGroups: lookAlikeGroups.count,
            lookAlikeExtraPhotos: lookExtra,
            blurryPhotos: blurry.count,
            darkPhotos: dark.count,
            screenshots: screenshots.count,
            estimatedFreeBytes: selectedBytes,
            deletedPhotos: deletedCount,
            deletedBytes: deletedBytes
        )
        return TidyCore.reportText(summary: summary)
    }
}
