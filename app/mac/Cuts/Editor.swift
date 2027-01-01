import AVFoundation
import AppKit
import UniformTypeIdentifiers

final class Button: NSButton {
  var handler: () -> Void = {}
  init(_ text: String, _ action: @escaping () -> Void) {
    super.init(frame: .zero)
    title = text
    handler = action
    target = self
    self.action = #selector(performAction)
    bezelStyle = .rounded
    font = .systemFont(ofSize: 12, weight: .medium)
  }
  required init?(coder: NSCoder) { fatalError() }
  @objc func performAction() { handler() }
}
func textField(_ title: String, _ size: CGFloat = 12, _ color: NSColor = detail) -> NSTextField {
  let field = NSTextField(labelWithString: title)
  field.textColor = color
  field.font = .systemFont(ofSize: size, weight: .medium)
  field.lineBreakMode = .byTruncatingTail
  return field
}
func place(_ view: NSView, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
  view.frame = NSRect(x: x, y: y, width: max(w, 1), height: max(h, 1))
}
struct Mark {
  var lo: Int = 0, hi: Int = 0, cursor: Int = 0
  mutating func setIn(_ f: Int) {
    lo = f
    hi = max(hi, f + 1)
  }
  mutating func setOut(_ f: Int) {
    hi = f + 1
    lo = min(lo, f)
  }
}

final class Editor: Surface {
  /// The three views of the one window. The project, the timeline and the playhead stay as they are.
  enum Page: Int { case edit, color, sound }
  /// What the sidebar shows. The transcript (words) and the versions are reached from the menus.
  enum Tab: Int { case footage, graphics, sounds, words, versions }
  private(set) var page = Page.edit
  private(set) var tab = Tab.footage
  let pages = NSSegmentedControl(labels: ["Edit", "Color", "Sound"], trackingMode: .selectOne, target: nil, action: nil)
  let panel = ClipPanel()
  let graphics = GraphicsList()
  private var templates = [(name: String, about: String)]()
  let source = Monitor(), program = Monitor(), browser = Browser(), timeline = Timeline()
  let timelineIndex = TimelineIndex()
  let handles = Handles()
  let titles = TitleLayer()
  let phrases = PhraseList()
  var popover: NSPopover?
  var inspector: Inspector?
  var findings = [Finding]()
  var heardRevision = -1
  let listening = DispatchQueue(label: "red.transcript", qos: .userInitiated)
  let sourceBar = Strip(), programBar = Strip()
  let welcome = Welcome()
  private let steps = StepBar()
  private lazy var shortcuts = ShortcutsWindow()
  private(set) lazy var dictionary = DictionaryWindow()
  private let scroll = NSScrollView()
  private let title = textField("Red   /   Cuts", 15, .white)
  let tabs = NSSegmentedControl(labels: ["Footage", "Graphics", "Sounds"], trackingMode: .selectOne, target: nil, action: nil)
  let versionList = VersionList()
  // The other version in the left viewer, if it is showing one instead of footage.
  private(set) var viewed: (version: Version, edit: Edit)?
  private var versionMarks = [Int: Mark]()
  private var sourceMark: Mark? { viewed.map { versionMarks[$0.version.version] } ?? marks[browser.selected] }
  private let leftTitle = textField("SOURCE", 12), rightTitle = textField("TIMELINE", 12)
  private let leftTime = textField("", 12, .white), rightTime = textField("", 12, .white)
  private let range = textField("", 12, selection),
    note = textField("")
  private let progress = textField("", 11), warning = textField("", 11, selection)
  let versionMenu = NSPopUpButton(frame: .zero, pullsDown: true)
  private var top = [Button](), a = [Button](), b = [Button](), tools = [Button]()
  private lazy var addButton = Button("+  Add footage") { [weak self] in self?.importMedia() }
  private lazy var indexButton = Button("Index") { [weak self] in self?.toggleIndex() }
  private lazy var reveal = Button("Show in Finder") { [weak self] in self?.showExport() }
  private lazy var deleteTool = Button("Delete") { [weak self] in self?.removeClip() }
  lazy var adjustTool = Button("Adjust") { [weak self] in self?.adjust() }
  private lazy var zoomOut = Button("−") { [weak self] in self?.zoom(0.5) }
  private lazy var zoomIn = Button("+") { [weak self] in self?.zoom(2) }
  private var exported: URL?
  var keysChanged: () -> Void = {}
  var recording: Recording?
  let toolPick = NSSegmentedControl(labels: ["Select", "Trim", "Blade", "Range", "Position"], trackingMode: .selectOne, target: nil, action: nil)
  /// The inspector beside the viewers, in place of the chat, once it is asked for.
  private(set) var side: Inspector?
  private let sideScroll = NSScrollView()
  private(set) var inspecting = false
  private var sideShows = ""
  /// Clips taken with Copy, as they were saved.
  private var clipboard = [Object]()
  private var trimmed = false
  private var sourceMode = "", timelineMode = ""
  private var activeSource = true
  private(set) var root: URL?
  private(set) var project: Project?
  private var library: Library?
  private var queue = ProxyQueue()
  private let thumbs = DispatchQueue(label: "red.thumbnails", qos: .utility)
  private var marks = [Int: Mark]()
  private var selected: Media? { project?.edit.media(browser.selected) }
  private var busy = false
  private var active: Monitor { activeSource ? source : program }
  private var delayedSwap = false
  private var token = UUID().uuidString
  private var lastError = ""
  private var observer: Any?
  let meter = Meter()
  /// Narrows the footage to names and keywords holding what is typed.
  let search = NSSearchField()
  private var hideRejected = true, favoritesOnly = false
  private var released: Any?
  /// K held down makes J and L step a frame at a time.
  private var stopHeld = false
  private(set) var fullScreen: NSPanel?
  private var clicks: Any?
  let chat = ChatPanel()
  private lazy var chatButton = Button("Chat") { [weak self] in self?.toggleChat() }
  private var chatRun: ChatRun?
  var chatting: Bool { chatRun != nil }
  var saving: Bool { busy }
  private var seen: Date?
  private var footage = FootageWatch()
  private var adding = false

