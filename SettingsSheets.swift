import SwiftUI
import Photos

// MARK: - 小胶囊按钮（三个入口共用）

struct FilterChip: View {
    let label: String
    let value: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(label)
                    .foregroundStyle(.white.opacity(0.7))
                Text(value)
                    .foregroundStyle(.yellow)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white.opacity(0.5))
            }
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.black.opacity(0.42), in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 相册 + 文件类型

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

                    HStack(spacing: 12) {
                        Button("全选类型") {
                            library.setCategories(Set(MediaCategory.allCases))
                        }
                        .font(.footnote)

                        Button("只看原图") {
                            library.setCategories([.photo])
                        }
                        .font(.footnote)
                        .foregroundStyle(.orange)
                    }
                } header: {
                    Text("文件类型")
                } footer: {
                    Text("可以多选。取消勾选某类后，这类文件不会出现在列表里。至少保留一种。")
                }
            }
            .navigationTitle("相册与类型")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

// MARK: - 相似间隔

struct IntervalSheetView: View {
    @EnvironmentObject private var library: PhotoLibrary
    @Environment(\.dismiss) private var dismiss

    @State private var customText: String = ""

    private let presets: [Double] = [2, 3, 5, 10, 30]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 78), spacing: 8)], spacing: 8) {
                        ForEach(presets, id: \.self) { s in
                            presetChip(label: "\(Int(s)) 秒", value: s)
                        }
                        presetChip(label: "不分组", value: 0)
                    }
                    .padding(.vertical, 4)

                    HStack {
                        TextField("自定义秒数", text: $customText)
                            .keyboardType(.decimalPad)
                        Button("应用") {
                            if let v = Double(customText), v >= 0 {
                                library.setClusterSeconds(v)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.yellow)
                        .foregroundStyle(.black)
                    }
                } header: {
                    Text("拍摄间隔小于多少秒算同一组")
                } footer: {
                    Text("评分时，同一组的照片会在底部出现一排小图，方便对比选片。当前：\(summary)")
                }
            }
            .navigationTitle("相似间隔")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear {
                customText = library.clusterSeconds > 0
                    ? String(Int(library.clusterSeconds)) : ""
            }
        }
    }

    private var summary: String {
        library.clusterSeconds <= 0 ? "不分组" : "\(Int(library.clusterSeconds)) 秒"
    }

    private func presetChip(label: String, value: Double) -> some View {
        let on = abs(library.clusterSeconds - value) < 0.001
        return Button {
            library.setClusterSeconds(value)
            customText = value > 0 ? String(Int(value)) : ""
        } label: {
            Text(label)
                .font(.system(size: 13, weight: on ? .semibold : .regular))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(on ? Color.yellow : Color.gray.opacity(0.18),
                            in: RoundedRectangle(cornerRadius: 9))
                .foregroundStyle(on ? Color.black : Color.primary)
        }
        .buttonStyle(.plain)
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
                } header: {
                    Text("浏览顺序")
                } footer: {
                    Text("只影响看照片的顺序。相似分组始终按拍摄时间计算，和这里的顺序无关。")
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