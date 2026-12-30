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
