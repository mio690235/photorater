import Foundation
import Photos
import UIKit
import AVFoundation

// MARK: - 媒体类型

/// 用于筛选的粗分类
enum MediaCategory: String, CaseIterable, Identifiable {
    case photo, live, raw, panorama, video

    var id: String { rawValue }

    var title: String {
        switch self {
        case .photo: return "照片"
        case .live: return "LIVE"
        case .raw: return "RAW"
        case .panorama: return "全景"
        case .video: return "视频"
        }
    }
}

enum MediaKind: Equatable {
    case photo
    case live
    case panorama
    case raw
    case video(TimeInterval)

    var isVideo: Bool { if case .video = self { return true }; return false }

    var category: MediaCategory {
        switch self {
        case .photo: return .photo
        case .live: return .live
        case .raw: return .raw
        case .panorama: return .panorama
        case .video: return .video
        }
    }

    /// 右上角角标文字，普通照片不显示
    var badgeText: String? {
        switch self {
        case .photo:
            return nil
        case .live:
            return "LIVE"
        case .panorama:
            return "全景"
        case .raw:
            return "RAW"
        case .video(let d):
            let total = Int(d.rounded())
            return String(format: "视频 %d:%02d", total / 60, total % 60)
        }
    }

    static func detect(_ asset: PHAsset) -> MediaKind {
        if asset.mediaType == .video { return .video(asset.duration) }

        let sub = asset.mediaSubtypes
        if sub.contains(.photoLive) { return .live }
        if sub.contains(.photoPanorama) { return .panorama }

        if let resource = PHAssetResource.assetResources(for: asset).first,
           resource.uniformTypeIdentifier.lowercased().contains("raw") {
            return .raw
        }
        return .photo
    }
}

// MARK: - 顶部入口顺序（两页共用，本地记忆）

enum ChipOrder {
    static let keys = ["album", "interval", "sort", "type"]

    static func load() -> [String] {
        if let saved = UserDefaults.standard.array(forKey: "chipOrder") as? [String] {
            let filtered = saved.filter { keys.contains($0) }
            if Set(filtered) == Set(keys), !filtered.isEmpty { return filtered }
        }
        return keys
    }

    static func save(_ order: [String]) {
        UserDefaults.standard.set(order, forKey: "chipOrder")
    }
}

// MARK: - 数据模型

struct PhotoItem: Identifiable, Hashable {
    let asset: PHAsset
    let kind: MediaKind

    var id: String { asset.localIdentifier }
    var creationDate: Date { asset.creationDate ?? .distantPast }

    static func == (lhs: PhotoItem, rhs: PhotoItem) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

enum SortMode: String, CaseIterable, Identifiable {
    case newest, oldest, random

    var id: String { rawValue }

    var title: String {
        switch self {
        case .newest: return "最新在前"
        case .oldest: return "最早在前"
        case .random: return "随机"
        }
    }

    var subtitle: String {
        switch self {
        case .newest: return "最新在前（拍摄时间倒序）"
        case .oldest: return "最早在前（拍摄时间正序）"
        case .random: return "随机打散"
        }
    }
}

struct Album: Identifiable, Hashable {
    let id: String
    let title: String
    let count: Int
    let collection: PHAssetCollection?

    static func == (lhs: Album, rhs: Album) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

// MARK: - 星级存储（存在 App 本地，不写回照片）

final class RatingStore: ObservableObject {
    @Published private(set) var ratings: [String: Int] = [:]

    private let fileURL: URL
    private let io = DispatchQueue(label: "photoRater.ratingStore")

    init() {
        let dir = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("ratings.json")

        if let data = try? Data(contentsOf: fileURL),
           let dict = try? JSONDecoder().decode([String: Int].self, from: data) {
            ratings = dict
        }
    }

    func rating(for id: String) -> Int { ratings[id] ?? 0 }

    func set(_ stars: Int, for id: String) {
        if stars <= 0 {
            ratings.removeValue(forKey: id)
        } else {
            ratings[id] = stars
        }
        persist()
    }

    func remove(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        for id in ids { ratings.removeValue(forKey: id) }
        persist()
    }

    func count(of stars: Int) -> Int {
        ratings.values.filter { $0 == stars }.count
    }

    private func persist() {
        let snapshot = ratings
        let url = fileURL
        io.async {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }
}

// MARK: - 相册

@MainActor
final class PhotoLibrary: ObservableObject {
    @Published var authStatus: PHAuthorizationStatus =
        PHPhotoLibrary.authorizationStatus(for: .readWrite)

    /// 当前浏览顺序（受相册与排序影响）
    @Published private(set) var flatItems: [PhotoItem] = []
    @Published private(set) var indexByID: [String: Int] = [:]
    @Published private(set) var membersByID: [String: [PhotoItem]] = [:]
    @Published private(set) var dataVersion: Int = 0
    @Published private(set) var loading = false
    @Published var errorMessage: String?

