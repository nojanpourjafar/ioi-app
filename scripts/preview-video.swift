// Turns a simulator recording into the App Store preview, a looping GIF for the README and a few stills.
// Usage: preview-video RECORDING MARKS START OUTPUT_FOLDER
// MARKS is written by UITests/AppPreview.swift; START is when the recording began, in seconds since 1970.
import AVFoundation
import CoreImage
import ImageIO
import UniformTypeIdentifiers

// MARK: - Cutting (no imports, so it can be checked anywhere)

/// A stretch of the recording to keep, in seconds from its first frame.
struct Clip { var from, to: Double }

func length(_ clips: [Clip]) -> Double { clips.reduce(0) { $0 + $1.to - $1.from } }

/// The recording time shown `t` seconds into the video.
func source(_ t: Double, _ clips: [Clip]) -> Double {
    var left = t
    for clip in clips {
        if left < clip.to - clip.from { return clip.from + left }
        left -= clip.to - clip.from
    }
    return clips[clips.count - 1].to
}

/// Where a moment of the recording lands in the video. A moment that was cut lands on the cut.
func output(_ s: Double, _ clips: [Clip]) -> Double {
    var before = 0.0
    for clip in clips {
        if s < clip.to { return before + max(0, s - clip.from) }
        before += clip.to - clip.from
    }
    return before
}

/// The share of samples that differ by more than video noise.
func changed(_ a: [UInt8], _ b: [UInt8]) -> Double {
    var n = 0
    for i in a.indices where abs(Int(a[i]) - Int(b[i])) > 24 { n += 1 }
    return Double(n) / Double(max(1, a.count))
}

/// From the start to the press that answers, then from the screen after the skipped questions to the end.
func plan(start: Double, answered: Double, resumed: Double, end: Double) -> [Clip]? {
    guard start >= 0, start < answered, answered < resumed, resumed < end else { return nil }
    // The press stays in, and the screen after the last question has finished sliding in.
    return [Clip(from: start, to: answered + 0.15), Clip(from: resumed + 0.35, to: end)]
}

/// Shortens each stretch where nothing on screen moves to `still` seconds, from its middle.
/// `moves` are the times the screen changed, in order.
func tighten(_ clips: [Clip], moves: [Double], still: Double) -> [Clip] {
    clips.flatMap { clip -> [Clip] in
        var made: [Clip] = [], from = clip.from, last = clip.from
        for move in moves.filter({ $0 > clip.from && $0 < clip.to }) + [clip.to] {
            if move - last > still {
                made.append(Clip(from: from, to: last + still / 2))
                from = move - still / 2
            }
            last = move
        }
        return made + [Clip(from: from, to: clip.to)]
    }
}

func selfCheck() {
    let clips = plan(start: 1, answered: 5, resumed: 9, end: 20)!
    precondition(abs(length(clips) - (4.15 + 10.65)) < 1e-9)
    precondition(source(0, clips) == 1 && abs(source(4.2, clips) - 9.4) < 1e-9 && source(99, clips) == 20)
    precondition(output(0, clips) == 0 && output(3, clips) == 2 && abs(output(7, clips) - 4.15) < 1e-9)
    precondition(abs(output(source(10, clips), clips) - 10) < 1e-9)
    precondition(plan(start: 1, answered: 9, resumed: 5, end: 20) == nil)
    let tight = tighten([Clip(from: 0, to: 10)], moves: [1, 2, 8], still: 2)
    precondition(tight.count == 2 && tight[0].to == 3 && tight[1].from == 7 && length(tight) == 6)
    precondition(length(tighten(clips, moves: [], still: 99)) == length(clips))
    precondition(changed([0, 0, 0, 0], [0, 10, 200, 0]) == 0.25)
}

// MARK: - Video

/// iPhone 6.3" and 6.9" take the same size.
/// https://developer.apple.com/help/app-store-connect/reference/app-information/app-preview-specifications/
let width = 886, height = 1920, fps = 30
let gifWidth = 320, gifHeight = 694, gifStep = 0.08

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ text: String) { description = text }
}

/// The recording's frames in order. `frame(at:)` must be asked for times that never go back.
final class Recording {
    private let reader: AVAssetReader
    private let out: AVAssetReaderTrackOutput
    private var first: Double?
    private var current: CVPixelBuffer?
    private var next: (time: Double, pixels: CVPixelBuffer)?

