import SwiftUI
import Photos
import UIKit

struct ThumbnailView: View {
    let assetId: String
    let side: CGFloat
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color(.secondarySystemBackground)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "photo")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: side, height: side)
        .clipped()
        .task(id: assetId) {
            if image != nil { return }
            if let asset = PhotoLibrary.asset(withId: assetId),
               let cg = await PhotoLibrary.thumbnail(for: asset, maxSide: side * 3) {
                image = UIImage(cgImage: cg)
            }
        }
    }
}

struct PhotoTile: View {
    let item: PhotoItem
    let side: CGFloat
    let isSelected: Bool
    let isSelectable: Bool
    let badge: String?
    let badgeColor: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                ThumbnailView(assetId: item.id, side: side)
                if let badge {
                    Text(badge)
                        .font(.caption2.bold())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(badgeColor)
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                        .padding(4)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                if isSelectable {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isSelected ? .red : .white)
                        .shadow(radius: 2)
                        .padding(5)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
            }
        }
        .buttonStyle(.plain)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isSelected ? Color.red : Color.clear, lineWidth: 3)
        )
        .opacity(isSelectable ? 1 : 0.95)
        .disabled(!isSelectable)
    }
}

struct GroupCard: View {
    let group: PhotoGroup
    let selected: Set<String>
    let onToggle: (String) -> Void

    private let side: CGFloat = 86

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(group.kind.note)
                .font(.caption)
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    PhotoTile(
                        item: group.keep,
                        side: side,
                        isSelected: false,
                        isSelectable: false,
                        badge: "Keep",
                        badgeColor: .green,
                        action: {}
                    )
                    ForEach(group.others) { item in
                        PhotoTile(
                            item: item,
                            side: side,
                            isSelected: selected.contains(item.id),
                            isSelectable: true,
                            badge: nil,
                            badgeColor: .red,
                            action: { onToggle(item.id) }
                        )
                    }
                }
            }
        }
        .padding(10)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}
