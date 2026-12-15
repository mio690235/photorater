import SwiftUI
import Photos

// MARK: - 相册

struct AlbumSheetView: View {
    @EnvironmentObject private var library: PhotoLibrary
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(library.albums) { album in
                        Button {
                            library.select(album: album.id)
                        } label: {
                            HStack {
                                Text(album.title)
                                    .foregroundStyle(.primary)
                                Spacer()
                                Text("\(album.count)")
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                                if album.id == library.selectedAlbumID {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.yellow)
                                        .font(.footnote.bold())
                                }
                            }
                        }
                    }
                } header: {
                    Text("相册")
                } footer: {
                    Text("切到某个相册后，评分和清理都只在这个相册里进行。")
                }
            }
            .navigationTitle("相册")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

// MARK: - 文件类型

struct TypeSheetView: View {
    @EnvironmentObject private var library: PhotoLibrary
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(MediaCategory.allCases) { category in
                        Button {
                            library.toggleCategory(category)
                        } label: {
                            HStack {
                                Text(category.title)
                                    .foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: library.isEnabled(category)
                                      ? "checkmark.square.fill" : "square")
                                    .foregroundStyle(library.isEnabled(category) ? .yellow : .secondary)
                            }
                        }
                    }
                } header: {
                    Text("文件类型")
                } footer: {
                    Text("可以多选。取消勾选某类后，这类文件不会出现在列表里。")
                }

                Section {
                    HStack(spacing: 12) {
                        Button {
                            library.setCategories(Set(MediaCategory.allCases))
                        } label: {
                            Label("全选类型", systemImage: "checkmark.circle.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.yellow)
                        .foregroundStyle(.black)

                        Button(role: .cancel) {
                            library.setCategories([])
                        } label: {
                            Label("清空选择", systemImage: "circle")
                        }
                        .buttonStyle(.bordered)
                    }
                } header: {
                    Text("快捷操作")
                }
            }
            .navigationTitle("文件类型")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

// MARK: - 排序

struct SortSheetView: View {
    @EnvironmentObject private var library: PhotoLibrary
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(SortMode.allCases) { mode in
                        Button {
                            library.setSort(mode)
                        } label: {
                            HStack {
                                Text(mode.subtitle)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if library.sortMode == mode {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.yellow)
                                        .font(.footnote.bold())
                                }
                            }
                        }
                    }

                    if library.sortMode == .random {
                        Button("重新随机一次") { library.reshuffle() }
                            .font(.footnote)
                    }

                    ForEach(["导入日期", "修改日期", "自定义顺序"], id: \.self) { placeholder in
                        HStack {
                            Text(placeholder)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("暂未开放")
                                .font(.caption2)
                                .foregroundStyle(.secondary.opacity(0.6))
                        }
                        .opacity(0.6)
                    }
                } header: {
                    Text("浏览顺序")
                } footer: {
                    Text("只影响看照片的顺序。")
                }
            }
            .navigationTitle("排序")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}