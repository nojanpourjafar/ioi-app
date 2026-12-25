import AVFoundation
import SwiftUI
import UIKit

/// Writes the recap to a silent 1080 x 1920, 30 fps H.264 file, or its last frame to a PNG.
/// It takes only a `RecapScript`, which cannot hold a selfie, contact or heart rate.
enum RecapExporter {
    static let width = 1080, height = 1920, framesPerSecond = 30

    struct Failure: Error {
        var reason: String
    }

    private static let folder = FileManager.default.temporaryDirectory
        .appending(path: "recap-export", directoryHint: .isDirectory)

    /// Call once the share sheet is done. Each export also overwrites the one before it.
    static func removeFiles() {
        try? FileManager.default.removeItem(at: folder)
    }

    /// Renders and encodes. Cancel the surrounding task to stop; nothing is left behind.
    /// If it throws for any other reason, offer `stillImage` instead.
    /// `progress` runs from 0 to 1 as frames are written.
    @MainActor
    static func video(_ script: RecapScript, progress: @MainActor (Double) -> Void = { _ in }) async throws -> URL {
        do {
            return try await encode(script, progress: progress)
        } catch where !(error is CancellationError) {
            // Leaving the app breaks the video encoder, so try once more when it is back.
            while UIApplication.shared.applicationState == .background {
                try await Task.sleep(for: .milliseconds(200))
            }
            return try await encode(script, progress: progress)
        }
    }

    @MainActor
    private static func encode(_ script: RecapScript, progress: @MainActor (Double) -> Void) async throws -> URL {
        let url = try freshFile("IOI recap.mp4")
        let renderer = makeRenderer(script, at: 0)
        do {
            let movie = try Movie(url: url)
            let count = Int((script.total * Double(framesPerSecond)).rounded())
            do {
                var still: CGImage?
                for index in 0..<count {
                    try Task.checkCancellation()
                    // The last frame is the settled card, the same picture as the still.
                    let t = index == count - 1 ? script.total : Double(index) / Double(framesPerSecond)
                    // ImageRenderer is main-actor only; encoding happens on the movie's actor.
                    // Nothing moves once the card has settled, so that picture is drawn once.
                    let image = try still ?? autoreleasepool {
                        renderer.content = view(script, at: t)
                        return try rendered(renderer)
                    }
                    if t >= script.settled { still = image }
                    try await movie.append(image, frame: index)
                    progress(Double(index + 1) / Double(count))
                    await Task.yield()
                }
                try await movie.finish(frames: count)
            } catch {
                await movie.cancel()
                throw error
            }
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        return url
    }

    @MainActor
    static func stillImage(_ script: RecapScript) throws -> URL {
        let url = try freshFile("IOI recap.png")
        let image = try rendered(makeRenderer(script, at: script.total))
        guard let data = UIImage(cgImage: image).pngData() else { throw Failure(reason: "PNG encoding") }
        try data.write(to: url, options: .atomic)
        return url
    }

    @MainActor
    private static func view(_ script: RecapScript, at t: Double) -> RecapFrameView {
        RecapFrameView(state: script.frame(at: t, exporting: true))
    }

    @MainActor
    private static func makeRenderer(_ script: RecapScript, at t: Double) -> ImageRenderer<RecapFrameView> {
        let renderer = ImageRenderer(content: view(script, at: t))
        renderer.proposedSize = ProposedViewSize(width: CGFloat(width), height: CGFloat(height))
        renderer.scale = 1
        renderer.isOpaque = true
        return renderer
    }

    @MainActor
    private static func rendered(_ renderer: ImageRenderer<RecapFrameView>) throws -> CGImage {
        guard let image = renderer.cgImage else { throw Failure(reason: "frame rendering") }
        return image
    }

    private static func freshFile(_ name: String) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: name)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        return url
    }
}

/// The asset writer, kept off the main actor.
private actor Movie {
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor

    init(url: URL) throws {
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: RecapExporter.width,
            AVVideoHeightKey: RecapExporter.height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ])
        input.expectsMediaDataInRealTime = false
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: RecapExporter.width,
            kCVPixelBufferHeightKey as String: RecapExporter.height,
        ])
        guard writer.canAdd(input) else { throw RecapExporter.Failure(reason: "video settings") }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? RecapExporter.Failure(reason: "start") }
        writer.startSession(atSourceTime: .zero)
    }

    func append(_ image: CGImage, frame: Int) async throws {
        while !input.isReadyForMoreMediaData {
            guard writer.status == .writing else { throw writer.error ?? RecapExporter.Failure(reason: "writing") }
            try await Task.sleep(for: .milliseconds(5))
        }
        guard let pool = adaptor.pixelBufferPool else { throw RecapExporter.Failure(reason: "no buffer pool") }
        var made: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
        guard let buffer = made else { throw RecapExporter.Failure(reason: "no pixel buffer") }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        // The colour space players will read the file with. CGColorSpace.itur_709 has a different curve.
        let tags = [kCVImageBufferColorPrimariesKey: kCVImageBufferColorPrimaries_ITU_R_709_2,
                    kCVImageBufferTransferFunctionKey: kCVImageBufferTransferFunction_ITU_R_709_2,
                    kCVImageBufferYCbCrMatrixKey: kCVImageBufferYCbCrMatrix_ITU_R_709_2] as CFDictionary
        guard let space = CVImageBufferCreateColorSpaceFromAttachments(tags)?.takeRetainedValue(),
              let context = CGContext(
                data: CVPixelBufferGetBaseAddress(buffer),
                width: RecapExporter.width, height: RecapExporter.height, bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { throw RecapExporter.Failure(reason: "no drawing context") }
        context.draw(image, in: CGRect(x: 0, y: 0, width: RecapExporter.width, height: RecapExporter.height))
        guard adaptor.append(buffer, withPresentationTime: time(frame)) else {
            throw writer.error ?? RecapExporter.Failure(reason: "append")
        }
    }

    func finish(frames: Int) async throws {
        input.markAsFinished()
        writer.endSession(atSourceTime: time(frames))
        await withCheckedContinuation { done in
            writer.finishWriting { done.resume() }
        }
        guard writer.status == .completed else { throw writer.error ?? RecapExporter.Failure(reason: "finish") }
    }

    func cancel() {
        if writer.status == .writing { writer.cancelWriting() }
    }

    private func time(_ frame: Int) -> CMTime {
        CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(RecapExporter.framesPerSecond))
    }
}
