import SwiftUI
import Photos
import UIKit

// MARK: - 一级 · 网格评分墙

struct RatingView: View {
    @EnvironmentObject private var library: PhotoLibrary
    @EnvironmentObject private var store: RatingStore

    @State private var detailID: String?
    @State private var smallDensity = false
    @State private var multiMode = false
    @State private var selection: Set<String> = []
    @State private var showAlbum = false
    @State private var showType = false
    @State private var showSort = false

    private var items: [PhotoItem] { library.flatItems }

    private var ratedCount: Int {
        items.filter { store.rating(for: $0.id) > 0 }.count
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                VStack(spacing: 0) {
                    topBar
                    progressLine

                    if items.isEmpty {
                        emptyState
                    } else {
                        grid
                    }

                    if multiMode {
                        multiBar
                    }
                }

                if let detailID,
                   let idx = library.indexByID[detailID],
                   items.indices.contains(idx) {
                    PhotoDetailView(initialID: detailID, onClose: {
                        self.detailID = nil
                    })
                    .transition(.opacity)
                    .zIndex(1)
                }
            }
            .navigationTitle("拣片")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showAlbum) { AlbumSheetView() }
            .sheet(isPresented: $showType) { TypeSheetView() }
            .sheet(isPresented: $showSort) { SortSheetView() }
            .onChange(of: multiMode) { on in
                if !on { selection.removeAll() }
            }
            .onChange(of: library.dataVersion) { _ in
                selection = Set(selection.filter { library.indexByID[$0] != nil })
            }
        }
    }

    // MARK: 顶栏

    private var topBar: some View {
        HStack {
            Button {
                showAlbum = true
            } label: {
                HStack(spacing: 5) {
                    Text(library.selectedAlbumTitle)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                }
                .foregroundStyle(.white)
            }

            Spacer()

            TopIconButton(systemImage: "line.3.horizontal.decrease.circle") { showType = true }
            TopIconButton(systemImage: "list.bullet") { showSort = true }
            TopIconButton(systemImage: smallDensity ? "square.grid.3x3" : "square.grid.2x2") {
                smallDensity.toggle()
            }
            TopIconButton(systemImage: multiMode ? "checkmark.circle.fill" : "checkmark.circle") {
                multiMode.toggle()
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
    }

    private var progressLine: some View {
        Text("已评 \(ratedCount) / \(items.count)")
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.white.opacity(0.6))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
    }

    // MARK: 网格

    private var grid: some View {
        ScrollView {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 3),
                                count: smallDensity ? 4 : 3),
                spacing: 3
            ) {
                ForEach(items) { item in
                    gridCell(item)
                }
            }
            .padding(3)
        }
    }

    private func gridCell(_ item: PhotoItem) -> some View {
        let selected = selection.contains(item.id)
        let stars = store.rating(for: item.id)

        return ZStack {
            ThumbImage(asset: item.asset, side: 200)

            if selected {
                Rectangle().fill(.blue.opacity(0.3))
            }
        }
        .overlay(alignment: .topLeading) {
            StarBadge(stars: stars).padding(5)
        }
        .overlay(alignment: .bottomTrailing) {
            MediaBadge(kind: item.kind).padding(5)
        }
        .overlay(alignment: .topTrailing) {
            if multiMode {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(.white)
                    .background(Circle().fill(.black.opacity(0.35)).padding(2))
                    .padding(6)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if multiMode {
                toggle(item.id)
            } else {
                detailID = item.id
            }
        }
        .onLongPressGesture {
            guard !multiMode else { return }
            store.set(1, for: item.id)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        .onTapGesture(count: 2) {
            guard !multiMode else { return }
            store.set(5, for: item.id)
        }
    }

    // MARK: 批量操作栏

    private var multiBar: some View {
        HStack(spacing: 12) {
            Text("已选 \(selection.count)")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.white)

            Spacer()

            ForEach(1...5, id: \.self) { s in
                Button {
                    batchRate(s)
                } label: {
                    Image(systemName: "star.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(.yellow)
                }
                .buttonStyle(.plain)
            }

            Button {
                batchClear()
            } label: {
                Image(systemName: "star.slash")
                    .font(.system(size: 20))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }

    // MARK: 空状态

    private var emptyState: some View {
        VStack(spacing: 12) {
            if library.loading {
                ProgressView().tint(.white)
                Text("正在读取照片…").foregroundStyle(.white.opacity(0.7))
            } else {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.largeTitle)
                Text("这个相册或类型下没有可显示的内容")
                Button("调整筛选") { showAlbum = true }
                    .buttonStyle(.bordered)
                Button("重新读取") { library.reload() }
                    .buttonStyle(.bordered)
            }
        }
        .foregroundStyle(.secondary)
    }

    // MARK: 动作

    private func toggle(_ id: String) {
        if selection.contains(id) {
            selection.remove(id)
        } else {
            selection.insert(id)
        }
    }

    private func batchRate(_ stars: Int) {
        for id in selection { store.set(stars, for: id) }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func batchClear() {
        for id in selection { store.set(0, for: id) }
    }
}

// MARK: - 二级 · 详情

struct PhotoDetailView: View {
    @EnvironmentObject private var library: PhotoLibrary
    @EnvironmentObject private var store: RatingStore

    private let onClose: () -> Void

    @State private var currentID: String?
    @State private var infoTab = 0
    @State private var infoExpanded = false
    @State private var exif: AssetEXIF?

    init(initialID: String, onClose: @escaping () -> Void) {
        _currentID = State(initialValue: initialID)
        self.onClose = onClose
    }

    private var items: [PhotoItem] { library.flatItems }

    private var index: Int {
        guard let id = currentID, let i = library.indexByID[id] else { return 0 }
        return i
    }

    private var current: PhotoItem? {
        guard items.indices.contains(index) else { return nil }
        return items[index]
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let item = current {
                VStack(spacing: 0) {
                    detailHeader
                    media(for: item)
                    strip
                    starRow(item: item)
                    infoBar(item: item)
                }
                .task(id: currentID) {
                    exif = await AssetEXIF.load(for: item.asset)
                }
            } else {
                emptyDetail
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    // MARK: 头部

    private var detailHeader: some View {
        HStack {
            Button {
                onClose()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .semibold))
                    Text("返回").font(.system(size: 15))
                }
                .foregroundStyle(.white)
            }

            Spacer()

            Text("信息与评分")
                .font(.headline)
                .foregroundStyle(.white)

            Spacer()

            Image(systemName: "chevron.left")
                .opacity(0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: 大图

    @ViewBuilder
    private func media(for item: PhotoItem) -> some View {
        ZStack {
            if item.kind.isVideo {
                VideoPreview(asset: item.asset)
            } else if case .live = item.kind {
                LivePhotoView(asset: item.asset)
            } else {
                ZoomableImage(asset: item.asset)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .gesture(swipe)
    }

    // MARK: 缩略条

    private var strip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(items) { m in
                    Button {
                        currentID = m.id
                    } label: {
                        ThumbImage(asset: m.asset, side: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(m.id == currentID ? Color.white : Color.clear,
                                            lineWidth: 2)
                            )
                            .opacity(m.id == currentID ? 1 : 0.6)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
        .frame(height: 64)
    }

    // MARK: 评分行

    private func starRow(item: PhotoItem) -> some View {
        let current = store.rating(for: item.id)

        return HStack(spacing: 4) {
            ForEach(1...5, id: \.self) { s in
                Button {
                    if current == s {
                        store.set(0, for: item.id)
                    } else {
                        store.set(s, for: item.id)
                    }
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                } label: {
                    Image(systemName: s <= current ? "star.fill" : "star")
                        .font(.system(size: 26))
                        .foregroundStyle(s <= current ? .yellow : .white.opacity(0.7))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 10)
    }

    // MARK: 信息条

    private func infoBar(item: PhotoItem) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                ForEach(0..<3, id: \.self) { t in
                    Button {
                        infoTab = t
                    } label: {
                        Text(t == 0 ? "信息" : t == 1 ? "元数据" : "位置")
                            .font(.footnote.weight(t == infoTab ? .semibold : .regular))
                            .foregroundStyle(t == infoTab ? .yellow : .white.opacity(0.6))
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                Button {
                    infoExpanded.toggle()
                } label: {
                    Image(systemName: infoExpanded ? "chevron.down" : "chevron.up")
                        .foregroundStyle(.white.opacity(0.7))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            if infoExpanded {
                infoContent(item: item)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
            }
        }
        .background(.ultraThinMaterial)
    }

    private func infoContent(item: PhotoItem) -> some View {
        let meta = AssetMeta(item.asset)

        return VStack(alignment: .leading, spacing: 6) {
            if let date = meta.date {
                row("时间", date.formatted(date: .abbreviated, time: .standard))
            }
            row("文件", meta.filename)
            row("分辨率", "\(meta.pixelW) × \(meta.pixelH)")
            if let size = exif?.fileSizeText {
                row("大小", size)
            }

            if infoTab == 2 {
                if let loc = meta.location {
                    row("坐标", String(format: "%.4f, %.4f",
                                       loc.coordinate.latitude, loc.coordinate.longitude))
                } else {
                    Text("这张照片没有位置信息")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.5))
                }
            } else {
                if let cam = exif?.camera { row("相机", cam) }
                if let lens = exif?.lens { row("镜头", lens) }
                if let f = exif?.focalLength { row("焦段", f) }
                if let sh = exif?.shutter { row("快门", sh) }
                if let ap = exif?.aperture { row("光圈", ap) }
                if let iso = exif?.iso { row("ISO", iso) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.5))
                .frame(width: 52, alignment: .leading)
            Text(value)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.9))
                .multilineTextAlignment(.leading)
            Spacer()
        }
    }

    // MARK: 动作

    private var emptyDetail: some View {
        VStack(spacing: 8) {
            Image(systemName: "photo")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("没有可查看的照片")
                .foregroundStyle(.secondary)
            Button("返回") { onClose() }
                .buttonStyle(.bordered)
        }
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 20)
            .onEnded { v in
                if v.translation.width < -60 {
                    step(1)
                } else if v.translation.width > 60 {
                    step(-1)
                }
            }
    }

    private func step(_ delta: Int) {
        let n = index + delta
        guard items.indices.contains(n) else { return }
        currentID = items[n].id
    }
}
