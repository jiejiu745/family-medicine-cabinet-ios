import PhotosUI
import SwiftUI
import UIKit

/// 引导式拍照录入的结果：正面照片 + 合并后的识别信息。
struct GuidedCaptureResult {
    let frontImage: UIImage
    let frontPhotoData: Data?
    let info: RecognizedMedicineInfo
}

/// 两步引导：拍药盒正面 → 拍有效期（可跳过）→ 识别 → 回填表单。
/// 界面为本 App 自行设计；识别复用 MedicineTextRecognizer。
struct GuidedMedicineCaptureView: View {
    var onComplete: (GuidedCaptureResult) -> Void
    var onCancel: () -> Void

    private enum Step: Int {
        case front = 0
        case expiry = 1
        case recognizing = 2
    }

    private enum PickerKind {
        case camera
        case library
    }

    private struct PickerRequest: Identifiable {
        let id = UUID()
        let kind: PickerKind
        /// true 表示这次选的是有效期照片，false 表示药盒正面。
        let forExpiry: Bool
    }

    @State private var step: Step = .front
    @State private var frontImage: UIImage?
    @State private var activePicker: PickerRequest?
    @State private var nameDone = false
    @State private var expiryDone = false
    @State private var organizeDone = false
    /// 取消后让正在跑的识别回调失效，避免取消了还回填表单。
    @State private var cancelled = false

    var body: some View {
        VStack(spacing: 0) {
            header
            progressBar
                .padding(.horizontal, 20)
                .padding(.top, 14)

            switch step {
            case .front:
                captureStep(
                    title: "先拍药盒正面",
                    subtitle: "把药名完整放进画面里，字清楚、光线足，认得更准。",
                    systemImage: "pills",
                    hint: "不用拍条码，拍正面有药名的那一面就行。",
                    forExpiry: false,
                    showSkip: false
                )
            case .expiry:
                captureStep(
                    title: "再拍有效期",
                    subtitle: "有效期通常印在盒子侧面或底部，对准「有效期至」或「EXP」那行字。",
                    systemImage: "calendar.badge.clock",
                    hint: "找不到也可以跳过，之后在表单里手动补。",
                    forExpiry: true,
                    showSkip: true
                )
            case .recognizing:
                recognizingStep
            }
        }
        .background(Color(.systemBackground))
        .fullScreenCover(item: $activePicker) { request in
            pickerView(for: request)
                .ignoresSafeArea()
        }
    }

    // MARK: - 顶部与进度

    private var header: some View {
        HStack {
            Button("取消") {
                cancelled = true
                onCancel()
            }
            .font(.body.weight(.medium))
            Spacer()
            Text("拍照录入")
                .font(.headline)
            Spacer()
            // 占位，让标题居中。
            Text("取消")
                .font(.body.weight(.medium))
                .opacity(0)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
    }

    private var progressBar: some View {
        HStack(spacing: 6) {
            ForEach(0..<3, id: \.self) { index in
                Capsule()
                    .fill(index <= step.rawValue ? Color.teal : Color.secondary.opacity(0.25))
                    .frame(height: 4)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: step)
        .accessibilityLabel("第 \(step.rawValue + 1) 步，共 3 步")
    }

    // MARK: - 拍照步骤

    private func captureStep(
        title: String,
        subtitle: String,
        systemImage: String,
        hint: String,
        forExpiry: Bool,
        showSkip: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.title2.bold())
                .padding(.top, 22)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.top, 6)

            framePlaceholder(systemImage: systemImage)
                .padding(.top, 22)

            Label(hint, systemImage: "info.circle")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.top, 14)

            Spacer()

