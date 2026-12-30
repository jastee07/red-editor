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
  let source = Monitor(), program = Monitor(), browser = Browser(), timeline = Timeline()
  let handles = Handles()
  let sourceBar = Strip(), programBar = Strip(), dragHandle = Strip()
  private let scroll = NSScrollView()
  private let title = textField("Red   /   Cuts", 15, .white)
  let tabs = NSSegmentedControl(labels: ["Footage", "Versions"], trackingMode: .selectOne, target: nil, action: nil)
  let versionList = VersionList()
  // The other version in the left viewer, if it is showing one instead of footage.
  private(set) var viewed: (version: Version, edit: Edit)?
  private var versionMarks = [Int: Mark]()
  private var sourceMark: Mark? { viewed.map { versionMarks[$0.version.version] } ?? marks[browser.selected] }
  private let leftTitle = textField("SOURCE", 12), rightTitle = textField("TIMELINE", 12)
  private let leftTime = textField("", 12, .white), rightTime = textField("", 12, .white)
  private let range = textField("", 12, selection),
    note = textField("Open a Red project or create a new one.")
  private let progress = textField("", 11), warning = textField("", 11, selection)
  let versionMenu = NSPopUpButton(frame: .zero, pullsDown: true)
  private var top = [Button](), a = [Button](), b = [Button](), tools = [Button]()
  private var sourceMode = "", timelineMode = ""
  private var activeSource = true
  private var root: URL?
  private var project: Project?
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
  private var clicks: Any?
  let chat = ChatPanel()
  private lazy var chatButton = Button("Chat  ⌘K") { [weak self] in self?.toggleChat() }
  private var chatRun: ChatRun?
  var chatting: Bool { chatRun != nil }
  var saving: Bool { busy }
  private var seen: Date?
  private let help =
    "Skim sideways   ·   I / O mark range   ·   Drag down from footage or the yellow range   ·   E append   ·   W insert   ·   J K L play, faster each press   ·   ← → step"

  override init(frame rect: NSRect) {
    super.init(frame: rect)
    wantsLayer = true
    layer?.backgroundColor = ink.cgColor
    scroll.documentView = browser
    scroll.hasVerticalScroller = true
    scroll.drawsBackground = false
    scroll.scrollerStyle = .overlay
    for view: RangeSurface in [browser, sourceBar, dragHandle] { view.destination = timeline }
    sourceBar.source = true
    dragHandle.handle = true
    leftTime.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    rightTime.font = leftTime.font
    leftTime.alignment = .right
    rightTime.alignment = .right
    top = [
      Button("Open…") { [weak self] in self?.openPanel() },
      Button("New…") { [weak self] in self?.newProject() },
      Button("Import…") { [weak self] in self?.importMedia() },
      Button("Full editor") { [weak self] in self?.classic() },
      Button("Export…") { [weak self] in self?.export() },
    ]
    top.last?.bezelColor = accent
    a = [
      Button("Play") { [weak self] in self?.play(true) },
      Button("In   I") { [weak self] in self?.mark("i") },
      Button("Out   O") { [weak self] in self?.mark("o") },
      Button("Clear") { [weak self] in self?.mark("x") },
    ]
    b = [
      Button("Play") { [weak self] in self?.play(false) },
      Button("Append   E") { [weak self] in self?.placeRange(insert: false) },
      Button("Insert   W") { [weak self] in self?.placeRange(insert: true) },
    ]
    let masks = Button("Mask ▾") {}
    masks.handler = { [weak self, weak masks] in if let masks { self?.maskMenu(from: masks) } }
    b.append(masks)
    tools = [
      Button("Undo") { [weak self] in self?.commit(nil) },
      Button("Redo") { [weak self] in self?.commit(nil, redo: true) },
      Button("Split   S") { [weak self] in self?.split() },
      Button("Remove") { [weak self] in self?.removeClip() },
      Button("+ Layer") { [weak self] in self?.addTrack("video") },
      Button("+ Sound") { [weak self] in self?.addTrack("audio") },
      Button("−") { [weak self] in self?.zoom(0.5) },
      Button("+") { [weak self] in self?.zoom(2) },
    ]
    let views: [NSView] = [
      title, tabs, leftTitle, rightTitle, leftTime, rightTime, source, program, handles,
      sourceBar, programBar, dragHandle, scroll, timeline, range, note, progress, warning,
    ]
    for view in views { addSubview(view) }
    versionMenu.font = .systemFont(ofSize: 12, weight: .medium)
    versionMenu.autoenablesItems = false
    (versionMenu.cell as? NSPopUpButtonCell)?.lineBreakMode = .byTruncatingTail
    addSubview(versionMenu)
    listVersions()
    for button in top + a + b + tools + [chatButton] { addSubview(button) }
    chat.isHidden = true
    addSubview(chat)
    chat.send = { [weak self] text in self?.ask(text) }
    chat.stop = { [weak self] in self?.chatRun?.stop() }
    chat.fresh = { [weak self] in self?.newChat() }
    // A click anywhere else gives the keys back to the editor.
    clicks = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] e in
      guard let self, let window = self.window, e.window == window, window.firstResponder is NSTextView
      else { return e }
      if self.chat.isHidden || !self.chat.bounds.contains(self.chat.convert(e.locationInWindow, from: nil)) {
        window.makeFirstResponder(nil)
      }
      return e
    }
    tabs.selectedSegment = 0
    tabs.target = self
    tabs.action = #selector(chooseTab)
    versionList.choose = { [weak self] id in self?.view(version: id) }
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
    timeline.picked = { [weak self] id in self?.handles.selected = id }
    timeline.drop = { [weak self] track, at in self?.placeRange(insert: true, track: track, at: at)
    }
    sync()
    observer = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
      guard let self, self.window?.isKeyWindow == true, self.window?.attachedSheet == nil else {
        return e
      }
      if e.modifierFlags.contains(.command) && e.charactersIgnoringModifiers?.lowercased() == "k" {
        if !e.isARepeat { self.toggleChat() }
        return nil
      }
      // Keys typed into the chat are words, not shortcuts.
      // The transcript can hold the focus too, for copying, and leaves the shortcuts alone.
      if let text = self.window?.firstResponder as? NSTextView, text.isEditable { return e }
      if e.keyCode == 53, NSEvent.pressedMouseButtons != 0 {
        for view: RangeSurface in [self.browser, self.sourceBar, self.dragHandle] {
          view.cancelRange()
        }
        self.timeline.cancelDrag()
        self.handles.cancel()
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
    Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in self?.check() }
  }
  required init?(coder: NSCoder) { fatalError() }
  override func layout() {
    super.layout()
    let side = chat.isHidden ? 0 : min(340, max(280, floor(bounds.width * 0.22)))
    let w = bounds.width - side
    let h = bounds.height
    place(chat, w, 44, side, h - 73)
    let sidebar = min(300, max(205, w * 0.20))
    let col = floor((w - sidebar - 42) / 2)
    let x = sidebar + 14
    let y = x + col + 14
    let bottom = h - max(215, CGFloat(timeline.lanes.count) * timeline.row + 62)
    let viewer = max(130, bottom - 199)
    let titleWidth = max(60, min(bounds.width - 860, title.intrinsicContentSize.width + 4))
    place(title, 15, 13, titleWidth, 24)
    place(versionMenu, 25 + titleWidth, 9, 200, 28)
    var offset: CGFloat = bounds.width - 12
    for (button, width) in zip(top.reversed(), [85, 100, 83, 66, 75] as [CGFloat]) {
      offset -= width
      place(button, offset, 7, width - 4, 32)
    }
    offset -= 88
    place(chatButton, offset, 7, 84, 32)
    let progressX = max(versionMenu.frame.maxX + 8, offset - 345)
    place(progress, progressX, 15, min(330, offset - progressX - 6), 18)
    place(tabs, 12, 50, sidebar - 24, 24)
    place(scroll, 0, 78, sidebar, bottom - 83)
    browser.frame = NSRect(
      x: 0, y: 0, width: scroll.contentSize.width,
      height: max(scroll.contentSize.height, CGFloat(browser.media.count) * browser.row))
    versionList.frame = NSRect(
      x: 0, y: 0, width: scroll.contentSize.width,
      height: max(scroll.contentSize.height, CGFloat(versionList.rows.count + 1) * versionList.row))
    for (origin, header, clock, view, bar, buttons) in [
      (x, leftTitle, leftTime, source, sourceBar, a),
      (y, rightTitle, rightTime, program, programBar, b),
    ] {
      place(header, origin, 54, col - 201, 20)
      place(clock, origin + col - 200, 54, 200, 20)
      place(view, origin, 78, col, viewer)
      place(bar, origin, 78 + viewer, col, 35)
      var dx = origin - 4
      for button in buttons {
        let width = max(62, button.intrinsicContentSize.width) + 4
        place(button, dx, viewer + 117, width - 4, 30)
        dx += width
      }
    }
    place(handles, y, 78, col, viewer)
    place(range, x, viewer + 152, col - 97, 20)
    place(dragHandle, x + col - 95, viewer + 148, 95, 23)
    place(warning, y, viewer + 152, col, 20)
    var dx: CGFloat = 8
    for button in tools {
      // A little more than the button asks for, or its title is cut short.
      let width = max(42, button.intrinsicContentSize.width + 14)
      place(button, dx, bottom - 24, width - 4, 28)
      dx += width
    }
    place(timeline, 0, bottom + 8, w, h - bottom - 37)
    place(note, 14, h - 23, bounds.width - 28, 20)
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
  func newProject() {
    let p = NSSavePanel()
    p.title = "New Red project"
    p.nameFieldStringValue = "Untitled video"
    p.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Red")
    guard p.runModal() == .OK, let url = p.url, !FileManager.default.fileExists(atPath: url.path)
    else {
      return
    }
    do {
      try run(engine, ["new", url.path, "youtube"])
      open(url)
    } catch { report(error) }
  }
  func open(_ folder: URL) {
    guard !busy && !chatting else { return }
    let dir = URL(fileURLWithPath: folder.path, isDirectory: true)
    do {
      let p = try Project.read(dir)
      queue.cancel()
      queue = ProxyQueue()
      library = Library(dir)
      root = dir
      sourceMode = ""
      source.load(nil, length: 0, at: 0)
      timelineMode = ""
      program.load(nil, length: 0, at: 0)
      browser.selected = -1
      viewed = nil
      versionMarks.removeAll()
      tabs.selectedSegment = 0
      scroll.documentView = browser
      marks.removeAll()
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
      note.stringValue = help
    } catch { report(problem("Choose a Red project folder. \(error.localizedDescription)")) }
  }
  private func apply(_ p: Project) {
    guard let root, let lib = library else { return }
    project = p
    token = UUID().uuidString
    timeline.edit = p.edit
    handles.edit = p.edit
    timeline.selected = -1
    listVersions()
    let media = p.edit.media.filter { $0.kind == "video" || $0.kind == "audio" }
    browser.media = media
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
              self.progress.stringValue = "Proxy ready  ·  \(m.name)"
            } else {
              self.progress.stringValue = "Using original  ·  \(m.name)"
            }
          })
      }
    }
    browser.proxies = Set(lib.proxies.keys)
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
    needsLayout = true
    browser.needsDisplay = true
    sync()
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
      warning.stringValue =
        simple
        ? "Cuts preview  ·  Check effects in Full editor"
        : "Original audio  ·  Export uses originals"
      timelineMode = library.videoLabel(item)
      program.load(item, length: edit.length, at: program.cursorFrame)
    } catch {
      timelineMode = ""
      program.load(nil, length: 0, at: 0)
      report(error)
    }
  }
  @objc private func chooseTab() {
    if tabs.selectedSegment == 0 {
      scroll.documentView = browser
      showFootage()
    } else {
      scroll.documentView = versionList
      refreshVersions()
    }
    needsLayout = true
  }
  func showTab(_ index: Int) {
    tabs.selectedSegment = index
    chooseTab()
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
    guard tabs.selectedSegment == 1 else { return }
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
        let mark = marks[id] ?? Mark(hi: m.frames)
        marks[id] = mark
        sourceMode = lib.videoLabel(item)
        source.load(item, length: m.frames, at: mark.cursor)
        sync()
        browser.needsDisplay = true
      } catch {
        report(error)
        return
      }
    }
    if let pos { jump(true, Int(pos * Double(m.frames))) } else { focus(true) }
  }
  private func check() {
    if chatting { follow() }
    if delayedSwap && !source.playing && !program.playing && NSEvent.pressedMouseButtons == 0 {
      delayedSwap = false
      let wasSource = activeSource
      browser.proxies = Set(library?.proxies.keys.map { $0 } ?? [])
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
      timeline.playhead = program.cursorFrame
      handles.frameIndex = program.cursorFrame
      timeline.follow()
    }
  }
  private func sync() {
    let mark = sourceMark ?? Mark(hi: 0)
    // Another version is copied with E or W, not dragged.
    let dragged = viewed == nil ? mark.hi - mark.lo : 0
    dragHandle.isHidden = viewed != nil
    sourceBar.lo = mark.lo
    sourceBar.hi = mark.hi
    for view: RangeSurface in [browser, sourceBar, dragHandle] {
      view.dragToken = token
      view.rangeFrames = dragged
    }
    if browser.markStart != mark.lo || browser.markEnd != mark.hi {
      browser.markStart = mark.lo
      browser.markEnd = mark.hi
      browser.needsDisplay = true
    }
    dragHandle.length = mark.hi - mark.lo
    dragHandle.hi = dragHandle.length
    dragHandle.needsDisplay = true
    timeline.dragToken = token
    timeline.rangeLength = mark.hi - mark.lo
    leftTitle.stringValue = [
      viewed == nil ? "SOURCE" : "VERSION", sourceMode, viewed?.version.name ?? selected?.name ?? "Choose footage",
    ].filter {
      !$0.isEmpty
    }.joined(separator: "   /   ")
    rightTitle.stringValue = ["TIMELINE", timelineMode, project?.edit.main?.name ?? "Main"].filter {
      !$0.isEmpty
    }.joined(separator: "   /   ")
    leftTitle.textColor = activeSource ? accent : detail
    rightTitle.textColor = activeSource ? detail : accent
    refreshCursor(true)
    refreshCursor(false)
    range.stringValue =
      mark.hi > 0
      ? "I   \(stamp(mark.lo))     O   \(stamp(mark.hi-1))     ·     \(stamp(mark.hi-mark.lo)) selected"
      : ""
    for button in top + tools + a + b { button.isEnabled = !busy && project != nil }
    top[0].isEnabled = !busy
    top[1].isEnabled = !busy
    top[3].isEnabled = !busy
    // Leaving the project or the version would move the AI's edits somewhere else.
    if chatting { for button in [top[0], top[1], top[3]] { button.isEnabled = false } }
    chatButton.isEnabled = project != nil
    versionMenu.isEnabled = !busy && !chatting && project != nil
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
    let new = NSMenuItem(title: "New version…", action: #selector(newVersion), keyEquivalent: "d")
    new.target = self
    menu.addItem(new)
  }
  @objc private func chooseVersion(_ item: NSMenuItem) { openVersion(item.tag) }
  @objc private func newVersion() {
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
  private func jump(_ left: Bool, _ f: Int) {
    if activeSource != left { focus(left) }
    let target = max(0, min(active.length - 1, f))
    if !active.playing && active.cursorFrame == target { return }
    active.seek(target)
  }
  private func play(_ left: Bool) {
    activeSource = left
    (left ? program : source).pause()
    active.toggle()
    sync()
  }
  private func shuttle(_ direction: Float) {
    (activeSource ? program : source).pause()
    active.shuttle(direction)
    sync()
  }
  func mark(_ key: String) {
    guard var mark = sourceMark, let length = viewed?.edit.length ?? selected?.frames else { return }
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
    let k = e.charactersIgnoringModifiers?.lowercased() ?? ""
    if e.modifierFlags.contains(.command) {
      switch k {
      case "z": commit(nil, redo: e.modifierFlags.contains(.shift))
      case "o": openPanel()
      case "i": importMedia()
      case "b": split()
      case "d": if !e.isARepeat { newVersion() }
      default: return false
      }
      return true
    }
    if e.keyCode == 123 || e.keyCode == 124 {
      jump(
        activeSource,
        active.cursorFrame + (e.keyCode == 123 ? -1 : 1)
          * (e.modifierFlags.contains(.shift) ? 30 : 1))
      return true
    }
    if e.isARepeat { return true }
    switch k {
    case " ": play(activeSource)
    case "j": shuttle(-1)
    case "k":
      active.pause()
      sync()
    case "l": shuttle(1)
    case "i", "o", "x": mark(k)
    case "e", "w": placeRange(insert: k == "w")
    case "s": split()
    case "+", "=": zoom(2)
    case "-": zoom(0.5)
    case "\t": focus(!activeSource)
    default: return false
    }
    return true
  }
  private func zoom(_ multiplier: CGFloat) {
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
      let target = edit.tracks.first(where: { $0.id == (track ?? edit.main?.id) })
    else { return }
    guard !target.hidden && !target.muted && target.kind == m.kind else {
      report(problem("Choose a visible, enabled \(m.kind) track for this range."))
      return
    }
    let f = at ?? (insert ? program.cursorFrame : target.clips.map(\.end).max() ?? 0)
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
  private func split() {
    guard let edit = project?.edit else { return }
    let f = program.cursorFrame
    let clip =
      edit.tracks.flatMap(\.clips).first { $0.id == timeline.selected }
      ?? edit.main?.clips.first { $0.start < f && $0.end > f }
    guard let clip, clip.start < f && f < clip.end else {
      report(problem("Place the playhead inside the clip."))
      return
    }
    commit(["do": "split", "clip": clip.id, "at": Double(f) / 30])
  }
  private func removeClip() {
    guard timeline.selected >= 0 else {
      report(problem("Select a timeline clip first."))
      return
    }
    commit(["do": "remove", "clip": timeline.selected, "ripple": false])
  }
  private func addTrack(_ kind: String) {
    guard let edit = project?.edit else { return }
    commit(edit.newTrack(kind))
  }
  func say(_ message: String) { note.stringValue = message }
  func commit(_ actions: [Object]) {
    guard let p = project else { return }
    work("Saving edit…") { root in try p.change(root, actions: actions) }
  }
  func commit(_ action: Object?, redo: Bool = false, at: Int? = nil, keep: Int? = nil) {
    guard let p = project else { return }
    work("Saving edit…", at: at, keep: keep) { root in try p.change(root, action: action, redo: redo) }
  }
  private func importMedia() {
    guard !busy, root != nil else { return }
    let p = NSOpenPanel()
    p.allowsMultipleSelection = true
    p.allowedContentTypes = [.movie, .audio]
    if p.runModal() == .OK {
      let paths = p.urls.map(\.path)
      work("Importing…") { root in try run(engine, ["ingest", root.path] + paths) }
    }
  }
  private func export() {
    let p = NSSavePanel()
    p.nameFieldStringValue = "Final.mp4"
    p.allowedContentTypes = [.mpeg4Movie]
    if p.runModal() == .OK, let path = p.url?.path {
      work("Exporting original media…", success: "Exported to \(path)") { root in
        try run(engine, ["export", root.path, path])
      }
    }
  }
  private func work(
    _ message: String, at: Int? = nil, keep: Int? = nil, success: String? = nil,
    _ task: @escaping (URL) throws -> Void
  ) {
    guard !busy, let root else { return }
    source.pause()
    program.pause()
    busy = true
    sync()
    note.stringValue = message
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
          self.note.stringValue = success ?? self.help
          if let at { self.jump(false, at) }
        case .failure(let error): self.report(error)
        }
        self.sync()
      }
    }
  }
  private func classic() {
    guard !busy && !chatting else { return }
    let p = Process()
    p.executableURL = engine
    p.arguments = root.map { [$0.path] } ?? []
    do {
      try p.run()
      NSApp.terminate(nil)
    } catch { report(error) }
  }
  // The chat panel: hidden until asked for, so it does not crowd the editor.
  func toggleChat() {
    guard project != nil else { return }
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
    guard !busy, NSEvent.pressedMouseButtons == 0, handles.drawing == nil, let root else { return }
    let file = root.appendingPathComponent(".red/project.json")
    let changed = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
    if chatting && changed == seen { return }
    guard let fresh = try? Project.read(root) else { return }
    seen = changed
    if fresh.revision != project?.revision || fresh.current.version != project?.current.version {
      let kept = timeline.selected
      apply(fresh)
      timeline.selected = kept
    }
  }
  func stop() {
    chatRun?.stop(everything: true)
    queue.cancel()
    source.pause()
    program.pause()
  }
  private func report(_ error: Error) {
    note.stringValue = error.localizedDescription
    note.toolTip = note.stringValue
  }
}
