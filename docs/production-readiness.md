# Red Editor | YouTube editing architecture

## 01 / Engineering handoff for Sol

Decision requested • Approve an incremental desktop editor upgrade. Preserve Blood, the shared edit model, FFmpeg export, undo history and agent tools. Replace individual preview stages only where a measured bottleneck or correctness failure warrants it.

### The first milestone

A creator imports a talking head and an external mic, removes a pause, presses Space and immediately hears the join in sync. They undo, redo, reopen and export the same join. Build this narrow path before adding more tools. It exercises the highest-risk boundaries in one repeatable test.

### Release boundary

Personal use • Complete a 12–15 minute landscape video from 45 minutes of source. Start with 1080p, 30 fps, SDR, stereo, local media and one editor. Accept 4K inputs through proxies. Make every essential action possible without an agent, network or speech model.

Public beta • Require independent creators to repeat the workflow on supported builds, including recovery and clean installation. Publish tested codec, hardware and project limits. Gate additional frame rates, HDR and 4K delivery separately.

Deferred • Multicam switching, cloud collaboration, extensive effects, new agent providers and a general GPU renderer. Preserve existing capabilities behind compatibility paths where necessary.

### How to pick this up

Start with §02 and ticket R01 in §09. Sections 03–05 define runtime contracts. Sections 06–08 define editing and durability rules. Section 10 is the release test. Each ticket should include a reproducible fixture, failure case, rollback and evidence.

Source baseline • https://github.com/jastee07/red-editor/tree/d20067c4a92676c6f8c0a46f6ef7f971b3607fa7

Status • Proposed design from static inspection. No desktop measurements or user trials have been performed. Hardware, thresholds and scope below are proposed decisions.

## 02 / Establish the playback baseline

### What the repository establishes

app/main.blood L293–320 • Playback calls Player.mixed before Player.play. Idle work can prepare a mix. Measure the time actually spent waiting on an edit that changes sound and compare it with a title-only change.

app/player.blood L114–146, L180–246 • The player starts a video process, prepares another run ahead, starts sound with the first image and uses elapsed time to select frames. Runs are capped at 300 frames. Recovery can jump ahead after falling over two seconds behind. Measure boundary stalls and actual device delay.

core/film.blood L309–340 • The draft mix is a whole WAV keyed by audio-relevant edit data and ducking spans. The cache keeps one mix per kind. Reusing an unchanged mix is valuable. Measure cache misses separately from hits.

tools/benchmark_preview.py • Keep the headless benchmark for regressions. Its long-project probe excludes audio and the desktop UI. A decoded frame does not establish when the user saw it.

### R01 experiment

Generate a 30 fps timecode overlay with a flash and matching click every ten seconds. Add cuts every two seconds, including just before and after ten-second boundaries. Make variants with one video, B-roll plus captions, then music plus external dialogue. Include a real long-GOP phone recording with permission.

The synthetic fixture exercises those track layouts with a camera clip, B-roll and captions, and a separate click track over a quiet noise bed. Each project is 22 seconds at 30 fps. Open one of the generated project folders in Red for a desktop trial. The manifest gives the expected cut frames and flash and click positions. Add `--uhd` to generate 4K camera footage.

```sh
python3 tools/playback_fixture.py build/red-cli build/playback-fixture
python3 tools/benchmark_mix.py build/red-cli build/playback-fixture build/mix-trace.jsonl
```

The mix benchmark starts a fresh CLI process for each measurement. It times first draft mix, cache reuse, a title wording change and a trim that changes sound. The title timing stays fixed because changes to the end of a text track can affect the mix key. The benchmark verifies cache reuse and invalidation on disposable project copies. The measurements include process startup and exclude edit application, playback, window presentation and audio-device delay. Each JSONL row records the variant, trial, phase, cache result and monotonic mix request and ready timestamps in nanoseconds.

Trace • Record monotonic timestamps for input, mix request/ready, decoder start, decoded frame, submitted frame, presentation acknowledgement if available, first audio sample played and stop. Include revision, seek generation, frame, queue depth, late frames, cache status, CPU, child RSS and FFmpeg launches. Exclude paths, speech and media.

