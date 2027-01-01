import AVFoundation
import AppKit

// Cuts uses the original clock for every edit. Only video track reads can
// resolve to a proxy. Final rendering is exclusively handled by red-engine.
final class Library {
    let root: URL
    var proxies = [Int: URL]()
    /// When any are set, only these clips are heard in the viewer.
    var solo = Set<Int>()
    private var assets = [URL: AVURLAsset]()
    init(_ root: URL) { self.root = root }
    func asset(_ m: Media, video: Bool) -> AVURLAsset {
        // A photo plays from the small movie made of it.
        let url = (video ? proxies[m.id] : nil) ?? m.file(root)
        if let a = assets[url] { return a }
        let a = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        assets[url] = a
        return a
    }

    // Inspect loaded video segments only. A ready cache file does not imply
    // a playing item has switched over, and audio still uses the original.
    func videoLabel(_ item: AVPlayerItem?) -> String {
        guard let asset = item?.asset, !asset.tracks(withMediaType: .video).isEmpty else { return "" }
        guard let composition = asset as? AVComposition else { return "Original" }
        let cached = Set(proxies.values.map { $0.standardizedFileURL.path })
        let segments = composition.tracks(withMediaType: .video).flatMap { $0.segments }.filter {
            !$0.isEmpty
        }
        let count = segments.filter { cached.contains($0.sourceURL?.standardizedFileURL.path ?? "") }.count
        if count == 0 { return "Original" }
        return count == segments.count ? "Proxy" : "Mixed"
    }

    func source(_ m: Media) throws -> AVPlayerItem {
        if proxies[m.id] == nil { return AVPlayerItem(asset: asset(m, video: false)) }
        let comp = AVMutableComposition()
        for type in [AVMediaType.video, .audio] {
            if type == .audio && !m.sound { continue }
            guard let track = asset(m, video: type == .video).tracks(withMediaType: type).first,
                let target = comp.addMutableTrack(
                    withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid)
            else { throw problem("Missing \(type.rawValue) track in \(m.name)") }
            try target.insertTimeRange(track.timeRange, of: track, at: track.timeRange.start)
            if type == .video { target.preferredTransform = track.preferredTransform }
        }
        return AVPlayerItem(asset: comp)
    }

    private var cubes = [Grade: Data]()
    private func cube(_ grade: Grade) -> Data {
        if let made = cubes[grade] { return made }
        if cubes.count > 64 { cubes.removeAll() }
        let made = grade.cube
        cubes[grade] = made
        return made
    }

