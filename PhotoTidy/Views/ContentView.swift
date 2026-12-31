import SwiftUI

struct ContentView: View {
    @StateObject private var store = ScanStore()
    @State private var alertKind: AlertKind?

    enum AlertKind: Identifiable {
        case confirmDelete
        case deleted

        var id: Int {
            switch self {
            case .confirmDelete: return 1
            case .deleted: return 2
            }
        }
    }

    private let tileSide: CGFloat = 86
    private let columns = [GridItem(.adaptive(minimum: 86), spacing: 8)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    introCard
                    if store.phase == .scanning { progressCard }
                    if let message = store.errorMessage { errorCard(message) }
                    if store.phase == .done { results }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("PhotoTidy")
            .toolbar {
                if store.phase == .done {
                    ToolbarItem(placement: .topBarTrailing) {
                        ShareLink(item: store.reportText) {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { bottomBar }
            .alert(item: $alertKind) { kind in makeAlert(kind) }
        }
    }

    // MARK: - Intro

    private var introCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Clean your photo library on your phone.")
                .font(.title3.bold())
            Text("PhotoTidy checks each photo on this iPhone. It finds exact duplicates, look-alikes, blurry shots, dark shots and screenshots. Nothing is uploaded. You choose what to delete, and deleted photos go to Recently Deleted for 30 days.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button {
                Task { await store.scan() }
            } label: {
                Label(store.phase == .done ? "Scan again" : "Scan my photos", systemImage: "magnifyingglass")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(store.phase == .scanning)
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var progressCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            ProgressView(value: store.progress)
            Text(store.progressText)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func errorCard(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.footnote)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Results

    @ViewBuilder
    private var results: some View {
        summaryCard
        if store.isClean {
            cleanCard
        }
        if !store.exactGroups.isEmpty {
            sectionHeader("Exact duplicates", "\(store.exactGroups.count) group(s). One copy is kept, the others are selected.")
            ForEach(store.exactGroups) { group in
                GroupCard(group: group, selected: store.selected) { store.toggle($0) }
            }
        }
        if !store.lookAlikeGroups.isEmpty {
            sectionHeader("Look-alikes", "\(store.lookAlikeGroups.count) group(s). The sharpest is kept, the rest are selected.")
            ForEach(store.lookAlikeGroups) { group in
                GroupCard(group: group, selected: store.selected) { store.toggle($0) }
            }
        }
        if !store.blurry.isEmpty {
            sectionHeader("Blurry photos", "\(store.blurry.count) photo(s), worst first. Tap to add or remove from the delete list.")
            tileGrid(store.blurry)
        }
        if !store.dark.isEmpty {
            sectionHeader("Dark shots", "\(store.dark.count) photo(s) that are mostly black.")
            tileGrid(store.dark)
        }
        if !store.screenshots.isEmpty {
            sectionHeader("Screenshots", "\(store.screenshots.count) screenshot(s). Check them before you delete.")
            tileGrid(store.screenshots)
        }
        Text("Sizes are estimates (about 0.35 bytes per pixel), except exact duplicates, which use the real file size.")
            .font(.caption2)
            .foregroundStyle(.secondary)
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(store.totalPhotos) photos checked")
                .font(.headline)
            statRow("Exact duplicates", "\(store.exactGroups.count) group(s)")
            statRow("Look-alikes", "\(store.lookAlikeGroups.count) group(s)")
            statRow("Blurry", "\(store.blurry.count)")
            statRow("Dark shots", "\(store.dark.count)")
            statRow("Screenshots", "\(store.screenshots.count)")
            Divider()
            Text("Selected for delete: \(store.selected.count) · about \(TidyCore.formatBytes(store.selectedBytes))")
                .font(.subheadline.weight(.semibold))
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var cleanCard: some View {
        Text("Nothing to clean was found. Your library looks tidy.")
            .font(.subheadline)
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func statRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .font(.subheadline)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.semibold))
        }
    }

    private func sectionHeader(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.headline)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.top, 4)
    }

    private func tileGrid(_ items: [PhotoItem]) -> some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(items) { item in
                PhotoTile(
                    item: item,
                    side: tileSide,
                    isSelected: store.selected.contains(item.id),
                    isSelectable: true,
                    badge: nil,
                    badgeColor: .orange,
                    action: { store.toggle(item.id) }
                )
            }
        }
    }

    // MARK: - Bottom bar

    @ViewBuilder
    private var bottomBar: some View {
        if store.phase == .done && !store.selected.isEmpty {
            VStack(spacing: 6) {
                Button(role: .destructive) {
                    alertKind = .confirmDelete
                } label: {
                    HStack {
                        Image(systemName: "trash")
                        Text("Delete \(store.selected.count) selected · ~\(TidyCore.formatBytes(store.selectedBytes))")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .controlSize(.large)
                .disabled(store.isDeleting)

                Text("Photos move to Recently Deleted for 30 days. Keeper photos are never selected.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(.thinMaterial)
        }
    }

    // MARK: - Alerts

    private func makeAlert(_ kind: AlertKind) -> Alert {
        switch kind {
        case .confirmDelete:
            let count = store.selected.count
            let size = TidyCore.formatBytes(store.selectedBytes)
            return Alert(
                title: Text("Move \(count) photo\(count == 1 ? "" : "s") to Recently Deleted?"),
                message: Text("They stay in Recently Deleted for 30 days, so you can bring them back. About \(size) freed."),
                primaryButton: .destructive(Text("Delete")) {
                    Task {
                        await store.deleteSelected()
                        if store.errorMessage == nil {
                            alertKind = .deleted
                        }
                    }
                },
                secondaryButton: .cancel()
            )
        case .deleted:
            let count = store.deletedCount
            return Alert(
                title: Text("Moved \(count) photo\(count == 1 ? "" : "s")"),
                message: Text("Find them in Photos > Albums > Utilities > Recently Deleted. About \(TidyCore.formatBytes(store.deletedBytes)) freed."),
                dismissButton: .default(Text("OK"))
            )
        }
    }
}
