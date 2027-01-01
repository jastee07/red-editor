# Red

A video editor for people who don't edit. You talk to an agent, it does the cutting. You both work on the same timeline.

- **Talk.** Say what you want: "Make a first cut from my footage", "Take out the pauses and add captions".
- **Point and say.** Press Highlight, drag over part of the timeline, and say "add a jump cut here" or "make this warmer". Only that part changes, the change is marked, and one Undo takes it back.
- **Speak.** Press Speak, say it, press Done. Your words appear in the chat box, so you can fix them before you send.
- **Learn the words.** The Words tab explains more than 60 editing words, each with a small moving example and a request you can use. Search in your own words: "too orange" finds white balance.
- **Comment.** Stop the video where something is off and pin a comment there. It stays with that moment when the edit changes. Collect a few, then send them together.
- **Draw.** Press Draw and mark the picture. The agent sees the frame with your marks on it.
- **Edit by transcript.** Search the spoken words, select a passage and delete it from the video.
- **Edit yourself, if you like.** Drag clips and their edges, split, delete. Every change can be undone, yours and the agent's.
- **Cut by reading.** The Script tab shows what is said. Strike out words and that part of the video goes. One button takes out the ums and long pauses.
- **Fix the sound.** Click a clip and press Fix the sound: less background noise, a clearer voice, and every voice at about the same loudness. Exports are set to the loudness YouTube, Instagram and TikTok play at.
- **Fix the colour.** Fix the colour corrects dark, flat or tinted shots. Sliders do the rest, and the agent can match one shot to another.
- **Record your voice.** Open Record voiceover to choose a microphone and record over playback. Your editor can write the lines, and each one shows at its moment. Try as often as you like and pick the best take.
- **Versions.** Make a reel from a finished video, or try an idea, without touching the original.
- **Your style.** Red remembers your fonts, colours, captions, logo, music level and pace, and starts every new video with them.
- **Motion graphics.** Counting numbers, name tags, charts, lists, titles, arrows. Ask for one, or add one from the Graphics tab. Save the ones you like and use them in every video.
- **Layers.** Text, graphics, b-roll, main footage and music each have their own tracks.
- **Shapes.** YouTube (16:9), Reel (9:16, also for Shorts and TikTok), Square (1:1) and Portrait (4:5). Switch at any time. Footage keeps its proportions: click a clip and choose to crop it to fill the frame (the default), or show all of it with black bars or a blurred background. Text wraps to fit; ask the agent to check the framing.

