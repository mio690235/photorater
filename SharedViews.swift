import SwiftUI
import Photos
import PhotosUI
import UIKit
import AVKit

// MARK: - 按尺寸加载照片

struct AssetImage: View {
    let asset: PHAsset
    var target: CGSize? = nil

    @State private var image: UIImage?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: geo.size.width, height: geo.size.height)
                } else {
                    ProgressView().tint(.white)
                }
            }
            .task(id: asset.localIdentifier) {
                let size = target ?? CGSize(width: geo.size.width * 2,
                                            height: geo.size.height * 2)
                image = await ThumbnailLoader.shared.image(for: asset, size: size, highQuality: true)
            }
        }
    }
}

struct ThumbImage: View {
    let asset: PHAsset
    var side: CGFloat = 300

    @State private var image: UIImage?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.gray.opacity(0.18)
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                }
            }
        }
        .frame(width: side, height: side)
        .task(id: asset.localIdentifier) {
            image = await ThumbnailLoader.shared.image(for: asset,
                                                       size: CGSize(width: side * 2, height: side * 2))
        }
    }
}

// MARK: - 媒体类型角标

struct MediaBadge: View {
    let kind: MediaKind

    private var color: Color {
        switch kind {
        case .live: return .orange
        case .raw: return Color(white: 0.8)
        case .video: return .blue
        case .panorama: return .green
        case .photo: return .white
        }
    }

    var body: some View {
        if let text = kind.badgeText {
            HStack(spacing: 3) {
                if kind.isVideo {
                    Image(systemName: "play.fill").font(.system(size: 8, weight: .bold))
                }
                Text(text)
                    .font(.system(size: 10, weight: .bold))
                    .monospacedDigit()
            }
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(color.opacity(0.45), lineWidth: 0.5)
            )
        }
    }
}

// MARK: - 视频预览

struct VideoPreview: View {
    let asset: PHAsset

    @State private var player: AVPlayer?
    @State private var failed = false

    var body: some View {
        ZStack {
            Color.black
            if let player {
                VideoPlayer(player: player)
            } else if failed {
                VStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle")
                    Text("视频无法载入").font(.caption)
                }
                .foregroundStyle(.secondary)
            } else {
                ProgressView().tint(.white)
            }
        }
        .task(id: asset.localIdentifier) {
            let item = await AssetPreview.loadPlayerItem(for: asset)
            if let item {
                let p = AVPlayer(playerItem: item)
                player = p
                p.play()
            } else {
                failed = true
            }
        }
        .onDisappear {
            player?.pause()
            player = nil
        }
    }
}

// MARK: - LIVE Photo 播放

struct LivePhotoView: UIViewRepresentable {
    let asset: PHAsset

    func makeUIView(context: Context) -> PHLivePhotoView {
        let view = PHLivePhotoView()
        view.contentMode = .scaleAspectFit
        return view
    }

    func updateUIView(_ uiView: PHLivePhotoView, context: Context) {
        let options = PHLivePhotoRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true

        PHImageManager.default().requestLivePhoto(
            for: asset,
            targetSize: .zero,
            contentMode: .aspectFit,
            options: options
        ) { livePhoto, _ in
            uiView.livePhoto = livePhoto
            uiView.startPlayback(with: .full)
        }
    }
}

// MARK: - 顶部入口行（两页复用，可长按拖拽排序）

struct FilterChipItem: Identifiable {
    let id: String
    let label: String
    let value: String
    let action: () -> Void
}

struct ChipOrderRow: View {
    @Binding var order: [String]
    let itemsByID: [String: FilterChipItem]
    let onReorder: () -> Void

    @State private var dragID: String?
    @State private var dragX: CGFloat = 0

    private var items: [FilterChipItem] {
        order.compactMap { itemsByID[$0] }
    }

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 6) {
                ForEach(items) { item in
                    chipView(item, rowWidth: geo.size.width)
                }
            }
        }
        .frame(height: 30)
    }

    private func chipView(_ item: FilterChipItem, rowWidth: CGFloat) -> some View {
        let isDragging = dragID == item.id
        return HStack(spacing: 4) {
            Text(item.label)
                .foregroundStyle(.white.opacity(0.7))
            Text(item.value)
                .foregroundStyle(.yellow)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Image(systemName: "chevron.down")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(.white.opacity(0.5))
        }
        .font(.system(size: 10, weight: .semibold))
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(.black.opacity(0.42), in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 0.5))
        .offset(x: isDragging ? dragX : 0)
        .scaleEffect(isDragging ? 1.06 : 1)
        .zIndex(isDragging ? 1 : 0)
        .onTapGesture { item.action() }
        .gesture(dragGesture(for: item, rowWidth: rowWidth))
    }

    private func dragGesture(for item: FilterChipItem, rowWidth: CGFloat) -> some Gesture {
        LongPressGesture(minimumDuration: 0.4)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .onChanged { value in
                switch value {
                case .first(true):
                    dragID = item.id
                    dragX = 0
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                case .second(true, let drag):
                    guard dragID == item.id else { return }
                    guard let drag else { return }
                    let tx = drag.translation.width
                    let slot = rowWidth / CGFloat(order.count)
                    var newX = tx
                    if let idx = order.firstIndex(of: item.id) {
                        if newX > slot / 2, idx < order.count - 1 {
                            order.swapAt(idx, idx + 1)
                            newX -= slot
                        } else if newX < -slot / 2, idx > 0 {
                            order.swapAt(idx, idx - 1)
                            newX += slot
                        }
                    }
                    dragX = newX
                default:
                    break
                }
            }
            .onEnded { _ in
                dragID = nil
                dragX = 0
                onReorder()
            }
    }
}

// MARK: - 根视图

struct RootView: View {
    @EnvironmentObject private var library: PhotoLibrary
    @State private var tab = 0

    private var hasAccess: Bool {
        library.authStatus == .authorized || library.authStatus == .limited
    }

    var body: some View {
        Group {
            if hasAccess {
                TabView(selection: $tab) {
                    RatingView()
                        .tabItem { Label("评分", systemImage: "star") }
                        .tag(0)
                    ReviewView()
                        .tabItem { Label("筛选删除", systemImage: "trash") }
                        .tag(1)
                }
                .tint(.yellow)
            } else {
                PermissionView()
            }
        }
        .task { await library.bootstrap() }
    }
}

struct PermissionView: View {
    @EnvironmentObject private var library: PhotoLibrary
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "photo.stack")
                .font(.system(size: 46))
                .foregroundStyle(.yellow)

            Text("需要读取你的相册")
                .font(.title3.bold())

            Text("评分时只是读照片，星级保存在本机 App 里，不会改动照片本身。\n删除照片前 iOS 会再问你一次。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if library.authStatus == .denied || library.authStatus == .restricted {
                Button("去设置里开启") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.yellow)

                Text("开启后回到这里，会自动重新检测。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Button("允许访问照片") {
                    Task { await library.bootstrap() }
                }
                .buttonStyle(.borderedProminent)
                .tint(.yellow)
            }
        }
        .padding(32)
        .onChange(of: scenePhase) { phase in
            if phase == .active { Task { await library.bootstrap() } }
        }
    }
}