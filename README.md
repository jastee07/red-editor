# Red

A video editor for people who don't edit. You talk to an agent, it does the cutting. You both work on the same timeline.

- **Talk.** Say what you want: "Make a first cut from my footage", "Take out the pauses and add captions".
- **Point and say.** Press Highlight, drag over part of the timeline, and say "add a jump cut here" or "make this warmer". Only that part changes, the change is marked, and one Undo takes it back.
- **Speak.** Press Speak, say it, press Done. Your words appear in the chat box, so you can fix them before you send.
- **Learn the words.** The Words tab explains 60 editing words, each with a small moving example and a request you can use. Search in your own words: "too orange" finds white balance.
- **Comment.** Stop the video where something is off and pin a comment there. It stays with that moment when the edit changes. Collect a few, then send them together.
- **Draw.** Press Draw and mark the picture. The agent sees the frame with your marks on it.
- **Edit yourself, if you like.** Drag clips and their edges, split, delete. Every change can be undone, yours and the agent's.
- **Cut by reading.** The Script tab shows what is said. Strike out words and that part of the video goes. One button takes out the ums and long pauses.
- **Fix the sound.** Click a clip and press Fix the sound: less background noise, a clearer voice, and every voice at about the same loudness. Exports are set to the loudness YouTube, Instagram and TikTok play at.
- **Fix the colour.** Fix the colour corrects dark, flat or tinted shots. Sliders do the rest, and the agent can match one shot to another.
- **Versions.** Make a reel from a finished video, or try an idea, without touching the original.
- **Layers.** Text, b-roll, main footage and music each have their own tracks.
- **Shapes.** YouTube (16:9), Reel (9:16, also for Shorts and TikTok), Square (1:1) and Portrait (4:5). Switch at any time. Text wraps to fit; ask the agent to check the framing.

Red is a native app written in [Blood](https://github.com/anomalyco/blood), with its own window and no web browser inside. ffmpeg makes the pictures and the sound. The agent is [Claude Code](https://code.claude.com/docs), using your own sign-in.

> Blood is an early pre-alpha language, so expect rough edges. Red never changes your original files.

## Set up on a Mac

You need macOS 15 or newer on Apple Silicon, and [Homebrew](https://brew.sh). Red has been tested on Linux only, so the Mac steps have not been tried yet.

```sh
xcode-select --install
brew install ffmpeg-full && brew link --force ffmpeg-full

curl -fsSLO https://github.com/anomalyco/blood/raw/HEAD/tools/install/install.sh && sh install.sh
export PATH="$HOME/.blood/bin:$PATH"

git clone https://github.com/jastee07/red-editor && cd red-editor
blood build red.main -o red
./red doctor
```

`red doctor` says what is still missing and how to get it. You need Claude Code, signed in. Captions, and cutting by what is said, also need speech recognition, and so does Speak: `brew install whisper-cpp` and the model that `red doctor` names.

## Set up on Linux

You need Clang 16 or newer, ffmpeg, Claude Code, a Vulkan driver, and [wgpu-native](https://github.com/gfx-rs/wgpu-native/releases) with its headers in `/usr/local/include/webgpu` and its library in `/usr/local/lib`. Then run `tools/build-linux.sh`, which explains why Linux needs its own script.

## Make a video

```sh
./red                          # opens ~/Red/My first video
./red "$HOME/Red/Bread reel"   # opens or starts another one
```

1. Press **Add**, or put files in the project's `footage` folder.
2. Say what you are making, who it is for and how long it should be.
3. Watch it. Comment and draw where you want changes, then send.
4. Press **Export**. The finished video goes in the project's `exports` folder.

Click the picture or the timeline first to use these keys: Space plays, the arrows step one frame (one second with Shift), S splits, D draws, H highlights, Escape clears the highlight, Delete removes the selected clip, and Cmd+Z undoes.

## Point at something

Press **Highlight** and drag over the timeline. Drag across several rows to include those layers, or along the times at the top to include them all. You can also hold Shift and drag, or click one clip. What you point at is shown above the chat box, with **Clear** beside it. "Here" and "this" then mean that part.

**Speak** needs a microphone and speech recognition. Without them Red says what is missing, and typing does the same. A Mac may ask whether the app you started Red from, such as Terminal, may use the microphone.

## The words of editing

Open **Words**, or press the name of a slider, such as Warmth, to read about it. Colour, sound, camera, text, cuts and pacing each link to their own words. The examples use your footage once there is some. Where Red cannot do something yet, the page says so and names the closest thing.

## Things to ask for

- "Fix the sound and the colours, and take out the ums."
- "Make a 30 second reel from this as a new version. Keep me in the frame."
- "Cut the b-roll to the beat of the music."
- "This shot is shaky." Red makes a steadier copy and keeps your file.
- "Make the second clip look like the first."
- "Zoom in slowly on the photos and blend them together."
- "Write a title, a description and chapters, and save a picture for the thumbnail."

The agent measures sound but cannot hear it, so listen before you publish.

## Good to know

- Your message goes to Claude, and so do the frames and transcripts it asks to see. The footage files stay on your computer.
- Files you add stay where they are. If you move one, Red cannot find it.
- Speech is recognised on your computer. What you say to Speak is deleted as soon as it is written down.

## Other agents

`red mcp FOLDER` serves the same editing tools over MCP, so another agent can work on a project, even while the window is open. `red help` lists the other commands.

## Work on Red

`core/` holds the timeline, rendering and agent tools, and `app/` holds the window. The words of editing are in `core/dictionary.blood`, one list for the window, the agent and speech recognition. Check changes with `blood check` and `blood test core`.
