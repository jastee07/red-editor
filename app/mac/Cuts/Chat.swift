import AppKit

// What the panel shows of .red/talk.json. The engine writes it, and the full editor reads the same one.
struct Talk: Decodable {
  struct Note: Decodable { let who: String, text: String }
  let notes: [Note]
  static func read(_ root: URL) -> [Note] {
    guard let data = try? Data(contentsOf: root.appendingPathComponent(".red/talk.json")) else { return [] }
    return (try? JSONDecoder().decode(Self.self, from: data))?.notes ?? []
  }
}

// The AI chosen in the full editor's settings.
func assistantName() -> String {
  let env = ProcessInfo.processInfo.environment
  let path =
    env["RED_SETTINGS_FILE"]
    ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".red/settings.json").path
  struct Settings: Decodable { let provider: String? }
  let data = try? Data(contentsOf: URL(fileURLWithPath: path))
  switch data.flatMap({ try? JSONDecoder().decode(Settings.self, from: $0) })?.provider {
  case "Codex": return "Codex"
  case "Gemini": return "Gemini"
  case "Ollama": return "Local model"
  default: return "Claude Code"
  }
}

// One `red chat` run: a message to the AI and what it says back.
final class ChatRun {
  private let process = Process()
  private(set) var cancelled = false
  init(
    _ root: URL, _ request: Object, doing: @escaping (String) -> Void,
    finished: @escaping (_ trouble: String?) -> Void
  ) throws {
    let input = Pipe(), output = Pipe()
    process.executableURL = engine
    process.arguments = ["chat", root.path]
    process.standardInput = input
    process.standardOutput = output
    process.standardError = output
    let body = try JSONSerialization.data(withJSONObject: request)
    try process.run()
    try input.fileHandleForWriting.write(contentsOf: body)
    try input.fileHandleForWriting.close()
    DispatchQueue.global(qos: .userInitiated).async { [process] in
      var rest = Data(), plain = [String](), answered = false
      while true {
        let data = output.fileHandleForReading.availableData
        if data.isEmpty { break }
        rest.append(data)
        while let end = rest.firstIndex(of: 10) {
          let line = Data(rest[rest.startIndex..<end])
          rest = Data(rest[rest.index(after: end)...])
          if let said = (try? JSONSerialization.jsonObject(with: line)) as? Object,
            let kind = said["kind"] as? String, let text = said["text"] as? String
          {
            if kind == "doing" {
              DispatchQueue.main.async { doing(text) }
            } else {
              // The answer itself is in the talk by now.
              answered = true
            }
          } else {
            plain.append(String(decoding: line, as: UTF8.self))
          }
        }
      }
      process.waitUntilExit()
      let trouble =
        process.terminationStatus == 0 || answered
        ? nil : plain.last(where: { !$0.isEmpty }) ?? "Your AI editor stopped. Send your message again."
      DispatchQueue.main.async { finished(trouble) }
    }
  }
  // Ends the AI's program and what it started. Red then records that it stopped.
  func stop(everything: Bool = false) {
    guard process.isRunning else { return }
    cancelled = true
    func children(_ pid: Int32) -> [Int32] {
      let list = (try? run(URL(fileURLWithPath: "/usr/bin/pgrep"), ["-P", String(pid)])) ?? Data()
      return String(decoding: list, as: UTF8.self).split(separator: "\n").compactMap { Int32($0) }
    }
    func end(_ pid: Int32) {
      let below = children(pid)
      kill(pid, SIGTERM)
      below.forEach(end)
    }
    let below = children(process.processIdentifier)
    below.forEach(end)
    // With nothing started yet, or the app closing, Red itself goes too.
    if everything || below.isEmpty { process.terminate() }
  }
}

// Inside a text field's delegate, `textField` means the delegate's own methods.
private func words(_ text: String, _ size: CGFloat, _ color: NSColor) -> NSTextField {
  textField(text, size, color)
}

