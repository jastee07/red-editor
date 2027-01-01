// The timeline index, Color and Sound panels, and Graphics browser.
import AppKit

/// A live list alongside the timeline, backed by the same saved edit as the viewer.
final class TimelineIndex: Surface, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
  let search = NSSearchField()
  let filter = NSSegmentedControl(labels: ["All", "Clips", "Markers"], trackingMode: .selectOne, target: nil, action: nil)
  let table = NSTableView()
  private let scroll = NSScrollView()
  private let empty = textField("", 12)
  private var entries = [Entry]()
  private(set) var rows = [Entry]()
  private var clip = -1
  var choose: (Entry) -> Void = { _ in }

  override init(frame rect: NSRect) {
    super.init(frame: rect)
    wantsLayer = true
    layer?.backgroundColor = panelFill.cgColor
    search.placeholderString = "Search timeline"
    search.setAccessibilityLabel("Search timeline index")
    search.delegate = self
    filter.selectedSegment = IndexFilter.all.rawValue
    filter.segmentDistribution = .fillEqually
    filter.controlSize = .small
    filter.target = self
    filter.action = #selector(filtered)
    filter.setAccessibilityLabel("Timeline index filter")
    table.setAccessibilityLabel("Timeline index results")
    table.headerView = nil
    table.backgroundColor = panelFill
    table.rowHeight = 36
    table.autoresizingMask = [.width]
    table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
    let time = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Time"))
    time.width = 68
    time.resizingMask = []
    table.addTableColumn(time)
    table.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Item")))
    table.dataSource = self
    table.delegate = self
    table.target = self
    table.action = #selector(picked)
    scroll.documentView = table
    scroll.hasVerticalScroller = true
    scroll.scrollerStyle = .overlay
    scroll.drawsBackground = false
    empty.alignment = .center
    for view in [search, filter, scroll, empty] as [NSView] { addSubview(view) }
    filtered()
  }

  required init?(coder: NSCoder) { fatalError() }

  override func layout() {
    super.layout()
    place(search, 10, 6, bounds.width - 20, 24)
    place(filter, 10, 34, bounds.width - 20, 22)
    place(scroll, 5, 62, bounds.width - 11, bounds.height - 62)
    table.sizeLastColumnToFit()
    place(empty, 10, 76, bounds.width - 20, 22)
  }

  func reset() {
    search.stringValue = ""
    filter.selectedSegment = IndexFilter.all.rawValue
  }

  func update(_ entries: [Entry]) {
    self.entries = entries
    filtered()
  }

  func highlight(_ id: Int) {
    clip = id
    let row = rows.firstIndex { $0.clip == id }
    if let row {
      if table.selectedRow != row { table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false) }
      table.scrollRowToVisible(row)
    } else if rows.indices.contains(table.selectedRow), rows[table.selectedRow].clip != nil {
      table.deselectAll(nil)
    }
  }

  @objc func filtered() {
    let kind = IndexFilter(rawValue: filter.selectedSegment) ?? .all
    rows = kind.results(in: entries, matching: search.stringValue)
    table.deselectAll(nil)
    table.reloadData()
    empty.isHidden = !rows.isEmpty
    if search.stringValue.allSatisfy(\.isWhitespace) {
      empty.stringValue = kind == .markers ? "No markers" : kind == .clips ? "No clips" : "The timeline is empty"
    } else {
      empty.stringValue = "No matching results"
    }
    highlight(clip)
  }

  func controlTextDidChange(_ notification: Notification) { filtered() }

  func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
    guard commandSelector == #selector(NSResponder.insertNewline(_:)), !rows.isEmpty else { return false }
    table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
    table.scrollRowToVisible(0)
    picked()
    window?.makeFirstResponder(nil)
    return true
  }

  @objc func picked() {
    let row = table.selectedRow
    guard rows.indices.contains(row) else { return }
    choose(rows[row])
  }

  func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

  func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
    guard let column else { return nil }
    let entry = rows[row]
    let field = tableView.makeView(withIdentifier: column.identifier, owner: self) as? NSTextField ?? textField("")
    field.identifier = column.identifier
    field.maximumNumberOfLines = 2
    if column.identifier.rawValue == "Time" {
      field.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
      field.stringValue = stamp(entry.frame)
    } else {
      let name = NSMutableAttributedString(string: entry.title, attributes: [
        .font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white,
      ])
      if let track = entry.track {
        name.append(NSAttributedString(string: "\n" + track, attributes: [
          .font: NSFont.systemFont(ofSize: 10), .foregroundColor: detail,
        ]))
      }
      field.attributedStringValue = name
      field.toolTip = entry.title
    }
    return field
  }
}