Compare • Run 30 trials per operation per variant. Separate first use, warm reuse and after-trim invalidation. Record build, OS, thermal state, device, storage and media metadata. Report median, p95 and worst with raw traces. Label UI submission as a proxy if presentation is unavailable. Verify with external A/V capture.

Decision • If sound dominates, prioritise R04. If decoding dominates, compare original versus proxy and process reuse. If submission dominates, profile copies and UI work before changing decoders.

### Linux Cloud measurements

Tested the Red code at `3fe2e30` on Debian 13 x86_64 with a two-vCPU quota, Blood 0.0.22, the checked-in package lock, FFmpeg 7.1.5, Clang 19.1.7 and wgpu-native v29.0.1.1. The native app and CLI built, `red doctor` found FFmpeg and Codex, and 223 core tests passed. The agent, relink, frame, retime, caption correction and packaging integration scripts passed.

Draft WAV preparation from 30 trials per variant, measured in milliseconds. Each cell gives median / p95 / worst. Early trials overlapped build and test work on the same Cloud machine.

| Fixture | First mix | Warm reuse | Title wording only | After an audible trim |
| --- | ---: | ---: | ---: | ---: |
| Camera | 1045 / 2385 / 2571 | 8 / 22 / 38 | 7 / 20 / 39 | 1089 / 2897 / 2917 |
| B-roll and captions | 1064 / 3012 / 4212 | 8 / 17 / 30 | 8 / 13 / 13 | 1113 / 2701 / 2816 |
| External mic and noise bed | 799 / 1853 / 1993 | 7 / 10 / 11 | 7 / 10 / 11 | 800 / 1999 / 2040 |

All 360 measurements had the expected cache outcome. A three-frame trim of an audible clip took 800–1113 ms at the median to prepare a new draft WAV. Warm reuse and title wording changes took 7–8 ms at the median. The results measure the sound preparation stage. Desktop input-to-presentation timing and audio-device sync still need a hardware run.

The headless preview probe measured median first seeks of 228 ms with 720p footage and 640 ms with 4K footage. Cached seeks were below 1 ms in both runs. Playback in the final three seconds of the hour-long timeline delivered 90 out of 90 pictures with each source. The CLI stills placed both flashes on their expected frames and draft WAVs placed both clicks within one frame of those positions in all three fixtures. The virtual X11 launch opened the project window. Playback in that window remains unverified.

### Capture a desktop playback trace

Launch a development build with `RED_PLAYBACK_TRACE=1` and open one of the fixture projects. In the Linux Cloud workspace, run:

```sh
RED_PLAYBACK_TRACE=1 tools/cloud-run.sh ./red build/playback-fixture/external-mic 2>build/playback.stderr
sed -n 's/^red\.playback //p' build/playback.stderr > build/playback.jsonl
```

Press Space, wait for playback, then pause. Repeat after a title wording edit and immediately after trimming an audible clip. The trace groups observations by playback attempt and includes the project revision, variant, edit version, playback rate, returned frame and due frame. It reports the Play request when the runner observes it, mix readiness or failure after polling, initial decoder launch, decoded frames chosen for display, audio process observation and window image submission. The trace includes only playback observations. The surrounding stderr stream can also contain ordinary diagnostics.

Measure startup from `play_requested` to the first `picture_submitted`. Compare `mix_ready` and `decoder_started` to the first `picture_decoded` to separate startup stages. Each frame timestamp comes from the complete picture read on the decoder pipe. For the first frame, this precedes audio process launch. Image submission and audio process observation are software milestones. Use external capture for display and speaker timing. Keep tracing disabled for uninstrumented timing runs because synchronous logging adds overhead.

On Linux Cloud, a virtual X11 run with a dummy audio device verified Play, mix readiness, decoder startup, the first decoded frame, audio process launch, submission of the same frame and Pause in order. The HD and 4K headless probes also checked the returned frame numbers and decode timestamps.

