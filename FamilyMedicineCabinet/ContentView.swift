import SwiftUI
import UserNotifications

enum StatusFilter: String, CaseIterable, Identifiable {
    case all
    case expired
    case expiringSoon
    case normal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部"
        case .expired: return "已过期"
        case .expiringSoon: return "即将过期"
        case .normal: return "正常"
        }
    }
}

enum ActiveSheet: Identifiable {
    case add(Medicine)
    case scanner
    case categories
    case reminders

    var id: String {
        switch self {
        case .add(let medicine): return "add-\(medicine.id.uuidString)"
        case .scanner: return "scanner"
        case .categories: return "categories"
        case .reminders: return "reminders"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var store: MedicineStore

    @State private var searchText = ""
    @State private var statusFilter: StatusFilter = .all
    @State private var selectedCategory = "全部"
    @State private var activeSheet: ActiveSheet?
    @State private var existingMedicine: Medicine?
    @State private var navigationPath: [UUID] = []

    private var expiredCount: Int {
        store.medicines.filter { $0.expiryStatus == .expired }.count
    }

    private var expiringSoonCount: Int {
        store.medicines.filter { $0.expiryStatus == .expiringSoon }.count
    }

    private var filteredMedicines: [Medicine] {
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.medicines
            .filter { medicine in
                switch statusFilter {
                case .all:
                    break
                case .expired:
                    if medicine.expiryStatus != .expired { return false }
                case .expiringSoon:
                    if medicine.expiryStatus != .expiringSoon { return false }
                case .normal:
                    if medicine.expiryStatus != .normal && medicine.expiryStatus != .unknown { return false }
                }

                if selectedCategory != "全部" && medicine.category != selectedCategory {
                    return false
                }

                if keyword.isEmpty { return true }
                let haystack = [medicine.name, medicine.specification, medicine.location,
                                medicine.category, medicine.barcode, medicine.notes]
                    .joined(separator: " ")
                return haystack.localizedCaseInsensitiveContains(keyword)
            }
            .sorted { lhs, rhs in
                if lhs.expiryStatus.sortOrder != rhs.expiryStatus.sortOrder {
                    return lhs.expiryStatus.sortOrder < rhs.expiryStatus.sortOrder
                }
                let leftDate = lhs.expiryDate ?? .distantFuture
                let rightDate = rhs.expiryDate ?? .distantFuture
                if leftDate != rightDate { return leftDate < rightDate }
                return lhs.name.localizedCompare(rhs.name) == .orderedAscending
            }
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    summaryCards
                    categoryChips
                    medicineList
                    disclaimer
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("家庭药箱")
            .searchable(text: $searchText, prompt: "搜索药名、位置或条码")
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button {
                        activeSheet = .reminders
                    } label: {
                        Image(systemName: "bell")
                    }
                    .accessibilityLabel("过期提醒")

                    Button {
                        activeSheet = .scanner
                    } label: {
                        Image(systemName: "barcode.viewfinder")
                    }
                    .accessibilityLabel("扫码录入")

                    Button {
                        activeSheet = .add(Medicine())
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("手动新增")
                }
            }
            .sheet(item: $activeSheet) { sheet in
                switch sheet {
                case .add(let draft):
                    MedicineFormView(medicine: draft, isNew: true)
                case .scanner:
                    BarcodeScannerView(
                        onScan: handleScannedCode,
                        onCancel: { activeSheet = nil }
                    )
                case .categories:
                    CategoryManagerView()
                case .reminders:
                    ReminderSettingsView()
                }
            }
            .alert(item: $existingMedicine) { medicine in
                Alert(
                    title: Text("家里已经有这盒药"),
                    message: Text("「\(medicine.name)」已经录入过了，现在有 \(medicine.quantity) \(medicine.unit)。"),
                    primaryButton: .default(Text("数量 +1")) {
                        store.changeQuantity(id: medicine.id, delta: 1)
                    },
                    secondaryButton: .default(Text("打开记录")) {
                        navigationPath.append(medicine.id)
                    }
                )
            }
            .navigationDestination(for: UUID.self) { medicineID in
                MedicineDetailView(medicineID: medicineID)
            }
            .onAppear {
                store.refreshNotifications()
            }
        }
    }

