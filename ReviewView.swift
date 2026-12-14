import SwiftUI
import Photos

/// 网格坐标系名称
let gridSpace = "reviewGrid"

/// 收集每个格子在网格坐标系里的位置，供拖选命中判断使用
struct CellFrameKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

struct ReviewView: View {
    @EnvironmentObject private var library: PhotoLibrary
    @EnvironmentObject private var store: RatingStore

    /// 0 = 未评级，1...5 = 对应星级
    @State private var filter: Int = 1
    @State private var selection: Set<String> = []
    @State private var confirming = false
    @State private var working = false
    @State private var showAlbumSheet = false
    @State private var showTypeSheet = false
    @State private var cellFrames: [String: CGRect] = [:]
    @State private var isSelecting = false
    @State private var selectMode = true
    @State private var touchedIDs: Set<String> = []
    @State private var showIntervalSheet = false
    @State private var showSortSheet = false

    @State private var chipOrder: [String] = ChipOrder.load()

    private var candidates: [PhotoItem] {
        library.flatItems.filter { store.rating(for: $0.id) == filter }
    }

    private var allSelected: Bool {
        !candidates.isEmpty && selection.count == candidates.count
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                filterBar

                if candidates.isEmpty {
                    Spacer()
                    VStack(spacing: 8) {
                        Image(systemName: "tray")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text(filter == 0 ? "这个相册都评过了" : "这个星级下暂时没有照片")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Button("调整筛选") { showAlbumSheet = true }
                            .font(.footnote)
                    }
                    Spacer()
                } else {
                    grid
                }

                actionBar
            }
            .navigationTitle("按星级清理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(allSelected ? "取消全选" : "全选") { toggleAll() }
                        .disabled(candidates.isEmpty)
                }
            }
            .sheet(isPresented: $showAlbumSheet) { AlbumSheetView() }
            .sheet(isPresented: $showIntervalSheet) { IntervalSheetView() }
            .sheet(isPresented: $showSortSheet) { SortSheetView() }
            .sheet(isPresented: $showTypeSheet) { TypeSheetView() }
            .alert("删除 \(selection.count) 个文件？", isPresented: $confirming) {
                Button("删除", role: .destructive) {
                    Task { await performDelete() }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("照片或视频会先进入系统「最近删除」，30 天内还能在相册里恢复。接下来 iOS 还会再弹一次确认。")
            }
            .alert("出错了", isPresented: Binding(
                get: { library.errorMessage != nil },
                set: { if !$0 { library.errorMessage = nil } }
            )) {
                Button("知道了", role: .cancel) { library.errorMessage = nil }
            } message: {
                Text(library.errorMessage ?? "")
            }
            .onChange(of: filter) { _ in selection.removeAll() }
            .onChange(of: library.dataVersion) { _ in
                selection = Set(selection.filter { id in
                    library.indexByID[id] != nil && store.rating(for: id) == filter
                })
            }
        }
    }

    // MARK: 星级筛选

    private var filterBar: some View {
        VStack(spacing: 6) {
            Picker("星级", selection: $filter) {
                Text("未评").tag(0)
                ForEach(1...5, id: \.self) { stars in
                    Text(String(repeating: "★", count: stars)).tag(stars)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 12)

            chipRow
                .padding(.top, 2)

            Text("本组 \(candidates.count) 个 · 点选单张，或按住拖过一片连续多选")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 8)
    }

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

    // MARK: 网格

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 3),
                      spacing: 3) {
                ForEach(candidates) { item in
                    cell(item)
                        .contentShape(Rectangle())
                        .onTapGesture { toggle(item.id) }
                        .background(
                            GeometryReader { geo in
                                Color.clear.preference(
                                    key: CellFrameKey.self,
                                    value: [item.id: geo.frame(in: .named(gridSpace))]
                                )
                            }
                        )
                }
            }
            .padding(3)
            .coordinateSpace(name: gridSpace)
            .simultaneousGesture(selectionGesture)
            .onPreferenceChange(CellFrameKey.self) { frames in
                cellFrames = frames
            }
        }
        .onChange(of: filter) { _ in cellFrames.removeAll() }
        .onChange(of: library.dataVersion) { _ in cellFrames.removeAll() }
    }

    // MARK: 拖选

    /// 先按一下（0.2 秒）进入选择状态，再滑动；直接滑动仍然是滚动列表
    private var selectionGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.2)
            .sequenced(before: DragGesture(minimumDistance: 0,
                                           coordinateSpace: .named(gridSpace)))
            .onChanged { value in
                switch value {
                case .second(true, let drag):
                    guard let drag else { return }
                    if !isSelecting {
                        beginSelection(at: drag.startLocation)
                    }
                    applySelection(at: drag.location)
                default:
                    break
                }
            }
            .onEnded { _ in
                isSelecting = false
                touchedIDs.removeAll()
            }
    }

    private func beginSelection(at point: CGPoint) {
        guard let hit = cellFrames.first(where: { $0.value.contains(point) })?.key else { return }
        selectMode = !selection.contains(hit)
        isSelecting = true
        touchedIDs = []
        applySelection(at: point)
    }

    private func applySelection(at point: CGPoint) {
        guard isSelecting else { return }
        for (id, rect) in cellFrames where rect.contains(point) {
            guard !touchedIDs.contains(id) else { continue }
            touchedIDs.insert(id)
            if selectMode {
                selection.insert(id)
            } else {
                selection.remove(id)
            }
        }
    }

    private func cell(_ item: PhotoItem) -> some View {
        let isOn = selection.contains(item.id)

        return Color.gray.opacity(0.15)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                ThumbImage(asset: item.asset, side: 200)
            }
            .overlay {
                if isOn {
                    Rectangle().fill(.blue.opacity(0.3))
                }
            }
            .overlay {
                if item.kind.isVideo {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(.white.opacity(0.9))
                }
            }
            .overlay(alignment: .topTrailing) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20))
                    .foregroundStyle(.white)
                    .background(
                        Circle().fill(isOn ? Color.blue : Color.black.opacity(0.28))
                            .padding(1)
                    )
                    .padding(5)
            }
            .overlay(alignment: .bottomLeading) {
                if filter == 0 {
                    Text("未评")
                        .font(.system(size: 9, weight: .semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(.black.opacity(0.5), in: Capsule())
                        .foregroundStyle(.white)
                        .padding(5)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                MediaBadge(kind: item.kind)
                    .padding(5)
            }
            .clipped()
    }

    // MARK: 底栏

    private var actionBar: some View {
        HStack(spacing: 16) {
            Text("已选 \(selection.count) 个")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)

            Spacer()

            Button(role: .destructive) {
                confirming = true
            } label: {
                if working {
                    ProgressView()
                } else {
                    Label("删除所选", systemImage: "trash")
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .disabled(selection.isEmpty || working)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial)
    }

    // MARK: 动作

    private func toggle(_ id: String) {
        if selection.contains(id) {
            selection.remove(id)
        } else {
            selection.insert(id)
        }
    }

    private func toggleAll() {
        if allSelected {
            selection.removeAll()
        } else {
            selection = Set(candidates.map(\.id))
        }
    }

    private func performDelete() async {
        working = true
        let ids = Array(selection)
        let removed = await library.delete(ids: ids)
        store.remove(removed)
        selection.removeAll()
        library.reload()
        working = false
    }
}