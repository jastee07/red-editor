// Recording a voiceover while the video plays. The engine puts it on the voice track and repairs its
// sound (core/voice.blood): a recording is a file in recordings/ with a note beside it in .red/voice.
import AVFoundation
import AppKit

struct Recording {
  let recorder: AVAudioRecorder, name: String, at: Int
}

extension Editor {
  func toggleRecording() {
    if recording != nil { return stopRecording() }
    guard project != nil, !saving, !chatting else { return }
    switch AVCaptureDevice.authorizationStatus(for: .audio) {
    case .authorized: startRecording()
    case .notDetermined:
      AVCaptureDevice.requestAccess(for: .audio) { [weak self] allowed in
        DispatchQueue.main.async { if allowed { self?.startRecording() } }
      }
    default:
      report(problem("Red may not use the microphone. Allow it in System Settings, Privacy & Security, Microphone."))
    }
  }

  /// A name no recording has used, such as "Voice 3".
  func recordingName(_ root: URL) -> String {
    var n = 1
    while FileManager.default.fileExists(atPath: root.appendingPathComponent("recordings/Voice \(n).wav").path)
      || FileManager.default.fileExists(atPath: root.appendingPathComponent(".red/voice/Voice \(n).json").path)
    {
      n += 1
    }
    return "Voice \(n)"
  }

  private func startRecording() {
    guard let root, let project, recording == nil else { return }
    let name = recordingName(root)
    let folder = root.appendingPathComponent("recordings")
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let recorder = try AVAudioRecorder(
        url: folder.appendingPathComponent("\(name).wav"),
        settings: [
          AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1,
          AVLinearPCMBitDepthKey: 16,
        ])
      // With the playhead at the end there is nothing to talk over: start from the top.
      let length = project.edit.length
      let at = length > 0 && program.cursorFrame >= length - 1 ? 0 : program.cursorFrame
      guard recorder.record() else { throw problem("The microphone did not start.") }
      recording = Recording(recorder: recorder, name: name, at: at)
      // The speakers would be recorded too.
      program.player.isMuted = true
      jump(false, at)
      if length > 0 && !program.playing { togglePlayback() }
      say("Recording. Press Stop recording when you are done.")
      recordingChanged()
    } catch { report(error) }
  }

  func stopRecording(keep: Bool = true) {
    guard let take = recording else { return }
    recording = nil
    let long = Int((take.recorder.currentTime * 30).rounded())
    take.recorder.stop()
    program.pause()
    program.player.isMuted = false
    recordingChanged()
    if !keep || long < 1 {
      take.recorder.deleteRecording()
      say("")
      return
    }
    land(take.name, at: take.at, frames: long)
  }

  /// Puts a finished recording on the timeline.
  func land(_ name: String, at: Int, frames: Int) {
    guard let root else { return }
    do {
      let folder = root.appendingPathComponent(".red/voice")
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let note: Object = ["file": "\(name).wav", "at": at, "from": 0, "long": frames]
      try JSONSerialization.data(withJSONObject: note).write(to: folder.appendingPathComponent("\(name).json"))
      work("Saving your voice…", success: "Your voice is on the Voice track. Undo takes it off.") { root in
        try run(engine, ["take", root.path, name])
      }
    } catch { report(error) }
  }
}
