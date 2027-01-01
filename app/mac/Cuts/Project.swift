import AVFoundation
import Foundation

typealias Object = [String: Any]
func problem(_ message: String) -> NSError {
    NSError(domain: "Red", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
}
func time(_ frame: Int) -> CMTime { CMTime(value: Int64(frame), timescale: 30) }
func stamp(_ frame: Int) -> String {
    String(format: "%02d:%02d:%02d", frame / 1800, frame / 30 % 60, frame % 30)
}
let bin = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
let engine = bin.appendingPathComponent("red-engine")
let recipe = bin.deletingLastPathComponent().appendingPathComponent("Resources/proxy.sh")

// Always drain the output before waiting. Large edits exceed a pipe buffer.
@discardableResult func run(_ program: URL, _ args: [String], input: Data? = nil) throws -> Data {
    let p = Process()
    let output = Pipe()
    p.executableURL = program
    p.arguments = args
    p.standardOutput = output
    p.standardError = output
    let stdin = Pipe()
    if input != nil { p.standardInput = stdin }
    try p.run()
    if let data = input {
        try stdin.fileHandleForWriting.write(contentsOf: data)
        try stdin.fileHandleForWriting.close()
    }
    let data = output.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    guard p.terminationStatus == 0 else {
        throw problem(String(decoding: data.suffix(500), as: UTF8.self))
    }
    return data
}

// Like `run`, for a long job: each line is handed over as it is printed.
func runFollowing(_ program: URL, _ args: [String], line: (String) -> Void) throws {
    let p = Process()
    let output = Pipe()
    p.executableURL = program
    p.arguments = args
    p.standardOutput = output
    p.standardError = output
    try p.run()
    var rest = Data()
    var said = [String]()
    while true {
        let data = output.fileHandleForReading.availableData
        if data.isEmpty { break }
        rest.append(data)
        while let end = rest.firstIndex(of: 10) {
            let text = String(decoding: rest[rest.startIndex..<end], as: UTF8.self)
            rest = Data(rest[rest.index(after: end)...])
            line(text)
            if !text.hasSuffix("%") { said.append(text) }
        }
    }
    p.waitUntilExit()
    guard p.terminationStatus == 0 else {
        said.append(String(decoding: rest, as: UTF8.self))
        throw problem(String(said.joined(separator: " ").suffix(500)))
    }
}

struct Media: Decodable {
    let id: Int, name: String, path: String, kind: String, frames: Int
    let w: Int, h: Int, hdr: Bool, sound: Bool
    func file(_ root: URL) -> URL {
        URL(fileURLWithPath: path, relativeTo: root).absoluteURL
    }
    func proxy(_ root: URL) throws -> URL {
        let data = try run(URL(fileURLWithPath: "/bin/sh"), [recipe.path, file(root).path, "path"])
        return URL(
            fileURLWithPath: String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
    }
    var eligible: Bool { kind == "video" && !hdr && (w > 1280 || h > 720) }
    // A photo has no length of its own. It goes in for five seconds, as the engine places it.
    var length: Int { kind == "image" && frames == 0 ? 150 : frames }
}
struct Clip: Decodable {
    let id: Int, media: Int?, start: Int, len: Int, src_in: Int, speed: Int, volume: Int
    let brightness: Int, contrast: Int, saturation: Int, scale: Int, fade_in: Int, fade_out: Int
    let speed_keys: [Key]?
    let zoom: Punch?
    struct Punch: Decodable { let percent: Int? }
    let warmth: Int?, tint: Int?, shadows: Int?, highlights: Int?
    let level: Int?, clean: Int?, voice: Int?, bass: Int?, treble: Int?
    let dissolve: Int?
    /// Turned off: kept in place, not seen or heard.
    let off: Bool?
    /// Above 0 for the clips of a compound clip.
    let group: Int?
    let fit: String?, focus_x: Int?, focus_y: Int?
    let x: Int?, y: Int?
    let mask: Mask?
    let look: String?, font: String?, ink: String?, paper: String?
    struct Mask: Decodable {
        let shape: String, effect: String?, feather: Int?, invert: Bool?, keys: [Key]
        struct Key: Decodable {
            let frame: Int, points: [Point]
            struct Point: Decodable { let x: Double, y: Double }
        }
    }
    struct Key: Decodable {}
    let text: String?, graphic: Graphic?
    struct Graphic: Decodable {
        let name: String, fields: [Field]?
        struct Field: Decodable { let name: String?, value: String? }
    }
    var end: Int { start + len }
}
struct Track: Decodable {
    let id: Int, name: String, kind: String, hidden: Bool, muted: Bool, music: Bool, clips: [Clip]
}
struct Edit: Decodable {
    let media: [Media], tracks: [Track], format: String, next_id: Int
    let fonts: [Font]?
  let markers: [Int]?
    struct Font: Decodable { let name: String, file: String }
    var main: Track? { tracks.first { $0.kind == "video" } }
    var length: Int {
        let main = tracks.filter { !$0.music }.flatMap(\.clips).map(\.end).max() ?? 0
        return main > 0 ? main : tracks.flatMap(\.clips).map(\.end).max() ?? 0
    }
    // The same shapes as Format.size in core/model.blood, at preview size.
    var frame: CGSize {
        switch format {
        case "vertical": return CGSize(width: 720, height: 1280)
        case "square": return CGSize(width: 720, height: 720)
        case "portrait": return CGSize(width: 720, height: 900)
        default: return CGSize(width: 1280, height: 720)
        }
    }
    func media(_ id: Int?) -> Media? { media.first { $0.id == id } }
}
// A switchable copy of the video with its own undo history. The open one is project.json,
// the others wait in .red/variants.
struct Version: Decodable {
    let version: Int, name: String
}
struct Project: Decodable {
    let revision: Int, edit: Edit
    let version: Int?, name: String?
    var current: Version { Version(version: version ?? 1, name: name ?? "Version 1") }
    // Another version as it was last left. Reading it does not open it.
    static func read(_ root: URL, version: Int) throws -> Self {
        try JSONDecoder().decode(
            Self.self, from: Data(contentsOf: root.appendingPathComponent(".red/variants/\(version).json")))
    }
    // Every version, oldest first. A file that cannot be read is left off the list.
    func versions(_ root: URL) -> [Version] {
        let folder = root.appendingPathComponent(".red/variants")
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let others = files.filter { $0.pathExtension == "json" }.compactMap {
            try? JSONDecoder().decode(Version.self, from: Data(contentsOf: $0))
        }
        return (others.filter { $0.version != current.version } + [current]).sorted { $0.version < $1.version }
    }
    static func read(_ root: URL) throws -> Self {
        try JSONDecoder().decode(
            Self.self, from: Data(contentsOf: root.appendingPathComponent(".red/project.json")))
    }
    /// The open version's clips as they are saved, with their tracks, so that a copy keeps every setting.
  static func copies(_ root: URL, clips: Set<Int>) throws -> [Object] {
    let data = try Data(contentsOf: root.appendingPathComponent(".red/project.json"))
    let edit = (try JSONSerialization.jsonObject(with: data) as? Object)?["edit"] as? Object
    var found = [Object]()
    for track in edit?["tracks"] as? [Object] ?? [] {
      for clip in track["clips"] as? [Object] ?? [] where clips.contains(clip["id"] as? Int ?? -1) {
        found.append(["clip": clip, "track": track["id"] ?? 0])
      }
    }
    return found
  }
  func change(_ root: URL, action: Object?, redo: Bool = false) throws {
        try change(root, actions: action.map { [$0] }, redo: redo)
    }
    /// Several actions are one step to undo. None at all means undo, or redo.
    func change(_ root: URL, actions: [Object]?, redo: Bool = false) throws {
        var args: Object = ["expected_revision": revision]
        if let actions {
            args["actions"] = actions
            args["summary"] = "Edited in Red Cuts"
        } else {
            args["redo"] = redo
        }
        try Self.call(root, actions == nil ? "undo" : "edit", args)
    }
    /// What the tool answered, in its own words.
    @discardableResult static func call(_ root: URL, _ tool: String, _ args: Object) throws -> String {
        let request: Object = [
            "jsonrpc": "2.0", "id": 1, "method": "tools/call",
            "params": ["name": tool, "arguments": args],
        ]
        var input = try JSONSerialization.data(withJSONObject: request)
        input.append(10)
        let data = try run(engine, ["mcp", root.path], input: input)
        let response = try JSONSerialization.jsonObject(with: data) as? Object
        guard let result = response?["result"] as? Object else { throw problem("Red could not apply this edit.") }
        let text = (result["content"] as? [Object])?.first?["text"] as? String
        if result["isError"] as? Bool != false { throw problem(text ?? "Edit refused.") }
        return text ?? ""
    }
}

/// Notices files in `footage/` that the project does not have yet. A file is ready once it has
/// stopped growing, so a copy or a download is not read half way.
struct FootageWatch {
    var settle: TimeInterval = 3
    private var waiting = [String: (size: Int, since: Date)]()
    private var taken = [String: Int]()
    private static let kinds: Set = [
        "mp4", "mov", "m4v", "mkv", "webm", "mp3", "wav", "m4a", "aac", "flac", "png", "jpg", "jpeg", "heic",
    ]
    mutating func ready(_ root: URL, known: Set<String>, now: Date = Date()) -> [URL] {
        let folder = root.appendingPathComponent("footage")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        var found = [URL]()
        for name in names.sorted() {
            let file = folder.appendingPathComponent(name)
            guard !name.hasPrefix("."), Self.kinds.contains(file.pathExtension.lowercased()),
                !known.contains("footage/\(name)"), !known.contains(file.path),
                let size = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? Int,
                size > 0, taken[name] != size
            else { continue }
            if let last = waiting[name], last.size == size {
                if now.timeIntervalSince(last.since) >= settle {
                    // Offered once. A file that cannot be read is not tried again until it changes.
                    taken[name] = size
                    waiting[name] = nil
                    found.append(file)
                }
            } else {
                waiting[name] = (size, now)
            }
        }
        return found
    }
}

// Proxy jobs never change project paths. A finished file becomes visible only
// after the script verifies source identity, frame count and duration.
final class ProxyQueue {
    private let queue = DispatchQueue(label: "red.proxy", qos: .utility)
    private var active = Set<String>()
    private var current: Process?
    private var stopped = false
    func cancel() {
        stopped = true
        if let p = current, p.isRunning { p.terminate() }
    }
    func add(
        _ m: Media, root: URL, progress: @escaping (String) -> Void,
        done: @escaping (URL?) -> Void
    ) {
        let path = m.file(root).path
        guard active.insert(path).inserted else { return }
        queue.async {
            let p = Process()
            let pipe = Pipe()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = [recipe.path, path]
            p.standardOutput = pipe
            p.qualityOfService = .utility
            var ready: URL?
            do {
                try DispatchQueue.main.sync {
                    guard !self.stopped else { throw problem("Cancelled") }
                    self.current = p
                    try p.run()
                }
                var last = -1
                while true {
                    let data = pipe.fileHandleForReading.availableData
                    if data.isEmpty { break }
                    for line in String(decoding: data, as: UTF8.self).split(separator: "\n")
                    where line.hasPrefix("out_time_us=") {
                        let pct = min(
                            99, Int((Double(line.dropFirst(12)) ?? 0) * 0.003 / Double(max(1, m.frames))))
                        if last != pct {
                            last = pct
                            DispatchQueue.main.async { progress("Preparing preview  ·  \(m.name)  \(pct)%") }
                        }
                    }
                }
                p.waitUntilExit()
                if p.terminationStatus == 0 { ready = try m.proxy(root) }
            } catch { NSLog("%@", error.localizedDescription) }
            let result = ready
            DispatchQueue.main.async {
                self.active.remove(path)
                self.current = nil
                if !self.stopped { done(result) }
            }
        }
    }
}
