#!/usr/bin/env python3
"""Writes core/fonts.blood: the two caption fonts and the widths used to wrap lines.

Run it after changing a file in fonts/:  pip install fonttools && python3 tools/embed_fonts.py
"""
import base64
import pathlib

from fontTools.ttLib import TTFont

root = pathlib.Path(__file__).resolve().parent.parent
out = [
    "/// Archivo, by The Archivo Project Authors, under the SIL Open Font License (fonts/OFL.txt).",
    "/// Made by tools/embed_fonts.py; do not edit by hand.",
    "namespace red",
    "",
]
for name, file in (("SEMIBOLD", "Archivo-SemiBold.ttf"), ("EXTRABOLD", "Archivo-ExtraBold.ttf")):
    path = root / "fonts" / file
    font = TTFont(path)
    cmap, hmtx, em = font.getBestCmap(), font["hmtx"], font["head"].unitsPerEm
    widths = [round(hmtx[cmap[c]][0] * 1000 / em) for c in range(32, 127)]
    out.append("/// Widths of the characters from space to `~`, in thousandths of the text size.")
    out.append(f"pub const {name}_WIDTHS: [i64; {len(widths)}] = [{', '.join(map(str, widths))}]")
    out.append(f"pub const {name}_BASE64: str = \"{base64.b64encode(path.read_bytes()).decode()}\"")
    out.append("")
(root / "core" / "fonts.blood").write_text("\n".join(out).rstrip() + "\n")