  override init(frame rect: NSRect) {
    super.init(frame: rect)
    wantsLayer = true
    layer?.backgroundColor = ink.cgColor
    scroll.documentView = browser
    scroll.hasVerticalScroller = true
    scroll.drawsBackground = false
    scroll.scrollerStyle = .overlay
    for view: RangeSurface in [browser, sourceBar] { view.destination = timeline }
    sourceBar.source = true
    leftTime.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    rightTime.font = leftTime.font
    leftTime.alignment = .right
    rightTime.alignment = .right
    top = [
      Button("Videos") { [weak self] in self?.showWelcome() },
      Button("Export…") { [weak self] in self?.export() },
    ]
    top.last?.bezelColor = accent
    a = [
      Button("Play") { [weak self] in self?.play(true) },
      Button("Mark start") { [weak self] in self?.mark("i") },
      Button("Mark end") { [weak self] in self?.mark("o") },
      Button("Whole clip") { [weak self] in self?.mark("x") },
      Button("Add to video") { [weak self] in self?.placeRange(insert: false) },
      Button("Insert at playhead") { [weak self] in self?.placeRange(insert: true) },
    ]
    a[4].bezelColor = accent
    b = [Button("Play") { [weak self] in self?.play(false) }]
    let fixes = Button("Fix ▾") {}
    fixes.handler = { [weak self, weak fixes] in if let fixes { self?.fixMenu(from: fixes) } }
    tools = [
      Button("Undo") { [weak self] in self?.commit(nil) },
      Button("Redo") { [weak self] in self?.commit(nil, redo: true) },
      Button("Split") { [weak self] in self?.split() },
      deleteTool,
      adjustTool,
      fixes,
      zoomOut,
      zoomIn,
    ]
    let views: [NSView] = [
      title, tabs, leftTitle, rightTitle, leftTime, rightTime, source, program, titles, handles,
      sourceBar, programBar, scroll, timeline, timelineIndex, range, note, progress, warning,
    ]
    for view in views { addSubview(view) }
    versionMenu.font = .systemFont(ofSize: 12, weight: .medium)
    versionMenu.autoenablesItems = false
    (versionMenu.cell as? NSPopUpButtonCell)?.lineBreakMode = .byTruncatingTail
    addSubview(versionMenu)
    listVersions()
    for button in top + a + b + tools + [chatButton, indexButton, addButton, reveal] { addSubview(button) }
    indexButton.setButtonType(.pushOnPushOff)
    timelineIndex.isHidden = true
    timelineIndex.choose = { [weak self] entry in
      guard let self else { return }
      self.jump(false, entry.frame)
      self.timeline.range = nil
      self.timeline.selected = entry.clip ?? -1
      self.timeline.follow()
    }
    reveal.isHidden = true
    reveal.controlSize = .small
    note.alignment = .right
    chat.isHidden = true
    addSubview(chat)
    chat.send = { [weak self] text in self?.ask(text) }
    chat.stop = { [weak self] in self?.chatRun?.stop() }
    chat.fresh = { [weak self] in self?.newChat() }
    chat.failed = { [weak self] error in self?.report(error) }
    // A click anywhere else gives the keys back to the editor.
    clicks = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] e in
      guard let self, let window = self.window, e.window == window,
        window.firstResponder is NSTextView || window.firstResponder === self.timelineIndex.table
      else { return e }
      let panels: [NSView] = [self.chat, self.sideScroll, self.timelineIndex]
      if !panels.contains(where: {
        !$0.isHidden && $0.bounds.contains($0.convert(e.locationInWindow, from: nil))
      }) {
        window.makeFirstResponder(nil)
      }
      return e
    }
    // Each name takes the room its own word needs.
    tabs.controlSize = .small
    tabs.font = .systemFont(ofSize: 11, weight: .medium)
    tabs.segmentDistribution = .fillProportionally
    tabs.selectedSegment = 0
    tabs.target = self
    tabs.action = #selector(chooseTab)
    pages.selectedSegment = 0
    pages.target = self
    pages.action = #selector(choosePage)
    pages.segmentStyle = .rounded
    addSubview(pages)
    panel.isHidden = true
    addSubview(panel)
    panel.change = { [weak self] style, every in self?.restyle(style, everyClip: every) }
    panel.improve = { [weak self] in
      guard let self, let clip = self.panel.clip else { return }
      if self.page == .color { self.fixColor(clip.id) } else { self.fixSound(clip.id) }
    }
    panel.separate = { [weak self] in self?.separateSound() }
    panel.record = { [weak self] in self?.toggleRecording() }
    versionList.choose = { [weak self] id in self?.view(version: id) }
    phrases.choose = { [weak self] f in self?.jump(false, f) }
    phrases.cut = { [weak self] phrase in self?.cut(phrase) }
    timeline.opened = { [weak self] id in
      self?.timeline.selected = id
      self?.adjust()
    }
    addSubview(steps)
    addSubview(welcome)
    welcome.create = { [weak self] shape in self?.newProject(shape) }
    welcome.browse = { [weak self] in self?.openPanel() }
    welcome.open = { [weak self] url in self?.open(url) }
    welcome.refresh()
    steps.run = { [weak self] action in self?.take(action) }
    steps.hide = { [weak self] in self?.toggleSteps() }
    Keymap.shared.changed = { [weak self] in
      self?.sync()
      self?.keysChanged()
    }
    source.clicked = { [weak self] in self?.focus(true) }
    program.clicked = { [weak self] in self?.focus(false) }
    source.moved = { [weak self] in self?.refreshCursor(true) }
    program.moved = { [weak self] in self?.refreshCursor(false) }
    sourceBar.focus = source.clicked
    programBar.focus = program.clicked
    sourceBar.change = { [weak self] f in self?.jump(true, f) }
    programBar.change = { [weak self] f in self?.jump(false, f) }
    browser.choose = { [weak self] id, pos in self?.choose(id, pos) }
    timeline.seek = programBar.change
    timeline.art.ready = { [weak self] in self?.timeline.needsDisplay = true }
    timeline.skimmed = { [weak self] f in self?.skim(f) }
    timeline.blade = { [weak self] clip, f in self?.cutClip(clip, at: f) }
    toolPick.selectedSegment = 0
    toolPick.controlSize = .small
    toolPick.font = .systemFont(ofSize: 11, weight: .medium)
    toolPick.target = self
    toolPick.action = #selector(chooseTool)
    addSubview(toolPick)
    addSubview(meter)
    search.placeholderString = "Search names and keywords"
    search.controlSize = .small
    search.target = self
    search.action = #selector(searched)
    search.sendsSearchStringImmediately = true
    addSubview(search)
    sideScroll.hasVerticalScroller = true
    sideScroll.scrollerStyle = .overlay
    sideScroll.drawsBackground = true
    sideScroll.backgroundColor = panelFill
    sideScroll.isHidden = true
    addSubview(sideScroll)
    timeline.change = { [weak self] action, clip, why in
      if let why {
        self?.report(problem(why))
      } else {
        self?.commit(action, keep: clip)
      }
    }
    handles.wantsLayer = true
    handles.clicked = program.clicked
    handles.change = { [weak self] action, clip in self?.commit(action, keep: clip) }
    timeline.picked = { [weak self] id in
      self?.handles.selected = id
      if let self, !self.timelineIndex.isHidden { self.timelineIndex.highlight(id) }
      self?.selectionChanged()
    }
    timeline.menuFor = { [weak self] onClip in self?.chatting == false ? self?.clipMenu(onClip) : nil }
    timeline.duplicate = { [weak self] clip, track, at in self?.duplicate(clip, onto: track, at: at) }
    timeline.drop = { [weak self] track, at in self?.placeRange(insert: true, track: track, at: at)
    }
    sync()
    observer = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
      guard let self, self.window?.isKeyWindow == true, self.window?.attachedSheet == nil else {
        return e
      }
      let pressed = chord(e)
      let command = pressed.flatMap { Keymap.shared.command(for: $0) }
      // With no video open there is only starting or opening one.
      if !self.welcome.isHidden {
        if command == .CutsNew || command == .CutsOpen { return self.key(e) ? nil : e }
        return e
      }
      // A chat key held with Command works while typing too.
      if command == .CutsChat && pressed?.hasPrefix("cmd+") == true {
        if !e.isARepeat { self.toggleChat() }
        return nil
      }
      if command == .CutsIndex && pressed?.hasPrefix("cmd+") == true {
        if !e.isARepeat { self.toggleIndex() }
        return nil
      }
      if self.window?.firstResponder === self.timelineIndex.table,
        e.modifierFlags.intersection([.command, .control, .option]).isEmpty
      {
        switch e.keyCode {
        case 125, 126: return e
        case 36, 76:
          self.timelineIndex.picked()
          self.window?.makeFirstResponder(nil)
          return nil
        default: break
        }
      }
      // Leave typing shortcuts to the field editor and let people copy a transcript selection.
      if let text = self.window?.firstResponder as? NSTextView,
        text.isEditable || command == .Copy || command == .CutsSelectAll
      {
        return e
      }
      if e.keyCode == 53, NSEvent.pressedMouseButtons != 0 {
        for view: RangeSurface in [self.browser, self.sourceBar] {
          view.cancelRange()
        }
        self.timeline.cancelDrag()
        self.handles.cancel()
        return nil
      }
      if e.keyCode == 53 && self.fullScreen != nil {
        self.toggleFullScreen()
        return nil
      }
      // Escape also drops a marked range, and then the selection.
      if e.keyCode == 53 && self.handles.drawing == nil {
        if self.timeline.range != nil {
          self.timeline.range = nil
        } else {
          self.timeline.selected = -1
          self.timeline.needsDisplay = true
        }
        return nil
      }
      // Return, Escape and Delete belong to a mask being drawn.
      if self.handles.drawing != nil {
        switch e.keyCode {
        case 36, 76: self.handles.finishDrawing()
        case 53: self.handles.drawing = nil
        case 51: _ = self.handles.drawing?.popLast()
        default: return self.key(e) ? nil : e
        }
        return nil
      }
      return self.key(e) ? nil : e
    }
    released = NSEvent.addLocalMonitorForEvents(matching: .keyUp) { [weak self] e in
      self?.letGo(e)
      return e
    }
    Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in self?.check() }
  }
  required init?(coder: NSCoder) { fatalError() }
  /// A key coming up: letting go of the stop key ends frame stepping.
  func letGo(_ e: NSEvent) {
    if let pressed = chord(e), Keymap.shared.command(for: pressed) == .Stop { stopHeld = false }
  }
  override func layout() {
    super.layout()
    let inspector: CGFloat = inspecting && page == .edit ? 340 : 0
    let side = inspector > 0 ? inspector : chat.isHidden ? 0 : min(340, max(280, floor(bounds.width * 0.22)))
    let w = bounds.width - side
    let h = bounds.height
    place(chat, w, 44, side, h - 73)
    sideScroll.isHidden = inspector == 0
    place(sideScroll, w, 44, side, h - 73)
    // Edit has the footage and both viewers. Color and Sound have the video, large, and its settings.
    let editing = page == .edit
    let sidebar = editing ? min(300, max(240, w * 0.20)) : 0
    let settings = editing ? 0 : min(340, max(290, floor(w * 0.24)))
    let col = editing ? floor((w - sidebar - 42) / 2) : w - settings - 28
    let x = sidebar + 14
    let y = editing ? x + col + 14 : 14
    let bottom = h - max(215, CGFloat(timeline.lanes.count) * timeline.row + 62)
    let viewer = max(130, editing ? bottom - 211 : bottom - 175)
    let titleWidth = max(60, min(bounds.width - 860, title.intrinsicContentSize.width + 4))
    place(title, 15, 13, titleWidth, 24)
    place(versionMenu, 25 + titleWidth, 9, 180, 28)
    var offset: CGFloat = bounds.width - 12
    for (button, width) in zip(top.reversed(), [95, 80] as [CGFloat]) {
      offset -= width
      place(button, offset, 7, width - 4, 32)
    }
    offset -= 88
    place(chatButton, offset, 7, 84, 32)
    offset -= 62
    place(indexButton, offset, 7, 58, 32)
    let switcher: CGFloat = 228
    let middle = min(max(versionMenu.frame.maxX + 12, floor((bounds.width - switcher) / 2)), offset - switcher - 8)
    place(pages, middle, 10, switcher, 24)
    let progressX = max(pages.frame.maxX + 8, offset - 345)
    place(progress, progressX, 15, min(330, offset - progressX - 6), 18)
    let editOnly: [NSView] = [tabs, scroll, source, sourceBar, leftTitle, leftTime, range]
    for view in editOnly { view.isHidden = !editing }
    addButton.isHidden = !editing || (tab != .footage && tab != .sounds)
    panel.isHidden = editing
    for (i, button) in a.enumerated() { button.isHidden = !editing || (i == 3 && !trimmed) }
    place(tabs, 6, 51, sidebar - 12, 22)
    let listed = tab == .footage || tab == .sounds
    let listTop: CGFloat = listed ? 140 : 80
    search.isHidden = !editing || !listed
    place(search, 10, 113, sidebar - 20, 22)
    place(addButton, 10, 78, sidebar - 20, 30)
    place(scroll, 0, listTop, sidebar, bottom - 32 - listTop)
    browser.frame = NSRect(
      x: 0, y: 0, width: scroll.contentSize.width,
      height: max(scroll.contentSize.height, CGFloat(browser.media.count) * browser.row))
    phrases.frame = NSRect(
      x: 0, y: 0, width: scroll.contentSize.width, height: max(scroll.contentSize.height, phrases.height))
    versionList.frame = NSRect(
      x: 0, y: 0, width: scroll.contentSize.width,
      height: max(scroll.contentSize.height, CGFloat(versionList.rows.count + 1) * versionList.row))
    graphics.frame = NSRect(
      x: 0, y: 0, width: scroll.contentSize.width, height: max(scroll.contentSize.height, graphics.height))
    for (origin, header, clock, view, bar, buttons) in [
      (x, leftTitle, leftTime, source, sourceBar, a),
      (y, rightTitle, rightTime, program, programBar, b),
    ] {
      place(header, origin, 54, col - 201, 20)
      place(clock, origin + col - 200, 54, 200, 20)
      place(view, origin, 78, col, viewer)
      place(bar, origin, 78 + viewer, col, 35)
      var dx = origin - 4
      for button in buttons.prefix(4) where !button.isHidden {
        let width = max(62, button.intrinsicContentSize.width + 14) + 2
        place(button, dx, viewer + 117, width - 2, 30)
        dx += width
      }
    }
    var add = x - 4
    for button in a.dropFirst(4) {
      let width = button.intrinsicContentSize.width + 18
      place(button, add, viewer + 150, width, 30)
      add += width + 2
    }
    place(titles, y, 78, col, viewer)
    meter.isHidden = !editing
    place(meter, y + 90, viewer + 124, min(180, col - 90), 14)
    place(handles, y, 78, col, viewer)
    titles.needsDisplay = true
    place(range, add + 8, viewer + 156, x + col - add - 8, 18)
    if editing {
      place(warning, y, viewer + 152, col, 20)
    } else {
      place(warning, y + 74, viewer + 122, col - 74, 20)
    }
    place(panel, w - settings, 46, settings, bottom - 46 - 28)
    place(toolPick, 8, bottom - 22, 290, 24)
    var dx: CGFloat = 306
    for button in tools where !button.isHidden {
      // A little more than the button asks for, or its title is cut short.
      let width = max(42, button.intrinsicContentSize.width + 14)
      place(button, dx, bottom - 24, width - 4, 28)
      dx += width
    }
    let timelineHeight = h - bottom - 37
    let indexWidth: CGFloat = timelineIndex.isHidden ? 0 : 246
    place(timelineIndex, 0, bottom + 8, indexWidth, timelineHeight)
    place(timeline, indexWidth, bottom + 8, w - indexWidth, timelineHeight)
    let stepWidth = steps.isHidden ? 0 : floor(bounds.width * 0.68)
    place(steps, 14, h - 29, stepWidth, 29)
    let right = reveal.isHidden ? bounds.width - 14 : bounds.width - 134
    place(reveal, bounds.width - 126, h - 27, 114, 24)
    place(note, stepWidth + 26, h - 23, right - stepWidth - 26, 18)
    place(welcome, 0, 0, bounds.width, h - 29)
  }
  override func draw(_ dirtyRect: NSRect) {
    box(NSRect(x: 0, y: 0, width: bounds.width, height: 44), panelFill)
    box(NSRect(x: 0, y: bounds.height - 29, width: bounds.width, height: 29), panelFill)
    box(NSRect(x: 0, y: 0, width: 5, height: 44), accent)
  }

  func openPanel() {
    let p = NSOpenPanel()
    p.canChooseFiles = false
    p.canChooseDirectories = true
    p.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Red")
    p.prompt = "Open project"
    if p.runModal() == .OK, let url = p.url { open(url) }
  }
  func newProject(_ shape: String = "youtube") {
    guard !busy && !chatting else { return }
    let p = NSSavePanel()
    p.title = "New video"
    p.nameFieldStringValue = "Untitled video"
    p.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Red")
    guard p.runModal() == .OK, let url = p.url else { return }
    guard !FileManager.default.fileExists(atPath: url.path) else {
      report(problem("“\(url.lastPathComponent)” is already there. Choose another name."))
      return
    }
    do {
      try run(engine, ["new", url.path, shape])
      open(url)
    } catch { report(error) }
  }
  func showWelcome() {
    guard !busy && !chatting else { return }
    stopRecording(keep: false)
    source.pause()
    program.pause()
    welcome.refresh()
    welcome.isHidden = false
    say("")
    steps.isHidden = true
    window?.makeFirstResponder(nil)
    needsLayout = true
  }
  func showShortcuts() { shortcuts.show() }
  func showDictionary() {
    loadDictionary()
    dictionary.show()
  }
  /// The words are the same for every video, so they are asked for once.
  func loadDictionary() {
    guard let root, dictionary.terms.isEmpty else { return }
    DispatchQueue.global(qos: .userInitiated).async {
      let reply = (try? Project.call(root, "dictionary", ["find": ""])) ?? ""
      DispatchQueue.main.async { [weak self] in self?.dictionary.terms = Term.read(reply) }
    }
  }
  var stepsHidden: Bool { UserDefaults.standard.bool(forKey: "redCutsHideSteps") }
  func toggleSteps() {
    UserDefaults.standard.set(!stepsHidden, forKey: "redCutsHideSteps")
    sync()
  }
  private func take(_ action: NextStep.Action) {
    switch action {
    case .addFootage: importMedia()
    case .addToVideo: placeRange(insert: false)
    case .playThrough:
      jump(false, 0)
      if !program.playing { play(false) }
    case .export: export()
    }
  }
  func open(_ folder: URL) {
    guard !busy && !chatting else { return }
    stopRecording(keep: false)
    let dir = URL(fileURLWithPath: folder.path, isDirectory: true)
    do {
      let p = try Project.read(dir)
      queue.cancel()
      queue = ProxyQueue()
      library = Library(dir)
      root = dir
      seen = nil
      footage = FootageWatch()
      sourceMode = ""
      source.load(nil, length: 0, at: 0)
      timelineMode = ""
      program.load(nil, length: 0, at: 0)
      browser.selected = -1
      viewed = nil
      versionMarks.removeAll()
      titles.root = dir
      popover?.close()
      heardRevision = -1
      phrases.rows = []
      templates = []
      tab = .footage
      tabs.selectedSegment = 0
      scroll.documentView = browser
      page = .edit
      pages.selectedSegment = 0
      marks.removeAll()
      clipboard = []
      timeline.skim = nil
      timeline.range = nil
      timelineIndex.reset()
      sideShows = ""
      browser.images.removeAll()
      timeline.left = 0
      timeline.zoom = 1
      progress.stringValue = ""
      title.stringValue = "Red   /   \(dir.lastPathComponent)"
      window?.title = "Red Cuts  —  \(dir.lastPathComponent)"
      UserDefaults.standard.set(dir.path, forKey: "redCutsLastProject")
      apply(p)
      chat.load(Talk.read(dir))
      chat.show(working: false, doing: "")
      say("")
      exported = nil
      reveal.isHidden = true
      welcome.isHidden = true
      rememberProject(dir)
      sync()
      needsLayout = true
      loadTemplates()
    } catch { report(problem("Choose a Red project folder. \(error.localizedDescription)")) }
  }
  private func apply(_ p: Project) {
    guard let root, let lib = library else { return }
    project = p
    token = UUID().uuidString
    timeline.art.use(lib)
    timeline.edit = p.edit
    handles.edit = p.edit
    titles.edit = p.edit
    timeline.selected = -1
    if !timelineIndex.isHidden { timelineIndex.update(p.edit.index) }
    listVersions()
    let media = p.edit.media.filter { ["video", "audio", "image"].contains($0.kind) }
    for m in media where m.kind == "image" { still(m, root, lib) }
    listMedia()
    for m in media where m.eligible {
      if let url = try? m.proxy(root), FileManager.default.fileExists(atPath: url.path) {
        lib.proxies[m.id] = url
      } else {
        lib.proxies.removeValue(forKey: m.id)
        queue.add(
          m, root: root,
          progress: { [weak self] message in
            if self?.library === lib { self?.progress.stringValue = message }
          },
          done: { [weak self] ready in
            guard let self, self.library === lib else { return }
            if let ready {
              lib.proxies[m.id] = ready
              self.delayedSwap = true
              self.progress.stringValue = ""
            } else {
              self.progress.stringValue = ""
            }
          })
      }
    }
    browser.proxies = Set(media.filter { $0.kind == "video" && lib.proxies[$0.id] != nil }.map(\.id))
    for m in media where m.kind == "video" && browser.images[m.id] == nil {
      thumbnails(m, lib)
    }
    if media.isEmpty {
      browser.selected = -1
      sourceMode = ""
      source.load(nil, length: 0, at: 0)
    }
    if viewed == nil, selected == nil,
      let m = media.first(where: { $0.id == p.edit.main?.clips.first?.media }) ?? media.first
    {
      choose(m.id, nil)
    }
    refreshVersions()
    rebuild()
    if tab == .words { loadWords() }
    needsLayout = true
    browser.needsDisplay = true
    sync()
  }
  private func still(_ m: Media, _ root: URL, _ lib: Library) {
    guard lib.proxies[m.id] == nil else { return }
    let movie = root.appendingPathComponent(".red/cache/still-\(m.id).mp4")
    do {
      try Stills.movie(m.file(root), to: movie)
      lib.proxies[m.id] = movie
      if let picture = Stills.picture(m.file(root), max: 220) {
        browser.images[m.id] = [1: NSImage(cgImage: picture, size: .zero)]
      }
    } catch { report(error) }
  }
  private func thumbnails(_ m: Media, _ lib: Library) {
    let asset = lib.asset(m, video: true)
    browser.images[m.id] = [:]
    thumbs.async {
      let generator = AVAssetImageGenerator(asset: asset)
      generator.maximumSize = CGSize(width: 220, height: 128)
      generator.appliesPreferredTrackTransform = true
      for n in 0..<3 {
        if let img = try? generator.copyCGImage(
          at: time(m.frames * (2 * n + 1) / 6), actualTime: nil)
        {
          DispatchQueue.main.async { [weak self] in
            guard let self, self.library === lib else { return }
            self.browser.images[m.id]?[n] = NSImage(cgImage: img, size: .zero)
            self.browser.needsDisplay = true
          }
        }
      }
    }
  }
  private func rebuild() {
    guard let edit = project?.edit, let library else { return }
    do {
      let (item, simple) = try library.timeline(edit)
      warning.stringValue = simple ? "Some effects only show in the exported video." : ""
      timelineMode = library.videoLabel(item)
      program.load(item, length: edit.length, at: program.cursorFrame)
    } catch {
      timelineMode = ""
      program.load(nil, length: 0, at: 0)
      report(error)
    }
  }
  @objc private func chooseTab() {
    if let picked = Tab(rawValue: tabs.selectedSegment) { showTab(picked) }
  }
  func showTab(_ next: Tab) {
    if page != .edit { show(.edit) }
    tab = next
    tabs.selectedSegment = next == .versions || next == .words ? -1 : next.rawValue
    switch next {
    case .footage, .sounds:
      scroll.documentView = browser
      showFootage()
      listMedia()
      addButton.title = next == .sounds ? "+  Add sound" : "+  Add footage"
    case .graphics:
      scroll.documentView = graphics
      showFootage()
      listGraphics()
    case .words:
      scroll.documentView = phrases
      showFootage()
      loadWords()
    case .versions:
      scroll.documentView = versionList
      refreshVersions()
    }
    needsLayout = true
  }
  // Footage lists what is seen, Sounds what is only heard.
  private func listMedia() {
    let kinds: Set = tab == .sounds ? ["audio"] : ["video", "image"]
    browser.ratings = ratings()
    browser.keywords = keywords()
    let typed = search.stringValue.trimmingCharacters(in: .whitespaces)
    browser.media =
      project?.edit.media.filter {
        let mark = browser.ratings[$0.id] ?? 0
        return kinds.contains($0.kind) && (!favoritesOnly || mark > 0) && (!hideRejected || mark >= 0)
          && (typed.isEmpty || $0.name.localizedCaseInsensitiveContains(typed)
            || browser.keywords[$0.id]?.localizedCaseInsensitiveContains(typed) == true)
      } ?? []
    browser.empty = tab == .sounds ? "Your sounds and music show here." : "Your footage shows here."
    browser.needsDisplay = true
  }
  // Ratings are this person's notes on the files, kept beside the project and out of its history.
  private var ratingsFile: URL? { root?.appendingPathComponent(".red/ratings.json") }
  private func ratings() -> [Int: Int] {
    guard let file = ratingsFile, let data = try? Data(contentsOf: file),
      let saved = (try? JSONSerialization.jsonObject(with: data)) as? [String: Int]
    else { return [:] }
    return Dictionary(saved.compactMap { k, v in Int(k).map { ($0, v) } }, uniquingKeysWith: { a, _ in a })
  }
  /// F, U and Delete on the footage: 1 is a favorite, -1 rejected and 0 neither.
  func rate(_ mark: Int) {
    guard let file = ratingsFile, viewed == nil, browser.selected >= 0 else { return }
    var all = ratings()
    all[browser.selected] = mark == 0 ? nil : mark
    let saved = Dictionary(uniqueKeysWithValues: all.map { ("\($0.key)", $0.value) })
    do { try JSONSerialization.data(withJSONObject: saved).write(to: file, options: .atomic) } catch {
      return report(error)
    }
    listMedia()
    needsLayout = true
    say(mark > 0 ? "Marked as a favorite" : mark < 0 ? "Rejected" : "Rating removed")
  }
  func toggleRejected() {
    hideRejected.toggle()
    listMedia()
    needsLayout = true
    say(hideRejected ? "Rejected footage hidden" : "Showing rejected footage")
  }
  func toggleFavorites() {
    favoritesOnly.toggle()
    listMedia()
    needsLayout = true
    say(favoritesOnly ? "Showing favorites only" : "Showing all footage")
  }
  /// The loudest thing heard at this frame of the video.
  private func loudness(_ f: Int) -> Float {
    guard let edit = project?.edit else { return 0 }
    var loudest: Float = 0
    for track in edit.tracks where !track.muted && !track.hidden {
      for c in track.clips where c.start <= f && f < c.end && c.off != true && c.graphic == nil {
        guard let m = edit.media(c.media), m.kind == "audio" || m.sound, let peaks = timeline.art.shape(m) else { continue }
        let at = c.src_in + (f - c.start) * c.speed / 100
        if peaks.indices.contains(at) { loudest = max(loudest, peaks[at] * Float(c.volume) / 100) }
      }
    }
    return loudest
  }
  @objc private func searched() {
    listMedia()
    needsLayout = true
  }
  private var keywordsFile: URL? { root?.appendingPathComponent(".red/keywords.json") }
  private func keywords() -> [Int: String] {
    guard let file = keywordsFile, let data = try? Data(contentsOf: file),
      let saved = (try? JSONSerialization.jsonObject(with: data)) as? [String: String]
    else { return [:] }
    return Dictionary(saved.compactMap { k, v in Int(k).map { ($0, v) } }, uniquingKeysWith: { a, _ in a })
  }
  func askKeywords() {
    guard viewed == nil, browser.selected >= 0 else {
      report(problem("Pick a clip on the left first."))
      return
    }
    guard
      let typed = ask(
        title: "Keywords", "Words to find this footage by, such as interview, outdoors.", keywords()[browser.selected] ?? "")
    else { return }
    tag(typed)
  }
  func tag(_ typed: String) {
    guard let file = keywordsFile, browser.selected >= 0 else { return }
    var all = keywords()
    let words = typed.trimmingCharacters(in: .whitespacesAndNewlines)
    all[browser.selected] = words.isEmpty ? nil : words
    let saved = Dictionary(uniqueKeysWithValues: all.map { ("\($0.key)", $0.value) })
    do { try JSONSerialization.data(withJSONObject: saved).write(to: file, options: .atomic) } catch {
      return report(error)
    }
    listMedia()
    say(words.isEmpty ? "Keywords removed" : "Keywords saved")
  }
  /// Makes the selected clips one, or takes the selected compound clip apart.
  func compound(_ together: Bool = true) {
    let ids = timeline.chosen.sorted()
    if ids.isEmpty || (together && ids.count < 2) {
      report(problem(together ? "Select two or more clips first." : "Select a compound clip first."))
      return
    }
    commit(["do": together ? "compound" : "break_apart", "clips": ids])
  }
  /// Plays the selected clip, or the one under the playhead, at this percent of its speed.
  func retime(_ percent: Int) {
    let at = editFrame
    guard let clip = selectedClip ?? project?.edit.main?.clips.first(where: { $0.start <= at && at < $0.end }) else {
      report(problem("Select a timeline clip first."))
      return
    }
    commit(["do": "retime", "clip": clip.id, "percent": percent], keep: clip.id)
  }
  /// Holds the picture at the playhead for two seconds, as a still placed into the video.
  func freezeFrame() {
    let at = editFrame
    guard viewed == nil, let root, let edit = project?.edit,
      let clip = edit.main?.clips.first(where: { $0.start <= at && at < $0.end }), let m = edit.media(clip.media),
      m.kind == "video", clip.speed_keys?.isEmpty != false
    else {
      report(problem("Put the playhead on a video clip first."))
      return
    }
    let frame = clip.src_in + (at - clip.start) * clip.speed / 100
    let folder = root.appendingPathComponent("freeze frames")
    let still = folder.appendingPathComponent("\((m.name as NSString).deletingPathExtension) frame \(frame).png")
    let before = Set(edit.media.map(\.id))
    let source = m.file(root)
    work(
      "Adding the freeze frame…",
      done: { [weak self] in
        guard let self, let added = self.project?.edit.media.first(where: { !before.contains($0.id) && $0.kind == "image" })
        else { return }
        self.commit(
          ["do": "put", "how": "insert", "media": added.id, "at": Double(at) / 30, "from": 0.0, "to": 2.0], at: at)
      }
    ) { root in
      let reader = AVAssetImageGenerator(asset: AVURLAsset(url: source))
      reader.appliesPreferredTrackTransform = true
      reader.requestedTimeToleranceBefore = .zero
      reader.requestedTimeToleranceAfter = .zero
      let picture = try reader.copyCGImage(at: CMTime(value: CMTimeValue(frame), timescale: 30), actualTime: nil)
      guard let png = NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:]) else {
        throw problem("Could not save the frame.")
      }
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try png.write(to: still, options: .atomic)
      try run(engine, ["ingest", root.path, still.path])
    }
  }
  private func loadTemplates() {
    guard let root else { return }
    DispatchQueue.global(qos: .utility).async {
      let reply = (try? Project.call(root, "templates", [:])) ?? ""
      DispatchQueue.main.async { [weak self] in
        guard let self, self.root == root else { return }
        self.templates = GraphicsList.templates(reply)
        self.listGraphics()
        self.needsLayout = true
      }
    }
  }
  private func listGraphics() {
    func entry(
      _ title: String, _ about: String = "", _ run: (() -> Void)? = nil, drop: ((Int) -> Void)? = nil
    ) -> GraphicsList.Entry {
      GraphicsList.Entry(title: title, about: about, run: run, drop: drop)
    }
    graphics.dragged = { [weak self] e, done in self?.timeline.aim(e, done: done) }
    var entries = [entry("Text")]
    for (name, about, look) in [
      ("Title", "Large, in the middle", "title"), ("Hook", "Big opening words", "hook"),
      ("Name label", "Who or where", "label"), ("Caption", "One line, low", "caption"),
    ] {
      entries.append(
        entry(name, about, { [weak self] in self?.addText(look) }, drop: { [weak self] f in self?.addText(look, at: f) }))
    }
    entries.append(entry("Caption everything said", "Red listens and writes them") { [weak self] in self?.addCaptions() })
    entries.append(entry("Transitions"))
    for (name, about, kind) in [
      ("Cross dissolve", "Blend two clips", Transition.dissolve), ("Fade from black", "One second in", .fadeIn),
      ("Fade to black", "One second out", .fadeOut),
    ] {
      entries.append(
        entry(
          name, about, { [weak self] in self.map { $0.addTransition(kind, at: $0.editFrame) } },
          drop: { [weak self] f in self?.addTransition(kind, at: f) }))
    }
    if !templates.isEmpty {
      entries.append(entry("Motion graphics"))
      for template in templates {
        entries.append(
          entry(
            template.name, template.about, { [weak self] in self?.addGraphic(template.name) },
            drop: { [weak self] f in self?.addGraphic(template.name, at: f) }))
      }
    }
    graphics.entries = entries
  }
  enum Transition { case dissolve, fadeIn, fadeOut }
  /// A dissolve goes on the cut nearest `f`; a fade goes on the main clip there.
  func addTransition(_ kind: Transition, at f: Int) {
    let clips = project?.edit.main?.clips ?? []
    let found: Clip? =
      kind == .dissolve
      ? clips.dropFirst().min { abs($0.start - f) < abs($1.start - f) }
      : clips.first { $0.start <= f && f < $0.end } ?? clips.min { abs($0.start - f) < abs($1.start - f) }
    guard let clip = found else {
      report(problem(kind == .dissolve ? "A dissolve needs two clips." : "Add a clip first."))
      return
    }
    let style: Object = kind == .dissolve ? ["dissolve": 1.0] : [kind == .fadeIn ? "fade_in" : "fade_out": 1.0]
    commit(["do": "set", "clip": clip.id, "style": style], keep: clip.id)
  }
  /// Puts a motion graphic at the playhead, or where it was dropped.
  func addGraphic(_ name: String, at frame: Int? = nil) {
    guard let project, !chatting else { return }
    let before = Set(project.edit.tracks.flatMap(\.clips).map(\.id))
    let at = frame ?? program.cursorFrame
    work(
      "Adding the graphic…", at: at, success: "Added “\(name)”. Motion graphics show in the export, not in this preview.",
      done: { [weak self] in
        guard let self, let edit = self.project?.edit else { return }
        self.timeline.selected = edit.tracks.flatMap(\.clips).first { !before.contains($0.id) }?.id ?? -1
        // Its words are the template's until they are changed.
        self.adjust()
      }
    ) { root in try project.change(root, actions: [["do": "graphic", "template": name, "start": Double(at) / 30]]) }
  }
  @objc private func choosePage() {
    if let next = Page(rawValue: pages.selectedSegment) { show(next) }
  }
  /// Moves between Edit, Color and Sound. The video, the timeline and the playhead do not change.
  func show(_ next: Page) {
    guard project != nil else { return }
    pages.selectedSegment = next.rawValue
    guard next != page else { return }
    popover?.close()
    page = next
    if next != .edit {
      source.pause()
      focus(false)
      panel.build(color: next == .color)
      refreshPanel()
    }
    needsLayout = true
    sync()
  }
  /// The clip the Color or Sound panel is about: the selected one, else the one at the playhead.
  var panelClip: Clip? {
    guard let edit = project?.edit else { return nil }
    func fits(_ clip: Clip, _ track: Track) -> Bool {
      guard let media = edit.media(clip.media) else { return false }
      return page == .color ? track.kind == "video" && media.kind != "audio" : track.kind != "text" && media.sound
    }
    if let track = edit.track(of: timeline.selected),
      let clip = track.clips.first(where: { $0.id == timeline.selected }), fits(clip, track)
    {
      return clip
    }
    let at = program.cursorFrame
    guard let main = edit.main else { return nil }
    return main.clips.first { $0.start <= at && $0.end > at && fits($0, main) }
  }
  private func refreshPanel() {
    guard page != .edit, NSEvent.pressedMouseButtons == 0 else { return }
    let clip = panelClip
    panel.show(clip, named: project?.edit.media(clip?.media)?.name ?? "")
  }
  /// Saves a change made in a panel: to its clip, or the same to every picture.
  private func restyle(_ style: Object, everyClip: Bool) {
    guard let edit = project?.edit, let clip = panel.clip, !chatting else { return }
    let ids =
      everyClip
      ? edit.tracks.filter { $0.kind == "video" }.flatMap(\.clips).filter { edit.media($0.media) != nil }.map(\.id)
      : [clip.id]
    let keep = timeline.selected >= 0 ? timeline.selected : nil
    guard !busy, let project else { return }
    let actions: [Object] = ids.map { ["do": "set", "clip": $0, "style": style] }
    work("Saving edit…", keep: keep) { root in try project.change(root, actions: actions) }
  }
  func separateSound() {
    guard let clip = panel.clip ?? panelClip, !chatting else { return }
    commit(["do": "detach_sound", "clip": clip.id])
  }
  private func showFootage() {
    guard viewed != nil else { return }
    viewed = nil
    versionList.selected = -1
    if browser.selected >= 0 {
      choose(browser.selected, nil, force: true)
    } else {
      source.load(nil, length: 0, at: 0)
      sync()
    }
  }
  // Lists every version, and on the Versions tab keeps one of the others in the left viewer.
  private func refreshVersions() {
    guard let project, let root else { return }
    let current = project.current.version
    versionList.current = current
    versionList.rows = project.versions(root).compactMap { version -> (version: Version, frames: Int)? in
      if version.version == current { return (version, project.edit.length) }
      guard let other = try? Project.read(root, version: version.version) else { return nil }
      return (version, other.edit.length)
    }
    versionList.needsDisplay = true
    guard tab == .versions else { return }
    if viewed == nil || viewed?.version.version == current {
      if let next = versionList.rows.first(where: { $0.version.version != current }) {
        view(version: next.version.version)
      } else {
        showFootage()
      }
    }
  }
  // Plays another version in the left viewer, starting at the moment the timeline is on.
  func view(version id: Int) {
    guard let root, let lib = library, let entry = versionList.rows.first(where: { $0.version.version == id })
    else { return }
    do {
      let other = try Project.read(root, version: id)
      let (item, _) = try lib.timeline(other.edit)
      viewed = (entry.version, other.edit)
      versionList.selected = id
      versionList.needsDisplay = true
      token = UUID().uuidString
      var mark = versionMarks[id] ?? Mark(hi: other.edit.length)
      mark.cursor = max(0, min(program.cursorFrame, other.edit.length - 1))
      versionMarks[id] = mark
      sourceMode = lib.videoLabel(item)
      source.load(item, length: other.edit.length, at: mark.cursor)
      focus(true)
    } catch { report(error) }
  }
  private func choose(_ id: Int, _ pos: Double?, force: Bool = false) {
    guard let lib = library, let m = project?.edit.media(id) else { return }
    if browser.selected != id || force {
      do {
        let item = try lib.source(m)
        browser.selected = id
        token = UUID().uuidString
        let mark = marks[id] ?? Mark(hi: m.length)
        marks[id] = mark
        sourceMode = lib.videoLabel(item)
        source.load(item, length: m.length, at: mark.cursor)
        sync()
        browser.needsDisplay = true
      } catch {
        report(error)
        return
      }
    }
    if let pos { jump(true, Int(pos * Double(m.length))) } else { focus(true) }
  }
  private func check() {
    refreshInspector()
    follow()
    takeInFootage()
    if delayedSwap && !source.playing && !program.playing && NSEvent.pressedMouseButtons == 0 {
      delayedSwap = false
      let wasSource = activeSource
      browser.proxies = Set(browser.media.filter { $0.kind == "video" && library?.proxies[$0.id] != nil }.map(\.id))
      if let other = viewed {
        view(version: other.version.version)
      } else {
        choose(browser.selected, nil, force: true)
      }
      rebuild()
      focus(wasSource)
    }
    for monitor in [source, program] {
      if let err = monitor.player.currentItem?.error, lastError != err.localizedDescription {
        lastError = err.localizedDescription
        monitor.pause()
        report(err)
      }
    }
  }
  // A clock tick or skim should not rebuild labels, buttons, or the other viewer.
  private func refreshCursor(_ left: Bool) {
    let monitor = left ? source : program
    let bar = left ? sourceBar : programBar
    let clock = left ? leftTime : rightTime
    let button = (left ? a : b).first
    let action = monitor.playing ? "Pause" : "Play"
    if button?.title != action { button?.title = action }
    bar.length = monitor.length
    bar.frameIndex = monitor.cursorFrame
    bar.needsDisplay = true
    let speed = monitor.playing && monitor.rate != 1 ? "\(Int(monitor.rate))×   " : ""
    clock.stringValue = speed + stamp(monitor.cursorFrame) + "  /  " + stamp(monitor.length)
    if left {
      if let other = viewed {
        versionMarks[other.version.version]?.cursor = source.cursorFrame
      } else {
        marks[browser.selected]?.cursor = source.cursorFrame
      }
    } else {
      if monitor.playing { timeline.skim = nil }
      timeline.playhead = program.cursorFrame
      meter.level = loudness(program.cursorFrame)
      handles.frameIndex = program.cursorFrame
      titles.frameIndex = program.cursorFrame
      phrases.playhead = program.cursorFrame
      timeline.follow()
      if page != .edit && panelClip?.id != panel.clip?.id { refreshPanel() }
    }
  }
  private func sync() {
    let mark = sourceMark ?? Mark(hi: 0)
    // Another version is copied with its buttons or keys, not dragged.
    let dragged = viewed == nil ? mark.hi - mark.lo : 0
    sourceBar.lo = mark.lo
    sourceBar.hi = mark.hi
    for view: RangeSurface in [browser, sourceBar] {
      view.dragToken = token
      view.rangeFrames = dragged
    }
    if browser.markStart != mark.lo || browser.markEnd != mark.hi {
      browser.markStart = mark.lo
      browser.markEnd = mark.hi
      browser.needsDisplay = true
    }
    timeline.dragToken = token
    timeline.rangeLength = mark.hi - mark.lo
    leftTitle.stringValue = [
      viewed == nil ? "FOOTAGE" : "VERSION", viewed?.version.name ?? selected?.name ?? "Choose a clip",
    ].joined(separator: "   /   ")
    leftTitle.toolTip = sourceMode
    rightTitle.stringValue = "YOUR VIDEO"
    rightTitle.toolTip = timelineMode
    leftTitle.textColor = activeSource ? accent : detail
    rightTitle.textColor = activeSource ? detail : accent
    refreshCursor(true)
    refreshCursor(false)
    let length = viewed?.edit.length ?? selected?.length ?? 0
    let trimmed = mark.hi > 0 && (mark.lo > 0 || mark.hi < length)
    self.trimmed = trimmed
    range.stringValue =
      trimmed ? String(format: "%.1f s selected", Double(mark.hi - mark.lo) / 30) : ""
    range.toolTip = trimmed ? "\(stamp(mark.lo)) to \(stamp(mark.hi - 1))" : nil
    if a[3].isHidden == trimmed && page == .edit {
      a[3].isHidden = !trimmed
      needsLayout = true
    }
    for button in top + tools + a + b + [addButton] { button.isEnabled = !busy && project != nil }
    top[0].isEnabled = !busy && !chatting
    top[1].isEnabled = !busy && (project?.edit.length ?? 0) > 0
    chatButton.isEnabled = project != nil
    indexButton.isEnabled = project != nil && welcome.isHidden
    pages.isEnabled = project != nil
    toolPick.isEnabled = !busy && project != nil
    versionMenu.isEnabled = !busy && !chatting && project != nil
    hints()
    selectionChanged()
    refreshPanel()
    let hideSteps = stepsHidden || project == nil || !welcome.isHidden
    if steps.isHidden != hideSteps {
      steps.isHidden = hideSteps
      needsLayout = true
    }
    if let edit = project?.edit { steps.show(edit.nextStep, enabled: !busy) }
  }
  // Keys are named where the pointer asks, not on the screen.
  private func hints() {
    let keys = Keymap.shared
    let named: [(Button, Command)] = [
      (a[0], .Play), (a[1], .MarkIn), (a[2], .MarkOut), (a[3], .ClearMarks), (a[4], .AppendClip),
      (a[5], .InsertClip), (b[0], .Play), (tools[0], .Undo), (tools[1], .Redo), (tools[2], .Split),
      (deleteTool, .Delete), (zoomOut, .ZoomOut), (zoomIn, .ZoomIn), (top[1], .Export), (addButton, .Import),
      (chatButton, .CutsChat), (indexButton, .CutsIndex),
    ]
    for (button, command) in named {
      button.toolTip = "\(command.label)  (\(keys.names(command)))"
    }
    toolPick.setToolTip("Select tool  (\(keys.names(.CutsSelect)))", forSegment: 0)
    toolPick.setToolTip("Trim tool  (\(keys.names(.CutsTrim)))", forSegment: 1)
    toolPick.setToolTip("Blade tool  (\(keys.names(.CutsBlade)))", forSegment: 2)
    toolPick.setToolTip("Range tool  (\(keys.names(.CutsRange)))", forSegment: 3)
    toolPick.setToolTip("Position tool  (\(keys.names(.CutsPosition)))", forSegment: 4)
  }
  // Clip tools show only when there is a clip to use them on.
  private func selectionChanged() {
    let clip = project?.edit.tracks.flatMap(\.clips).first { $0.id == timeline.selected }
    deleteTool.isEnabled = !busy && clip != nil
    adjustTool.isEnabled = !busy && !chatting && clip != nil
    if page != .edit { refreshPanel() }
    refreshInspector()
  }
  func toggleInspector() {
    guard project != nil else { return }
    inspecting.toggle()
    if inspecting {
      chat.isHidden = true
      popover?.close()
      show(.edit)
    }
    sideShows = ""
    refreshInspector()
    needsLayout = true
  }
  // Built again only when another clip is selected or the video has changed.
  private func refreshInspector() {
    guard inspecting, NSEvent.pressedMouseButtons == 0 else { return }
    let shows = "\(timeline.selected) \(project?.revision ?? 0) \(project?.current.version ?? 0)"
    if shows == sideShows { return }
    sideShows = shows
    if let panel = makeInspector(live: true) {
      panel.loadViewIfNeeded()
      side = panel
      sideScroll.documentView = panel.view
    } else {
      side = nil
      let empty = Surface(frame: NSRect(x: 0, y: 0, width: 324, height: 60))
      let words = textField("Select a clip to see its settings.", 12)
      place(words, 14, 16, 296, 20)
      empty.addSubview(words)
      sideScroll.documentView = empty
    }
  }
  // The menu's title says which version is open. The tick marks it in the list.
  private func listVersions() {
    versionMenu.removeAllItems()
    guard let project, let root, let menu = versionMenu.menu else {
      versionMenu.addItem(withTitle: "Version")
      versionMenu.isEnabled = false
      return
    }
    versionMenu.addItem(withTitle: "Version: \(project.current.name)")
    for version in project.versions(root) {
      let item = NSMenuItem(title: version.name, action: #selector(chooseVersion), keyEquivalent: "")
      item.target = self
      item.tag = version.version
      item.state = version.version == project.current.version ? .on : .off
      menu.addItem(item)
    }
    menu.addItem(.separator())
    let new = NSMenuItem(title: "New version…", action: #selector(newVersion), keyEquivalent: "")
    new.target = self
    menu.addItem(new)
    let compare = NSMenuItem(title: "Compare versions", action: #selector(compareVersions), keyEquivalent: "")
    compare.target = self
    menu.addItem(compare)
  }
  @objc private func chooseVersion(_ item: NSMenuItem) { openVersion(item.tag) }
  @objc func compareVersions() { showTab(.versions) }
  @objc func newVersion() {
    guard !busy, !chatting, let project, let root else { return }
    let names = Set(project.versions(root).map(\.name))
    var number = names.count + 1
    while names.contains("Version \(number)") { number += 1 }
    let alert = NSAlert()
    alert.messageText = "New version"
    alert.informativeText =
      "Red copies “\(project.current.name)” and opens the copy. The original stays as it is."
    let field = NSTextField(string: "Version \(number)")
    field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
    alert.accessoryView = field
    alert.addButton(withTitle: "Create")
    alert.addButton(withTitle: "Cancel")
    alert.window.initialFirstResponder = field
    if alert.runModal() == .alertFirstButtonReturn { createVersion(field.stringValue) }
  }
  func createVersion(_ name: String) {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let old = project?.current.name, !name.isEmpty else { return }
    work("Making a new version…", success: "Now editing “\(name)”. “\(old)” stays as it was.") { root in
      try Project.call(root, "versions", ["new": name])
    }
  }
  func openVersion(_ id: Int) {
    guard !chatting, let project, let root, id != project.current.version,
      let next = project.versions(root).first(where: { $0.version == id })
    else { return }
    work("Opening “\(next.name)”…", success: "Now editing “\(next.name)”.") { root in
      try Project.call(root, "versions", ["open": id])
    }
  }
  private func focus(_ left: Bool) {
    activeSource = left
    sync()
  }
  func jump(_ left: Bool, _ f: Int) {
    if activeSource != left { focus(left) }
    if !left { skim(nil) }
    let target = max(0, min(active.length - 1, f))
    if !active.playing && active.cursorFrame == target { return }
    active.seek(target)
  }
  func togglePlayback() { play(false) }
  func recordingChanged() {
    panel.recording = recording != nil
    needsDisplay = true
  }
  private func play(_ left: Bool) {
    if !left { takeSkim() }
    activeSource = left
    (left ? program : source).pause()
    active.toggle()
    sync()
  }
  private func shuttle(_ direction: Float) {
    if timeline.skim != nil {
      activeSource = false
      takeSkim()
    }
    (activeSource ? program : source).pause()
    active.shuttle(direction)
    sync()
  }
  func mark(_ key: String) {
    guard var mark = sourceMark, let length = viewed?.edit.length ?? selected?.length else { return }
    let f = source.cursorFrame
    if key == "i" {
      mark.setIn(f)
    } else if key == "o" {
      mark.setOut(f)
    } else {
      mark = Mark(hi: length, cursor: f)
    }
    if let other = viewed {
      versionMarks[other.version.version] = mark
    } else {
      marks[browser.selected] = mark
    }
    token = UUID().uuidString
    focus(true)
  }
  func key(_ e: NSEvent) -> Bool {
    guard let pressed = chord(e), let command = Keymap.shared.command(for: pressed) else { return false }
    let step: Int? =
      switch command {
      case .FrameBack: -1
      case .FrameForward: 1
      case .SecondBack: -10
      case .SecondForward: 10
      default: nil
      }
    if let step {
      // While skimming, the step starts under the pointer.
      if let f = timeline.skim { jump(false, f + step) } else { jump(activeSource, active.cursorFrame + step) }
      return true
    }
    // With K held, each press or repeat of J or L is one frame.
    if stopHeld && (command == .Back || command == .Forward) {
      jump(activeSource, active.cursorFrame + (command == .Back ? -1 : 1))
      return true
    }
    // Holding a key down repeats only the steps above.
    if e.isARepeat { return true }
    // While recording, the play key ends the take.
    if recording != nil && (command == .Play || command == .Stop) {
      stopRecording()
      return true
    }
    switch command {
    case .Play: play(activeSource && timeline.skim == nil)
    case .Back: shuttle(-1)
    case .Stop:
      stopHeld = true
      active.pause()
      sync()
    case .Forward: shuttle(1)
    case .MarkIn: markHere("i")
    case .MarkOut: markHere("o")
    case .ClearMarks:
      if pressed.hasPrefix("opt+") && !(activeSource && page == .edit) { timeline.range = nil } else { markHere("x") }
    case .TrimStart: trimToPlayhead(start: true)
    case .TrimEnd: trimToPlayhead(start: false)
    case .CutsBladeAll: bladeAll()
    case .CutsLift: removeClip(ripple: false)
    case .CutsNudgeLeft: nudge(-1)
    case .CutsNudgeRight: nudge(1)
    case .CutsSelectClip: selectClipHere()
    case .Copy: copyClip()
    case .CutsCut: cutSelected()
    case .Paste: pasteClips()
    case .Marker: toggleMarker()
    case .Transition: addDissolve()
    case .CutsSelect: use(.select)
    case .CutsBlade: use(.blade)
    case .CutsSkim: toggleSkimming()
    case .Snapping: toggleSnapping()
    case .PreviousCut: goToEdit(-1)
    case .NextCut: goToEdit(1)
    case .GoStart: jump(activeSource, 0)
    case .GoEnd: jump(activeSource, active.length - 1)
    case .LayerClip: put("layer")
    case .OverwriteClip: put("overwrite")
    case .ZoomFit: zoomToFit()
    case .CutsMarkClip: markClip()
    case .CutsPlaySelection: playSelection()
    case .CutsGap: insertGap()
    case .CutsExtend: extendEdit()
    case .CutsLouder: changeVolume(1)
    case .CutsQuieter: changeVolume(-1)
    case .CutsTitle: addText("title")
    case .CutsDetach: detachSound()
    case .CutsPasteEffects: pasteEffects()
    case .CutsGoIn: goToMark(end: false)
    case .CutsGoOut: goToMark(end: true)
    case .CutsLoop: toggleLoop()
    case .CutsPreviousMarker: goToMarker(-1)
    case .CutsNextMarker: goToMarker(1)
    case .CutsDeselect: deselect()
    case .CutsFullScreen: toggleFullScreen()
    case .CutsGoTo: askTime()
    case .CutsDuration: askDuration()
    case .CutsIndex: toggleIndex()
    case .CutsEnable: toggleEnabled()
    case .CutsSolo: toggleSolo()
    case .CutsPosition: use(.position)
    case .CutsTrimSelection: trimToSelection()
    case .CutsCompound: compound()
    case .CutsBreakApart: compound(false)
    case .CutsNormalSpeed: retime(100)
    case .CutsFreeze: freezeFrame()
    case .CutsKeywords: askKeywords()
    case .CutsFavorite: rate(1)
    case .CutsUnrate: rate(0)
    case .CutsHideRejected: toggleRejected()
    case .CutsFavoritesOnly: toggleFavorites()
    case .AppendClip: placeRange(insert: false)
    case .InsertClip: placeRange(insert: true)
    case .Split: split()
    case .Delete:
      // On the footage side, with nothing chosen on the timeline, Delete rejects the file.
      if activeSource && page == .edit && timeline.chosen.isEmpty && timeline.range == nil && browser.selected >= 0 {
        rate(-1)
      } else {
        removeClip()
      }
    case .CutsTrim: use(.trim)
    case .CutsRange: use(.range)
    case .CutsSelectAll: selectAllClips()
    case .CutsInspector: toggleInspector()
    case .Undo: commit(nil)
    case .Redo: commit(nil, redo: true)
    case .Import: importMedia()
    case .Export: export()
    case .ZoomIn: zoom(2)
    case .ZoomOut: zoom(0.5)
    case .CutsNew: newProject()
    case .CutsOpen: openPanel()
    case .CutsNewVersion: newVersion()
    case .CutsSwitchViewer:
      if page == .edit { focus(!activeSource) }
    case .CutsChat: toggleChat()
    case .FrameBack, .FrameForward, .SecondBack, .SecondForward: break
    }
    return true
  }
  /// Three seconds of nothing at the playhead, as Final Cut's gap clip starts.
  func insertGap() {
    let f = editFrame
    commit(["do": "gap", "at": Double(f) / 30, "duration": 3.0], at: f)
  }
  /// Final Cut's Shift+X: the selected clip, or the last one before the playhead, reaches to it.
  func extendEdit() {
    let f = editFrame
    let before = project?.edit.main?.clips.filter { $0.end <= f }.max { $0.end < $1.end }
    guard let clip = selectedClip ?? before else {
      report(problem("Select the clip to extend."))
      return
    }
    var action: Object = ["do": "trim", "clip": clip.id]
    if f > clip.start {
      action["end"] = Double(f) / 30
      action["ripple"] = onMain(clip.id)
    } else {
      action["start"] = Double(f) / 30
      action["ripple"] = false
    }
    commit(action, keep: clip.id)
  }
  /// One decibel louder or quieter for each selected clip.
  func changeVolume(_ step: Int) {
    let ids = timeline.chosen
    let changes: [Object] = (project?.edit.tracks.flatMap(\.clips) ?? []).filter { ids.contains($0.id) }.compactMap {
      c in
      guard c.graphic == nil, let m = project?.edit.media(c.media), m.kind == "audio" || m.sound else { return nil }
      var next = Int((Double(c.volume) * pow(10, Double(step) / 20)).rounded())
      // A quiet clip still moves, and silence can be turned up again.
      if next == c.volume { next += step }
      if c.volume == 0 && step > 0 { next = 10 }
      next = min(400, max(0, next))
      return ["do": "set", "clip": c.id, "style": ["volume": next]]
    }
    if changes.isEmpty {
      report(problem("Select a clip with sound first."))
      return
    }
    let first = timeline.selected
    guard let project else { return }
    work("Saving edit…", done: { [weak self] in self?.timeline.select(ids, first: first) }) { root in
      try project.change(root, actions: changes)
    }
  }
  /// Puts the selected video clip's sound on a track of its own.
  func detachSound() {
    guard let clip = selectedClip, let edit = project?.edit, edit.track(of: clip.id)?.kind == "video",
      edit.media(clip.media)?.sound == true
    else {
      report(problem("Select a video clip with sound first."))
      return
    }
    commit(["do": "detach_sound", "clip": clip.id])
  }
  /// Final Cut's Paste Effects: the copied clip's colour, framing and sound go onto the selected clips.
  func pasteEffects() {
    guard let copied = clipboard.first?["clip"] as? Object else {
      report(problem("Copy a clip first."))
      return
    }
    guard let project else { return }
    let ids = timeline.chosen
    let changes: [Object] = project.edit.tracks.flatMap { track -> [Object] in
      track.clips.filter { ids.contains($0.id) }.compactMap { c in
        guard c.graphic == nil, let m = project.edit.media(c.media) else { return nil }
        var keys = [String]()
        if track.kind == "video" && m.kind != "audio" {
          keys += ["brightness", "contrast", "saturation", "warmth", "tint", "shadows", "highlights"]
          keys += ["fit", "x", "y", "scale", "focus_x", "focus_y"]
        }
        if m.kind == "audio" || m.sound { keys += ["volume", "level", "clean", "voice", "bass", "treble"] }
        var style = Object()
        for key in keys { style[key] = copied[key] }
        return style.isEmpty ? nil : ["do": "set", "clip": c.id, "style": style]
      }
    }
    if changes.isEmpty {
      report(problem("Select the clips to paste onto."))
      return
    }
    let first = timeline.selected
    work("Saving edit…", done: { [weak self] in self?.timeline.select(ids, first: first) }) { root in
      try project.change(root, actions: changes)
    }
  }
  /// The video alone over the whole screen. Keys still go to the editor, and Escape or a click closes it.
  func toggleFullScreen() {
    if let shown = fullScreen {
      shown.orderOut(nil)
      fullScreen = nil
      return
    }
    guard let screen = window?.screen ?? NSScreen.main else { return }
    let panel = NSPanel(
      contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
    panel.backgroundColor = .black
    panel.hidesOnDeactivate = true
    panel.isReleasedWhenClosed = false
    let view = FullScreenView(frame: NSRect(origin: .zero, size: screen.frame.size))
    view.show(program.player)
    view.clicked = { [weak self] in self?.toggleFullScreen() }
    panel.contentView = view
    panel.orderFront(nil)
    fullScreen = panel
  }
  private func ask(title: String, _ note: String, _ value: String) -> String? {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = note
    let field = NSTextField(string: value)
    field.frame = NSRect(x: 0, y: 0, width: 200, height: 24)
    alert.accessoryView = field
    alert.addButton(withTitle: "OK")
    alert.addButton(withTitle: "Cancel")
    alert.window.initialFirstResponder = field
    return alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
  }
  func askTime() {
    guard let typed = ask(title: "Move the playhead", "Type a time, such as 1000 for ten seconds, or +15 for 15 frames on.", "")
    else { return }
    goTo(typed)
  }
  func goTo(_ typed: String) {
    guard let time = timecode(typed) else {
      report(problem("Type a time as numbers, such as 1:00:00."))
      return
    }
    jump(false, time.sign == 0 ? time.frames : program.cursorFrame + time.sign * time.frames)
  }
  func askDuration() {
    guard let clip = selectedClip else {
      report(problem("Select a timeline clip first."))
      return
    }
    guard let typed = ask(title: "Clip length", "Type the new length, or +1. for a second longer.", stamp(clip.len))
    else { return }
    setDuration(typed)
  }
  func setDuration(_ typed: String) {
    guard let clip = selectedClip, let time = timecode(typed) else {
      report(problem("Select a clip and type its length as numbers."))
      return
    }
    let length = time.sign == 0 ? time.frames : clip.len + time.sign * time.frames
    if length == clip.len { return }
    guard length > 0 else {
      report(problem("A clip needs a length."))
      return
    }
    commit(
      ["do": "trim", "clip": clip.id, "end": Double(clip.start + length) / 30, "ripple": onMain(clip.id)], keep: clip.id)
  }
  func toggleIndex() {
    guard let edit = project?.edit, welcome.isHidden else { return }
    let showing = timelineIndex.isHidden
    if !showing, let window,
      window.firstResponder === timelineIndex.table || timelineIndex.search.currentEditor() != nil
    {
      window.makeFirstResponder(nil)
    }
    timelineIndex.isHidden = !showing
    indexButton.state = showing ? .on : .off
    indexButton.bezelColor = showing ? accent : nil
    needsLayout = true
    if showing {
      timelineIndex.update(edit.index)
      timelineIndex.highlight(timeline.selected)
      layoutSubtreeIfNeeded()
      window?.makeFirstResponder(timelineIndex.search)
    }
  }
  /// Final Cut's V: off if any of the selection is on, else on again.
  func toggleEnabled() {
    let ids = timeline.chosen
    let clips = (project?.edit.tracks.flatMap(\.clips) ?? []).filter { ids.contains($0.id) }
    guard !clips.isEmpty else {
      report(problem("Select a timeline clip first."))
      return
    }
    commit(["do": "enable", "clips": clips.map(\.id), "on": clips.allSatisfy { $0.off == true }])
  }
  /// Final Cut's Option+S: hear only the selected clips. The export is not changed.
  func toggleSolo() {
    guard let library else { return }
    if library.solo.isEmpty && timeline.chosen.isEmpty {
      report(problem("Select the clips to hear on their own."))
      return
    }
    library.solo = library.solo.isEmpty ? timeline.chosen : []
    rebuild()
    say(library.solo.isEmpty ? "Solo off" : "Solo on")
  }
  /// Final Cut's Option+\: the clip keeps only what is inside the range.
  func trimToSelection() {
    guard let range = timeline.range, let edit = project?.edit else {
      report(problem("Mark a range inside a clip first."))
      return
    }
    let clip = selectedClip.flatMap { $0.start < range.upperBound && $0.end > range.lowerBound ? $0 : nil }
      ?? edit.clip(at: range.lowerBound)
    guard let clip else { return }
    let ripple = onMain(clip.id)
    var actions = [Object]()
    // The end goes first, so the start is still where it was.
    if range.upperBound < clip.end {
      actions.append(["do": "trim", "clip": clip.id, "end": Double(range.upperBound) / 30, "ripple": ripple])
    }
    if range.lowerBound > clip.start {
      actions.append(["do": "trim", "clip": clip.id, "start": Double(range.lowerBound) / 30, "ripple": ripple])
    }
    if actions.isEmpty { return }
    commit(actions)
  }
  var looping: Bool { program.looping }
  func toggleLoop() {
    program.looping.toggle()
    source.looping = program.looping
    say(program.looping ? "Loop playback on" : "Loop playback off")
  }
  func goToMarker(_ step: Int) {
    let markers = (project?.edit.markers ?? []).sorted()
    let f = editFrame
    if let next = step > 0 ? markers.first(where: { $0 > f }) : markers.last(where: { $0 < f }) {
      jump(false, next)
    }
  }
  func deselect() {
    timeline.range = nil
    timeline.selected = -1
    timeline.needsDisplay = true
  }
  /// What right-clicking the timeline offers, on a clip or on empty space.
  func clipMenu(_ onClip: Bool) -> NSMenu {
    let menu = NSMenu()
    menu.autoenablesItems = false
    var choices: [(String, () -> Void)?] = []
    if onClip {
      choices = [
        ("Cut", { [weak self] in self?.cutSelected() }),
        ("Copy", { [weak self] in _ = self?.copyClip() }),
        ("Paste", { [weak self] in self?.pasteClips() }),
        ("Paste Effects", { [weak self] in self?.pasteEffects() }),
        nil,
        ("Delete", { [weak self] in self?.removeClip() }),
        ("Replace with Gap", { [weak self] in self?.removeClip(ripple: false) }),
        ("Blade at Playhead", { [weak self] in self?.split() }),
        nil,
        ("Enable or Disable", { [weak self] in self?.toggleEnabled() }),
        ("Solo", { [weak self] in self?.toggleSolo() }),
        ("Detach Audio", { [weak self] in self?.detachSound() }),
        ("New Compound Clip", { [weak self] in self?.compound() }),
        ("Break Apart Compound Clip", { [weak self] in self?.compound(false) }),
        ("Cross Dissolve", { [weak self] in self?.addDissolve() }),
        nil,
        ("Slow Motion (50%)", { [weak self] in self?.retime(50) }),
        ("Normal Speed", { [weak self] in self?.retime(100) }),
        ("Fast (2×)", { [weak self] in self?.retime(200) }),
        ("Add Freeze Frame", { [weak self] in self?.freezeFrame() }),
        nil,
        ("Show Inspector", { [weak self] in if self?.inspecting == false { self?.toggleInspector() } }),
      ]
    } else {
      choices = [
        ("Paste", { [weak self] in self?.pasteClips() }),
        ("Insert Gap", { [weak self] in self?.insertGap() }),
        ("Add Title", { [weak self] in self?.addText("title") }),
        ("Add or Remove Marker", { [weak self] in self?.toggleMarker() }),
      ]
    }
    for choice in choices {
      guard let (title, run) = choice else {
        menu.addItem(.separator())
        continue
      }
      let item = menu.addItem(withTitle: title, action: #selector(chooseFromClipMenu), keyEquivalent: "")
      item.target = self
      item.representedObject = run
    }
    return menu
  }
  @objc private func chooseFromClipMenu(_ item: NSMenuItem) {
    (item.representedObject as? () -> Void)?()
  }
  /// Final Cut's Shift+I and Shift+O.
  func goToMark(end: Bool) {
    if activeSource && page == .edit {
      guard let mark = sourceMark else { return }
      jump(true, end ? max(mark.lo, mark.hi - 1) : mark.lo)
    } else if let range = timeline.range {
      jump(false, end ? max(range.lowerBound, range.upperBound - 1) : range.lowerBound)
    }
  }
  /// Option-drag: a copy of the clip goes where it was dropped, and the original stays.
  func duplicate(_ clip: Int, onto track: Int, at f: Int) {
    guard let root, var copy = try? Project.copies(root, clips: [clip]).first else { return }
    copy["track"] = track
    commit(["do": "paste", "copies": [copy], "at": Double(f) / 30], at: f)
  }
  /// Final Cut's X: the range becomes the clip under the pointer. On the footage it is all of it.
  func markClip() {
    if activeSource && page == .edit { return markHere("x") }
    guard let edit = project?.edit else { return }
    let f = editFrame
    let clip = selectedClip.flatMap { $0.start <= f && f < $0.end ? $0 : nil } ?? edit.clip(at: f)
    if let clip { timeline.range = clip.start..<clip.end }
  }
  /// Final Cut's /: plays the marked footage, or the range or selected clips, and stops there.
  func playSelection() {
    if activeSource && page == .edit {
      guard let mark = sourceMark, mark.hi > mark.lo else { return }
      program.pause()
      source.play(from: mark.lo, to: mark.hi)
    } else {
      let chosen = project?.edit.tracks.flatMap(\.clips).filter { timeline.chosen.contains($0.id) } ?? []
      let span = timeline.range ?? chosen.map(\.start).min().map { $0..<chosen.map(\.end).max()! }
      guard let span else { return }
      timeline.skim = nil
      source.pause()
      program.play(from: span.lowerBound, to: span.upperBound)
    }
    sync()
  }
  func zoom(_ multiplier: CGFloat) {
    timeline.zoom = min(256, max(1, timeline.zoom * multiplier))
    timeline.left = max(0, program.cursorFrame - timeline.visible / 2)
    if timeline.zoom == 1 { timeline.left = 0 }
    timeline.needsDisplay = true
  }
  // Copies the marked stretch of the version on the left, with its layers, into the open one.
  private func copyRange(insert: Bool) {
    guard let project, let other = viewed, let mark = sourceMark, mark.hi > mark.lo else { return }
    let at = insert ? program.cursorFrame : project.edit.length
    var args: Object = [
      "version": other.version.version, "from": Double(mark.lo) / 30, "to": Double(mark.hi) / 30,
      "expected_revision": project.revision,
    ]
    if insert { args["at"] = Double(at) / 30 }
    work("Copying from “\(other.version.name)”…", at: at) { root in
      try Project.call(root, "copy_from_version", args)
    }
  }
  func placeRange(insert: Bool, track: Int? = nil, at: Int? = nil) {
    if viewed != nil { return copyRange(insert: insert) }
    guard let edit = project?.edit, let m = selected, let mark = marks[m.id],
      // A sound goes to the music track when no track was chosen.
      let target = edit.tracks.first(where: { $0.id == track })
        ?? (m.kind == "audio"
          ? edit.tracks.first { $0.kind == "audio" && $0.music && !$0.hidden && !$0.muted }
            ?? edit.tracks.first { $0.kind == "audio" && !$0.hidden && !$0.muted }
          : edit.main)
    else {
      report(problem("Pick a clip on the left first."))
      return
    }
    guard !target.hidden && !target.muted && target.kind == (m.kind == "audio" ? "audio" : "video") else {
      report(problem("Choose a visible, enabled \(m.kind) track for this range."))
      return
    }
    let f = at ?? (insert ? editFrame : target.clips.map(\.end).max() ?? 0)
    let span = mark.hi - mark.lo
    let overlap = target.clips.contains { $0.start < f + span && $0.end > f }
    let ripple = target.id == edit.main?.id && insert && (track == nil || overlap)
    if overlap && !ripple {
      report(problem("Choose a free space on this track."))
      return
    }
    commit(
      [
        "do": "place", "track": target.id, "media": m.id, "from": Double(mark.lo) / 30,
        "to": Double(mark.hi) / 30, "start": Double(f) / 30, "insert": ripple,
      ], at: f)
  }
  /// Where the keys act: under the pointer while skimming the timeline, or else at the playhead.
  var editFrame: Int { timeline.skim ?? program.cursorFrame }
  private var selectedClip: Clip? {
    project?.edit.tracks.flatMap(\.clips).first { $0.id == timeline.selected }
  }
  private func onMain(_ id: Int) -> Bool { project?.edit.main?.clips.contains { $0.id == id } ?? false }
  private func skim(_ f: Int?) {
    guard welcome.isHidden, !program.playing, program.length > 0 else {
      timeline.skim = nil
      return
    }
    let f = f.map { max(0, min(program.length - 1, $0)) }
    if f == timeline.skim { return }
    timeline.skim = f
    program.skim(f)
    let shown = f ?? program.cursorFrame
    titles.frameIndex = shown
    handles.frameIndex = shown
    rightTime.stringValue = stamp(shown) + "  /  " + stamp(program.length)
  }
  // Playing from the timeline starts where the pointer is skimming.
  private func takeSkim() {
    guard let f = timeline.skim else { return }
    timeline.skim = nil
    program.seek(f)
  }
  @objc private func chooseTool() { use(Tool(rawValue: toolPick.selectedSegment) ?? .select) }
  func use(_ tool: Tool) {
    toolPick.selectedSegment = tool.rawValue
    timeline.tool = tool
    switch tool {
    case .select: say("")
    case .trim: say("Trim: drag an edit to roll it, or a clip to slip what it shows.")
    case .blade: say("Blade: click a clip to cut it there.")
    case .range: say("Range: drag across the timeline. Delete removes that stretch.")
    case .position: say("Position: drag a clip anywhere, leaving a gap and writing over what is there.")
    }
  }
  /// With the timeline in use the marks are on the video, otherwise on the footage.
  func markHere(_ key: String) {
    if activeSource && page == .edit { mark(key) } else { markRange(key) }
  }
  /// I and O mark the start and end of a stretch of the video. X takes the clip under the playhead.
  func markRange(_ key: String) {
    guard let edit = project?.edit, edit.length > 0 else { return }
    let f = editFrame
    var lo = timeline.range?.lowerBound ?? 0
    var hi = timeline.range?.upperBound ?? edit.length
    if key == "i" {
      lo = f
      if hi <= lo { hi = edit.length }
    } else if key == "o" {
      hi = min(edit.length, f + 1)
      if lo >= hi { lo = 0 }
    } else {
      guard let clip = edit.clip(at: f) else { return }
      lo = clip.start
      hi = clip.end
    }
    timeline.range = lo < hi ? lo..<hi : nil
  }
  func selectAllClips() {
    timeline.range = nil
    timeline.select(Set(project?.edit.tracks.flatMap(\.clips).map(\.id) ?? []))
  }
  func toggleSkimming() {
    timeline.skimming.toggle()
    say(timeline.skimming ? "Skimming on" : "Skimming off")
  }
  func toggleSnapping() {
    timeline.snapping.toggle()
    say(timeline.snapping ? "Snapping on" : "Snapping off")
  }
  func zoomToFit() {
    timeline.zoom = 1
    timeline.left = 0
    timeline.needsDisplay = true
  }
  private func cutClip(_ id: Int, at f: Int) {
    guard let clip = project?.edit.tracks.flatMap(\.clips).first(where: { $0.id == id }),
      clip.start < f && f < clip.end
    else { return }
    commit(["do": "split", "clip": id, "at": Double(f) / 30])
  }
  func split() {
    guard let edit = project?.edit else { return }
    let f = editFrame
    let clip = selectedClip.flatMap { $0.start < f && f < $0.end ? $0 : nil } ?? edit.clip(at: f)
    guard let clip, clip.start < f && f < clip.end else {
      report(problem("Place the playhead inside the clip."))
      return
    }
    commit(["do": "split", "clip": clip.id, "at": Double(f) / 30])
  }
  func bladeAll() {
    let f = editFrame
    let cuts: [Object] = (project?.edit.tracks.flatMap(\.clips) ?? []).filter { $0.start < f && f < $0.end }.map {
      ["do": "split", "clip": $0.id, "at": Double(f) / 30]
    }
    if cuts.isEmpty { report(problem("Place the playhead inside a clip.")) } else { commit(cuts) }
  }
  func trimToPlayhead(start: Bool) {
    let f = editFrame
    let clip = selectedClip.flatMap { $0.start < f && f < $0.end ? $0 : nil } ?? project?.edit.clip(at: f)
    guard let clip, clip.start < f && f < clip.end else {
      report(problem("Place the playhead inside the clip."))
      return
    }
    // On the main track the video closes up.
    var action: Object = ["do": "trim", "clip": clip.id, "ripple": onMain(clip.id)]
    action[start ? "start" : "end"] = Double(f) / 30
    commit(action, keep: clip.id)
  }
  func removeClip(ripple: Bool = true) {
    // A marked stretch goes before any selected clip: the video closes up, or keeps a gap.
    if let range = timeline.range {
      commit(["do": ripple ? "cut" : "lift", "from": Double(range.lowerBound) / 30, "to": Double(range.upperBound) / 30])
      return
    }
    let chosen = timeline.chosen.sorted()
    guard !chosen.isEmpty else {
      report(problem("Select a timeline clip first."))
      return
    }
    // On the main track the gap closes, unless a gap was asked for. Elsewhere only the clip goes.
    if chosen.count == 1 {
      commit(["do": "remove", "clip": chosen[0], "ripple": ripple && onMain(chosen[0])])
    } else if ripple {
      commit(["do": "delete", "clips": chosen])
    } else {
      commit(chosen.map { ["do": "remove", "clip": $0, "ripple": false] as Object })
    }
  }
  func nudge(_ by: Int) {
    let ids = timeline.chosen
    var clips = (project?.edit.tracks.flatMap(\.clips) ?? []).filter { ids.contains($0.id) }
    guard !clips.isEmpty else {
      report(problem("Select a timeline clip first."))
      return
    }
    guard let project, clips.allSatisfy({ $0.start + by >= 0 }) else { return }
    // The one in front moves first, so the others have somewhere to go.
    clips.sort { by > 0 ? $0.start > $1.start : $0.start < $1.start }
    let moves: [Object] = clips.map {
      ["do": "move", "clip": $0.id, "start": Double($0.start + by) / 30, "carry": clips.count == 1 && onMain($0.id)]
    }
    let first = timeline.selected
    work("Saving edit…", done: { [weak self] in self?.timeline.select(ids, first: first) }) { root in
      try project.change(root, actions: moves)
    }
  }
  func selectClipHere() {
    guard let clip = project?.edit.clip(at: editFrame) else { return }
    timeline.range = nil
    timeline.selected = clip.id
    timeline.needsDisplay = true
  }
  @discardableResult func copyClip() -> Bool {
    guard let root, !timeline.chosen.isEmpty,
      let found = try? Project.copies(root, clips: timeline.chosen), !found.isEmpty
    else {
      report(problem("Select a timeline clip first."))
      return false
    }
    clipboard = found
    say("Copied")
    return true
  }
  func cutSelected() {
    guard !busy && !chatting else { return }
    // Cut takes the selected clips, not a marked stretch.
    timeline.range = nil
    if copyClip() { removeClip() }
  }
  func pasteClips() {
    guard !clipboard.isEmpty else {
      report(problem("Copy a clip first."))
      return
    }
    let f = editFrame
    commit(["do": "paste", "copies": clipboard, "at": Double(f) / 30], at: f)
  }
  func toggleMarker() {
    commit(["do": "marker", "at": Double(editFrame) / 30])
  }
  /// Blends the selected main clip, or the one starting nearest the playhead, with the one before.
  func addDissolve() {
    let f = editFrame
    let clips = Array((project?.edit.main?.clips ?? []).dropFirst())
    guard
      let clip = clips.first(where: { $0.id == timeline.selected })
        ?? clips.min(by: { abs($0.start - f) < abs($1.start - f) })
    else {
      report(problem("A dissolve needs a clip before it on the main track."))
      return
    }
    commit(["do": "set", "clip": clip.id, "style": ["dissolve": 1.0]], keep: clip.id)
  }
  func goToEdit(_ way: Int) {
    // In the footage, Up and Down step through the files.
    if activeSource && page == .edit {
      guard viewed == nil, let i = browser.media.firstIndex(where: { $0.id == browser.selected }),
        browser.media.indices.contains(i + way)
      else { return }
      choose(browser.media[i + way].id, nil)
      browser.scrollToVisible(
        NSRect(x: 0, y: CGFloat(i + way) * browser.row, width: 1, height: browser.row))
      return
    }
    guard let edit = project?.edit else { return }
    let edits = edit.edits(with: timeline.selected)
    let here = program.cursorFrame
    let last = max(0, program.length - 1)
    let next = way < 0 ? edits.last { $0 < here } : edits.first { min($0, last) > here }
    if let next { jump(false, next) }
  }
  /// Connects the marked footage over the video at the playhead, or writes it over the main track.
  func put(_ how: String) {
    guard viewed == nil else {
      report(problem("Another version can be added to the end or inserted."))
      return
    }
    guard let m = selected, let mark = marks[m.id], mark.hi > mark.lo else {
      report(problem("Pick a clip on the left first."))
      return
    }
    let f = editFrame
    commit(
      [
        "do": "put", "how": how, "media": m.id, "at": Double(f) / 30, "from": Double(mark.lo) / 30,
        "to": Double(mark.hi) / 30,
      ], at: f)
  }
  /// Moves in on the picture at the playhead for two seconds, or takes that away.
  func zoomPicture(_ clip: Clip, percent: Int) {
    let at = min(max(program.cursorFrame, clip.start), clip.end - 3)
    let long = min(60, clip.end - at)
    commit(
      [
        "do": "zoom", "clip": clip.id, "at": Double(at) / 30, "percent": percent, "duration": Double(long) / 30,
        "ramp": min(0.4, Double(long) / 90),
      ], keep: clip.id)
  }
  func steady(_ clip: Clip) {
    work("Steadying the shake. This takes about as long as the clip…", keep: clip.id, success: "Steadied. Undo takes it back.") {
      root in try Project.call(root, "steady", ["clip": clip.id])
    }
  }
  /// Asks where each file that has gone missing is now.
  func findMovedFiles() {
    guard let root, let edit = project?.edit, !busy, !chatting else { return }
    let missing = edit.media.filter { !$0.path.isEmpty && !FileManager.default.fileExists(atPath: $0.file(root).path) }
    if missing.isEmpty {
      say("Every file is where Red left it.")
      return
    }
    var found = [(Int, String)]()
    for m in missing {
      let p = NSOpenPanel()
      p.message = "Where is “\(m.name)” now?"
      p.prompt = "Use this file"
      if p.runModal() == .OK, let url = p.url { found.append((m.id, url.path)) }
    }
    guard !found.isEmpty else { return }
    work("Reconnecting…", success: "Reconnected. Check the picture and sound.") { root in
      for (id, path) in found { try run(engine, ["relink", root.path, String(id), path]) }
    }
  }
  func addTrack(_ kind: String) {
    guard let edit = project?.edit else { return }
    commit(edit.newTrack(kind))
  }
  func say(_ message: String) {
    note.textColor = detail
    note.stringValue = message
    note.toolTip = message
  }
  func commit(_ actions: [Object]) {
    guard let p = project else { return }
    work("Saving edit…") { root in try p.change(root, actions: actions) }
  }
  func commit(_ action: Object?, redo: Bool = false, at: Int? = nil, keep: Int? = nil) {
    guard let p = project else { return }
    work("Saving edit…", at: at, keep: keep) { root in try p.change(root, action: action, redo: redo) }
  }
  func importMedia() {
    guard !busy, root != nil else { return }
    show(.edit)
    let p = NSOpenPanel()
    p.allowsMultipleSelection = true
    p.allowedContentTypes = [.movie, .audio, .image]
    if p.runModal() == .OK {
      let paths = p.urls.map(\.path)
      work("Importing…") { root in try run(engine, ["ingest", root.path] + paths) }
    }
  }
  func export() {
    guard !busy, (project?.edit.length ?? 0) > 0 else {
      if !busy { report(problem("Add a clip to your video first.")) }
      return
    }
    let p = NSSavePanel()
    p.nameFieldStringValue = "Final.mp4"
    p.allowedContentTypes = [.mpeg4Movie]
    if p.runModal() == .OK, let url = p.url {
      exported = nil
      reveal.isHidden = true
      needsLayout = true
      work("Exporting…", success: "Exported \(url.lastPathComponent)", done: { [weak self] in
        self?.exported = url
        self?.reveal.isHidden = false
        self?.needsLayout = true
      }) { [weak self] root in
        try runFollowing(engine, ["export", root.path, url.path]) { line in
          if line.hasSuffix("%") { DispatchQueue.main.async { self?.say("Exporting…  \(line)") } }
        }
      }
    }
  }
  func showFootageFolder() {
    guard let root else { return }
    let folder = root.appendingPathComponent("footage")
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    NSWorkspace.shared.open(folder)
  }
  private func showExport() {
    if let exported { NSWorkspace.shared.activateFileViewerSelecting([exported]) }
  }
  func work(
    _ message: String, at: Int? = nil, keep: Int? = nil, success: String? = nil, done: (() -> Void)? = nil,
    _ task: @escaping (URL) throws -> Void
  ) {
    guard !busy, let root else { return }
    source.pause()
    program.pause()
    busy = true
    sync()
    say(message)
    DispatchQueue.global(qos: .userInitiated).async {
      let result = Result { try task(root) }
      let fresh = try? Project.read(root)
      DispatchQueue.main.async {
        self.busy = false
        if let fresh { self.apply(fresh) }
        // A dragged clip stays selected.
        if let keep { self.timeline.selected = keep }
        switch result {
        case .success:
          self.say(success ?? "All changes saved")
          done?()
          if let at { self.jump(false, at) }
        case .failure(let error): self.report(error)
        }
        self.sync()
      }
    }
  }
  // The chat panel: hidden until asked for, so it does not crowd the editor.
  func toggleChat() {
    guard project != nil else { return }
    if inspecting && chat.isHidden { toggleInspector() }
    chat.isHidden.toggle()
    if let window {
      let narrowest: CGFloat = chat.isHidden ? 1000 : 1240
      window.contentMinSize.width = narrowest
      if window.frame.width < narrowest {
        var frame = window.frame
        frame.size.width = narrowest
        window.setFrame(frame, display: true)
      }
    }
    needsLayout = true
    layoutSubtreeIfNeeded()
    window?.makeFirstResponder(chat.isHidden ? nil : chat.field)
  }
  func ask(_ text: String) {
    guard !busy, !chatting, let root else { return }
    var request: Object = ["message": text, "playhead": program.cursorFrame]
    if timeline.selected >= 0 { request["clip"] = timeline.selected }
    if let other = viewed, let mark = sourceMark {
      request["view"] = ["version": other.version.version, "from": mark.lo, "to": mark.hi]
    }
    do {
      chatRun = try ChatRun(
        root, request,
        doing: { [weak self] what in
          guard let self else { return }
          self.chat.show(working: true, doing: "\(what)…")
          self.chat.load(Talk.read(root))
        },
        finished: { [weak self] trouble in
          guard let self else { return }
          let stopped = self.chatRun?.cancelled == true
          self.chatRun = nil
          self.follow()
          self.chat.load(Talk.read(root))
          self.chat.show(working: false, doing: stopped ? "Stopped." : trouble ?? "")
          // Keep the words so they can be sent again.
          if trouble != nil && !stopped { self.chat.field.stringValue = text }
          self.sync()
        })
      chat.field.stringValue = ""
      chat.show(working: true, doing: "Sending…")
      sync()
    } catch { report(error) }
  }
  private func newChat() {
    guard !chatting, let root else { return }
    do {
      try run(engine, ["chat", root.path], input: JSONSerialization.data(withJSONObject: ["fresh": true]))
      chat.load(Talk.read(root))
      chat.show(working: false, doing: "")
    } catch { report(error) }
  }
  // Shows the AI's edits as it makes them.
  private func follow() {
    guard !busy, welcome.isHidden, NSEvent.pressedMouseButtons == 0, handles.drawing == nil, let root
    else { return }
    // A change from outside waits for playback to stop. The chat's own edits are shown as they land.
    if !chatting && (source.playing || program.playing) { return }
    let file = root.appendingPathComponent(".red/project.json")
    let changed = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
    if changed == seen { return }
    guard let fresh = try? Project.read(root) else { return }
    seen = changed
    if fresh.revision != project?.revision || fresh.current.version != project?.current.version {
      let kept = timeline.selected
      apply(fresh)
      timeline.selected = kept
    }
  }
  // Another program can save files into the project's footage folder. They are added by themselves.
  private func takeInFootage() {
    guard !busy, !adding, welcome.isHidden, let root, let edit = project?.edit else { return }
    let files = footage.ready(root, known: Set(edit.media.map(\.path)))
    if files.isEmpty { return }
    adding = true
    DispatchQueue.global(qos: .utility).async {
      var refused = [String]()
      for file in files {
        do { try run(engine, ["ingest", root.path, file.path]) } catch { refused.append(file.lastPathComponent) }
      }
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.adding = false
        guard self.root == root, !self.busy else { return }
        if !refused.isEmpty {
          self.report(problem("Could not add \(refused.joined(separator: ", ")) from the footage folder."))
        } else {
          self.say(
            files.count == 1
              ? "Added \(files[0].lastPathComponent) from the footage folder."
              : "Added \(files.count) files from the footage folder.")
        }
      }
    }
  }
  func stop() {
    if fullScreen != nil { toggleFullScreen() }
    chatRun?.stop(everything: true)
    queue.cancel()
    source.pause()
    program.pause()
  }
  func report(_ error: Error) {
    note.textColor = accent
    note.stringValue = error.localizedDescription
    note.toolTip = note.stringValue
  }
}