    func timeline(_ edit: Edit) throws -> (AVPlayerItem?, Bool) {
        guard edit.length > 0 else { return (nil, false) }
        let comp = AVMutableComposition()
        var audio = [AVAudioMixInputParameters]()
        var layers = [(AVMutableCompositionTrack, [(Clip, AVAssetTrack)])]()
        var simplified = false
        let length = edit.length
        for lane in edit.tracks {
            var v: AVMutableCompositionTrack?
            var a: AVMutableCompositionTrack?
            var parts = [(Clip, AVAssetTrack)]()
            var volume: AVMutableAudioMixInputParameters?
            for c in lane.clips.sorted(by: { $0.start < $1.start }) {
                if c.start >= length || c.off == true { continue }
                // Words are drawn over the viewer by TitleLayer.
                if lane.kind == "text" && c.graphic == nil { continue }
                guard let m = edit.media(c.media), m.kind != "image" || proxies[m.id] != nil,
                    c.speed > 0, c.speed_keys?.isEmpty != false
                else {
                    simplified = true
                    continue
                }
                if c.fade_in != 0 || c.fade_out != 0 || c.fit == "blur" || (c.dissolve ?? 0) != 0
                    || c.zoom != nil
                    || [c.clean, c.voice, c.bass, c.treble, c.level].contains(where: { ($0 ?? 0) != 0 })
                {
                    simplified = true
                }
                for type in [AVMediaType.video, .audio] {
                    let video = type == .video
                    if video ? (m.kind == "audio" || lane.hidden) : (!m.sound || lane.muted || c.volume == 0 || (!solo.isEmpty && !solo.contains(c.id)))
                    {
                        continue
                    }
                    guard let src = asset(m, video: video).tracks(withMediaType: type).first else {
                        throw problem("Cannot read \(m.name). Check the original media.")
                    }
                    let from = time(c.src_in)
                    let duration = CMTimeMultiplyByRatio(
                        time(min(c.len, length - c.start)), multiplier: Int32(c.speed), divisor: 100)
                    let range = CMTimeRangeGetIntersection(
                        CMTimeRange(start: from, duration: duration), otherRange: src.timeRange)
                    guard range.duration.seconds > 0 else { continue }
                    let at = time(c.start) + (range.start - from)
                    guard
                        let dest = (video ? v : a)
                            ?? comp.addMutableTrack(
                                withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid)
                    else { throw problem("Cannot add preview track") }
                    try dest.insertTimeRange(range, of: src, at: at)
                    if c.speed != 100 {
                        dest.scaleTimeRange(
                            CMTimeRange(start: at, duration: range.duration), toDuration: time(c.len))
                    }
                    if video {
                        v = dest
                        parts.append((c, src))
                    } else {
                        a = dest
                        let mix = volume ?? AVMutableAudioMixInputParameters(track: dest)
                        mix.setVolume(Float(c.volume) / 100, at: at)
                        volume = mix
                    }
                }
            }
            if let v { layers.append((v, parts)) }
            if let volume { audio.append(volume) }
        }
        if comp.duration < time(edit.length) {
            comp.insertEmptyTimeRange(CMTimeRange(start: comp.duration, end: time(edit.length)))
        }
        let item = AVPlayerItem(asset: comp)
        let mix = AVMutableAudioMix()
        mix.inputParameters = audio
        item.audioMix = mix
        let masked = layers.contains { $0.1.contains { $0.0.mask != nil } }
        // A single uniform track can go straight to the display without a
        // compositor. Mixed dimensions and B-roll require explicit instructions.
        let graded = layers.contains { $0.1.contains { !Grade($0.0).plain } }
        if !masked && !graded, let first = layers.first?.1.first?.1, layers.count == 1,
            layers[0].1.allSatisfy({
                $0.1.naturalSize == first.naturalSize && $0.1.preferredTransform == first.preferredTransform
            }),
            layers[0].1.allSatisfy({ $0.0.scale == 100 && ($0.0.x ?? 50) == 50 && ($0.0.y ?? 50) == 50 }),
            sameShape(first, edit.frame)
        {
            layers[0].0.preferredTransform = first.preferredTransform
        } else if !layers.isEmpty {
            let video = AVMutableVideoComposition()
            let frame = edit.frame
            video.renderSize = frame
            video.frameDuration = time(1)
            let edges = Set([0, edit.length] + layers.flatMap { $0.1.flatMap { [$0.0.start, $0.0.end] } })
                .filter { $0 <= edit.length }.sorted()
            // Only this compositor draws masks and colour.
            if masked || graded {
                video.customVideoCompositorClass = MaskCompositor.self
                video.instructions = zip(edges, edges.dropFirst()).map { lo, hi in
                    let showing = layers.compactMap { track, clips -> MaskedStep.Layer? in
                        guard let (clip, src) = clips.first(where: { $0.0.start <= lo && $0.0.end > lo }) else {
                            return nil
                        }
                        let grade = Grade(clip)
                        let colours = grade.plain ? nil : cube(grade)
                        return MaskedStep.Layer(
                            track: track.trackID, clip: clip, turn: src.preferredTransform, size: src.naturalSize,
                            cube: colours)
                    }
                    return MaskedStep(CMTimeRange(start: time(lo), end: time(hi)), showing)
                }
                item.videoComposition = video
                return (item, simplified)
            }
            video.instructions = zip(edges, edges.dropFirst()).map { lo, hi in
                let step = AVMutableVideoCompositionInstruction()
                step.timeRange = CMTimeRange(start: time(lo), end: time(hi))
                step.layerInstructions = layers.reversed().compactMap { track, clips in
                    guard let (clip, src) = clips.first(where: { $0.0.start <= lo && $0.0.end > lo }) else {
                        return nil
                    }
                    let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
                    let rect = CGRect(origin: .zero, size: src.naturalSize).applying(src.preferredTransform)
                    let spot = Placement(rect.size, in: frame, as: clip)
                    let fit = CGAffineTransform(
                        a: spot.k, b: 0, c: 0, d: spot.k,
                        tx: spot.box.minX - spot.cut.x - spot.k * rect.minX,
                        ty: spot.box.minY - spot.cut.y - spot.k * rect.minY)
                    layer.setTransform(src.preferredTransform.concatenating(fit), at: time(lo))
                    // The crop is given in the file's own pixels, before it is turned or scaled.
                    let shown = CGRect(
                        x: rect.minX + spot.cut.x / spot.k, y: rect.minY + spot.cut.y / spot.k,
                        width: spot.box.width / spot.k, height: spot.box.height / spot.k)
                    layer.setCropRectangle(shown.applying(src.preferredTransform.inverted()), at: time(lo))
                    return layer
                }
                return step
            }
            item.videoComposition = video
        }
        return (item, simplified)
    }
}

/// Whether a picture fills the frame as it is, so fit and focus change nothing.
private func sameShape(_ src: AVAssetTrack, _ frame: CGSize) -> Bool {
    let rect = CGRect(origin: .zero, size: src.naturalSize).applying(src.preferredTransform)
    return abs(rect.width / rect.height - frame.width / frame.height) < 0.01
}

