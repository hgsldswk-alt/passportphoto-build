import AVFoundation
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct CameraPicker: View {
    let done: (Result<Data, Error>?) -> Void

    @StateObject private var camera = PhotoCamera()
    @State private var takingPhoto = false
    static var available: Bool { AVCaptureDevice.default(for: .video) != nil }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreview(session: self.camera.session).ignoresSafeArea().accessibilityHidden(true)
            VStack {
                HStack {
                    Button { self.done(nil) } label: {
                        Image(systemName: "xmark").font(.headline).frame(width: 48, height: 48)
                            .background(.black.opacity(0.6), in: Circle()).contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L.t("nav.cancel"))
                    .accessibilityIdentifier("camera.cancel")
                    Spacer()
                }
                Spacer()
                RoundedRectangle(cornerRadius: 60)
                    .strokeBorder(.white.opacity(0.75), style: StrokeStyle(lineWidth: 1.5, dash: [6, 6]))
                    .frame(width: 177, height: 234)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
                Spacer()
                Button {
                    self.takingPhoto = true
                    self.camera.capture { result in self.done(result) }
                } label: {
                    Circle().fill(.white)
                        .frame(width: 59, height: 59).padding(6)
                        .overlay { Circle().strokeBorder(.white.opacity(0.9), lineWidth: 2) }
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(self.takingPhoto || !self.camera.ready)
                .accessibilityLabel(L.t("camera.take"))
                .accessibilityIdentifier("camera.take")
            }
            .padding(18)
            .foregroundStyle(.white)
        }
        .onAppear {
            self.camera.start {
                self.done(.failure(PhotoIssue.camera))
            }
        }
        .onDisappear { self.camera.stop() }
    }
}

private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class Surface: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { self.layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.preview.session = self.session
        view.preview.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ view: Surface, context: Context) {
        if let connection = view.preview.connection, connection.isVideoRotationAngleSupported(90),
           connection.videoRotationAngle != 90 {
            connection.videoRotationAngle = 90
        }
    }
}

private final class PhotoCamera: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate {
    let session = AVCaptureSession()
    @Published private(set) var ready = false

    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "PassportPhoto.Camera")
    private var completion: ((Result<Data, Error>) -> Void)?

    func start(onFailure: @escaping () -> Void) {
        self.queue.async {
            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
                        ?? AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device),
                  self.session.canAddInput(input), self.session.canAddOutput(self.output) else {
                DispatchQueue.main.async { onFailure() }
                return
            }
            self.session.beginConfiguration()
            self.session.sessionPreset = .photo
            self.session.addInput(input)
            self.session.addOutput(self.output)
            self.session.commitConfiguration()
            self.session.startRunning()
            let running = self.session.isRunning
            DispatchQueue.main.async {
                self.ready = running
                if !running { onFailure() }
            }
        }
    }

    func capture(done: @escaping (Result<Data, Error>) -> Void) {
        self.completion = done
        self.queue.async {
            let connection = self.output.connection(with: .video)
            if connection?.isVideoRotationAngleSupported(90) == true { connection?.videoRotationAngle = 90 }
            let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
            self.output.capturePhoto(with: settings, delegate: self)
        }
    }

    func stop() {
        self.completion = nil
        self.queue.async {
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let data = photo.fileDataRepresentation()
        DispatchQueue.main.async {
            if let data, error == nil { self.completion?(.success(data)) }
            else { self.completion?(.failure(error ?? PhotoIssue.camera)) }
            self.completion = nil
        }
    }
}

struct ExportDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.jpeg, .png, .heic, .heif, .pdf, .image]
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw PhotoIssue.unreadable }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: self.data)
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: self.items, applicationActivities: nil)
    }
    func updateUIViewController(_ view: UIActivityViewController, context: Context) {}
}