### Repeat the virtual desktop benchmark

Run the Cloud setup and build a desktop executable with playback tracing. Generate the fixture as above, then run the benchmark from the checkout.

```sh
tools/setup-cloud.sh
tools/cloud-run.sh tools/build-linux.sh
tools/cloud-run.sh python3 tools/benchmark_desktop.py ./red build/playback-fixture build/desktop-benchmark.jsonl
```

The benchmark creates disposable copies of the three projects, prepares their draft mixes and uses an isolated Xvfb display and SDL dummy audio. It keeps Red settings and style in the temporary workspace. It starts at the second cut, frame 120, where the layered projects begin a B-roll shot and caption. Each variant gets one warm-up at that cut followed by 30 measured starts. The raw JSONL includes the variant, trial, timings and trace events. For a quick check, pass `--trials 1`.

These runs report warm playback through software image submission. They use a virtual display and audio sink. Cold import, edit-to-play, hardware presentation and speaker sync use separate trials.

On Debian 13 Cloud with a two-vCPU quota, all 90 measured starts against `304294d` decoded and submitted frame 120. All times are in milliseconds.

| Fixture | Play to submission median / p95 / worst | Decoder launch to first complete picture median | Picture to submission median |
| --- | ---: | ---: | ---: |
| Camera | 3960 / 5813 / 6300 | 3662 | 311 |
| B-roll and captions | 3681 / 4264 / 4354 | 3371 | 294 |
| External mic and noise bed | 3702 / 4255 / 4368 | 3387 | 318 |

Time from Play to mix readiness was below 0.1 ms at the median in all three variants. Most time in these warm starts fell between decoder launch and the first complete picture in Red.

A separate diagnostic relayed FFmpeg stdout for one measured start per variant. The initial 300-frame commands took 3.53–4.37 seconds from launch to the first observed bytes. Red reported the complete picture another 0.23–0.42 seconds later. The longest interval in this diagnostic preceded the first observed decoder output.

### Shorter opening decode experiment on Linux

Set `RED_PREVIEW_SHORT_START=1` to try shorter startup windows for ordinary 1× playback on Linux. If a 90-frame opening leaves at least one later video input out of the first decode graph, Red uses that range. After returning the first picture it can prefetch up to 120 frames, then resume the regular window size.

Five virtual desktop starts per fixture gave these median Play-to-submission times at frame 120.

| Fixture | Regular startup | Short startup |
| --- | ---: | ---: |
| Camera | 3.15 s | 1.41 s |
| B-roll and captions | 3.86 s | 1.59 s |
| External mic and noise bed | 3.80 s | 1.49 s |

Continuous playback still varied on the virtual display. In two 12-second runs after initial submission on the external-mic fixture, the regular startup submitted 97 and 58 pictures. Short startup submitted 15 and 42. The longest gaps were 7.0 s with regular startup and 9.8 s with short startup. The 9.8 s gap began after frame 138, before the first planned handoff at frame 210. The experiment remains opt-in while continuation stalls are investigated.

### Decoder recovery during playback

When ordinary playback falls more than 60 timeline frames behind, Red can restart the decoder ahead of the playback clock. The replacement gets time to produce a complete picture before Red considers another restart. Red pauses and reports a failure if the replacement and any software fallback exit without a picture, or if recovery reaches eight seconds. Desktop traces report `decoder_recovery_started` and `decoder_recovered` around the recovery interval.

Run the controlled decoder regression after preparing the Linux build workspace:

```sh
tools/cloud-run.sh python3 tools/benchmark_preview.py --recovery
```

The regression reproduced three launches with the previous player, including a cancellation of a replacement that was still waiting. The updated player recovered with the original decoder and one replacement. The same check covers a replacement that exits early and one that reaches the deadline.

In two 12-second virtual-display runs with short startup enabled on the external-mic fixture, the first replacement delivered a picture in 4.4–4.8 seconds after launch. The longest submission gaps were 4.4–5.0 seconds in those runs, compared with 6.6–8.7 seconds in two runs on the previous build. These samples capture the recovery behavior under the Cloud workload. Playback still needs continuous delivery and hardware timing checks.

