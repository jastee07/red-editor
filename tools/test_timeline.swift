// Drives the Cuts timeline with mouse events against the real engine, on a throwaway project.
// Compile with the Cuts sources except main.swift, beside a copy of red-engine. The argument is
// where to save a picture of the window.
import AVFoundation
import AppKit

@main struct TestTimeline {
  static func wait(_ what: String, _ condition: () -> Bool) throws {
    let end = CACurrentMediaTime() + 60
    while !condition() {
      if CACurrentMediaTime() > end { throw problem("Timed out waiting for \(what)") }
      RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.02))
    }
  }
  static func main() throws {
    _ = NSApplication.shared
    let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("red-\(UUID().uuidString)")
    try run(engine, ["new", root.path, "youtube"])
    let sources = ["a", "b"].map { root.appendingPathComponent("\($0).mp4").path }
    for (path, what) in zip(sources, ["color=c=red:s=640x360:r=30:d=4", "testsrc2=s=640x360:r=30:d=4"]) {
      try run(
        URL(fileURLWithPath: "/usr/bin/env"),
        ["ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i", what, "-pix_fmt", "yuv420p", path])
    }
    try run(engine, ["ingest", root.path] + sources)
    for media in try Project.read(root).edit.media {
      try Project.read(root).change(root, action: ["do": "place", "media": media.id])
    }
    try Project.read(root).change(root, action: ["do": "text", "text": "Opening title", "start": 1.0, "duration": 2.0])

    setenv("RED_SETTINGS_FILE", root.appendingPathComponent("settings.json").path, 1)
    let editor = Editor(frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
    let window = NSWindow(contentRect: editor.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: .darkAqua)
    window.contentView = editor
    editor.open(root)
    editor.layoutSubtreeIfNeeded()
    defer { editor.stop() }
    let line = editor.timeline

    func names() -> [String] { line.lanes.map(\.name) }
    func clips(_ name: String) -> [[Int]] {
      (line.lanes.first { $0.name == name }?.clips ?? []).map { [$0.start, $0.end] }
    }
    func check(_ name: String, _ expected: [[Int]]) {
      precondition(clips(name) == expected, "\(name) is \(clips(name)), not \(expected)")
    }
    func at(_ frame: Int, _ name: String) -> CGPoint {
      CGPoint(x: line.px(frame), y: line.ruler + (CGFloat(names().firstIndex(of: name)!) + 0.5) * line.row)
    }
    func mouse(_ type: NSEvent.EventType, _ p: CGPoint) -> NSEvent {
      NSEvent.mouseEvent(
        with: type, location: line.convert(p, to: nil), modifierFlags: [], timestamp: 0,
        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }
    func drag(_ from: CGPoint, _ to: CGPoint) {
      line.mouseDown(with: mouse(.leftMouseDown, from))
      line.mouseDragged(with: mouse(.leftMouseDragged, to))
      line.mouseUp(with: mouse(.leftMouseUp, to))
    }

    precondition(names() == ["Text", "B-roll", "Main", "Music"], "Rows are \(names())")
    check("Main", [[0, 120], [120, 240]])

    editor.addTrack("video")
    try wait("the new layer") { names().count == 5 }
    precondition(names() == ["Text", "Layer 3", "B-roll", "Main", "Music"], "Rows are \(names())")
    editor.layoutSubtreeIfNeeded()

    // The second Main clip, up onto the new layer and three seconds earlier.
    drag(at(180, "Main"), at(90, "Layer 3"))
    try wait("the move") { clips("Layer 3").count == 1 }
    check("Layer 3", [[30, 150]])
    check("Main", [[0, 120]])

    // Its right edge, one second in.
    var edge = at(150, "Layer 3")
    edge.x -= 2
    drag(edge, CGPoint(x: edge.x + line.px(120) - line.px(150), y: edge.y))
    try wait("the trim") { clips("Layer 3") == [[30, 120]] }

    // Onto a track of another kind: nothing changes.
    let revision = try Project.read(root).revision
    drag(at(60, "Layer 3"), at(60, "Music"))
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 1))
    let after = try Project.read(root).revision
    precondition(after == revision, "A refused drag changed the project")

    // Trimming Main closes the gap, on the layers too.
    edge = at(120, "Main")
    edge.x -= 2
    drag(edge, CGPoint(x: edge.x + line.px(90) - line.px(120), y: edge.y))
    try wait("the ripple trim") { clips("Main") == [[0, 90]] }
    check("Layer 3", [[30, 90]])
    check("Text", [[30, 90]])

    // Back onto Main after the first clip, then ahead of it: the layers follow their own clip.
    drag(at(60, "Layer 3"), at(150, "Main"))
    try wait("the move back") { clips("Main").count == 2 }
    check("Main", [[0, 90], [120, 180]])
    drag(at(150, "Main"), at(15, "Main"))
    try wait("the reorder") { clips("Main") == [[0, 60], [60, 150]] }
    check("Text", [[90, 150]])

    // Shrink the second Main clip into a corner from the viewer.
    let small = line.lanes.first { $0.name == "Main" }!.clips[1].id
    drag(at(100, "Main"), at(100, "Main"))
    try wait("the selection") { line.selected == small }
    editor.program.seek(100)
    let handles = editor.handles
    func picture() -> Clip { line.edit!.tracks.flatMap(\.clips).first { $0.id == small }! }
    func pull(_ from: CGPoint, _ to: CGPoint) {
      func event(_ type: NSEvent.EventType, _ p: CGPoint) -> NSEvent {
        NSEvent.mouseEvent(
          with: type, location: handles.convert(p, to: nil), modifierFlags: [], timestamp: 0,
          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
      }
      handles.mouseDown(with: event(.leftMouseDown, from))
      handles.mouseDragged(with: event(.leftMouseDragged, to))
      handles.mouseUp(with: event(.leftMouseUp, to))
    }
    let screen = handles.screen
    let middle = CGPoint(x: screen.midX, y: screen.midY)
    let corner = handles.corner!
    pull(corner, CGPoint(x: (corner.x + middle.x) / 2, y: (corner.y + middle.y) / 2))
    try wait("the resize") { picture().scale < 60 }
    pull(middle, CGPoint(x: middle.x + screen.width / 4, y: middle.y - screen.height / 4))
    try wait("the placing") { picture().x == 75 }
    precondition(picture().y == 25, "y is \(picture().y ?? -1)")

    // A mask on that red corner picture, drawn by the viewer's own compositor.
    func redness(_ x: Int, _ y: Int) throws -> CGFloat {
      let item = editor.program.player.currentItem!
      let generator = AVAssetImageGenerator(asset: item.asset)
      generator.videoComposition = item.videoComposition
      generator.requestedTimeToleranceBefore = .zero
      generator.requestedTimeToleranceAfter = .zero
      let image = try generator.copyCGImage(at: time(100), actualTime: nil)
      return NSBitmapImageRep(cgImage: image).colorAt(x: x, y: y)!.redComponent
    }
    func clip() -> Clip { picture() }
    editor.setMask("rectangle")
    try wait("the mask") { clip().mask != nil }
    let inside = try redness(960, 180)
    let outside = try redness(660, 20)
    precondition(inside > 0.6, "The middle of the mask is not shown: \(inside)")
    precondition(outside < 0.2, "Outside the mask still shows: \(outside)")

    // Widen it from its top left corner.
    let knob = handles.knobs[0]
    pull(knob, CGPoint(x: knob.x - screen.width / 8, y: knob.y - screen.height / 8))
    try wait("the reshaped mask") { (clip().mask?.keys[0].points[0].x ?? 25) < 10 }
    let corner2 = try redness(660, 20)
    precondition(corner2 > 0.6, "The widened mask does not show the corner: \(corner2)")

    // A second key makes it move.
    editor.program.seek(120)
    editor.addKey()
    try wait("the key") { clip().mask?.keys.count == 2 }

    editor.program.seek(100)
    editor.drawMask()
    let box = handles.outline!
    for p in [(0.2, 0.2), (0.8, 0.2), (0.5, 0.8)] {
      let at = CGPoint(x: box.minX + box.width * p.0, y: box.minY + box.height * p.1)
      pull(at, at)
    }
    handles.finishDrawing()
    try wait("the drawing") { clip().mask?.shape == "drawn" }

    editor.copyAbove()
    try wait("the cut-out") { names().first == "Cut-out 1" }

    // A new version is a copy. Changing it leaves the first one alone.
    func open() -> String { editor.versionMenu.itemTitle(at: 0) }
    func mainLengths() throws -> [Int] { try Project.read(root).edit.main!.clips.map(\.len) }
    let first = try Project.read(root).current
    let original = try mainLengths()
    let originalLength = try Project.read(root).edit.length
    editor.createVersion("Tighter intro")
    try wait("the new version") { open() == "Version: Tighter intro" }
    let copied = try mainLengths()
    precondition(copied == original, "The new version is not a copy")
    precondition(
      editor.versionMenu.itemTitles == ["Version: Tighter intro", first.name, "Tighter intro", "", "New version…", "Compare versions"],
      "Menu is \(editor.versionMenu.itemTitles)")
    let clip = try Project.read(root).edit.main!.clips[0].id
    try Project.read(root).change(root, action: ["do": "remove", "clip": clip, "ripple": true])
    let shorter = try mainLengths()
    let shorterLength = try Project.read(root).edit.length
    editor.openVersion(first.version)
    try wait("the first version") { open() == "Version: \(first.name)" }
    let kept = try mainLengths()
    precondition(kept == original, "The first version changed")
    editor.openVersion(first.version + 1)
    try wait("the second version") { open() == "Version: Tighter intro" }
    let edited = try mainLengths()
    precondition(edited == shorter, "The second version lost its edit")

    // The Versions tab plays the other one on the left, and E brings a marked stretch of it over.
    editor.showTab(.versions)
    precondition(editor.viewed?.version.version == first.version, "The first version is not on the left")
    precondition(editor.versionList.rows.count == 2)
    try wait("the other version") { editor.source.length == originalLength }
    editor.mark("x")
    editor.placeRange(insert: false)
    let whole = shorterLength + originalLength
    try wait("the copy") { (try? Project.read(root).edit.length) == whole && !editor.saving }
    let mixed = try mainLengths()
    precondition(mixed == shorter + original, "Main is \(mixed)")

    // The chat panel, with a stand-in for Claude Code that makes a new version through Red's tools.
    let bin = root.appendingPathComponent("bin")
    try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
    let fake = bin.appendingPathComponent("claude")
    try #"""
      #!/usr/bin/env python3
      import json, subprocess, sys
      sys.stdin.read()
      server = json.loads(sys.argv[sys.argv.index("--mcp-config") + 1])["mcpServers"]["red"]
      call = dict(jsonrpc="2.0", id=1, method="tools/call", params=dict(name="versions", arguments={"new": "Mix"}))
      subprocess.run([server["command"], *server["args"]], input=json.dumps(call) + "\n", text=True, check=True, stdout=subprocess.DEVNULL)
      print(json.dumps(dict(type="result", result="Put the mix in a new version called Mix.", session_id="s")))
      """#.write(to: fake, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
    setenv("PATH", "\(bin.path):" + String(cString: getenv("PATH")), 1)
    precondition(editor.chat.isHidden, "The chat should start closed")
    editor.toggleChat()
    editor.chat.field.stringValue = "Mix the two versions"
    editor.chat.submit()
    precondition(editor.chatting, "The message was not sent")
    try wait("the answer") { !editor.chatting }
    try wait("the AI's new version") { open() == "Version: Mix" }
    let said = Talk.read(root).map(\.text)
    precondition(
      said == ["Mix the two versions", "Put the mix in a new version called Mix."], "The chat says \(said)")

    RunLoop.current.run(until: Date(timeIntervalSinceNow: 2))
    editor.layoutSubtreeIfNeeded()
    let shot = editor.bitmapImageRepForCachingDisplay(in: editor.bounds)!
    editor.cacheDisplay(in: editor.bounds, to: shot)
    try shot.representation(using: .png, properties: [:])!.write(
      to: URL(fileURLWithPath: CommandLine.arguments[1]))
    // J, K and L on the timeline viewer, through the same handler as the keyboard.
    func press(_ key: String) {
      _ = editor.key(
        NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
          context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0)!)
      editor.letGo(
        NSEvent.keyEvent(
          with: .keyUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
          context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0)!)
    }
    let viewer = editor.program
    line.seek(0)
    try wait("the viewer") { viewer.player.currentItem?.status == .readyToPlay && viewer.cursorFrame == 0 }
    press("j")
    precondition(!viewer.playing, "J at the start should do nothing")
    for speed: Float in [1, 2, 4, 8, 8] {
      press("l")
      precondition(viewer.playing && viewer.rate == speed, "L gave \(viewer.rate), not \(speed)")
    }
    press("k")
    precondition(!viewer.playing && viewer.player.rate == 0, "K did not stop")
    press("l")
    press("l")
    let began = viewer.cursorFrame
    try wait("fast playback") { viewer.cursorFrame >= min(viewer.length - 1, began + 30) }
    press("k")
    line.seek(150)
    press("j")
    precondition(viewer.playing && viewer.rate == -1, "J gave \(viewer.rate)")
    try wait("reverse playback") { viewer.cursorFrame <= 130 }
    press("j")
    precondition(viewer.rate == -2)
    try wait("the start") { !viewer.playing }
    precondition(viewer.cursorFrame == 0, "Reverse stopped at \(viewer.cursorFrame)")
    print("J, K and L passed")

    // Delete takes the selected clip off Main and closes the gap.
    let before = try mainLengths()
    let total = try Project.read(root).edit.length
    let gone = try Project.read(root).edit.main!.clips[0]
    line.selected = gone.id
    _ = editor.key(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
        context: nil, characters: "\u{7f}", charactersIgnoringModifiers: "\u{7f}", isARepeat: false, keyCode: 51)!)
    try wait("the delete") { (try? mainLengths()) == Array(before.dropFirst()) && !editor.saving }
    let after2 = try Project.read(root).edit.length
    precondition(after2 == total - gone.len, "Delete left a gap: \(after2)")

    // A changed shortcut is saved where the full editor reads it, and takes the key from its old command.
    let taken = try Keymap.shared.rebind(.Split, "l")
    precondition(taken == .Forward, "l was taken from \(String(describing: taken))")
    precondition(Keymap.shared.command(for: "l") == .Split && Keymap.shared.keys(.Forward).isEmpty)
    let saved = Keymap.settings()["keys"] as? [Object] ?? []
    precondition(saved.compactMap { $0["command"] as? String }.sorted() == ["Forward", "Split"], "Saved \(saved)")
    try Keymap.shared.reset()
    precondition(Keymap.shared.command(for: "l") == .Forward && (Keymap.settings()["keys"] as? [Object])?.isEmpty == true)
    print("Delete and shortcuts passed")

    func picture(_ view: NSView, _ name: String) throws {
      view.layoutSubtreeIfNeeded()
      let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
      view.cacheDisplay(in: view.bounds, to: image)
      let path = CommandLine.arguments[1].replacingOccurrences(of: ".png", with: "-\(name).png")
      try image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    }
    // A title added from the menu lands on a words track, with its panel ready.
    func words() -> [Clip] {
      (try? Project.read(root).edit.tracks.filter { $0.kind == "text" }.flatMap(\.clips)) ?? []
    }
    let had = words().count
    line.seek(0)
    try wait("the start of the video") { editor.program.cursorFrame == 0 }
    editor.addText("hook")
    try wait("the hook") { words().count == had + 1 && editor.inspector != nil && !editor.saving }
    let hook = words().first { $0.look == "hook" }!
    precondition(line.selected == hook.id && hook.len == 90, "The hook is not selected: \(line.selected)")
    precondition(TitleLayer.shown(line.edit!, at: 0).contains { $0.id == hook.id }, "The hook is not drawn")
    let panel = editor.inspector!
    precondition(panel.changes.isEmpty, "An untouched panel would change \(panel.changes)")
    panel.text.stringValue = "Watch this first"
    panel.fadeIn.doubleValue = 0.5
    panel.position.selectItem(at: 2)
    panel.done()
    try wait("the words") {
      words().contains { $0.text == "Watch this first" && $0.fade_in == 15 && $0.y == 80 } && !editor.saving
    }

    // Speed and framing on a picture clip. The next Main clip stays joined to it.
    func onMain() -> [Clip] { (try? Project.read(root).edit.main?.clips) ?? [] }
    let fast = onMain()[0]
    line.selected = fast.id
    editor.adjust()
    let shape = editor.inspector!
    precondition(shape.changes.isEmpty, "An untouched panel would change \(shape.changes)")
    shape.speed.selectItem(at: Inspector.speeds.firstIndex(of: 200)!)
    shape.framing.selectItem(at: 1)
    shape.done()
    try wait("the speed") { onMain().first?.speed == 200 && !editor.saving }
    precondition(onMain()[0].fit == "contain" && onMain()[0].len == fast.len / 2, "Clip is \(onMain()[0].len)")
    precondition(onMain().count < 2 || onMain()[1].start == onMain()[0].end, "Speed left a gap")

    // The AI is chosen here, and each one keeps its own model.
    try Assistant.use(model: "opus")
    try Assistant.choose("Codex")
    precondition(Assistant.current.1 == "Codex" && Assistant.model.isEmpty)
    try Assistant.choose("Claude")
    precondition(Assistant.model == "opus", "Claude's model was lost: \(Assistant.model)")
    try Assistant.use(model: "")

    // The check names what is wrong and takes the playhead there.
    editor.checkVideo()
    try wait("the check") { !editor.saving }
    precondition(editor.findings.allSatisfy { !$0.words.contains("_") }, "Findings read \(editor.findings.map(\.words))")

    let heard = Phrase.parse("[0.00-1.50] Hello there\n[2.00-3.25] and welcome\nPhrases 2. Showing 1-2.\n")
    precondition(heard.map(\.text) == ["Hello there", "and welcome"] && heard[1].from == 2)
    editor.showTab(.words)
    try wait("the transcript") { !editor.phrases.message.hasPrefix("Listening") }
    editor.phrases.rows = heard
    editor.phrases.message = ""

    line.selected = words().first { $0.look == "hook" }!.id
    line.seek(30)
    try wait("the playhead") { editor.program.cursorFrame == 30 }
    try picture(editor, "titles")
    editor.adjust()
    try picture(editor.inspector!.view, "adjust")
    print("Titles and adjust passed")

    // The menu bar, and the Color and Sound views on the same clip and playhead.
    let menus = MenuBar(editor)
    let bar = menus.build()
    precondition(
      bar.items.map(\.title) == ["Red Cuts", "File", "Edit", "Trim", "Mark", "Clip", "Text", "Fix", "Version", "View", "Help"],
      "Menus are \(bar.items.map(\.title))")
    line.selected = -1
    editor.show(.color)
    editor.layoutSubtreeIfNeeded()
    precondition(editor.source.isHidden && !editor.panel.isHidden, "Color did not take over")
    precondition(editor.program.cursorFrame == 30, "The playhead moved to \(editor.program.cursorFrame)")
    guard let graded = editor.panel.clip else { fatalError("No clip to colour") }
    editor.panel.slider("warmth")!.doubleValue = 60
    editor.panel.commit("warmth")
    func colour() -> Int? { (try? Project.read(root).edit.main?.clips.first { $0.id == graded.id }?.warmth) ?? nil }
    try wait("the warmth") { colour() == 60 && !editor.saving }
    precondition(editor.panel.slider("warmth")!.doubleValue == 60, "The panel lost the warmth")
    precondition(
      editor.program.player.currentItem?.videoComposition?.customVideoCompositorClass != nil,
      "The preview does not show the colour")
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 1))
    try picture(editor, "color")
    editor.show(.sound)
    editor.layoutSubtreeIfNeeded()
    precondition(editor.panel.slider("treble") != nil && editor.panel.slider("warmth") == nil)
    try picture(editor, "sound")
    editor.show(.edit)
    editor.showTab(.graphics)
    try wait("the templates") { editor.graphics.entries.contains { $0.title == "Lower third" } }
    try picture(editor, "graphics")
    // A motion graphic goes on from its tab, and its words are changed in Adjust.
    func graphics() -> [Clip] {
      (try? Project.read(root).edit.tracks.flatMap(\.clips).filter { $0.graphic != nil }) ?? []
    }
    editor.inspector = nil
    editor.addGraphic("Lower third")
    try wait("the graphic") { graphics().count == 1 && editor.inspector != nil && !editor.saving }
    let words2 = editor.inspector!
    precondition(words2.changes.isEmpty, "An untouched graphic would change \(words2.changes)")
    precondition(words2.fields.map(\.name).contains("name"), "Fields are \(words2.fields.map(\.name))")
    words2.fields.first { $0.name == "name" }!.box.stringValue = "Sam Lee"
    words2.done()
    try wait("the name") {
      graphics().first?.graphic?.fields?.contains { $0.value == "Sam Lee" } == true && !editor.saving
    }

    // A photo is listed with the footage, plays in the viewer and goes on the timeline.
    let photo = root.appendingPathComponent("footage/photo.png")
    let paint = NSImage(size: NSSize(width: 640, height: 360), flipped: false) { rect in
      NSColor.orange.setFill()
      rect.fill()
      return true
    }
    let pixels = NSBitmapImageRep(data: paint.tiffRepresentation!)!
    try pixels.representation(using: .png, properties: [:])!.write(to: photo)
    try wait("the photo") { editor.browser.media.contains { $0.kind == "image" } && !editor.saving }
    let added = editor.browser.media.first { $0.kind == "image" }!
    editor.browser.choose(added.id, nil)
    precondition(editor.source.length == 150, "A photo is \(editor.source.length) frames")
    let mainBefore = onMain().count
    editor.placeRange(insert: false)
    try wait("the photo on Main") { onMain().count == mainBefore + 1 && !editor.saving }
    precondition(onMain().last?.len == 150 && editor.program.player.currentItem != nil, "The photo is not on Main")

    // A recording lands on the voice track.
    let voice = root.appendingPathComponent("recordings/Voice 1.wav")
    try FileManager.default.createDirectory(
      at: voice.deletingLastPathComponent(), withIntermediateDirectories: true)
    try run(
      URL(fileURLWithPath: "/usr/bin/env"),
      [
        "ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-f", "lavfi", "-i",
        "aevalsrc=0.4*sin(2*PI*220*t)*gt(mod(t\\,0.6)\\,0.2):d=2:s=48000", voice.path,
      ])
    editor.land("Voice 1", at: 0, frames: 60)
    try wait("the voiceover") {
      (try? Project.read(root).edit.tracks.contains { $0.name == "Voice" && !$0.clips.isEmpty }) == true
        && !editor.saving
    }
    editor.show(.sound)
    editor.layoutSubtreeIfNeeded()
    try picture(editor, "voice")
    editor.show(.edit)
    editor.showTab(.footage)
    try picture(editor, "photo")

    editor.showTab(.sounds)
    precondition(editor.browser.media.allSatisfy { $0.kind == "audio" }, "Sounds lists pictures")
    editor.loadDictionary()
    try wait("the dictionary") { editor.dictionary.terms.count > 20 }
    precondition(editor.dictionary.text.contains("Jump cut"), "The dictionary does not list its words")
    editor.dictionary.find("see the next shot")
    editor.dictionary.find("J-cut")
    precondition(
      editor.dictionary.text.contains("J-cut") && !editor.dictionary.text.contains("Jump cut"), "Search did not narrow")
    editor.dictionary.find("")
    try picture(editor.dictionary.window.contentView!, "dictionary")
    print("Menus and views passed")

    // Pictures of the start screen and the shortcuts list, for a person to look at.
    // Another program saves a file into footage, then edits the project. Both show by themselves.
    editor.showTab(.footage)
    let count = editor.browser.media.count
    try FileManager.default.copyItem(
      atPath: sources[0], toPath: root.appendingPathComponent("footage/from-outside.mp4").path)
    try wait("the new footage") { editor.browser.media.contains { $0.name == "from-outside.mp4" } }
    precondition(editor.browser.media.count == count + 1, "Footage was added twice")
    let stillWords = words().count
    try Project.read(root).change(
      root, actions: [["do": "add_track", "name": "Outside", "kind": "text"]])
    try wait("the outside edit") { names().contains("Outside") }
    precondition(words().count == stillWords)
    print("Outside changes passed")

    editor.showWelcome()
    try picture(editor, "welcome")
    let list = ShortcutList(frame: NSRect(x: 0, y: 0, width: 520, height: 0))
    list.setFrameSize(NSSize(width: 520, height: list.height))
    try picture(list, "shortcuts")

    // A fresh two-clip video for the Final Cut keys.
    let root2 = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("red-\(UUID().uuidString)")
    try run(engine, ["new", root2.path, "youtube"])
    try run(engine, ["ingest", root2.path] + sources)
    for media in try Project.read(root2).edit.media {
      try Project.read(root2).change(root2, action: ["do": "place", "media": media.id])
    }
    editor.open(root2)
    editor.layoutSubtreeIfNeeded()
    // Final Cut's keys: skim, blade, trim to the playhead, gap, nudge, copy and paste, connect.
    func type(_ key: String, _ flags: NSEvent.ModifierFlags = [], code: UInt16 = 0) {
      _ = editor.key(
        NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber,
          context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code)!)
    }
    func saved_() -> Edit { try! Project.read(root2).edit }
    func main_() -> [[Int]] { saved_().main!.clips.map { [$0.start, $0.len] } }
    func settle(_ what: String, _ ready: () -> Bool) throws { try wait(what) { !editor.saving && ready() } }
    line.selected = -1
    line.seek(0)
    try wait("the start") { viewer.cursorFrame == 0 }
    let first0 = saved_().main!.clips[0]
    line.mouseMoved(with: mouse(.mouseMoved, at(30, "Main")))
    precondition(line.skim != nil && viewer.cursorFrame == 0, "Skimming moved the playhead")
    let skimmed = line.skim!
    precondition(abs(skimmed - 30) <= 1, "Skim at \(skimmed)")
    let count0 = main_().count
    type("b", .command)
    try settle("the blade at the skimmer") { main_().count == count0 + 1 }
    precondition(main_()[0][1] == skimmed, "Cut at \(main_()[0]) not \(skimmed)")
    line.mouseExited(with: mouse(.mouseMoved, .zero))
    precondition(line.skim == nil)
    type("z", .command)
    try settle("undo") { main_().count == count0 }

    type("b")
    precondition(line.tool == .blade)
    line.mouseDown(with: mouse(.leftMouseDown, at(30, "Main")))
    line.mouseUp(with: mouse(.leftMouseUp, at(30, "Main")))
    try settle("the blade tool") { main_().count == count0 + 1 }
    type("a")
    precondition(line.tool == .select)

    line.seek(15)
    try wait("frame 15") { viewer.cursorFrame == 15 }
    let cutLength = saved_().main!.clips[0].len
    type("[", .option, code: 33)
    try settle("trim start") { main_()[0][1] == cutLength - 15 }
    precondition(main_()[0][0] == 0, "Trim left a gap: \(main_())")

    let second = saved_().main!.clips[1]
    line.selected = second.id
    type("c", .command)
    type("\u{7f}", .shift, code: 51)
    try settle("the gap") { !saved_().main!.clips.contains { $0.id == second.id } }
    precondition(saved_().main!.clips.count == count0, "Replace with gap moved clips: \(main_())")
    type("m")
    try settle("the marker") { saved_().markers == [15] }
    let beforePaste = saved_().main!.clips.count
    type("v", .command)
    try settle("the paste") { saved_().main!.clips.count > beforePaste }
    precondition(saved_().main!.clips.contains { $0.start == 15 && $0.len == second.len }, "Paste gave \(main_())")

    let pasted = saved_().main!.clips.last!
    line.selected = pasted.id
    type(".")
    try settle("the nudge") { saved_().main!.clips.contains { $0.id == pasted.id && $0.start == pasted.start + 1 } }

    editor.showTab(.footage)
    editor.browser.choose(first0.media!, nil)
    editor.mark("x")
    let layered = { saved_().tracks.filter { $0.kind == "video" }.dropFirst().flatMap(\.clips).count }
    let layers0 = layered()
    let mainBeforeConnect = main_()
    line.seek(0)
    try wait("frame 0") { viewer.cursorFrame == 0 }
    type("q")
    try settle("connect") { layered() == layers0 + 1 }
    precondition(main_() == mainBeforeConnect, "Connect changed Main")

    // A range on the timeline is replaced with a gap, or removed and closed up.
    type("r")
    precondition(line.tool == .range)
    line.mouseDown(with: mouse(.leftMouseDown, at(150, "Main")))
    line.mouseDragged(with: mouse(.leftMouseDragged, at(180, "Main")))
    line.mouseUp(with: mouse(.leftMouseUp, at(180, "Main")))
    let marked = line.range!
    precondition(marked.count > 20, "The range is \(marked)")
    let total2 = saved_().length
    type("\u{7f}", code: 51)
    try settle("the range delete") { saved_().length == total2 - marked.count }
    type("a")

    // Command-click selects two clips, and they are deleted together.
    func click(_ p: CGPoint, _ flags: NSEvent.ModifierFlags = []) {
      for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = NSEvent.mouseEvent(
          with: kind, location: line.convert(p, to: nil), modifierFlags: flags, timestamp: 0,
          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        if kind == .leftMouseDown { line.mouseDown(with: event) } else { line.mouseUp(with: event) }
      }
    }
    func midway(_ c: Clip) -> Int { c.start + c.len / 2 }
    let pair = Array(saved_().main!.clips.prefix(2))
    click(at(midway(pair[0]), "Main"))
    click(at(midway(pair[1]), "Main"), .command)
    precondition(line.chosen == Set(pair.map(\.id)), "Chosen \(line.chosen)")
    let had2 = saved_().main!.clips.count
    type("\u{7f}", code: 51)
    try settle("deleting both") { saved_().main!.clips.count == had2 - 2 }

    // The Trim tool rolls an edit and slips a clip without changing the length of the video.
    try Project.read(root2).change(root2, action: ["do": "put", "how": "append", "media": first0.media!, "at": 0, "from": 1, "to": 3])
    try Project.read(root2).change(root2, action: ["do": "put", "how": "append", "media": first0.media!, "at": 0, "from": 1, "to": 3])
    editor.open(root2)
    editor.layoutSubtreeIfNeeded()
    type("t")
    let tail = Array(saved_().main!.clips.suffix(2))
    let length3 = saved_().length
    var seam = at(tail[1].start, "Main")
    seam.x += 2
    drag(seam, CGPoint(x: seam.x + line.px(10) - line.px(0), y: seam.y))
    try settle("the roll") { saved_().main!.clips.last!.start > tail[1].start }
    precondition(saved_().length == length3, "A roll changed the length")
    let slipped = saved_().main!.clips.last!
    drag(at(midway(slipped), "Main"), CGPoint(x: at(midway(slipped), "Main").x + line.px(6) - line.px(0), y: at(0, "Main").y))
    try settle("the slip") { saved_().main!.clips.last!.src_in < slipped.src_in }
    precondition(saved_().main!.clips.last!.start == slipped.start && saved_().length == length3, "A slip moved the clip")
    type("a")

    // The inspector sits beside the viewers and saves each change.
    let shown = saved_().main!.clips[0]
    line.selected = shown.id
    type("4", .command)
    precondition(editor.inspecting && editor.side?.clip.id == shown.id, "No inspector")
    editor.side!.framing.selectItem(at: 1)
    editor.side!.framing.sendAction(editor.side!.framing.action, to: editor.side!.framing.target)
    try settle("the framing") { saved_().main!.clips[0].fit == "contain" }
    editor.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 1))
    let image = editor.bitmapImageRepForCachingDisplay(in: editor.bounds)!
    editor.cacheDisplay(in: editor.bounds, to: image)
    try image.representation(using: .png, properties: [:])!.write(
      to: URL(fileURLWithPath: CommandLine.arguments[1].replacingOccurrences(of: ".png", with: "-inspector.png")))
    type("4", .command)

    // Clips show their footage and sound. The volume line and fade handles drag on the clip.
    let tone = root2.appendingPathComponent("tone.mp4")
    try run(
      URL(fileURLWithPath: "/usr/bin/env"),
      [
        "ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc2=s=640x360:r=30:d=3", "-f", "lavfi", "-i",
        "aevalsrc=0.6*sin(2*PI*220*t)*gt(mod(t\\,0.5)\\,0.2):d=3:s=48000", "-pix_fmt", "yuv420p", "-shortest", tone.path,
      ])
    try run(engine, ["ingest", root2.path, tone.path])
    let toneMedia = saved_().media.first { $0.name == "tone.mp4" }!
    try Project.read(root2).change(root2, action: ["do": "put", "how": "append", "media": toneMedia.id, "at": 0, "from": 0, "to": 3])
    editor.open(root2)
    editor.layoutSubtreeIfNeeded()
    let toned = saved_().main!.clips.last!
    try wait("the sound's shape") { line.art.shape(toneMedia)?.isEmpty == false }
    precondition(line.art.shape(toneMedia)!.max()! > 0.4, "The waveform is silent")
    try wait("the filmstrip") { line.art.picture(toneMedia, at: 0) != nil }
    func now() -> Clip { saved_().main!.clips.last! }
    var grip = line.handle(toned.id, .volume)!
    drag(grip, CGPoint(x: grip.x, y: grip.y + 10))
    try settle("the volume line") { now().volume == 60 }
    editor.layoutSubtreeIfNeeded()
    grip = line.handle(toned.id, .fadeIn)!
    drag(grip, CGPoint(x: grip.x + line.px(15) - line.px(0), y: grip.y))
    try settle("the fade") { now().fade_in > 5 }
    precondition(now().start == toned.start && now().len == toned.len, "A fade drag moved the clip")

    // X marks the clip as the range, and / plays it and stops at its end.
    line.selected = toned.id
    line.seek(toned.start + 10)
    try wait("the clip") { viewer.cursorFrame == toned.start + 10 }
    type("x")
    precondition(line.range == toned.start..<toned.end, "X marked \(String(describing: line.range))")
    type("/")
    try wait("the selection to play through") { !viewer.playing && viewer.cursorFrame >= toned.end - 3 }
    editor.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 2))
    try picture(editor, "clips")

    // A gap, an extended edit, the volume keys and a copy dragged with Option.
    line.range = nil
    line.selected = toned.id
    let loud = now().volume
    type("=", .control)
    try settle("louder") { now().volume > loud }
    line.seek(toned.start)
    try wait("the start of the clip") { viewer.cursorFrame == toned.start }
    let long = saved_().length
    type("w", .option)
    try settle("the gap") { saved_().length == long + 90 }
    precondition(now().start == toned.start + 90, "The gap did not push the clip: \(now().start)")
    // The gap follows the clip before it, which can now reach into it.
    let ahead = saved_().main!.clips.dropLast().last!
    line.selected = ahead.id
    line.seek(ahead.end - 10)
    try wait("inside the clip") { viewer.cursorFrame == ahead.end - 10 }
    type("x", .shift)
    try settle("the edit moving to the playhead") { saved_().main!.clips.dropLast().last!.end == ahead.end - 10 }
    editor.layoutSubtreeIfNeeded()
    let mainCount = saved_().main!.clips.count
    let from = at(now().start + now().len / 2, "Main")
    func option(_ type: NSEvent.EventType, _ p: CGPoint) -> NSEvent {
      NSEvent.mouseEvent(
        with: type, location: line.convert(p, to: nil), modifierFlags: .option, timestamp: 0,
        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }
    let aside = CGPoint(x: from.x - (line.px(60) - line.px(0)), y: from.y)
    line.mouseDown(with: option(.leftMouseDown, from))
    line.mouseDragged(with: option(.leftMouseDragged, CGPoint(x: aside.x, y: at(0, "B-roll").y)))
    line.mouseUp(with: option(.leftMouseUp, CGPoint(x: aside.x, y: at(0, "B-roll").y)))
    let layersBefore = saved_().tracks.first { $0.name == "B-roll" }!.clips.count
    try settle("the duplicate") { saved_().tracks.first { $0.name == "B-roll" }!.clips.count == layersBefore + 1 }
    precondition(saved_().main!.clips.count == mainCount, "The original moved")

    // Detach the sound, paste one clip's effects onto another, go to a mark and add a title.
    editor.layoutSubtreeIfNeeded()
    let voiced = saved_().main!.clips.last!
    line.selected = voiced.id
    func sounds() -> Int { saved_().tracks.filter { $0.kind == "audio" }.flatMap(\.clips).count }
    let quiet = sounds()
    type("s", [.control, .shift])
    try settle("detaching the sound") { sounds() == quiet + 1 }
    let model = saved_().main!.clips[0], other = saved_().main!.clips[1]
    try Project.read(root2).change(root2, action: ["do": "set", "clip": model.id, "style": ["brightness": 130]])
    editor.open(root2)
    editor.layoutSubtreeIfNeeded()
    line.selected = model.id
    type("c", .command)
    line.selected = other.id
    type("v", [.command, .option])
    try settle("pasting effects") { saved_().main!.clips[1].brightness == 130 }
    // A click on the timeline makes it the side the keys act on.
    line.seek(0)
    try wait("frame 0") { viewer.cursorFrame == 0 }
    line.range = 30..<60
    type("i", .shift)
    try wait("the marked start") { viewer.cursorFrame == 30 }
    let texts = saved_().tracks.filter { $0.kind == "text" }.flatMap(\.clips).count
    type("t", .control)
    try settle("the title") { saved_().tracks.filter { $0.kind == "text" }.flatMap(\.clips).count == texts + 1 }

    // Right-click selects the clip and offers the edits. Markers, loop and deselect have keys.
    editor.layoutSubtreeIfNeeded()
    line.selected = -1
    let opening = saved_().main!.clips[0]
    let right = line.menu(for: mouse(.rightMouseDown, at(opening.start + opening.len / 2, "Main")))
    precondition(
      line.selected == opening.id,
      "Right-click selected \(line.selected), not \(opening.id): \(saved_().main!.clips.map { [$0.id, $0.start, $0.len] })")
    precondition(right?.items.contains { $0.title == "Detach Audio" } == true, "No clip menu")
    type("a", [.command, .shift])
    precondition(line.selected == -1, "Deselect All kept a clip")
    line.seek(60)
    try wait("frame 60") { viewer.cursorFrame == 60 }
    type("m")
    try settle("a marker") { saved_().markers?.contains(60) == true }
    line.seek(20)
    try wait("frame 20") { viewer.cursorFrame == 20 }
    type("'", .control)
    try wait("the marker") { viewer.cursorFrame == 60 }
    type("l", .command)
    line.range = 30..<45
    type("/")
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 2))
    precondition(viewer.playing && viewer.cursorFrame >= 28 && viewer.cursorFrame <= 46, "Loop: \(viewer.playing) at \(viewer.cursorFrame)")
    type("k")
    type("l", .command)

    // Typed times read from the right, K held steps by a frame, and full screen opens and closes.
    precondition(timecode("1000")! == (0, 300) && timecode("+15")! == (1, 15) && timecode("-1.")! == (-1, 30))
    precondition(timecode("1:00:00")! == (0, 1800) && timecode("abc") == nil)
    editor.goTo("100")
    try wait("the typed time") { viewer.cursorFrame == 30 }
    type("k")
    type("l")
    try wait("one frame on") { viewer.cursorFrame == 31 && !viewer.playing }
    let first1 = saved_().main!.clips[0]
    line.selected = first1.id
    editor.setDuration("-10")
    try settle("the new length") { saved_().main!.clips[0].len == first1.len - 10 }
    type("f", [.command, .shift])
    precondition(editor.fullScreen != nil, "No full screen")
    type("f", [.command, .shift])
    precondition(editor.fullScreen == nil, "Full screen stayed")
    let index = editor.timelineIndex
    let closedWidth = line.frame.width
    type("2", [.command, .shift])
    precondition(!index.isHidden && line.frame.width < closedWidth, "The index did not open beside the timeline")
    precondition(index.rows.count == saved_().index.count, "The index misses lines")
    let secondClip = saved_().main!.clips.last!
    index.filter.selectedSegment = IndexFilter.clips.rawValue
    index.search.stringValue = "main \(stamp(secondClip.start))"
    index.filtered()
    precondition(index.rows.map(\.clip) == [Optional(secondClip.id)], "Track and timecode did not narrow the index")
    index.table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
    index.picked()
    try wait("the index clip") { viewer.cursorFrame == secondClip.start && line.selected == secondClip.id }
    index.search.stringValue = "no such clip"
    index.filtered()
    precondition(index.rows.isEmpty && index.table.selectedRow == -1, "An empty search kept a result selected")
    index.search.stringValue = ""
    index.filter.selectedSegment = IndexFilter.markers.rawValue
    index.filtered()
    // An edit from outside the window uses the same MCP server as an agent.
    let existingMarkers = Set(saved_().markers ?? [])
    let newMarker = (1..<saved_().length).first { !existingMarkers.contains($0) }!
    try Project.read(root2).change(root2, action: ["do": "marker", "at": Double(newMarker) / 30])
    try wait("an MCP marker in the index") { index.rows.contains { $0.frame == newMarker } }
    precondition(index.rows.allSatisfy { $0.clip == nil }, "The marker filter showed clips")
    let markerRow = index.rows.firstIndex { $0.frame == newMarker }!
    index.table.selectRowIndexes(IndexSet(integer: markerRow), byExtendingSelection: false)
    index.picked()
    try wait("the index marker") { viewer.cursorFrame == newMarker && line.selected == -1 }
    try picture(editor, "index")
    type("2", [.command, .shift])
    editor.layoutSubtreeIfNeeded()
    precondition(index.isHidden && line.frame.width == closedWidth, "The index did not give the timeline back its width")
    // V turns a clip off and on.
    let switched = saved_().main!.clips[0].id
    line.selected = switched
    type("v")
    try settle("turning off") { saved_().main!.clips[0].off == true }
    line.selected = switched
    type("v")
    try settle("turning on") { saved_().main!.clips[0].off != true }
    // Two clips made one are selected, and broken apart, together.
    editor.layoutSubtreeIfNeeded()
    let joined = Set(saved_().main!.clips.prefix(2).map(\.id))
    line.range = nil
    line.select(joined)
    type("g", .option)
    try settle("the compound clip") { saved_().main!.clips.prefix(2).allSatisfy { ($0.group ?? 0) > 0 } }
    editor.layoutSubtreeIfNeeded()
    line.selected = saved_().main!.clips[0].id
    precondition(line.chosen == joined, "A compound clip selected \(line.chosen), not \(joined)")
    try picture(editor, "compound")
    type("g", [.command, .shift])
    try settle("breaking it apart") { saved_().main!.clips.allSatisfy { ($0.group ?? 0) == 0 } }
    print("Final Cut keys passed")

    print("Timeline drag, trim and versions passed")
  }
}
