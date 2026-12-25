# Red

A video editor for people who don't edit. You talk to an agent, it does the cutting. You both work on the same timeline.

- **Talk.** Say what you want: "Make a first cut from my footage", "Take out the pauses and add captions".
- **Point and say.** Press Highlight, drag over part of the timeline, and say "add a jump cut here" or "make this warmer". Only that part changes, the change is marked, and one Undo takes it back.
- **Speak.** Press Speak, say it, press Done. Your words appear in the chat box, so you can fix them before you send.
- **Learn the words.** The Words tab explains more than 60 editing words, each with a small moving example and a request you can use. Search in your own words: "too orange" finds white balance.
- **Comment.** Stop the video where something is off and pin a comment there. It stays with that moment when the edit changes. Collect a few, then send them together.
- **Draw.** Press Draw and mark the picture. The agent sees the frame with your marks on it.
- **Edit yourself, if you like.** Drag clips and their edges, split, delete. Every change can be undone, yours and the agent's.
- **Cut by reading.** The Script tab shows what is said. Strike out words and that part of the video goes. One button takes out the ums and long pauses.
- **Fix the sound.** Click a clip and press Fix the sound: less background noise, a clearer voice, and every voice at about the same loudness. Exports are set to the loudness YouTube, Instagram and TikTok play at.
- **Fix the colour.** Fix the colour corrects dark, flat or tinted shots. Sliders do the rest, and the agent can match one shot to another.
- **Record your voice.** Press Record voice and talk while the video plays. Your editor can write the lines, and each one shows at its moment. Try as often as you like and pick the best take.
- **Versions.** Make a reel from a finished video, or try an idea, without touching the original.
- **Your style.** Red remembers your fonts, colours, captions, logo, music level and pace, and starts every new video with them.
- **Layers.** Text, b-roll, main footage and music each have their own tracks.
- **Shapes.** YouTube (16:9), Reel (9:16, also for Shorts and TikTok), Square (1:1) and Portrait (4:5). Switch at any time. Text wraps to fit; ask the agent to check the framing.

Red is a native app written in [Blood](https://github.com/anomalyco/blood), with its own window and no web browser inside. ffmpeg makes the pictures and the sound. The agent is [Claude Code](https://code.claude.com/docs), using your own sign-in.

> Blood is an early pre-alpha language, so expect rough edges. Red never changes your original files.

## Set up on a Mac

You need macOS 15 or newer on Apple Silicon, and [Homebrew](https://brew.sh). Red has been tested on Linux only, so the Mac steps, recording a voice among them, have not been tried yet.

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

1. Press **Add files** (later you find it in the **Footage** tab), or put files in the project's `footage` folder.
2. Say what you are making, who it is for and how long it should be.
3. Watch it. Comment and draw where you want changes, then send.
4. Press **Export**. The finished video goes in the project's `exports` folder.

Click the picture or the timeline first to use these keys: Space plays, the arrows step one frame (one second with Shift), S splits, D draws, H highlights, Escape clears the highlight, Delete removes the selected clip, and Cmd+Z undoes.

## Point at something

Press **Highlight** and drag over the timeline. Drag across several rows to include those layers, or along the times at the top to include them all. You can also hold Shift and drag, or click one clip. What you point at is shown above the chat box, with **Clear** beside it. "Here" and "this" then mean that part.

**Speak** needs a microphone and speech recognition. It uses the microphone you picked under Record voice. Without them Red says what is missing, and typing does the same. A Mac may ask whether the app you started Red from, such as Terminal, may use the microphone.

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

1. Put the playhead where you want to start talking and press **Record voice**. Say something: the bar should move. If you have more than one microphone, pick one there.
2. Press **Record**. Red counts down 3, 2, 1, then plays the video while you talk. Press **Stop recording** or Space when you are done.
3. Your voice lands where you started, cleaned up and written down for captions and cutting. Music and the video's own sound get quieter under it.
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

## Good to know

- Your message goes to Claude, and so do the frames and transcripts it asks to see. The footage files stay on your computer.
- Files you add stay where they are. If you move one, Red cannot find it.
- Speech is recognised on your computer, and your voice is recorded on it. Nothing is sent when you record, and what you say to Speak is deleted as soon as it is written down.

## Other agents

`red mcp FOLDER` serves the same editing tools over MCP, so another agent can work on a project, even while the window is open. `red mics` lists the microphones. `red help` lists the other commands.

## Work on Red

`core/` holds the timeline, rendering and agent tools, and `app/` holds the window. The words of editing are in `core/dictionary.blood`, one list for the window, the agent and speech recognition. Check changes with `blood check` and `blood test core`.
