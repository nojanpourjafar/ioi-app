import AVFoundation
import SwiftUI
import UIKit
import XCTest
@testable import IOIApp

@MainActor
final class RecapExportTests: XCTestCase {
    func testVideoWithoutApproaches() async throws {
        // 8.0 s; the card is off-white.
        try await checkVideo(RecapDays.oneQuiet, seconds: 8, card: [236, 241, 240])
    }

    func testVideoWithAnApproach() async throws {
        // 8.3 s is 249 frames; the card is orange.
        try await checkVideo(RecapDays.one, seconds: 8.3, card: [255, 122, 69])
    }

    func testStillImageIsTheEndCard() throws {
        let url = try RecapExporter.stillImage(RecapDays.script(RecapDays.three))
        let image = try XCTUnwrap(UIImage(contentsOfFile: url.path)?.cgImage)
        XCTAssertEqual(image.width, 1080)
        XCTAssertEqual(image.height, 1920)
        assertCorner(of: image, is: [255, 122, 69])
        attach(image, "recap-3-still")
        RecapExporter.removeFiles()
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testCancelledExportLeavesNothing() async throws {
        let script = try RecapDays.script(RecapDays.ten)
        let export = Task { try await RecapExporter.video(script) }
        export.cancel()
        do {
            _ = try await export.value
            XCTFail("expected cancellation")
        } catch is CancellationError {}
        let folder = FileManager.default.temporaryDirectory.appending(path: "recap-export")
        XCTAssertEqual((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [], [])
    }

    /// The times of design/shots/recap-sheet.png, for side-by-side comparison.
    func testScreenshots() throws {
        let sheet: [(String, [RecapDays.Sample], [Double])] = [
            ("1", RecapDays.one, [3.18, 1.75, 4.7, 8.3]),
            ("1i", RecapDays.oneQuiet, [2.82, 3.8, 8]),
            ("3", RecapDays.three, [0.5, 1.2, 2.82, 4.98, 7.68, 3.55, 9.2, 9.7, 12.8]),
            ("10", RecapDays.ten, [2.13, 2.83, 3.79, 4.58, 10.4, 14]),
            ("quiet", RecapDays.quiet, [4.62, 7.4, 11]),
        ]
        for (name, day, times) in sheet {
            let script = try RecapDays.script(day)
            for t in times {
                // As the player lays it out on a 393 x 852 screen.
                let renderer = ImageRenderer(content: RecapFrameView(state: script.frame(at: t), top: 44,
                                                                     selfies: selfies(script))
                    .frame(width: 393, height: 852))
                renderer.scale = 2
                attach(try XCTUnwrap(renderer.cgImage), "recap-\(name)-\(String(format: "%05.2f", t))")
            }
        }
    }

    /// The end card on an iPhone SE, above its buttons, with the longest display name.
    func testSmallPhoneAndLongNameScreenshot() throws {
        let script = try XCTUnwrap(RecapScript(
            entries: [RecapEntry(id: "a", occurredAt: 20811 * 86400 + 67_200, utcOffset: 0,
                                 approached: true, late: false)],
            date: "Wed 30 Sep", name: String(repeating: "W", count: 24)))
        let renderer = ImageRenderer(content: RecapFrameView(state: script.frame(at: script.total),
                                                             top: 44, foot: 164)
            .frame(width: 375, height: 667))
        renderer.scale = 2
        attach(try XCTUnwrap(renderer.cgImage), "recap-se-long-name")
    }

    /// A plain block where the person's own photo goes.
    private func selfies(_ script: RecapScript) -> [String: Image] {
        let block = UIGraphicsImageRenderer(size: CGSize(width: 120, height: 150)).image { context in
            UIColor.darkGray.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 120, height: 150))
        }
        return Dictionary(uniqueKeysWithValues: script.beats.map { ($0.id, Image(uiImage: block)) })
    }

    private func checkVideo(_ day: [RecapDays.Sample], seconds: Double, card: [Int]) async throws {
        var reported: [Double] = []
        let url = try await RecapExporter.video(RecapDays.script(day)) { reported.append($0) }
        // Far fewer than the 240 or so frames: each one redraws the screen.
        XCTAssertLessThan(reported.count, 40)
        XCTAssertEqual(reported.last, 1)
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        XCTAssertEqual(duration.seconds, seconds, accuracy: 0.05)
        let video = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(video.first)
        let (size, rate, formats) = try await track.load(.naturalSize, .nominalFrameRate, .formatDescriptions)
        XCTAssertEqual(size, CGSize(width: 1080, height: 1920))
        XCTAssertEqual(rate, 30, accuracy: 0.01)
        XCTAssertEqual(formats.first?.mediaSubType, .h264)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(audio.count, 1)
        // The tune runs as long as the picture; AAC is allowed a little padding.
        let sound = try await XCTUnwrap(audio.first).load(.timeRange)
        XCTAssertEqual(sound.duration.seconds, seconds, accuracy: 0.05)
        let peak = try peak(of: XCTUnwrap(audio.first), in: asset)
        // The tune peaks between 6000 and 20000 before it is encoded.
        XCTAssertGreaterThan(peak, 3_000, "the sound track is silent")
        let picture = try await track.load(.timeRange)
        XCTAssertEqual(picture.duration.seconds, seconds, accuracy: 0.001)

        let generator = AVAssetImageGenerator(asset: asset)
        let last = try await generator.image(at: CMTime(seconds: seconds - 0.1, preferredTimescale: 600)).image
        assertCorner(of: last, is: card)
        attach(last, "recap-video-last-\(seconds)")
    }

    /// The loudest sample of the track, decoded to 16 bits.
    private func peak(of track: AVAssetTrack, in asset: AVAsset) throws -> Int {
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ])
        reader.add(output)
        XCTAssertTrue(reader.startReading())
        var peak = 0
        while let buffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            var samples = [Int16](repeating: 0, count: CMBlockBufferGetDataLength(block) / 2)
            samples.withUnsafeMutableBytes {
                _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!)
            }
            peak = samples.reduce(peak) { max($0, abs(Int($1))) }
        }
        XCTAssertEqual(reader.status, .completed)
        return peak
    }

    private func assertCorner(of image: CGImage, is expected: [Int],
                              file: StaticString = #filePath, line: UInt = #line) {
        var pixel = [UInt8](repeating: 0, count: 4)
        let corner = image.cropping(to: CGRect(x: 8, y: 8, width: 1, height: 1))
        pixel.withUnsafeMutableBytes { bytes in
            let context = CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                                    bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            if let corner { context?.draw(corner, in: CGRect(x: 0, y: 0, width: 1, height: 1)) }
        }
        for (got, want) in zip(pixel, expected) {
            // Loose enough for H.264 and colour conversion.
            XCTAssertEqual(Double(got), Double(want), accuracy: 6, file: file, line: line)
        }
    }

    private func attach(_ image: CGImage, _ name: String) {
        let attachment = XCTAttachment(image: UIImage(cgImage: image))
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
