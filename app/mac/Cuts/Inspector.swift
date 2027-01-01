// The Adjust panel: what can be changed on the selected clip, shown only when asked for.
import AppKit

final class Inspector: NSViewController {
  static let looks = ["title", "hook", "label", "caption"]
  static let places = [("Top", 20), ("Middle", 50), ("Bottom", 80)]
  let clip: Clip
  let words: Bool, heard: Bool, pictured: Bool, timed: Bool, follows: Bool, separable: Bool
  var apply: ([Object]) -> Void = { _ in }
  /// Beside the viewer, each change is saved as it is made.
  var live = false
  static let speeds = [50, 75, 100, 125, 150, 200, 400]
  static let fits = [("Fill the frame", "cover"), ("Whole picture, black bars", "contain"), ("Whole picture, blurred edges", "blur")]
  let speed = NSPopUpButton(), framing = NSPopUpButton()
  let dissolve = NSSlider(value: 0, minValue: 0, maxValue: 2, target: nil, action: nil)
  let text = NSTextField()
  /// One box for each thing a motion graphic lets you change.
  private(set) var fields = [(name: String, box: NSTextField)]()
  let look = NSPopUpButton(), position = NSPopUpButton()
  let size = NSSlider(value: 100, minValue: 50, maxValue: 200, target: nil, action: nil)
  let volume = NSSlider(value: 100, minValue: 0, maxValue: 200, target: nil, action: nil)
  let fadeIn = NSSlider(value: 0, minValue: 0, maxValue: 3, target: nil, action: nil)
  let fadeOut = NSSlider(value: 0, minValue: 0, maxValue: 3, target: nil, action: nil)
  private var readouts = [(NSSlider, NSTextField, (Double) -> String)]()

  init(_ clip: Clip, words: Bool, heard: Bool, pictured: Bool, timed: Bool, follows: Bool, separable: Bool) {
    self.clip = clip
    self.words = words
    self.heard = heard
    self.pictured = pictured
    self.timed = timed
    self.follows = follows
    self.separable = separable
    super.init(nibName: nil, bundle: nil)
  }
  required init?(coder: NSCoder) { fatalError() }