    @Published private(set) var albums: [Album] = [Album(id: "all", title: "全部照片",
                                                         count: 0, collection: nil)]
    @Published var selectedAlbumID: String = UserDefaults.standard
        .string(forKey: "selectedAlbumID") ?? "all"
    @Published var sortMode: SortMode = SortMode(
        rawValue: UserDefaults.standard.string(forKey: "sortMode") ?? "newest") ?? .newest

    /// 只显示这些文件类型；为空时视为全选
    @Published private(set) var enabledCategories: Set<MediaCategory> = {
        if let saved = UserDefaults.standard.array(forKey: "enabledCategories") as? [String] {
            let set = Set(saved.compactMap { MediaCategory(rawValue: $0) })
            return set.isEmpty ? Set(MediaCategory.allCases) : set
        }
        return Set(MediaCategory.allCases)
    }()

    /// 拍摄时间差在这个秒数内视为「相似」，0 表示不分组
    @Published private(set) var clusterSeconds: Double =
        (UserDefaults.standard.object(forKey: "clusterSeconds") as? Double) ?? 5

    /// 时间倒序的原始序列，聚类与排序都基于它
    private var timeOrdered: [PhotoItem] = []

    private var hasAccess: Bool {
        authStatus == .authorized || authStatus == .limited
    }

    private var selectedCollection: PHAssetCollection? {
        albums.first { $0.id == selectedAlbumID }?.collection
    }

    var selectedAlbumTitle: String {
        albums.first { $0.id == selectedAlbumID }?.title ?? "全部照片"
    }

    // MARK: 权限

    func bootstrap() async {
        if authStatus == .notDetermined {
            authStatus = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        } else {
            authStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        }
        if hasAccess {
            loadAlbums()
            reload()
        }
    }

    // MARK: 相册列表

    func loadAlbums() {
        guard hasAccess else { return }

        let allCount = PHAsset.fetchAssets(with: nil).count
        var list: [Album] = [Album(id: "all", title: "全部照片",
                                   count: allCount, collection: nil)]

        func append(_ c: PHAssetCollection) {
            let cnt = PHAsset.fetchAssets(in: c, options: nil).count
            guard cnt > 0 else { return }
            list.append(Album(id: c.localIdentifier,
                              title: c.localizedTitle ?? "未命名相册",
                              count: cnt,
                              collection: c))
        }

        let smartTypes: [PHAssetCollectionSubtype] = [
            .smartAlbumUserLibrary, .smartAlbumFavorites, .smartAlbumScreenshots
        ]
        for t in smartTypes {
            let r = PHAssetCollection.fetchAssetCollections(with: .smartAlbum,
                                                            subtype: t, options: nil)
            if let c = r.firstObject { append(c) }
        }

        let userAlbums = PHAssetCollection.fetchAssetCollections(with: .album,
                                                                 subtype: .albumRegular,
                                                                 options: nil)
        userAlbums.enumerateObjects { c, _, _ in append(c) }

        albums = list
        if !list.contains(where: { $0.id == selectedAlbumID }) {
            selectedAlbumID = "all"
        }
    }

    func select(album id: String) {
        guard id != selectedAlbumID else { return }
        selectedAlbumID = id
        UserDefaults.standard.set(id, forKey: "selectedAlbumID")
        reload()
    }

    // MARK: 读取

    func reload() {
        guard hasAccess else { return }
        loading = true

        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]

        let result: PHFetchResult<PHAsset>
        if let c = selectedCollection {
            result = PHAsset.fetchAssets(in: c, options: options)
        } else {
            result = PHAsset.fetchAssets(with: options)
        }

        Task { @MainActor in
            let items = await Self.classify(result: result)
            self.timeOrdered = items
            self.buildClusterMap()
            self.applySort()
            self.loading = false
            self.dataVersion += 1
        }
    }

    /// 分类放到后台线程，避免卡主线程
    private static func classify(result: PHFetchResult<PHAsset>) async -> [PhotoItem] {
        await Task.detached {
            var items: [PhotoItem] = []
            items.reserveCapacity(result.count)
            result.enumerateObjects { asset, _, _ in
                items.append(PhotoItem(asset: asset, kind: MediaKind.detect(asset)))
            }
            return items
        }.value
    }

    // MARK: 相似分组（始终按拍摄时间，与展示顺序无关）

    private func buildClusterMap() {
        guard clusterSeconds > 0 else {
            membersByID = [:]
            return
        }
        var map: [String: [PhotoItem]] = [:]
        var current: [PhotoItem] = []

        func flush() {
            if current.count > 1 {
                for it in current { map[it.id] = current }
            }
            current = []
        }

        for item in timeOrdered {
            if let last = current.last,
               abs(last.creationDate.timeIntervalSince(item.creationDate)) <= clusterSeconds {
                current.append(item)
            } else {
                flush()
                current = [item]
            }
        }
        flush()
        membersByID = map
    }

    // MARK: 排序

