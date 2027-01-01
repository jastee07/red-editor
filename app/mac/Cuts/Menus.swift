// The menu bar. What is used now and then lives here, so the window stays for watching and cutting.
import AppKit

final class MenuBar: NSObject, NSMenuDelegate, NSMenuItemValidation {
  private final class Entry {
    let run: () -> Void, ready: () -> Bool, ticked: () -> Bool
    init(_ run: @escaping () -> Void, _ ready: @escaping () -> Bool, _ ticked: @escaping () -> Bool) {
      self.run = run
      self.ready = ready
      self.ticked = ticked
    }
  }
  private unowned let editor: Editor
  private var keyed = [(NSMenuItem, Command)]()
  private let masks = NSMenu(title: "Mask")
  private let versions = NSMenu(title: "Version")

  init(_ editor: Editor) {
    self.editor = editor
    super.init()
  }

  // A video is open and nothing is being saved or asked.
  private var open: Bool {
    editor.project != nil && editor.welcome.isHidden && NSApp?.modalWindow == nil
      && editor.window?.attachedSheet == nil
  }
  private var idle: Bool { open && !editor.saving }
  private var free: Bool { idle && !editor.chatting }
  private var typing: NSTextView? {
    guard let text = editor.window?.firstResponder as? NSTextView, text.isEditable else { return nil }
    return text
  }
  private var selected: Clip? {
    editor.project?.edit.tracks.flatMap(\.clips).first { $0.id == editor.timeline.selected }
  }
  private var clip: Bool { free && selected != nil && typing == nil }

  @discardableResult
  private func add(
    _ menu: NSMenu, _ title: String, _ command: Command? = nil, key: String = "",
    ready: @escaping () -> Bool = { true }, ticked: @escaping () -> Bool = { false }, _ run: @escaping () -> Void
  ) -> NSMenuItem {
    let item = menu.addItem(withTitle: title, action: #selector(choose), keyEquivalent: key)
    item.target = self
    item.representedObject = Entry(run, ready, ticked)
    if let command {
      keyed.append((item, command))
      set(item, command)
    }
    return item
  }
  // The menu shows the person's own key when it is one held with Command.
  private func set(_ item: NSMenuItem, _ command: Command) {
    item.keyEquivalent = ""
    for chord in Keymap.shared.keys(command) where chord.hasPrefix("cmd+") {
      var rest = String(chord.dropFirst(4))
      var mask: NSEvent.ModifierFlags = .command
      for (prefix, flag) in [("ctrl+", NSEvent.ModifierFlags.control), ("opt+", .option), ("shift+", .shift)]
      where rest.hasPrefix(prefix) {
        mask.insert(flag)
        rest.removeFirst(prefix.count)
      }
      if rest.count == 1 {
        item.keyEquivalent = rest
        item.keyEquivalentModifierMask = mask
        return
      }
    }
  }
  func keysChanged() { for (item, command) in keyed { set(item, command) } }

  @objc private func choose(_ item: NSMenuItem) { (item.representedObject as? Entry)?.run() }
  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    guard let entry = item.representedObject as? Entry else { return true }
    item.state = entry.ticked() ? .on : .off
    return entry.ready()
  }

  private func menu(_ bar: NSMenu, _ title: String) -> NSMenu {
    let menu = NSMenu(title: title)
    bar.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = menu
    return menu
  }
  private func under(_ menu: NSMenu, _ sub: NSMenu) {
    menu.addItem(withTitle: sub.title, action: nil, keyEquivalent: "").submenu = sub
  }