            VStack(spacing: 12) {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button {
                        activePicker = PickerRequest(kind: .camera, forExpiry: forExpiry)
                    } label: {
                        Label("拍照", systemImage: "camera.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.teal)
                }

                HStack(spacing: 12) {
                    Button {
                        activePicker = PickerRequest(kind: .library, forExpiry: forExpiry)
                    } label: {
                        Text("从相册选择")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.bordered)
                    .tint(.teal)

                    if showSkip {
                        Button {
                            if let frontImage {
                                startRecognition(front: frontImage, expiry: nil)
                            }
                        } label: {
                            Text("跳过")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                        }
                        .buttonStyle(.bordered)
                        .tint(.secondary)
                    }
                }
            }
            .padding(.bottom, 24)
        }
        .padding(.horizontal, 20)
    }

    private func framePlaceholder(systemImage: String) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20)
                .fill(Color.secondary.opacity(0.08))
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(
                    Color.teal.opacity(0.7),
                    style: StrokeStyle(lineWidth: 2, dash: [8, 6])
                )
            VStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.system(size: 40))
                    .foregroundStyle(.teal)
                Text("把药盒放进这个框里拍")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(height: 240)
    }

    // MARK: - 识别步骤

    private var recognizingStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("正在识别")
                .font(.title2.bold())
                .padding(.top, 22)
            Text("稍等几秒，识别完会自动填回表单。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.top, 6)

            if let frontImage {
                Image(uiImage: frontImage)
                    .resizable()
                    .scaledToFill()
                    .frame(height: 240)
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    .padding(.top, 22)
            }

            VStack(spacing: 0) {
                progressRow(title: "识别药品名称和规格", done: nameDone)
                Divider()
                progressRow(title: "读取有效期", done: expiryDone)
                Divider()
                progressRow(title: "整理药品信息", done: organizeDone)
            }
            .padding(.horizontal, 16)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color.secondary.opacity(0.08))
            )
            .padding(.top, 22)

            Spacer()
        }
        .padding(.horizontal, 20)
    }

    private func progressRow(title: String, done: Bool) -> some View {
        HStack(spacing: 12) {
            if done {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.teal)
                    .font(.title3)
            } else {
                ProgressView()
                    .frame(width: 22, height: 22)
            }
            Text(title)
                .foregroundStyle(done ? Color.primary : Color.secondary)
            Spacer()
        }
        .padding(.vertical, 14)
        .animation(.easeInOut(duration: 0.2), value: done)
    }

    // MARK: - 相机 / 相册

    @ViewBuilder
    private func pickerView(for request: PickerRequest) -> some View {
        switch request.kind {
        case .camera:
            CameraImagePicker(
                onImage: { image in handlePicked(image, forExpiry: request.forExpiry) },
                onCancel: { activePicker = nil }
            )
        case .library:
            PhotoLibraryPicker(
                onImage: { image in handlePicked(image, forExpiry: request.forExpiry) },
                onCancel: { activePicker = nil }
            )
        }
    }

    private func handlePicked(_ image: UIImage, forExpiry: Bool) {
        activePicker = nil
        if forExpiry {
            if let frontImage {
                startRecognition(front: frontImage, expiry: image)
            }
        } else {
            frontImage = image
            step = .expiry
        }
    }

    // MARK: - 识别与合并

    private func startRecognition(front: UIImage, expiry expiryImage: UIImage?) {
        step = .recognizing
        nameDone = false
        expiryDone = false
        organizeDone = false

        MedicineTextRecognizer.recognize(image: front) { frontInfo in
            guard !cancelled else { return }
            nameDone = true

            let finish: (RecognizedExpiry?) -> Void = { expiry in
                guard !cancelled else { return }
                expiryDone = true
                var merged = RecognizedMedicineInfo()
                merged.name = frontInfo.name
                merged.specification = frontInfo.specification
                // 有效期照片优先；没拍或没认出来时，用正面图识别到的兜底。
                merged.expiry = expiry ?? frontInfo.expiry

                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    guard !cancelled else { return }
                    organizeDone = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        guard !cancelled else { return }
                        onComplete(
                            GuidedCaptureResult(
                                frontImage: front,
                                frontPhotoData: front.jpegData(compressionQuality: 0.85),
                                info: merged
                            )
                        )
                    }
                }
            }

            if let expiryImage {
                MedicineTextRecognizer.recognize(image: expiryImage) { expiryInfo in
                    finish(expiryInfo.expiry)
                }
            } else {
                finish(nil)
            }
        }
    }
}

/// 系统相册选图（PHPicker 包装），可在 sheet 里以 fullScreenCover 弹出。
struct PhotoLibraryPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    var onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = 1
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        private let parent: PhotoLibraryPicker

        init(parent: PhotoLibraryPicker) {
            self.parent = parent
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            guard let provider = results.first?.itemProvider,
                  provider.canLoadObject(ofClass: UIImage.self) else {
                parent.onCancel()
                return
            }
            provider.loadObject(ofClass: UIImage.self) { [parent] object, _ in
                DispatchQueue.main.async {
                    if let image = object as? UIImage {
                        parent.onImage(image)
                    } else {
                        parent.onCancel()
                    }
                }
            }
        }
    }
}