final class Monitor: NSView {
    let player = AVPlayer()
    private let screen = AVPlayerLayer()
    private var observer: Any?
    deinit { if let observer { player.removeTimeObserver(observer) } }
    private var generation = 0
    private var pending: Int?
    private var seeking = false
    private(set) var playing = false
    // Negative plays backwards. Only meaningful while playing.
    private(set) var rate: Float = 1
    var cursorFrame = 0, length = 0
    var clicked: () -> Void = {}
    var moved: () -> Void = {}
    var measured: ((Int, Double) -> Void)?
    override init(frame rect: NSRect) {
        super.init(frame: rect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        screen.player = player
        screen.videoGravity = .resizeAspect
        layer?.addSublayer(screen)
        player.automaticallyWaitsToMinimizeStalling = false
        observer = player.addPeriodicTimeObserver(forInterval: time(1), queue: .main) { [weak self] t in
            guard let self, self.playing, !self.seeking, t.seconds.isFinite else { return }
            self.cursorFrame = min(max(0, self.length - 1), max(0, Int(t.seconds * 30)))
            if self.rate < 0 && self.cursorFrame <= 0 { self.pause() }
            // Looping goes round the selection being played, or else the whole video.
            let end = self.stopAt ?? self.length
            if self.rate > 0 && self.cursorFrame >= end - 1 && self.looping {
                let start = self.stopAt == nil ? 0 : self.startAt
                self.cursorFrame = start
                self.pending = start
                self.drain()
            } else if self.rate > 0 && self.cursorFrame >= end - 1 {
                self.pause()
            }
            self.moved()
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    override func mouseDown(with event: NSEvent) { clicked() }
    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        screen.frame = bounds
        CATransaction.commit()
    }
    func load(_ item: AVPlayerItem?, length: Int, at: Int) {
        pause()
        generation += 1
        seeking = false
        pending = nil
        self.length = length
        // Keeps voices at their own pitch when playing fast.
        item?.audioTimePitchAlgorithm = .timeDomain
        player.replaceCurrentItem(with: item)
        cursorFrame = 0
        if item != nil { seek(at) }
    }
    /// Where playing a selection ends.
    private var stopAt: Int?
    private var startAt = 0
    var looping = false
    func play(from: Int, to: Int) {
        seek(from)
        play(at: 1)
        startAt = from
        stopAt = to
    }
    func pause() {
        stopAt = nil
        player.pause()
        playing = false
    }
    func toggle() {
        if playing { pause() } else { play(at: 1) }
    }
    // J and L, as in Final Cut: each press in the same direction doubles the
    // speed, and a press the other way turns round at normal speed.
    func shuttle(_ direction: Float) {
        let again = playing && (rate > 0) == (direction > 0)
        play(at: again ? direction * min(8, abs(rate) * 2) : direction)
    }
    private func play(at speed: Float) {
        guard length > 0 else { return }
        if speed > 0 && cursorFrame >= length - 1 { seek(0) }
        if speed < 0 && cursorFrame <= 0 {
            pause()
            return
        }
        stopAt = nil
        rate = speed
        playing = true
        if !seeking { player.rate = speed }
    }
    func seek(_ target: Int) {
        guard length > 0 else { return }
        if playing { pause() }
        cursorFrame = max(0, min(length - 1, target))
        pending = cursorFrame
        moved()
        drain()
    }
    /// Shows another frame without moving the playhead. Nil goes back to the playhead.
    func skim(_ target: Int?) {
        guard length > 0, !playing else { return }
        pending = max(0, min(length - 1, target ?? cursorFrame))
        drain()
    }
    // At most one decoder request in flight. Mouse events replace stale work.
    private func drain() {
        guard !seeking, let next = pending else { return }
        seeking = true
        pending = nil
        let token = generation
        let began = CACurrentMediaTime()
        player.seek(to: time(next), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] complete in
            DispatchQueue.main.async {
                guard let self, self.generation == token else { return }
                self.seeking = false
                if complete { self.measured?(next, CACurrentMediaTime() - began) }
                if self.pending != nil {
                    self.drain()
                    return
                }
                if self.playing { self.player.rate = self.rate }
            }
        }
    }
}

/// The video's picture for playing full screen.
final class FullScreenView: NSView {
    var clicked: () -> Void = {}
    private let screen = AVPlayerLayer()
    override init(frame rect: NSRect) {
        super.init(frame: rect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        screen.videoGravity = .resizeAspect
        screen.frame = bounds
        layer?.addSublayer(screen)
    }
    required init?(coder: NSCoder) { fatalError() }
    func show(_ player: AVPlayer) { screen.player = player }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { clicked() }
}
