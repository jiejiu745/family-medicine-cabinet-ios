import PhotosUI
import SwiftUI
import UIKit

struct MedicineFormView: View {
    @EnvironmentObject private var store: MedicineStore
    @Environment(\.dismiss) private var dismiss

    let isNew: Bool

    @State private var draft: Medicine
    @State private var expiryMode: ExpiryPrecision
    @State private var expiryYear: Int
    @State private var expiryMonth: Int
    @State private var expiryDate: Date
    @State private var photoItem: PhotosPickerItem?
    @State private var newPhotoData: Data?
    @State private var removePhoto = false
    @State private var showingScanner = false
    @State private var showingCamera = false
    @State private var isRecognizing = false
    @State private var recognitionMessage: String?
    /// 有效期是否已被用户（或已有记录）填过；填过就不再用识别结果覆盖。
    @State private var expiryTouched: Bool
    /// 正在把识别结果写入表单时，避免 onChange 把它误记为用户手动修改。
    @State private var applyingRecognition = false

    init(medicine: Medicine, isNew: Bool) {
        self.isNew = isNew
        _draft = State(initialValue: medicine)
        _expiryMode = State(initialValue: medicine.expiryPrecision)
        let calendar = Calendar.current
        let now = Date()
        _expiryYear = State(initialValue: medicine.expiryYear ?? calendar.component(.year, from: now))
        _expiryMonth = State(initialValue: medicine.expiryMonth ?? calendar.component(.month, from: now))
        _expiryDate = State(initialValue: medicine.expiryDate ?? now)
        _expiryTouched = State(initialValue: medicine.expiryYear != nil)
    }