/// The settings of one clip, changed where the video can be watched. Each change is one Undo.
final class ClipPanel: Surface {
  struct Knob {
    let key: String, name: String, lo: Double, hi: Double
    /// What an untouched clip has.
    let rest: Double
    let read: (Clip) -> Double
    let show: (Double) -> String
  }
  private static let whole: (Double) -> String = { "\(Int($0.rounded()))" }
  private static let signed: (Double) -> String = { String(format: "%+d", Int($0.rounded())) }
  private static let percent: (Double) -> String = { "\(Int($0.rounded()))%" }
  private static let seconds: (Double) -> String = { String(format: "%.1f s", $0) }
  private static let decibels: (Double) -> String = { String(format: "%+d dB", Int($0.rounded())) }

  static let color = [
    Knob(key: "brightness", name: "Brightness", lo: 50, hi: 150, rest: 100, read: { Double($0.brightness) }, show: percent),
    Knob(key: "contrast", name: "Contrast", lo: 50, hi: 150, rest: 100, read: { Double($0.contrast) }, show: percent),
    Knob(key: "saturation", name: "Saturation", lo: 0, hi: 200, rest: 100, read: { Double($0.saturation) }, show: percent),
    Knob(key: "warmth", name: "Warmth", lo: -100, hi: 100, rest: 0, read: { Double($0.warmth ?? 0) }, show: signed),
    Knob(key: "tint", name: "Tint", lo: -100, hi: 100, rest: 0, read: { Double($0.tint ?? 0) }, show: signed),
    Knob(key: "shadows", name: "Shadows", lo: -100, hi: 100, rest: 0, read: { Double($0.shadows ?? 0) }, show: signed),
    Knob(key: "highlights", name: "Highlights", lo: -100, hi: 100, rest: 0, read: { Double($0.highlights ?? 0) }, show: signed),
  ]
  static let sound = [
    Knob(key: "volume", name: "Volume", lo: 0, hi: 200, rest: 100, read: { Double($0.volume) }, show: percent),
    Knob(key: "fade_in", name: "Fade in", lo: 0, hi: 3, rest: 0, read: { Double($0.fade_in) / 30 }, show: seconds),
    Knob(key: "fade_out", name: "Fade out", lo: 0, hi: 3, rest: 0, read: { Double($0.fade_out) / 30 }, show: seconds),
    Knob(key: "clean", name: "Less noise", lo: 0, hi: 100, rest: 0, read: { Double($0.clean ?? 0) }, show: whole),
    Knob(key: "voice", name: "Clear voice", lo: 0, hi: 100, rest: 0, read: { Double($0.voice ?? 0) }, show: whole),
    Knob(key: "bass", name: "Bass", lo: -12, hi: 12, rest: 0, read: { Double($0.bass ?? 0) }, show: decibels),
    Knob(key: "treble", name: "Treble", lo: -12, hi: 12, rest: 0, read: { Double($0.treble ?? 0) }, show: decibels),
  ]

  /// A change to the shown clip, or to every picture clip.
  var change: (_ style: Object, _ everyClip: Bool) -> Void = { _, _ in }
  var improve: () -> Void = {}
  var separate: () -> Void = {}
  var record: () -> Void = {}
  var recording = false {
    didSet { microphone.title = recording ? "Stop recording" : "Record voiceover" }
  }
  private lazy var microphone = Button("Record voiceover") { [weak self] in self?.record() }
  private(set) var knobs = [Knob]()
  private var sliders = [NSSlider](), readouts = [NSTextField](), labels = [NSTextField]()
  private var buttons = [Button]()
  private let heading = textField("", 13, .white), name = textField("", 11), foot = textField("", 11)
  private(set) var clip: Clip?

