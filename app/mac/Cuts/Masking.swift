// The mask and layer commands of the timeline viewer.
import AppKit

private final class Choice: NSMenuItem {
  private var run: () -> Void = {}
  convenience init(_ title: String, on: Bool = false, _ run: @escaping () -> Void) {
    self.init(title: title, action: #selector(pick), keyEquivalent: "")
    self.run = run
    target = self
    state = on ? .on : .off
  }
  @objc private func pick() { run() }
}

extension Editor {
  /// The selected picture clip and its track.
  var maskTarget: (track: Track, clip: Clip)? {
    guard let track = timeline.edit?.track(of: timeline.selected), track.kind == "video",
      let clip = track.clips.first(where: { $0.id == timeline.selected })
    else { return nil }
    return (track, clip)
  }

  func maskMenu(from button: NSView) {
    guard let (track, clip) = maskTarget else {
      say("Select a picture clip on the timeline first.")
      return
    }
    let menu = NSMenu()
    menu.autoenablesItems = false
    let add = { (item: NSMenuItem) in menu.addItem(item) }
    add(Choice("Rectangle mask") { [weak self] in self?.setMask("rectangle") })
    add(Choice("Ellipse mask") { [weak self] in self?.setMask("ellipse") })
    add(Choice("Draw a mask…") { [weak self] in self?.drawMask() })
    add(Choice("Wipe in") { [weak self] in self?.wipeIn() })
    if let mask = clip.mask {
      add(.separator())
      add(Choice("Show only the inside", on: mask.effect != "blur") { [weak self] in self?.editMask { $0["effect"] = "show" } })
      add(Choice("Blur the inside", on: mask.effect == "blur") { [weak self] in self?.editMask { $0["effect"] = "blur" } })
      add(Choice("Use the outside instead", on: mask.invert == true) { [weak self] in
        self?.editMask { $0["invert"] = mask.invert != true }
      })
      for (name, soft) in [("Hard edge", 0), ("Soft edge", 10), ("Very soft edge", 30)] {
        add(Choice(name, on: (mask.feather ?? 0) == soft) { [weak self] in self?.editMask { $0["feather"] = soft } })
      }
      add(.separator())
      add(Choice("Add a mask key here") { [weak self] in self?.addKey() })
      add(Choice("Remove the mask key here") { [weak self] in self?.removeKey() })
      add(Choice("Adjust the picture instead of the mask", on: !handles.editsMask) { [weak self] in
        guard let self else { return }
        self.handles.editsMask.toggle()
      })
      add(Choice("Remove mask") { [weak self] in self?.commit(["do": "mask", "clip": clip.id], keep: clip.id) })
    }
    add(.separator())
    add(Choice("Copy to a layer above the titles") { [weak self] in self?.copyAbove() })
    if track.id != timeline.edit?.main?.id {
      add(Choice("Move layer up") { [weak self] in
        self?.commit(["do": "move_track", "track": track.id, "by": 1], keep: clip.id)
      })
      add(Choice("Move layer down") { [weak self] in
        self?.commit(["do": "move_track", "track": track.id, "by": -1], keep: clip.id)
      })
    }
    menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
  }

  /// A new mask in the middle of the picture.
  func setMask(_ shape: String) {
    guard let (_, clip) = maskTarget else { return }
    let points = [Spot(x: 25, y: 25), Spot(x: 75, y: 75)]
    handles.editsMask = true
    commit(Handles.action(clip, shape: shape, keys: [(0, points)]), keep: clip.id)
  }
  func drawMask() {
    guard maskTarget != nil else { return }
    handles.editsMask = true
    handles.drawing = []
    say("Click around the shape. Click the first point or press Return to finish, Escape to cancel.")
  }
  /// The picture opens from the left over half a second.
  func wipeIn() {
    guard let (_, clip) = maskTarget else { return }
    let shut = [Spot(x: 0, y: 0), Spot(x: 0, y: 100)], open = [Spot(x: 0, y: 0), Spot(x: 100, y: 100)]
    commit(Handles.action(clip, shape: "rectangle", keys: [(0, shut), (min(15, clip.len - 1), open)]), keep: clip.id)
  }
  private func editMask(_ change: (inout Object) -> Void) {
    guard let (_, clip) = maskTarget, let mask = clip.mask else { return }
    var action = Handles.action(clip, shape: mask.shape, keys: mask.keys.map { ($0.frame, $0.points.map { Spot(x: $0.x, y: $0.y) }) })
    var fields = action["mask"] as? Object ?? [:]
    change(&fields)
    action["mask"] = fields
    commit(action, keep: clip.id)
  }
  func addKey() {
    guard let (_, clip) = maskTarget, let mask = clip.mask else { return }
    let frame = program.cursorFrame - clip.start
    if frame < 0 || frame >= clip.len || mask.keys.contains(where: { $0.frame == frame }) {
      say("Move the playhead to another moment of the clip first.")
      return
    }
    var keys = mask.keys.map { ($0.frame, $0.points.map { Spot(x: $0.x, y: $0.y) }) }
    keys.append((frame, mask.points(at: frame)))
    commit(Handles.action(clip, shape: mask.shape, keys: keys.sorted { $0.0 < $1.0 }), keep: clip.id)
  }
  func removeKey() {
    guard let (_, clip) = maskTarget, let mask = clip.mask else { return }
    let frame = program.cursorFrame - clip.start
    let keys = mask.keys.filter { $0.frame != frame }.map { ($0.frame, $0.points.map { Spot(x: $0.x, y: $0.y) }) }
    if keys.count == mask.keys.count || keys.isEmpty {
      say(keys.isEmpty ? "A mask needs one key." : "There is no mask key at this moment.")
      return
    }
    commit(Handles.action(clip, shape: mask.shape, keys: keys), keep: clip.id)
  }
  /// The same footage, silent, on a layer over everything: mask it to a person and titles go behind.
  func copyAbove() {
    guard let edit = timeline.edit, let (_, clip) = maskTarget else { return }
    guard let media = clip.media, clip.speed == 100 else {
      say("Only a clip at normal speed can be copied.")
      return
    }
    var add = edit.newTrack("video")
    add["name"] = "Cut-out \(edit.tracks.filter { $0.name.hasPrefix("Cut-out") }.count + 1)"
    // The engine numbers the new track with the project's next id.
    let track = edit.next_id
    let style: Object = [
      "volume": 0, "fit": clip.fit ?? "cover", "x": clip.x ?? 50, "y": clip.y ?? 50, "scale": clip.scale,
      "focus_x": clip.focus_x ?? 50, "focus_y": clip.focus_y ?? 50,
    ]
    commit([
      add,
      [
        "do": "place", "media": media, "track": track, "start": Double(clip.start) / 30,
        "from": Double(clip.src_in) / 30, "to": Double(clip.src_in + clip.len) / 30, "style": style,
      ],
      ["do": "move_track", "track": track, "by": 99],
    ])
  }
}
