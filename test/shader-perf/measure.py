#!/usr/bin/env python3
"""
Measure what custom shaders cost: frame rate, CPU and GPU time and, on
macOS, power.

Each CONFIG is a Ghostty config file with the settings to compare, usually
`custom-shader` lines. Every config runs in a fresh, isolated Ghostty
window (see base.conf) with each --app, and the runs alternate across
rounds so drift in clocks and temperature affects them all equally:

    test/shader-perf/measure.py --app old/ghostty --app new/ghostty \\
        plain.conf tuned.conf

Each run is under a workload, see WORKLOADS, and --workload picks them.
The focus a workload needs is set after Ghostty starts. Leave the machine
alone while it runs.

The frame statistics come from Ghostty itself (GHOSTTY_RENDERER_STATS);
builds without them get only power numbers. Power comes from powermetrics,
which needs sudo without a password, for example with this line in
/etc/sudoers.d/powermetrics:

    <user> ALL=(root) NOPASSWD: /usr/bin/powermetrics

Without it, or on other platforms, power is skipped.
"""

import argparse
import json
import os
import plistlib
import platform
import re
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent

# What the terminal does during a run, and whether its window is focused.
# The commands can run the Ghostty binary being measured as
# $GHOSTTY_BENCH_APP. Ghostty runs a command with `exec`, so shell syntax
# such as a loop needs its own shell.
WORKLOADS = {
    # Nothing happens.
    "idle": ("direct:/bin/cat", True),
    # Steady output: a line every 50 ms.
    "busy": ("/bin/sh -c 'while :; do date +%T; sleep 0.05; done'", True),
    # A big file is printed over and over, as fast as the terminal reads it.
    # The time from one line in $GHOSTTY_BENCH_COUNT to the next is one file.
    "cat": (
        "/bin/sh -c 'while :; do cat \"$GHOSTTY_BENCH_FILE\";"
        " echo >> \"$GHOSTTY_BENCH_COUNT\"; done'",
        True,
    ),
    # The ghost animation from ghostty.org, redrawing the terminal 30
    # times a second. It hides the cursor.
    "boo": ('"$GHOSTTY_BENCH_APP" +boo', True),
    # The cursor jumps between two distant cells every 2 seconds, with no
    # other output.
    "cursor": (
        "/bin/sh -c 'printf \"\\033[2J\"; while :; do sleep 2;"
        " printf \"\\033[5;10H\"; sleep 2; printf \"\\033[40;150H\"; done'",
        True,
    ),
    # Nothing happens, and no Ghostty window is focused.
    "unfocused": ("direct:/bin/cat", False),
}

# How long after starting Ghostty to set the focus, in seconds.
FOCUS_DELAY = 2

STATS_LINE = re.compile(r"renderer_stats\): (.*)$")


def default_app():
    if platform.system() == "Darwin":
        return "/Applications/Ghostty.app/Contents/MacOS/ghostty"
    return "ghostty"


def label(app):
    """A short name for an app: the directory holding Ghostty.app, or the
    path itself."""
    path = Path(app)
    for parent in path.parents:
        if parent.suffix == ".app":
            return parent.parent.name
    return app


def power_available():
    if platform.system() != "Darwin":
        return False
    result = subprocess.run(
        ["sudo", "-n", "/usr/bin/powermetrics", "-n", "1", "-i", "100"],
        capture_output=True,
    )
    return result.returncode == 0


