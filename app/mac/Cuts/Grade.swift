// The colour settings of a clip, as a cube of colours for the preview. The same sums as
// core/grade.blood, which hands them to ffmpeg for the export.
import CoreImage

struct Grade: Hashable {
  var brightness = 100, contrast = 100, saturation = 100
  var warmth = 0, tint = 0, shadows = 0, highlights = 0

  init(_ clip: Clip) {
    brightness = clip.brightness
    contrast = clip.contrast
    saturation = clip.saturation
    warmth = clip.warmth ?? 0
    tint = clip.tint ?? 0
    shadows = clip.shadows ?? 0
    highlights = clip.highlights ?? 0
  }
  var plain: Bool {
    brightness == 100 && contrast == 100 && saturation == 100 && warmth == 0 && tint == 0 && shadows == 0
      && highlights == 0
  }

  /// One colour as it looks with these settings, each part from 0 to 1.
  func shade(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
    let warm = Double(warmth) / 100, pink = Double(tint) / 100
    let low = Double(shadows) / 100, high = Double(highlights) / 100
    let gamma = pow(2, Double(100 - brightness) / 100), slope = Double(contrast) / 100
    let lift = low > 0 ? low * 0.5 : low * 0.25, ease = high > 0 ? high * 0.25 : high * 0.5
    func unit(_ x: Double) -> Double { min(1, max(0, x)) }
    func tone(_ x: Double, _ gain: Double) -> Double {
      let a = unit((pow(unit(x * gain), gamma) - 0.5) * slope + 0.5)
      let n = 1 - a
      return unit(a + 4 * lift * a * n * n * n + 4 * ease * a * a * a * n)
    }
    let red = tone(r, 1 + warm * 0.25 + pink * 0.08)
    let green = tone(g, 1 - pink * 0.16)
    let blue = tone(b, 1 - warm * 0.25 + pink * 0.08)
    let light = red * 0.2126 + green * 0.7152 + blue * 0.0722
    let colour = Double(saturation) / 100
    return (unit(light + (red - light) * colour), unit(light + (green - light) * colour), unit(light + (blue - light) * colour))
  }

  static let side = 32
  /// The cube CIColorCube reads: red changes fastest, then green, then blue.
  var cube: Data {
    let n = Grade.side
    var values = [Float]()
    values.reserveCapacity(n * n * n * 4)
    for b in 0..<n {
      for g in 0..<n {
        for r in 0..<n {
          let out = shade(Double(r) / Double(n - 1), Double(g) / Double(n - 1), Double(b) / Double(n - 1))
          values += [Float(out.0), Float(out.1), Float(out.2), 1]
        }
      }
    }
    return values.withUnsafeBufferPointer { Data(buffer: $0) }
  }
}
