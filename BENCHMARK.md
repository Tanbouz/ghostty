# Measuring and benchmarking

Power follows the number of frames drawn and wakeups far more than the GPU
cost of each frame, so measure frames, wakeups and GPU time:

- Frames, draw calls, time spent in draw calls and GPU time, which
  Ghostty logs itself when `GHOSTTY_RENDERER_STATS` is set to an interval
  in seconds (see `src/renderer/Stats.zig`). GPU time is only reported on
  Metal; timer queries could add it on OpenGL:

      GHOSTTY_RENDERER_STATS=5 GHOSTTY_LOG=stderr \
          /Applications/Ghostty.app/Contents/MacOS/ghostty

- GPU time per shader pass, from a Metal System Trace
  (`xcrun xctrace record --template 'Metal System Trace'`).
- GPU power and the app's CPU time and wakeups, from `powermetrics` on
  macOS. The system-wide CPU power is too noisy to use.

`test/shader-perf/measure.py` does all but the trace. Give it Ghostty
config files to compare, usually with only `custom-shader` lines, and
optionally several builds. It runs each config in an isolated window
(`--config-default-files=false` plus `test/shader-perf/base.conf`),
alternates the runs across rounds so drift in clocks and temperature
affects them all equally, and prints the averages:

    test/shader-perf/measure.py \
        --app ~/Applications-backup/Ghostty-custom-previous.app/Contents/MacOS/ghostty \
        --app /tmp/ghostty-stage/Ghostty.app/Contents/MacOS/ghostty \
        plain.conf tuned.conf

`--workload` picks what the terminal does during a run: `idle` (the
default), `busy` (a line every 50 ms), `cat` (a big file printed over and over,
to compare how fast builds read output), `boo` (`ghostty +boo`), `cursor`
(a cursor jump every 2 s), `unfocused` (idle, with Finder made active),
`reload` (idle, after reloading the config), `jump` (idle, after the cursor
jumped once), `enter` (idle, after the cursor moved to a new line as it does
on enter), `wake` (a character every 4 s), `resize` (idle, after the window got
narrower once), `battery` (idle, skipped unless the Mac is on battery or in Low
Power Mode), or `all`. The script sets the window's focus for each, since a
Ghostty started from a script isn't always active. Power needs `powermetrics` to
run with `sudo` without a password, see the script. A build without
`GHOSTTY_RENDERER_STATS` still gets power numbers.

## Feature benchmark

`test/shader-perf/features/` checks that every feature of the fork still
works, and measures it, for example after a rebase:

    test/shader-perf/measure.py --check --workload all --screenshots /tmp/features \
        --app /tmp/ghostty-stage/Ghostty.app/Contents/MacOS/ghostty \
        test/shader-perf/features/*.conf

It takes about 15 minutes, opening a window per run, or half that with
`--rounds 1`. `--check` compares
the rates with the `# expect <workload>:` lines in each config, checks the
focus each workload needs, prints pass or fail per config and workload
("part" if a picture was needed and there is none), and exits with 1 on a
failure. Leave the Mac alone while it runs: a click
elsewhere takes the focus and fails the check, and other apps add to
the system-wide GPU power.

The rates don't show a scene that's cropped or upside down, or a trail that
isn't cleared, so `--screenshots DIR` also saves a picture of the window at
the end of each run to look at. It needs the Screen Recording permission.

`scene.conf` runs five plain shaders written for the benchmark. Behind the
terminal are a grid with a blinking square in the corner, a square that crosses it
in steps, and drifting dots. The text glows, and the cursor leaves a trail when it
jumps. How many times a second each should run under each workload, `reload`
being like idle:

| Shader | Options | Idle | `+boo` | Cursor | Unfocused |
| --- | --- | --- | --- | --- | --- |
| grid | `background:true,downscale:6,fps:1` | 1 | 1 | 1-3 | 1 |
| square | `background:true,downscale:3,fps:8` | 8 | 8 | 8-9 | 5 |
| dots | `background:true,fps:15` | 15-17 | 15-17 | 15-18 | 5 |
| glow | `fps:30` | 30-34 | 28-62 | 30-40 | 5 |
| trail | `cursor-fps:60,cursor-only:true` | 0 | 0 | 25-35 | 0 |

A shader also runs when the one before it does, so some run a little more
often than their `fps`. Each layer moves at a rate you can see (the corner
blinks once a second, the square takes 8 steps a second), so a regression also
shows on screen. What each config covers:

- `scene.conf`: `fps`, the cached outputs that let slow shaders skip
  frames, `background` layers at three resolutions (`downscale`), timer
  pacing (`draws` close to `fps`), `cursor-fps` and `cursor-only`, and
  `custom-shader-unfocused-fps`.
- `battery.conf`: `custom-shader-power-saving-fps`, with the `battery` workload.
- `leftover.conf`: when `cursor-only` skips a shader again, nothing that it
  drew stays, which `--screenshots` checks.
- `idle.conf`: `custom-shader-idle` stops everything, `+boo` doesn't, and
  typing (`wake`) starts it again.
- `enter.conf`: `iPreviousCursor` ignores the brief stop at the start of the
  line on enter, which `--screenshots` checks.
- `resize.conf`: the background layers and cached outputs follow the size of
  the window, which `--screenshots` checks.
- `uncapped.conf`: the same shaders without options, as upstream runs
  them, at about the display's refresh rate. The grid then covers the
  terminal's text, since only `background` draws it behind. It's the
  reference for what the options save. It also loads in upstream builds,
  which log no frame statistics, so it compares builds by power for the
  per-frame overheads (the Metal accessors).
- `none.conf`: no shaders, the renderer's own cost.
- `noop.conf`: one shader that does nothing, without options.
- `glow.conf`, `glow-tuned.conf`: only the glow, an ordinary effect over the
  whole window that never stops, without options and with `fps:30`. A middle
  case between the full scene, which is a stress test, and the trail.
- `trail.conf`, `trail-tuned.conf`: only the cursor trail, the most common
  use of custom shaders, without and with the fork's options.

The latest results, with what the options save and how capped shaders
are paced, are in `test/shader-perf/RESULTS.md`. Rerun the benchmark after
an upstream update and replace them when they change.

Not covered: power use on OpenGL. An older scene was tried by hand on one
Linux PC, where it filled the window and its shaders kept their
rates. Custom shaders run with y pointing down on Metal and up on
OpenGL, so the shaders also draw upside down there; set `Y_DOWN` to 0 at
the top of each shader first:

    sed -i 's/#define Y_DOWN 1/#define Y_DOWN 0/' test/shader-perf/features/shaders/*.glsl
