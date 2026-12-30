// The footer's one line on what to do next. It is worked out from the video and locks nothing.
import AppKit

struct NextStep {
  enum Action { case addFootage, addToVideo, playThrough, export }
  let number: Int, name: String, text: String, button: String, action: Action
}

extension Edit {
  var nextStep: NextStep {
    if !media.contains(where: { $0.kind == "video" || $0.kind == "audio" }) {
      return NextStep(
        number: 1, name: "Add footage", text: "Bring in the videos you want to use.", button: "Add footage…",
        action: .addFootage)
    }
    if (main?.clips ?? []).isEmpty {
      return NextStep(
        number: 2, name: "Build", text: "Pick a clip on the left, mark the part you want, then add it.",
        button: "Add to video", action: .addToVideo)
    }
    if tracks.filter({ $0.id != main?.id }).allSatisfy({ $0.clips.isEmpty }) {
      return NextStep(
        number: 3, name: "Tighten",
        text: "Drag clip ends to cut the slow parts. Then drag B-roll or music onto the timeline.",
        button: "Watch from the start", action: .playThrough)
    }
    return NextStep(
      number: 4, name: "Finish", text: "Watch it once all the way through, then export.", button: "Export…",
      action: .export)
  }
}

final class StepBar: Surface {
  var run: (NextStep.Action) -> Void = { _ in }
  var hide: () -> Void = {}
  private var step: NextStep?
  private let count = NSTextField(labelWithString: "")
  private let text = NSTextField(labelWithString: "")
  private lazy var go = Button("") { [weak self] in if let step = self?.step { self?.run(step.action) } }
  private lazy var close = Button("Hide") { [weak self] in self?.hide() }
  override init(frame rect: NSRect) {
    super.init(frame: rect)
    count.font = .systemFont(ofSize: 12, weight: .bold)
    count.textColor = selection
    text.font = .systemFont(ofSize: 12, weight: .medium)
    text.textColor = .white
    text.lineBreakMode = .byTruncatingTail
    go.controlSize = .small
    close.controlSize = .small
    close.isBordered = false
    close.contentTintColor = detail
    for view in [count, text, go, close] as [NSView] { addSubview(view) }
  }
  required init?(coder: NSCoder) { fatalError() }
  func show(_ next: NextStep, enabled: Bool) {
    step = next
    count.stringValue = "\(next.number) of 4  ·  \(next.name)"
    text.stringValue = next.text
    text.toolTip = next.text
    go.title = next.button
    go.isEnabled = enabled
    needsLayout = true
  }
  override func layout() {
    super.layout()
    let countWidth = count.intrinsicContentSize.width + 6
    let goWidth = go.intrinsicContentSize.width + 14
    let textWidth = min(text.intrinsicContentSize.width + 8, max(0, bounds.width - countWidth - goWidth - 70))
    place(count, 0, 5, countWidth, 18)
    place(text, countWidth + 8, 5, textWidth, 18)
    place(go, countWidth + textWidth + 16, 2, goWidth, 24)
    place(close, countWidth + textWidth + goWidth + 20, 2, 46, 24)
  }
}