// The chat beside the viewers. It is hidden until asked for.
final class ChatPanel: Surface, NSTextFieldDelegate {
  var send: (String) -> Void = { _ in }
  var stop: () -> Void = {}
  var fresh: () -> Void = {}
  private let heading = words("AI EDITOR", 12, .white), who = words("", 11, detail)
  private let status = words("", 11, selection)
  private let scroll = NSTextView.scrollableTextView()
  private var transcript: NSTextView { scroll.documentView as! NSTextView }
  let field = NSTextField()
  private lazy var newChat = Button("New chat") { [weak self] in self?.fresh() }
  private lazy var action = Button("Send") { [weak self] in self?.act() }
  private(set) var working = false
  private var shown = ""

  override init(frame: NSRect) {
    super.init(frame: frame)
    transcript.isEditable = false
    transcript.drawsBackground = false
    transcript.textContainerInset = NSSize(width: 6, height: 6)
    scroll.drawsBackground = false
    field.placeholderString = "Tell your editor what you want"
    field.usesSingleLineMode = false
    field.cell?.wraps = true
    field.cell?.isScrollable = false
    field.font = .systemFont(ofSize: 13)
    field.delegate = self
    for view in [heading, who, newChat, scroll, status, field, action] as [NSView] { addSubview(view) }
  }
  required init?(coder: NSCoder) { fatalError() }
  override func layout() {
    super.layout()
    let w = bounds.width, h = bounds.height
    place(heading, 12, 10, w - 110, 18)
    place(who, 12, 29, w - 110, 16)
    place(newChat, w - 92, 10, 82, 28)
    place(scroll, 4, 52, w - 8, h - 172)
    place(status, 12, h - 116, w - 24, 18)
    place(field, 10, h - 94, w - 20, 54)
    place(action, w - 86, h - 36, 78, 28)
  }
  override func draw(_ dirtyRect: NSRect) {
    box(bounds, panelFill)
    box(NSRect(x: 0, y: 0, width: 1, height: bounds.height), ink)
  }
  private func act() {
    if working { return stop() }
    submit()
  }
  func submit() {
    let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    if !working && !text.isEmpty { send(text) }
  }
  func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
    if command == #selector(NSResponder.insertNewline(_:)) {
      submit()
      return true
    }
    if command == #selector(NSResponder.cancelOperation(_:)) {
      window?.makeFirstResponder(nil)
      return true
    }
    return false
  }
  func show(working: Bool, doing: String) {
    self.working = working
    action.title = working ? "Stop" : "Send"
    newChat.isEnabled = !working
    status.stringValue = doing
  }
  func load(_ notes: [Talk.Note]) {
    who.stringValue = "\(assistantName())  ·  change it in Full editor"
    let text = NSMutableAttributedString()
    let body = NSMutableParagraphStyle()
    body.paragraphSpacing = 10
    for note in notes {
      text.append(
        NSAttributedString(
          string: note.who == "you" ? "You\n" : "Editor\n",
          attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .bold),
            .foregroundColor: note.who == "you" ? selection : accent,
          ]))
      // Review and source links only play in the full editor, so keep just what they are called.
      let words = note.text.replacingOccurrences(
        of: #"\[(review|source):[^\]]*:([^\]:]*)\]"#, with: "• $2", options: .regularExpression)
      text.append(
        NSAttributedString(
          string: words + "\n",
          attributes: [
            .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.white, .paragraphStyle: body,
          ]))
    }
    if notes.isEmpty {
      text.append(
        NSAttributedString(
          string:
            "Ask for an edit in your own words. You can name your versions, such as “use the intro from Tighter and the ending from Version 1”.",
          attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: detail]))
    }
    if text.string == shown { return }
    shown = text.string
    transcript.textStorage?.setAttributedString(text)
    transcript.scrollToEndOfDocument(nil)
  }
}
