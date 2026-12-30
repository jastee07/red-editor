# Red Cuts on Intel macOS

The Swift cutting workspace uses AVFoundation for playback and calls the bundled Red engine for project changes, history and final export. Changes are revision checked. The original project still contains source paths and 30 fps edit times. The source viewer keeps its own playhead. A new seek replaces pending work while a single seek is in flight.

## Versions

The menu beside the project name shows which version is open and switches between them. New version (Command-D) copies the open one and opens the copy. Each version has its own undo history, and they all share the footage. These are the same versions as in the full editor. **Compare versions** (in that menu, or the Version menu at the top of the screen) plays another version in the left viewer, starting at the timeline's moment. Mark a stretch with I and O, then E appends it to the open version or W inserts it at the playhead, with the layers and titles over it. Music is not copied. Your editor can read any version and copy stretches the same way. Renaming and deleting are not supported yet. Switching is refused if it would change a protected range.

## Start screen, next step and shortcuts

With no video open the window offers a new one (16:9, 9:16 or 1:1), a folder, or a recent one. The footer's next step is worked out from the video each time and is not saved. Shortcuts are kept in `~/.red/settings.json` under `keys`, in the format of `core/keymap.blood`. Command names starting with `Cuts` are only used here, and the full editor leaves them alone.

## Views, tabs and menus

The switcher at the top moves between **Edit**, **Color** and **Sound** (⌘1, ⌘2, ⌘3). They share the video, the timeline and the playhead. Color and Sound show the video large with the settings of the selected clip, or of the one at the playhead. Each change is one Undo. The preview shows the colour as the export will. Fades, noise, voice, bass and treble are only heard in the export.

Above the footage, **Footage** lists pictures, **Graphics** puts words and motion graphics at the playhead, and **Sounds** lists sound files. **View ▸ Transcript** lists what is said, and **Help ▸ Editing Dictionary** opens the words of editing in a window of their own. What is used now and then, such as masks, new tracks, speed and pause removal, is in the menu bar.

Photos sit with the footage and go in for five seconds. **Record voiceover** (in the Sound view) records while the video plays with its speakers muted, then puts your voice on the Voice track. A motion graphic's words and numbers are changed with **Adjust**. **Clip** also has a zoom at the playhead and steadying, and **File ▸ Find Moved Files…** reconnects footage that was moved.

## Titles, captions, sound and fixes

- The **Graphics** tab and the **Text** menu add a title, hook, name label or caption at the playhead, or caption everything that is said. The viewer draws the words as it plays. Motion graphics show only in the export.
- **Adjust** (or double-click a clip) changes the words, style, position and size, or a clip's framing, speed, dissolve, volume and fades, and separates its sound.
- **Fix ▾** removes pauses or ums, improves sound or colour on the selected clip (or all), and checks the video for gaps, missing files and badly placed words.
- **View ▸ Transcript** lists what is said. Click a line to go there; right-click to cut it.

Captions, the transcript and pause removal listen with `whisper-cli`. Exporting words needs an ffmpeg that has `drawtext` (ffmpeg-full).

## Footage from other tools

A video, sound or picture saved into the open project's `footage/` folder is added by itself once it has stopped growing. Edits made to the project by another tool, such as Codex or Claude through `red mcp`, show as soon as playback is paused.

## Chat

Chat (Command-K) opens a panel on the right. It is hidden until asked for. Pick the AI (Claude Code, Codex, Gemini or a local model) and its model from the menu at the top of the panel. It sends each message through `red chat`. The AI is told where the playhead is, which clip is selected, the names of the versions and what is marked in a version shown on the left, so pieces of several can be asked for by name. Edits appear as they are made. Switching versions or projects waits until it has finished or been stopped. Drawing on the picture, dictation and Ask and Suggest modes are not in Cuts.

## Local test build

The tested bundle uses the existing Intel engine from the original Mac app (project schema 9). The checkout also supports packaging a freshly compiled Blood engine. This Mac has no native Blood toolchain. The full editor and the dual-viewer workspace use separate preview implementations. Proxy acceleration applies to Cuts.

Homebrew's Intel build of ffmpeg-full encountered a 404 for the OpenJPH patch. The local bundle uses an FFmpeg 9.1 build from the Homebrew source archive with libass, FreeType, HarfBuzz, FriBidi, fontconfig, zimg, vid.stab, x264, x265, libvpx, LAME and Opus enabled. FFmpeg networking was disabled. The package embeds ffmpeg and ffprobe from bin, and libvidstab.1.2.dylib and libzimg.2.dylib from lib. Their load paths are adjusted during signing. Other linked libraries come from this Mac's Homebrew installation. Treat this build as local to this machine.

