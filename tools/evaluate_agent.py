"""Run real Red tools against local fixtures without invoking a language model."""
import argparse
import json
from pathlib import Path
import statistics
import sys
import tempfile
import time
import traceback

import test_agent
import test_corrections
import test_export
import test_feedback
import test_recordings


SCENARIOS = [
    ("retakes", test_recordings.evaluate, "Hook, story order, source timing and undo"),
    ("captions", test_corrections.evaluate, "Corrected names after recuts and regeneration"),
    ("feedback", test_feedback.evaluate, "Only the requested title and comment change"),
    ("protected", test_agent.bounded, "Protected and stale plans leave the timeline intact"),
    ("recovery", test_agent.smoke, "Offline footage, saved cuts and revision checks"),
    ("exports", test_export.evaluate, "Detect damaged, stale or incomplete exports"),
]


def run(red, name, evaluate, criterion):
    events = []
    print(f"\n{name} — {criterion}", flush=True)
    start = time.monotonic()
    passed = False
    try:
        with tempfile.TemporaryDirectory() as tmp:
            evaluate(red, Path(tmp), events)
        passed = bool(events) and all(e["outcome"] != "failed" for e in events)
    except Exception:
        traceback.print_exc()
    duration = round(time.monotonic() - start, 3)
    failures = sum(e["outcome"] == "failed" for e in events)
    refusals = sum(e["outcome"] == "expected_refusal" for e in events)
    print(f"{'PASS' if passed else 'FAIL'}  {duration}s  {len(events)} calls  "
          f"{refusals} expected refusals  {failures} unexpected tool outcomes", flush=True)
    return {"scenario": name, "criterion": criterion, "passed": passed, "seconds": duration,
            "calls": len(events), "expected_refusals": refusals, "unexpected": failures,
            "median_call_ms": statistics.median(e["ms"] for e in events) if events else None,
            "events": events}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("red", type=Path)
    parser.add_argument("--report", type=Path, help="write results to a new JSON file")
    args = parser.parse_args()
    if not __debug__:
        parser.error("Run without -O so fixture assertions are enabled.")
    if args.report and args.report.exists():
        parser.error("Choose a new report file.")
    red = args.red.resolve(strict=True)
    results = [run(red, *scenario) for scenario in SCENARIOS]
    passed = sum(r["passed"] for r in results)
    print(f"\n{passed}/{len(results)} scenarios passed.")
    if args.report:
        with args.report.open("x") as out:
            json.dump({"passed": passed, "scenarios": results}, out, indent=2)
            out.write("\n")
    return int(passed != len(results))


if __name__ == "__main__":
    sys.exit(main())
