import AVFoundation
import AppKit

let accent = NSColor(srgbRed: 1, green: 0.31, blue: 0.30, alpha: 1)
let ink = NSColor(white: 0.11, alpha: 1)
let panelFill = NSColor(white: 0.15, alpha: 1)
let detail = NSColor(white: 0.72, alpha: 1)
let selection = NSColor(srgbRed: 1, green: 0.79, blue: 0.24, alpha: 1)

func box(_ rect: NSRect, _ color: NSColor, _ radius: CGFloat = 0) {
  color.setFill()
  NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
}
func label(
  _ text: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ color: NSColor = .white,
  _ size: CGFloat = 12,
  mono: Bool = false
) {
  let style = NSMutableParagraphStyle()
  style.lineBreakMode = .byTruncatingTail
  let font: NSFont =
    mono
    ? .monospacedDigitSystemFont(ofSize: size, weight: .medium)
    : .systemFont(ofSize: size, weight: .medium)
  (text as NSString).draw(
    in: NSRect(x: x, y: y, width: max(0, width), height: 19),
    withAttributes: [.foregroundColor: color, .font: font, .paragraphStyle: style])
}

class Surface: NSView {
  override var isFlipped: Bool { true }
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    trackingAreas.forEach { removeTrackingArea($0) }
    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.inVisibleRect, .activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited],
        owner: self, userInfo: nil))
  }
  func point(_ e: NSEvent) -> NSPoint { convert(e.locationInWindow, from: nil) }
}

// Lock the gesture after the first deliberate movement so a scrub can
// continue outside the strip without becoming a drop (or changing clips).
class RangeSurface: Surface {
  var dragToken = ""
  var rangeFrames = 0
  func isScrub(from start: CGPoint, to end: CGPoint) -> Bool {
    abs(end.y - start.y) < max(3, abs(end.x - start.x) * 0.25)
  }
  // Both endpoints live in this window. Keep the original mouse capture
  // through release, even for fast drops that skip the destination on drag.
  weak var destination: Timeline?
  private var pending: String?
  private let badge = NSTextField(labelWithString: "")
  func dragRange(_ e: NSEvent) {
    guard rangeFrames > 0, !dragToken.isEmpty, let parent = window?.contentView else { return }
    pending = dragToken
    badge.stringValue = "  Range   \(stamp(rangeFrames))"
    badge.backgroundColor = ink
    badge.drawsBackground = true
    badge.textColor = selection
    badge.frame.size = NSSize(width: 140, height: 22)
    parent.addSubview(badge)
    _ = trackRange(e)
  }
  func trackRange(_ e: NSEvent, finish: Bool = false) -> Bool {
    guard let pending else { return false }
    let p = badge.superview?.convert(e.locationInWindow, from: nil) ?? .zero
    badge.setFrameOrigin(CGPoint(x: p.x + 10, y: p.y + 10))
    let target = destination
    let result = target?.preview(e, token: pending)
    if finish {
      cancelRange()
      if let (lane, frame) = result { target?.drop(lane, frame) }
    }
    return true
  }
  func cancelRange() {
    pending = nil
    badge.removeFromSuperview()
    destination?.hint = nil
    destination?.needsDisplay = true
  }
}

// The other versions, in the sidebar. Clicking one plays it in the left viewer.
final class VersionList: Surface {
  var rows = [(version: Version, frames: Int)]()
  var current = 0
  var selected = -1
  var choose: (Int) -> Void = { _ in }
  let row: CGFloat = 52
  override func draw(_ dirtyRect: NSRect) {
    box(bounds, ink)
    for (i, entry) in rows.enumerated() {
      let y = CGFloat(i) * row
      let id = entry.version.version
      if id == selected { box(NSRect(x: 5, y: y + 3, width: bounds.width - 10, height: row - 6), panelFill, 6) }
      label(entry.version.name, 14, y + 9, bounds.width - 24, id == current ? accent : .white)
      let note = id == current ? "open in the timeline" : "click to view"
      label("\(stamp(entry.frames))  ·  \(note)", 14, y + 28, bounds.width - 24, detail, 11)
    }
    if rows.count < 2 {
      label("Command-D makes a new version.", 14, CGFloat(rows.count) * row + 14, bounds.width - 24, detail, 11)
    }
  }
  override func mouseDown(with e: NSEvent) {
    let i = Int(point(e).y / row)
    if rows.indices.contains(i), rows[i].version.version != current { choose(rows[i].version.version) }
  }
}

/// How loud the video is at the playhead, worked out from the waveforms rather than the speakers.
final class Meter: Surface {
  var level: Float = 0 { didSet { needsDisplay = true } }
  override func draw(_ dirtyRect: NSRect) {
    box(bounds, panelFill, 3)
    // -48 dB at the left, 0 at the right.
    let db = level > 0 ? 20 * log10(CGFloat(level)) : -48
    let wide = bounds.width * max(0, min(1, (db + 48) / 48))
    if wide > 0 {
      box(
        NSRect(x: 0, y: 0, width: wide, height: bounds.height), db > -3 ? accent : db > -12 ? selection : .systemGreen, 3)
    }
    label(level > 0 ? String(format: "%.0f dB", Double(db)) : "", bounds.width - 46, -3, 44, .white, 10, mono: true)
  }
}