## 03 / One timeline, two consumers

### Ownership and boundaries

Window → commands → validated Edit → durable revision. Manual gestures, transcript cuts and agent requests enter the same transaction path. The UI owns selection, scroll, hover and draft dragging. The project store owns committed edits. A preview worker never writes project state.

Edit + source metadata → plan for a time range → preview or export. Keep source mapping, layer order, retiming, effect parameters, caption intervals and gain envelopes in core. Preview may lower spatial quality. Export pins originals and full-quality settings. Both evaluate identical timing.

### Proposed contracts, independent of implementation language

Snapshot(revision, variant, edit, assetVersions) is immutable for the lifetime of a request. A version change includes file replacement even if the path is unchanged. Retain only active snapshots and release worker references on cancellation.

Plan(snapshot, startFrame, endFrame, quality) returns ordered video layers, mapped source timestamps, text, effects, audio spans and required lookaround. Use the existing render and retime functions as the reference. Add adapters incrementally and compare decoded output before switching consumers.

Apply(baseRevision, actions[]) returns either committed revision + changed spans + affected asset IDs, or a typed error with no change. Reject stale edits with the latest revision. Never silently replay an agent batch against a timeline changed by the user.

PreviewRequest(session, revision, generation, frame, mode) yields tagged pictures, audio blocks or errors. Increment generation on seek, stop, edit or variant switch. Validate tags at dequeue and presentation. A content cache may reuse bytes across revisions only when dependencies match.

### Time contract

Use integer output frames and half-open ranges [start, end). At 30 fps, frame 90 starts at 3 seconds. Map boundary f to floor(f × 48000 × denominator / numerator) audio samples using wide integers. Subtract adjacent boundaries to obtain lengths. Never accumulate rounded clip durations.

Preserve source presentation timestamps and stream offsets. For variable-rate inputs choose the frame covering the requested source instant. Use the existing retime evaluator for holds, reverse and speed curves. Test a split by comparing every mapped instant before and after.

## 04 / Interactive playback and sound

### Transport state machine

Paused → Seeking • A drag coalesces requests to the newest target. Present the nearest cached image as provisional. On release decode the exact target, even if the user pauses. Stepping one frame must never show a neighbouring frame as final.

Paused or Seeking → Priming → Playing • Request picture and sound concurrently. Begin when the target image and a short audio buffer are ready. Start with 80 ms of PCM and tune against underruns. Show a waiting indicator after 150 ms. Pause cancels pending starts and flushes device buffers.

Playing → Buffering or Failed • Drop late video frames to follow sound. After 100 ms of sustained video starvation request a fresh keyframe-based decode toward the current time. After 250 ms without recovery, pause both streams, refill and resume together. Bound retries and identify the failing asset.

### Audio clock and mixer

Use consumed device samples adjusted for output latency as the 1× clock. Schedule the latest picture due at that instant. For silent projects use a monotonic clock. On device loss pause and offer reselection. Preserve the current accelerated review path until speed and voiceover tests pass.

Decode sources to timestamped 48 kHz float PCM blocks. A worker mixes dialogue, music and effects into a bounded ring. The device callback only copies ready samples and reports consumption. No disk reads, process launches or allocations in the callback. An underrun produces silence, increments a counter and triggers coordinated rebuffering.

Cache dry source blocks separately from gain, fades, voice treatment and ducking. Invalidate both old and new spans plus filter tails and lookahead. For stateful filters restore a checkpoint or preroll from a safe boundary. For global normalisation retain final analysis and label provisional monitoring levels.

### Implementation decision

Prototype a device-clock adapter on macOS and Linux. Confirm Blood can expose safe callbacks and timing. If unavailable, isolate device I/O behind a small native helper with bounded PCM transport and sample-position reports. Keep the current WAV path selectable until identical joins, cancellation, voiceover and drift pass. Surface failed mixes explicitly.

