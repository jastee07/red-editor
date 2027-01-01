// What the Cuts timeline shows and what a drag means. Nothing here draws.
import Foundation

extension Edit {
  /// Rows from the top, stacked as in the picture: the layers that cover others first, then sound.
  var rows: [Track] {
    tracks.filter { $0.kind != "audio" }.reversed() + tracks.filter { $0.kind == "audio" }
  }
  func track(of clip: Int) -> Track? { tracks.first { $0.clips.contains { $0.id == clip } } }
  func title(_ c: Clip) -> String {
    if let g = c.graphic {
      if let words = g.fields?.first?.value, !words.isEmpty { return "\(words) (\(g.name))" }
      return g.name
    }
    if let m = media(c.media) { return m.name }
    if let words = c.text, !words.isEmpty { return words.replacingOccurrences(of: "\n", with: " ") }
    return "Clip"
  }
  /// A new, empty layer. The engine puts picture layers above the others and under the titles.
  func newTrack(_ kind: String) -> Object {
    let base = kind == "video" ? "Layer" : "Sound"
    var n = tracks.filter { $0.kind == kind }.count + 1
    while tracks.contains(where: { $0.name == "\(base) \(n)" }) { n += 1 }
    return ["do": "add_track", "name": "\(base) \(n)", "kind": kind]
  }
}

/// A time typed as Final Cut takes it: digits read from the right as frames, seconds and minutes, so
/// "1000" is ten seconds. A full stop adds two zeros, and a leading + or - moves by that much.
func timecode(_ text: String) -> (sign: Int, frames: Int)? {
  var rest = Substring(text.trimmingCharacters(in: .whitespaces))
  let sign = rest.first == "+" ? 1 : rest.first == "-" ? -1 : 0
  if sign != 0 { rest = rest.dropFirst() }
  if rest.hasSuffix(".") { rest = rest.dropLast() + ":00" }
  var parts = rest.split(omittingEmptySubsequences: false) { $0 == ":" || $0 == "." }.map(String.init)
  if parts.count == 1 {
    var digits = parts[0]
    parts = []
    while digits.count > 2 {
      parts.insert(String(digits.suffix(2)), at: 0)
      digits.removeLast(2)
    }
    parts.insert(digits, at: 0)
  }
  guard parts.count <= 4, parts.allSatisfy({ !$0.isEmpty && $0.count <= 6 && $0.allSatisfy(\.isNumber) }) else { return nil }
  let frames = zip(parts.reversed(), [1, 30, 1800, 108_000]).reduce(0) { $0 + Int($1.0)! * $1.1 }
  return (sign, frames)
}

/// One line of the timeline index: a clip or a marker, where it starts.
struct Entry {
  let frame: Int
  let title: String
  let track: String?
  let clip: Int?
}

enum IndexFilter: Int {
  case all, clips, markers

  func results(in entries: [Entry], matching query: String) -> [Entry] {
    let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
    return entries.filter { entry in
      if self == .clips && entry.clip == nil { return false }
      if self == .markers && entry.clip != nil { return false }
      if terms.isEmpty { return true }
      let fields = [entry.title, entry.track ?? "", stamp(entry.frame)]
      return terms.allSatisfy { term in fields.contains { $0.localizedStandardContains(term) } }
    }
  }
}

extension Edit {
  /// Every clip and marker in the order they come.
  var index: [Entry] {
    var all = tracks.flatMap { track in
      track.clips.map { Entry(frame: $0.start, title: title($0), track: track.name, clip: $0.id) }
    }
    all += (markers ?? []).map { Entry(frame: $0, title: "Marker", track: nil, clip: nil) }
    return all.sorted { $0.frame < $1.frame }
  }
}

enum Part { case start, middle, end }
/// What a click on the timeline does, as in Final Cut: select and drag, or cut.
enum Tool: Int { case select, trim, blade, range, position }

/// Where a dragged clip would land, and the edit that puts it there.
struct Change {
  let action: Object
  let track: Int, start: Int, len: Int
  var problem: String?
  /// What the drag is doing, shown beside the pointer.
  var note: String?
}

/// `at`, moved onto a mark no more than `reach` frames away.
private func snapped(_ at: Int, _ marks: [Int], _ reach: Int) -> Int {
  guard let near = marks.min(by: { abs($0 - at) < abs($1 - at) }), abs(near - at) <= reach else { return at }
  return near
}

