import AVFoundation
import SwiftUI
import UIKit

/// 扫码页：相机常开，结果以浮层展示，不跳转、不关闭，支持连续扫码与就地改格位。
struct ScannerView: View {
    @EnvironmentObject private var store: PartStore
    @Environment(\.dismiss) private var dismiss

    @State private var hit: ScanHit?
    @State private var moving = false
    @State private var slotText = ""
    @State private var toast: String?

    var body: some View {
        ZStack(alignment: .bottom) {
            QRCameraView { code in
                Task { await handle(code) }
            }
            .ignoresSafeArea()

            VStack {
                topBar
                Spacer()
            }

            if let hit {
                resultCard(hit)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 26)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if let toast {
                Text(toast)
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.bottom, 210)
                    .transition(.opacity)
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: hit?.id)
    }

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .padding(10)
                    .background(.ultraThinMaterial, in: Circle())
            }

            Spacer()

            Text("对准盒子二维码，可连续扫")
                .font(.caption)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(.ultraThinMaterial, in: Capsule())

            Spacer()

            Color.clear.frame(width: 36, height: 36)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
    }

    private func resultCard(_ hit: ScanHit) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if !hit.message.isEmpty {
                Text(hit.message)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.orange)
            }

            if hit.matches.isEmpty {
                Text("二维码内容：\(hit.code)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(hit.matches.prefix(6)) { part in
                    HStack(alignment: .center, spacing: 10) {
                        Text("第 \(part.slotNumber) 格")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.cyan)
                            .frame(width: 62, alignment: .leading)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(part.name)
                                .font(.subheadline.weight(.semibold))
                            HStack(spacing: 8) {
                                if !part.spec.isEmpty {
                                    Text(part.spec)
                                }
                                if part.qty > 0 {
                                    Text("×\(part.qty)")
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Button {
                            Task { await store.lightSlots([part.slot]) }
                        } label: {
                            Image(systemName: "lightbulb.fill")
                                .font(.footnote)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }

            if moving {
                HStack(spacing: 8) {
                    TextField("新格位号", text: $slotText)
                        .keyboardType(.numberPad)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 110)

                    Button("确认") { Task { await commit(hit) } }
                        .buttonStyle(.borderedProminent)

                    Button("取消") {
                        moving = false
                        slotText = ""
                    }
                    .buttonStyle(.bordered)
                }
            } else if !hit.matches.isEmpty {
                HStack {
                    Button("改到其他格") {
                        moving = true
                        slotText = "\(hit.matches.first?.slotNumber ?? 1)"
                    }
                    .buttonStyle(.bordered)

                    Spacer()

                    Button("关闭") {
                        withAnimation { self.hit = nil }
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .task(id: hit.id) {
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            guard !moving else { return }
            withAnimation { self.hit = nil }
        }
    }

    private func handle(_ code: String) async {
        guard !moving else { return }
        let result = await store.scan(code)
        withAnimation {
            hit = result
            slotText = ""
        }
    }

    private func commit(_ hit: ScanHit) async {
        guard let n = Int(slotText), n >= 1, n <= store.slotsTotal else {
            toast = "请输入 1–\(store.slotsTotal) 之间的格位号"
            return
        }
        await store.move(hit.matches, toSlot: n - 1)
        moving = false
        withAnimation { self.hit = nil }

        toast = "已移到第 \(n) 格"
        try? await Task.sleep(nanoseconds: 1_800_000_000)
        toast = nil
    }
}

// MARK: - 相机

struct QRCameraView: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    func makeUIViewController(context: Context) -> QRCameraController {
        let controller = QRCameraController()
        controller.onCode = onCode
        return controller
    }

    func updateUIViewController(_ uiViewController: QRCameraController, context: Context) {
        uiViewController.onCode = onCode
    }
}

final class QRCameraController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCode: ((String) -> Void)?

    private let session = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var lastCode = ""
    private var lastTime = Date.distantPast

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        configure()
    }

    private func configure() {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            return
        }
        session.addInput(input)

        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.frame = view.bounds
        layer.videoGravity = .resizeAspectFill
        view.layer.addSublayer(layer)
        previewLayer = layer

        addReticle()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.session.startRunning()
        }
    }

    private func addReticle() {
        let size: CGFloat = 240
        let rect = UIView(frame: .zero)
        rect.translatesAutoresizingMaskIntoConstraints = false
        rect.layer.borderColor = UIColor.cyan.withAlphaComponent(0.9).cgColor
        rect.layer.borderWidth = 2
        rect.layer.cornerRadius = 18
        rect.isUserInteractionEnabled = false
        view.addSubview(rect)

        NSLayoutConstraint.activate([
            rect.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            rect.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -40),
            rect.widthAnchor.constraint(equalToConstant: size),
            rect.heightAnchor.constraint(equalToConstant: size)
        ])
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        session.stopRunning()
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput,
                        didOutput metadataObjects: [AVMetadataObject],
                        from connection: AVCaptureConnection) {
        guard let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              object.type == .qr,
              let value = object.stringValue else { return }

        // 同一个码 3 秒内只上报一次，方便连续扫不同的盒子
        let now = Date()
        if value == lastCode && now.timeIntervalSince(lastTime) < 3 { return }
        lastCode = value
        lastTime = now

        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onCode?(value)
    }
}
