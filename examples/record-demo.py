#!/usr/bin/env python3
"""Records examples/run-demo.sh as an animated terminal SVG (docs/assets/demo.svg).

    python3 examples/record-demo.py [--out docs/assets/demo.svg] [-- run-demo.sh arguments]

Runs the real demo, then replays its output at a readable, fixed pace: lines appear one by
one, commands and section headers pause a little longer, and the window scrolls like a
terminal. The result is a self-contained SVG with CSS animation (no fonts, scripts or
images), which GitHub renders in a README like a GIF. Standard library only.
"""
import argparse
import html
import os
import pathlib
import re
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
COLS, ROWS = 112, 30
FONT_SIZE, CHAR_W, LINE_H = 13, 7.83, 17
PAD_X, PAD_TOP, PAD_BOTTOM, BAR = 16, 14, 14, 30
BACKGROUND, FOREGROUND = "#0d1117", "#c9d1d9"
COLORS = {"31": "#ff7b72", "32": "#7ee787", "33": "#e3b341", "36": "#79c0ff"}
SGR = re.compile(r"\x1b\[([0-9;]*)m")
HOLD_AT_END = 8.0


def run_demo(extra):
    with tempfile.TemporaryDirectory(prefix="full-speckit-record-") as folder:
        env = dict(os.environ, DEMO_COLOR="1")
        result = subprocess.run(["bash", str(ROOT / "examples" / "run-demo.sh"), "--dir", folder, *extra],
                                capture_output=True, text=True, env=env)
        output = result.stdout + result.stderr
        if result.returncode != 0:
            sys.exit(f"run-demo.sh failed ({result.returncode}):\n{output}")
    # Hide the machine-specific temporary path in the closing lines.
    output = re.sub(r"\S*/full-speckit-record-[^/\s]+/", "/tmp/demo/", output)
    return output.rstrip("\n").split("\n")


def spans(line):
    """Splits a line with ANSI SGR codes into (text, color, bold, dim) runs, cut to COLS."""
    result, color, bold, dim, position, used = [], None, False, False, 0, 0
    for match in list(SGR.finditer(line)) + [None]:
        end = match.start() if match else len(line)
        text = line[position:end]
        if text and used < COLS:
            text = text[:COLS - used]
            used += len(text)
            result.append((text, color, bold, dim))
        if match is None:
            break
        for code in (match.group(1) or "0").split(";"):
            if code in ("", "0"):
                color, bold, dim = None, False, False
            elif code == "1":
                bold = True
            elif code == "2":
                dim = True
            elif code in COLORS:
                color = COLORS[code]
        position = match.end()
    return result


def delay_after(plain):
    if plain.startswith("== "):
        return 1.1
    if plain.startswith("$ bash install.sh"):
        return 2.2  # the real install takes about 40 seconds
    if plain.startswith("$ "):
        return 0.55
    if plain.startswith("[gate]"):
        return 0.8
    if plain.startswith("|"):
        return 0.12
    return 0.28


def render(lines):
    plain = [SGR.sub("", line) for line in lines]
    times, clock = [], 0.6
    for text in plain:
        times.append(clock)
        clock += delay_after(text)
    total = clock + HOLD_AT_END
    width = round(PAD_X * 2 + COLS * CHAR_W)
    view_h = ROWS * LINE_H
    height = BAR + PAD_TOP + view_h + PAD_BOTTOM

    def pct(t):
        return f"{100 * t / total:.3f}%"

    scroll, curtain = [f"0%{{transform:translateY(0px)}}"], [f"0%{{transform:translateY(0px)}}"]
    for count, t in enumerate(times, start=1):
        offset = max(0, count - ROWS)
        scroll.append(f"{pct(t)}{{transform:translateY({-offset * LINE_H}px)}}")
        curtain.append(f"{pct(t)}{{transform:translateY({(count - offset) * LINE_H}px)}}")
    scroll.append(f"100%{{transform:translateY({-max(0, len(lines) - ROWS) * LINE_H}px)}}")
    curtain.append(f"100%{{transform:translateY({min(len(lines), ROWS) * LINE_H}px)}}")

    body = []
    for index, line in enumerate(lines):
        y = (index + 1) * LINE_H - 4
        parts = []
        for text, color, bold, dim in spans(line):
            style = []
            if color:
                style.append(f"fill:{color}")
            if bold:
                style.append("font-weight:700")
            if dim:
                style.append("opacity:.6")
            attribute = f' style="{";".join(style)}"' if style else ""
            parts.append(f"<tspan{attribute}>{html.escape(text, quote=False)}</tspan>")
        if parts:
            body.append(f'<text y="{y}">{"".join(parts)}</text>')

    timing = f"{total:.2f}s steps(1,end) infinite"
    return f"""<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}" role="img" aria-label="Full Speckit demo: offline install, gated delivery of a sample feature, tests, traceability and drift detection">
<title>Full Speckit demo</title>
<style>
text{{font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,'Liberation Mono',monospace;font-size:{FONT_SIZE}px;fill:{FOREGROUND};white-space:pre}}
#scroll{{animation:scroll {timing}}}
#curtain{{animation:curtain {timing}}}
@keyframes scroll{{{"".join(scroll)}}}
@keyframes curtain{{{"".join(curtain)}}}
</style>
<rect width="{width}" height="{height}" rx="8" fill="{BACKGROUND}"/>
<rect width="{width}" height="{BAR}" rx="8" fill="#161b22"/><rect y="{BAR - 8}" width="{width}" height="8" fill="#161b22"/>
<circle cx="18" cy="15" r="6" fill="#ff5f57"/><circle cx="38" cy="15" r="6" fill="#febc2e"/><circle cx="58" cy="15" r="6" fill="#28c840"/>
<text x="{width / 2}" y="19" text-anchor="middle" style="fill:#8b949e">bash examples/run-demo.sh</text>
<svg x="{PAD_X}" y="{BAR + PAD_TOP}" width="{width - 2 * PAD_X}" height="{view_h}">
<g id="scroll">
{chr(10).join(body)}
</g>
<rect id="curtain" width="100%" height="{(len(lines) + ROWS) * LINE_H}" fill="{BACKGROUND}"/>
</svg>
</svg>
"""


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--out", type=pathlib.Path, default=ROOT / "docs" / "assets" / "demo.svg")
    parser.add_argument("demo_args", nargs="*", help="arguments for run-demo.sh (after --)")
    args = parser.parse_args(argv)
    lines = run_demo(args.demo_args)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(render(lines), encoding="utf-8")
    print(f"wrote {args.out} ({len(lines)} lines, {args.out.stat().st_size // 1024} KB)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
