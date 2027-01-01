// A photo as a short, small movie, so the viewers can play it like any other clip. The export uses
// the photo itself.
import AVFoundation
import AppKit
import ImageIO

enum Stills {
  /// How long a photo can be held in the preview.
  static let seconds = 600

  static func picture(_ file: URL, max side: Int) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: side,
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
  }

  // Two frames, one at each end: the file stays tiny however long it lasts.
  static func movie(_ file: URL, to out: URL) throws {
    if FileManager.default.fileExists(atPath: out.path) { return }
    guard let image = picture(file, max: 1920) else { throw problem("Cannot read \(file.lastPathComponent).") }
    let width = max(2, image.width / 2 * 2), height = max(2, image.height / 2 * 2)
    try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
    let part = out.deletingPathExtension().appendingPathExtension("part.mp4")
    try? FileManager.default.removeItem(at: part)
    let writer = try AVAssetWriter(outputURL: part, fileType: .mp4)
    let input = AVAssetWriterInput(
      mediaType: .video,
      outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: input,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
        kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
      ])
    writer.add(input)
    guard writer.startWriting() else { throw writer.error ?? problem("Cannot prepare the photo.") }
    writer.startSession(atSourceTime: .zero)
    var made: CVPixelBuffer?
    CVPixelBufferCreate(
      nil, width, height, kCVPixelFormatType_32ARGB,
      [kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary, &made)
    guard let buffer = made else { throw problem("Cannot prepare the photo.") }
    CVPixelBufferLockBaseAddress(buffer, [])
    if let pen = CGContext(
      data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
      bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)
    {
      pen.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
    CVPixelBufferUnlockBaseAddress(buffer, [])
    for second in [0, seconds - 1] {
      while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.01) }
      guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(second), timescale: 1)) else {
        throw writer.error ?? problem("Cannot prepare the photo.")
      }
    }
    input.markAsFinished()
    writer.endSession(atSourceTime: CMTime(value: CMTimeValue(seconds), timescale: 1))
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    done.wait()
    guard writer.status == .completed else { throw writer.error ?? problem("Cannot prepare the photo.") }
    try FileManager.default.moveItem(at: part, to: out)
  }
}

/// The pictures and sound shapes drawn on timeline clips. Both are read in the background and kept,
/// so drawing never waits for the footage.
final class ClipArt {
  private var library: Library?
  private var pictures = [String: CGImage]()
  private var shapes = [Int: [Float]]()
  private var asked = Set<String>()
  private var generators = [URL: AVAssetImageGenerator]()
  private let frames = DispatchQueue(label: "red.filmstrip", qos: .utility)
  private let sounds = DispatchQueue(label: "red.waveform", qos: .utility)
  var ready: () -> Void = {}

  func use(_ next: Library) {
    if library === next { return }
    library = next
    pictures = [:]
    shapes = [:]
    asked = []
    generators = [:]
  }

  /// The picture of `media` near source frame `at`, one for each second of footage.
  func picture(_ media: Media, at: Int) -> CGImage? {
    guard let library else { return nil }
    // A photo shows once its small movie is made.
    if media.kind == "image" && library.proxies[media.id] == nil { return nil }
    let second = media.kind == "image" ? 0 : max(0, at / 30)
    let key = "\(media.id) \(second)"
    if let have = pictures[key] { return have }
    guard asked.insert(key).inserted else { return nil }
    let asset = library.asset(media, video: true)
    let generator =
      generators[asset.url]
      ?? {
        let made = AVAssetImageGenerator(asset: asset)
        made.maximumSize = CGSize(width: 160, height: 90)
        made.appliesPreferredTrackTransform = true
        // Near enough is much quicker than the exact frame, above all in 4K.
        made.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 2)
        made.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 2)
        generators[asset.url] = made
        return made
      }()
    frames.async { [weak self] in
      guard let image = try? generator.copyCGImage(at: time(second * 30), actualTime: nil) else { return }
      DispatchQueue.main.async {
        guard let self, self.library === library else { return }
        self.pictures[key] = image
        self.ready()
      }
    }
    return nil
  }

  /// The loudest sample in each thirtieth of a second, from 0 to 1.
  func shape(_ media: Media) -> [Float]? {
    guard let library else { return nil }
    if let have = shapes[media.id] { return have }
    guard asked.insert("sound \(media.id)").inserted else { return nil }
    let asset = library.asset(media, video: false)
    sounds.async { [weak self] in
      let peaks = ClipArt.peaks(asset)
      DispatchQueue.main.async {
        guard let self, self.library === library else { return }
        self.shapes[media.id] = peaks
        self.ready()
      }
    }
    return nil
  }

  private static func peaks(_ asset: AVURLAsset) -> [Float] {
    // The reader takes no rate under 8000.
    let rate = 12000, each = rate / 30
    guard let track = asset.tracks(withMediaType: .audio).first, let reader = try? AVAssetReader(asset: asset)
    else { return [] }
    let output = AVAssetReaderTrackOutput(
      track: track,
      outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsNonInterleaved: false,
      ])
    reader.add(output)
    guard reader.startReading() else { return [] }
    var peaks = [Float](), loudest: Int32 = 0, count = 0
    while let sample = output.copyNextSampleBuffer() {
      guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
      var data = [Int16](repeating: 0, count: CMBlockBufferGetDataLength(block) / 2)
      let copied = data.withUnsafeMutableBytes {
        CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!)
      }
      guard copied == kCMBlockBufferNoErr else { continue }
      for value in data {
        loudest = max(loudest, abs(Int32(value)))
        count += 1
        if count == each {
          peaks.append(Float(loudest) / 32768)
          loudest = 0
          count = 0
        }
      }
    }
    return peaks
  }
}
