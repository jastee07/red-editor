// The keyboard shortcuts Cuts answers to, and the person's own changes. The changes live in the
// same ~/.red/settings.json as the full editor's, written the same way (see core/keymap.blood),
// so a key changed in one window is changed in the other.
import AppKit

enum Command: String, CaseIterable {
  case Play, Back, Stop, Forward, FrameBack, FrameForward, SecondBack, SecondForward
  case Split, Delete, Undo, Redo
  case MarkIn, MarkOut, ClearMarks, AppendClip, InsertClip
  case TrimStart, TrimEnd, LayerClip, OverwriteClip, Copy, Paste, Marker, Snapping, Transition
  case PreviousCut, NextCut, GoStart, GoEnd
  case CutsSelect, CutsBlade, CutsBladeAll, CutsSkim, CutsCut, CutsLift, CutsNudgeLeft, CutsNudgeRight, CutsSelectClip
  case CutsTrim, CutsRange, CutsSelectAll, CutsInspector, CutsMarkClip, CutsPlaySelection
  case CutsGap, CutsExtend, CutsLouder, CutsQuieter
  case CutsTitle, CutsDetach, CutsPasteEffects, CutsGoIn, CutsGoOut
  case CutsLoop, CutsPreviousMarker, CutsNextMarker, CutsDeselect
  case CutsFullScreen, CutsGoTo, CutsDuration, CutsIndex
  case CutsEnable, CutsSolo, CutsPosition, CutsTrimSelection
  case CutsFavorite, CutsUnrate, CutsHideRejected, CutsFavoritesOnly
  case CutsNormalSpeed, CutsFreeze, CutsKeywords, CutsCompound, CutsBreakApart
  case Import, Export, ZoomIn, ZoomOut, ZoomFit
  case CutsNew, CutsOpen, CutsNewVersion, CutsSwitchViewer, CutsChat

