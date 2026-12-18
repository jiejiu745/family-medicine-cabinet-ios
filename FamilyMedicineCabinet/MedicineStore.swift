import Combine
import Foundation
import UIKit
import UserNotifications

final class MedicineStore: ObservableObject {
    @Published private(set) var medicines: [Medicine] = []
    @Published private(set) var categories: [String] = CabinetData.defaultCategories

    private let fileManager = FileManager.default

    private var documentsURL: URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
    }

    private var dataFileURL: URL {
        documentsURL.appendingPathComponent("cabinet-data.json")
    }

    private var photosURL: URL {
        documentsURL.appendingPathComponent("MedicinePhotos", isDirectory: true)
    }

    init() {
        load()
    }

    // MARK: - Medicines

    func medicine(withBarcode barcode: String) -> Medicine? {
        let code = barcode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else { return nil }
        return medicines.first {
            $0.barcode.trimmingCharacters(in: .whitespacesAndNewlines) == code
        }
    }

    func medicine(id: UUID) -> Medicine? {
        medicines.first { $0.id == id }
    }

    /// 保存新增或编辑后的药品。photoData 为新照片；removePhoto 为 true 时删除原照片。
    func save(_ medicine: Medicine, photoData: Data? = nil, removePhoto: Bool = false) {
        var item = medicine
        item.name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
        item.barcode = item.barcode.trimmingCharacters(in: .whitespacesAndNewlines)
        item.category = item.category.trimmingCharacters(in: .whitespacesAndNewlines)
        if item.category.isEmpty { item.category = "其他" }
        item.quantity = max(0, item.quantity)
        item.updatedAt = Date()

        if let index = medicines.firstIndex(where: { $0.id == item.id }) {
            let oldPhoto = medicines[index].photoFilename
            if removePhoto {
                deletePhotoFile(named: oldPhoto)
                item.photoFilename = nil
            } else if let photoData, let filename = savePhoto(data: photoData) {
                deletePhotoFile(named: oldPhoto)
                item.photoFilename = filename
            } else {
                item.photoFilename = oldPhoto
            }
            medicines[index] = item
        } else {
            if let photoData, let filename = savePhoto(data: photoData) {
                item.photoFilename = filename
            }
            medicines.append(item)
        }

        if !categories.contains(item.category) {
            categories.append(item.category)
        }
        persist()
        refreshNotifications()
    }

    func delete(_ medicine: Medicine) {
        deletePhotoFile(named: medicine.photoFilename)
        medicines.removeAll { $0.id == medicine.id }
        persist()
        refreshNotifications()
    }

    func changeQuantity(id: UUID, delta: Int) {
        guard let index = medicines.firstIndex(where: { $0.id == id }) else { return }
        medicines[index].quantity = max(0, medicines[index].quantity + delta)
        medicines[index].updatedAt = Date()
        persist()
    }

    // MARK: - Categories

    func addCategory(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !categories.contains(trimmed) else { return }
        categories.append(trimmed)
        persist()
    }

    func renameCategory(from oldName: String, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, oldName != trimmed else { return }
        if categories.contains(trimmed) {
            categories.removeAll { $0 == oldName }
        } else if let index = categories.firstIndex(of: oldName) {
            categories[index] = trimmed
        }
        for index in medicines.indices where medicines[index].category == oldName {
            medicines[index].category = trimmed
        }
        persist()
    }

    func deleteCategory(_ name: String) {
        guard categories.count > 1 else { return }
        categories.removeAll { $0 == name }
        let fallback = categories.contains("其他") ? "其他" : (categories.first ?? "其他")
        for index in medicines.indices where medicines[index].category == name {
            medicines[index].category = fallback
        }
        persist()
    }

    // MARK: - Photos

    func photoImage(for medicine: Medicine) -> UIImage? {
        guard let filename = medicine.photoFilename else { return nil }
        let url = photosURL.appendingPathComponent(filename)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    private func savePhoto(data: Data) -> String? {
        do {
            try fileManager.createDirectory(at: photosURL, withIntermediateDirectories: true)
            let filename = UUID().uuidString + ".jpg"
            let url = photosURL.appendingPathComponent(filename)
            // 统一转成 JPEG 并适当压缩，避免照片占太多空间。
            if let image = UIImage(data: data),
               let jpeg = image.jpegData(compressionQuality: 0.82) {
                try jpeg.write(to: url, options: .atomic)
            } else {
                try data.write(to: url, options: .atomic)
            }
            return filename
        } catch {
            return nil
        }
    }

    private func deletePhotoFile(named filename: String?) {
        guard let filename else { return }
        try? fileManager.removeItem(at: photosURL.appendingPathComponent(filename))
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: dataFileURL),
              let decoded = try? JSONDecoder().decode(CabinetData.self, from: data) else {
            return
        }
        medicines = decoded.medicines
        categories = decoded.categories.isEmpty ? CabinetData.defaultCategories : decoded.categories
    }

    private func persist() {
        let data = CabinetData(medicines: medicines, categories: categories)
        guard let encoded = try? JSONEncoder().encode(data) else { return }
        try? encoded.write(to: dataFileURL, options: .atomic)
    }

    // MARK: - Local notifications

    /// 请求通知权限；用户同意后，为临期/过期药品安排本地提醒。
    func requestNotificationPermission(completion: @escaping (Bool) -> Void) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
            DispatchQueue.main.async {
                if granted { self.refreshNotifications() }
                completion(granted)
            }
        }
    }

    func notificationStatus(completion: @escaping (UNAuthorizationStatus) -> Void) {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            DispatchQueue.main.async {
                completion(settings.authorizationStatus)
            }
        }
    }

    /// 重新安排提醒：到期前 30 天、7 天和到期当天上午 9 点各提醒一次（只安排未来时间）。
    func refreshNotifications() {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
                return
            }
            center.getPendingNotificationRequests { requests in
                let ours = requests.map(\.identifier).filter { $0.hasPrefix("medicine-expiry-") }
                center.removePendingNotificationRequests(withIdentifiers: ours)

                let calendar = Calendar.current
                let now = Date()
                // iOS 对待发通知数量有限制，只安排最近到期的 20 种药。
                let upcoming = self.medicines
                    .filter { $0.expiryDate != nil && $0.quantity > 0 }
                    .sorted { ($0.expiryDate ?? .distantFuture) < ($1.expiryDate ?? .distantFuture) }
                    .prefix(20)

                for medicine in upcoming {
                    guard let expiry = medicine.expiryDate else { continue }
                    for daysBefore in [30, 7, 0] {
                        guard let day = calendar.date(byAdding: .day, value: -daysBefore, to: expiry) else { continue }
                        var components = calendar.dateComponents([.year, .month, .day], from: day)
                        components.hour = 9
                        components.minute = 0
                        guard let fireDate = calendar.date(from: components), fireDate > now else { continue }

                        let content = UNMutableNotificationContent()
                        content.title = daysBefore == 0 ? "药品今天到期" : "药品快过期了"
                        content.body = daysBefore == 0
                            ? "「\(medicine.name)」今天到期，请检查药盒上的有效期。"
                            : "「\(medicine.name)」还有 \(daysBefore) 天到期，请留意。"
                        content.sound = .default

                        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
                        let identifier = "medicine-expiry-\(medicine.id.uuidString)-\(daysBefore)"
                        center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
                    }
                }
            }
        }
    }
}