## Repeat the native check

Use a test project with cached 720p proxies and at least 16 seconds of uninterrupted video on Main. Compile into a separate staging folder with copies of the app helpers. Do not modify a signed bundle.

```sh
app="Red Cuts.app"
stage=$(mktemp -d)
mkdir -p "$stage/MacOS" "$stage/Resources"
cp "$app/Contents/MacOS/red-engine" "$stage/MacOS/"
cp app/mac/proxy.sh "$stage/Resources/"
swiftc -swift-version 5 app/mac/Cuts/{Chat,Compositor,Dictionary,Editor,Grade,Guide,Handles,Inspector,Keymap,Masking,Menus,Panels,Playback,Project,Shortcuts,Stills,TimelineModel,Titles,Tools,Transcript,Views,Voice,Welcome}.swift tools/test_mac_cuts.swift -o "$stage/MacOS/test-cuts"
PATH="$app/Contents/Helpers:$PATH" "$stage/MacOS/test-cuts" "$project"
swiftc -D LAYOUT_TEST -swift-version 5 app/mac/Cuts/*.swift -o "$stage/MacOS/test-startup"
"$stage/MacOS/test-startup" "$project"
```

The default native test uses disposable history for range edits and reads the specified project for playback. Each of 32 seeks per viewer waits for a decoded pixel buffer within 50 ms of the requested media timestamp. A separate burst checks that the last request wins. Playback is muted. Frame gaps measure AVPlayer video output observed by a polling loop, excluding the first 500 ms for the steady column. They do not measure screen presentation or speaker sync.

| Test | Median seek | p95 seek | Worst seek | Worst steady gap |
| --- | ---: | ---: | ---: | ---: |
| Camera | 9.4 ms | 16.1 ms | 281.3 ms | 44.9 ms |
| Edited recording | 9.5 ms | 14.0 ms | 35.0 ms | 44.6 ms |
| Three-clip timeline | 11.0 ms | 16.7 ms | 62.2 ms | 45.2 ms |

Both source clips were UHD H.264 at 24000/1001 fps. The source checks returned 96 frames over four seconds each. The timeline returned 362 frame observations over 15 seconds with cuts at six and twelve seconds. A 20-second export had 600 frames at 1920×1080 and a 20-second AAC stream. Offscreen startup and layout passed. Live tests on this Mac scrubbed both sources and the timeline in both directions. I and O selected frames 7113 through 7172 inclusive. A filmstrip drop on Main at frame 180 and a Drag range drop on B-roll at frame 85 each saved the expected source offset and 60-frame duration. Playback advanced across both cuts. Releasing outside the lanes cancelled the drag. Dragging from the narrow yellow selection also inserted two seconds. Undo restored the trial timeline.


## Full camera clip test

Use a project with one untrimmed, normal-speed camera clip on Main and cached proxies. Both options open the project in an offscreen editor, inspect each loaded composition and check that its video segments refer to the expected proxy and audio segments refer to the original. Both mute playback. On this Mac the tests require access to the macOS media services. Run these commands with the staged helper above.

```sh
"$stage/MacOS/test-cuts" "$project" --scrub
"$stage/MacOS/test-cuts" "$project" --full-playback
```

The scrub check requests 100 scattered frames in each viewer, then sweeps the whole clip six times in alternating directions at 120 requests per second. It measures the time from the last request to a decoded frame within 50 ms of the requested timestamp. Intermediate requests can be superseded. The full playback check runs in real time and reports cumulative frame counts and gaps. Polling AVPlayer output can miss frames and does not measure display refresh or audio sync.

The 16 min 47 s camera clip contained 24,156 video packets. All proxy presentation timestamps matched the source. Removing the extra BGRA output and thumbnail conversion and updating just the moving viewer reduced median seek times from about 29 ms to under 7 ms on this Mac.

| Viewer | First jump including setup | Median jump | 95th percentile | Longest wait after a sweep |
| --- | ---: | ---: | ---: | ---: |
| Source | 351 ms | 6.7 ms | 34.0 ms | 11.5 ms |
| Timeline | 115 ms | 6.6 ms | 16.0 ms | 11.6 ms |