  var group: String {
    switch self {
    case .Play, .Back, .Stop, .Forward, .FrameBack, .FrameForward, .SecondBack, .SecondForward, .PreviousCut,
      .NextCut, .GoStart, .GoEnd, .CutsPlaySelection, .CutsGoIn, .CutsGoOut, .CutsLoop, .CutsPreviousMarker, .CutsNextMarker, .CutsFullScreen, .CutsGoTo, .CutsIndex, .CutsSolo, .CutsHideRejected, .CutsFavoritesOnly, .CutsNormalSpeed, .CutsFreeze, .CutsCompound, .CutsBreakApart:
      return "Watch and move"
    case .CutsSelect, .CutsTrim, .CutsBlade, .CutsRange, .CutsPosition, .CutsSkim, .Snapping: return "Tools"
    case .Split, .CutsBladeAll, .TrimStart, .TrimEnd, .Delete, .CutsLift, .CutsNudgeLeft, .CutsNudgeRight,
      .CutsSelectClip, .CutsSelectAll, .CutsMarkClip, .CutsGap, .CutsExtend, .CutsLouder, .CutsQuieter, .CutsTitle, .CutsDetach, .CutsPasteEffects, .CutsDeselect, .CutsDuration, .CutsEnable, .CutsTrimSelection, .Copy, .CutsCut, .Paste, .Marker, .Transition, .Undo, .Redo:
      return "Edit"
    case .MarkIn, .MarkOut, .ClearMarks, .AppendClip, .InsertClip, .LayerClip, .OverwriteClip, .CutsFavorite, .CutsUnrate, .CutsKeywords:
      return "From the footage"
    default: return "Project and view"
    }
  }
  var label: String {
    switch self {
    case .Play: return "Play or pause"
    case .Back: return "Play backwards, then faster"
    case .Stop: return "Stop"
    case .Forward: return "Play, then faster"
    case .FrameBack: return "Back one frame"
    case .FrameForward: return "Forward one frame"
    case .SecondBack: return "Back ten frames"
    case .SecondForward: return "Forward ten frames"
    case .Split: return "Blade at the playhead"
    case .CutsBladeAll: return "Blade every track"
    case .TrimStart: return "Trim start to the playhead"
    case .TrimEnd: return "Trim end to the playhead"
    case .Delete: return "Delete and close the gap"
    case .CutsLift: return "Replace with a gap"
    case .CutsNudgeLeft: return "Nudge one frame left"
    case .CutsNudgeRight: return "Nudge one frame right"
    case .CutsSelectClip: return "Select the clip here"
    case .Copy: return "Copy the clip"
    case .CutsCut: return "Cut the clip"
    case .Paste: return "Paste at the playhead"
    case .Marker: return "Add or remove a marker"
    case .Transition: return "Cross dissolve"
    case .CutsSelect: return "Select tool"
    case .CutsTrim: return "Trim tool"
    case .CutsRange: return "Range tool"
    case .CutsSelectAll: return "Select every clip"
    case .CutsMarkClip: return "Mark the clip here as the range"
    case .CutsPlaySelection: return "Play the selection"
    case .CutsGap: return "Insert a gap"
    case .CutsExtend: return "Extend the edit to the playhead"
    case .CutsLouder: return "Volume up"
    case .CutsQuieter: return "Volume down"
    case .CutsTitle: return "Add a title"
    case .CutsDetach: return "Detach the sound"
    case .CutsPasteEffects: return "Paste effects"
    case .CutsGoIn: return "Go to the marked start"
    case .CutsGoOut: return "Go to the marked end"
    case .CutsLoop: return "Loop playback on or off"
    case .CutsPreviousMarker: return "Previous marker"
    case .CutsNextMarker: return "Next marker"
    case .CutsDeselect: return "Deselect all"
    case .CutsFullScreen: return "Play full screen"
    case .CutsGoTo: return "Move the playhead to a time"
    case .CutsDuration: return "Change the clip's length"
    case .CutsIndex: return "Timeline index"
    case .CutsEnable: return "Turn the clip off or on"
    case .CutsSolo: return "Solo the selected clips"
    case .CutsPosition: return "Position tool"
    case .CutsTrimSelection: return "Trim to the selection"
    case .CutsCompound: return "New compound clip"
    case .CutsBreakApart: return "Break apart a compound clip"
    case .CutsNormalSpeed: return "Back to normal speed"
    case .CutsFreeze: return "Add a freeze frame"
    case .CutsKeywords: return "Add keywords to footage"
    case .CutsFavorite: return "Favorite this footage"
    case .CutsUnrate: return "Remove the rating"
    case .CutsHideRejected: return "Hide or show rejected footage"
    case .CutsFavoritesOnly: return "Show favorites only"
    case .CutsInspector: return "Show or hide the inspector"
    case .CutsBlade: return "Blade tool"
    case .CutsSkim: return "Skimming on or off"
    case .Snapping: return "Snapping on or off"
    case .PreviousCut: return "Previous edit"
    case .NextCut: return "Next edit"
    case .GoStart: return "Go to the start"
    case .GoEnd: return "Go to the end"
    case .Undo: return "Undo"
    case .Redo: return "Redo"
    case .MarkIn: return "Mark start"
    case .MarkOut: return "Mark end"
    case .ClearMarks: return "Use the whole clip"
    case .AppendClip: return "Add to the end of the video"
    case .InsertClip: return "Insert at the playhead"
    case .LayerClip: return "Connect over the video"
    case .OverwriteClip: return "Overwrite from the playhead"
    case .Import: return "Add footage"
    case .Export: return "Export"
    case .ZoomIn: return "Zoom the timeline in"
    case .ZoomOut: return "Zoom the timeline out"
    case .ZoomFit: return "Zoom to fit"
    case .CutsNew: return "New video"
    case .CutsOpen: return "Open a video"
    case .CutsNewVersion: return "New version"
    case .CutsSwitchViewer: return "Switch viewer"
    case .CutsChat: return "Show or hide chat"
    }
  }
  var defaults: [String] {
    switch self {
    case .Play: return ["space"]
    case .Back: return ["j"]
    case .Stop: return ["k"]
    case .Forward: return ["l"]
    case .FrameBack: return ["left"]
    case .FrameForward: return ["right"]
    case .SecondBack: return ["shift+left"]
    case .SecondForward: return ["shift+right"]
    case .Split: return ["cmd+b"]
    case .CutsBladeAll: return ["cmd+shift+b"]
    case .TrimStart: return ["opt+["]
    case .TrimEnd: return ["opt+]"]
    case .Delete: return ["delete"]
    case .CutsLift: return ["shift+delete"]
    case .CutsNudgeLeft: return [","]
    case .CutsNudgeRight: return ["."]
    case .CutsSelectClip: return ["c"]
    case .Copy: return ["cmd+c"]
    case .CutsCut: return ["cmd+x"]
    case .Paste: return ["cmd+v"]
    case .Marker: return ["m"]
    case .Transition: return ["cmd+t"]
    case .CutsSelect: return ["a"]
    case .CutsTrim: return ["t"]
    case .CutsRange: return ["r"]
    case .CutsSelectAll: return ["cmd+a"]
    case .CutsMarkClip: return ["x"]
    case .CutsPlaySelection: return ["/"]
    case .CutsGap: return ["opt+w"]
    case .CutsExtend: return ["shift+x"]
    case .CutsLouder: return ["ctrl+="]
    case .CutsQuieter: return ["ctrl+-"]
    case .CutsTitle: return ["ctrl+t"]
    case .CutsDetach: return ["ctrl+shift+s"]
    case .CutsPasteEffects: return ["cmd+opt+v"]
    case .CutsGoIn: return ["shift+i"]
    case .CutsGoOut: return ["shift+o"]
    case .CutsLoop: return ["cmd+l"]
    case .CutsPreviousMarker: return ["ctrl+;"]
    case .CutsNextMarker: return ["ctrl+'"]
    case .CutsDeselect: return ["cmd+shift+a"]
    case .CutsFullScreen: return ["cmd+shift+f"]
    case .CutsGoTo: return ["ctrl+p"]
    case .CutsDuration: return ["ctrl+d"]
    case .CutsIndex: return ["cmd+shift+2"]
    case .CutsEnable: return ["v"]
    case .CutsSolo: return ["opt+s"]
    case .CutsCompound: return ["opt+g"]
    case .CutsBreakApart: return ["cmd+shift+g"]
    case .CutsNormalSpeed: return ["shift+n"]
    case .CutsFreeze: return ["opt+f"]
    case .CutsKeywords: return ["cmd+shift+k"]
    case .CutsFavorite: return ["f"]
    case .CutsUnrate: return ["u"]
    case .CutsHideRejected: return ["ctrl+h"]
    case .CutsFavoritesOnly: return ["ctrl+f"]
    case .CutsPosition: return ["p"]
    case .CutsTrimSelection: return ["opt+\\"]
    case .CutsInspector: return ["cmd+4"]
    case .CutsBlade: return ["b"]
    case .CutsSkim: return ["s"]
    case .Snapping: return ["n"]
    case .PreviousCut: return ["up"]
    case .NextCut: return ["down"]
    case .GoStart: return ["home"]
    case .GoEnd: return ["end"]
    case .Undo: return ["cmd+z"]
    case .Redo: return ["cmd+shift+z"]
    case .MarkIn: return ["i"]
    case .MarkOut: return ["o"]
    case .ClearMarks: return ["opt+x"]
    case .AppendClip: return ["e"]
    case .InsertClip: return ["w"]
    case .LayerClip: return ["q"]
    case .OverwriteClip: return ["d"]
    case .Import: return ["cmd+i"]
    case .Export: return ["cmd+e"]
    case .ZoomIn: return ["cmd+=", "=", "+"]
    case .ZoomOut: return ["cmd+-", "-"]
    case .ZoomFit: return ["shift+z"]
    case .CutsNew: return ["cmd+n"]
    case .CutsOpen: return ["cmd+o"]
    case .CutsNewVersion: return ["cmd+d"]
    case .CutsSwitchViewer: return ["tab"]
    case .CutsChat: return ["cmd+k"]
    }
  }
}

