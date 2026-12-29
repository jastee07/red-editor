import AppKit

/// Where a picture sits in the frame, worked out as core/render.blood does it.
struct Placement: Equatable {
  /// Scale from the file's pixels, the part of the frame covered, and how much of the scaled
  /// picture is cropped away on the left and top.
  let k: CGFloat
  let box: CGRect
  let cut: CGPoint

  init(_ size: CGSize, in frame: CGSize, as clip: Clip, x: Int? = nil, y: Int? = nil, scale: Int? = nil) {
    let cover = (clip.fit ?? "cover") == "cover"
    let percent = CGFloat(scale ?? clip.scale) / 100
    let room = CGSize(width: frame.width * percent, height: frame.height * percent)
    let across = room.width / max(1, size.width)
    let down = room.height / max(1, size.height)
    k = cover ? max(across, down) : min(across, down)
    let full = CGSize(width: size.width * k, height: size.height * k)
    let shown = CGSize(
      width: min(cover ? room.width : full.width, frame.width),
      height: min(cover ? room.height : full.height, frame.height))
    cut = CGPoint(
      x: (full.width - shown.width) * CGFloat(clip.focus_x ?? 50) / 100,
      y: (full.height - shown.height) * CGFloat(clip.focus_y ?? 50) / 100)
    box = CGRect(
      x: frame.width * CGFloat(x ?? clip.x ?? 50) / 100 - shown.width / 2,
      y: frame.height * CGFloat(y ?? clip.y ?? 50) / 100 - shown.height / 2,
      width: shown.width, height: shown.height)
  }
}

/// Lies over the timeline viewer: drag the selected clip's picture to place it, or its corner to
/// resize it.
final class Handles: Surface {
  var edit: Edit? { didSet { cancel() } }
  var selected = -1 { didSet { cancel() } }
  var frameIndex = 0 { didSet { needsDisplay = true } }
  var change: (Object, Int) -> Void = { _, _ in }
  var clicked: () -> Void = {}
  private var held: (from: CGPoint, corner: Bool)?
  private var next: (x: Int, y: Int, scale: Int)?

  /// The selected picture clip, if the playhead is on it.
  private var target: (clip: Clip, size: CGSize)? {
    guard let edit, let track = edit.track(of: selected), track.kind == "video", !track.hidden,
      let c = track.clips.first(where: { $0.id == selected }), c.start <= frameIndex, frameIndex < c.end,
      let m = edit.media(c.media), m.w > 0, m.h > 0
    else { return nil }
    return (c, CGSize(width: m.w, height: m.h))
  }
  /// Where the viewer shows the frame: whole, and centred.
  var screen: CGRect {
    guard let frame = edit?.frame else { return .zero }
    let k = min(bounds.width / frame.width, bounds.height / frame.height)
    let size = CGSize(width: frame.width * k, height: frame.height * k)
    return CGRect(
      x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2,
      width: size.width, height: size.height)
  }
  /// The selected picture's outline in this view.
  var outline: CGRect? {
    guard let edit, let t = target else { return nil }
    let at = Placement(t.size, in: edit.frame, as: t.clip, x: next?.x, y: next?.y, scale: next?.scale).box
    let screen = screen
    let k = screen.width / edit.frame.width
    return CGRect(x: screen.minX + at.minX * k, y: screen.minY + at.minY * k, width: at.width * k, height: at.height * k)
  }
  // A picture larger than the frame keeps its corner where it can be reached.
  var corner: CGPoint? {
    outline.map { CGPoint(x: min($0.maxX, screen.maxX - 6), y: min($0.maxY, screen.maxY - 6)) }
  }
  override func hitTest(_ point: NSPoint) -> NSView? {
    let p = convert(point, from: superview)
    guard let outline, let corner else { return nil }
    return outline.contains(p) || hypot(p.x - corner.x, p.y - corner.y) < 10 ? self : nil
  }
  override func draw(_ dirtyRect: NSRect) {
    guard let outline, let corner else { return }
    NSBezierPath(rect: screen.insetBy(dx: -1, dy: -1)).addClip()
    selection.setStroke()
    let line = NSBezierPath(rect: outline.insetBy(dx: 1, dy: 1))
    line.lineWidth = held == nil ? 1.5 : 2.5
    line.stroke()
    box(NSRect(x: corner.x - 6, y: corner.y - 6, width: 12, height: 12), selection, 3)
  }
  func cancel() {
    held = nil
    next = nil
    needsDisplay = true
  }
  override func mouseDown(with e: NSEvent) {
    clicked()
    let p = point(e)
    guard let corner else { return }
    held = (p, hypot(p.x - corner.x, p.y - corner.y) < 10)
  }
  override func mouseDragged(with e: NSEvent) {
    guard let held, let t = target else { return }
    let p = point(e)
    if next == nil && hypot(p.x - held.from.x, p.y - held.from.y) < 4 { return }
    var x = t.clip.x ?? 50, y = t.clip.y ?? 50, scale = t.clip.scale
    let screen = screen
    if held.corner {
      let middle = CGPoint(
        x: screen.minX + screen.width * CGFloat(x) / 100, y: screen.minY + screen.height * CGFloat(y) / 100)
      let before = max(1, hypot(held.from.x - middle.x, held.from.y - middle.y))
      scale = Int((CGFloat(scale) * hypot(p.x - middle.x, p.y - middle.y) / before).rounded())
      if abs(scale - 100) <= 3 { scale = 100 }
      scale = min(400, max(5, scale))
    } else {
      x += Int(((p.x - held.from.x) / screen.width * 100).rounded())
      y += Int(((p.y - held.from.y) / screen.height * 100).rounded())
      if abs(x - 50) <= 1 { x = 50 }
      if abs(y - 50) <= 1 { y = 50 }
      x = min(200, max(-100, x))
      y = min(200, max(-100, y))
    }
    next = (x, y, scale)
    needsDisplay = true
  }
  override func mouseUp(with e: NSEvent) {
    if let next, let t = target {
      let style: Object = ["x": next.x, "y": next.y, "scale": next.scale]
      change(["do": "set", "clip": t.clip.id, "style": style], t.clip.id)
    }
    cancel()
  }
}