Red is a native app written in [Blood](https://github.com/anomalyco/blood), with its own window and no web browser inside. ffmpeg makes the pictures and the sound. The agent is your choice of [Claude Code](https://code.claude.com/docs), [Codex](https://github.com/openai/codex), [Gemini CLI](https://github.com/google-gemini/gemini-cli) or a local model through [Ollama](https://ollama.com), using your own sign-in.

> Blood is an early pre-alpha language, so expect rough edges. Red never changes your original files.

## Set up on a Mac

You need macOS 15 or newer on Apple Silicon, and [Homebrew](https://brew.sh). For Intel Macs, download the red-macos-x64 artifact from a successful GitHub Actions build and unzip Red.app.

```sh
xcode-select --install
brew install ffmpeg-full
export PATH="$(brew --prefix ffmpeg-full)/bin:$PATH"

curl -fsSLO https://github.com/anomalyco/blood/raw/HEAD/tools/install/install.sh && sh install.sh
export PATH="$HOME/.blood/bin:$PATH"

git clone https://github.com/jastee07/red-editor && cd red-editor
blood build red.main -o red
./red doctor
```

`red doctor` says what is still missing and how to get it. You need Claude Code, signed in. Captions, and cutting by what is said, also need speech recognition, and so does Speak: `brew install whisper-cpp` and the model that `red doctor` names.

## Set up on Linux

You need Clang 16 or newer, ffmpeg, Claude Code, a Vulkan driver, and [wgpu-native](https://github.com/gfx-rs/wgpu-native/releases) with its headers in `/usr/local/include/webgpu` and its library in `/usr/local/lib`. Then run `tools/build-linux.sh`, which explains why Linux needs its own script.

### Codex Cloud on Debian 13 x86_64

From a Red checkout, run the setup once per fresh workspace. It installs Blood 0.0.26, downloads the native and virtual X11 test dependencies into `build/cloud` and verifies the Blood package lock. It uses the FFmpeg and Python already available on the Cloud image.

```sh
tools/setup-cloud.sh
tools/cloud-run.sh blood check
tools/cloud-run.sh blood test core
tools/cloud-run.sh tools/build-linux.sh
tools/cloud-run.sh ./red doctor
```

Use `tools/cloud-run.sh` for commands that need Blood or the Linux desktop build. For a CLI-only build, run `tools/cloud-run.sh blood build red.cli.main -o build/red-cli`.

## Red Cuts on Mac

Open the packaged Mac app to use two viewers: your footage on the left, your video on the right. With no video open, Red Cuts shows a start screen: pick a shape, press **New video…**, or open a recent one. **Videos** at the top brings the start screen back. The app remembers the last project.

The line at the bottom says what to do next: add footage, build, tighten, finish. It locks nothing, and **Hide** puts it away (View ▸ Show or Hide Next Step brings it back).

Keys are not printed in the window. Point at a button to see its key, or open **Red Cuts ▸ Keyboard Shortcuts…** (Command-,) to see them all and change them. Changes are shared with the full editor.

- Move or drag sideways across the filmstrip or source ruler to skim, even inside a marked range. Hold Option to suppress hover skimming. Scroll over a viewer ruler for small adjustments.
- Press **I** and **O** (or **Mark start** and **Mark end**) to include the first and last frames. **X** or **Whole clip** clears the marks. Each source keeps its marks during the session. Time displays use minutes, seconds and frames on Red’s 30 fps edit clock.
- The timeline stacks as the picture does: titles and layers above Main, sound below. **Clip ▸ Add Picture Layer** or **Add Sound Track** adds an empty one. **Delete** (or the Delete key) removes the selected clip, closing the gap on Main.
- Drag a clip along its track or onto another layer, and drag either edge to trim it. Trimming Main closes the gap on every track but music. Layers stay with the Main clip they start over when you move it, and dragging a Main clip onto another changes their order. Escape cancels a drag. Titles and graphics show on the timeline; words show in the viewer and motion graphics in the export.
- Select a clip, then drag its picture in the timeline viewer to place it, or drag the yellow corner to resize it.
- With a picture clip selected, **Clip ▸ Mask** puts a rectangle, ellipse or drawn mask on the selected clip, to show only that part or to blur it. Drag its points in the viewer. **Add a mask key here** makes it move: after that, each change at another moment is a new key. **Wipe in** is a ready-made one.
- For a title behind a person, choose **Copy to a layer above the titles** and draw a mask around them. Red does not find the outline for you. Check the result in the export.
- Drag down from the filmstrip or yellow selection to a lane. You can also drag the filename. Release outside a lane to cancel. **Add to video** (**E**) appends to Main, or to Music for a sound. **Insert at playhead** (**W**) inserts at the timeline playhead and shifts later edits. Use a free space for B-roll or audio.
- The timeline works from Final Cut Pro's keys. **Skimming** (**S**) shows the frame under the pointer without moving the playhead, and the keys below act there. Otherwise they act at the playhead. The **Trim** tool rolls an edit or slips a clip. **Delete** removes a marked range and closes up; **Shift+Delete** leaves a gap. Clips show their footage and the shape of their sound: drag the yellow line to set the volume, and the round handles to fade. Pinch to zoom.

  | To do this | Press |
  | --- | --- |
  | Select, Trim, Blade and Range tools | A, T, B, R |
  | Mark a range on the timeline, mark the clip here | I and O, X |
  | Clear the range, play the selection | Option+X, / |
  | Select more clips, every clip | Cmd-click or drag a box, Cmd+A |
  | Show or hide the inspector | Cmd+4 |
  | Blade at the playhead, blade every track | Cmd+B, Cmd+Shift+B |
  | Trim the start or end to the playhead | Option+[ or Option+] |
  | Connect over the video, insert, append, overwrite | Q, W, E, D |
  | Delete and close the gap, replace with a gap | Delete, Shift+Delete |
  | Nudge the selected clip one frame | , or . |
  | Insert a three-second gap, extend the edit to the playhead | Option+W, Shift+X |
  | Volume up or down, copy a clip by dragging | Control+= or Control+-, Option-drag |
  | Add a title, detach the sound, paste effects | Control+T, Control+Shift+S, Option+Cmd+V |
  | Go to the marked start or end | Shift+I, Shift+O |
  | Previous or next marker, loop playback, deselect all | Control+; or Control+', Cmd+L, Cmd+Shift+A |
  | Play full screen, move to a typed time, change a clip's length | Cmd+Shift+F, Control+P, Control+D |
  | Step one frame at a time, or slowly | Hold K and press J or L |
  | Timeline index of clips and markers | Cmd+Shift+2 |
  | Turn a clip off or on, solo the selection | V, Option+S |
  | Favorite, unrate or reject footage | F, U, Delete on the footage |
  | Hide rejected footage, show favorites only | Control+H, Control+F |
  | Keywords on footage (the search box finds them) | Command+Shift+K |
  | Freeze frame at the playhead, back to normal speed | Option+F, Shift+N |
  | New compound clip, break it apart (double-click opens it) | Option+G, Command+Shift+G |
  | Position tool (move and leave a gap), trim to the range | P, Option+\ |

  The **Graphics** tab holds titles, transitions and motion graphics: click one to add it at the playhead, or drag it onto the timeline.

  Open **Index** or choose **View ▸ Timeline Index** to browse the current edit beside the timeline. Filter to **Clips** or **Markers**, and search by clip name, track, or timecode. Click a result to jump there and select its clip. The list also updates when an MCP edit reaches the timeline.

  Right-click the timeline for the same edits as a menu.
  | Copy, cut, paste at the playhead | Cmd+C, Cmd+X, Cmd+V |
  | Select the clip here, add or remove a marker | C, M |
  | Cross dissolve | Cmd+T |
  | Previous or next edit, start, end | Up, Down, Home, End |
  | Snapping, zoom to fit | N, Shift+Z |

- Click either viewer or press Tab to switch focus. Space plays or pauses at normal speed. **L** plays, and each further press goes to 2×, 4× and 8×. **J** does the same backwards, and **K** stops. Voices keep their pitch. Left and Right step one frame, Shift steps ten. Click or drag on the lower timeline to seek. Use + and − to zoom.
- Cuts previews basic video cuts, B-roll, track audio, titles, the project's shape and each clip's crop or bars. It does not reproduce every effect. Export uses the Red engine and original paths.

The viewer headers show which video is loaded. **Proxy** means every video segment uses a proxy. **Mixed** means the timeline combines proxy and original video. **Original** means the viewer uses source video.

SDR footage above 1280×720 gets a local video-only H.264 proxy in `~/Library/Caches/Red/Proxies`. Source audio stays on its original clock. The app keeps using originals while encoding and switches when paused. If validation fails, it keeps the original. Quit Red before clearing this cache. Red rebuilds missing proxies.

Build the Mac bundle with `app/mac/bundle_macos.sh ./red Red.app`. Use `Red.app/Contents/MacOS/red cuts FOLDER` for the two viewers and `Red.app/Contents/MacOS/red FOLDER` for the full editor. The regular build finds Homebrew tools on the Mac. The optional local packaging setting `RED_FFMPEG_PREFIX` expects the custom FFmpeg layout described in [the Mac test notes](docs/mac-cuts.md).

## Make a video

```sh
./red                          # start screen: resume, new or older video
./red "$HOME/Red/Bread reel"   # opens or starts another one
```

1. Choose **Projects** to create a video, resume a recent one or open a project folder. Choose **Import media…** or put files in the project's `footage` folder. In **Footage**, press **Add to timeline** or **Add to end** for each clip in order. **Analyze footage** is optional.
2. Say what you are making, who it is for and how long it should be.
3. Watch it. Comment and draw where you want changes, then send.
4. Press **Export**. The finished video goes in the project's `exports` folder.

### Drag footage to a track

Drag a thumbnail or filename from **Footage** to a timeline track. The outline shows where the clip will land. Video and photos go on **Main** or **B-roll**, and audio goes on an audio track. Drop on occupied **Main** footage to insert and shift later edits, leaving music in place. Other tracks require free space. Release outside the tracks to cancel. Undo reverses a drop in one step.

### A repeatable order to work in

The step bar above the video names four steps and moves on by itself as the video does. It locks and hides nothing, and **Hide** puts it away. Press a step to look at it.

| Step | It moves on when |
| --- | --- |
| 1. Add footage | something is imported |
| 2. Build | a clip is on the main track |
| 3. Tighten | a layer, title or sound is added |
| 4. Finish | |

Less used buttons are put away. **More** in the side panel shows Graphics, Script, Style, Words, sessions, the AI choice and the Ask and Suggest modes. **More tools** above the timeline shows trimming, transitions, extra tracks, markers, snapping and sound effects.

**Check video**, in the last step, lists black gaps, missing files, cut-off words and text that runs off the edge, each with a button that takes you there.

### Pick the part you want first

Press **View** beside a file in **Footage** to open it next to your video. Play it with Space, mark where the part starts with **I** and ends with **O**, then:

- **Add to end** (E) puts it after the last clip.
- **Insert** (W) puts it at the playhead and pushes the rest later.
- **Layer** (Q) puts it over the video there, for B-roll or a sound.
- D writes over the main track from the playhead, and nothing moves.

The transport keys follow whichever viewer you used last. Click the timeline to move the video's playhead, then press W or Q.

### Keyboard shortcuts

Click the timeline or preview to focus the editor. While typing, spaces and letters stay in the text field.

| To do this | Press |
| --- | --- |
| Play or pause, returning to normal speed on resume | Space |
| Stop | K |
| Play, then speed up the preview without changing the export | L for 1×, 2×, 4×, then 8× |
| Jump back a second | J |
| Select, Trim, Position tools | A, T, P |
| Cancel a timeline drag | Escape |
| Select the clip at the playhead, preferring Main | C |
| Select all timeline clips or clear the selection | Cmd+A or Cmd+Shift+A (Ctrl on Linux) |
| Cut selected clips to paste elsewhere | Cmd+X (Ctrl+X on Linux) |
| Toggle timeline skimming | S |
| Split the selected clip or main video | Cmd+B (Ctrl+B on Linux) |
| Blade all tracks at the playhead in one undo step | Cmd+Shift+B (Ctrl+Shift+B on Linux) |
| Disable or enable selected clips in place | V |
| Insert a three-second gap at the playhead | Option+W (Alt+W on Linux) |
| Delete selected clips and keep later clips in place | Shift+Delete |
| Jump to the previous or next video cut | Up or Down |
| Move one frame | Left or Right |
| Move one second | Shift + Left or Right |
| Jump to the first or last frame | Home or End |
| Draw a note | Shift+D |
| Highlight part of the timeline | H |
| Remove the selected clips | Delete |
| Trim the start or end of a clip to the playhead | Option+[ or Option+] (Alt on Linux) |
| Copy, paste at the playhead, duplicate | Cmd+C, Cmd+V, Option+D |
| Add a title at the playhead | Option+T (Alt on Linux) |
| Blend with the clip before | Cmd+T |
| Separate a clip's sound | Option+Shift+S |
| Set or clear a marker | M |
| Snapping on or off | N |
| Undo or redo | Cmd+Z or Cmd+Shift+Z (Ctrl on Linux) |
| Mark the start or end in the source viewer | I or O; Option+X clears both |
| Add to end, insert, layer, write over | E, W, Q, D |
| Import media | Cmd+I |
| Export | Cmd+E |
| Zoom the timeline in, out, or show all of it | Cmd+= , Cmd+- , Shift+Z |

These follow Final Cut Pro. To change them, press **Shortcuts** above the picture, click a key and press the new one. A key already in use moves to the new command, and Red says which one lost it. **Reset to default** puts every shortcut back. J jumps back; it does not play in reverse.

Open **Appearance** above the timeline to choose Compact, Standard or Large clip heights and toggle filmstrips or audio waveforms. Filmstrips load while paused and follow the visible source frames as you trim and zoom. These window settings leave the project and exported video unchanged.

Turn on **Skim** and move across the paused timeline to preview the frame at the red line. Leaving the timeline or holding Option (Alt on Linux) while moving restores the playhead preview. Split, Blade All, marker, select clip, trim and insert gap use the skimmed frame. Space plays from there.

Click the tool name beside the timeline ruler to cycle through **Select**, **Trim** and **Position**. In Select, drag past another Main clip’s midpoint to reorder it. Layers that start over a clip travel with it. Music stays put. Drag an edge to ripple trim Main. In Trim, drag a join to roll the cut or drag inside a clip to slip its source without changing its timing. In Position, dragging a Main clip leaves a gap and overwrites footage at the destination. Press Escape before releasing to cancel.

Cmd-click (Ctrl-click on Linux) picks more than one clip. **Cut** removes the selection in one undo step and closes gaps on Main. Move the playhead and press **Paste** to place the clips together with their relative timing intact. Both buttons appear above the timeline when available.

**Add title** is beside them, with the rest under **More tools**. A selected clip's panel has fades, speed and **Separate the sound**. A speed change on the main track keeps the later clips joined.

**Marker** puts a flag on the ruler to come back to. Markers move with the footage around them, dragged clips snap to them, and Up and Down stop at them. **Snapping** turns the snapping of dragged clips off and on. **Sound effects** lays a whoosh, pop, ding, click, thud or riser at the playhead; Red makes them itself.

**Keep for other videos**, in a selected clip's panel, saves an intro, outro or song with its settings in `~/.red/kit`. It is then listed under **Footage** in every video. Saved graphics already work this way for title styles.

Up and Down stop at both edges of gaps and B-roll clips. They skip hidden video tracks, captions and music.

## Choosing the AI

Pick **Claude**, **Codex**, **Gemini** or **Local** on the start screen or under the chat. Red remembers the choice. Each needs its program installed and signed in:

| Choice | Install | Sign in |
| --- | --- | --- |
| Claude | [Claude Code](https://code.claude.com/docs/en/setup) | run `claude` once |
| Codex | `brew install codex` | run `codex` once |
| Gemini | `brew install gemini-cli` | run `gemini` once |
| Local | `brew install ollama codex` | `ollama pull` a model that can use tools |

The editor can change your video only through Red's tools. Claude has no other tools. Codex and Gemini run with their shell turned off and file changes refused. A local model needs a large context window (set `OLLAMA_CONTEXT_LENGTH=32000` before starting Ollama), must see images to check its own work, and is slow on an Intel Mac. Switching the AI starts a fresh provider conversation. Messages remain visible in Red.

### Choose how Talk can help

- **Ask** answers questions using project inspection tools. It cannot save proposals or change the cut. For a standalone inspection server use `red ask FOLDER`.
- **Suggest** needs a selected clip, timeline highlight or attached transcript passage. Click the option count to cycle between one and three. Ask for alternatives, then open **Choices**. Preview each version, play the original or go back to Talk to leave the cut unchanged. **Apply** becomes available after selecting a preview. Undo restores the previous cut.
- **Edit** starts selected and allows direct edits with the existing protections.

Ask and Suggest start fresh provider conversations. They include your session brief, active guidance and current request context. They leave the Edit conversation available for later. Both modes work with Claude, Codex and Ollama. Gemini uses shared tool settings and requires Edit mode.

Suggest allows project-wide inspection through `look` and `transcript`. The selection limits changes. A transcript passage targets the tracks containing its words. Include whole clips in your selection because crossing a boundary or shifting material outside it will be refused. Choices shows options for the current version and revision. Preview shows the affected tracks, clip counts and total duration before and after the edit. **Hide** sets an option aside until you restore it with **Show hidden** or reopen Choices. Each preview plays the selected passage with up to one second on either side.

### Refine a choice

Open **Choices**, preview an option and click **Refine**. Talk returns to Suggest with the option attached. Describe what to change, choose the number of variations and send. The next request uses the preview’s original track ranges and transcript permissions. It includes the selected option’s actions within the usual context budget. Use **Sessions → Review added context** to inspect them before sending.

The new alternatives appear alongside the earlier options. The working cut stays unchanged until you choose **Apply**. To cancel a refinement, click **Remove** in Talk. This keeps your draft.

### Agent settings

In the full editor, select a provider under **Talk**, then open **Agent**. For Claude, Codex or Gemini, enter a model ID supported by your CLI or leave it blank for the provider default. Choose installed Ollama models directly under Talk. Red remembers the last model for each provider. Installation hints are based on executables found when opening the project. Sign-in and model eligibility are checked by the provider when it runs.

Choose **General** for no preset, or edit the instructions for Story, Pacing, Sound or Creative. The selected preset and preferences apply across projects on this device. Project instructions stay in `.red/editorial.json` and take priority over the shared preferences and preset. Clear a field and save to remove it. Nothing is learned from edits automatically.

**Save settings** is explicit. The active guidance goes to the selected provider with each request and counts toward Red's context limit. A different model or guidance starts a fresh provider conversation. The local chat and session brief remain available. Presets do not change tool permissions or remove timeline protections.

### Usage

**Talk → Agent** shows session and project totals. Each completed attempt, including failed starts, retries and cancellations, adds a record in `.red/usage.json`. The log contains the session number, provider, requested model ID (blank for provider default), elapsed milliseconds, status and any reported token counts or USD cost. It omits prompts, responses, media paths and provider session IDs.

The five most recent attempts in this session appear newest first. A dash marks an unreported token count. A reported zero stays visible. Incomplete attempts lack at least one of the two counts.

Tokens reflect the provider's input and output fields. Cache and reasoning accounting can differ between providers. Costs include only reported amounts, with coverage shown next to the total. Missing prices are unavailable, including for local models. No cost is inferred from the token count. The display is not a billing statement.

On Linux, `tools/cloud-run.sh python3 tools/test_agent_controls.py "$PWD/red"` drives the window on an isolated virtual display using a local Claude fixture.

### Editing sessions

In the full editor, open **Talk** and click **Sessions · Main**. Type a name such as “Opening ideas” and choose **New session**. Click a saved session to return to it. Use **Rename** to change its name. Switch away before archiving a session. **Restore** makes it available again.

Each session has its own messages and remembers the last provider conversation. The timeline, pinned comments, drawings and comment replies are shared. Switching sessions does not undo edits or create another cut. Finish or stop the current request and send or clear any draft before switching. The active session is shared across windows for the project. Creating or renaming sessions upgrades `.red/talk.json` to format 12. Older builds cannot open that chat history. The timeline format stays unchanged.

To explore another direction, enter a new session name and click **Branch**. The new session copies your local messages and saved brief. It starts a fresh provider conversation and sends only the brief and normal request context. Comments on the timeline remain shared. Branching a chat keeps the same video timeline. Use **New version** to branch the cut itself.

### Compact a conversation

In **Talk → Sessions**, write the decisions you want to carry forward, then click **Compact session**. For example, enter “Keep the closing shot and the original voiceover.” Red saves your messages locally and starts a fresh provider conversation on the next request. The brief travels with this session when you change providers. Leave the field empty and compact to clear the brief. This does not delete history stored by your provider or change timeline protections. Compacting upgrades the chat file to format 13. Older builds cannot read it.

In **Talk → Sessions**, choose **Review added context** to see the text Red will append, whether the provider conversation will resume and what the agent can do. Clear a selection, drawing or transcript attachment here to see the change before sending. The display counts the bytes Red adds to the next message for the saved brief, selection, playhead, drawing reference and attached transcript. Red limits that text to 8,192 bytes, including up to 1,200 bytes for the brief. This excludes your typed message, provider history, tool definitions and tool results. Large passages use exact word numbers and transcript pages. If a selection still exceeds the limit, Red keeps the draft and asks you to narrow the selection.

### Save sections of the current cut

Select a clip or highlight a timeline range, open **Talk → Sessions** and give it a section name. Click **Save section**. Select a saved name to return to that range and its tracks. This preserves your draft and moves the playhead without asking the agent to do anything.

To work on separated passages together, choose **Suggest** before opening Sessions. Click **Include** next to each saved section, then return to Talk. This replaces the current timeline selection for one request. **Review added context** shows the exact frame and track limits. The agent can inspect the project, but a proposal that also changes a gap between sections is rejected. Use **Remove** on one name or **Clear** on the group to change your selection.

Section names and boundaries live in `.red/sections.json` and are shared across sessions. They apply only to the current version and revision. After an edit, Undo or a version change, select the passages again.

On Linux, `tools/cloud-run.sh python3 tools/test_saved_sections.py "$PWD/red"` checks the opening and ending of a sample cut through the window and verifies the tool permissions sent to a local provider fixture. Add `--codex` with Python 3.11 or newer to validate the launch flags against the installed Codex CLI offline.

### Try alternatives without changing the cut

Use `red propose FOLDER SCOPE` as the command for a separate MCP server. Pass SCOPE as one JSON argument. Read the current `version` and `revision` from `.red/project.json`. This example permits changes to the first second of the Text track and to seconds four through six of Main.

```json
{"version":1,"revision":7,"windows":[{"track":3,"from":0,"to":30},{"track":1,"from":120,"to":180}]}
```

Frame numbers start at zero and exclude the end frame. Use track IDs, not row numbers. Select whole clips. An edit that changes a clip crossing a boundary, ripples other clips outside the windows, changes track settings or touches a protected range is refused.

The agent can use `look` to see the project overview, including timeline text, media names and comments. Add `"transcript":true` to allow the transcript tool across the project. To keep this workflow proposal-only, give the agent just this server with no shell, file writes or regular Red MCP connection. Talk in Edit mode and `red mcp` retain their usual editing permissions.

Ask for three openings. The agent can dry-run each action list with `plan_edit` and save it with `propose_edit`, using a distinct summary for each. Each completed proposal survives a stopped agent in `.red/proposals.json`. The original timeline and undo history stay untouched.

- `red proposals FOLDER` lists the saved proposals in ID order, starting at 1.
- `red proposals FOLDER 2` shows the duration, warnings and affected clips.
- `red proposals FOLDER 2 preview.mp4` renders the entire alternative to a new file.
- `red proposals FOLDER 2 apply` applies it as one undoable change. Editing or switching versions invalidates proposals from the old revision, even after undo.

#### Compare openings offline

Run `python3 tools/compare_proposals.py ./red FOLDER review.html 1 2 3` with FFmpeg installed. Open the resulting file in a browser. Pick an option during playback to keep the same timeline position, or use **Play from start** to hear the transition again. The page is read-only. Return to Red to apply the saved ID.

Choose proposals from the same selection and revision. The page includes the original and each alternative from the earliest selected frame through the last, plus two seconds on either side where available. Set `--handles 4` for four seconds. For disjoint selections, the intervening material is included. The page embeds video and audio, so check the contents before sharing it. The script temporarily renders each full cut in turn and needs space for one full MP4 plus the excerpts.

## Motion graphics

Tell the agent what you want to see: "Count up to 12,000 when I say it", "Draw an arrow from the oven to the bread". It designs the graphic, times it to your words and puts it on the timeline.

Or do it yourself in the **Graphics** tab. **Add** puts a graphic at the playhead. Click it on the timeline to change its words, numbers and colours, then press **Apply**. Red includes nine templates. Try Lower third, Wipe lower third, Big number, Title card, Quote, List, Bars, Ring or Typed line.

**Wipe lower third** reveals a name and role on a dark panel. Edit the two lines and the accent colour in Graphics. Splitting the clip preserves the timing of the reveal.

For a custom design, set a layer’s `enter` or `leave` to `"wipe"`. Choose `left`, `right`, `top` or `bottom` for `side`. To control the visible percentage over time, add `mask` to the layer’s keys. Each key defaults to 100. This example reveals a name over 0.6 seconds, starting 0.2 seconds into the graphic.

```json
{"kind":"text","text":"Ada Moreno","at":0.2,"enter":"none","side":"left",
 "keys":[{"at":0,"mask":0},{"at":0.6,"mask":100,"ease":"smooth"}]}
```

For masked text, use `wipe` in place of `grow` or `reveal`, which already use the text clipping region.

To use a graphic again, give it a name and press **Save template**, or ask the agent to save it. It then shows up in the Graphics tab of every video, and the agent can use it too. Changing or deleting a template does not change videos that already use it.

Templates are files in `~/.red/graphics`. Copy one to another computer to use it there. Graphics are made of text, numbers, boxes, rings and lines; they cannot hold pictures or logos yet.

### Zoom in on a detail

Pause where the zoom should begin, press **Draw** and circle a detail. Try “Zoom in on this button for two seconds, then return to the full view.” Red uses the center of your first stroke. Titles and audio stay in place. Near an edge, the button may stay slightly off center so the picture fills the screen.

The default move lasts two seconds including 0.4 seconds each way, reaching 160%. Use a centered, full-frame clip with **Cover** fit. Each clip has one zoom. Split a shot before adding separate moves. Undo restores the previous framing.

For agents, `zoom_point` with `{"note":7,"percent":180,"duration":2,"ramp":0.4}` returns a proposed action for the top visible picture and a revision. Review it and use `edit` with that revision. For a specific point use `{"do":"zoom","clip":5,"at":1,"x":80,"y":30,"percent":180,"duration":2,"ramp":0.4}`. Times are in seconds on the timeline. The move must fit the clip. Choose 101–300% or use `{"do":"zoom","clip":5,"percent":100}` to clear the move.

### Follow something that moves

Pause on the first frame, press **Draw**, circle a small detail with a clear edge and ask “Keep a yellow ring around this for the next two seconds.” Red follows the center of the first stroke. Check the result, especially near other similar objects. If the ring drifts, undo, choose a more distinctive detail or try a shorter section. After an obstruction or cut, draw again where the subject becomes visible.

For agents, call `track_point` with `{"note":7,"seconds":2}` or `{"from":1.5,"x":30,"y":45}` in seconds and percentages. It reads up to five seconds of low-resolution grayscale footage without text or graphics. The response includes an editable ring action, the project revision and the first excluded frame (`next_frame`). Review the path before sending the action to `edit` with `expected_revision`. Use the layer's keys on an arrow or label to follow the same path. Correct a key by editing the graphic design with `set` and marking the adjusted key's confidence as -1.

Each key records similarity to the initial patch from 0 to 100. This is a visual estimate. Fast movement, repeating patterns, lighting changes and large changes in size can confuse it. Tracking stops at visible clip boundaries, large scene changes or a weak match. Avoid relying on it for privacy redaction.

## Slow down, freeze or reverse video

Ask Red to “slow this shot to a stop, hold the last frame for half a second, then play it backward.” Speed curves mute the clip’s own audio, so place any narration or music on a separate track. Red skips the silent clip when making captions, finding fillers or cutting pauses. Existing text stays on the timeline. For a steady speed change with audible speech, use the regular speed control.

For agents, this example starts at second 2 of file 5, slows from double speed to a stop, holds for 15 frames, then reverses for one second.

```json
[{"do":"place","media":5,"from":2,"style":{"speed_keys":[
  {"frame":0,"speed":200},
  {"frame":30,"speed":0,"hold":true},
  {"frame":45,"speed":-100},
  {"frame":75,"speed":-100}
]}}]
```

`frame` counts output frames from zero at 30 fps. The last key sets the exclusive end, so omit `to`. Speeds range from −400 to 400 percent. They change linearly unless `hold` keeps the current rate until the next key. Two zero speeds freeze the source at `from`. For reverse, start at the source frame you want to see first. A split keeps the original timing. Use `set` with `"speed_keys":[]` to resume normal playback from the first visible source frame for the current duration, or undo to restore the previous edit.

## Balance voices and music

Ask Red to “Match the volume of these two speakers and lower the music just before they start talking.” Pick a few seconds of normal speech for each speaker. Red can suggest a volume for a single clip and apply the changes together. Undo restores the previous mix.

The agent can call `check_audio` with `{"from":12,"seconds":5}`. It measures the non-music and music tracks separately before ducking or mastering. It treats non-music as potential speech, so check the clip before applying `suggested_volume` to the entire clip. Silence, very quiet sound and sections with multiple non-music clips receive no gain suggestion. `possible_clicks` lists frame numbers to listen to at joins. The report is read-only.

To lower music slightly ahead of speech, include `{"do":"duck","lookahead_ms":10}` in an edit. This affects the whole video. Choose 0 to restore the original timing or up to 30 milliseconds for an earlier dip. Preview and export use the same timing.

## Good to know

- Your message goes to the AI you chose (it stays on your computer with a local model), and so do the frames and transcripts it asks to see. The footage files stay on your computer.
- Files you add stay where they are. If you move one, open **Footage** and choose **Locate file** beside the missing item.
- Speech is recognised on your computer.

## Point at something

Press **Highlight** and drag over the timeline. Drag across several rows to include those layers, or along the times at the top to include them all. You can also hold Shift and drag, or click one clip. What you point at is shown above the chat box, with **Clear** beside it. "Here" and "this" then mean that part.

**Speak** needs a microphone and speech recognition. It uses the microphone you picked under Record voiceover. Without them Red says what is missing, and typing does the same. A Mac may ask whether the app you started Red from, such as Terminal, may use the microphone.

## The words of editing

Open **Words**, press **Words for cuts** by the timeline, or press the name of a slider, such as Warmth, to read about it. Colour, sound, camera, text, cuts and pacing each link to their own words. The examples use your footage once there is some. Where Red cannot do something yet, the page says so and names the closest thing.

## Your style

The **Style** tab shows how your videos look: fonts, colours, captions and logo. New videos, titles and captions follow it.

- **Copy from this video** learns your style from a video you already like. **Use on this video** gives an older video your style, and Undo takes it back.
- **Add a font** takes a .ttf or .otf file. **Choose a logo** takes a picture, best a PNG with a clear background. On reels the logo keeps clear of the buttons Instagram and TikTok draw on top.
- Or just ask: "Make my captions yellow from now on" changes your style. "Make this caption yellow" changes only that one.
- Letters get a dark or light edge so they can be read on any picture. On a box, a colour that would vanish turns black or white.

It is kept in `~/.red/style.json`, with your fonts and logo in `~/.red/style`. Each video keeps its own copy of the files it uses.

## Record your voice

1. Put the playhead where you want to start talking and press **Record voiceover**. Allow microphone access for the level meter. Say something and the bar should move. If you have more than one microphone, pick one there.
2. Press **Record from**. Red counts down 3, 2, 1, then plays the video while you talk. Press **Stop recording** or Space when you are done.
3. Your voice lands where you started, with transcription available when speech recognition is configured. Music and the video's own sound get quieter under it.
4. Not happy? **Record again** starts at the same place. Every try is kept, and you pick between them with **Take 1**, **Take 2** and so on.

The video plays silently while you record, so its sound does not get into your microphone. With headphones on, switch **Video sound** on. If your voice sounds a little early or late against the picture, which can happen with wireless headphones or microphones, press **Earlier** or **Later**.

Ask your editor to "write lines for me to read over this video". It fits them to the time there is. Only you can start a recording, and Red never makes up a voice.

Recordings are in the project's `recordings` folder, and Red never deletes one. If Red closes while you record, your voice is put in the video the next time you open it.

**On a Mac**, the permission to use the microphone belongs to the app you started Red from, such as Terminal. The first time, your Mac asks: press OK. If Red hears nothing, open System Settings, Privacy & Security, Microphone, switch that app on, then quit it, open it again and start Red.

## Things to ask for

- "Add a jump cut here" or "Punch in on this", with part of the timeline highlighted.
- "Save this look as my style."
- "Write lines for me to read over this video, and tell me when to record."
- "Which of my takes is best? Use that one and cut the bit where I stumble."
- "Fix the sound and the colours, and take out the ums."
- "Make a 30 second reel from this as a new version. Keep me in the frame."
- "Cut the b-roll to the beat of the music."
- "This shot is shaky." Red makes a steadier copy and keeps your file.
- "Make the second clip look like the first."
- "Zoom in slowly on the photos and blend them together."
- "Write a title, a description and chapters, and save a picture for the thumbnail."

The agent measures sound but cannot hear it, so listen before you publish.

### Reconnect a moved file

In **Footage**, press **Locate file** and select the moved original. Red reconnects every clip that uses it in the current cut. Check the picture and sound before continuing. A different take can have the same dimensions, duration and audio settings. **Undo** restores the previous link. Previously saved versions keep their original paths.

On Linux the chooser uses Zenity. From the terminal, find the file’s media ID in `red look FOLDER`, then run `red relink FOLDER ID FILE` with the new path. Imported transcripts stay with the media ID. Red can rebuild generated analysis for the new path.

## Editing recordings

Add your recordings, open **Footage** and press **Analyze footage**. Red checks one file at a time in the background. Video files get likely scene boundaries from FFmpeg. Recordings with audio get word timings from local whisper.cpp. You can edit while Red works.

Press **Pause** in **Footage** to finish the current file and hold the rest of the queue. **Resume** continues it. For an incomplete recording, fix the problem shown under the file and press **Retry**. If analysis is paused, the retry waits until you resume. Red reuses completed transcripts and scene markers. After reopening a project, press **Analyze footage** again for anything unfinished. The pause control affects this window's queue only.

Missing speech recognition still lets you find scenes and edit manually. Run `red doctor` for setup help or `red analyze FOLDER` to retry from the command line.

On an empty timeline, try asking Red:

> Use the introduction, demo and wrap-up in that order. Make a first cut, keeping deliberate repetition. Show me where I restarted a sentence and save the draft as Opening A.

The agent can call `plan_first_cut` with a single `media` ID or `{"media_ids":[8,5,12]}` in story order. Use videos with speech for this step. Red compares speech groups separated by half a second to four seconds. If the next group starts with all 4–30 words of the previous group, Red suggests keeping the later take. At a file boundary it requires at least six matching words, a longer continuation and at most four seconds of combined trailing and leading silence. It preserves standalone repetitions between files. The agent should review both quotes and source times before applying the proposed actions together in one `edit`. This method can miss paraphrases and flag intentional repetition.

### Planning a story from a brief

On an empty timeline, try a request like this.

> Make a short explanation of why bread rises for first-time bakers. Show me three possible openings, then explain what yeast does and finish with the result. Let me review the outline before cutting.

The agent reads your transcripts, translates the brief into an ordered outline and calls `plan_story`. Each section selects one spoken passage. Red looks for topic words, gives opening questions and explanations different weight, and favors complete takes over filler words and restarts. It can pull the opening from a later recording. Pauses within a passage stay intact. Duration targets are soft so a sentence can finish.

For example, an agent could send this request over MCP.

```json
{
  "media_ids": [8, 5],
  "brief": "Explain how yeast makes bread rise",
  "sections": [
    {"purpose": "Opening question", "keywords": "bread rise", "seconds": 4},
    {"purpose": "Explain the process", "keywords": "yeast sugar", "seconds": 8},
    {"purpose": "Show the result", "keywords": "finished loaf", "seconds": 5}
  ]
}
```

The preview shows up to three choices per section with source times, exact transcript excerpts and reasons. Change a section’s `pick` to 2 or 3 and rerun to try another take. Changing an earlier choice can affect later options because Red avoids repeating the same words. If a section has no match, the preview returns warnings and no edit actions. For a complete plan, review the timing and checks, then pass the actions and expected revision with a summary to `edit`. One undo restores the previous timeline.

Ask “Let me play the other openings.” In **Talk**, press **Play** next to a take to hear and see that passage from the original recording. You can switch between takes, then press **Back to draft** to return to the same playhead position. Playback leaves the draft and Undo history alone. If you change the edit, ask for fresh options.

Agents can put a link such as `[source:8:5:30:90:Shorter opening]` on its own line in a reply. The numbers are the current project revision, media ID, first source frame and exclusive end frame. Use `from_frame` and `to_frame` from a story choice. After applying a draft, use the new revision from `validate_edit`.

Ranking uses word matches and English speech cues. Review the original context, visual delivery and factual meaning before accepting a suggestion. For a longer edit that keeps everything in recording order, use `plan_first_cut`.

### Editing by transcript

Open **Transcript** once there is speech on the timeline. Search for a phrase and use **Previous** or **Next** to find an occurrence. Click a word to seek and select it. Click another to extend the selection. **Preview cut** plays across the proposed join. Use **Apply cut** to keep it or **Cancel preview** to return to the saved timeline. **Delete passage** removes the time between the start of the first word and the end of the last, including pauses and overlays. Music tracks stay in place. **Undo** restores the passage. Red refuses a partial cut through a manually corrected caption when it cannot safely split the text.

When Red gets a name wrong, ask it to correct the caption on the Captions track. Red keeps that phrase together when you regenerate captions, even if you change the number of words per line. Corrections follow cuts that move the speech and caption together. If the words underneath change, Red stops so you can review the caption. To discard a correction, restore its original text or remove that caption before regenerating. This applies to corrections made with this version or later.

To bring in captions, run `red import-subtitles FOLDER captions.srt` or `red import-subtitles FOLDER captions.vtt`. Use UTF-8 plain text. Red adds editable clips on new tracks and rounds each time to the nearest frame. Undo removes the whole import. Overlapping captions get separate tracks but may cover each other on screen. Check their placement and hide any previous captions you no longer need. WebVTT positioning and styles are ignored, and inline tags appear as text.

Export the visible timeline captions with `red subtitles FOLDER captions.srt` or `red subtitles FOLDER captions.vtt`. Both formats use the edited caption text and timeline timing.

Select a transcript passage and click **Protect from agent edits** to reserve that timeline range. Select the same passage to remove protection. The CLI also supports `red protect FOLDER FROM TO` and `red unprotect FOLDER FROM TO` using seconds. The agent can edit elsewhere, and you can still edit the protected range manually.

### Export a video with selectable captions

Ask Red to “export a package with separate captions” or run `red package FOLDER`. Add or import captions first and check the spelling on the timeline. Red creates four files with matching names in `exports/`.

- The MP4 keeps titles and graphics and leaves out the caption text.
- The SRT and WebVTT files contain the visible captions and their final timings. Upload one alongside the video to let viewers switch captions on or off.
- The TXT transcript contains the edited captions in timeline order, one per line. It only covers speech you captioned.

Each export gets a fresh name if any of those files already exists. For a video with captions permanently visible, use the usual **Export** button. Both options save locally.

### Choose a thumbnail

Ask Red to “compare thumbnail options” or run `red thumbnails FOLDER choices.jpg`. Red makes a side-by-side sheet and lists the time of each picture from left to right. To save your favorite at the full project size, use its time in seconds, for example `red frame FOLDER 12.43 cover.jpg`.

Red samples up to 12 small frames across visible footage, skips gaps and low-contrast pictures, and suggests up to three distinct choices based on contrast and detail. Check expressions, text and framing yourself. A brief moment may fall between samples. You can always use `red frame` with your own time.

### Draft YouTube chapters

Ask Red to “draft YouTube chapters from my titles” or run `red chapters FOLDER`. Copy the lines into your description after reviewing them. Run it again after moving or trimming sections. Red reads the current timeline and publishes nothing.

Use **Title** or **Hook** text for each section. The first heading in the opening ten seconds names the opening chapter. Otherwise Red starts with “Introduction”. It rounds timestamps down to whole seconds and skips headings that would leave less than ten seconds for a chapter. You need at least three chapters. Captions, labels, graphics and hidden text tracks are ignored.

### Saved versions

The version picker switches between editable copies with separate undo histories in `.red/variants`. They share footage. Named saved cuts in `.red/versions` remain separate snapshots. Projects saved by this build use format 10. Keep a backup before editing if you need to reopen a project with an older build.

Ask Red to **save this cut as Opening A**, **list my saved cuts**, or **restore Opening A**. Each name is unique within a project. A saved cut stores the timeline, not copies of footage, transcripts or comments. Keep the original files in place. Restoring keeps later imports and can be undone.

To try an alternative without losing your work, ask “Keep this as Vertical and start again from Opening A.” Red saves the current timeline as Vertical before switching. Undo returns to your previous timeline and leaves both named cuts available. Save the alternative under its own name when you like it.

Agents can call `branch_version` with `{"from":"Opening A","keep_as":"Vertical","expected_revision":12}`. Use an unused name for `keep_as` and the revision from `look`. If the switch is interrupted, check `list_versions` and `look` before retrying. The existing `save_version` and `restore_version` tools take a name and the current revision.

Ask how a saved cut differs from another one, or from the video as it is now. `compare_versions` matches the two clip by clip and changes nothing. Everything that only moved because of an earlier cut is reported once, as one shift.

### Fillers and repeats

Ask Red to **tidy the speech**. `find_fillers` lists the ums, stutters and repeated sentences heard in the current cut, with the evidence for each. Nothing is removed until you or the agent choose it, because repetition can be deliberate. Single words are only looked for in English.

### If a project will not open

Every change is on disk before Red says it is done, so a crash or power cut loses at most the change being saved. If the project file is ever damaged, `red recover FOLDER` rebuilds it from the undo steps and keeps the damaged file beside it. A project saved by a newer Red is refused and left alone: update Red to open it.

## Other agents

`red mcp FOLDER` serves the same editing tools over MCP, so another agent can work on a project, even while the window is open.

To connect your own agent on a Mac, point it at the engine inside the app and at your project folder:

```sh
claude mcp add red -- /Applications/Red.app/Contents/MacOS/red-engine mcp ~/path/to/project
codex mcp add red -- /Applications/Red.app/Contents/MacOS/red-engine mcp ~/path/to/project
```

Then ask it for what you want, such as "find me B-roll of a busy kitchen and put it over the part about dinner rush". `look` tells it where the footage folder is and what is waiting there. It can put a clip over the video, insert or overwrite the way Q, W and D do, roll and slip, and set markers. Red does not search for footage itself, so the agent needs its own web access for that, and you should check you may use what it brings.

`red mics` lists the microphones. `red help` lists the other commands.

### Finding and checking cuts over MCP

- `red add` and MCP `import_media` analyze synchronously. `red analyze FOLDER [ID]` and `analyze_media` report source scene times in seconds, word counts and warnings. `keyframe_seconds` gives one representative frame at each scene midpoint for visual review with `filmstrip`. `pauses` lists gaps of at least half a second between transcribed words in source seconds. Background sound may continue through a gap. Changing source size or modification time invalidates generated analysis. Supplied transcripts and older project transcripts remain authoritative.
- Use `transcript` with `{"words":true}` and no media ID for numbered timeline words. Send `cut_words` the number from the revision header as `expected_revision`, one-based inclusive `first` and `last` numbers, and the exact `quote` joined with spaces. Refresh after each edit.
- Call `transcript` with a media ID first. Then `find_moments` with `{"query":"first attempt"}` searches cached transcripts, including unused takes. Results are source seconds, up to 20 matches. Narrow by `media` to search one file. Matching ignores ASCII case and splits on ASCII punctuation.
- Read the revision from `look` and send it as `expected_revision` with `edit`, `captions`, `tighten` and `undo`. On conflict, read the new timeline and reconsider the request. Older clients can omit this field, so their edits may still apply to a changed timeline.
- Run `validate_edit` to check for gaps in visible video, empty text, short captions and estimated text placement issues. Times are frame ranges with an exclusive end. Pass `offset` in steps of 50 for more findings. It also reports captions shown at the same time, graphics that run into text or leave the safe area, files missing from disk, and clips that start or stop inside a spoken word, using only transcripts Red already has. `other` names the second clip when two are involved. Inspect warnings before changing anything. A title over black can be deliberate.
- For keyframed graphics, `validate_edit` also looks for a jump that reverses on the next frame (`graphic_jump`), one missing frame (`graphic_flicker`), or text that crosses the frame edge and comes back (`clipped_motion_text`). It estimates layer bounds between entrances and exits, skips layers allowed to bleed and never compares across cuts. Inspect the surrounding frames with `see` before fixing a warning. A deliberate bounce or blink can trigger one.
- Run `check_export` after an export to play the finished file through once. It reports damage, a length that no longer matches the timeline, black the timeline does not explain, and sound that is silent, clipping or far from -14 LUFS. Name a `file` in `exports`, or leave it out for the newest. It changes nothing.
- Pass an item from `find_fillers` to `cut_words` as it is, with the same revision. Call `find_fillers` again after each cut, because the word numbers change.

## Work on Red

`core/` holds the timeline, rendering and agent tools, and `app/` holds the window. Check changes with `blood check` and `blood test core`.

For a headless test of agent tools and concurrent edits, run `blood build red.cli.main -o /tmp/red-cli` and `python3 tools/test_agent.py /tmp/red-cli`. The test uses FFmpeg to create a temporary silent clip.

To evaluate the editing tools together, run `python3 tools/evaluate_agent.py /tmp/red-cli --report results.json`. Choose a new report name or omit `--report` for terminal output only. The six scenarios cover retakes, caption corrections, a comment on one title, protected changes, recovery and exports. Each uses its own temporary project. The suite needs FFmpeg and FFprobe and uses scripted MCP requests and local speech fixtures. It does not call a language model or score editorial judgment.

The suite continues after failures and exits nonzero if any scenario fails. Compare the same scenarios across builds on the same machine. The JSON report includes the checks, elapsed times and tool outcomes, with expected refusals counted separately. Each tool timing includes starting a headless Red process. The report omits requests, replies and media.

Run `python3 tools/test_relink.py /tmp/red-cli` to check missing media, incompatible selections, undo and rendered frames.

Run `python3 tools/test_recordings.py /tmp/red-cli` for a two-recording evaluation. It uses a local Whisper test double, real FFmpeg scene changes and an exported MP4 whose frame count is checked against the proposed edit.

Run `python3 tools/test_frames.py /tmp/red-cli` to compare preview stills and the exported video against known brightness levels at every frame of a short edit with reordered shots, a gap and reused footage.

Run `python3 tools/test_mic_cut.py /tmp/red-cli` to check external microphone sync through a ripple cut, undo, redo, reopen and export.

Run `python3 tools/test_corrections.py /tmp/red-cli` to check corrected captions through recuts, regeneration, export and undo.

Run `python3 tools/test_package.py /tmp/red-cli` to check the video, sidecars, transcript, failed renders and repeated exports.

Run `python3 tools/test_thumbnails.py /tmp/red-cli` to check thumbnail ranking, skipped gaps, duplicate removal and the sample limit.

Run `python3 tools/test_chapters.py /tmp/red-cli` to compare CLI and agent chapter drafts with the exported video after moving a title.

Run `python3 tools/test_subtitles.py /tmp/red-cli` to check SRT and WebVTT round trips, failed imports and undo.

Run `python3 tools/test_balance.py /tmp/red-cli` to check voice and music levels, preview, export and undo.

Run `python3 tools/test_retime.py /tmp/red-cli` for speed curves, holds, reverse, cuts, undo and seeks on 24 and 30 fps footage.

Run `python3 tools/test_zoom.py /tmp/red-cli` to compare a screen-style fixture before and after zooming, including export time, audio, overlays, splits, stills and undo.

Run `python3 tools/test_tracking.py /tmp/red-cli` to check moving targets, drawing selection, occlusion, cuts and preview/export alignment.

Run `python3 tools/test_graphic_frames.py /tmp/red-cli` to compare a masked lower third before and after a split in landscape and portrait.

The other scripts take the same binary and can run side by side: `tools/test_checks.py` (timeline checks), `tools/test_export.py` (finished files), `tools/test_fillers.py`, `tools/test_compare.py` and `tools/test_recovery.py` (old, newer and damaged projects, and saves killed half-way).

### Measuring preview and rendering performance

The desktop keeps up to 16 MiB of recently requested still pixels and keys in memory. Revisiting a frame can reuse it after changes to volume, hidden layers or other parts of the timeline. Changing a visible layer or replacing a source file invalidates that match. Closing the window releases the cache.

Run `python3 tools/benchmark_preview.py` after fetching the Blood packages. It builds the desktop player in a temporary workspace without opening a window, counts FFmpeg launches and compares decoded pixels. It times the player call through delivery of a 1280×720 frame. Screen drawing and input latency are excluded. It also checks 2,000 playhead lookups and project durations against a full scan of an hour-long timeline with 3,600 captions. This second timing excludes media decoding.

On Linux and macOS the same command plays the last three seconds of an hour-long edit with 1,200 cuts of one source and 3,600 captions. It reports first and repeat seek times, time to the first moving picture and frames delivered at 640×360. It samples resident memory every 50 ms with `ps`. The combined figure includes FFmpeg, may count shared pages twice and can miss short peaks. The test excludes audio playback and the rest of the desktop app. Add `--uhd` to stress decoding with 4K source footage at the same preview sizes.

Run `python3 tools/benchmark_captions.py /path/to/baseline /path/to/candidate` to time caption generation for an hour of synthetic word timings. It compares three runs per build, including the MCP request and save, checks output and verifies Undo. Transcription time is excluded.

Run `python3 tools/benchmark_graphics.py /path/to/baseline /path/to/candidate` with both CLI builds on the same idle machine. By default each renders a five-second square video with two animated graphics three times. The tool reports median still capture time, export throughput, peak child memory and how many frames of the final exports differ after decoding. It measures the headless CLI, so use a separate desktop playback test for interactive frame rates.

## License

Red is released under the [MIT License](LICENSE). The bundled Archivo fonts are under the [SIL Open Font License](fonts/OFL.txt).
