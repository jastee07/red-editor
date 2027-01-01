// The shortcuts window: every command with its key. Click one, then press the new key.
import AppKit

final class ShortcutList: Surface {
  var waiting: Command?
  var said: (String) -> Void = { _ in }
  let row: CGFloat = 26
  private var rows: [(heading: String?, command: Command?)] {
    var out = [(heading: String?, command: Command?)]()
    var last = ""
    for c in Command.allCases.sorted(by: { order($0) < order($1) }) {
      if c.group != last {
        last = c.group
        out.append((last, nil))
      }
      out.append((nil, c))
    }
    return out
  }
  private func order(_ c: Command) -> Int {
    let groups = ["Watch and move", "Tools", "Edit", "From the footage", "Project and view"]
    return (groups.firstIndex(of: c.group) ?? 0) * 100 + (Command.allCases.firstIndex(of: c) ?? 0)
  }
  var height: CGFloat { CGFloat(rows.count) * row + 8 }
  override var acceptsFirstResponder: Bool { true }
  override func draw(_ dirtyRect: NSRect) {
    box(bounds, ink)
    for (i, entry) in rows.enumerated() {
      let y = CGFloat(i) * row + 4
      if let heading = entry.heading {
        label(heading.uppercased(), 16, y + 8, bounds.width - 32, detail, 11)
      } else if let c = entry.command {
        if c == waiting { box(NSRect(x: 8, y: y, width: bounds.width - 16, height: row - 2), panelFill, 5) }
        label(c.label, 16, y + 4, bounds.width - 200)
        label(
          c == waiting ? "Press a key…" : Keymap.shared.names(c), bounds.width - 180, y + 4, 164,
          c == waiting ? selection : detail)
      }
    }
  }
  override func mouseDown(with e: NSEvent) {
    window?.makeFirstResponder(self)
    let i = Int((point(e).y - 4) / row)
    waiting = rows.indices.contains(i) ? rows[i].command : nil
    said(waiting == nil ? "Click a command, then press its new key." : "Press the new key, or Esc to leave it.")
    needsDisplay = true
  }
  // Returns true when the key was taken as the new shortcut.
  private func record(_ e: NSEvent) -> Bool {
    guard let command = waiting else { return false }
    if e.keyCode == 53 {
      waiting = nil
      said("Left as it was.")
    } else {
      guard let key = chord(e), key != "cmd+q", key != "cmd+," else { return true }
      do {
        let taken = try Keymap.shared.rebind(command, key)
        waiting = nil
        said(
          taken.map { "\(keyName(key)) moved here from “\($0.label)”." }
            ?? "\(command.label) is now \(keyName(key)).")
      } catch { said(error.localizedDescription) }
    }
    needsDisplay = true
    return true
  }
  override func keyDown(with e: NSEvent) {
    if !record(e) { super.keyDown(with: e) }
  }
  // Command keys would otherwise go to the menus.
  override func performKeyEquivalent(with e: NSEvent) -> Bool {
    if e.type == .keyDown && record(e) { return true }
    return super.performKeyEquivalent(with: e)
  }
}

final class ShortcutsWindow: NSObject {
  private let window: NSWindow
  private let list = ShortcutList()
  private let scroll = NSScrollView()
  private let note = NSTextField(labelWithString: "Click a command, then press its new key.")
  private lazy var reset = Button("Reset all") { [weak self] in self?.restore() }

  override init() {
    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 520, height: 560), styleMask: [.titled, .closable], backing: .buffered,
      defer: false)
    super.init()
    window.title = "Keyboard Shortcuts"
    window.appearance = NSAppearance(named: .darkAqua)
    window.isReleasedWhenClosed = false
    let root = NSView(frame: NSRect(x: 0, y: 0, width: 520, height: 560))
    place(scroll, 0, 46, 520, 514)
    scroll.hasVerticalScroller = true
    scroll.drawsBackground = false
    scroll.documentView = list
    list.frame = NSRect(x: 0, y: 0, width: 520, height: list.height)
    note.textColor = detail
    note.font = .systemFont(ofSize: 12)
    note.lineBreakMode = .byTruncatingTail
    place(note, 16, 14, 380, 18)
    place(reset, 408, 7, 100, 32)
    for view in [scroll, note, reset] as [NSView] { root.addSubview(view) }
    window.contentView = root
    list.said = { [weak self] text in self?.note.stringValue = text }
  }
  func show() {
    Keymap.shared.load()
    list.waiting = nil
    list.needsDisplay = true
    window.center()
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(list)
    list.scroll(.zero)
  }
  private func restore() {
    do {
      try Keymap.shared.reset()
      list.waiting = nil
      note.stringValue = "Every shortcut is back to the usual one."
    } catch { note.stringValue = error.localizedDescription }
    list.needsDisplay = true
  }
}
