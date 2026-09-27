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
