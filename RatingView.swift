import SwiftUI
import Photos
import UIKit

struct RatingView: View {
    @EnvironmentObject private var library: PhotoLibrary
    @EnvironmentObject private var store: RatingStore

    @State private var currentID: String?
    @State private var dragOffset: CGFloat = 0
    @State private var showAlbumSheet = false
    @State private var showIntervalSheet = false
    @State private var showSortSheet = false
    @State private var showTypeSheet = false

    @State private var chipOrder: [String] = ChipOrder.load()

    private var items: [PhotoItem] { library.flatItems }

    /// 当前位置（按 id 反查，排序变化后不失联）
    private var index: Int {
        guard let id = currentID, let i = library.indexByID[id] else { return 0 }
        return i
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if items.isEmpty {
                emptyState
            } else {
                let safeIndex = min(max(index, 0), items.count - 1)
                let item = items[safeIndex]

                media(for: item)
                    .offset(x: dragOffset * 0.35)
                    .gesture(swipe)
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    header(item: item, position: safeIndex + 1)
                    Spacer()
                    bottomPanel(item: item)
                }
            }
        }
        .sheet(isPresented: $showAlbumSheet) { AlbumSheetView() }
        .sheet(isPresented: $showIntervalSheet) { IntervalSheetView() }
        .sheet(isPresented: $showSortSheet) { SortSheetView() }
        .sheet(isPresented: $showTypeSheet) { TypeSheetView() }
        .onAppear {
            if currentID == nil { currentID = items.first?.id }
        }
        .onChange(of: library.dataVersion) { _ in
            if let id = currentID, library.indexByID[id] != nil { return }
            currentID = items.first?.id
        }
    }

    // MARK: 媒体

    @ViewBuilder
    private func media(for item: PhotoItem) -> some View {
        if item.kind.isVideo {
            VideoPreview(asset: item.asset)
                .id(item.id)
        } else if case .live = item.kind {
            LivePhotoView(asset: item.asset)
                .id(item.id)
        } else {
            AssetImage(asset: item.asset)
                .id(item.id)
        }
    }

    // MARK: 顶栏

    private func header(item: PhotoItem, position: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(position) / \(items.count)")
                        .font(.headline.monospacedDigit())

                    if let date = item.asset.creationDate {
                        Text(date, format: .dateTime.year().month().day().hour().minute())
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.65))
                    }
                }
                .foregroundStyle(.white)

                Spacer()

                MediaBadge(kind: item.kind)
            }

            chipRow
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    // MARK: 顶部入口（可长按拖拽排序，两页共用）

    private var chipItemsByID: [String: FilterChipItem] {
        let intervalText = library.clusterSeconds > 0
            ? "\(Int(library.clusterSeconds)) 秒" : "不分组"
        let typeText = library.enabledCategories.count == MediaCategory.allCases.count
            ? "全部" : "\(library.enabledCategories.count) 类"

        return [
            "album": FilterChipItem(id: "album", label: "相册", value: library.selectedAlbumTitle) {
                showAlbumSheet = true
            },
            "interval": FilterChipItem(id: "interval", label: "间隔", value: intervalText) {
                showIntervalSheet = true
            },
            "sort": FilterChipItem(id: "sort", label: "排序", value: library.sortMode.title) {
                showSortSheet = true
            },
            "type": FilterChipItem(id: "type", label: "类型", value: typeText) {
                showTypeSheet = true
            }
        ]
    }

    private var chipRow: some View {
        ChipOrderRow(order: $chipOrder, itemsByID: chipItemsByID) {
            ChipOrder.save(chipOrder)
        }
    }

    // MARK: 底栏

    private func bottomPanel(item: PhotoItem) -> some View {
        let members = library.membersByID[item.id] ?? []

        return VStack(spacing: 10) {
            if members.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(members) { member in
                            Button {
                                currentID = member.id
                            } label: {
                                ThumbImage(asset: member.asset, side: 52)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(member.id == item.id ? Color.white : Color.clear,
                                                    lineWidth: 2)
                                    )
                                    .opacity(member.id == item.id ? 1 : 0.6)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                Text("这一组 \(members.count) 张相似照片，点小图可以对换着看")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.55))
            }

            starRow(item: item)
            navRow
        }
        .padding(.top, 12)
        .padding(.bottom, 6)
        .background(.ultraThinMaterial)
    }

    private func starRow(item: PhotoItem) -> some View {
        let current = store.rating(for: item.id)

        return HStack(spacing: 2) {
            ForEach(1...5, id: \.self) { stars in
                Button {
                    rate(stars, item: item)
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: stars <= current ? "star.fill" : "star")
                            .font(.system(size: 23, weight: .medium))
                        Text("\(stars)")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .foregroundStyle(stars <= current ? Color.yellow : Color.white.opacity(0.72))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
    }

    private var navRow: some View {
        HStack(spacing: 26) {
            Button {
                step(-1)
            } label: {
                Label("上一张", systemImage: "chevron.left")
            }
            .disabled(index == 0)

            Button {
                step(1)
            } label: {
                Label("下一张", systemImage: "chevron.right")
            }
            .disabled(index >= items.count - 1)
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(.white.opacity(0.85))
        .padding(.bottom, 4)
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
                Button("调整筛选") { showAlbumSheet = true }
                    .buttonStyle(.bordered)
                Button("重新读取") { library.reload() }
                    .buttonStyle(.bordered)
            }
        }
        .foregroundStyle(.secondary)
    }

    // MARK: 手势与动作

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 20)
            .onChanged { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                dragOffset = value.translation.width
            }
            .onEnded { value in
                if value.translation.width < -60 {
                    step(1)
                } else if value.translation.width > 60 {
                    step(-1)
                }
                withAnimation(.easeOut(duration: 0.2)) { dragOffset = 0 }
            }
    }

    private func rate(_ stars: Int, item: PhotoItem) {
        store.set(stars, for: item.id)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        step(1)
    }

    private func step(_ delta: Int) {
        let next = index + delta
        guard items.indices.contains(next) else { return }
        withAnimation(.easeOut(duration: 0.18)) {
            currentID = items[next].id
        }
    }
}