    // MARK: - Sections

    private var summaryCards: some View {
        HStack(spacing: 12) {
            SummaryCard(
                title: "已过期",
                count: expiredCount,
                systemImage: "exclamationmark.triangle.fill",
                color: .red,
                isSelected: statusFilter == .expired
            ) {
                statusFilter = statusFilter == .expired ? .all : .expired
            }

            SummaryCard(
                title: "即将过期",
                count: expiringSoonCount,
                systemImage: "clock.fill",
                color: .orange,
                isSelected: statusFilter == .expiringSoon
            ) {
                statusFilter = statusFilter == .expiringSoon ? .all : .expiringSoon
            }
        }
    }

    private var categoryChips: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("分类")
                    .font(.headline)
                Spacer()
                Button("管理分类") {
                    activeSheet = .categories
                }
                .font(.subheadline)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    CategoryChip(title: "全部", isSelected: selectedCategory == "全部") {
                        selectedCategory = "全部"
                    }
                    ForEach(store.categories, id: \.self) { category in
                        CategoryChip(title: category, isSelected: selectedCategory == category) {
                            selectedCategory = category
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            if statusFilter != .all {
                HStack {
                    Text("正在看：\(statusFilter.title)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("看全部") {
                        statusFilter = .all
                    }
                    .font(.subheadline)
                }
            }
        }
    }

    @ViewBuilder
    private var medicineList: some View {
        if store.medicines.isEmpty {
            VStack(spacing: 14) {
                Image(systemName: "cross.case")
                    .font(.system(size: 46))
                    .foregroundStyle(.teal)
                Text("药箱还是空的")
                    .font(.title3.bold())
                Text("扫一下药盒条码，或者手动添加第一盒药。\n不限数量，没有会员，也没有广告。")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)

                Button {
                    activeSheet = .scanner
                } label: {
                    Label("扫码录入", systemImage: "barcode.viewfinder")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button {
                    activeSheet = .add(Medicine())
                } label: {
                    Label("手动新增", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
            .frame(maxWidth: .infinity)
            .padding(24)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
        } else if filteredMedicines.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 34))
                    .foregroundStyle(.secondary)
                Text("没有找到符合条件的药")
                    .font(.headline)
                Text("换个关键词，或者把分类和状态筛选改回全部。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(24)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
        } else {
            LazyVStack(spacing: 12) {
                ForEach(filteredMedicines) { medicine in
                    NavigationLink(value: medicine.id) {
                        MedicineCard(medicine: medicine)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var disclaimer: some View {
        Text("这里只帮你记家里有什么药，不提供用药建议。用药请以药品说明书和医生/药师指导为准。数据只保存在这台手机里。")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.top, 4)
    }

    // MARK: - Scanning

    private func handleScannedCode(_ code: String) {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        activeSheet = nil

        // 等扫码页先关掉，再打开表单或提示，避免两个页面打架。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            if let existing = store.medicine(withBarcode: trimmed) {
                existingMedicine = existing
            } else {
                var draft = Medicine()
                draft.barcode = trimmed
                activeSheet = .add(draft)
            }
        }
    }
}

struct SummaryCard: View {
    let title: String
    let count: Int
    let systemImage: String
    let color: Color
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.title2)
                    .foregroundStyle(color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("\(count)")
                        .font(.title.bold())
                        .foregroundStyle(.primary)
                }
                Spacer()
            }
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
            .overlay(
                RoundedRectangle(cornerRadius: 18)
                    .stroke(isSelected ? color : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
    }
}

struct CategoryChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(isSelected ? .semibold : .regular))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .background(isSelected ? Color.teal : Color(.secondarySystemGroupedBackground), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct MedicineCard: View {
    @EnvironmentObject private var store: MedicineStore
    let medicine: Medicine

    private var statusColor: Color {
        switch medicine.expiryStatus {
        case .expired: return .red
        case .expiringSoon: return .orange
        case .normal: return .green
        case .unknown: return .gray
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            photoView

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    Text(medicine.name)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    Spacer()
                    Text(medicine.remainingText)
                        .font(.caption.bold())
                        .foregroundStyle(statusColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(statusColor.opacity(0.12), in: Capsule())
                }

                if !medicine.specification.isEmpty {
                    Text(medicine.specification)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 12) {
                    Label(medicine.location.isEmpty ? "未填位置" : medicine.location, systemImage: "mappin.and.ellipse")
                    Label("\(medicine.quantity) \(medicine.unit)", systemImage: "shippingbox")
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    Text(medicine.category)
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.teal.opacity(0.12), in: Capsule())
                        .foregroundStyle(.teal)
                    Text(medicine.expiryText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    @ViewBuilder
    private var photoView: some View {
        if let image = store.photoImage(for: medicine) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 12))
        } else {
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.teal.opacity(0.12))
                .frame(width: 64, height: 64)
                .overlay {
                    Image(systemName: "pills.fill")
                        .font(.title2)
                        .foregroundStyle(.teal)
                }
        }
    }
}

struct CategoryManagerView: View {
    @EnvironmentObject private var store: MedicineStore
    @Environment(\.dismiss) private var dismiss

