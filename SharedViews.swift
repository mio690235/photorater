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
    var fit: Bool = false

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
                let screen = UIScreen.main.bounds.size
                let size = target ?? CGSize(width: screen.width * 2,
                                            height: screen.height * 2)
                image = await ThumbnailLoader.shared.image(for: asset,
                                                           size: size,
                                                           highQuality: true,
                                                           fit: fit)
            }
        }
    }
}

struct ThumbImage: View {
    let asset: PHAsset
    /// 传 0 表示填满父级宽度并自动正方形；传正数则固定边长（用于缩略条）
    var side: CGFloat = 0

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color.gray.opacity(0.18)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .clipped()
            }
        }
        .task(id: asset.localIdentifier) {
            let base = side > 0 ? side : 200
            let target = CGSize(width: base * 3, height: base * 3)
            image = await ThumbnailLoader.shared.image(for: asset,
                                                       size: target,
                                                       highQuality: true)
        }
        .frame(width: side == 0 ? nil : side,
               height: side == 0 ? nil : side)
        .aspectRatio(1, contentMode: .fit)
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
                cont.resume(returning: parse(data: data))
            }
        }
    }

    private static func parse(data: Data) -> AssetEXIF? {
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

        let bytes = Int64(data.count)
        let sizeText: String? = {
            if bytes >= 1024 * 1024 {
                return String(format: "%.1fMB", Double(bytes) / 1024 / 1024)
            }
            return String(format: "%.0fKB", Double(bytes) / 1024)
        }()

        return AssetEXIF(camera: camera.isEmpty ? nil : camera,
                         lens: lens,
                         focalLength: focalText,
                         shutter: shutterText,
                         aperture: apertureText,
                         iso: isoText,
                         fileSizeText: sizeText)
    }
}

// MARK: - 可缩放大图（按捏合点缩放、拖动、双击复位）

struct ZoomableImage: UIViewRepresentable {
    let asset: PHAsset

    func makeUIView(context: Context) -> ZoomableScrollView {
        ZoomableScrollView()
    }

    func updateUIView(_ uiView: ZoomableScrollView, context: Context) {
        uiView.load(asset: asset)
    }
}

final class ZoomableScrollView: UIScrollView, UIScrollViewDelegate {
    let imageView = UIImageView()
    private var currentAsset: String?

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        minimumZoomScale = 1
        maximumZoomScale = 4
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        clipsToBounds = true
        backgroundColor = .black

        imageView.contentMode = .scaleAspectFit
        addSubview(imageView)

        let doubleTap = UITapGestureRecognizer(
            target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) 未实现") }

    func load(asset: PHAsset) {
        guard currentAsset != asset.localIdentifier else { return }
        currentAsset = asset.localIdentifier
        imageView.image = nil
        zoomScale = 1
        updatePanEnabled()

        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .exact
        options.isNetworkAccessAllowed = true

        let screen = UIScreen.main.bounds.size
        let target = CGSize(width: screen.width * 2, height: screen.height * 2)

        PHImageManager.default().requestImage(
            for: asset, targetSize: target, contentMode: .aspectFit,
            options: options) { [weak self] img, _ in
                guard let self, let img,
                      self.currentAsset == asset.localIdentifier else { return }
                self.imageView.image = img
                self.layoutImage()
            }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutImage()
    }

    private func layoutImage() {
        guard let img = imageView.image else { return }
        let bounds = self.bounds
        let iw = img.size.width, ih = img.size.height
        guard iw > 0, ih > 0 else { return }
        let fit = min(bounds.width / iw, bounds.height / ih)
        let w = iw * fit, h = ih * fit
        imageView.frame = CGRect(x: (bounds.width - w) / 2,
                                 y: (bounds.height - h) / 2,
                                 width: w, height: h)
        contentSize = CGSize(width: w, height: h)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        updatePanEnabled()
        let bounds = scrollView.bounds
        let frame = imageView.frame
        let x = max(0, (bounds.width - frame.width) / 2)
        let y = max(0, (bounds.height - frame.height) / 2)
        imageView.frame = CGRect(x: x, y: y, width: frame.width, height: frame.height)
    }

    private func updatePanEnabled() {
        // 未放大时关掉内部拖动，把手势让给左右翻页
        panGestureRecognizer.isEnabled = zoomScale > 1
    }

    @objc private func handleDoubleTap(_ g: UITapGestureRecognizer) {
        if zoomScale > 1 {
            setZoomScale(1, animated: true)
        } else {
            let point = g.location(in: self)
            let scale: CGFloat = 2.5
            let zoomRect = CGRect(
                x: point.x - bounds.width / (2 * scale),
                y: point.y - bounds.height / (2 * scale),
                width: bounds.width / scale,
                height: bounds.height / scale)
            zoom(to: zoomRect, animated: true)
        }
    }
}

// MARK: - 顶部图标（按参考图手绘）

enum ToolbarIcon {
    case filter, list, grid, check
}

struct ToolbarIconView: View {
    let kind: ToolbarIcon
    private let s: CGFloat = 20

    var body: some View {
        ZStack {
            switch kind {
            case .filter: filter
            case .list: list
            case .grid: grid
            case .check: check
            }
        }
        .frame(width: s, height: s)
        .foregroundStyle(.white)
    }

    // 圆内三条递减横线
    private var filter: some View {
        ZStack {
            Circle().stroke(lineWidth: 1.6)
            VStack(spacing: 3.5) {
                Capsule().frame(width: s * 0.56, height: 1.8)
                Capsule().frame(width: s * 0.42, height: 1.8)
                Capsule().frame(width: s * 0.30, height: 1.8)
            }
        }
    }

    // 左列三点 + 右列三条横线
    private var list: some View {
        HStack(spacing: 5) {
            VStack(spacing: 5.5) {
                Circle().frame(width: 2.6, height: 2.6)
                Circle().frame(width: 2.6, height: 2.6)
                Circle().frame(width: 2.6, height: 2.6)
            }
            VStack(spacing: 5.5) {
                Capsule().frame(width: s * 0.5, height: 1.8)
                Capsule().frame(width: s * 0.5, height: 1.8)
                Capsule().frame(width: s * 0.5, height: 1.8)
            }
        }
    }

    // 2×2 方格
    private var grid: some View {
        let cell = RoundedRectangle(cornerRadius: 2.5).stroke(lineWidth: 1.6)
        return VStack(spacing: 3.5) {
            HStack(spacing: 3.5) { cell; cell }
            HStack(spacing: 3.5) { cell; cell }
        }
    }

    // 圆圈内对勾
    private var check: some View {
        ZStack {
            Circle().stroke(lineWidth: 1.6)
            Image(systemName: "checkmark")
                .font(.system(size: s * 0.52, weight: .semibold))
        }
    }
}

struct TopIconButton: View {
    let icon: ToolbarIcon
    let action: () -> Void

    var body: some View {
        Button { action() } label: {
            ToolbarIconView(kind: icon)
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