def write_big_file(path, size=5_000_000):
    """Writes the file of the `cat` workload, the same every time: lines of
    different lengths like those of a build log, some with colors or
    characters that aren't ASCII."""
    lines = []
    for i in range(1000):
        line = f"{i:6} src/module{i % 37}.zig:{i * 7 % 900}: " + "word " * (i % 23)
        if i % 4 == 0:
            line = f"\033[3{i % 7 + 1}m{line}\033[0m"
        if i % 10 == 0:
            line += "\u2713 \u00e9t\u00e9 \u65e5\u672c"
        lines.append(line + "\n")
    block = "".join(lines).encode()
    Path(path).write_bytes(block * (size // len(block) + 1))


def launch(app, config, workload, log, tmp):
    command, _ = WORKLOADS[workload]
    env = dict(os.environ)
    env["GHOSTTY_RENDERER_STATS"] = "1"
    env["GHOSTTY_LOG"] = "stderr"
    env["GHOSTTY_BENCH_APP"] = app
    env["GHOSTTY_BENCH_FILE"] = str(tmp / "big.txt")
    env["GHOSTTY_BENCH_COUNT"] = str(tmp / "count")
    return subprocess.Popen(
        [
            app,
            "--config-default-files=false",
            f"--config-file={HERE / 'base.conf'}",
            f"--config-file={config}",
            f"--command={command}",
        ],
        stdout=log,
        stderr=subprocess.STDOUT,
        env=env,
    )


def sample_power(seconds, pid):
    """Averages powermetrics over `seconds` one-second samples. Returns GPU
    power in mW, and the CPU time and wakeups of `pid` if given."""
    out = subprocess.run(
        [
            "sudo", "-n", "/usr/bin/powermetrics",
            "--samplers", "cpu_power,gpu_power,tasks",
            "--show-process-energy",
            "-i", "1000", "-n", str(seconds + 1),
            "-f", "plist",
        ],
        capture_output=True,
        check=True,
    ).stdout

    rows = []
    for chunk in out.split(b"\0"):
        if not chunk.strip():
            continue
        sample = plistlib.loads(chunk.strip())
        row = {"gpu_mw": sample["processor"]["gpu_power"]}
        for task in sample["tasks"]:
            if pid is not None and task["pid"] == pid:
                row["app_cpu_ms"] = task["cputime_ms_per_s"]
                row["wakeups"] = (
                    task["intr_wakeups_per_s"] + task["idle_wakeups_per_s"]
                )
        rows.append(row)

    # The first sample covers the time before powermetrics started.
    return average(rows[1:])


def parse_stats(log_path, skip):
    """Averages the renderer_stats lines, skipping the first `skip`.
    Ghostty logs one a second (GHOSTTY_RENDERER_STATS=1), so that's `skip`
    seconds."""
    rows = []
    for line in Path(log_path).read_text(errors="replace").splitlines():
        match = STATS_LINE.search(line)
        if not match:
            continue
        row = {}
        for field in match.group(1).split():
            key, _, value = field.partition("=")
            if key == "shaders":
                runs = [float(v) for v in value.split(",") if v]
                for i, v in enumerate(runs):
                    row[f"shader{i}"] = v
                row["shader_count"] = len(runs)
            elif value != "-":
                row[key] = float(value)
        rows.append(row)
    return average(rows[skip:])


def average(rows):
    keys = sorted({k for row in rows for k in row})
    return {
        k: round(statistics.mean(row[k] for row in rows if k in row), 2)
        for k in keys
    }


def focus(app, focused):
    """Makes the Ghostty being measured the active app, which focuses its
    window, or makes another app active so that no window is focused. A
    Ghostty started from a script isn't always active."""
    if platform.system() != "Darwin":
        if not focused:
            print("can't unfocus Ghostty on this platform", file=sys.stderr)
        return
    bundle = next((p for p in Path(app).parents if p.suffix == ".app"), None)
    if focused and bundle is None:
        return
    # For an app that's running, `open` activates it rather than starting
    # another one.
    target = str(bundle) if focused else "Finder"
    subprocess.run(["open", "-a", target], check=False)


def run(app, config, workload, args, power):
    with (
        tempfile.NamedTemporaryFile("w+", suffix=".log") as log,
        tempfile.TemporaryDirectory() as tmp,
    ):
        tmp = Path(tmp)
        big, count = tmp / "big.txt", tmp / "count"
        count.touch()
        if workload == "cat":
            write_big_file(big)
        proc = launch(app, config, workload, log, tmp)
        try:
            time.sleep(FOCUS_DELAY)
            focus(app, WORKLOADS[workload][1])
            time.sleep(args.warmup)
            printed, started = count.stat().st_size, time.monotonic()
            if power:
                result = sample_power(args.seconds, proc.pid)
            else:
                time.sleep(args.seconds)
                result = {}
            if workload == "cat":
                printed = count.stat().st_size - printed
                result["mb_s"] = round(
                    printed * big.stat().st_size / 1e6
                    / (time.monotonic() - started), 2,
                )
        finally:
            proc.terminate()
            proc.wait(timeout=10)
        result.update(parse_stats(log.name, FOCUS_DELAY + args.warmup))
    return result


def baseline(args):
    """GPU power with no Ghostty running, to compare each run with."""
    time.sleep(args.warmup)
    return sample_power(args.seconds, None)["gpu_mw"]


def main():
    parser = argparse.ArgumentParser(
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    parser.add_argument("configs", nargs="+", metavar="CONFIG")
    parser.add_argument(
        "--app", action="append",
        help=f"Ghostty binary to measure, repeat to compare (default: {default_app()})",
    )
    parser.add_argument(
        "--rounds", type=int, default=2,
        help="times to run every config, app and workload (default: 2)",
    )
    parser.add_argument(
        "--seconds", type=int, default=20,
        help="seconds measured per run (default: 20)",
    )
    parser.add_argument(
        "--warmup", type=int, default=5,
        help="seconds to wait before measuring (default: 5)",
    )
    parser.add_argument(
        "--workload", action="append", choices=[*WORKLOADS, "all"],
        help="what the terminal does, repeat to run several (default: idle)",
    )
    parser.add_argument("--output", help="also write each run as JSON lines")
    args = parser.parse_args()
    apps = args.app or [default_app()]
    workloads = args.workload or ["idle"]
    if "all" in workloads:
        workloads = list(WORKLOADS)

    power = power_available()
    if not power:
        print("powermetrics unavailable, skipping power", file=sys.stderr)

    results = {}
    runs = []
    baselines = []
    for n in range(args.rounds):
        if power:
            baselines.append(baseline(args))
            print(f"round {n + 1}: idle GPU {baselines[-1]} mW", file=sys.stderr)
        for workload in workloads:
            for config in args.configs:
                for app in apps:
                    result = run(app, config, workload, args, power)
                    key = (label(app), Path(config).stem, workload)
                    results.setdefault(key, []).append(result)
                    runs.append({
                        "app": app, "config": config, "workload": workload,
                        "round": n, **result,
                    })
                    print(
                        f"round {n + 1}: {key[1]} {workload} {app}: {result}",
                        file=sys.stderr,
                    )

    if args.output:
        with open(args.output, "w") as out:
            for r in runs:
                out.write(json.dumps(r) + "\n")

    columns = ["fps", "draws", "draw_ms", "gpu_ms", "gpu_mw", "app_cpu_ms", "wakeups", "mb_s"]
    print(
        f"{'config':<16} {'workload':<10} {'app':<24}"
        + "".join(f"{c:>11}" for c in columns)
        + "  shaders"
    )
    means = {key: average(rows) for key, rows in results.items()}
    for (app, name, workload), mean in means.items():
        shaders = ",".join(
            f"{mean[f'shader{i}']:g}"
            for i in range(int(mean.get("shader_count", 0)))
        )
        print(
            f"{name:<16} {workload:<10} {app:<24}"
            + "".join(
                f"{mean[c]:>11.1f}" if c in mean else f"{'-':>11}"
                for c in columns
            )
            + f"  {shaders}"
        )
    print(
        "\nPer second: frames, draw calls, ms spent in draw calls (including "
        "waits), ms of GPU time, mW of GPU power, ms of CPU time of the whole "
        "app, app wakeups, and MB the terminal read with the cat workload.",
    )
    if baselines:
        print(
            f"GPU power with no Ghostty running: "
            f"{statistics.mean(baselines):.1f} mW. It varies by tens of mW "
            "between samples, so compare runs rather than subtracting it.",
        )


if __name__ == "__main__":
    main()