  override func loadView() {
    let box = Surface()
    var y: CGFloat = 12
    func row(_ name: String, _ control: NSView, _ height: CGFloat = 24, _ readout: NSTextField? = nil) {
      let title = textField(name, 12)
      place(title, 14, y + 3, 70, 18)
      place(control, 88, y, readout == nil ? 218 : 164, height)
      box.addSubview(title)
      box.addSubview(control)
      if let readout {
        place(readout, 258, y + 3, 52, 18)
        box.addSubview(readout)
      }
      y += height + 8
    }
    func slider(_ name: String, _ s: NSSlider, _ value: Double, _ format: @escaping (Double) -> String) {
      s.doubleValue = value
      s.target = self
      s.action = #selector(moved)
      let readout = textField(format(s.doubleValue), 11, .white)
      readouts.append((s, readout, format))
      row(name, s, 22, readout)
    }
    let percent: (Double) -> String = { "\(Int($0.rounded()))%" }
    let seconds: (Double) -> String = { String(format: "%.1f s", $0) }
    if words {
      text.stringValue = clip.text ?? ""
      text.usesSingleLineMode = false
      text.cell?.wraps = true
      text.cell?.isScrollable = false
      text.target = self
      text.action = #selector(done)
      row("Words", text, 54)
      for menu in [look, position] {
        menu.target = self
        menu.action = #selector(picked)
      }
      look.addItems(withTitles: ["Title", "Hook", "Name label", "Caption"])
      look.selectItem(at: Self.looks.firstIndex(of: clip.look ?? "title") ?? 0)
      row("Style", look)
      position.addItems(withTitles: Self.places.map(\.0))
      if let i = Self.places.firstIndex(where: { $0.1 == clip.y ?? 50 }) {
        position.selectItem(at: i)
      } else {
        position.addItem(withTitle: "As placed")
        position.selectItem(at: Self.places.count)
      }
      row("Position", position)
      slider("Size", size, Double(clip.scale), percent)
    }
    for field in clip.graphic?.fields ?? [] {
      guard let name = field.name else { continue }
      let entry = NSTextField(string: field.value ?? "")
      entry.target = self
      entry.action = #selector(done)
      fields.append((name, entry))
      row(name.prefix(1).uppercased() + name.dropFirst(), entry)
    }
    for menu in [framing, speed] {
      menu.target = self
      menu.action = #selector(picked)
    }
    if pictured {
      framing.addItems(withTitles: Self.fits.map(\.0))
      framing.selectItem(at: Self.fits.firstIndex { $0.1 == (clip.fit ?? "cover") } ?? 0)
      row("Framing", framing)
    }
    if timed {
      speed.addItems(withTitles: Self.speeds.map { "\(Double($0) / 100)×" })
      if let i = Self.speeds.firstIndex(of: clip.speed) {
        speed.selectItem(at: i)
      } else {
        speed.addItem(withTitle: "\(Double(clip.speed) / 100)×")
        speed.selectItem(at: Self.speeds.count)
      }
      row("Speed", speed)
    }
    if follows { slider("Dissolve in", dissolve, Double(clip.dissolve ?? 0) / 30, seconds) }
    if heard { slider("Volume", volume, Double(clip.volume), percent) }
    slider("Fade in", fadeIn, Double(clip.fade_in) / 30, seconds)
    slider("Fade out", fadeOut, Double(clip.fade_out) / 30, seconds)
    if separable {
      let apart = Button("Separate the sound") { [weak self] in
        guard let self else { return }
        self.apply([["do": "detach_sound", "clip": self.clip.id]])
      }
      place(apart, 10, y, 160, 30)
      box.addSubview(apart)
    }
    if !live {
      let ok = Button("Apply") { [weak self] in self?.done() }
      ok.bezelColor = accent
      ok.keyEquivalent = "\r"
      place(ok, 222, y, 88, 30)
      box.addSubview(ok)
    }
    // Beside the viewer there is no Apply, so leaving a box saves it too.
    if live { for entry in [text] + fields.map(\.box) { entry.cell?.sendsActionOnEndEditing = true } }
    box.frame = NSRect(x: 0, y: 0, width: 324, height: y + 40)
    view = box
    preferredContentSize = box.frame.size
  }
  @objc private func moved() {
    for (s, readout, format) in readouts { readout.stringValue = format(s.doubleValue) }
    // Saved when the slider is let go.
    if live && NSApp.currentEvent?.type != .leftMouseDragged && NSApp.currentEvent?.type != .leftMouseDown { done() }
  }
  @objc private func picked() { if live { done() } }
  /// Only what was changed. Empty when nothing was.
  var changes: [Object] {
    var action: Object = ["do": "set", "clip": clip.id]
    var style = Object()
    if words {
      let now = text.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
      if !now.isEmpty && now != clip.text { action["text"] = now }
      let chosen = Self.looks[max(0, look.indexOfSelectedItem)]
      if chosen != (clip.look ?? "title") { action["look"] = chosen }
      let i = position.indexOfSelectedItem
      if Self.places.indices.contains(i) && Self.places[i].1 != (clip.y ?? 50) { style["y"] = Self.places[i].1 }
      if Int(size.doubleValue.rounded()) != clip.scale { style["scale"] = Int(size.doubleValue.rounded()) }
    }
    if heard && Int(volume.doubleValue.rounded()) != min(200, clip.volume) {
      style["volume"] = Int(volume.doubleValue.rounded())
    }
    if pictured && Self.fits.indices.contains(framing.indexOfSelectedItem) {
      let fit = Self.fits[framing.indexOfSelectedItem].1
      if fit != (clip.fit ?? "cover") { style["fit"] = fit }
    }
    var sliders = [("fade_in", fadeIn, clip.fade_in), ("fade_out", fadeOut, clip.fade_out)]
    if follows { sliders.append(("dissolve", dissolve, clip.dissolve ?? 0)) }
    for (name, s, was) in sliders {
      let tenths = (s.doubleValue * 10).rounded() / 10
      if abs(tenths - Double(was) / 30) > 0.05 { style[name] = tenths }
    }
    let was = Dictionary(
      (clip.graphic?.fields ?? []).compactMap { f in f.name.map { ($0, f.value ?? "") } }, uniquingKeysWith: { a, _ in a })
    let changed = fields.filter { $0.box.stringValue != was[$0.name] }.map { ["name": $0.name, "value": $0.box.stringValue] }
    if !changed.isEmpty { action["fields"] = changed }
    if !style.isEmpty { action["style"] = style }
    var all = action.count > 2 ? [action] : []
    if timed && Self.speeds.indices.contains(speed.indexOfSelectedItem) {
      let percent = Self.speeds[speed.indexOfSelectedItem]
      if percent != clip.speed { all.append(["do": "retime", "clip": clip.id, "percent": percent]) }
    }
    return all
  }
  @objc func done() {
    let all = changes
    if !all.isEmpty { apply(all) }
  }
}
