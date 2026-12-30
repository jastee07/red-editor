// Titles, captions, sound and picture fixes, the check and the transcript. Each one is a single
// step of the engine's, so Undo takes it back.
import AppKit

extension Editor {
  private func popUp(_ entries: [(String, () -> Void)?], from button: NSView) {
    let menu = NSMenu()
    menu.autoenablesItems = false
    for entry in entries {
      guard let (name, run) = entry else {
        menu.addItem(.separator())
        continue
      }
      let item = NSMenuItem(title: name, action: #selector(Pick.run), keyEquivalent: "")
      let pick = Pick(run)
      item.target = pick
      item.representedObject = pick
      menu.addItem(item)
    }
    menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
  }
  func textMenu(from button: NSView) {
    popUp(
      [
        ("Title", { [weak self] in self?.addText("title") }),
        ("Hook (big opening words)", { [weak self] in self?.addText("hook") }),
        ("Name label", { [weak self] in self?.addText("label") }),
        ("One caption", { [weak self] in self?.addText("caption") }),
        nil,
        ("Caption everything that is said", { [weak self] in self?.addCaptions() }),
      ], from: button)
  }
  func fixMenu(from button: NSView) {
    popUp(
      [
        ("Remove pauses", { [weak self] in self?.tighten(fillers: false) }),
        ("Remove pauses and ums", { [weak self] in self?.tighten(fillers: true) }),
        nil,
        ("Improve sound", { [weak self] in self?.fixSound() }),
        ("Improve colour", { [weak self] in self?.fixColor() }),
        nil,
        ("Check the video", { [weak self] in self?.checkVideo() }),
      ], from: button)
  }

  /// Three seconds of words at the playhead, then the panel to type them.
  func addText(_ look: String) {
    guard let project else { return }
    let edit = project.edit
    let at = program.cursorFrame
    var actions = [Object]()
    // Any words track with room there. Captions keeps to itself.
    var track = edit.tracks.first { t in
      t.kind == "text" && !t.hidden && t.name != "Captions"
        && !t.clips.contains { $0.start < at + 90 && $0.end > at }
    }?.id
    if track == nil {
      var n = 1
      while edit.tracks.contains(where: { $0.name == (n == 1 ? "Text" : "Text \(n)") }) { n += 1 }
      actions.append(["do": "add_track", "name": n == 1 ? "Text" : "Text \(n)", "kind": "text"])
      track = edit.next_id
    }
    let words = ["title": "Your title", "hook": "Your opening line", "label": "Name", "caption": "Caption"]
    actions.append([
      "do": "text", "text": words[look] ?? "Text", "start": Double(at) / 30, "duration": 3, "look": look,
      "track": track!,
    ])
    let before = Set(edit.tracks.flatMap(\.clips).map(\.id))
    work("Adding words…", done: { [weak self] in
      guard let self, let edit = self.project?.edit,
        let added = edit.tracks.flatMap(\.clips).first(where: { !before.contains($0.id) })
      else { return }
      self.timeline.selected = added.id
      self.adjust()
      self.checkTextSupport()
    }) { root in try project.change(root, actions: actions) }
  }
  func addCaptions() {
    guard let project else { return }
    work(
      "Listening, then writing captions…", success: "Captions added. Check them: names are often heard wrong.",
      done: { [weak self] in self?.checkTextSupport() }
    ) { root in
      try Project.call(root, "captions", ["expected_revision": project.revision])
    }
  }
  // The export draws words with ffmpeg, and some builds of it cannot. Say so now, not at the end.
  private func checkTextSupport() {
    DispatchQueue.global(qos: .utility).async {
      guard let filters = try? run(URL(fileURLWithPath: "/usr/bin/env"), ["ffmpeg", "-hide_banner", "-filters"]),
        !String(decoding: filters, as: UTF8.self).contains(" drawtext ")
      else { return }
      DispatchQueue.main.async { [weak self] in
        self?.report(problem("This Mac's ffmpeg cannot draw words, so export would fail. Install ffmpeg-full."))
      }
    }
  }
  private func first(_ reply: String) -> String {
    String(reply.split(separator: "\n").first ?? "Done.")
      .replacingOccurrences(of: " with `see`", with: "")
  }
  // Runs one of the engine's fixes and reports what it says it did.
  private func fix(_ message: String, _ tool: String, _ args: Object) {
    let reply = Reply()
    work(message, done: { [weak self] in
      guard let self else { return }
      self.say("\(self.first(reply.text))  Undo takes it back.")
    }) { root in reply.text = try Project.call(root, tool, args) }
  }
  func tighten(fillers: Bool) {
    guard let project else { return }
    fix("Listening for pauses…", "tighten", ["expected_revision": project.revision, "fillers": fillers])
  }
  /// The selected clip, or every clip when none is selected.
  private var chosenClips: Object {
    timeline.selected >= 0 ? ["clips": [timeline.selected]] : [:]
  }
  func fixSound() { fix("Measuring and cleaning the sound…", "fix_sound", chosenClips) }
  func fixColor() { fix("Measuring and correcting colour…", "fix_color", chosenClips) }

  func checkVideo() {
    let reply = Reply()
    work("Checking the video…", done: { [weak self] in
      guard let self else { return }
      let found = Finding.read(reply.text)
      self.findings = found
      guard let first = found.first else {
        self.say("Checked: no gaps, missing files or words out of place.")
        return
      }
      self.say("Check: \(found.count) to look at. First at \(stamp(first.from)): \(first.words)")
      self.jump(false, first.from)
      if self.window?.isVisible != true { return }
      let alert = NSAlert()
      alert.messageText = found.count == 1 ? "1 thing to look at" : "\(found.count) things to look at"
      alert.informativeText = found.prefix(10).map { "\(stamp($0.from))   \($0.words)" }.joined(separator: "\n")
      alert.runModal()
    }) { root in reply.text = try Project.call(root, "validate_edit", [:]) }
  }

  /// Opens the panel for the selected clip.
  func adjust() {
    guard !saving, !chatting, let edit = project?.edit, let track = edit.track(of: timeline.selected),
      let clip = track.clips.first(where: { $0.id == timeline.selected })
    else { return }
    popover?.close()
    let words = clip.graphic == nil && !(clip.text ?? "").isEmpty
    let heard = !track.muted && edit.media(clip.media)?.sound == true
    let media = edit.media(clip.media)
    let moves = media.map { $0.kind != "image" } ?? false
    let panel = Inspector(
      clip, words: words, heard: heard,
      pictured: track.kind == "video" && media != nil,
      timed: moves && clip.speed_keys?.isEmpty != false,
      follows: track.kind == "video" && track.clips.contains { $0.start + $0.len == clip.start },
      separable: heard && track.kind == "video" && clip.volume > 0)
    panel.apply = { [weak self] actions in
      guard let self, let project = self.project else { return }
      self.popover?.close()
      self.work("Saving edit…", keep: clip.id) { root in try project.change(root, actions: actions) }
    }
    inspector = panel
    let popover = NSPopover()
    popover.behavior = .transient
    popover.appearance = NSAppearance(named: .darkAqua)
    popover.contentViewController = panel
    self.popover = popover
    panel.loadViewIfNeeded()
    if window?.isVisible == true {
      popover.show(relativeTo: adjustTool.bounds, of: adjustTool, preferredEdge: .maxY)
      if words { panel.view.window?.makeFirstResponder(panel.text) }
    }
  }

  /// Fills the Words tab. The first time, Red has to listen to the footage.
  func loadWords() {
    guard let root, let edit = project?.edit, let revision = project?.revision else { return }
    if edit.length == 0 {
      phrases.rows = []
      phrases.message = "Add a clip to your video, and what is said in it shows here."
      return
    }
    guard heardRevision != revision else { return }
    heardRevision = revision
    if phrases.rows.isEmpty { phrases.message = "Listening to your video. The first time takes a while." }
    listening.async {
      let result = Result<[Phrase], Error> { () throws -> [Phrase] in
        var all = [Phrase](), offset = 0
        while true {
          let page = try Project.call(root, "transcript", ["offset": offset, "limit": 500])
          let rows = Phrase.parse(page)
          all += rows
          offset += rows.count
          if rows.isEmpty || !page.contains("Next: transcript") { return all }
        }
      }
      DispatchQueue.main.async { [weak self] in
        guard let self, self.root == root, self.heardRevision == revision else { return }
        switch result {
        case .success(let all):
          self.phrases.rows = all
          self.phrases.message = all.isEmpty ? "Nothing is said in this video." : ""
        case .failure(let error):
          self.phrases.rows = []
          self.phrases.message = error.localizedDescription
          self.heardRevision = -1
        }
        self.needsLayout = true
      }
    }
  }
  func cut(_ phrase: Phrase) {
    guard !chatting else { return }
    fix(
      "Cutting the line…", "cut_parts",
      ["summary": "Cut a line in Red Cuts", "parts": [["from": phrase.from, "to": phrase.to]]])
  }
}

// What a background job answered.
private final class Reply { var text = "" }

// Lets a menu item run a closure.
private final class Pick: NSObject {
  let body: () -> Void
  init(_ body: @escaping () -> Void) { self.body = body }
  @objc func run() { body() }
}

/// One thing the engine's check noticed.
struct Finding {
  let from: Int, words: String
  static func read(_ report: String) -> [Finding] {
    guard let data = report.data(using: .utf8),
      let object = try? JSONSerialization.jsonObject(with: data) as? Object,
      let list = object["findings"] as? [Object]
    else { return [] }
    let meaning = [
      "empty_timeline": "The video is empty.", "picture_gap": "No picture here. The screen is black.",
      "empty_text": "A title has no words.", "short_caption": "A caption is too quick to read.",
      "overlapping_captions": "Two captions show at once.", "unsafe_text": "Words sit too near the edge.",
      "unsafe_graphic": "A graphic sits too near the edge.", "graphic_over_text": "A graphic covers words.",
      "missing_media": "A file is missing from this Mac.", "cut_word": "A cut lands in the middle of a word.",
      "graphic_jump": "A graphic jumps.", "graphic_flicker": "A graphic flickers.",
      "clipped_motion_text": "Moving words are cut off.",
    ]
    return list.compactMap { f in
      guard let from = f["from"] as? Int, let code = f["code"] as? String else { return nil }
      return Finding(from: from, words: meaning[code] ?? code.replacingOccurrences(of: "_", with: " "))
    }
  }
}
