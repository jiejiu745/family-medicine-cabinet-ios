import Foundation

enum ExpiryPrecision: String, Codable, CaseIterable, Identifiable {
    case none
    case month
    case day

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "不填写"
        case .month: return "到年月"
        case .day: return "完整日期"
        }
    }
}

enum ExpiryStatus: String, CaseIterable, Identifiable {
    case expired
    case expiringSoon
    case normal
    case unknown

    var id: String { rawValue }

    var title: String {
        switch self {
        case .expired: return "已过期"
        case .expiringSoon: return "即将过期"
        case .normal: return "正常"
        case .unknown: return "未填有效期"
        }
    }

    var sortOrder: Int {
        switch self {
        case .expired: return 0
        case .expiringSoon: return 1
        case .normal: return 2
        case .unknown: return 3
        }
    }
}

struct Medicine: Identifiable, Codable, Equatable, Hashable {
    var id: UUID = UUID()
    var name: String = ""
    var specification: String = ""
    var quantity: Int = 1
    var unit: String = "盒"
    var expiryPrecision: ExpiryPrecision = .month
    var expiryYear: Int?
    var expiryMonth: Int?
    var expiryDay: Int?
    var location: String = ""
    var category: String = "其他"
    var barcode: String = ""
    var notes: String = ""
    var photoFilename: String?
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    /// 有效期只到年月时，按该月最后一天计算。
    var expiryDate: Date? {
        guard let year = expiryYear, let month = expiryMonth else { return nil }
        let calendar = Calendar.current
        switch expiryPrecision {
        case .none:
            return nil
        case .month:
            guard let firstDay = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
                  let range = calendar.range(of: .day, in: .month, for: firstDay) else {
                return nil
            }
            return calendar.date(from: DateComponents(year: year, month: month, day: range.count))
        case .day:
            guard let day = expiryDay else { return nil }
            return calendar.date(from: DateComponents(year: year, month: month, day: day))
        }
    }

    var daysUntilExpiry: Int? {
        guard let expiryDate else { return nil }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let expiry = calendar.startOfDay(for: expiryDate)
        return calendar.dateComponents([.day], from: today, to: expiry).day
    }

    var expiryStatus: ExpiryStatus {
        guard let days = daysUntilExpiry else { return .unknown }
        if days < 0 { return .expired }
        if days <= 30 { return .expiringSoon }
        return .normal
    }

    var expiryText: String {
        switch expiryPrecision {
        case .none:
            return "未填写有效期"
        case .month:
            guard let year = expiryYear, let month = expiryMonth else { return "未填写有效期" }
            return "有效期至 \(year)年\(month)月"
        case .day:
            guard let year = expiryYear, let month = expiryMonth, let day = expiryDay else {
                return "未填写有效期"
            }
            return "有效期至 \(year)年\(month)月\(day)日"
        }
    }

    var remainingText: String {
        guard let days = daysUntilExpiry else { return "未填有效期" }
        if days < 0 { return "已过期 \(abs(days)) 天" }
        if days == 0 { return "今天到期" }
        return "还有 \(days) 天"
    }
}

struct CabinetData: Codable {
    var medicines: [Medicine] = []
    var categories: [String] = CabinetData.defaultCategories

    static let defaultCategories = ["感冒", "退烧", "肠胃", "消炎", "外用", "其他"]
}