extension Edit {
  /// The change made by dragging `part` of a clip `by` frames, with its middle over track `onto`.
  /// Nil when nothing would change. `pointer` is the frame under the mouse. Trimming Main closes
  /// the gap, and moving a Main clip takes the layers that start over it along.
  func drag(clip id: Int, part: Part, by: Int, onto: Int?, pointer: Int, playhead: Int, reach: Int) -> Change? {
    guard let source = track(of: id), let c = source.clips.first(where: { $0.id == id }) else { return nil }
    let others = tracks.flatMap(\.clips).filter { $0.id != id }
    var marks: [Int] = [0, playhead] + (markers ?? [])
    marks += others.flatMap { [$0.start, $0.end] }
    let ripple = source.id == main?.id
    // How far a file reaches each way. Words, graphics and photos have no end of their own.
    let file = media(c.media).flatMap { $0.kind == "image" || $0.frames == 0 ? nil : $0 }
    let speed = max(1, c.speed)
    switch part {
    case .middle:
      let start = c.start + by
      var to = snapped(start, marks, reach)
      if to == start { to = snapped(start + c.len, marks, reach) - c.len }
      to = max(0, to)
      let target = tracks.first { $0.id == onto } ?? source
      if to == c.start && target.id == source.id { return nil }
      var action: Object = ["do": "move", "clip": id, "start": Double(to) / 30, "track": target.id]
      if ripple && target.id == source.id {
        let others = source.clips.filter { $0.id != id }
        // Dragged onto another Main clip: change the order, ahead of the clip the pointer is left of.
        if others.contains(where: { $0.start < to + c.len && $0.end > to }) {
          let before = others.first { pointer * 2 < $0.start + $0.end }
          if before?.id == others.first(where: { $0.start > c.start })?.id { return nil }
          var order: Object = ["do": "reorder", "clip": id]
          if let before { order["before"] = before.id }
          return Change(action: order, track: source.id, start: before?.start ?? others.last?.end ?? 0, len: 0)
        }
        action["carry"] = true
      }
      var problem: String?
      if target.kind != source.kind {
        problem = "\(target.name) holds another kind of clip."
      } else if target.clips.contains(where: { $0.id != id && $0.start < to + c.len && $0.end > to }) {
        problem = "That space on \(target.name) is taken. Drop it on a free space or another layer."
      }
      return Change(
        action: action,
        track: target.id, start: to, len: c.len, problem: problem)
    case .start:
      var lowest = 0
      if ripple {
        lowest = c.start
      } else {
        lowest = source.clips.filter { $0.id != id && $0.end <= c.start }.map(\.end).max() ?? 0
        if file != nil { lowest = max(lowest, c.start - c.src_in * 100 / speed) }
      }
      let to = min(max(snapped(c.start + by, marks, reach), lowest), c.end - 1)
      if to == c.start { return nil }
      return Change(
        action: ["do": "trim", "clip": id, "start": Double(to) / 30, "ripple": ripple],
        track: source.id, start: to, len: c.end - to)
    case .end:
      var highest = Int.max
      if let file { highest = c.start + max(1, (file.frames - c.src_in) * 100 / speed) }
      if !ripple {
        highest = min(highest, source.clips.filter { $0.id != id && $0.start >= c.end }.map(\.start).min() ?? Int.max)
      }
      let to = max(min(snapped(c.end + by, marks, reach), highest), c.start + 1)
      if to == c.end { return nil }
      return Change(
        action: ["do": "trim", "clip": id, "end": Double(to) / 30, "ripple": ripple],
        track: source.id, start: c.start, len: to - c.start)
    }
  }
}

extension Edit {
  /// The clip the playhead is on: the main track's, or else the topmost one there.
  func clip(at f: Int) -> Clip? {
    main?.clips.first { $0.start <= f && f < $0.end }
      ?? rows.lazy.compactMap { $0.clips.first { $0.start <= f && f < $0.end } }.first
  }
  /// Where one clip gives way to the next on the main track and the selected clip's track.
  func edits(with selected: Int) -> [Int] {
    let lanes = [main, track(of: selected)].compactMap { $0 }
    return Set([0, length] + lanes.flatMap(\.clips).flatMap { [$0.start, $0.end] }).sorted()
  }
}

extension Edit {
  /// The Trim tool: dragging an edit between two clips rolls it, and dragging a clip's middle slips
  /// what it shows. Nil when this drag is neither, so the ordinary trim applies.
  func retrim(clip id: Int, part: Part, by: Int) -> Change? {
    guard let track = track(of: id), let c = track.clips.first(where: { $0.id == id }) else { return nil }
    if part == .middle {
      if by == 0 { return nil }
      // Dragging right shows what came earlier, as if the footage itself were being pulled.
      return Change(
        action: ["do": "slip", "clip": id, "by": Double(-by) / 30], track: track.id, start: c.start, len: c.len,
        note: String(format: "Slip %+d frames", -by))
    }
    let before = part == .start ? track.clips.first { $0.end == c.start } : c
    let after = part == .start ? c : track.clips.first { $0.start == c.end }
    guard let left = before, let right = after else { return nil }
    let to = min(max(left.end + by, left.start + 1), right.end - 1)
    if to == left.end { return nil }
    return Change(
      action: ["do": "roll", "clip": left.id, "to": Double(to) / 30], track: track.id, start: to, len: 0,
      note: String(format: "Roll %+d frames", to - left.end))
  }
}