/// A saved key as a person reads it, such as "⇧⌘Z".
func keyName(_ key: String) -> String {
  var rest = key
  var held = ""
  for (prefix, mark) in [("cmd+", "⌘"), ("ctrl+", "⌃"), ("opt+", "⌥"), ("shift+", "⇧")] where rest.hasPrefix(prefix) {
    held += mark
    rest.removeFirst(prefix.count)
  }
  let names = [
    "space": "Space", "left": "←", "right": "→", "up": "↑", "down": "↓", "home": "Home", "end": "End",
    "delete": "Delete", "tab": "Tab",
  ]
  return held + (names[rest] ?? rest.uppercased())
}

/// The key that was pressed, written as it is saved. Nil for one that cannot be a shortcut.
func chord(_ e: NSEvent) -> String? {
  let named: [UInt16: String] = [
    49: "space", 123: "left", 124: "right", 125: "down", 126: "up", 115: "home", 119: "end", 51: "delete",
    117: "delete", 48: "tab",
  ]
  var name = named[e.keyCode] ?? ""
  var plain = false
  if name.isEmpty {
    // Arrow and function keys arrive as private characters when they have no key code here.
    guard let c = e.charactersIgnoringModifiers?.lowercased().first, let u = c.unicodeScalars.first,
      u.value > 32 && u.value < 0xF700 && u.value != 127
    else { return nil }
    name = String(c)
    plain = true
  }
  let flags = e.modifierFlags
  var out = ""
  if flags.contains(.command) { out += "cmd+" }
  if flags.contains(.control) { out += "ctrl+" }
  if flags.contains(.option) { out += "opt+" }
  // Shift counts for letters and named keys. Other characters already show it.
  if flags.contains(.shift) && (!plain || name.first!.isLetter) { out += "shift+" }
  return out + name
}