    init(_ url: URL) async throws {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw Failure("no video in \(url.path)")
        }
        reader = try AVAssetReader(asset: asset)
        out = AVAssetReaderTrackOutput(track: track, outputSettings:
            [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        reader.add(out)
        guard reader.startReading() else { throw Failure("cannot read \(url.path): \(String(describing: reader.error))") }
        next = read()
        current = next?.pixels
    }

    private func read() -> (time: Double, pixels: CVPixelBuffer)? {
        while let sample = out.copyNextSampleBuffer() {
            guard let pixels = CMSampleBufferGetImageBuffer(sample) else { continue }
            let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            if first == nil { first = time }
            return (time - first!, pixels)
        }
        return nil
    }

    /// The newest frame at or before `time`. The recorder writes none while nothing moves,
    /// so the last one stays good after the end.
    func frame(at time: Double) throws -> CVPixelBuffer {
        while let frame = next, frame.time <= time {
            current = frame.pixels
            next = read()
        }
        if reader.status == .failed { throw Failure("reading stopped: \(String(describing: reader.error))") }
        guard let current else { throw Failure("the recording has no frames") }
        return current
    }

    /// The first moment from `time` on when the screen changes by more than a ticking number.
    func change(after time: Double, within: Double = 5) throws -> Double {
        let before = samples(try frame(at: time))
        while let frame = next, frame.time <= time + within {
            current = frame.pixels
            next = read()
            if changed(before, samples(frame.pixels)) > 0.02 { return frame.time }
        }
        throw Failure("the screen did not change within \(within) s of \(time) s; are the marks and the recording in step?")
    }
}

/// When the screen changed, leaving out the countdown on the Undo button and video noise.
func moves(in recording: Recording, from: Double, to: Double) throws -> [Double] {
    var times: [Double] = []
    var last = samples(try recording.frame(at: from))
    for n in 1...max(1, Int((to - from) * 10)) {
        let time = from + Double(n) / 10
        let now = samples(try recording.frame(at: time))
        if changed(last, now) > 0.002 {
            times.append(time)
            last = now
        }
    }
    return times
}

/// The green channel of every eighth pixel each way.
func samples(_ pixels: CVPixelBuffer) -> [UInt8] {
    CVPixelBufferLockBaseAddress(pixels, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
    let base = CVPixelBufferGetBaseAddress(pixels)!.assumingMemoryBound(to: UInt8.self)
    let row = CVPixelBufferGetBytesPerRow(pixels)
    var values: [UInt8] = []
    for y in stride(from: 0, to: CVPixelBufferGetHeight(pixels), by: 8) {
        for x in stride(from: 0, to: CVPixelBufferGetWidth(pixels), by: 8) { values.append(base[y * row + x * 4 + 1]) }
    }
    return values
}

let context = CIContext()
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

/// Fills the given size and trims what sticks out: a few pixels for an iPhone 17 recording.
func fitted(_ pixels: CVPixelBuffer, _ w: Int, _ h: Int) -> CIImage {
    let image = CIImage(cvPixelBuffer: pixels)
    let scale = max(Double(w) / image.extent.width, Double(h) / image.extent.height)
    let scaled = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    let x = ((scaled.extent.width - Double(w)) / 2).rounded(), y = ((scaled.extent.height - Double(h)) / 2).rounded()
    return scaled.transformed(by: CGAffineTransform(translationX: -x, y: -y))
        .cropped(to: CGRect(x: 0, y: 0, width: w, height: h))
}

/// A silent stereo track: App Store Connect expects sound to be there.
func silence(at frame: Int, count: Int) throws -> CMSampleBuffer {
    var format = AudioStreamBasicDescription(
        mSampleRate: 48000, mFormatID: kAudioFormatLinearPCM,
        mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
        mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 2,
        mBitsPerChannel: 16, mReserved: 0)
    var description: CMAudioFormatDescription?
    var block: CMBlockBuffer?
    var sample: CMSampleBuffer?
    CMAudioFormatDescriptionCreate(allocator: nil, asbd: &format, layoutSize: 0, layout: nil, magicCookieSize: 0,
                                   magicCookie: nil, extensions: nil, formatDescriptionOut: &description)
    CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: count * 4, blockAllocator: nil,
                                       customBlockSource: nil, offsetToData: 0, dataLength: count * 4,
                                       flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
    guard let description, let block else { throw Failure("cannot make the silent track") }
    CMBlockBufferFillDataBytes(with: 0, blockBuffer: block, offsetIntoDestination: 0, dataLength: count * 4)
    CMAudioSampleBufferCreateReadyWithPacketDescriptions(
        allocator: nil, dataBuffer: block, formatDescription: description, sampleCount: count,
        presentationTimeStamp: CMTime(value: CMTimeValue(frame), timescale: 48000),
        packetDescriptions: nil, sampleBufferOut: &sample)
    guard let sample else { throw Failure("cannot make the silent track") }
    return sample
}

func writeVideo(_ recording: Recording, _ clips: [Clip], to url: URL) async throws {
    try? FileManager.default.removeItem(at: url)
    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: width,
        AVVideoHeightKey: height,
        AVVideoColorPropertiesKey: [
            AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
            AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
            AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
        ],
        AVVideoCompressionPropertiesKey: [
            AVVideoAverageBitRateKey: 11_000_000,
            AVVideoProfileLevelKey: AVVideoProfileLevelH264High40,
            AVVideoExpectedSourceFrameRateKey: fps,
        ],
    ])
    let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
        AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000,
        AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 256_000,
    ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
    ])
    writer.add(video)
    writer.add(audio)
    guard writer.startWriting() else { throw Failure("cannot write: \(String(describing: writer.error))") }
    writer.startSession(atSourceTime: .zero)

    // Whichever the writer is ready for goes next: in strict turns it can wait for the other one forever.
    let perFrame = 48000 / fps
    let frames = Int((length(clips) * Double(fps)).rounded())
    var shown = 0, heard = 0, idle = 0
    while shown < frames || heard < frames {
        var moved = false
        if heard < frames, audio.isReadyForMoreMediaData {
            guard audio.append(try silence(at: heard * perFrame, count: perFrame))
            else { throw Failure("sound refused: \(String(describing: writer.error))") }
            heard += 1
            moved = true
            if heard == frames { audio.markAsFinished() }
        }
        if shown < frames, video.isReadyForMoreMediaData {
            let pixels = try recording.frame(at: source(Double(shown) / Double(fps), clips))
            var made: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &made)
            guard let made else { throw Failure("no pixel buffer") }
            context.render(fitted(pixels, width, height), to: made,
                           bounds: CGRect(x: 0, y: 0, width: width, height: height), colorSpace: sRGB)
            guard adaptor.append(made, withPresentationTime: CMTime(value: CMTimeValue(shown), timescale: CMTimeScale(fps)))
            else { throw Failure("frame \(shown) refused: \(String(describing: writer.error))") }
            shown += 1
            moved = true
            if shown % 100 == 0 { print("frame \(shown) of \(frames)") }
            if shown == frames { video.markAsFinished() }
        }
        idle = moved ? 0 : idle + 1
        if !moved {
            guard writer.status == .writing, idle < 30_000 else {
                throw Failure("writing stopped at frame \(shown) and sound \(heard) of \(frames): \(String(describing: writer.error))")
            }
            try await Task.sleep(nanoseconds: 2_000_000)
        }
    }
    await writer.finishWriting()
    guard writer.status == .completed else { throw Failure("not written: \(String(describing: writer.error))") }
}