## 05 / Media, proxies and scheduling

### Import without blocking the edit

Register a stable asset ID after probing streams, duration, time base, orientation, pixel aspect, colour metadata and audio layout. Display the item immediately. Generate thumbnail strips and multiresolution waveform peaks in visible-range order. Queue proxies and optional transcription separately. Every job exposes progress, retry and cancel.

Footage panel • Support bins, search, used status, multiselect and source preview. I and O define an inclusive visible selection converted to an exclusive end on insert. Show the destination track and duration before drop. Keep offline assets in place with Locate and Locate folder actions.

### Proxy recipe and correctness

Prototype 720p maximum height, no upscaling, short-GOP H.264 with a keyframe at most every half second. Compare seek time, CPU and disk with an intraframe alternative before settling. Preserve display geometry and map proxy frames back to original presentation timestamps. Keep original audio as the timing reference.

Validate duration, rotation, first and last frames and sampled timestamps at cut points. Reject ambiguous maps. For unsupported colour conversions or mismatched timing show original-quality fallback. Swap providers at a safe frame boundary without changing source references. Export always resolves originals.

### Resource limits and invalidation

Key derivatives by source fingerprint, stream, recipe version and decoder settings. Use size, modification time and content verification on replacement or uncertain matches. Key composed pictures by ordered visible inputs, mapped times, effects, font versions and resolution. Volume changes keep picture entries valid.

Initial budgets • 256 MiB decoded picture cache, 64 MiB PCM cache, two active video decoders plus one prefetch worker. At 1280 × 720 RGBA, 256 MiB fits about 72 frames before overhead. Track child processes separately. Reduce lookahead first under pressure.

Priorities • Current sound and target frame, upcoming cut, visible thumbnails, proxies, analysis. Yield background work during underruns. Write derivatives to temporary files, verify, then rename. Evict least recently used unpinned derivatives under a configurable disk cap. Low disk space suspends generation and preserves edits and originals.

## 06 / Timeline behaviour and edit safety

### One gesture, one undo

Extend core/lanes.blood, which already snaps and requests ripple trims on Main. Inventory existing actions before adding commands. Pointer down captures revision and original selection. Drag previews a plan without saving. Escape cancels. Release validates the whole plan and commits once. Keyboard, menu and AI invoke the same rules.

Selection • Click selects, Shift extends, marquee selects intersecting unlocked clips. Grouping affects selection. Linking couples timed moves and cuts. Expose temporary unlink with a visible sync offset. Lock rejects any operation requiring a change to that track. Never apply half a linked edit.

### Operations

Split at t only when start < t < end. Left retains its ID. Right gets a fresh ID and source mapping evaluated at t. Divide envelopes with interpolated boundary values. Preserve comment and word anchors by source occurrence. Reject boundary splits without creating undo entries.

Lift leaves a gap. Ripple removal closes it. Insert splits and shifts downstream content. Overwrite replaces only the destination interval and retains outside fragments. Roll moves a shared boundary within both source handles. Slip changes source in/out while preserving timeline bounds. Reject collisions unless an explicit overwrite is selected.

### Golden test at 30 fps

Input • Main and linked mic occupy [0,900). A caption occupies [240,300), an attached B-roll shot [270,360), a later title [420,480) and independent music [0,900). Remove [210,270) with ripple enabled. Show all affected tracks in the preview.

Expected • Main and mic now end at 840. Frame 210 maps to original 270. Caption becomes [210,240), B-roll [210,300), title [360,420). Music stays put. Warn that 60 frames of music extend beyond picture. Offer Trim to picture before export. A locked mic blocks the entire edit.

Attachment rule • Follow Main only for linked or explicitly attached material. Intersecting attachments lose the removed interval, fully covered items disappear and downstream items shift by the removed length. Flag partial words for review. Undo restores every ID, anchor and source range. Redo reproduces the result.

## 07 / The creator’s workspace

### Default layout

