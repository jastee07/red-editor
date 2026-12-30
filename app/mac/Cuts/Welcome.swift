// What the window shows before a video is open: start a new one or go back to an old one.
import AppKit

/// Videos that can be opened: the recent ones, then others in ~/Red, where new ones are made.
func knownProjects() -> [URL] {
  let files = FileManager.default
  let there = { (path: String) in files.fileExists(atPath: path + "/.red/project.json") }
  var paths = (Keymap.settings()["recent"] as? [String] ?? []).filter(there)
  let folder = files.homeDirectoryForCurrentUser.appendingPathComponent("Red")
  let others = (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
  for path in others.map(\.path).sorted() where there(path) && !paths.contains(path) { paths.append(path) }
  return paths.map { URL(fileURLWithPath: $0, isDirectory: true) }
}

/// Puts `root` at the head of the recent videos both windows list.
func rememberProject(_ root: URL) {
  var recent = Keymap.settings()["recent"] as? [String] ?? []
  recent.removeAll { $0 == root.path }
  recent.insert(root.path, at: 0)
  try? Keymap.save("recent", Array(recent.prefix(20)))
}

final class Welcome: Surface {
  var create: (String) -> Void = { _ in }
  var browse: () -> Void = {}
  var open: (URL) -> Void = { _ in }
  private let heading = NSTextField(labelWithString: "Make a video")
  private let hint = NSTextField(labelWithString: "Start a new one, then add your footage.")
  private let shape = NSSegmentedControl(
    labels: ["Wide  16:9", "Tall  9:16", "Square  1:1"], trackingMode: .selectOne, target: nil, action: nil)
  private let recentTitle = NSTextField(labelWithString: "Recent videos")
  private lazy var newButton = Button("New video…") { [weak self] in
    guard let self else { return }
    self.create(["youtube", "vertical", "square"][max(0, self.shape.selectedSegment)])
  }
  private lazy var openButton = Button("Open a folder…") { [weak self] in self?.browse() }
  private var recent = [Button]()

  override init(frame rect: NSRect) {
    super.init(frame: rect)
    heading.font = .systemFont(ofSize: 26, weight: .bold)
    heading.textColor = .white
    for field in [hint, recentTitle] {
      field.font = .systemFont(ofSize: 13)
      field.textColor = detail
    }
    for field in [heading, hint, recentTitle] { field.alignment = .center }
    shape.selectedSegment = 0
    newButton.bezelColor = accent
    for view in [heading, hint, shape, newButton, openButton, recentTitle] as [NSView] { addSubview(view) }
  }
  required init?(coder: NSCoder) { fatalError() }
  func refresh() {
    recent.forEach { $0.removeFromSuperview() }
    recent = knownProjects().prefix(5).map { url in
      Button(url.lastPathComponent) { [weak self] in self?.open(url) }
    }
    recent.forEach { addSubview($0) }
    recentTitle.isHidden = recent.isEmpty
    needsLayout = true
  }
  override func layout() {
    super.layout()
    let middle = bounds.width / 2
    var y = max(30, bounds.height / 2 - 220)
    place(heading, middle - 220, y, 440, 34)
    y += 40
    place(hint, middle - 220, y, 440, 20)
    y += 42
    place(shape, middle - 160, y, 320, 26)
    y += 40
    place(newButton, middle - 160, y, 156, 34)
    place(openButton, middle + 4, y, 156, 34)
    y += 66
    place(recentTitle, middle - 220, y, 440, 20)
    y += 28
    for button in recent {
      place(button, middle - 160, y, 320, 30)
      y += 34
    }
  }
  override func draw(_ dirtyRect: NSRect) { box(bounds, ink) }
}