/// Reads the finished file back and holds it to Apple's limits.
func check(_ url: URL) async throws {
    let asset = AVURLAsset(url: url)
    let seconds = try await asset.load(.duration).seconds
    guard let video = try await asset.loadTracks(withMediaType: .video).first,
          let audio = try await asset.loadTracks(withMediaType: .audio).first
    else { throw Failure("the video needs one picture and one sound track") }
    let size = try await video.load(.naturalSize)
    let rate = try await video.load(.nominalFrameRate)
    let codec = try await video.load(.formatDescriptions).first.map { CMFormatDescriptionGetMediaSubType($0) }
    let sound = try await audio.load(.formatDescriptions).first
    let channels = sound.flatMap { CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee.mChannelsPerFrame }
    let bytes = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0

    var wrong: [String] = []
    if !(15...30).contains(seconds) { wrong.append("length is \(seconds) s, must be 15 to 30") }
    if size != CGSize(width: width, height: height) { wrong.append("size is \(size), must be \(width) x \(height)") }
    if rate > 30.01 || rate < 29 { wrong.append("frame rate is \(rate), must be 30") }
    if codec != kCMVideoCodecType_H264 { wrong.append("video codec is not H.264") }
    if sound.map({ CMFormatDescriptionGetMediaSubType($0) }) != kAudioFormatMPEG4AAC || channels != 2 {
        wrong.append("sound is not stereo AAC")
    }
    if bytes > 500_000_000 { wrong.append("file is \(bytes) bytes, the limit is 500 MB") }
    if !wrong.isEmpty { throw Failure("not an app preview: " + wrong.joined(separator: "; ")) }
    print("preview: \(seconds) s, \(width) x \(height), \(rate) fps, H.264 with stereo AAC, \(bytes) bytes")
}

func picture(_ pixels: CVPixelBuffer, _ w: Int, _ h: Int) throws -> CGImage {
    let image = fitted(pixels, w, h)
    guard let made = context.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: sRGB)
    else { throw Failure("cannot draw a frame") }
    return made
}

