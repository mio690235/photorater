import SwiftUI
import Photos
import UIKit

// MARK: - 分段显示页（按星级分组，批量删除）

struct ReviewView: View {
    @EnvironmentObject private var library: PhotoLibrary
    @EnvironmentObject private var store: RatingStore

    @State private var selection: Set<String> = []
    @State private var confirming = false
    @State private var working = false
    @State private var smallDensity = false
    @State private var showAlbum = false
    @State private var showType = false
    @State private var showSort = false
    @State private var collapsed: Set<Int> = []

    private var items: [PhotoItem] { library.flatItems }

    private let groups: [Int] = [0, 1, 2, 3, 4, 5]

    private func items(for group: Int) -> [PhotoItem] {
        items.filter { store.rating(for: $0.id) == group }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                VStack(spacing: 0) {
                    topBar
                    progressLine
                    grid
                    actionBar
                }
            }
            .navigationTitle("分段显示")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showAlbum) { AlbumSheetView() }
            .sheet(isPresented: $showType) { TypeSheetView() }
            .sheet(isPresented: $showSort) { SortSheetView() }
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
            .onChange(of: library.dataVersion) { _ in
                selection = Set(selection.filter { id in
                    library.indexByID[id] != nil
                })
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
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
    }

    private var progressLine: some View {
        let rated = items.filter { store.rating(for: $0.id) > 0 }.count
        return Text("已评 \(rated) / \(items.count)")
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.white.opacity(0.6))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
    }

    // MARK: 分组网格

    private var grid: some View {
        ScrollView {
            VStack(spacing: 18) {
                ForEach(groups, id: \.self) { group in
                    section(for: group)
                }
            }
            .padding(3)
        }
    }

    private func section(for group: Int) -> some View {
        let list = items(for: group)
        let ids = list.map { $0.id }
        let allOn = !list.isEmpty && selection.isSuperset(of: ids)
        let isCollapsed = collapsed.contains(group)

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button {
                    if allOn {
                        selection.subtract(ids)
                    } else {
                        selection.formUnion(ids)
                    }
                } label: {
                    Image(systemName: allOn ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 20))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                Text(groupTitle(group))
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)

                Spacer()

                Text("\(list.count)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.5))

                Button {
                    if isCollapsed {
                        collapsed.remove(group)
                    } else {
                        collapsed.insert(group)
                    }
                } label: {
                    Image(systemName: isCollapsed ? "chevron.down" : "chevron.up")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)

            if !isCollapsed {
                if list.isEmpty {
                    Text("暂无照片")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                } else {
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 3),
                                        count: smallDensity ? 4 : 3),
                        spacing: 3
                    ) {
                        ForEach(list) { item in
                            cell(item)
                        }
                    }
                    .padding(.horizontal, 3)
                }
            }
        }
    }

    private func groupTitle(_ group: Int) -> String {
        group == 0 ? "未评" : "\(group) 星"
    }

    private func cell(_ item: PhotoItem) -> some View {
        let selected = selection.contains(item.id)
        let stars = store.rating(for: item.id)

        return ThumbImage(asset: item.asset, side: 200)
            .overlay(alignment: .topLeading) {
                StarBadge(stars: stars).padding(5)
            }
            .overlay(alignment: .bottomTrailing) {
                MediaBadge(kind: item.kind).padding(5)
            }
            .overlay {
                if selected {
                    Rectangle().fill(.blue.opacity(0.3))
                }
            }
            .overlay(alignment: .topTrailing) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20))
                    .foregroundStyle(.white)
                    .padding(5)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if selected {
                    selection.remove(item.id)
                } else {
                    selection.insert(item.id)
                }
            }
    }

    // MARK: 操作栏

    private var actionBar: some View {
        HStack(spacing: 16) {
            Button("撤销") {}
                .disabled(true)
                .font(.footnote)
                .foregroundStyle(.secondary)

            Text("已选 \(selection.count)")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.white)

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
