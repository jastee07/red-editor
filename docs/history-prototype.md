# Smaller undo steps

Run `python3 -B tools/benchmark_history.py /path/to/red-cli` from the repository root. The program creates a disposable project. It never opens an existing project.

The default fixture starts with 200 one-second titles. Each of 30 rounds splits and renames a title in one agent edit, then makes a ripple cut from the CLI. The fixture rejects a stale revision and walks the real undo and redo stack. Separately, the prototype replays those same saved steps in both directions and checks each decoded object against the original snapshot.

## What the prototype stores

Keep the first snapshot. For each changed track, skip the unchanged prefix. At the end of the track, find clips with the same content and a common shift in start time. Record that shift and the removed and inserted middle clips. Also record changed project fields, including the next ID. Fall back to a pair of full states for structural track changes.

## What to measure

The byte totals count JSON payloads. They exclude filesystem allocation, the active project file, transcripts and media. Replay memory counts peak Python allocations with the encoded patches already available, excluding their construction and storage. It is a comparison of the two replay routines. Measure the native app separately before using this as a memory budget.

## Before changing live history

Keep independent checkpoints so a missing step cannot break the rest of history. Record parent step IDs and verify them during replay. Preserve the project lock, revision checks, protected ranges, media retention and the highest ID issued so far. Test crash recovery both before and after checkpoint rotation, including the 300-step retention boundary and branching after undo. Compare seek latency and recovery time with the snapshot implementation.

## Reference run

On Linux with Blood 0.0.22 and Red at 28323a4, the 61 saved states used 4,253,639 bytes as snapshots and 140,322 bytes as one snapshot plus patches. Peak traced replay allocations were 572,993 and 314,764 bytes respectively. Every reconstructed state matched. This fixture favors edits that shift a long unchanged tail. Wholesale replacement of clips can make a reversible patch larger than a snapshot.
