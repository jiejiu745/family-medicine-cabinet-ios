import AVFoundation
import SwiftUI
import UIKit

struct BarcodeScannerView: View {
    let onScan: (String) -> Void
    let onCancel: () -> Void

    @State private var authorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var cameraError: String?

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                switch authorizationStatus {
                case .authorized:
                    if let cameraError {
                        messageView(title: "相机打不开", detail: cameraError)
                    } else {
                        CameraPreview(
                            onScan: onScan,
                            onError: { cameraError = $0 }
                        )
                        .ignoresSafeArea()

                        VStack {
                            Spacer()
                            RoundedRectangle(cornerRadius: 18)
                                .stroke(Color.white.opacity(0.9), lineWidth: 3)
                                .frame(width: 280, height: 180)
                            Text("把药盒上的条形码或二维码放进框里")
                                .font(.headline)
                                .foregroundStyle(.white)
                                .padding(.top, 18)
                            Text("扫到后会进入填写页面，第一次请确认药名和有效期。")
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.85))
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 32)
                                .padding(.top, 6)
                            Spacer()
                        }
                    }
                case .denied, .restricted:
                    messageView(
                        title: "没有相机权限",
                        detail: "请到 iPhone 的“设置 → 隐私与安全性 → 相机”里，允许家庭药箱使用相机。也可以先手动新增药品。"
                    )
                default:
                    VStack(spacing: 16) {
                        ProgressView()
                            .tint(.white)
                        Text("正在打开相机…")
                            .foregroundStyle(.white)
                    }
                }
            }
            .navigationTitle("扫码录入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", action: onCancel)
                }
            }
            .onAppear {
                authorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
                if authorizationStatus == .notDetermined {
                    AVCaptureDevice.requestAccess(for: .video) { granted in
                        DispatchQueue.main.async {
                            authorizationStatus = granted ? .authorized : .denied
                        }
                    }
                }
            }
        }
    }

    private func messageView(title: String, detail: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "camera.fill")
                .font(.system(size: 42))
                .foregroundStyle(.white.opacity(0.85))
            Text(title)
                .font(.title3.bold())
                .foregroundStyle(.white)
            Text(detail)
                .foregroundStyle(.white.opacity(0.85))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
    }
}

private struct CameraPreview: UIViewRepresentable {
    let onScan: (String) -> Void
    let onError: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onScan: onScan)
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.backgroundColor = .black

        let session = AVCaptureSession()
        context.coordinator.session = session

        guard let device = AVCaptureDevice.default(for: .video) else {
            DispatchQueue.main.async {
                onError("这台设备没有可用的相机。")
            }
            return view
        }

        do {
            let input = try AVCaptureDeviceInput(device: device)
            guard session.canAddInput(input) else {
                DispatchQueue.main.async {
                    onError("相机暂时不能使用，请稍后再试。")
                }
                return view
            }
            session.addInput(input)

            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else {
                DispatchQueue.main.async {
                    onError("这台设备不支持扫码识别。")
                }
                return view
            }
            session.addOutput(output)
            output.setMetadataObjectsDelegate(context.coordinator, queue: DispatchQueue.main)

            let wantedTypes: [AVMetadataObject.ObjectType] = [
                .ean8, .ean13, .upce,
                .code39, .code39Mod43, .code93, .code128,
                .interleaved2of5, .itf14,
                .qr, .dataMatrix, .pdf417, .aztec
            ]
            output.metadataObjectTypes = wantedTypes.filter {
                output.availableMetadataObjectTypes.contains($0)
            }

            view.previewLayer.session = session
            view.previewLayer.videoGravity = .resizeAspectFill

            DispatchQueue.global(qos: .userInitiated).async {
                session.startRunning()
            }
        } catch {
            DispatchQueue.main.async {
                onError("相机打开失败：\(error.localizedDescription)")
            }
        }

        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {
        uiView.previewLayer.frame = uiView.bounds
    }

    static func dismantleUIView(_ uiView: PreviewView, coordinator: Coordinator) {
        coordinator.session?.stopRunning()
    }

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        let onScan: (String) -> Void
        var session: AVCaptureSession?
        private var didScan = false

        init(onScan: @escaping (String) -> Void) {
            self.onScan = onScan
        }

        func metadataOutput(
            _ output: AVCaptureMetadataOutput,
            didOutput metadataObjects: [AVMetadataObject],
            from connection: AVCaptureConnection
        ) {
            guard !didScan,
                  let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
                  let value = object.stringValue,
                  !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return
            }

            didScan = true
            session?.stopRunning()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            onScan(value)
        }
    }
}

private final class PreviewView: UIView {
    override class var layerClass: AnyClass {
        AVCaptureVideoPreviewLayer.self
    }

    var previewLayer: AVCaptureVideoPreviewLayer {
        layer as! AVCaptureVideoPreviewLayer
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        previewLayer.frame = bounds
    }
}