Left • Footage, bins, titles and graphics. Centre • Source or program monitor with timecode, play controls, quality and full screen. Right • Contextual inspector or collapsible assistant. Bottom • Resizable timeline, ruler, track controls, thumbnails and waveforms. Preserve layout across restarts. Keep transport accessible when panels collapse.

Navigation • Zoom around the pointer. Fit the project in one action. Scroll during playback only while follow mode is active. Show snap guides and the proposed trim duration. Use distinct shapes and labels for offline media, locked tracks and selection. Text input owns typing shortcuts.

Keyboard • Preserve existing Space, S, arrows, L and undo bindings. Add I/O for source marks, M for marker, N for snap, explicit Lift and Ripple Delete commands, copy/paste and zoom to fit. Check existing Delete behaviour before mapping it. Every command must be reachable through menus with visible shortcuts.

### Finish a talking-head edit

Sync • Select camera and microphone, estimate offset from waveform correlation, display confidence and audition the join. On ambiguity allow two matching markers and manual nudging. Link after approval and mute camera audio reversibly. Compare a sync point near the end to catch clock drift.

Mix • Draw peaks at the current zoom. Expose gain in dB, fade handles, automation, mute, solo and post-mix peak meters. Keep monitoring solo separate from export. Let creators extend dialogue beneath a cut by unlinking one edge. Preserve a visible offset and an action to restore sync.

Picture • Drag B-roll above Main without replacing dialogue. Offer fit, fill, crop, transform, opacity, colour and reset in the inspector. Store geometry in project coordinates. Interpolate keyframes using project time. Cross dissolves require handles on both clips. Offer a shorter valid duration when handles are insufficient.

Text • Add a title directly in the monitor, edit its duration on the timeline and preview safe margins. Generate or enter captions, correct words, split or merge cues, and export SRT or burn in. Flag overlaps and missing fonts. Verify corrected captions after a ripple edit and project reopen.

## 08 / Persistence, recovery and export

### Protect existing projects

Audit core/store.blood and the existing snapshot, variant and history paths before changing formats. Keep UI state and derived caches outside authoritative edits. Open old projects as copies during development. Require a migration only for durable fields such as attachment relationships. Give legacy clips defaults that preserve existing behaviour.

Commit contract • Validate revision and all actions under the existing writer protocol. Persist using the store’s recovery mechanism. Advance the saved indicator only after durable success. On a write failure keep the last valid revision, retain the unsaved proposal for retry and show the error. Prevent concurrent writers from replacing each other’s edits.

Recovery drill • Force termination before, during and after persistence. Reopen to either complete old or complete new revision. Verify undo, variants and asset IDs. Delete only generated caches in a disposable fixture and rebuild. Relink moved footage after checking stream shape, duration and identity. Reject ambiguous folder matches.

### Export state machine

Preflight → snapshot → render → verify → publish. Pin variant, revision, output range, originals, fonts and recipe. Allow edits to continue on a newer revision. Show which revision the export uses. Block missing originals, unreadable output paths and unsupported formats. Warn on black gaps, caption overlap, clipping and trailing audio.

Default recipe • 1920 × 1080, 30 fps progressive SDR Rec.709, H.264, yuv420p, AAC stereo at 48 kHz, MP4 fast start. Offer optional SRT. Use the current final loudness path and report measured output levels. Test a software encode as the reference before enabling hardware presets.

Render to a unique sibling temporary file. Report frames completed and allow cancellation. Close worker processes and remove only owned temporary files. Never overwrite a prior export on failure. Verify duration, streams and decode before atomic publication. Confirm intentional replacement.

### Preview parity

Use core/export_check.blood plus decoded fixture comparisons. Compare frame IDs at cuts, text timing, transforms and audio clicks after codec delay compensation. Allow compression differences. Require exact cut frames and sync within one frame. Preserve failed-run diagnostics locally with an explicit option to share.

## 09 / Implementation backlog

### Start from a reproducible build

Follow README setup for the checkout. Pin Blood, packages and FFmpeg versions in the run report. Run blood check, blood test core, blood build red.main -o red and ./red doctor. Build the CLI with blood build red.cli.main -o /tmp/red-cli. Record pre-existing failures before changing behaviour.