final class Browser: RangeSurface {
  private var down: (id: Int, origin: CGPoint, film: Bool)?
  private var scrubbing = false
  var markStart = 0
  var markEnd = 0
  var media = [Media]()
  var empty = "Your footage shows here."
  var selected = -1
  var proxies = Set<Int>()
  /// 1 for a favorite, -1 for a rejected file.
  var ratings = [Int: Int]()
  var keywords = [Int: String]()
  var choose: (Int, Double?) -> Void = { _, _ in }
  var images = [Int: [Int: NSImage]]()
  var hover: CGPoint?
  let row: CGFloat = 114
  override func draw(_ dirtyRect: NSRect) {
    box(bounds, ink)
    if media.isEmpty { label(empty, 16, 20, bounds.width - 24, detail) }
    for (i, m) in media.enumerated() {
      let y = CGFloat(i) * row
      if !dirtyRect.intersects(NSRect(x: 0, y: y, width: bounds.width, height: row)) { continue }
      let w = bounds.width - 24
      if m.id == selected {
        box(NSRect(x: 5, y: y + 3, width: w + 14, height: row - 6), panelFill, 6)
      }
      let rect = NSRect(x: 12, y: y + 10, width: w, height: 57)
      box(rect, .black, 4)
      for n in 0..<3 {
        let cell = NSRect(x: rect.minX + w * CGFloat(n) / 3, y: rect.minY, width: w / 3, height: 57)
        if let img = images[m.id]?[n] { img.draw(in: cell) }
      }
      if m.kind == "audio" { label("Audio", 20, y + 30, w - 12, detail) }
      if m.id == selected {
        if m.length > 0 && (markStart > 0 || markEnd < m.length) {
          let start = rect.minX + w * CGFloat(markStart) / CGFloat(m.length)
          let end = rect.minX + w * CGFloat(markEnd) / CGFloat(m.length)
          box(
            NSRect(x: rect.minX, y: rect.minY, width: start - rect.minX, height: rect.height),
            NSColor.black.withAlphaComponent(0.45))
          box(
            NSRect(x: end, y: rect.minY, width: rect.maxX - end, height: rect.height),
            NSColor.black.withAlphaComponent(0.45))
          box(NSRect(x: start, y: rect.maxY - 5, width: max(2, end - start), height: 4), selection)
        }
        accent.setStroke()
        let outline = NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3)
        outline.lineWidth = 2
        outline.stroke()
      }
      if let h = hover, rect.contains(h) {
        box(NSRect(x: h.x, y: rect.minY, width: 2, height: 57), .white)
      }
      let mark = ratings[m.id] ?? 0
      label((mark > 0 ? "★ " : mark < 0 ? "✕ " : "") + m.name, 12, y + 71, w, mark < 0 ? accent : .white)
      let badge = proxies.contains(m.id) ? "Proxy" : m.kind == "video" ? "\(m.h)p" : m.kind == "image" ? "Photo" : m.kind
      let words = keywords[m.id].map { "    ·    " + $0 } ?? ""
      label("\(stamp(m.length))    ·    \(badge)\(words)", 12, y + 89, w, detail, 11, mono: true)
    }
  }
  override func mouseExited(with e: NSEvent) {
    hover = nil
    needsDisplay = true
  }
  private func location(_ p: CGPoint) -> (Int, Bool)? {
    let i = Int(floor(p.y / row))
    guard media.indices.contains(i), p.x >= 12 && p.x <= bounds.width - 12 else { return nil }
    return (media[i].id, (10...67).contains(p.y - CGFloat(i) * row))
  }
  private func skim(_ id: Int, _ p: CGPoint) {
    hover = p
    needsDisplay = true
    choose(id, max(0, min(1, (p.x - 12) / max(1, bounds.width - 24))))
  }
  override func mouseDown(with e: NSEvent) {
    down = nil
    scrubbing = false
    let p = point(e)
    guard let (id, film) = location(p) else { return }
    choose(id, nil)
    guard selected == id else { return }
    down = (id, p, film)
  }
  override func mouseMoved(with e: NSEvent) {
    let p = point(e)
    guard !e.modifierFlags.contains(.option), let (id, film) = location(p), film else {
      hover = nil
      needsDisplay = true
      return
    }
    skim(id, p)
  }
  override func mouseUp(with e: NSEvent) {
    if trackRange(e, finish: true) { return }
    if let down, down.film { skim(down.id, point(e)) }
    down = nil
  }
  override func mouseDragged(with e: NSEvent) {
    if trackRange(e) { return }
    guard let start = down else { return }
    let p = point(e)
    if !scrubbing {
      guard hypot(p.x - start.origin.x, p.y - start.origin.y) >= 4 else { return }
      if !start.film || !isScrub(from: start.origin, to: p) {
        down = nil
        dragRange(e)
        return
      }
      scrubbing = true
    }
    skim(start.id, p)
  }
}

