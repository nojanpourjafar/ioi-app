import AVFoundation
import SwiftUI
import UIKit

/// The front camera and nothing else. There is deliberately no photo-library path.
final class SelfieCamera: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    enum State { case starting, ready, denied, unavailable }

    let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    // Everything below the session is only touched on this queue.
    private let queue = DispatchQueue(label: "selfie.camera")
    private var waiting: CheckedContinuation<Data?, Never>?
    private var stopped = false
    private var rotation: AVCaptureDevice.RotationCoordinator?

    func start() async -> State {
        #if targetEnvironment(simulator)
        // The simulator has no camera. `-camera denied` shows the denied screen.
        #if DEBUG
        if UserDefaults.standard.string(forKey: "camera") == "unavailable" { return .unavailable }
        #endif
        return UserDefaults.standard.string(forKey: "camera") == "denied" ? .denied : .ready
        #else
        queue.async { self.stopped = false }
        // Screen Time or a work profile: the app's page in Settings has no switch for it.
        if AVCaptureDevice.authorizationStatus(for: .video) == .restricted { return .unavailable }
        guard await AVCaptureDevice.requestAccess(for: .video) else { return .denied }
        return await withCheckedContinuation { done in
            queue.async {
                if self.session.inputs.isEmpty {
                    guard let front = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
                          let input = try? AVCaptureDeviceInput(device: front),
                          self.session.canAddInput(input), self.session.canAddOutput(self.output)
                    else { return done.resume(returning: .unavailable) }
                    self.session.beginConfiguration()
                    self.session.sessionPreset = .photo
                    self.session.addInput(input)
                    self.session.addOutput(self.output)
                    self.session.commitConfiguration()
                    self.rotation = AVCaptureDevice.RotationCoordinator(device: front, previewLayer: nil)
                }
                // Skipped while access was being asked for: leave the camera off.
                if !self.stopped { self.session.startRunning() }
                done.resume(returning: .ready)
            }
        }
        #endif
    }

    func stop() {
        queue.async {
            self.stopped = true
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    /// A JPEG without metadata, or nil when no photo could be taken.
    func capture() async -> Data? {
        #if targetEnvironment(simulator)
        let size = CGSize(width: 300, height: 400)
        let placeholder = UIGraphicsImageRenderer(size: size).image { context in
            UIColor.darkGray.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor.lightGray.setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 100, y: 90, width: 100, height: 100))
            context.cgContext.fillEllipse(in: CGRect(x: 40, y: 250, width: 220, height: 260))
        }
        return placeholder.pngData().flatMap(Self.scrubbed)
        #else
        let photo: Data? = await withCheckedContinuation { done in
            queue.async {
                // Without an active connection `capturePhoto` raises an exception.
                guard self.waiting == nil, self.session.isRunning,
                      let connection = self.output.connection(with: .video), connection.isActive, connection.isEnabled
                else { return done.resume(returning: nil) }
                // The app stays upright, but the phone may be held sideways.
                if let angle = self.rotation?.videoRotationAngleForHorizonLevelCapture,
                   connection.isVideoRotationAngleSupported(angle) {
                    connection.videoRotationAngle = angle
                }
                self.waiting = done
                self.output.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
            }
        }
        return photo.flatMap(Self.scrubbed)
        #endif
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto,
                     error: (any Error)?) {
        finish(error == nil ? photo.fileDataRepresentation() : nil)
    }

    /// Always called, unlike the one above: an interrupted capture must not leave the buttons off.
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
                     error: (any Error)?) {
        finish(nil)
    }

    private func finish(_ data: Data?) {
        queue.async {
            self.waiting?.resume(returning: data)
            self.waiting = nil
        }
    }

    /// Redraws the pixels, so no location, device or time metadata survives.
    private static func scrubbed(_ data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let scale = min(1, 1080 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.8) { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class Surface: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    }

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        if let layer = view.layer as? AVCaptureVideoPreviewLayer {
            layer.session = session
            layer.videoGravity = .resizeAspectFill
        }
        return view
    }

    func updateUIView(_ view: Surface, context: Context) {}
}