final class Keymap {
  static let shared = Keymap()
  private var changes = [String: [String]]()
  var changed: () -> Void = {}
  init() { load() }

  static var file: URL {
    if let path = ProcessInfo.processInfo.environment["RED_SETTINGS_FILE"] { return URL(fileURLWithPath: path) }
    return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".red/settings.json")
  }
  static func settings() -> Object {
    guard let data = try? Data(contentsOf: file),
      let object = (try? JSONSerialization.jsonObject(with: data)) as? Object
    else { return [:] }
    return object
  }
  // Only the one entry is replaced, so the full editor's other settings survive.
  static func save(_ name: String, _ value: Any) throws {
    var all = settings()
    // A file that is there but cannot be read is left alone.
    if all.isEmpty, let data = try? Data(contentsOf: file), !data.isEmpty {
      throw problem("Red could not read its settings file, so nothing was saved.")
    }
    all[name] = value
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted]).write(to: file, options: .atomic)
  }
  func load() {
    changes = [:]
    for one in Keymap.settings()["keys"] as? [Object] ?? [] {
      if let command = one["command"] as? String { changes[command] = one["keys"] as? [String] ?? [] }
    }
  }
  func keys(_ c: Command) -> [String] { changes[c.rawValue] ?? c.defaults }
  func command(for key: String) -> Command? {
    // A key the person chose wins over another command's usual one.
    Command.allCases.first { changes[$0.rawValue]?.contains(key) == true }
      ?? Command.allCases.first { keys($0).contains(key) }
  }
  func names(_ c: Command) -> String {
    let all = keys(c)
    return all.isEmpty ? "None" : all.map(keyName).joined(separator: "  or  ")
  }
  /// Gives `c` this key only. Returns the command the key was taken from.
  @discardableResult func rebind(_ c: Command, _ key: String) throws -> Command? {
    load()
    var taken: Command?
    var next = [String: [String]]()
    for other in Command.allCases where other != c && keys(other).contains(key) {
      next[other.rawValue] = keys(other).filter { $0 != key }
      taken = other
    }
    next[c.rawValue] = [key]
    try store(next)
    return taken
  }
  func reset() throws {
    load()
    var next = [String: [String]]()
    for c in Command.allCases { next[c.rawValue] = c.defaults }
    try store(next)
  }
  // Writes the changed commands. Ones only the full editor knows are kept as they are.
  private func store(_ next: [String: [String]]) throws {
    var list = (Keymap.settings()["keys"] as? [Object] ?? []).filter { next[$0["command"] as? String ?? ""] == nil }
    for (name, keys) in next.sorted(by: { $0.key < $1.key }) where Command(rawValue: name)?.defaults != keys {
      list.append(["command": name, "keys": keys])
    }
    try Keymap.save("keys", list)
    load()
    changed()
  }
}
