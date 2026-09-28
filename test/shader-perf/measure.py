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
With --check, only the workloads a config has expected rates for are run,
and the rates checked. They come from comment lines in it such as:

    # expect idle: shaders=1,15,30,0 fps=29..32 draws<=36

A value is `key=value` (within --tolerance), `key=low..high`, `key<=value`
or `key>=value`. `shaders=` lists one value or range per custom shader.
The focus a workload needs is checked too, so a run that lost focus, for
example to a click elsewhere, fails instead of giving wrong numbers. Leave
the machine alone while it runs.

The frame statistics come from Ghostty itself (GHOSTTY_RENDERER_STATS);
builds without them get only power numbers. A config that a build can't
load, such as one with the fork's options in an upstream build, is skipped
for that build. Power comes from powermetrics,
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
import signal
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
    # Nothing happens after the config is reloaded once.
    "reload": ("direct:/bin/cat", True),
    # The cursor jumps once, before measuring, and then nothing happens.
    "jump": ("/bin/sh -c 'sleep 4; printf \"\\033[20;60H\"; exec cat'", True),
    # Once, before measuring, the cursor stops at the start of a line for
    # an instant, as it does on enter until the shell has written its prompt.
    "enter": (
        "/bin/sh -c 'sleep 4; printf \"\\033[20;80H\"; sleep 1;"
        " printf \"\\033[21;1H\"; sleep 0.03; printf \"\\033[21;20H\"; exec cat'",
        True,
    ),
    # Every 4 seconds a character is typed, over the one before.
    "wake": (
        "/bin/sh -c 'while :; do sleep 4; printf \"x\\b\"; done'",
        True,
    ),
    # The window gets narrower once, before measuring, and then nothing
    # happens.
    "resize": (
        "/bin/sh -c 'sleep 4; printf \"\\033[8;45;100t\"; exec cat'",
        True,
    ),
    # Nothing happens, on battery or in Low Power Mode. Skipped otherwise.
    "battery": ("direct:/bin/cat", True),
}

# Workloads that only check something, so configs that expect nothing of them
# skip them.
CHECKS = {"reload", "jump", "enter", "wake", "resize", "battery"}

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


def saving_power():
    """Whether the Mac runs on battery or in Low Power Mode, when
    custom-shader-power-saving-fps applies."""
    if platform.system() != "Darwin":
        return False
    source, settings = (
        subprocess.run(["pmset", "-g", *args], capture_output=True, text=True).stdout
        for args in (["batt"], [])
    )
    return "'Battery Power'" in source or bool(
        re.search(r"^\s*lowpowermode\s+1", settings, re.M)
    )


# Prints the number of the window of the process given as argument.
WINDOW_ID = """
ObjC.import("CoreGraphics");
function run([pid]) {
  const list = ObjC.deepUnwrap(
    ObjC.castRefToObject($.CGWindowListCopyWindowInfo(1, 0)));
  const mine = list.filter(
    (w) => w.kCGWindowOwnerPID == pid && w.kCGWindowLayer == 0);
  return mine.length ? mine[0].kCGWindowNumber : "";
}
"""


def screenshot(pid, path):
    """Saves a picture of the window of a process, to look for what the
    rates don't show, such as a scene that's cropped or upside down, or a
    trail that isn't cleared. Needs the Screen Recording permission."""
    window = subprocess.run(
        ["osascript", "-l", "JavaScript", "-e", WINDOW_ID, str(pid)],
        capture_output=True, text=True,
    ).stdout.strip()
    if not window or subprocess.run(
        ["screencapture", "-x", "-o", "-l", window, str(path)],
        capture_output=True,
    ).returncode:
        print(
            f"no screenshot for {path}: does the terminal app running this"
            " have the Screen Recording permission?",
            file=sys.stderr,
        )


def marked(path):
    """The part of a picture that has the color of shaders/mark.glsl, in
    percent."""
    with tempfile.NamedTemporaryFile(suffix=".bmp") as bmp:
        subprocess.run(
            ["sips", "-s", "format", "bmp", str(path), "--out", bmp.name],
            capture_output=True, check=True,
        )
        data = Path(bmp.name).read_bytes()
    start = int.from_bytes(data[10:14], "little")
    width = int.from_bytes(data[18:22], "little")
    height = abs(int.from_bytes(data[22:26], "little", signed=True))
    size = int.from_bytes(data[28:30], "little") // 8
    stride = (width * size + 3) // 4 * 4
    # Every 8th pixel of every 8th row is plenty.
    hits = total = 0
    for y in range(0, height, 8):
        for x in range(0, width, 8):
            blue, green, red = data[(i := start + y * stride + x * size):i + 3]
            hits += red > 180 and blue > 180 and green < 100
            total += 1
    return round(100 * hits / total, 2)


def loads(app, config):
    """Whether `app` accepts `config`. Upstream builds don't have the
    fork's options."""
    return subprocess.run(
        [app, "+validate-config", f"--config-file={Path(config).resolve()}"],
        capture_output=True,
    ).returncode == 0


def is_front(pid):
    """1 if the process is the active app, else 0. None if unknown."""
    if platform.system() != "Darwin":
        return None
    front = subprocess.run(
        ["lsappinfo", "front"], capture_output=True, text=True
    ).stdout.strip()
    info = subprocess.run(
        ["lsappinfo", "info", "-only", "pid", front],
        capture_output=True, text=True,
    ).stdout
    match = re.search(r"=(\d+)", info)
    return int(int(match.group(1)) == pid) if match else None


