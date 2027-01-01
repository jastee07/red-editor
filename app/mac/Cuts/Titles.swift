// Words over the timeline viewer. The export draws them with ffmpeg; this draws them the same way
// with AppKit, so they can be seen while editing. Sizes and places follow core/words.blood.
import AppKit
import CoreText

final class TitleLayer: Surface {
  var edit: Edit? { didSet { needsDisplay = true } }
  var root: URL?
  var frameIndex = 0 { didSet { if frameIndex != oldValue { needsDisplay = true } } }
  private var faces = [URL: String]()
  // Clicks go to the picture underneath.
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  /// The words on screen at `frame`, lowest first, as the export stacks them.
  static func shown(_ edit: Edit, at frame: Int) -> [Clip] {
    edit.tracks.filter { $0.kind == "text" && !$0.hidden }.flatMap { track in
      track.clips.filter { $0.graphic == nil && $0.off != true && !($0.text ?? "").isEmpty && $0.start <= frame && frame < $0.end }
    }
  }
  private func face(_ clip: Clip, _ size: CGFloat) -> NSFont {
    let look = clip.look ?? "title"
    let heavy = clip.font == "bold" || (clip.font != "clean" && (look == "caption" || look == "hook"))
    // Red writes its fonts into the project the first time it renders a picture.
    var file = root?.appendingPathComponent(".red/cache/\(heavy ? "extrabold" : "semibold").ttf")
    if let own = edit?.fonts?.first(where: { $0.name == clip.font }) {
      file = root?.appendingPathComponent(".red/style/\(own.file)")
    }
    if let file, let name = postScript(file), let font = NSFont(name: name, size: size) { return font }
    return .systemFont(ofSize: size, weight: heavy ? .heavy : .semibold)
  }
  private func postScript(_ file: URL) -> String? {
    if let known = faces[file] { return known }
    guard FileManager.default.fileExists(atPath: file.path),
      let found = CTFontManagerCreateFontDescriptorsFromURL(file as CFURL) as? [CTFontDescriptor],
      let first = found.first,
      let name = CTFontDescriptorCopyAttribute(first, kCTFontNameAttribute) as? String
    else { return nil }
    CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
    faces[file] = name
    return name
  }
  private func wrap(_ text: String, _ font: NSFont, _ limit: CGFloat) -> [String] {
    text.split(separator: "\n", omittingEmptySubsequences: false).flatMap { written -> [String] in
      var lines = [String](), line = ""
      for word in written.split(separator: " ") {
        let next = line.isEmpty ? String(word) : "\(line) \(word)"
        if !line.isEmpty && (next as NSString).size(withAttributes: [.font: font]).width > limit {
          lines.append(line)
          line = String(word)
        } else {
          line = next
        }
      }
      if !line.isEmpty { lines.append(line) }
      return lines
    }
  }
  override func draw(_ dirtyRect: NSRect) {
    guard let edit else { return }
    let frame = edit.frame
    let k = min(bounds.width / frame.width, bounds.height / frame.height)
    let origin = CGPoint(x: (bounds.width - frame.width * k) / 2, y: (bounds.height - frame.height * k) / 2)
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(rect: NSRect(origin: origin, size: CGSize(width: frame.width * k, height: frame.height * k))).addClip()
    for clip in Self.shown(edit, at: frameIndex) { draw(clip, frame, k, origin) }
    NSGraphicsContext.restoreGraphicsState()
  }
  private func draw(_ clip: Clip, _ frame: CGSize, _ k: CGFloat, _ origin: CGPoint) {
    let look = clip.look ?? "title"
    let tall = frame.height > frame.width
    let thousandths: CGFloat = look == "title" ? 84 : look == "caption" ? (tall ? 70 : 58) : look == "label" ? 42 : 74
    let size = max(3, min(frame.width, frame.height) * thousandths * CGFloat(clip.scale) / 100_000)
    let font = face(clip, size * k)
    let lines = wrap(clip.text ?? "", font, frame.width * 0.86 * k)
    let pitch = size * (look == "hook" ? 1.42 : 1.16)
    let first = frame.height * CGFloat(clip.y ?? 50) / 100 - pitch * CGFloat(lines.count - 1) / 2 + size * 0.34

    // How solid the words are during a fade.
    var alpha: CGFloat = 1
    let into = frameIndex - clip.start, rest = clip.end - frameIndex
    if clip.fade_in > 0 { alpha = min(alpha, CGFloat(into) / CGFloat(clip.fade_in)) }
    if clip.fade_out > 0 { alpha = min(alpha, CGFloat(rest) / CGFloat(clip.fade_out)) }
    let chosen = NSColor(hex: clip.ink), paper = NSColor(hex: clip.paper)
    let boxed = look == "hook" || look == "label"
    for (i, line) in lines.enumerated() {
      let width = (line as NSString).size(withAttributes: [.font: font]).width
      var x = frame.width * CGFloat(clip.x ?? 50) / 100
      let half = width / k / 2 + size / 2
      x = half * 2 >= frame.width ? frame.width / 2 : min(max(x, half), frame.width - half)
      let base = origin.y + (first + pitch * CGFloat(i)) * k
      let left = origin.x + x * k - width / 2
      if boxed {
        let fill = paper ?? (look == "hook" ? .white : NSColor(white: 0, alpha: 0.66))
        let pad = size * 0.34 * k
        box(
          NSRect(x: left - pad, y: base - size * k, width: width + pad * 2, height: size * 1.34 * k),
          fill.withAlphaComponent(fill.alphaComponent * alpha))
      }
      var color = chosen ?? (look == "hook" ? NSColor(white: 0.08, alpha: 1) : .white)
      color = color.withAlphaComponent(alpha)
      var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
      let at = CGPoint(x: left, y: base - font.ascender)
      if look == "title" {
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(white: 0, alpha: 0.55 * alpha)
        shadow.shadowOffset = NSSize(width: max(1, size * k / 24), height: -max(1, size * k / 24))
        attributes[.shadow] = shadow
      } else if look == "caption" {
        // The edge goes under the letters, so it does not eat into them.
        var edge = attributes
        edge[.strokeColor] = NSColor(white: 0, alpha: alpha)
        edge[.strokeWidth] = 18
        (line as NSString).draw(at: at, withAttributes: edge)
      }
      (line as NSString).draw(at: at, withAttributes: attributes)
    }
  }
}

extension NSColor {
  /// "#RRGGBB", as a project writes a colour.
  convenience init?(hex: String?) {
    guard let hex, hex.hasPrefix("#"), hex.count == 7, let v = Int(hex.dropFirst(), radix: 16) else { return nil }
    self.init(
      srgbRed: CGFloat(v >> 16) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
  }
}
