"""Run with python3 tools/test_audio_sections.py. Requires FFmpeg."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


class AudioSections(unittest.TestCase):
    def test_level_change_silence_and_partial_tail(self):
        with tempfile.TemporaryDirectory() as folder:
            source = Path(folder) / "levels.wav"
            subprocess.run([
                "ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i",
                "sine=frequency=1000:sample_rate=48000:duration=1,asplit[a][b];"
                "[a]volume=0.1[quiet];anullsrc=r=48000:cl=mono:d=0.5[s];"
                "[quiet][b][s]concat=n=3:v=0:a=1", source
            ], check=True)
            script = Path(__file__).with_name("audio_sections.py")
            rows = json.loads(subprocess.check_output(
                [sys.executable, script, source, "--seconds", "1"], timeout=30))
            self.assertEqual([(r["start_s"], r["end_s"]) for r in rows],
                             [(0, 1), (1, 2), (2, 2.5)])
            for key in ("integrated_lufs", "true_peak_dbtp"):
                self.assertAlmostEqual(rows[1][key] - rows[0][key], 20, delta=0.3)
                self.assertIsNone(rows[2][key])


if __name__ == "__main__":
    unittest.main()
