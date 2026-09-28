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
(a cursor jump every 2 s), `unfocused` (idle, with Finder made active), or
`all`. The script sets the window's focus for each, since a Ghostty
started from a script isn't always active. Power needs `powermetrics` to
run with `sudo` without a password, see the script. A build without
`GHOSTTY_RENDERER_STATS` still gets power numbers.
