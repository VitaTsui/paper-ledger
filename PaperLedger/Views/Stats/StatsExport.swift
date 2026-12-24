import SwiftUI

// MARK: - 导出统计：把一个账期的统计画成一张长图（汇总、环图、分类排行、全部名目、每日柱状图）

/// 导出图上的内容：和统计页用的是同一套块，名目统计全部展开，不带按钮
struct StatsReport: View {
    let period: Period
    let entries: [LedgerEntry]
    let kind: EntryKind
    /// 导出图的宽度（pt）：和手机屏幕差不多，字和图表的比例跟统计页一致
    static let width: CGFloat = 390

    var body: some View {
        let sums = Stats.byCategory(entries, kind: kind)
        let total = Stats.total(entries, kind: kind)
        VStack(spacing: 16) {
            VStack(spacing: 2) {
                Text(period.title).font(Theme.handBold(26))
                if let sub = period.subtitle {
                    Text(sub).font(Theme.hand(13)).foregroundStyle(Theme.inkSoft)
                }
                Text("\(kind.title)统计 · \(entries.filter { $0.kind == kind }.count) 笔")
                    .font(Theme.hand(14)).foregroundStyle(Theme.inkSoft)
            }
            .foregroundStyle(Theme.ink)
            .padding(.top, 8)

            StatsSummaryCard(entries: entries)
            if sums.isEmpty {
                StatsEmptyCard(period: period, kind: kind)
            } else {
                StatsDonut(sums: sums, total: total, kind: kind)
                StatsRanking(sums: sums, total: total)
                StatsNotes(notes: Stats.byNote(entries, kind: kind))
                StatsDaily(entries: entries, kind: kind, period: period)
            }
            Text("纸上账本").font(Theme.hand(12)).foregroundStyle(Theme.inkSoft)
        }
        .padding(20)
        .frame(width: Self.width)
        .background(Theme.desk)
    }

    @MainActor
    static func render(period: Period, entries: [LedgerEntry], kind: EntryKind) -> UIImage? {
        let r = ImageRenderer(content: StatsReport(period: period, entries: entries, kind: kind))
        r.scale = 3
        return r.uiImage
    }

    static func fileName(period: Period, kind: EntryKind) -> String {
        "纸上账本 \(Fmt.string(period.start, "yyyy-MM")) \(kind.title)统计"
    }
}

/// 导出统计面板：选支出 / 收入，下面是要导出的那张图，可放大预览、存相册、分享
struct StatsExportSheet: View {
    let period: Period
    let entries: [LedgerEntry]
    @State private var kind: EntryKind
    @State private var image: UIImage?
    /// 图上画的是支出还是收入（读屏、测试用）
    @State private var shownKind: EntryKind?
    @State private var file: URL?
    @State private var toast: ExportToast?
    @State private var zooming = false
    @Environment(\.dismiss) private var dismiss

    init(period: Period, entries: [LedgerEntry], kind: EntryKind) {
        self.period = period
        self.entries = entries
        _kind = State(initialValue: kind)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    KindSwitch(kind: $kind)
                    Button { zooming = true } label: {
                        HStack(spacing: 4) {
                            DoodleIcon(.zoomIn, size: 16)
                            Text("预览")
                        }
                        .font(Theme.hand(14)).foregroundStyle(Theme.ink)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Theme.paper, in: Capsule())
                    }
                    .disabled(image == nil)
                    .accessibilityLabel("放大预览")
                }
                .padding(.horizontal, 16)

                ScrollView {
                    if let image {
                        Image(uiImage: image).resizable().scaledToFit()
                            .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
                            .padding(.horizontal, 24)
                            .accessibilityIdentifier("statsExportImage")
                            .accessibilityValue(shownKind?.title ?? "")
                    } else {
                        ProgressView().padding(.top, 80)
                    }
                }
                .frame(maxHeight: .infinity)

                ExportButtons(file: file, image: image) { toast = $0 }

                Group {
                    if let image {
                        Text(verbatim: "\(Int(image.size.width * image.scale))×\(Int(image.size.height * image.scale))")
                    } else { Text(" ") }
                }
                .font(Theme.hand(12)).foregroundStyle(Theme.inkSoft)
                .accessibilityIdentifier("exportStatus")
            }
            .padding(.vertical, 12)
            .background(Theme.desk.ignoresSafeArea())
            .navigationTitle("导出统计")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }.font(Theme.hand(15)).foregroundStyle(Theme.ink)
                }
            }
            .exportToast($toast)
            .fullScreenCover(isPresented: $zooming) {
                if let image { ZoomPreview(image: image) }
            }
            .task(id: kind) {
                image = nil
                file = nil
                guard let img = StatsReport.render(period: period, entries: entries, kind: kind) else { return }
                image = img
                shownKind = kind
                file = PageExport.writePNG(img, name: StatsReport.fileName(period: period, kind: kind))
            }
        }
    }
}