/// GitHub shows a GIF committed to the repository inline; a committed video only as a link.
func writeGIF(_ recording: Recording, _ clips: [Clip], to url: URL) throws {
    // Frames where nothing moved are joined into one longer one.
    var frames: [(image: CGImage, seconds: Double)] = []
    var last: [UInt8] = []
    for n in 0..<Int((length(clips) / gifStep).rounded()) {
        let image = try picture(try recording.frame(at: source(Double(n) * gifStep, clips)), gifWidth, gifHeight)
        let bytes = [UInt8](image.dataProvider!.data! as Data)
        if bytes.count == last.count, changed(bytes, last) == 0 {
            frames[frames.count - 1].seconds += gifStep
        } else {
            frames.append((image, gifStep))
            last = bytes
        }
    }
    guard let file = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, frames.count, nil)
    else { throw Failure("cannot write the GIF") }
    CGImageDestinationSetProperties(file, [kCGImagePropertyGIFDictionary:
        [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
    for frame in frames {
        CGImageDestinationAddImage(file, frame.image, [kCGImagePropertyGIFDictionary:
            [kCGImagePropertyGIFDelayTime: frame.seconds]] as CFDictionary)
    }
    guard CGImageDestinationFinalize(file) else { throw Failure("cannot write the GIF") }
    let bytes = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
    // GitHub's own limit for a picture attached to a page.
    if bytes > 10_000_000 { throw Failure("the GIF is \(bytes) bytes; keep it under 10 MB with a smaller size or longer step") }
    print("GIF: \(gifWidth) x \(gifHeight), \(frames.count) frames, \(bytes) bytes")
}

func writePNG(_ image: CGImage, to url: URL) throws {
    guard let file = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { throw Failure("cannot write \(url.path)") }
    CGImageDestinationAddImage(file, image, nil)
    guard CGImageDestinationFinalize(file) else { throw Failure("cannot write \(url.path)") }
}

func run(_ arguments: [String]) async throws {
    guard arguments.count == 4, let began = Double(arguments[2]) else {
        throw Failure("usage: preview-video RECORDING MARKS START OUTPUT_FOLDER")
    }
    let movie = URL(fileURLWithPath: arguments[0])
    let folder = URL(fileURLWithPath: arguments[3])

    var marks: [(name: String, time: Double)] = []
    for line in try String(contentsOfFile: arguments[1], encoding: .utf8).split(separator: "\n") {
        let parts = line.split(separator: " ")
        guard parts.count == 2, let time = Double(parts[1]) else { throw Failure("bad mark: \(line)") }
        marks.append((String(parts[0]), time - began))
    }
    func mark(_ name: String) throws -> Double {
        guard let found = marks.first(where: { $0.name == name }) else { throw Failure("no \(name) mark") }
        return found.time
    }

    // The marks before a press are a little early or late, so the cut is made where the screen moves.
    let finder = try await Recording(movie)
    let answered = try finder.change(after: mark("logged") - 0.5)
    let resumed = try finder.change(after: mark("selfie") - 0.5)
    guard let whole = plan(start: try mark("start"), answered: answered, resumed: resumed, end: try mark("board"))
    else { throw Failure("marks out of order: \(marks), press at \(answered), resume at \(resumed)") }

    // A slow machine waits longer between presses, so those waits are cut until it fits with room to spare.
    let moved = try moves(in: try await Recording(movie), from: whole[0].from, to: whole[whole.count - 1].to)
    let options = [2.0, 1.6, 1.3, 1.0, 0.8, 0.6].map { tighten(whole, moves: moved, still: $0) }
    let clips = options.first { length($0) <= 28 } ?? options[options.count - 1]
    print("cut from \(length(whole)) s to \(length(clips)) s in \(clips.count) pieces")

    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let video = folder.appendingPathComponent("ioi-preview.mp4")
    try await writeVideo(try await Recording(movie), clips, to: video)
    try await check(video)
    try writeGIF(try await Recording(movie), clips, to: folder.appendingPathComponent("ioi-preview.gif"))

    // Each still is the screen as it was just before its mark.
    let stills = try await Recording(movie)
    for (n, name) in ["today", "logged", "points", "line", "recap", "card", "board"].enumerated() {
        let t = max(0, output(try mark(name), clips) - 0.2)
        try writePNG(try picture(try stills.frame(at: source(t, clips)), width, height),
                     to: folder.appendingPathComponent("still-\(n + 1)-\(name).png"))
        print("still \(name) at \((t * 10).rounded() / 10) s")
    }
}

setvbuf(stdout, nil, _IOLBF, 0) // so the log shows how far it got
selfCheck()
do {
    try await run(Array(CommandLine.arguments.dropFirst()))
} catch {
    print("::error::\(error)")
    exit(1)
}
