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
    for path in sources {
      try run(
        URL(fileURLWithPath: "/usr/bin/env"),
        ["ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc2=s=640x360:r=30:d=4", "-pix_fmt", "yuv420p", path])
    }
    try run(engine, ["ingest", root.path] + sources)
    for media in try Project.read(root).edit.media {
      try Project.read(root).change(root, action: ["do": "place", "media": media.id])
    }
    try Project.read(root).change(root, action: ["do": "text", "text": "Opening title", "start": 1.0, "duration": 2.0])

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

    func buttons(_ view: NSView) -> [Button] { view.subviews.compactMap { $0 as? Button } }
    buttons(editor).first { $0.title == "+ Layer" }!.performAction()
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

    RunLoop.current.run(until: Date(timeIntervalSinceNow: 2))
    editor.layoutSubtreeIfNeeded()
    let picture = editor.bitmapImageRepForCachingDisplay(in: editor.bounds)!
    editor.cacheDisplay(in: editor.bounds, to: picture)
    try picture.representation(using: .png, properties: [:])!.write(
      to: URL(fileURLWithPath: CommandLine.arguments[1]))
    // J, K and L on the timeline viewer, through the same handler as the keyboard.
    func press(_ key: String) {
      _ = editor.key(
        NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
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

    print("Timeline drag and trim passed")
  }
}