    private var canSave: Bool {
        !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("药品") {
                    TextField("药名（必填）", text: $draft.name)
                    TextField("规格，比如 0.3g×24片", text: $draft.specification)

                    Picker("分类", selection: $draft.category) {
                        ForEach(allCategories, id: \.self) { category in
                            Text(category).tag(category)
                        }
                    }

                    HStack {
                        Text("数量")
                        Spacer()
                        Stepper(value: $draft.quantity, in: 0...9999) {
                            Text("\(draft.quantity)")
                                .monospacedDigit()
                        }
                        .fixedSize()
                        TextField("单位", text: $draft.unit)
                            .frame(width: 56)
                            .multilineTextAlignment(.center)
                    }
                }

                Section("有效期") {
                    Picker("填写方式", selection: $expiryMode) {
                        ForEach(ExpiryPrecision.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    if expiryMode == .month {
                        HStack {
                            Picker("年", selection: $expiryYear) {
                                ForEach(yearRange, id: \.self) { year in
                                    Text("\(year)年").tag(year)
                                }
                            }
                            Picker("月", selection: $expiryMonth) {
                                ForEach(1...12, id: \.self) { month in
                                    Text("\(month)月").tag(month)
                                }
                            }
                        }
                        .pickerStyle(.wheel)
                        .frame(height: 120)
                    } else if expiryMode == .day {
                        DatePicker("有效期至", selection: $expiryDate, displayedComponents: .date)
                    } else {
                        Text("不填也可以，之后想起来再补。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("存放和条码") {
                    TextField("存放位置，比如 客厅抽屉", text: $draft.location)
                    HStack {
                        TextField("条码（扫码后自动带入）", text: $draft.barcode)
                            .keyboardType(.numbersAndPunctuation)
                        Button {
                            showingScanner = true
                        } label: {
                            Image(systemName: "barcode.viewfinder")
                        }
                        .accessibilityLabel("扫描条码")
                    }
                    if isNew && !draft.barcode.isEmpty {
                        Text("第一次扫到这个条码，请确认药名和有效期。保存后，下次再扫就能认出来。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("药盒照片（可选）") {
                    photoPreview
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button {
                            showingCamera = true
                        } label: {
                            Label("拍照识别药盒", systemImage: "camera")
                        }
                        .disabled(isRecognizing)
                    }
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label(hasPhoto ? "换一张照片识别" : "从相册选照片识别", systemImage: "photo")
                    }
                    .disabled(isRecognizing)
                    if isRecognizing {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("正在识别药盒文字…")
                                .foregroundStyle(.secondary)
                        }
                    } else if let recognitionMessage {
                        Text(recognitionMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("对准药盒正面拍清楚，药名、规格、有效期会自动填好，你核对后再保存。已填的内容不会被改动。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if hasPhoto {
                        Button("删除照片", role: .destructive) {
                            newPhotoData = nil
                            photoItem = nil
                            removePhoto = true
                        }
                    }
                }

                Section("备注") {
                    TextField("比如 谁的药、开封日期", text: $draft.notes, axis: .vertical)
                        .lineLimit(2...5)
                }
            }
            .navigationTitle(isNew ? "新增药品" : "编辑药品")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(!canSave)
                }
            }
            .sheet(isPresented: $showingScanner) {
                BarcodeScannerView(
                    onScan: { code in
                        draft.barcode = code.trimmingCharacters(in: .whitespacesAndNewlines)
                        showingScanner = false
                    },
                    onCancel: { showingScanner = false }
                )
            }
            .sheet(isPresented: $showingCamera) {
                CameraImagePicker(
                    onImage: { image in
                        showingCamera = false
                        handlePickedImage(image, data: image.jpegData(compressionQuality: 0.85))
                    },
                    onCancel: { showingCamera = false }
                )
                .ignoresSafeArea()
            }
            .onChange(of: photoItem) { newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        await MainActor.run {
                            handlePickedImage(image, data: data)
                        }
                    }
                }
            }
            .onChange(of: expiryMode) { _ in markExpiryTouched() }
            .onChange(of: expiryYear) { _ in markExpiryTouched() }
            .onChange(of: expiryMonth) { _ in markExpiryTouched() }
            .onChange(of: expiryDate) { _ in markExpiryTouched() }
        }
    }

    private var allCategories: [String] {
        var result = store.categories
        if !result.contains(draft.category) && !draft.category.isEmpty {
            result.append(draft.category)
        }
        return result
    }

    private var yearRange: [Int] {
        let current = Calendar.current.component(.year, from: Date())
        let lower = min(current - 5, expiryYear)
        let upper = max(current + 15, expiryYear)
        return Array(lower...upper)
    }

    private var hasPhoto: Bool {
        if removePhoto { return false }
        return newPhotoData != nil || draft.photoFilename != nil
    }

    @ViewBuilder
    private var photoPreview: some View {
        if let newPhotoData, let image = UIImage(data: newPhotoData) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(height: 180)
                .clipShape(RoundedRectangle(cornerRadius: 14))
        } else if !removePhoto, let image = store.photoImage(for: draft) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(height: 180)
                .clipShape(RoundedRectangle(cornerRadius: 14))
        } else {
            Label("拍一张药盒照片，以后找药更方便", systemImage: "camera")
                .foregroundStyle(.secondary)
        }
    }

    private func markExpiryTouched() {
        if !applyingRecognition {
            expiryTouched = true
        }
    }

    /// 拍照/选图后：保存照片并识别文字，只填空字段。
    private func handlePickedImage(_ image: UIImage, data: Data?) {
        newPhotoData = data
        removePhoto = false
        isRecognizing = true
        recognitionMessage = nil
        MedicineTextRecognizer.recognize(image: image) { info in
            isRecognizing = false
            applyRecognized(info)
        }
    }

    private func applyRecognized(_ info: RecognizedMedicineInfo) {
        var filled: [String] = []
        applyingRecognition = true
        if draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let name = info.name {
            draft.name = name
            filled.append("药名")
        }
        if draft.specification.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let specification = info.specification {
            draft.specification = specification
            filled.append("规格")
        }
        if !expiryTouched, let expiry = info.expiry {
            if let day = expiry.day,
               let date = Calendar.current.date(from: DateComponents(year: expiry.year, month: expiry.month, day: day)) {
                expiryMode = .day
                expiryDate = date
            } else {
                expiryMode = .month
            }
            expiryYear = expiry.year
            expiryMonth = expiry.month
            filled.append("有效期")
        }
        applyingRecognition = false

        if !filled.isEmpty {
            recognitionMessage = "已识别\(filled.joined(separator: "、"))，请核对后再保存。"
        } else if info.isEmpty {
            recognitionMessage = "没识别出药品信息，请对准药盒正面、光线好一点再拍，或手动填写。"
        } else {
            recognitionMessage = "已识别，但你已填的内容没有改动；需要的话可以手动修改。"
        }
    }

    private func save() {
        var item = draft
        item.expiryPrecision = expiryMode
        switch expiryMode {
        case .none:
            item.expiryYear = nil
            item.expiryMonth = nil
            item.expiryDay = nil
        case .month:
            item.expiryYear = expiryYear
            item.expiryMonth = expiryMonth
            item.expiryDay = nil
        case .day:
            let components = Calendar.current.dateComponents([.year, .month, .day], from: expiryDate)
            item.expiryYear = components.year
            item.expiryMonth = components.month
            item.expiryDay = components.day
        }
        if item.unit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            item.unit = "盒"
        }
        store.save(item, photoData: newPhotoData, removePhoto: removePhoto)
        dismiss()
    }
}

