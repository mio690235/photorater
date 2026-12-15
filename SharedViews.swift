import SwiftUI
import Photos
import PhotosUI
import UIKit
import AVKit
import CoreLocation
import ImageIO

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
            .task(id: asset.localIdentifier) {
                let target = CGSize(width: max(geo.size.width, side) * 3,
                                     height: max(geo.size.height, side) * 3)
                image = await ThumbnailLoader.shared.image(for: asset,
                                                           size: target,
                                                           highQuality: true)
            }
        }
        .frame(width: side, height: side)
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

// MARK: - 网格星级角标

struct StarBadge: View {
    let stars: Int

    var body: some View {
        if stars > 0 {
            HStack(spacing: 1) {
                Image(systemName: "star.fill")
                    .font(.system(size: 9, weight: .bold))
                Text("\(stars)")
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(.yellow)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(.black.opacity(0.5), in: Capsule())
        } else {
            Text("未评")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(.black.opacity(0.5), in: Capsule())
        }
    }
}

// MARK: - 详情元数据

struct AssetMeta {
    let filename: String
    let pixelW: Int
    let pixelH: Int
    let date: Date?
    let location: CLLocation?

    init(_ asset: PHAsset) {
        let res = PHAssetResource.assetResources(for: asset).first
        filename = res?.originalFilename ?? asset.localIdentifier
        pixelW = asset.pixelWidth
        pixelH = asset.pixelHeight
        date = asset.creationDate
        location = asset.location
    }
}

// MARK: - EXIF 读取

struct AssetEXIF {
    let camera: String?
    let lens: String?
    let focalLength: String?
    let shutter: String?
    let aperture: String?
    let iso: String?
    let fileSizeText: String?

    static func load(for asset: PHAsset) async -> AssetEXIF? {
        guard asset.mediaType == .image else { return nil }
        return await withCheckedContinuation { (cont: CheckedContinuation<AssetEXIF?, Never>) in
            let options = PHImageRequestOptions()
            options.deliveryMode = .opportunistic
            options.isNetworkAccessAllowed = true

            PHImageManager.default().requestImageData(for: asset, options: options) { data, _, _, _ in
                guard let data else {
                    cont.resume(returning: nil)
                    return
                }
                cont.resume(returning: parse(data: data, asset: asset))
            }
        }
    }

    private static func parse(data: Data, asset: PHAsset) -> AssetEXIF? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
        else { return nil }

        let exif = props[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]
        let tiff = props[kCGImagePropertyTIFFDictionary as String] as? [String: Any] ?? [:]

        func num(_ key: CFString, _ dict: [String: Any]) -> NSNumber? {
            dict[key as String] as? NSNumber
        }

        let make = tiff[kCGImagePropertyTIFFMake as String] as? String
        let model = tiff[kCGImagePropertyTIFFModel as String] as? String
        let camera = [make, model].compactMap { $0 }.joined(separator: " ")

        let focal = num(kCGImagePropertyExifFocalLength, exif)
        let focalText = focal.map { String(format: "%.0fmm", $0.doubleValue) }

        let shutterNum = num(kCGImagePropertyExifExposureTime, exif)
        let shutterText: String? = shutterNum.map { v in
            let s = v.doubleValue
            if s >= 1 { return String(format: "%.1fs", s) }
            let denom = Int(round(1.0 / s))
            return "1/\(denom)"
        }

        let fnum = num(kCGImagePropertyExifFNumber, exif)
        let apertureText = fnum.map { String(format: "f/%.1f", $0.doubleValue) }

        let iso = num(kCGImagePropertyExifISOSpeedRatings, exif)
        let isoText = iso.map { "ISO \($0.intValue)" }

        let lens = exif[kCGImagePropertyExifLensModel as String] as? String

        let res = PHAssetResource.assetResources(for: asset).first
        let sizeText = res?.fileSize.flatMap { byte in
            if byte >= 1024 * 1024 { return String(format: "%.1fMB", Double(byte) / 1024 / 1024) }
            return String(format: "%.0fKB", Double(byte) / 1024)
        }

        return AssetEXIF(camera: camera.isEmpty ? nil : camera,
                         lens: lens,
                         focalLength: focalText,
                         shutter: shutterText,
                         aperture: apertureText,
                         iso: isoText,
                         fileSizeText: sizeText)
    }
}

// MARK: - 可缩放大图（捏合缩放、双击复位）

struct ZoomableImage: View {
    let asset: PHAsset

    @State private var scale: CGFloat = 1
    @State private var offset: CGSize = .zero

    var body: some View {
        AssetImage(asset: asset)
            .scaleEffect(scale)
            .offset(offset)
            .gesture(MagnificationGesture()
                .onChanged { value in
                    scale = min(3, max(1, value))
                })
            .simultaneousGesture(
                DragGesture()
                    .onChanged { value in
                        guard scale > 1 else { return }
                        offset = value.translation
                    }
            )
            .onTapGesture(count: 2) { reset() }
    }

    private func reset() {
        withAnimation(.easeOut(duration: 0.2)) {
            scale = 1
            offset = .zero
        }
    }
}

// MARK: - 顶部图标按钮

struct TopIconButton: View {
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button { action() } label: {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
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

// MARK: - 根视图

struct RootView: View {
    @EnvironmentObject private var library: PhotoLibrary
    @EnvironmentObject private var store: RatingStore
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
                        .tabItem { Label("分段显示", systemImage: "trash") }
                        .tag(1)
                }
                .tint(.yellow)
                .onAppear { library.ratingSource = store.ratings }
                .onChange(of: store.ratings) { _ in
                    library.ratingSource = store.ratings
                }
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