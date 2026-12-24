import SwiftUI
import SwiftData

@main
struct PaperLedgerApp: App {
    init() {
        Theme.applyAppearance()
    }

    /// 开发版带 -inMemoryStore 启动时数据只放内存（界面测试用，每次都是干净数据，互不影响）
    private let container: ModelContainer = {
        #if DEBUG
        let inMemory = ProcessInfo.processInfo.arguments.contains("-inMemoryStore")
        #else
        let inMemory = false
        #endif
        let schema = Schema([LedgerCategory.self, LedgerEntry.self, PageItem.self, MonthBudget.self,
                             RecurringRule.self, PagePaper.self, UserSticker.self])
        do {
            return try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: inMemory))
        } catch {
            fatalError("打不开数据库：\(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(container)
    }
}

enum AppTab: String, CaseIterable, Identifiable {
    case journal, stats, budget
    var id: String { rawValue }
    var title: String {
        switch self {
        case .journal: return "手账"
        case .stats: return "统计"
        case .budget: return "预算"
        }
    }
    var icon: Doodle {
        switch self {
        case .journal: return .book
        case .stats: return .chart
        case .budget: return .wallet
        }
    }
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @State private var importer = ImportCenter()
    @State private var tab: AppTab = {
        #if DEBUG
        // 开发用：启动参数 -initialTab stats / budget 直接打开对应页
        if let raw = UserDefaults.standard.string(forKey: "initialTab"), let t = AppTab(rawValue: raw) { return t }
        #endif
        return .journal
    }()

    var body: some View {
        VStack(spacing: 0) {
            // 只显示当前标签页；切换时重新创建，回到默认界面（手账回到今天，统计 / 预算回到当前账期顶部）
            Group {
                switch tab {
                case .journal: JournalView()
                case .stats: StatsView()
                case .budget: BudgetView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            PaperTabBar(selection: $tab)
        }
        .tint(Theme.accent)
        // 没有单独指定字体的文字统一用文楷（数字为 Noteworthy）
        .font(Theme.hand(17))
        .environment(importer)
        .task {
            Seed.ifNeeded(context)
            JournalLayout.backfillTotals(in: context)
            CategoryIcons.migrateLegacy(in: context)
            StickerLibrary.migrateLegacy(in: context)
            #if DEBUG
            Seed.demoIfRequested(context)
            Seed.bulkIfRequested(context)
            Seed.pensIfRequested(context)
            #endif
            PageItemRepair.run(in: context)
            Recurrence.generateDue(in: context)
            _ = await FX.resolvePending(in: context)
            #if DEBUG
            // 开发用：启动参数 -importText "<文字>" 模拟一次剪贴板识别
            if let text = UserDefaults.standard.string(forKey: "importText") { importer.handlePasted(text, silent: false) }
            #endif
        }
        // 单独一个任务：老抠图贴纸重新抠主体比较慢，不挡上面的启动工作
        .task { await UserStickerArtBackfill.run(in: context) }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Recurrence.generateDue(in: context)
            Task { _ = await FX.resolvePending(in: context) }
            importer.checkClipboard(isBusyElsewhere: importer.single != nil || importer.batch != nil)
        }
        .sheet(item: $importer.single) { draft in
            EntryEditorView(entry: nil, defaultDate: draft.date ?? .now, draft: draft)
                .font(Theme.hand(17))
        }
        .sheet(item: $importer.batch) { batch in
            DraftReviewView(batch: batch)
                .font(Theme.hand(17))
        }
        .overlay(alignment: .top) {
            if importer.clipboardHint {
                ClipboardHintBanner(importer: importer)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .overlay(alignment: .top) {
            if let text = importer.toast {
                Text(text)
                    .font(Theme.hand(15))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Theme.paper, in: Capsule())
                    .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: text) {
                        try? await Task.sleep(for: .seconds(3))
                        importer.toast = nil
                    }
            }
        }
        .animation(.snappy, value: importer.clipboardHint)
        .animation(.snappy, value: importer.toast)
        .overlay {
            if importer.busy {
                VStack(spacing: 10) {
                    ProgressView().tint(Theme.accent)
                    Text("正在识别图片…").font(Theme.hand(15))
                }
                .padding(24)
                .background(Theme.paper, in: RoundedRectangle(cornerRadius: 16))
                .shadow(color: .black.opacity(0.12), radius: 8)
            }
        }
        .alert(importer.message ?? "", isPresented: Binding(
            get: { importer.message != nil }, set: { if !$0 { importer.message = nil } }
        )) {
            Button("好") {}
        }
    }

}

/// 纸质风格的底部 Tab 栏（系统 Tab 栏不接受自定义字体，所以自己画）
struct PaperTabBar: View {
    @Binding var selection: AppTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { t in
                let isOn = selection == t
                Button { selection = t } label: {
                    VStack(spacing: 3) {
                        DoodleIcon(t.icon, size: 24, weight: isOn ? 2.2 : 1.7)
                            .scaleEffect(isOn ? 1.08 : 1)
                            .rotationEffect(.degrees(isOn ? -4 : 0))
                        Text(t.title).font(Theme.handBold(12))
                    }
                    .foregroundStyle(isOn ? Theme.accent : Theme.inkSoft)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
                    .background(alignment: .bottom) {
                        if isOn {
                            WashiTape(colorHex: "#F2C46D", pattern: .stripe)
                                .frame(width: 34, height: 6)
                                .offset(y: -1)
                                .opacity(0.7)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(.horizontal, 12)
        .background {
            Theme.paper
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(Theme.paperLine)
                        .frame(height: 1)
                }
                .ignoresSafeArea(edges: .bottom)
        }
        .animation(.snappy(duration: 0.2), value: selection)
    }
}

/// 剪贴板没能自动读取时的提示条。系统 PasteButton 由用户点按触发，不需要「允许粘贴」确认
struct ClipboardHintBanner: View {
    let importer: ImportCenter

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("剪贴板里可能有账单").font(Theme.handBold(15))
                Text("点「粘贴」识别金额").font(Theme.hand(12)).foregroundStyle(Theme.inkSoft)
            }
            Spacer()
            PasteButton(payloadType: String.self) { strings in
                let text = strings.joined(separator: "\n")
                Task { @MainActor in importer.handlePasted(text, silent: false) }
            }
            .buttonBorderShape(.capsule)
            .labelStyle(.titleOnly)
            .tint(Theme.accent)
            Button { importer.clipboardHint = false } label: {
                DoodleIcon(.plus, size: 16).rotationEffect(.degrees(45))
            }
            .foregroundStyle(Theme.inkSoft)
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Theme.paper, in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
        .padding(.horizontal, 12)
        .task {
            try? await Task.sleep(for: .seconds(10))
            importer.clipboardHint = false
        }
    }
}