struct MedicineDetailView: View {
    @EnvironmentObject private var store: MedicineStore
    @Environment(\.dismiss) private var dismiss

    let medicineID: UUID

    @State private var showingEdit = false
    @State private var showingDeleteConfirm = false

    private var medicine: Medicine? {
        store.medicine(id: medicineID)
    }

    var body: some View {
        Group {
            if let medicine {
                List {
                    if let image = store.photoImage(for: medicine) {
                        Section {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(height: 240)
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                                .listRowInsets(EdgeInsets())
                        }
                    }

                    Section {
                        detailRow("药名", medicine.name)
                        if !medicine.specification.isEmpty {
                            detailRow("规格", medicine.specification)
                        }
                        detailRow("分类", medicine.category)
                        detailRow("存放位置", medicine.location.isEmpty ? "未填写" : medicine.location)
                        detailRow("有效期", medicine.expiryText)
                        detailRow("状态", medicine.remainingText)
                        if !medicine.barcode.isEmpty {
                            detailRow("条码", medicine.barcode)
                        }
                        if !medicine.notes.isEmpty {
                            detailRow("备注", medicine.notes)
                        }
                    }

                    Section("数量") {
                        HStack {
                            Text("现在有")
                            Spacer()
                            Button {
                                store.changeQuantity(id: medicine.id, delta: -1)
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .font(.title2)
                            }
                            .buttonStyle(.borderless)
                            .disabled(medicine.quantity <= 0)

                            Text("\(medicine.quantity) \(medicine.unit)")
                                .font(.headline)
                                .frame(minWidth: 76)

                            Button {
                                store.changeQuantity(id: medicine.id, delta: 1)
                            } label: {
                                Image(systemName: "plus.circle.fill")
                                    .font(.title2)
                            }
                            .buttonStyle(.borderless)
                        }
                    }

                    Section {
                        Button {
                            showingEdit = true
                        } label: {
                            Label("编辑这盒药", systemImage: "pencil")
                        }

                        Button(role: .destructive) {
                            showingDeleteConfirm = true
                        } label: {
                            Label("删除记录", systemImage: "trash")
                        }
                    }

                    Section {
                        Text("用药请以药品说明书和医生/药师指导为准。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .navigationTitle(medicine.name)
                .navigationBarTitleDisplayMode(.inline)
                .sheet(isPresented: $showingEdit) {
                    MedicineFormView(medicine: medicine, isNew: false)
                }
                .confirmationDialog("确定删除这条记录吗？", isPresented: $showingDeleteConfirm, titleVisibility: .visible) {
                    Button("删除", role: .destructive) {
                        store.delete(medicine)
                        dismiss()
                    }
                    Button("取消", role: .cancel) {}
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "tray")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("这条记录已经不存在了")
                        .foregroundStyle(.secondary)
                }
                .navigationTitle("药品详情")
            }
        }
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .multilineTextAlignment(.trailing)
        }
    }
}

/// 系统相机拍照（UIImagePickerController 包装）。
struct CameraImagePicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    var onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.allowsEditing = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let parent: CameraImagePicker

        init(parent: CameraImagePicker) {
            self.parent = parent
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage {
                parent.onImage(image)
            } else {
                parent.onCancel()
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.onCancel()
        }
    }
}
