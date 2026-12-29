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
  var selected = -1 {
    didSet {
      if selected != oldValue { drawing = nil }
      cancel()
    }
  }
  /// Whether a masked clip's handles move the mask or the picture.
  var editsMask = true { didSet { cancel() } }
  /// The points of a mask being drawn, in percent of the picture.
  var drawing: [Spot]? { didSet { needsDisplay = true } }
  var frameIndex = 0 { didSet { needsDisplay = true } }
  var change: (Object, Int) -> Void = { _, _ in }
  var clicked: () -> Void = {}
  private var held: (from: CGPoint, corner: Bool)?
  /// The mask's points as they are being dragged, and which knob is held; -1 is the whole shape.
  private var shape: [Spot]?
  private var knob: Int?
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
  private var mask: Clip.Mask? { editsMask ? target?.clip.mask : nil }
  private var clipFrame: Int { frameIndex - (target?.clip.start ?? 0) }
  private var spots: [Spot] { shape ?? mask?.points(at: clipFrame) ?? [] }
  private func view(_ s: Spot, _ box: CGRect) -> CGPoint {
    CGPoint(x: box.minX + box.width * CGFloat(s.x) / 100, y: box.minY + box.height * CGFloat(s.y) / 100)
  }
  private func spot(_ p: CGPoint, _ box: CGRect) -> Spot {
    func round1(_ v: CGFloat) -> Double { min(200, max(-100, (Double(v) * 10).rounded() / 10)) }
    return Spot(x: round1((p.x - box.minX) / box.width * 100), y: round1((p.y - box.minY) / box.height * 100))
  }
  /// Where the mask can be taken hold of: each point of a drawing, or the four corners of a shape.
  var knobs: [CGPoint] {
    guard let mask, let outline else { return [] }
    let at = spots.map { view($0, outline) }
    if mask.shape == "drawn" || at.count != 2 { return at }
    return [at[0], CGPoint(x: at[1].x, y: at[0].y), at[1], CGPoint(x: at[0].x, y: at[1].y)]
  }
  /// The mask edit for a clip. Keys are clip frames and their points.
  static func action(_ clip: Clip, shape: String, keys: [(Int, [Spot])]) -> Object {
    let list: [Object] = keys.map { frame, points in
      ["frame": frame, "points": points.map { ["x": $0.x, "y": $0.y] }]
    }
    let old = clip.mask
    let mask: Object = [
      "shape": shape, "effect": old?.effect ?? "show", "feather": old?.feather ?? 0, "invert": old?.invert ?? false,
      "keys": list,
    ]
    return ["do": "mask", "clip": clip.id, "mask": mask]
  }
  /// Saves a dragged outline: onto the only key, or as the key at this moment of an animated mask.
  private func save(_ points: [Spot]) {
    guard let mask, let t = target else { return }
    var keys = mask.keys.map { ($0.frame, $0.points.map { Spot(x: $0.x, y: $0.y) }) }
    if keys.count == 1 {
      keys[0].1 = points
    } else if let i = keys.firstIndex(where: { $0.0 == clipFrame }) {
      keys[i].1 = points
    } else {
      keys.append((clipFrame, points))
      keys.sort { $0.0 < $1.0 }
    }
    change(Handles.action(t.clip, shape: mask.shape, keys: keys), t.clip.id)
  }
  func finishDrawing() {
    guard let points = drawing, let t = target else { return }
    if points.count < 3 { return }
    drawing = nil
    change(Handles.action(t.clip, shape: "drawn", keys: [(0, points)]), t.clip.id)
  }
  override func hitTest(_ point: NSPoint) -> NSView? {
    let p = convert(point, from: superview)
    if drawing != nil { return bounds.contains(p) ? self : nil }
    if knobs.contains(where: { hypot(p.x - $0.x, p.y - $0.y) < 9 }) { return self }
    guard let outline, let corner else { return nil }
    return outline.contains(p) || hypot(p.x - corner.x, p.y - corner.y) < 10 ? self : nil
  }
  override func draw(_ dirtyRect: NSRect) {
    guard let outline, let corner else { return }
    NSBezierPath(rect: screen.insetBy(dx: -1, dy: -1)).addClip()
    selection.setStroke()
    if let points = drawing {
      let path = NSBezierPath()
      for (i, p) in points.map({ view($0, outline) }).enumerated() {
        if i == 0 { path.move(to: p) } else { path.line(to: p) }
        box(NSRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8), selection, 4)
      }
      path.lineWidth = 1.5
      path.stroke()
      return
    }
    if let mask, let pen = NSGraphicsContext.current?.cgContext {
      pen.addPath(mask.path(spots, in: outline))
      pen.setStrokeColor(selection.cgColor)
      pen.setLineWidth(1.5)
      pen.strokePath()
      for p in knobs { box(NSRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10), selection, 2) }
      return
    }
    let line = NSBezierPath(rect: outline.insetBy(dx: 1, dy: 1))
    line.lineWidth = held == nil ? 1.5 : 2.5
    line.stroke()
    box(NSRect(x: corner.x - 6, y: corner.y - 6, width: 12, height: 12), selection, 3)
  }
  func cancel() {
    held = nil
    next = nil
    shape = nil
    knob = nil
    needsDisplay = true
  }
  override func mouseDown(with e: NSEvent) {
    clicked()
    let p = point(e)
    guard let corner, let outline else { return }
    if var points = drawing {
      if points.count >= 3, let first = points.first, hypot(p.x - view(first, outline).x, p.y - view(first, outline).y) < 9 {
        finishDrawing()
      } else if points.count < 64 {
        points.append(spot(p, outline))
        drawing = points
      }
      return
    }
    if mask != nil {
      shape = spots
      knob = knobs.firstIndex { hypot(p.x - $0.x, p.y - $0.y) < 9 } ?? -1
      held = (p, false)
      return
    }
    held = (p, hypot(p.x - corner.x, p.y - corner.y) < 10)
  }
  override func mouseDragged(with e: NSEvent) {
    guard let held, let t = target else { return }
    let p = point(e)
    if let knob, let mask, let outline, let start = self.mask?.points(at: clipFrame) {
      var points = start
      let by = Spot(
        x: Double((p.x - held.from.x) / outline.width * 100), y: Double((p.y - held.from.y) / outline.height * 100))
      let to = spot(p, outline)
      if knob < 0 {
        points = start.map { Spot(x: min(200, max(-100, $0.x + by.x)), y: min(200, max(-100, $0.y + by.y))) }
      } else if mask.shape == "drawn" || points.count != 2 {
        points[knob] = to
      } else {
        // Corners in order: top left, top right, bottom right, bottom left of the two stored.
        points[knob == 0 || knob == 3 ? 0 : 1].x = to.x
        points[knob < 2 ? 0 : 1].y = to.y
      }
      shape = points
      needsDisplay = true
      return
    }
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
    if knob != nil, let shape, let mask, shape != mask.points(at: clipFrame) { save(shape) }
    if let next, let t = target {
      let style: Object = ["x": next.x, "y": next.y, "scale": next.scale]
      change(["do": "set", "clip": t.clip.id, "style": style], t.clip.id)
    }
    cancel()
  }
}