  func build() -> NSMenu {
    keyed = []
    let bar = NSMenu()
    let app = menu(bar, "Red Cuts")
    add(app, "Keyboard Shortcuts…", key: ",") { [weak self] in self?.editor.showShortcuts() }
    app.addItem(.separator())
    app.addItem(withTitle: "Quit Red Cuts", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

    let file = menu(bar, "File")
    let still: () -> Bool = { [weak self] in self.map { !$0.editor.saving && !$0.editor.chatting } ?? false }
    add(file, "New Video…", .CutsNew, ready: still) { [weak self] in self?.editor.newProject() }
    add(file, "Open…", .CutsOpen, ready: still) { [weak self] in self?.editor.openPanel() }
    add(file, "All Videos", ready: still) { [weak self] in self?.editor.showWelcome() }
    file.addItem(.separator())
    add(file, "Add Footage or Sound…", .Import, ready: { [weak self] in self?.idle == true }) { [weak self] in
      self?.editor.importMedia()
    }
    add(file, "Find Moved Files…", ready: { [weak self] in self?.free == true }) { [weak self] in
      self?.editor.findMovedFiles()
    }
    add(file, "Show Footage Folder", ready: { [weak self] in self?.open == true }) { [weak self] in
      self?.editor.showFootageFolder()
    }
    file.addItem(.separator())
    add(file, "Export…", .Export, ready: { [weak self] in self?.idle == true }) { [weak self] in self?.editor.export() }

    let edit = menu(bar, "Edit")
    add(edit, "Undo", .Undo, ready: { [weak self] in self?.typing != nil || self?.free == true }) { [weak self] in
      if let text = self?.typing { text.undoManager?.undo() } else { self?.editor.commit(nil) }
    }
    add(edit, "Redo", .Redo, ready: { [weak self] in self?.typing != nil || self?.free == true }) { [weak self] in
      if let text = self?.typing { text.undoManager?.redo() } else { self?.editor.commit(nil, redo: true) }
    }
    edit.addItem(.separator())
    let can: () -> Bool = { [weak self] in self?.free == true }
    // In a text box, or in another window or sheet, these belong to the text there.
    let inText: () -> Bool = { [weak self] in
      guard let window = self?.editor.window else { return true }
      return NSApp.keyWindow !== window || window.firstResponder is NSText
    }
    let shared: [(String, Command, String, () -> Void)] = [
      ("Cut", .CutsCut, "cut:", { [weak self] in self?.editor.cutSelected() }),
      ("Copy", .Copy, "copy:", { [weak self] in _ = self?.editor.copyClip() }),
      ("Paste", .Paste, "paste:", { [weak self] in self?.editor.pasteClips() }),
    ]
    for (name, command, action, run) in shared {
      add(edit, name, command, ready: { [weak self] in inText() || self?.free == true }) {
        if inText() { _ = NSApp.sendAction(NSSelectorFromString(action), to: nil, from: nil) } else { run() }
      }
    }
    add(edit, "Select All", .CutsSelectAll, ready: { [weak self] in inText() || self?.free == true }) { [weak self] in
      if inText() {
        _ = NSApp.sendAction(NSSelectorFromString("selectAll:"), to: nil, from: nil)
      } else {
        self?.editor.selectAllClips()
      }
    }
    edit.addItem(.separator())
    let footage: () -> Bool = { [weak self] in self?.free == true && self?.editor.page == .edit }
    add(edit, "Connect to Video", ready: footage) { [weak self] in self?.editor.put("layer") }
    add(edit, "Insert at Playhead", ready: footage) { [weak self] in self?.editor.placeRange(insert: true) }
    add(edit, "Append to Video", ready: footage) { [weak self] in self?.editor.placeRange(insert: false) }
    add(edit, "Overwrite", ready: footage) { [weak self] in self?.editor.put("overwrite") }
    edit.addItem(.separator())
    let chosen: () -> Bool = { [weak self] in
      self.map { $0.free && $0.typing == nil && (!$0.editor.timeline.chosen.isEmpty || $0.editor.timeline.range != nil) }
        ?? false
    }
    add(edit, "Delete", ready: chosen) { [weak self] in self?.editor.removeClip() }
    add(edit, "Replace with Gap", ready: chosen) { [weak self] in self?.editor.removeClip(ripple: false) }
    add(edit, "Nudge Left", ready: chosen) { [weak self] in self?.editor.nudge(-1) }
    add(edit, "Nudge Right", ready: chosen) { [weak self] in self?.editor.nudge(1) }

    let trim = menu(bar, "Trim")
    let cutting: () -> Bool = { [weak self] in self?.free == true && self?.typing == nil }
    add(trim, "Blade", .Split, ready: cutting) { [weak self] in self?.editor.split() }
    add(trim, "Blade All", .CutsBladeAll, ready: cutting) { [weak self] in self?.editor.bladeAll() }
    add(trim, "Trim Start", ready: cutting) { [weak self] in self?.editor.trimToPlayhead(start: true) }
    add(trim, "Trim End", ready: cutting) { [weak self] in self?.editor.trimToPlayhead(start: false) }
    add(trim, "Add Title", ready: cutting) { [weak self] in self?.editor.addText("title") }
    add(trim, "Detach Audio", ready: cutting) { [weak self] in self?.editor.detachSound() }
    add(trim, "Paste Effects", ready: cutting) { [weak self] in self?.editor.pasteEffects() }
    add(trim, "Trim to Selection", ready: cutting) { [weak self] in self?.editor.trimToSelection() }
    add(trim, "Extend Edit", ready: cutting) { [weak self] in self?.editor.extendEdit() }
    add(trim, "Insert Gap", ready: cutting) { [weak self] in self?.editor.insertGap() }
    add(trim, "Cross Dissolve", .Transition, ready: cutting) { [weak self] in self?.editor.addDissolve() }
    trim.addItem(.separator())
    for (name, tool) in [("Select Tool", Tool.select), ("Trim Tool", .trim), ("Blade Tool", .blade), ("Range Tool", .range), ("Position Tool", .position)] {
      add(trim, name, ready: { [weak self] in self?.open == true }, ticked: { [weak self] in self?.editor.timeline.tool == tool }) {
        [weak self] in self?.editor.use(tool)
      }
    }

    let marking = menu(bar, "Mark")
    add(marking, "Set Start", ready: cutting) { [weak self] in self?.editor.markHere("i") }
    add(marking, "Set End", ready: cutting) { [weak self] in self?.editor.markHere("o") }
    add(marking, "Use Whole Clip", ready: cutting) { [weak self] in self?.editor.markHere("x") }
    add(marking, "Play Full Screen", .CutsFullScreen, ready: { [weak self] in self?.open == true }) { [weak self] in self?.editor.toggleFullScreen() }
    add(marking, "Enable or Disable Clip", ready: { [weak self] in self?.clip == true }) { [weak self] in self?.editor.toggleEnabled() }
    add(marking, "Solo", ready: cutting) { [weak self] in self?.editor.toggleSolo() }
    add(marking, "New Compound Clip", ready: cutting) { [weak self] in self?.editor.compound() }
    add(marking, "Break Apart Compound Clip", ready: cutting) { [weak self] in self?.editor.compound(false) }
    add(marking, "Keywords…", ready: cutting) { [weak self] in self?.editor.askKeywords() }
    add(marking, "Add Freeze Frame", ready: cutting) { [weak self] in self?.editor.freezeFrame() }
    add(marking, "Normal Speed", ready: cutting) { [weak self] in self?.editor.retime(100) }
    add(marking, "Favorite", ready: cutting) { [weak self] in self?.editor.rate(1) }
    add(marking, "Reject", ready: cutting) { [weak self] in self?.editor.rate(-1) }
    add(marking, "Remove Rating", ready: cutting) { [weak self] in self?.editor.rate(0) }
    add(marking, "Hide or Show Rejected", ready: cutting) { [weak self] in self?.editor.toggleRejected() }
    add(marking, "Show Favorites Only", ready: cutting) { [weak self] in self?.editor.toggleFavorites() }
    add(marking, "Move Playhead…", ready: cutting) { [weak self] in self?.editor.askTime() }
    add(marking, "Change Duration…", ready: cutting) { [weak self] in self?.editor.askDuration() }
    add(marking, "Previous Marker", ready: cutting) { [weak self] in self?.editor.goToMarker(-1) }
    add(marking, "Next Marker", ready: cutting) { [weak self] in self?.editor.goToMarker(1) }
    add(marking, "Deselect All", .CutsDeselect, ready: cutting) { [weak self] in self?.editor.deselect() }
    add(marking, "Loop Playback", .CutsLoop, ready: { [weak self] in self?.open == true }, ticked: { [weak self] in self?.editor.looping == true }) {
      [weak self] in self?.editor.toggleLoop()
    }
    add(marking, "Go to Start", ready: cutting) { [weak self] in self?.editor.goToMark(end: false) }
    add(marking, "Go to End", ready: cutting) { [weak self] in self?.editor.goToMark(end: true) }
    add(marking, "Set Clip Range", ready: cutting) { [weak self] in self?.editor.markClip() }
    add(marking, "Play Selection", ready: cutting) { [weak self] in self?.editor.playSelection() }
    add(marking, "Select Clip at Playhead", ready: cutting) { [weak self] in self?.editor.selectClipHere() }
    add(marking, "Add or Remove Marker", ready: cutting) { [weak self] in self?.editor.toggleMarker() }

    let clips = menu(bar, "Clip")
    add(clips, "Adjust…", ready: { [weak self] in self?.clip == true }) { [weak self] in
      self?.editor.show(.edit)
      self?.editor.adjust()
    }
    add(clips, "Volume Up", ready: { [weak self] in self?.clip == true }) { [weak self] in self?.editor.changeVolume(1) }
    add(clips, "Volume Down", ready: { [weak self] in self?.clip == true }) { [weak self] in self?.editor.changeVolume(-1) }
    let speed = NSMenu(title: "Speed")
    for percent in Inspector.speeds {
      add(
        speed, "\(Double(percent) / 100)×", ready: { [weak self] in self?.clip == true },
        ticked: { [weak self] in self?.selected?.speed == percent }
      ) { [weak self] in
        guard let self, let clip = self.selected else { return }
        self.editor.commit(["do": "retime", "clip": clip.id, "percent": percent], keep: clip.id)
      }
    }
    under(clips, speed)
    let framing = NSMenu(title: "Framing")
    for (name, fit) in Inspector.fits {
      add(
        framing, name, ready: { [weak self] in self?.clip == true },
        ticked: { [weak self] in self?.selected.map { ($0.fit ?? "cover") == fit } ?? false }
      ) { [weak self] in
        guard let self, let clip = self.selected else { return }
        self.editor.commit(["do": "set", "clip": clip.id, "style": ["fit": fit]], keep: clip.id)
      }
    }
    under(clips, framing)
    let moving: () -> Bool = { [weak self] in
      guard let self, self.clip, let clip = self.selected, let edit = self.editor.project?.edit else { return false }
      return edit.track(of: clip.id)?.kind == "video" && edit.media(clip.media)?.kind == "video"
    }
    add(clips, "Zoom In at Playhead", ready: moving) { [weak self] in
      guard let self, let clip = self.selected else { return }
      self.editor.zoomPicture(clip, percent: 160)
    }
    add(clips, "Remove Zoom", ready: { [weak self] in self?.clip == true && self?.selected?.zoom != nil }) {
      [weak self] in
      guard let self, let clip = self.selected else { return }
      self.editor.zoomPicture(clip, percent: 100)
    }
    add(clips, "Steady the Shake", ready: moving) { [weak self] in
      guard let self, let clip = self.selected else { return }
      self.editor.steady(clip)
    }
    masks.delegate = self
    under(clips, masks)
    clips.addItem(.separator())
    add(
      clips, "Record Voiceover", ready: { [weak self] in self?.free == true },
      ticked: { [weak self] in self?.editor.recording != nil }
    ) { [weak self] in
      self?.editor.show(.sound)
      self?.editor.toggleRecording()
    }
    add(clips, "Add Picture Layer", ready: { [weak self] in self?.free == true }) { [weak self] in
      self?.editor.addTrack("video")
    }
    add(clips, "Add Sound Track", ready: { [weak self] in self?.free == true }) { [weak self] in
      self?.editor.addTrack("audio")
    }

    let text = menu(bar, "Text")
    for (name, look) in [("Title", "title"), ("Hook", "hook"), ("Name Label", "label"), ("Caption", "caption")] {
      add(text, name, ready: { [weak self] in self?.free == true }) { [weak self] in
        self?.editor.show(.edit)
        self?.editor.addText(look)
      }
    }
    text.addItem(.separator())
    add(text, "Caption Everything Said", ready: { [weak self] in self?.free == true }) { [weak self] in
      self?.editor.addCaptions()
    }
    add(text, "Motion Graphics", ready: { [weak self] in self?.open == true }) { [weak self] in
      self?.editor.showTab(.graphics)
    }

    let fix = menu(bar, "Fix")
    add(fix, "Remove Pauses", ready: can) { [weak self] in self?.editor.tighten(fillers: false) }
    add(fix, "Remove Pauses and Ums", ready: can) { [weak self] in self?.editor.tighten(fillers: true) }
    fix.addItem(.separator())
    add(fix, "Improve Sound", ready: can) { [weak self] in self?.editor.fixSound() }
    add(fix, "Improve Colour", ready: can) { [weak self] in self?.editor.fixColor() }
    fix.addItem(.separator())
    add(fix, "Check the Video", ready: can) { [weak self] in self?.editor.checkVideo() }

    versions.delegate = self
    bar.addItem(withTitle: "Version", action: nil, keyEquivalent: "").submenu = versions

    let view = menu(bar, "View")
    for (name, page, key) in [("Edit", Editor.Page.edit, "1"), ("Color", .color, "2"), ("Sound", .sound, "3")] {
      add(
        view, name, key: key, ready: { [weak self] in self?.open == true },
        ticked: { [weak self] in self?.editor.page == page }
      ) { [weak self] in self?.editor.show(page) }
    }
    view.addItem(.separator())
    for (name, tab) in [("Footage", Editor.Tab.footage), ("Graphics", .graphics), ("Sounds", .sounds), ("Transcript", .words)] {
      add(
        view, name, ready: { [weak self] in self?.open == true },
        ticked: { [weak self] in self?.editor.page == .edit && self?.editor.tab == tab }
      ) { [weak self] in self?.editor.showTab(tab) }
    }
    view.addItem(.separator())
    add(
      view, "Inspector", .CutsInspector, ready: { [weak self] in self?.open == true },
      ticked: { [weak self] in self?.editor.inspecting == true }
    ) { [weak self] in self?.editor.toggleInspector() }
    add(
      view, "Timeline Index", .CutsIndex, ready: { [weak self] in self?.open == true },
      ticked: { [weak self] in self?.editor.timelineIndex.isHidden == false }
    ) { [weak self] in self?.editor.toggleIndex() }
    view.addItem(.separator())
    add(view, "Zoom Timeline In", .ZoomIn, ready: { [weak self] in self?.open == true }) { [weak self] in
      self?.editor.zoom(2)
    }
    add(view, "Zoom Timeline Out", .ZoomOut, ready: { [weak self] in self?.open == true }) { [weak self] in
      self?.editor.zoom(0.5)
    }
    add(view, "Zoom to Fit", ready: { [weak self] in self?.open == true }) { [weak self] in
      self?.editor.zoomToFit()
    }
    add(view, "Skimming", ready: { [weak self] in self?.open == true }, ticked: { [weak self] in
      self?.editor.timeline.skimming == true
    }) { [weak self] in self?.editor.toggleSkimming() }
    add(view, "Snapping", ready: { [weak self] in self?.open == true }, ticked: { [weak self] in
      self?.editor.timeline.snapping == true
    }) { [weak self] in self?.editor.toggleSnapping() }
    view.addItem(.separator())
    add(view, "Show or Hide Next Step", ready: { [weak self] in self?.open == true }) { [weak self] in
      self?.editor.toggleSteps()
    }
    add(view, "Show or Hide Chat", .CutsChat, ready: { [weak self] in self?.open == true }) { [weak self] in
      self?.editor.toggleChat()
    }

    let help = menu(bar, "Help")
    add(help, "Editing Dictionary", ready: { [weak self] in self?.editor.project != nil }) { [weak self] in
      self?.editor.showDictionary()
    }
    NSApp?.helpMenu = help
    return bar
  }

  // The mask and version menus are filled as they are opened.
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    if menu === masks {
      if clip, let items = editor.maskItems() {
        for item in items.items {
          items.removeItem(item)
          menu.addItem(item)
        }
      } else {
        menu.addItem(withTitle: "Select a picture clip first", action: nil, keyEquivalent: "")
      }
      return
    }
    add(menu, "New Version…", .CutsNewVersion, ready: { [weak self] in self?.free == true }) { [weak self] in
      self?.editor.newVersion()
    }
    add(menu, "Compare Versions", ready: { [weak self] in self?.open == true }) { [weak self] in
      self?.editor.compareVersions()
    }
    guard let project = editor.project, let root = editor.root else { return }
    menu.addItem(.separator())
    for version in project.versions(root) {
      add(
        menu, version.name, ready: { [weak self] in self?.free == true },
        ticked: { version.version == project.current.version }
      ) { [weak self] in self?.editor.openVersion(version.version) }
    }
  }
}