final class Strip: RangeSurface {
  var length = 0, frameIndex = 0, lo = 0, hi = 0
  var source = false, handle = false
  var change: (Int) -> Void = { _ in }
  var focus: () -> Void = {}
  private var dragFrom: CGPoint?
  private func x(_ f: Int) -> CGFloat { bounds.width * CGFloat(f) / CGFloat(max(1, length)) }
  override func draw(_ dirtyRect: NSRect) {
    box(bounds, ink)
    guard length > 0 else { return }
    if handle {
      box(bounds, selection.withAlphaComponent(0.14), 5)
      label("⠿  Drag range", 7, 4, bounds.width - 8, selection, 11)
      return
    }
    box(NSRect(x: 0, y: 6, width: bounds.width, height: 19), panelFill, 3)
    if source {
      let r = NSRect(x: x(lo), y: 6, width: max(2, x(hi) - x(lo)), height: 19)
      box(r, selection.withAlphaComponent(0.20), 3)
      selection.setStroke()
      let line = NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5))
      line.lineWidth = 1.5
      line.stroke()
      if r.width > 110 { label("↔ Scrub    ↓ Drag", r.midX - 49, 8, 110, selection, 11) }
    }
    for n in 1..<20 {
      box(
        NSRect(x: bounds.width * CGFloat(n) / 20, y: 27, width: 1, height: n % 5 == 0 ? 7 : 3),
        detail)
    }
    box(NSRect(x: x(frameIndex), y: 1, width: 2, height: 32), .white)
  }
  func skim(_ e: NSEvent) {
    guard length > 0 else { return }
    change(Int(CGFloat(length) * point(e).x / bounds.width))
  }
  override func mouseMoved(with e: NSEvent) {
    if source && !e.modifierFlags.contains(.option) { skim(e) }
  }
  override func scrollWheel(with e: NSEvent) {
    let delta =
      abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) ? e.scrollingDeltaX : -e.scrollingDeltaY
    if delta != 0 { change(frameIndex + Int(delta.rounded(.awayFromZero))) }
  }
  override func mouseDown(with e: NSEvent) {
    focus()
    let p = point(e)
    if (handle && length > 0)
      || source && p.x >= x(lo) && p.x <= x(hi) && (6...25).contains(p.y) && length > 0
    {
      dragFrom = p
    } else {
      skim(e)
    }
  }
  override func mouseUp(with e: NSEvent) {
    if trackRange(e, finish: true) { return }
    if !handle { skim(e) }
    dragFrom = nil
  }
  override func mouseDragged(with e: NSEvent) {
    if trackRange(e) { return }
    guard let origin = dragFrom else {
      skim(e)
      return
    }
    if hypot(point(e).x - origin.x, point(e).y - origin.y) < 4 { return }
    dragFrom = nil
    if !handle && isScrub(from: origin, to: point(e)) {
      skim(e)
      return
    }
    dragRange(e)
  }
}