def run(app, config, workload, args, power, picture=None):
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
            if workload == "reload":
                proc.send_signal(signal.SIGUSR2)
            time.sleep(args.warmup)
            front = [is_front(proc.pid)]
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
            front.append(is_front(proc.pid))
            if picture:
                screenshot(proc.pid, picture)
        finally:
            proc.terminate()
            proc.wait(timeout=10)
        # Builds without frame statistics don't log their focus.
        if None not in front:
            result["focused"] = sum(front) / len(front)
        result.update(parse_stats(log.name, FOCUS_DELAY + args.warmup))
    if picture and picture.exists():
        result["marked"] = marked(picture)
    if result.get("focused", wanted := float(WORKLOADS[workload][1])) != wanted:
        print(f"WRONG FOCUS: {config} {workload} {app}", file=sys.stderr)
    return result


def parse_expectations(config):
    """Reads the `# expect <workload>: ...` lines of a config, as a dict
    of workload to a list of (key, op, low, high)."""
    expectations = {}
    for line in Path(config).read_text().splitlines():
        match = re.match(r"\s*#\s*expect\s+(\w+)\s*:(.*)$", line)
        if not match:
            continue
        checks = expectations.setdefault(match.group(1), [])
        for item in match.group(2).split():
            parts = re.match(r"(\w+)(<=|>=|=)([\d.,]+)$", item)
            if not parts:
                sys.exit(f"{config}: can't read expectation {item!r}")
            key, op, value = parts.groups()
            if key == "shaders":
                for i, v in enumerate(value.split(",")):
                    checks.append((f"shader{i}", op, *bounds(v)))
                checks.append(("shader_count", "=", i + 1, i + 1))
            else:
                checks.append((key, op, *bounds(value)))
    return expectations


def bounds(value):
    """A value or a range `low..high`, as (low, high)."""
    low, _, high = value.partition("..")
    return float(low), float(high or low)


def check(mean, checks, focused, tolerance):
    """Returns the failed checks as messages."""
    failures = []
    checks = checks + [("focused", "=", float(focused), float(focused))]
    for key, op, low, high in checks:
        value = mean.get(key)
        if value is None and key == "marked":
            continue
        if value is None:
            failures.append(f"{key} missing")
            continue
        if op == "<=":
            ok = value <= high
        elif op == ">=":
            ok = value >= low
        else:
            # A single rate gets a relative tolerance of at least half a
            # frame a second.
            slack = 0.0
            if low == high and key not in ("focused", "shader_count"):
                slack = max(high * tolerance, 0.5)
            ok = low - slack <= value <= high + slack
        if not ok:
            expected = f"{low:g}" if low == high else f"{low:g}..{high:g}"
            failures.append(f"{key}={value:g}, expected {op}{expected}")
    return failures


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
    parser.add_argument(
        "--check", action="store_true",
        help="only run what the configs' `# expect` lines cover, and check it",
    )
    parser.add_argument(
        "--tolerance", type=float, default=0.1,
        help="relative tolerance of exact expected values (default: 0.1)",
    )
    parser.add_argument(
        "--screenshots", type=Path, metavar="DIR",
        help="save a picture of the window at the end of each run (macOS)",
    )
    parser.add_argument("--output", help="also write each run as JSON lines")
    args = parser.parse_args()
    apps = args.app or [default_app()]
    workloads = args.workload or ["idle"]
    if "all" in workloads:
        workloads = list(WORKLOADS)
    if "battery" in workloads and not saving_power():
        print(
            "skipping battery: unplug the Mac or turn on Low Power Mode",
            file=sys.stderr,
        )
        workloads.remove("battery")
    if args.screenshots and platform.system() != "Darwin":
        parser.error("--screenshots only works on macOS")
    if args.screenshots:
        args.screenshots.mkdir(parents=True, exist_ok=True)

    power = power_available()
    if not power:
        print("powermetrics unavailable, skipping power", file=sys.stderr)

    # Skip the configs a build can't load rather than measure it with part
    # of the config.
    skipped = {(a, c) for a in apps for c in args.configs if not loads(a, c)}
    for app, config in sorted(skipped):
        print(f"skipping {config}: {app} can't load it", file=sys.stderr)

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
                    if (app, config) in skipped:
                        continue
                    if (args.check or workload in CHECKS) and (
                        workload not in parse_expectations(config)
                    ):
                        continue
                    key = (label(app), Path(config).stem, workload)
                    picture = args.screenshots and args.screenshots / (
                        "-".join(k.replace("/", "_") for k in key) + f"-{n + 1}.png"
                    )
                    result = run(app, config, workload, args, power, picture)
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

    if args.check:
        failed = False
        print()
        for (app, name, workload), mean in means.items():
            config = next(c for c in args.configs if Path(c).stem == name)
            checks = parse_expectations(config).get(workload)
            if checks is None:
                continue
            failures = check(mean, checks, WORKLOADS[workload][1], args.tolerance)
            failed = failed or bool(failures)
            status = "FAIL" if failures else "pass"
            if "marked" not in mean and any(key == "marked" for key, *_ in checks):
                failures.append("the picture wasn't checked, see --screenshots")
                status = "FAIL" if status == "FAIL" else "part"
            print(f"{status} {name} {workload} {app}: " + ("; ".join(failures) or "ok"))
        sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