    func setSort(_ mode: SortMode) {
        sortMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: "sortMode")
        applySort()
        dataVersion = dataVersion + 1
    }

    func reshuffle() {
        guard sortMode == .random else { return }
        applySort()
        dataVersion = dataVersion + 1
    }

    /// 按当前勾选的类型在内存里过滤，不重新读取相册
    private var filteredItems: [PhotoItem] {
        timeOrdered.filter { enabledCategories.contains($0.kind.category) }
    }

    private func applySort() {
        let base = filteredItems
        switch sortMode {
        case .newest: flatItems = base
        case .oldest: flatItems = Array(base.reversed())
        case .random: flatItems = base.shuffled()
        }
        var map: [String: Int] = [:]
        map.reserveCapacity(flatItems.count)
        for (i, item) in flatItems.enumerated() { map[item.id] = i }
        indexByID = map
    }

    // MARK: 设置

    func setClusterSeconds(_ seconds: Double) {
        clusterSeconds = max(0, seconds)
        UserDefaults.standard.set(clusterSeconds, forKey: "clusterSeconds")
        buildClusterMap()
        dataVersion = dataVersion + 1
    }

    // MARK: 文件类型筛选

    func isEnabled(_ category: MediaCategory) -> Bool {
        enabledCategories.contains(category)
    }

    func toggleCategory(_ category: MediaCategory) {
        if enabledCategories.contains(category) {
            guard enabledCategories.count > 1 else { return }
            enabledCategories.remove(category)
        } else {
            enabledCategories.insert(category)
        }
        persistCategories()
        applySort()
        dataVersion += 1
    }

    func setCategories(_ categories: Set<MediaCategory>) {
        guard !categories.isEmpty else { return }
        enabledCategories = categories
        persistCategories()
        applySort()
        dataVersion += 1
    }

    private func persistCategories() {
        UserDefaults.standard.set(Array(enabledCategories.map { $0.rawValue }),
                                  forKey: "enabledCategories")
    }

    // MARK: 删除

    /// 返回真正被删掉的 id（用户在中途取消系统确认时，返回空）
    @discardableResult
    func delete(ids: [String]) async -> [String] {
        guard !ids.isEmpty else { return [] }

        let fetch = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var assets: [PHAsset] = []
        fetch.enumerateObjects { asset, _, _ in assets.append(asset) }
        guard !assets.isEmpty else { return [] }

        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(assets as NSArray)
            }
        } catch {
            errorMessage = "删除没有完成：\(error.localizedDescription)"
            return []
        }

        let stillIds = existingIDs(ids)
        return ids.filter { !stillIds.contains($0) }
    }

    private func existingIDs(_ ids: [String]) -> Set<String> {
        let fetch = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var out = Set<String>()
        fetch.enumerateObjects { asset, _, _ in out.insert(asset.localIdentifier) }
        return out
    }
}

// MARK: - 缩略图加载

final class ThumbnailLoader {
    static let shared = ThumbnailLoader()

    private let manager = PHCachingImageManager()
    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 400
    }

    func image(for asset: PHAsset, size: CGSize, highQuality: Bool = false) async -> UIImage? {
        let q = highQuality ? "hq" : "fq"
        let key = "\(asset.localIdentifier)#\(q)#\(Int(size.width))x\(Int(size.height))" as NSString
        if let hit = cache.object(forKey: key) { return hit }

        return await withCheckedContinuation { (continuation: CheckedContinuation<UIImage?, Never>) in
            let options = PHImageRequestOptions()
            if highQuality {
                options.deliveryMode = .highQualityFormat
                options.resizeMode = .exact
            } else {
                options.deliveryMode = .opportunistic
                options.resizeMode = .fast
            }
            options.isNetworkAccessAllowed = true

            var finished = false

            manager.requestImage(for: asset,
                                 targetSize: size,
                                 contentMode: .aspectFill,
                                 options: options) { image, info in
                guard !finished else { return }

                let cancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
                let failed = info?[PHImageErrorKey] != nil
                let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false

                if cancelled || failed {
                    finished = true
                    continuation.resume(returning: nil)
                    return
                }
                // 高清模式下先到的是降级缩略图，跳过，等最终清晰版本
                if highQuality && degraded { return }

                if let image {
                    finished = true
                    self.cache.setObject(image, forKey: key)
                    continuation.resume(returning: image)
                }
                // iCloud 上的照片会先回调一次 nil，等下载完成再回调，这里不结束
            }
        }
    }
}

// MARK: - 视频取播放资源

enum AssetPreview {
    static func loadPlayerItem(for asset: PHAsset) async -> AVPlayerItem? {
        guard asset.mediaType == .video else { return nil }

        return await withCheckedContinuation { (c: CheckedContinuation<AVPlayerItem?, Never>) in
            let options = PHVideoRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .automatic

            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { avAsset, _, _ in
                if let avAsset {
                    c.resume(returning: AVPlayerItem(asset: avAsset))
                } else {
                    c.resume(returning: nil)
                }
            }
        }
    }
}