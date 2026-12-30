// Draws the timeline viewer's frames when a clip is masked, which AVFoundation's own layer
// instructions cannot do. Matches core/mask.blood closely enough to edit by.
import AVFoundation
import CoreImage

struct Spot: Equatable { var x: Double, y: Double }

extension Clip.Mask {
  /// The outline at a frame of the clip: between two keys it moves evenly, and holds beyond them.
  func points(at frame: Int) -> [Spot] {
    func spots(_ k: Key) -> [Spot] { k.points.map { Spot(x: $0.x, y: $0.y) } }
    let next = keys.firstIndex { $0.frame > frame } ?? keys.count
    if next == 0 { return keys.first.map(spots) ?? [] }
    if next == keys.count { return spots(keys[next - 1]) }
    let a = keys[next - 1], b = keys[next]
    let t = Double(frame - a.frame) / Double(b.frame - a.frame)
    return zip(spots(a), spots(b)).map { Spot(x: $0.x + ($1.x - $0.x) * t, y: $0.y + ($1.y - $0.y) * t) }
  }
  /// The shape in the frame's own points, from the top left, for a picture that covers `box`.
  func path(_ points: [Spot], in box: CGRect) -> CGPath {
    let at = points.map {
      CGPoint(x: box.minX + box.width * CGFloat($0.x) / 100, y: box.minY + box.height * CGFloat($0.y) / 100)
    }
    let path = CGMutablePath()
    if shape == "drawn" {
      path.addLines(between: at)
      path.closeSubpath()
    } else if at.count == 2 {
      let r = CGRect(
        x: min(at[0].x, at[1].x), y: min(at[0].y, at[1].y),
        width: abs(at[1].x - at[0].x), height: abs(at[1].y - at[0].y))
      if shape == "ellipse" { path.addEllipse(in: r) } else { path.addRect(r) }
    }
    return path
  }
}

/// One stretch of the timeline with the same clips on it, bottom first.
final class MaskedStep: NSObject, AVVideoCompositionInstructionProtocol {
  struct Layer {
    let track: CMPersistentTrackID, clip: Clip, turn: CGAffineTransform, size: CGSize
    // The clip's colour, when it was changed.
    var cube: Data? = nil
  }
  let timeRange: CMTimeRange
  let layers: [Layer]
  let enablePostProcessing = false
  let containsTweening = true
  let requiredSourceTrackIDs: [NSValue]?
  let passthroughTrackID = kCMPersistentTrackID_Invalid
  init(_ timeRange: CMTimeRange, _ layers: [Layer]) {
    self.timeRange = timeRange
    self.layers = layers
    requiredSourceTrackIDs = layers.map { NSNumber(value: $0.track) }
  }
}

final class MaskCompositor: NSObject, AVVideoCompositing {
  private let queue = DispatchQueue(label: "red.masks", qos: .userInitiated)
  // No colour management: the frames go out as they came in.
  private let context = CIContext(options: [.workingColorSpace: NSNull()])
  let sourcePixelBufferAttributes: [String: any Sendable]? = [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
  ]
  let requiredPixelBufferAttributesForRenderContext: [String: any Sendable] = [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
  ]
  func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}
  func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
    queue.async {
      guard let step = request.videoCompositionInstruction as? MaskedStep,
        let out = request.renderContext.newPixelBuffer()
      else {
        request.finish(with: problem("Cannot draw the preview frame."))
        return
      }
      self.context.render(self.picture(step, request), to: out)
      request.finish(withComposedVideoFrame: out)
    }
  }
  private func picture(_ step: MaskedStep, _ request: AVAsynchronousVideoCompositionRequest) -> CIImage {
    let size = request.renderContext.size
    let frame = CGRect(origin: .zero, size: size)
    let now = Int((request.compositionTime.seconds * 30).rounded())
    var out = CIImage(color: .black).cropped(to: frame)
    for layer in step.layers {
      guard let buffer = request.sourceFrame(byTrackID: layer.track) else { continue }
      var source = CIImage(cvPixelBuffer: buffer)
      if let cube = layer.cube {
        source = source.applyingFilter(
          "CIColorCube", parameters: ["inputCubeDimension": Grade.side, "inputCubeData": cube])
      }
      let rect = CGRect(origin: .zero, size: layer.size).applying(layer.turn)
      let spot = Placement(rect.size, in: size, as: layer.clip)
      let fit = CGAffineTransform(
        a: spot.k, b: 0, c: 0, d: spot.k,
        tx: spot.box.minX - spot.cut.x - spot.k * rect.minX,
        ty: spot.box.minY - spot.cut.y - spot.k * rect.minY)
      // Core Image counts from the bottom left and video from the top left.
      let move = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: source.extent.height)
        .concatenating(layer.turn).concatenating(fit)
        .concatenating(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: size.height))
      let box = CGRect(
        x: spot.box.minX, y: size.height - spot.box.maxY, width: spot.box.width, height: spot.box.height)
      let over = source.transformed(by: move).cropped(to: box).composited(over: out)
      guard let mask = layer.clip.mask, let matte = matte(mask, at: now - layer.clip.start, box: spot.box, size: size)
      else {
        out = over
        continue
      }
      let blur = mask.effect == "blur"
      let inside =
        blur ? over.clampedToExtent().applyingGaussianBlur(sigma: Double(size.height) / 45).cropped(to: frame) : over
      out = inside.applyingFilter(
        "CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: blur ? over : out, kCIInputMaskImageKey: matte])
    }
    return out.cropped(to: frame)
  }
  /// The shape painted white on black, the size of the frame.
  private func matte(_ mask: Clip.Mask, at frame: Int, box: CGRect, size: CGSize) -> CIImage? {
    guard
      let pen = CGContext(
        data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
    else { return nil }
    let invert = mask.invert == true
    pen.setFillColor(gray: invert ? 1 : 0, alpha: 1)
    pen.fill(CGRect(origin: .zero, size: size))
    pen.translateBy(x: 0, y: size.height)
    pen.scaleBy(x: 1, y: -1)
    pen.addPath(mask.path(mask.points(at: frame), in: box))
    pen.setFillColor(gray: invert ? 0 : 1, alpha: 1)
    pen.fillPath()
    guard let painted = pen.makeImage() else { return nil }
    let image = CIImage(cgImage: painted)
    let soft = Double(mask.feather ?? 0) * Double(size.height) / 2000
    if soft <= 0 { return image }
    return image.clampedToExtent().applyingGaussianBlur(sigma: soft).cropped(to: image.extent)
  }
}