### Pull requests in dependency order

R01 • Desktop traces and fixture (§02). Run python3 tools/benchmark_preview.py --uhd alongside real desktop trials. Deliver a baseline report, raw event schema and ranked bottlenecks. No playback behaviour changes.

R02 • Snapshot and generation tags (§03). Depends on R01. Exercise 100 rapid seeks, stop during priming, variant switch and undo during decode. No stale picture, sound or orphan process. Keep the old transport selectable.

R03 • Media jobs and proxies (§05). Depends on R02. Verify variable-rate phone footage, rotation, replacement, low disk and cache eviction. Compare original and proxy cut identities. Fall back per asset.

R04 • Audio transport (§04). Depends on R02. Prove sample-clock access first. Land buffered playback, then incremental mixing behind a switch. Test device loss, repeated trims, ducking boundaries, silence, speed changes and voiceover. Compare against final WAV.

R05 • Video scheduling (§04). Integrate R03 and R04. Tune prefetch at cuts and profile process startup. Add persistent decoder workers only if measured misses remain. Demonstrate §10 targets before switching defaults.

R06 • Edit semantics (§06). Can start after R01. Add golden transaction tests, locked-track rejection, stale agent batch and one-step undo. Ship commands before gesture bindings. Run tools/test_agent.py against the CLI.

R07 • Workspace (§07). Integrate R03, R04 and R06. Complete the external mic, B-roll, title and caption workflow using menus and keyboard. Test focus and existing shortcuts.

R08 • Recovery and delivery (§08). Begin fault tests early. Run test_relink.py, test_frames.py, test_retime.py, test_corrections.py and test_package.py from tools with the CLI path. Attach decoded comparisons and recovery logs.

R09 • Release trial (§10). Requires R05–R08. Leave new transport opt-in on platforms that miss gates. Ship no project migration without backup and rollback evidence.

## 10 / Release test and sign-off

### Proposed performance gates

Reference machine • Start with an Apple Silicon M1, 16 GB, local SSD, macOS 15 and wired audio. Record the creator’s actual machine as a second profile. Before claiming Linux support, repeat on a named Linux CPU, GPU, distribution and audio backend. Report results separately.

Warm p95 • Input to first moving picture ≤150 ms, pause ≤50 ms, cached seek ≤50 ms, uncached proxy seek ≤200 ms, trim-to-play after pressing Space ≤200 ms. Report cold import and first proxy build separately. A provisional image does not count as a completed seek.

Continuous • Play a 30-minute fixture at 1× with under 1% missed display frames, zero audio underruns, zero unexplained freezes over 250 ms and absolute flash-to-click error below 33.3 ms throughout. Repeat with analysis queued. Count missed deadlines against 30 fps output, excluding deliberate seeks. Record peak RSS and verify cache limits after three loops.

### End-to-end creator trial

1 • Import 45 minutes of 4K footage, separate mic, 20 B-roll shots, five stills, logo, music and effects. Organise bins, preview sources and synchronise sound. Begin editing while background work runs.

2 • Build a 12–15 minute rough cut. Remove pauses, roll joins and insert pickups. Add B-roll without interrupting speech. Make a J-cut, automate music, correct exposure, animate a punch-in and add a lower third. Correct captions and check them after a recut.

3 • Save a variant. Attempt a stale agent edit on a test copy. Verify rejection. Force quit after a confirmed save, reopen, move and relink media. Confirm the original variant remains intact. Watch the entire edit and revise one join.

4 • Cancel an export and retry. Play the MP4 in an independent player, inspect first and last frames, cuts, audio sync and SRT. Record every workaround and every point where another editor was needed.

### Decision record

Personal pass • Creator completes the trial entirely in Red. Beta pass • Three independent creators complete it without developer assistance, each supported platform passes its gates, and no unresolved data loss, crash, sync or incorrect export remains. Record build SHA, fixture, traces, output checks, failures, owner and go/no-go decision.