  init() {
    super.init(frame: .zero)
    for view in [heading, name, foot] { addSubview(view) }
    foot.lineBreakMode = .byWordWrapping
    foot.maximumNumberOfLines = 3
  }
  required init?(coder: NSCoder) { fatalError() }

  func build(color: Bool) {
    for view in sliders as [NSView] + readouts + labels + buttons { view.removeFromSuperview() }
    knobs = color ? Self.color : Self.sound
    heading.stringValue = color ? "COLOR" : "SOUND"
    foot.stringValue =
      color ? "" : "Fades, noise, voice, bass and treble are heard in the export, not in this preview."
    sliders = []
    readouts = []
    labels = []
    for knob in knobs {
      let slider = NSSlider(value: knob.rest, minValue: knob.lo, maxValue: knob.hi, target: self, action: #selector(moved))
      let readout = textField("", 11, .white)
      readout.alignment = .right
      sliders.append(slider)
      readouts.append(readout)
      labels.append(textField(knob.name, 12))
      addSubview(labels[labels.count - 1])
      addSubview(slider)
      addSubview(readout)
    }
    if color {
      let best = Button("Improve colour") { [weak self] in self?.improve() }
      best.bezelColor = accent
      buttons = [
        best,
        Button("Use on every clip") { [weak self] in self?.everywhere() },
        Button("Reset") { [weak self] in self?.reset() },
      ]
    } else {
      let best = Button("Improve sound") { [weak self] in self?.improve() }
      best.bezelColor = accent
      buttons = [
        best,
        Button("Detach sound") { [weak self] in self?.separate() },
        Button("Reset") { [weak self] in self?.reset() },
      ]
    }
    for button in buttons { addSubview(button) }
    microphone.removeFromSuperview()
    if !color { addSubview(microphone) }
    show(clip, named: name.stringValue)
    needsLayout = true
  }

  func show(_ clip: Clip?, named: String) {
    self.clip = clip
    name.stringValue = clip == nil ? "Put the playhead on a clip, or click one." : named
    for (i, knob) in knobs.enumerated() {
      let value = clip.map(knob.read) ?? knob.rest
      sliders[i].doubleValue = value
      sliders[i].isEnabled = clip != nil
      readouts[i].stringValue = knob.show(value)
    }
    for button in buttons { button.isEnabled = clip != nil }
  }

  @objc private func moved(_ slider: NSSlider) {
    guard let i = sliders.firstIndex(of: slider) else { return }
    readouts[i].stringValue = knobs[i].show(slider.doubleValue)
    // The change is saved when the slider is let go.
    if NSApp.currentEvent?.type != .leftMouseDragged && NSApp.currentEvent?.type != .leftMouseDown { commit(knobs[i].key) }
  }
  private func value(_ i: Int, _ number: Double) -> Any {
    knobs[i].key.hasPrefix("fade") ? (number * 10).rounded() / 10 : Int(number.rounded())
  }
  /// Saves what one slider now says.
  func commit(_ key: String) {
    guard clip != nil, let i = knobs.firstIndex(where: { $0.key == key }) else { return }
    change([key: value(i, sliders[i].doubleValue)], false)
  }
  func slider(_ key: String) -> NSSlider? { knobs.firstIndex { $0.key == key }.map { sliders[$0] } }
  private func everywhere() {
    guard let clip else { return }
    var style = Object()
    for (i, knob) in knobs.enumerated() { style[knob.key] = value(i, knob.read(clip)) }
    change(style, true)
  }
  private func reset() {
    var style = Object()
    for (i, knob) in knobs.enumerated() { style[knob.key] = value(i, knob.rest) }
    change(style, false)
  }

  override func layout() {
    super.layout()
    let w = bounds.width
    place(heading, 14, 8, w - 28, 18)
    place(name, 14, 27, w - 28, 16)
    var y: CGFloat = 50
    // The rows close up in a short window.
    let step = min(27, max(22, floor((bounds.height - 190) / 7)))
    for i in sliders.indices {
      place(labels[i], 14, y + 3, 82, 18)
      place(sliders[i], 98, y, w - 166, 22)
      place(readouts[i], w - 66, y + 3, 54, 18)
      y += step
    }
    y += 6
    if let first = buttons.first { place(first, 10, y, w - 20, 30) }
    let half = floor((w - 20) / 2)
    for (i, button) in buttons.dropFirst().enumerated() { place(button, 10 + CGFloat(i) * half, y + 32, half - 2, 28) }
    y += 66
    if microphone.superview != nil {
      place(microphone, 10, y, w - 20, 30)
      y += 34
    }
    place(foot, 14, y, w - 28, 34)
  }
  override func draw(_ dirtyRect: NSRect) { box(bounds, panelFill) }
}

/// Words and motion graphics to put on the video at the playhead.
final class GraphicsList: Surface {
  struct Entry {
    let title: String, about: String
    let run: (() -> Void)?
    /// Set when the line can be dragged onto the timeline: what to do at the frame it is let go on.
    var drop: ((Int) -> Void)? = nil
  }
  /// A drag out of the list: where the pointer is, and whether it was let go. The timeline answers
  /// with the frame under it, if it is over the timeline.
  var dragged: (NSEvent, Bool) -> Int? = { _, _ in nil }
  private var pressed: (index: Int, at: CGPoint, moved: Bool)?
  var entries = [Entry]() { didSet { needsDisplay = true } }
  private var over = -1
  private func tall(_ e: Entry) -> CGFloat { e.run == nil ? 28 : e.about.isEmpty ? 30 : 46 }
  var height: CGFloat { entries.reduce(8) { $0 + tall($1) } }
  override func draw(_ dirtyRect: NSRect) {
    box(bounds, ink)
    var y: CGFloat = 4
    for (i, entry) in entries.enumerated() {
      let h = tall(entry)
      if entry.run == nil {
        label(entry.title.uppercased(), 14, y + 8, bounds.width - 24, detail, 11)
      } else {
        box(NSRect(x: 8, y: y + 2, width: bounds.width - 16, height: h - 4), i == over ? NSColor(white: 0.22, alpha: 1) : panelFill, 6)
        label(entry.title, 16, y + 7, bounds.width - 32)
        if !entry.about.isEmpty { label(entry.about, 16, y + 24, bounds.width - 32, detail, 11) }
      }
      y += h
    }
  }
  private func index(_ p: CGPoint) -> Int {
    var y: CGFloat = 4
    for (i, entry) in entries.enumerated() {
      let h = tall(entry)
      if p.y >= y && p.y < y + h { return entry.run == nil ? -1 : i }
      y += h
    }
    return -1
  }
  override func mouseMoved(with e: NSEvent) {
    over = index(point(e))
    toolTip = entries.indices.contains(over) ? entries[over].about : nil
    needsDisplay = true
  }
  override func mouseExited(with e: NSEvent) {
    over = -1
    needsDisplay = true
  }
  override func mouseDown(with e: NSEvent) {
    let i = index(point(e))
    pressed = entries.indices.contains(i) ? (i, point(e), false) : nil
  }
  override func mouseDragged(with e: NSEvent) {
    guard var now = pressed, entries[now.index].drop != nil else { return }
    let p = point(e)
    if !now.moved && hypot(p.x - now.at.x, p.y - now.at.y) < 5 { return }
    now.moved = true
    pressed = now
    NSCursor.dragCopy.set()
    _ = dragged(e, false)
  }
  override func mouseUp(with e: NSEvent) {
    guard let was = pressed, entries.indices.contains(was.index) else { return }
    pressed = nil
    NSCursor.arrow.set()
    // A click does it at the playhead, and a drag where it is let go.
    if !was.moved {
      entries[was.index].run?()
    } else if let frame = dragged(e, true) {
      entries[was.index].drop?(frame)
    }
  }

  /// The name, what it is for, of each line the engine's `templates` tool answers.
  static func templates(_ reply: String) -> [(name: String, about: String)] {
    reply.split(separator: "\n").compactMap { line in
      let parts = line.split(separator: "\"", maxSplits: 2, omittingEmptySubsequences: false)
      guard parts.count == 3, parts[0].isEmpty, let colon = parts[2].range(of: ": ") else { return nil }
      var about = String(parts[2][colon.upperBound...])
      if let end = about.range(of: ". ") { about = String(about[..<end.lowerBound]) }
      return (String(parts[1]), about)
    }
  }
}