final class Timeline: Surface {
  var edit: Edit? {
    didSet {
      also = []
      range = nil
      cancelDrag()
    }
  }
  var lanes: [Track] { edit?.rows ?? [] }
  var playhead = 0
  var selected = -1 {
    didSet {
      also = []
      picked(selected)
    }
  }
  /// Clips selected along with `selected`.
  private(set) var also = Set<Int>() { didSet { needsDisplay = true } }
  var chosen: Set<Int> {
    let base = selected >= 0 ? also.union([selected]) : also
    let all = lanes.flatMap(\.clips)
    let groups = Set(all.filter { base.contains($0.id) }.compactMap { closedGroup($0) })
    if groups.isEmpty { return base }
    return base.union(all.filter { closedGroup($0).map(groups.contains) ?? false }.map(\.id))
  }
  /// Compound clips opened by a double click, to work on what is inside.
  private(set) var openGroups = Set<Int>()
  /// The compound clip this one is hidden inside, if it is.
  func closedGroup(_ c: Clip) -> Int? {
    guard let group = c.group, group > 0, !openGroups.contains(group) else { return nil }
    return group
  }
  /// A stretch of the video marked with the Range tool, or I and O.
  var range: Range<Int>? { didSet { needsDisplay = true } }
  private var rangeFrom: Int?
  private var marquee: (from: CGPoint, to: CGPoint)?
  private var scrubbing = false
  /// A press on one of several selected clips. Without a drag it leaves only that one.
  private var alone = false
  func select(_ ids: Set<Int>, first: Int? = nil) {
    let primary = first.flatMap { ids.contains($0) ? $0 : nil } ?? ids.min() ?? -1
    selected = primary
    also = ids.subtracting([primary])
    picked(selected)
  }
  var picked: (Int) -> Void = { _ in }
  var zoom: CGFloat = 1
  var left = 0
  let ruler: CGFloat = 27, inset: CGFloat = 94
  // Rows shrink as layers are added, so the viewers keep their room.
  var row: CGFloat { min(52, max(26, floor(300 / CGFloat(max(1, lanes.count))))) }
  let art = ClipArt()
  var visible: Int { max(30, Int(CGFloat(max(300, edit?.length ?? 0)) * 1.03 / zoom)) }
  var seek: (Int) -> Void = { _ in }
  var tool = Tool.select { didSet { cancelDrag(); window?.invalidateCursorRects(for: self) } }
  var snapping = true
  var skimming = true { didSet { if !skimming { skimmed(nil) } } }
  /// The frame under the pointer while skimming.
  var skim: Int? { didSet { needsDisplay = true } }
  var skimmed: (Int?) -> Void = { _ in }
  /// A cut asked for with the blade: the clip and the frame.
  var blade: (Int, Int) -> Void = { _, _ in }
  var drop: (Int, Int) -> Void = { _, _ in }
  /// A finished drag: the edit, the clip it moved, and why it cannot be made, if it cannot.
  var change: (Object, Int, String?) -> Void = { _, _, _ in }
  /// A clip was dragged with Option held: put a copy of it here.
  var duplicate: (Int, Int, Int) -> Void = { _, _, _ in }
  /// The right-click menu, for a clip or for empty space.
  var menuFor: (Bool) -> NSMenu? = { _ in nil }
  /// A clip was double-clicked.
  var opened: (Int) -> Void = { _ in }
  var dragToken = ""
  var hint: (Int, Int)?
  var rangeLength = 0
  private var held: (clip: Int, part: Part, from: CGPoint)?
  /// A volume line or fade handle being dragged, and its value so far.
  private var level: (clip: Int, control: Control, from: CGPoint, was: Int, now: Int)?
  private var pointed: Int? { didSet { if pointed != oldValue { needsDisplay = true } } }
  private var dragging = false
  private var ghost: Change?
  private var copying = false
  func px(_ f: Int) -> CGFloat {
    inset + CGFloat(f - left) / CGFloat(visible) * (bounds.width - inset)
  }
  func frameAt(_ x: CGFloat) -> Int {
    max(0, left + Int(((x - inset) / (bounds.width - inset) * CGFloat(visible)).rounded()))
  }
  func follow() {
    if playhead < left || playhead >= left + visible { left = max(0, playhead - visible / 4) }
    needsDisplay = true
  }
  private func fill(_ kind: String) -> NSColor {
    switch kind {
    case "video": return NSColor(red: 0.16, green: 0.35, blue: 0.54, alpha: 1)
    case "text": return NSColor(red: 0.38, green: 0.27, blue: 0.55, alpha: 1)
    default: return NSColor(red: 0.1, green: 0.39, blue: 0.33, alpha: 1)
    }
  }
  private func top(_ i: Int) -> CGFloat { ruler + CGFloat(i) * row }
  override func draw(_ dirtyRect: NSRect) {
    box(bounds, ink)
    guard let edit else { return }
    for i in 0..<8 {
      let t = left + visible * i / 8
      label(stamp(t), px(t) + 3, 6, 82, detail, 11, mono: true)
    }
    for (i, lane) in lanes.enumerated() {
      let y = top(i)
      let off = lane.hidden || lane.muted
      let text = y + (row - 19) / 2
      label(
        off ? "\(lane.name) off" : lane.name, 12, text, inset - 16,
        lane.id == edit.main?.id ? .white : detail.withAlphaComponent(off ? 0.5 : 1))
      let area = NSRect(x: inset, y: y, width: bounds.width - inset, height: row - 2)
      box(area, panelFill, 3)
      NSGraphicsContext.saveGraphicsState()
      area.clip()
      for c in lane.clips {
        let rect = NSRect(
          x: px(c.start), y: y + 1, width: max(1, px(c.end) - px(c.start) - 1), height: row - 4)
        box(rect, fill(lane.kind).withAlphaComponent(off || c.off == true || (dragging && c.id == held?.clip) ? 0.4 : 1), 4)
        if chosen.contains(c.id) {
          selection.setStroke()
          let border = NSBezierPath(rect: rect.insetBy(dx: 1, dy: 1))
          border.lineWidth = 2
          border.stroke()
        }
        let start = max(inset, rect.minX) + 7
        // A short row has room for the name only.
        if row < 40 {
          label(edit.title(c), start, text, rect.maxX - start - 3)
        } else {
          draw(inside: c, rect, lane, dimmed: off || c.off == true)
          let words = edit.title(c) as NSString
          let width = min(
            rect.maxX - start - 3,
            words.size(withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium)]).width + 2)
          if width > 8 {
            box(NSRect(x: start - 3, y: rect.minY + 2, width: width + 6, height: 14), NSColor(white: 0, alpha: 0.5), 3)
            label(edit.title(c), start, rect.minY + 1, width, .white, 11)
          }
        }
      }
      // A closed compound clip is one block over what is in it.
      for group in Set(lane.clips.compactMap { closedGroup($0) }) {
        let inside = lane.clips.filter { $0.group == group }
        let from = inside.map(\.start).min() ?? 0, to = inside.map(\.end).max() ?? 0
        let rect = NSRect(x: px(from), y: y + 1, width: max(1, px(to) - px(from) - 1), height: row - 4)
        let dim = off || inside.allSatisfy { $0.off == true } || (dragging && inside.contains { $0.id == held?.clip })
        box(rect, NSColor(red: 0.45, green: 0.3, blue: 0.65, alpha: dim ? 0.5 : 1), 4)
        if inside.contains(where: { chosen.contains($0.id) }) {
          selection.setStroke()
          let border = NSBezierPath(rect: rect.insetBy(dx: 1, dy: 1))
          border.lineWidth = 2
          border.stroke()
        }
        let count = lanes.flatMap(\.clips).filter { $0.group == group }.count
        let start = max(inset, rect.minX) + 7
        label("◆ Compound · \(count) clips", start, text, rect.maxX - start - 3, .white, 11)
      }
      if let (track, f) = hint, lane.id == track {
        box(
          NSRect(x: px(f), y: y, width: max(4, px(f + rangeLength) - px(f)), height: row - 2),
          selection.withAlphaComponent(0.6), 3)
      }
      if let g = ghost, lane.id == g.track {
        box(
          NSRect(x: px(g.start), y: y, width: max(4, px(g.start + g.len) - px(g.start)), height: row - 2),
          (g.problem == nil ? selection : accent).withAlphaComponent(0.6), 3)
      }
      NSGraphicsContext.restoreGraphicsState()
    }
    if edit.length == 0, let i = lanes.firstIndex(where: { $0.id == edit.main?.id }) {
      label(
        "Your video builds here. Add a clip from the footage, or drag one down.", inset + 12,
        top(i) + (row - 19) / 2, bounds.width - inset - 24, detail)
    }
    for m in edit.markers ?? [] where px(m) >= inset {
      box(NSRect(x: px(m) - 4, y: ruler - 9, width: 9, height: 8), selection, 2)
    }
    if let range {
      let a = max(inset, px(range.lowerBound)), b = px(range.upperBound)
      if b > a {
        box(NSRect(x: a, y: ruler, width: b - a, height: bounds.height - ruler), selection.withAlphaComponent(0.18))
        box(NSRect(x: a, y: ruler - 3, width: b - a, height: 3), selection)
      }
    }
    if let level, let c = clip(level.clip), px(c.start) >= 0 {
      let note = level.control == .volume ? "Volume \(level.now)%" : "Fade " + String(format: "%.1f s", Double(level.now) / 30)
      label(note, min(max(inset, px(c.start)), bounds.width - 130), 6, 130, selection, 11)
    }
    if let m = marquee {
      let r = NSRect(
        x: min(m.from.x, m.to.x), y: min(m.from.y, m.to.y), width: abs(m.to.x - m.from.x),
        height: abs(m.to.y - m.from.y))
      box(r, NSColor.white.withAlphaComponent(0.12), 2)
    }
    if let g = ghost, let note = g.note {
      label(note, min(max(inset, px(g.start)), bounds.width - 130), 6, 130, selection, 11)
    }
    if let skim, px(skim) >= inset {
      box(NSRect(x: px(skim), y: 0, width: 1, height: bounds.height), tool == .blade ? selection : .white)
    }
    if px(playhead) >= inset {
      box(NSRect(x: px(playhead), y: 0, width: 2, height: bounds.height), accent)
      box(NSRect(x: px(playhead) - 4, y: 0, width: 10, height: 6), accent, 2)
    }
  }
  enum Control { case volume, fadeIn, fadeOut }
  private func clip(_ id: Int) -> Clip? { lanes.flatMap(\.clips).first { $0.id == id } }
  private func sounding(_ c: Clip) -> Media? {
    guard c.graphic == nil, let m = edit?.media(c.media), m.kind == "audio" || m.sound else { return nil }
    return m
  }
  /// A clip's box in the row that starts at `y`.
  private func frame(of c: Clip, _ y: CGFloat) -> NSRect {
    NSRect(x: px(c.start), y: y + 1, width: max(1, px(c.end) - px(c.start) - 1), height: row - 4)
  }
  /// Where the sound is drawn: the foot of the clip, or most of a sound clip.
  private func soundArea(_ rect: NSRect) -> NSRect {
    NSRect(x: rect.minX, y: rect.maxY - 18, width: rect.width, height: 16)
  }
  private func volume(_ c: Clip) -> Int { level.flatMap { $0.clip == c.id && $0.control == .volume ? $0.now : nil } ?? c.volume }
  private func fade(_ c: Clip, _ control: Control) -> Int {
    level.flatMap { $0.clip == c.id && $0.control == control ? $0.now : nil }
      ?? (control == .fadeIn ? c.fade_in : c.fade_out)
  }
  /// The height of the volume line: the foot of the sound area is silence and its top 200%.
  private func lineY(_ c: Clip, _ area: NSRect) -> CGFloat {
    area.maxY - area.height * CGFloat(min(200, volume(c))) / 200
  }
  /// The fade handle sits where the fade ends, clear of the edge that trims.
  private func knob(_ c: Clip, _ rect: NSRect, _ control: Control) -> CGPoint {
    let frames = fade(c, control)
    let x =
      control == .fadeIn
      ? max(rect.minX + 12, px(c.start + frames)) : min(rect.maxX - 12, px(c.end - frames))
    return CGPoint(x: x, y: rect.minY + 6)
  }
  /// Footage pictures and the sound's shape, with the volume line and fades over them.
  private func draw(inside c: Clip, _ rect: NSRect, _ lane: Track, dimmed: Bool) {
    guard let edit, rect.width > 6 else { return }
    let m = edit.media(c.media)
    let sound = sounding(c)
    let shown = NSRect(x: max(rect.minX, inset), y: rect.minY, width: rect.maxX - max(rect.minX, inset), height: rect.height)
    guard shown.width > 0 else { return }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).addClip()
    let speed = CGFloat(max(1, c.speed)) / 100
    let perPoint = CGFloat(visible) / max(1, bounds.width - inset)
    if lane.kind == "video", c.graphic == nil, let m, m.kind != "audio" {
      let strip = NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height - (sound == nil ? 0 : 19))
      let tile = floor(strip.height * 16 / 9)
      // Only the tiles on screen are asked for.
      var x = rect.minX + floor((shown.minX - rect.minX) / tile) * tile
      while x < shown.maxX {
        let from = c.src_in + Int((x - rect.minX) * perPoint * speed)
        if let image = art.picture(m, at: from) {
          NSImage(cgImage: image, size: .zero).draw(
            in: NSRect(x: x, y: strip.minY, width: tile - 1, height: strip.height), from: .zero, operation: .sourceOver,
            fraction: dimmed ? 0.4 : 0.9, respectFlipped: true, hints: nil)
        }
        x += tile
      }
    }
    guard let sound, !dimmed else { return }
    let area = soundArea(rect)
    box(area, NSColor(white: 0, alpha: 0.35))
    let loud = CGFloat(min(200, volume(c))) / 100
    let fadeIn = fade(c, .fadeIn), fadeOut = fade(c, .fadeOut)
    if let peaks = art.shape(sound) {
      NSColor.white.withAlphaComponent(0.65).setFill()
      var x = shown.minX
      while x < shown.maxX {
        let into = Int((x - rect.minX) * perPoint)
        let a = c.src_in + Int(CGFloat(into) * speed)
        let b = max(a + 1, c.src_in + Int(CGFloat(into) * speed + 2 * perPoint * speed))
        if a >= 0 && a < peaks.count {
          var peak = peaks[a..<min(b, peaks.count)].max() ?? 0
          if fadeIn > 0 && into < fadeIn { peak *= Float(into) / Float(fadeIn) }
          if fadeOut > 0 && c.len - into < fadeOut { peak *= Float(max(0, c.len - into)) / Float(fadeOut) }
          let high = min(area.height, CGFloat(peak) * loud * area.height)
          if high > 0.5 { NSRect(x: x, y: area.maxY - high, width: 1.5, height: high).fill() }
        }
        x += 2
      }
    }
    box(NSRect(x: rect.minX, y: lineY(c, area), width: rect.width, height: 1), selection.withAlphaComponent(0.9))
    let lines = NSBezierPath()
    if fadeIn > 0 {
      lines.move(to: CGPoint(x: rect.minX, y: rect.maxY))
      lines.line(to: CGPoint(x: px(c.start + fadeIn), y: rect.minY + 6))
    }
    if fadeOut > 0 {
      lines.move(to: CGPoint(x: rect.maxX, y: rect.maxY))
      lines.line(to: CGPoint(x: px(c.end - fadeOut), y: rect.minY + 6))
    }
    NSColor.white.withAlphaComponent(0.8).setStroke()
    lines.stroke()
    if rect.width > 40 && (pointed == c.id || c.id == selected || level?.clip == c.id) {
      for control in [Control.fadeIn, .fadeOut] {
        let p = knob(c, rect, control)
        box(NSRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8), .white, 4)
      }
    }
  }
  /// The volume line or fade handle under the pointer.
  private func control(_ p: CGPoint) -> (Clip, Control)? {
    guard tool == .select, row >= 40, p.x >= inset, let lane = lane(p),
      let i = lanes.firstIndex(where: { $0.id == lane.id }),
      let c = lane.clips.first(where: { px($0.start) <= p.x && p.x < px($0.end) }), sounding(c) != nil,
      !lane.muted, !lane.hidden
    else { return nil }
    let rect = frame(of: c, top(i))
    // The edges trim, and a narrow clip is only moved and trimmed.
    guard rect.width > 40, p.x - rect.minX > 7, rect.maxX - p.x > 7 else { return nil }
    for control in [Control.fadeIn, .fadeOut] {
      let at = knob(c, rect, control)
      if abs(at.x - p.x) <= 6 && abs(at.y - p.y) <= 6 { return (c, control) }
    }
    return abs(lineY(c, soundArea(rect)) - p.y) <= 3 ? (c, .volume) : nil
  }
  /// Where a handle of clip `id` is, for the test.
  func handle(_ id: Int, _ control: Control) -> CGPoint? {
    for (i, lane) in lanes.enumerated() {
      guard let c = lane.clips.first(where: { $0.id == id }) else { continue }
      let rect = frame(of: c, top(i))
      if control == .volume { return CGPoint(x: rect.midX, y: lineY(c, soundArea(rect))) }
      return knob(c, rect, control)
    }
    return nil
  }
  override func magnify(with e: NSEvent) {
    let x = max(inset, point(e).x)
    let under = frameAt(x)
    zoom = min(256, max(1, zoom * (1 + e.magnification)))
    // The frame under the fingers stays where it is.
    left = zoom == 1 ? 0 : max(0, under - Int((x - inset) / (bounds.width - inset) * CGFloat(visible)))
    needsDisplay = true
  }
  func lane(_ p: CGPoint) -> Track? {
    guard p.y >= ruler && p.x >= inset else { return nil }
    let i = Int((p.y - ruler) / row)
    return lanes.indices.contains(i) ? lanes[i] : nil
  }
  /// The clip under the pointer, and whether it is held by an edge or the middle.
  private func grab(_ p: CGPoint) -> (Int, Part)? {
    guard let c = lane(p)?.clips.first(where: { px($0.start) <= p.x && p.x < px($0.end) }) else { return nil }
    let a = px(c.start), b = px(c.end)
    // A narrow clip can still be moved: its edges never take more than half of it.
    let edge = min(7, (b - a) / 4)
    return (c.id, p.x - a < edge ? .start : b - p.x < edge ? .end : .middle)
  }
  func cancelDrag() {
    level = nil
    held = nil
    rangeFrom = nil
    marquee = nil
    alone = false
    scrubbing = false
    dragging = false
    ghost = nil
    needsDisplay = true
  }
  override func mouseMoved(with e: NSEvent) {
    let p = point(e)
    pointed = grab(p)?.0
    if let (_, what) = control(p) {
      (what == .volume ? NSCursor.resizeUpDown : NSCursor.resizeLeftRight).set()
    } else if tool == .blade || tool == .range {
      NSCursor.crosshair.set()
    } else if let (_, part) = grab(p), part != .middle {
      NSCursor.resizeLeftRight.set()
    } else {
      NSCursor.arrow.set()
    }
    if skimming { skimmed(p.x >= inset ? frameAt(p.x) : nil) }
  }
  override func mouseExited(with e: NSEvent) {
    NSCursor.arrow.set()
    pointed = nil
    skimmed(nil)
  }
  override func menu(for e: NSEvent) -> NSMenu? {
    let p = point(e)
    guard p.x >= inset, p.y >= ruler else { return nil }
    cancelDrag()
    skimmed(nil)
    let hit = grab(p)
    // Right-clicking outside the selection selects what is under the pointer.
    if let (clip, _) = hit, !chosen.contains(clip) { selected = clip }
    if hit == nil { seek(frameAt(p.x)) }
    picked(selected)
    needsDisplay = true
    return menuFor(hit != nil)
  }
  override func mouseDown(with e: NSEvent) {
    cancelDrag()
    let p = point(e)
    guard p.x >= inset else { return }
    skimmed(nil)
    let hit = grab(p)
    if tool == .blade {
      if let (clip, _) = hit { blade(clip, cutAt(p.x)) } else { seek(frameAt(p.x)) }
      return
    }
    if tool == .range {
      rangeFrom = cutAt(p.x)
      // A click takes the whole clip under it, and a drag takes what it passes over.
      range = hit.flatMap { h in lanes.flatMap(\.clips).first { $0.id == h.0 } }.map { $0.start..<$0.end }
      seek(frameAt(p.x))
      return
    }
    range = nil
    if !e.modifierFlags.contains(.command), let (c, what) = control(p), closedGroup(c) == nil {
      selected = c.id
      let was = what == .volume ? c.volume : what == .fadeIn ? c.fade_in : c.fade_out
      level = (c.id, what, p, was, was)
      return
    }
    // The ruler only scrubs, and leaves the selection as it is.
    if p.y < ruler {
      scrubbing = true
      seek(frameAt(p.x))
      return
    }
    guard let (clip, part) = hit else {
      selected = -1
      marquee = (p, p)
      seek(frameAt(p.x))
      return
    }
    if e.modifierFlags.contains(.command) {
      let now = chosen.symmetricDifference([clip])
      select(now, first: now.contains(clip) ? clip : nil)
      return
    }
    if also.isEmpty || !chosen.contains(clip) {
      selected = clip
    } else {
      alone = true
    }
    needsDisplay = true
    if e.clickCount == 2, let group = self.clip(clip)?.group, group > 0 {
      openGroups.formSymmetricDifference([group])
      selected = clip
      needsDisplay = true
      return
    }
    if e.clickCount == 2 {
      opened(clip)
      return
    }
    // Pressing a clip leaves the playhead where it is, so the clip can be dragged onto it.
    held = (clip, part, p)
  }
  override func mouseDragged(with e: NSEvent) {
    let p = point(e)
    if tool == .blade { return }
    if let held = level {
      guard let c = clip(held.clip) else { return }
      var now = held.was
      if held.control == .volume {
        // The sound area is 16 points tall and 200% wide; a longer drag than that is easier to steer.
        now = min(200, max(0, held.was + Int(((held.from.y - p.y) * 4).rounded())))
      } else {
        let per = CGFloat(visible) / (bounds.width - inset)
        let by = Int(((p.x - held.from.x) * per).rounded()) * (held.control == .fadeIn ? 1 : -1)
        now = min(min(300, c.len), max(0, held.was + by))
      }
      level = (held.clip, held.control, held.from, held.was, now)
      needsDisplay = true
      return
    }
    if tool == .range {
      if let from = rangeFrom {
        let to = cutAt(min(max(p.x, inset), bounds.width))
        if abs(p.x - px(from)) >= 4 && to != from { range = min(from, to)..<max(from, to) }
      }
      return
    }
    if let m = marquee {
      if hypot(p.x - m.from.x, p.y - m.from.y) < 4 && m.from == m.to { return }
      marquee = (m.from, p)
      select(clips(from: m.from, to: p))
      return
    }
    guard let held else {
      // A scrub that began on the ruler.
      if scrubbing { seek(frameAt(p.x)) }
      return
    }
    if !dragging && hypot(p.x - held.from.x, p.y - held.from.y) < 4 { return }
    dragging = true
    let per = CGFloat(visible) / (bounds.width - inset)
    // Holding a clip near either end of a zoomed timeline brings more of it into view.
    let step = max(1, visible / 40)
    var scrolled = 0
    if p.x > bounds.width - 24 {
      scrolled = max(0, min(step, (edit?.length ?? 0) - visible / 2 - left))
    } else if p.x < inset + 24 {
      scrolled = -min(step, left)
    }
    if scrolled != 0 {
      left += scrolled
      // The drag is measured from where it started, which has moved on screen.
      self.held = (held.clip, held.part, CGPoint(x: held.from.x - CGFloat(scrolled) / per, y: held.from.y))
    }
    let by = Int(((p.x - (self.held?.from.x ?? held.from.x)) * per).rounded())
    // A compound clip moves as one. Only its outer edges trim.
    if let c = clip(held.clip), let group = closedGroup(c), let home = edit?.track(of: c.id) {
      let row = home.clips.filter { $0.group == group }
      let from = row.map(\.start).min() ?? c.start, to = row.map(\.end).max() ?? c.end
      let edge = (held.part == .start && c.start == from) || (held.part == .end && c.end == to)
      if !edge {
        copying = false
        let start = max(0, from + by)
        ghost = start == from ? nil : Change(
          action: ["do": "move_compound", "clip": c.id, "start": Double(start) / 30], track: home.id, start: start,
          len: to - from, note: "Move")
        needsDisplay = true
        return
      }
    }
    copying = held.part == .middle && e.modifierFlags.contains(.option)
    if copying, let c = clip(held.clip), let home = edit?.track(of: held.clip) {
      let target = lane(p) ?? home
      var to = max(0, c.start + by)
      let marks = [0, playhead] + target.clips.flatMap { [$0.start, $0.end] }
      if snapping, let near = marks.min(by: { abs($0 - to) < abs($1 - to) }), abs(CGFloat(near - to) / per) <= 7 { to = near }
      ghost = Change(
        action: [:], track: target.id, start: to, len: c.len,
        problem: target.kind == home.kind ? nil : "\(target.name) holds another kind of clip.", note: "Duplicate")
      needsDisplay = true
      return
    }
    if tool == .position && held.part == .middle, let c = clip(held.clip), edit?.track(of: c.id)?.id == edit?.main?.id,
      let main = edit?.main
    {
      let to = max(0, c.start + by)
      ghost = to == c.start ? nil : Change(
        action: ["do": "position", "clip": c.id, "start": Double(to) / 30], track: main.id, start: to, len: c.len,
        note: "Position")
      needsDisplay = true
      return
    }
    ghost =
      (tool == .trim ? edit?.retrim(clip: held.clip, part: held.part, by: by) : nil)
      ?? edit?.drag(
        clip: held.clip, part: held.part, by: by, onto: lane(p)?.id,
        pointer: frameAt(p.x), playhead: playhead, reach: snapping ? Int((7 * per).rounded()) : 0)
    needsDisplay = true
  }
  /// Every clip a dragged box touches.
  private func clips(from a: CGPoint, to b: CGPoint) -> Set<Int> {
    let box = NSRect(x: min(a.x, b.x), y: min(a.y, b.y), width: max(1, abs(b.x - a.x)), height: max(1, abs(b.y - a.y)))
    var found = Set<Int>()
    for (i, lane) in lanes.enumerated() {
      for c in lane.clips
      where box.intersects(NSRect(x: px(c.start), y: top(i) + 1, width: max(1, px(c.end) - px(c.start)), height: row - 4))
      {
        found.insert(c.id)
      }
    }
    return found
  }
  override func mouseUp(with e: NSEvent) {
    let p = point(e)
    if tool == .blade { return }
    if tool == .range {
      rangeFrom = nil
      return
    }
    if let done = level, done.now != done.was {
      let style: Object =
        done.control == .volume
        ? ["volume": done.now] : [done.control == .fadeIn ? "fade_in" : "fade_out": Double(done.now) / 30]
      change(["do": "set", "clip": done.clip, "style": style], done.clip, nil)
    }
    if let held {
      if dragging {
        if let g = ghost {
          if copying && g.problem == nil { duplicate(held.clip, g.track, g.start) } else { change(g.action, held.clip, g.problem) }
        }
      } else {
        if alone { selected = held.clip }
        if p.x >= inset { seek(frameAt(p.x)) }
      }
    }
    cancelDrag()
    // The inspector waits for the button to come up before it follows the selection.
    picked(selected)
  }
  override func scrollWheel(with e: NSEvent) {
    let delta =
      abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) ? e.scrollingDeltaX : e.scrollingDeltaY
    left = min(
      max(0, (edit?.length ?? 0) - visible),
      max(0, left - Int(delta * CGFloat(visible) / bounds.width)))
    needsDisplay = true
  }
  /// The frame a blade cut lands on: the pointer's, or the playhead or a marker just beside it.
  func cutAt(_ x: CGFloat) -> Int {
    let near = ([playhead] + (edit?.markers ?? [])).min { abs(px($0) - x) < abs(px($1) - x) }
    if snapping, let near, abs(px(near) - x) < 7 { return near }
    return frameAt(x)
  }
  /// Shows where something dragged from a list would land, and gives that frame.
  func aim(_ event: NSEvent, done: Bool) -> Int? {
    let p = point(event)
    defer { needsDisplay = true }
    guard bounds.contains(p), p.x >= inset else {
      skim = nil
      return nil
    }
    let frame = cutAt(p.x)
    skim = done ? nil : frame
    return frame
  }
  func preview(_ event: NSEvent, token: String) -> (Int, Int)? {
    let p = point(event)
    defer { needsDisplay = true }
    guard token == dragToken, bounds.contains(p), let lane = lane(p) else {
      hint = nil
      return nil
    }
    var f = frameAt(p.x)
    let edges = [0, playhead] + lane.clips.flatMap { [$0.start, $0.end] }
    if snapping, let edge = edges.min(by: { abs($0 - f) < abs($1 - f) }), abs(px(edge) - p.x) < 7 { f = edge }
    hint = (lane.id, f)
    return hint
  }
}
