// The words of editing, in a window of their own, opened from the menu bar. The words are the
// engine's (core/dictionary.blood).
import AppKit

struct Term {
  let topic: String, word: String, what: String, when: String, like: String, also: String

  /// What the engine's `dictionary` tool answers when nothing is looked for: a word to a line.
  static func read(_ reply: String) -> [Term] {
    reply.split(separator: "\n").compactMap { line in
      let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
      return f.count == 6 ? Term(topic: f[0], word: f[1], what: f[2], when: f[3], like: f[4], also: f[5]) : nil
    }
  }
  func matches(_ find: String) -> Bool {
    find.isEmpty || [word, what, also, topic].contains { $0.localizedCaseInsensitiveContains(find) }
  }
}

final class DictionaryWindow: NSObject, NSSearchFieldDelegate {
  let window: NSWindow
  private let search = NSSearchField()
  private let scroll = NSTextView.scrollableTextView()
  private var page: NSTextView? { scroll.documentView as? NSTextView }
  var terms = [Term]() { didSet { fill() } }
  var text: String { page?.string ?? "" }

  override init() {
    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 440, height: 600), styleMask: [.titled, .closable, .resizable],
      backing: .buffered, defer: false)
    super.init()
    window.title = "Editing Dictionary"
    window.appearance = NSAppearance(named: .darkAqua)
    window.isReleasedWhenClosed = false
    window.contentMinSize = NSSize(width: 320, height: 300)
    let content = NSView(frame: NSRect(x: 0, y: 0, width: 440, height: 600))
    search.frame = NSRect(x: 12, y: 564, width: 416, height: 26)
    search.autoresizingMask = [.width, .minYMargin]
    search.placeholderString = "Search words, or say what you mean"
    search.delegate = self
    scroll.frame = NSRect(x: 0, y: 0, width: 440, height: 554)
    scroll.autoresizingMask = [.width, .height]
    page?.isEditable = false
    page?.textContainerInset = NSSize(width: 10, height: 10)
    content.addSubview(search)
    content.addSubview(scroll)
    window.contentView = content
    window.center()
  }

  func show() {
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(search)
  }
  func controlTextDidChange(_ notification: Notification) { fill() }

  func find(_ words: String) {
    search.stringValue = words
    fill()
  }
  private func fill() {
    let out = NSMutableAttributedString()
    func add(_ text: String, _ size: CGFloat, _ color: NSColor, _ weight: NSFont.Weight = .regular, gap: CGFloat = 3) {
      let style = NSMutableParagraphStyle()
      style.paragraphSpacing = gap
      out.append(
        NSAttributedString(
          string: text + "\n",
          attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: style]))
    }
    let find = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    var topic = ""
    for term in terms where term.matches(find) {
      if term.topic != topic {
        topic = term.topic
        add(topic.uppercased(), 11, detail, .semibold, gap: 8)
      }
      add(term.word, 14, .white, .semibold)
      add(term.what, 12, .white)
      add("Use it: \(term.when)", 12, detail)
      add("Looks like: \(term.like)", 12, detail, gap: 16)
    }
    if out.length == 0 { add(terms.isEmpty ? "Loading…" : "No word like that.", 12, detail) }
    page?.textStorage?.setAttributedString(out)
    page?.scroll(.zero)
  }
}
