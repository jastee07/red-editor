// What is said in the video, a phrase to a row, in the sidebar.
import AppKit

struct Phrase {
  let from: Double, to: Double, text: String
  /// Reads the engine's transcript: "[1.20-3.40] the words said".
  static func parse(_ report: String) -> [Phrase] {
    report.split(separator: "\n").compactMap { line in
      guard line.hasPrefix("["), let close = line.firstIndex(of: "]") else { return nil }
      let times = line[line.index(after: line.startIndex)..<close].split(separator: "-")
      guard times.count == 2, let from = Double(times[0]), let to = Double(times[1]) else { return nil }
      let text = line[line.index(after: close)...].trimmingCharacters(in: .whitespaces)
      return Phrase(from: from, to: to, text: text)
    }
  }
}

final class PhraseList: Surface {
  var rows = [Phrase]() {
    didSet {
      selected = -1
      needsDisplay = true
    }
  }
  /// Shown instead of rows.
  var message = "" { didSet { needsDisplay = true } }
  var selected = -1 { didSet { needsDisplay = true } }
  var playhead = 0 { didSet { if current(oldValue) != current(playhead) { needsDisplay = true } } }
  var choose: (Int) -> Void = { _ in }
  var cut: (Phrase) -> Void = { _ in }
  let row: CGFloat = 52
  var height: CGFloat { CGFloat(max(1, rows.count)) * row }
  private func current(_ frame: Int) -> Int {
    let t = Double(frame) / 30
    return rows.firstIndex { $0.from <= t && t < $0.to } ?? -1
  }
  override func draw(_ dirtyRect: NSRect) {
    box(bounds, ink)
    if rows.isEmpty {
      wrapped(message, NSRect(x: 14, y: 14, width: bounds.width - 24, height: bounds.height - 20), detail)
      return
    }
    let now = current(playhead)
    for (i, phrase) in rows.enumerated() {
      let y = CGFloat(i) * row
      guard dirtyRect.intersects(NSRect(x: 0, y: y, width: bounds.width, height: row)) else { continue }
      if i == selected { box(NSRect(x: 5, y: y + 2, width: bounds.width - 10, height: row - 4), panelFill, 6) }
      label(stamp(Int(phrase.from * 30)), 14, y + 6, 90, i == now ? accent : detail, 10, mono: true)
      wrapped(phrase.text, NSRect(x: 14, y: y + 20, width: bounds.width - 24, height: row - 22), i == now ? accent : .white)
    }
  }
  private func wrapped(_ text: String, _ rect: NSRect, _ color: NSColor) {
    let style = NSMutableParagraphStyle()
    style.lineBreakMode = .byWordWrapping
    (text as NSString).draw(
      with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
      attributes: [.foregroundColor: color, .font: NSFont.systemFont(ofSize: 12), .paragraphStyle: style])
  }
  override func mouseDown(with e: NSEvent) {
    let i = Int(point(e).y / row)
    guard rows.indices.contains(i) else { return }
    selected = i
    choose(Int(rows[i].from * 30))
  }
  override func menu(for e: NSEvent) -> NSMenu? {
    let i = Int(point(e).y / row)
    guard rows.indices.contains(i) else { return nil }
    selected = i
    let menu = NSMenu()
    let item = NSMenuItem(title: "Cut this line from the video", action: #selector(cutSelected), keyEquivalent: "")
    item.target = self
    menu.addItem(item)
    return menu
  }
  @objc func cutSelected() {
    if rows.indices.contains(selected) { cut(rows[selected]) }
  }
}
