import AVFoundation
// Compile with the Cuts sources except main.swift. Uses a disposable copy
// for edits. Measures local AVPlayer delivery, not screen presentation.
import AppKit

@main struct TestCuts {
    static func wait(_ condition: () -> Bool) throws {
        let end = CACurrentMediaTime() + 12
        while !condition() {
            if CACurrentMediaTime() > end { throw problem("Timed out waiting for a frame") }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.002))
        }
    }
    static func measure(_ name: String, _ item: AVPlayerItem, _ length: Int) throws {
        let m = Monitor(frame: NSRect(x: 0, y: 0, width: 560, height: 315))
        m.player.isMuted = true
        var done = -1
        m.measured = { f, _ in done = f }
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
        item.add(output)
        m.load(item, length: length, at: 0)
        try wait { done == 0 || item.status == .failed }
        if let error = item.error { throw error }
        var times = [Double]()
        for i in 1...32 {
            let f = (i * 7919) % (length - 2)
            let start = CACurrentMediaTime()
            done = -1
            m.seek(f)
            try wait { done == f }
            var at = CMTime.invalid
            try wait {
                output.copyPixelBuffer(forItemTime: time(f), itemTimeForDisplay: &at) != nil
                    && abs(at.seconds - time(f).seconds) < 0.05
            }
            times.append(1000 * (CACurrentMediaTime() - start))
            precondition(abs(m.player.currentTime().seconds - Double(f) / 30) < 1.0 / 30)
        }
        times.sort()
        print(name, "seek ms p50/p95/worst", times[15], times[30], times[31])
        let last = min(length - 2, 307)
        for f in 0...last { m.seek(f) }
        try wait { done == last }
        m.seek(0)
        try wait { done == 0 }
        let start = CACurrentMediaTime()
        var pts = [Double]()
        var wall = [Double]()
        m.toggle()
        let span = min(Double(length - 2) / 30, name == "timeline" ? 15 : 4)
        try waitForPlayback(m, output, span, start, &pts, &wall)
        m.pause()
        let intervals = zip(wall, wall.dropFirst()).map { $1 - $0 }
        print(
            name, "frames", pts.count, "media seconds", pts.last ?? 0, "wall seconds",
            CACurrentMediaTime() - start, "worst gap ms", (intervals.max() ?? 0) * 1000)
        let steady = zip(wall, wall.dropFirst()).filter { $0.0 > start + 0.5 }.map { $0.1 - $0.0 }.sorted()
        if !steady.isEmpty {
            print(
                "after startup p95/worst gap ms", steady[steady.count * 95 / 100] * 1000, steady.last! * 1000)
        }
        precondition(pts.count > Int(span * 18))
    }
    static func waitForPlayback(
        _ m: Monitor, _ output: AVPlayerItemVideoOutput, _ span: Double, _ start: Double,
        _ pts: inout [Double],
        _ wall: inout [Double]
    ) throws {
        while m.player.currentTime().seconds < span {
            if CACurrentMediaTime() - start > span + 5 {
                throw problem(
                    "Playback stalled at \(m.player.currentTime().seconds) after \(pts.count) frames")
            }
            let t = m.player.currentTime()
            var at = CMTime.invalid
            if output.hasNewPixelBuffer(forItemTime: t),
                output.copyPixelBuffer(forItemTime: t, itemTimeForDisplay: &at) != nil
            {
                pts.append(at.seconds)
                wall.append(CACurrentMediaTime())
            }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.003))
        }
    }
    // Drive the same callbacks as the two rulers. Wait for the decoded frame,
    // not just the time label, and time the final frame after each rapid pass.
    static func scrub(_ m: Monitor, _ seek: (Int) -> Void) throws {
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
        guard let item = m.player.currentItem else { throw problem("Missing item") }
        item.add(output)
        defer {
            item.remove(output)
            m.measured = nil
        }
        var finished = -1
        var completions = 0
        m.measured = { f, _ in
            finished = f
            completions += 1
        }
        func decoded(_ f: Int) throws {
            var displayed = CMTime.invalid
            try wait {
                finished == f
                    && output.copyPixelBuffer(forItemTime: time(f), itemTimeForDisplay: &displayed) != nil
                    && abs(displayed.seconds - time(f).seconds) < 0.05
            }
        }
        func stats(_ name: String, _ samples: [Double]) {
            let s = samples.sorted()
            print(name, "ms median/p95/max", s[s.count / 2], s[s.count * 95 / 100], s.last!)
        }
        var delays = [Double]()
        var callbacks = [Double]()
        var tails = [Double]()
        for i in 1...100 {
            let f = (i * 7919) % (m.length - 2)
            let start = CACurrentMediaTime()
            seek(f)
            callbacks.append((CACurrentMediaTime() - start) * 1000)
            try decoded(f)
            let ms = (CACurrentMediaTime() - start) * 1000
            if i == 1 { print("first seek ms", ms) }
            delays.append(ms)
        }
        stats("seek", delays)
        stats("callback", callbacks)
        completions = 0
        for pass in 0..<6 {
            let start = CACurrentMediaTime()
            var release = start
            for i in 1...120 {
                let step = pass.isMultiple(of: 2) ? i : 120 - i
                if i == 120 { release = CACurrentMediaTime() }
                seek((m.length - 1) * step / 120)
                if i == 120 { break }
                RunLoop.current.run(
                    until: Date(timeIntervalSinceNow: max(0, start + Double(i) / 120 - CACurrentMediaTime())))
            }
            try decoded(pass.isMultiple(of: 2) ? m.length - 1 : 0)
            tails.append((CACurrentMediaTime() - release) * 1000)
        }
        stats("release", tails)
        print("completed seeks during six sweeps", completions)
        // Measure first play and subsequent restarts after distant seeks.
        var starts = [Double]()
        for i in 1...5 {
            let f = i * m.length / 6
            seek(f)
            try decoded(f)
            let start = CACurrentMediaTime()
            m.toggle()
            try wait { m.player.currentTime().seconds >= time(f).seconds + 0.05 }
            starts.append((CACurrentMediaTime() - start) * 1000 - 50)
            m.pause()
        }
        print("play start overhead ms", starts)
    }
    // Single untrimmed camera clip on Main. Exercise the actual editor's
    // proxy discovery and both compositions without issuing edit commands.
    static func longClip(_ root: URL, _ edit: Edit) throws {
        guard let clip = edit.main?.clips.first, let media = edit.media(clip.media), media.eligible,
            clip.len >= 300, clip.speed == 100,
            clip.len == media.frames, clip.start == 0, clip.src_in == 0, edit.length == clip.len
        else { throw problem("Expected a full-length clip on Main") }
        let proxy = try media.proxy(root).resolvingSymlinksInPath()
        guard FileManager.default.fileExists(atPath: proxy.path) else {
            throw problem("Build the camera proxy first")
        }
        let original = media.file(root).resolvingSymlinksInPath()
        let editor = Editor(frame: NSRect(x: 0, y: 0, width: 1540, height: 940))
        editor.open(root)
        editor.layoutSubtreeIfNeeded()
        defer { editor.stop() }
        for m in [editor.source, editor.program] {
            guard let asset = m.player.currentItem?.asset as? AVComposition else {
                throw problem("No composition")
            }
            for kind in [AVMediaType.video, .audio] {
                if kind == .audio && !media.sound { continue }
                let segments = asset.tracks(withMediaType: kind).flatMap { $0.segments }.filter {
                    !$0.isEmpty
                }
                let expected = kind == .video ? proxy : original
                guard !segments.isEmpty,
                    segments.allSatisfy({ $0.sourceURL?.resolvingSymlinksInPath().path == expected.path })
                else { throw problem("Unexpected preview track: \(kind.rawValue)") }
                print(m === editor.source ? "source" : "timeline", kind.rawValue, expected.lastPathComponent)
            }
            m.player.isMuted = true
        }
        if CommandLine.arguments.contains("--scrub") {
            print("source")
            try scrub(editor.source, editor.sourceBar.change)
            print("timeline")
            try scrub(editor.program, editor.timeline.seek)
            return
        }
        let m = editor.program
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
        m.player.currentItem!.add(output)
        var ready = false
        m.measured = { _, _ in ready = true }
        m.seek(0)
        try wait { ready && m.player.currentItem?.status == .readyToPlay }
        print("ready", m.length, m.player.currentItem!.duration.seconds)
        var pts = [Double]()
        var wall = [Double]()
        let start = CACurrentMediaTime()
        m.toggle()
        let end = time(clip.len - 1).seconds
        var target = min(5, end)
        while true {
            try waitForPlayback(m, output, target, start, &pts, &wall)
            print("timeline", target, "elapsed", CACurrentMediaTime() - start, "frames", pts.count)
            if target >= end { break }
            target = min(end, target + 60)
        }
        m.pause()
        // Sorting cumulative samples on the polling thread during playback
        // introduces artificial gaps late in a long clip.
        let gaps = zip(wall, wall.dropFirst()).filter { $0.0 >= start + 0.5 }.map { ($1 - $0) * 1000 }.sorted()
        guard !gaps.isEmpty else { throw problem("Missing frames") }
        print("steady p95/max gap ms", gaps[gaps.count * 95 / 100], gaps.last!, "over 100ms",
              gaps.filter { $0 > 100 }.count)
        let fps = AVURLAsset(url: proxy).tracks(withMediaType: .video).first?.nominalFrameRate ?? 0
        guard fps > 0, Double(pts.count) >= end * Double(fps) * 0.98 else {
            throw problem("Too few decoded frames")
        }
    }
    static func main() throws {
        setbuf(stdout, nil)
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let p = try Project.read(root)
        if CommandLine.arguments.contains("--full-playback") || CommandLine.arguments.contains("--scrub") {
            do { try longClip(root, p.edit) } catch {
                print(error)
                exit(1)
            }
            return
        }
        let lib = Library(root)
        for m in p.edit.media where m.eligible {
            let path = try m.proxy(root)
            guard FileManager.default.fileExists(atPath: path.path) else { throw problem("Missing proxy") }
            lib.proxies[m.id] = path
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let media = p.edit.media[0]
        try run(engine, ["new", tmp.path])
        let data = try run(engine, ["ingest", tmp.path, media.file(root).path])
        let id = Int(String(decoding: data, as: UTF8.self).split(separator: " ")[0])!
        var mark = Mark(hi: media.frames)
        mark.setIn(121)
        mark.setOut(180)
        func change(_ action: Object?) throws -> Project {
            try Project.read(tmp).change(tmp, action: action)
            return try Project.read(tmp)
        }
        var action: Object = [
            "do": "place", "track": 1, "media": id, "from": Double(mark.lo) / 30, "to": Double(mark.hi) / 30,
            "start": 0.0, "insert": false,
        ]
        let appended = try change(action)
        precondition(appended.edit.length == 60 && appended.edit.main!.clips[0].src_in == 121)
        action["start"] = 1.0
        action["insert"] = true
        let inserted = try change(action)
        precondition(inserted.edit.length == 120 && inserted.edit.main!.clips.count == 3)
        let undo = try change(nil)
        precondition(undo.edit.length == 60)
        try undo.change(tmp, action: nil, redo: true)
        let redo = try Project.read(tmp)
        precondition(redo.edit.length == 120)
        print("PASS range, append, insert, undo and redo")
        for m in p.edit.media where m.eligible {
            try measure("source \(m.id)", try lib.source(m), m.frames)
        }
        let (item, _) = try lib.timeline(p.edit)
        try measure("timeline", item!, p.edit.length)
    }
}