    @State private var newCategory = ""
    @State private var renamingCategory: String?
    @State private var renameText = ""

    var body: some View {
        NavigationStack {
            List {
                Section("新增分类") {
                    HStack {
                        TextField("比如：儿童、慢性病", text: $newCategory)
                        Button("添加") {
                            store.addCategory(newCategory)
                            newCategory = ""
                        }
                        .disabled(newCategory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                Section("现有分类") {
                    ForEach(store.categories, id: \.self) { category in
                        HStack {
                            Text(category)
                            Spacer()
                            Text("\(store.medicines.filter { $0.category == category }.count) 种")
                                .foregroundStyle(.secondary)
                            Button("改名") {
                                renamingCategory = category
                                renameText = category
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    .onDelete { offsets in
                        for index in offsets {
                            store.deleteCategory(store.categories[index])
                        }
                    }
                }

                Section {
                    Text("删除分类时，原来属于这个分类的药会自动改到“其他”（如果没有“其他”，改到第一个分类），药品本身不会被删。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("管理分类")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .alert("修改分类名称", isPresented: Binding(
                get: { renamingCategory != nil },
                set: { if !$0 { renamingCategory = nil } }
            )) {
                TextField("分类名称", text: $renameText)
                Button("取消", role: .cancel) { renamingCategory = nil }
                Button("保存") {
                    if let old = renamingCategory {
                        store.renameCategory(from: old, to: renameText)
                    }
                    renamingCategory = nil
                }
            }
        }
    }
}

struct ReminderSettingsView: View {
    @EnvironmentObject private var store: MedicineStore
    @Environment(\.dismiss) private var dismiss

    @State private var status: UNAuthorizationStatus = .notDetermined
    @State private var message = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label("到期前 30 天提醒", systemImage: "calendar.badge.clock")
                    Label("到期前 7 天提醒", systemImage: "calendar.badge.exclamationmark")
                    Label("到期当天上午 9 点提醒", systemImage: "bell.badge")
                } header: {
                    Text("提醒时间")
                } footer: {
                    Text("提醒只在这台手机上发出，不需要账号，也不会上传药品信息。")
                }

                Section {
                    switch status {
                    case .authorized, .provisional:
                        Label("提醒已经打开", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Button("重新安排提醒") {
                            store.refreshNotifications()
                            message = "已经按现在的药品清单重新安排。"
                        }
                    case .denied:
                        Label("通知被关掉了", systemImage: "bell.slash")
                            .foregroundStyle(.orange)
                        Text("请到 iPhone 的“设置 → 通知 → 家庭药箱”里打开通知。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    default:
                        Button {
                            store.requestNotificationPermission { granted in
                                message = granted ? "提醒已经打开。" : "没有打开提醒，你也可以之后再开。"
                                loadStatus()
                            }
                        } label: {
                            Label("打开过期提醒", systemImage: "bell")
                        }
                    }

                    if !message.isEmpty {
                        Text(message)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("过期提醒")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear(perform: loadStatus)
        }
    }

    private func loadStatus() {
        store.notificationStatus { status = $0 }
    }
}
