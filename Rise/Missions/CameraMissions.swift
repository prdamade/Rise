import SwiftUI
import AVFoundation
import Vision
import UIKit

// MARK: - Barcode / QR scanner

struct CodeScannerView: UIViewRepresentable {
    var onCode: (String) -> Void
    var onError: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        let session = AVCaptureSession()
        context.coordinator.session = session
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            DispatchQueue.main.async { onError("Camera unavailable. Check Settings › Rise › Camera.") }
            return v
        }
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        if session.canAddOutput(output) {
            session.addOutput(output)
            output.setMetadataObjectsDelegate(context.coordinator, queue: .main)
            let wanted: [AVMetadataObject.ObjectType] = [.qr, .ean8, .ean13, .upce, .code128, .code39, .code93, .pdf417, .dataMatrix, .aztec, .itf14]
            output.metadataObjectTypes = wanted.filter { output.availableMetadataObjectTypes.contains($0) }
        }
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspectFill
        DispatchQueue.global(qos: .userInitiated).async { session.startRunning() }
        return v
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}

    static func dismantleUIView(_ uiView: PreviewView, coordinator: Coordinator) {
        let s = coordinator.session
        DispatchQueue.global(qos: .userInitiated).async { s?.stopRunning() }
    }

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        var session: AVCaptureSession?
        let onCode: (String) -> Void
        private var last: (String, Date)?
        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject],
                            from connection: AVCaptureConnection) {
            guard let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
                  let value = obj.stringValue, !value.isEmpty else { return }
            if let l = last, l.0 == value, Date().timeIntervalSince(l.1) < 1.5 { return }
            last = (value, Date())
            onCode(value)
        }
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}

struct BarcodeMissionView: View {
    let config: MissionConfig
    let activity: () -> Void
    let complete: () -> Void
    @State private var feedback = "Scan the code you registered"
    @State private var error: String?
    @State private var done = false

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                CodeScannerView(onCode: check, onError: { error = $0 })
                RoundedRectangle(cornerRadius: 24)
                    .strokeBorder(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 3, dash: [14, 10]))
                    .padding(40)
            }
            .frame(height: 360)
            .clipShape(RoundedRectangle(cornerRadius: 28))
            .padding(.horizontal)
            Text(error ?? feedback)
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            if !config.isReady {
                Text("No code registered for this alarm. Use the backup mission below.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private func check(_ value: String) {
        activity()
        guard !done else { return }
        if value == config.codeValue {
            done = true
            complete()
        } else {
            Haptics.error()
            feedback = "That's a different code. Find the one you registered."
        }
    }
}

/// Sheet used in the editor to register a code.
struct RegisterCodeSheet: View {
    @Environment(\.dismiss) private var dismiss
    var onRegistered: (String) -> Void
    @State private var error: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                CodeScannerView(onCode: { v in
                    Haptics.success()
                    onRegistered(v)
                    dismiss()
                }, onError: { error = $0 })
                .clipShape(RoundedRectangle(cornerRadius: 24))
                .frame(height: 380)
                Text(error ?? "Point at a barcode or QR code somewhere away from your bed: a toothpaste box, a coffee bag, a code taped to the bathroom mirror.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Spacer()
            }
            .padding()
            .navigationTitle("Register a Code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

// MARK: - Photo

/// UIKit camera wrapper.
struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        p.delegate = context.coordinator
        return p
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ p: CameraPicker) { parent = p }
        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage { parent.onImage(img) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}

enum PhotoMatcher {
    /// Image similarity using Vision feature prints. Lower distance = more similar.
    static func distance(_ a: UIImage, _ b: UIImage) -> Float? {
        guard let fa = featurePrint(a), let fb = featurePrint(b) else { return nil }
        var d: Float = 0
        do { try fa.computeDistance(&d, to: fb) } catch { return nil }
        return d
    }

    private static func featurePrint(_ img: UIImage) -> VNFeaturePrintObservation? {
        guard let cg = img.cgImage else { return nil }
        let req = VNGenerateImageFeaturePrintRequest()
        let handler = VNImageRequestHandler(cgImage: cg, orientation: cgOrientation(img.imageOrientation))
        try? handler.perform([req])
        return req.results?.first
    }

    private static func cgOrientation(_ o: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch o {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }

    /// Distance needed to pass, by difficulty.
    static func threshold(_ d: Difficulty) -> Float { [0.80, 0.70, 0.60, 0.52][d.rawValue] }
}

struct PhotoMissionView: View {
    let config: MissionConfig
    let activity: () -> Void
    let complete: () -> Void
    @State private var showCamera = false
    @State private var checking = false
    @State private var message = "Take a photo of the same spot"
    @State private var lastScore: Int?

    private var reference: UIImage? { config.referenceImageID.flatMap(MissionPhotos.load) }

    var body: some View {
        VStack(spacing: 18) {
            if let ref = reference {
                Image(uiImage: ref)
                    .resizable()
                    .scaledToFill()
                    .frame(height: 300)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 26))
                    .overlay(alignment: .topLeading) {
                        Text("Target").font(.caption.bold()).padding(8)
                            .background(.ultraThinMaterial, in: Capsule()).padding(10)
                    }
                    .padding(.horizontal)
            } else {
                ContentUnavailableView("No reference photo", systemImage: "camera",
                                       description: Text("Use the backup mission below."))
            }
            Text(message).font(.title3.weight(.semibold)).multilineTextAlignment(.center).padding(.horizontal)
            if let s = lastScore {
                Text("Match: \(s)%").font(.subheadline).foregroundStyle(.secondary)
            }
            Button {
                activity()
                showCamera = true
            } label: {
                Label(checking ? "Checking…" : "Open Camera", systemImage: "camera.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.borderedProminent)
            .disabled(checking || reference == nil)
            .padding(.horizontal)
            Spacer()
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { img in check(img) }.ignoresSafeArea()
        }
    }

    private func check(_ img: UIImage) {
        guard let ref = reference else { return }
        checking = true
        message = "Comparing…"
        let threshold = PhotoMatcher.threshold(config.difficulty)
        Task.detached(priority: .userInitiated) {
            let d = PhotoMatcher.distance(img, ref)
            await MainActor.run {
                checking = false
                activity()
                guard let d else { message = "Couldn't read that photo. Try again."; return }
                // Show a friendly 0-100 score; 100 = identical.
                lastScore = max(0, min(100, Int((1 - d / 1.4) * 100)))
                if d <= threshold {
                    complete()
                } else {
                    Haptics.error()
                    message = "Doesn't match yet. Stand where you took the original and try again."
                }
            }
        }
    }
}
