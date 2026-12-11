import SwiftUI
import Photos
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
                image = await ThumbnailLoader.shared.image(for: asset, size: size)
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
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await library.bootstrap() } }
        }
    }
}