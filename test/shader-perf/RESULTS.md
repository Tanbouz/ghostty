# Benchmark results

What the fork's shader options save, measured with the feature benchmark
(see "Feature benchmark" in BENCHMARK.md) and with a few shaders by other people.
Rerun them after an upstream update and replace these numbers when they change.

- Date: 2026-12-31
- Fork: `1.4.1-custom-shader-perf`, ReleaseFast, on upstream `4ec11bdae`
- Official: the Ghostty 1.4.0 release
- Machine: M1 Max, macOS 27.3, one 4K display at 144 Hz, on power

Each build and config ran twice for 10 seconds, alternating, in a window of 160 × 45
cells:

    test/shader-perf/measure.py --rounds 2 --seconds 10 --workload idle \
        --app official/Ghostty.app/Contents/MacOS/ghostty \
        --app /Applications/Ghostty.app/Contents/MacOS/ghostty \
        test/shader-perf/features/*.conf

The same was run with `cursor`, `boo` and `cat`, each for the configs listed
for it under "All runs".

## Summary

The same shaders in official Ghostty, and in the fork with its options:

| Shaders | Workload | Official: GPU power | Fork: GPU power | Fork: frames/s | GPU power saved | Official: app CPU | Fork: app CPU |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Cursor trail | Idle | 1523 mW | 5 mW | 0 | 99.7% | 175 ms/s | 1 ms/s |
| Cursor trail | A jump every 2 s | 1528 mW | 365 mW | 30 | 76% | 178 ms/s | 46 ms/s |
| Glow | Idle | 2690 mW | 637 mW | 30 | 76% | 178 ms/s | 50 ms/s |
| Full scene | Idle | 3152 mW | 738 mW | 32 | 77% | 223 ms/s | 55 ms/s |
| Full scene | `+boo` | 3137 mW | 1047 mW | 47 | 67% | 359 ms/s | 201 ms/s |

The trail and the glow are the ordinary cases. The full scene, five shaders
at once, is a stress test.

This doesn't compare equal pictures: the options save power by drawing
fewer frames, and two of the full scene's layers at a lower resolution. A
display with a lower refresh rate has fewer frames to save.

Without the options, the fork draws 144 frames a second and uses about the same
GPU power as official Ghostty, within 3%. Official Ghostty doesn't log its
frame rate.

With `custom-shader-idle` (`idle.conf`, 2 s), the full scene stops when the
terminal is idle: no frames, and 5 mW, about the same as no shaders at all.

Printing a big file over and over is as fast in both: 163 MB/s in the fork
and 161 MB/s in official Ghostty.

The fork is on newer upstream code than 1.4.0, so small differences between
the builds without the options, and the fewer wakeups with `+boo` (716 a
second instead of 2913), may not all come from the fork.

GPU power with no Ghostty running measured 5 to 6 mW.

## Known shaders

The feature benchmark's shaders were written for it. These are other people's, from
[hackrdotsh/ghostty-shaders](https://github.com/hackrdotsh/ghostty-shaders/tree/6b3e4d1c88e62989e5fa626a9fa59b4a8664ce6f)
at the linked commit. They aren't copied here, since the collection has no
overall license. Official Ghostty ran them unchanged. The fork ran the same files
with its options, except for the adapted `starfield` below.

- Date: 2026-12-29, on the same machine, on power
- Fork: the same shader code, on upstream `3aec13b76`
- Official: the Ghostty 1.4.0 release, with `custom-shader-animation = always`
- One window of 160 × 45 cells, which doesn't fill the display
- 2 rounds of 10 seconds for each build and config

`cursor` is a cursor jump every 2 s, and `busy` prints a line every 50 ms.
`cursor-only` ran with `cursor-duration:500ms`. The columns are the ones under
"All runs".

| Shaders and options | Workload | Build | fps | gpu_ms | gpu_mw | app_cpu_ms | wakeups |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `cursor_blaze` | idle | official | - | - | 1524.9 | 179.2 | 1015.3 |
| `cursor_blaze`, `cursor-only` | idle | fork | 0.0 | 0.0 | 2.4 | 0.9 | 16.5 |
| `bloom` | idle | official | - | - | 3516.1 | 176.2 | 832.8 |
| `bloom`, `fps:1` | idle | fork | 1.0 | 3.1 | 28.3 | 6.5 | 23.9 |
| `crt` | idle | official | - | - | 2432.6 | 192.0 | 984.2 |
| `crt`, `fps:1` | idle | fork | 1.0 | 2.2 | 21.8 | 6.7 | 21.0 |
| `starfield` | idle | official | - | - | 6645.8 | 160.0 | 902.7 |
| `starfield`, `fps:30` | idle | fork | 30.0 | 119.5 | 1342.6 | 49.5 | 98.1 |
| `starfield`, `fps:60` | idle | fork | 60.0 | 251.9 | 2652.7 | 84.9 | 189.4 |
| `starfield`, `fps:30`, `custom-shader-idle = 2s` | idle | fork | 0.0 | 0.0 | 2.4 | 0.8 | 21.0 |
| Adapted `starfield`, `background`, `fps:30` | idle | fork | 30.0 | 119.6 | 1324.5 | 49.8 | 94.1 |
| Adapted `starfield`, `background`, `fps:30`, `downscale:2` | idle | fork | 30.0 | 47.9 | 593.7 | 48.4 | 95.3 |
| `bloom` and `cursor_blaze` | idle | official | - | - | 3630.2 | 182.1 | 845.6 |
| `bloom`, `fps:1`, and `cursor_blaze`, `cursor-only`, `cursor-fps:60` | idle | fork | 1.0 | 2.9 | 30.3 | 6.0 | 20.5 |
| `cursor_blaze` | cursor | official | - | - | 1553.5 | 183.9 | 793.2 |
| `cursor_blaze`, `cursor-only` | cursor | fork | 36.5 | 36.0 | 405.9 | 46.0 | 228.9 |
| `cursor_blaze`, `cursor-only`, `cursor-fps:60` | cursor | fork | 15.5 | 11.1 | 197.2 | 25.7 | 55.2 |
| `bloom` and `cursor_blaze` | cursor | official | - | - | 3642.5 | 183.0 | 716.1 |
| `bloom`, `fps:1`, and `cursor_blaze`, `cursor-only`, `cursor-fps:60` | cursor | fork | 16.0 | 7.4 | 175.1 | 25.2 | 64.6 |
| `bloom` | busy | official | - | - | 3528.6 | 121.4 | 844.6 |
| `bloom`, `fps:1` | busy | fork | 14.3 | 32.2 | 522.4 | 50.6 | 63.7 |
| `starfield` | busy | official | - | - | 6680.7 | 121.5 | 944.1 |
| `starfield`, `fps:30` | busy | fork | 37.9 | 164.0 | 1834.9 | 68.6 | 119.9 |
| Adapted `starfield`, `background`, `fps:30` | busy | fork | 42.2 | 133.0 | 1540.2 | 74.2 | 155.2 |
| Adapted `starfield`, `background`, `fps:30`, `downscale:2` | busy | fork | 42.1 | 58.4 | 795.4 | 74.1 | 147.2 |
| `starfield` | unfocused | official | - | - | 7338.2 | 139.5 | 668.0 |
| `starfield`, `fps:30`, `custom-shader-unfocused-fps = 5` | unfocused | fork | 5.0 | 21.7 | 241.9 | 12.7 | 15.5 |

What to know when comparing them:

- `bloom` and `crt` are still pictures that only change with the terminal, so
  `fps:1` doesn't slow an animation. Used alone, they should save
  nearly as much in official Ghostty with `custom-shader-animation = false`,
  which wasn't measured. That setting covers every shader, so it also freezes a
  cursor trail or an animated background.
- A lower frame rate makes `starfield` less smooth.
- Unfocused terminals animate in official Ghostty only with
  `custom-shader-animation = always`. By default they stop.
- The adapted `starfield` leaves out the part that mixes in the terminal, so that
  it can run with `background`. On its own that option saves little, and only
  while text is printing. The saving comes from `downscale`.
- How the shaders look wasn't checked, only what they cost.

## Frame pacing of capped shaders

A shader capped at `fps:60` used to run at 55 frames a second, and its
frames drifted against the display's refreshes. Each frame was timed
from when the previous one actually ran, and the animation timer wakes
a millisecond or two late, so every frame came a little later than it
should. Frames are now timed from when they were due.

One shader (`glow.glsl`) at each cap, measured with a Metal System
Trace in September 2026, and not repeated since. "Held too long" counts the
frames that stayed on screen one refresh longer than the rate allows, which
shows as stutter:

| Cap | Before: frames/s | Before: held too long | After: frames/s | After: held too long |
| --- | --- | --- | --- | --- |
| 72 | 65.4 | 13.4 a second | 72.1 | 1.9 a second |
| 60 | 55.0 | 0.6 a second | 60.1 | 0.9 a second |
| 48 | 45.0 | 9.7 a second | 48.2 | 3.7 a second |

72 and 48 divide 144 evenly, so they can run perfectly smoothly, and
show the improvement best. 60 doesn't, so on a 144 Hz display it always
alternates between two and three refreshes a frame; it gains the full
rate. On 60 and 120 Hz displays, where 60 does divide evenly, a
simulation from the same traces gives fewer held frames at `fps:60`,
from 5.1 to 2.0 a second at 60 Hz and from 10.4 to 7.5 at 120 Hz. The
animation timer still isn't in step with the display, so some stutter
remains there; following the display's refreshes for these rates would
remove it, at the cost of more wakeups.

## All runs

Averages of 2 rounds. Per second: frames, draw calls, ms spent in draw
calls (including waits), ms of GPU time, mW of GPU power, ms of CPU time
of the whole app, wakeups, and MB of output read. `shaders` is how many
times a second each shader ran. Official Ghostty logs no frame statistics.

| Config | Workload | Build | fps | draws | draw_ms | gpu_ms | gpu_mw | app_cpu_ms | wakeups | mb_s | shaders |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| none | idle | official | - | - | - | - | 24.6 | 7.8 | 15.6 | - | |
| none | idle | fork | 0.0 | 0.0 | 0.0 | 0.0 | 4.5 | 0.9 | 17.1 | - | |
| noop | idle | official | - | - | - | - | 1506.0 | 176.8 | 828.2 | - | |
| noop | idle | fork | 144.0 | 144.0 | 38.9 | 127.7 | 1490.2 | 172.6 | 812.6 | - | 144 |
| glow | idle | official | - | - | - | - | 2690.1 | 178.0 | 742.8 | - | |
| glow | idle | fork | 144.0 | 144.0 | 40.6 | 273.0 | 2695.4 | 182.9 | 754.6 | - | 144 |
| glow-tuned | idle | fork | 30.0 | 30.0 | 12.0 | 44.0 | 637.4 | 50.2 | 106.1 | - | 29.97 |
| trail | idle | official | - | - | - | - | 1522.8 | 175.1 | 818.3 | - | |
| trail | idle | fork | 144.0 | 144.0 | 38.6 | 128.6 | 1529.5 | 172.4 | 859.6 | - | 144 |
| trail-tuned | idle | fork | 0.0 | 0.0 | 0.0 | 0.0 | 4.8 | 0.9 | 16.1 | - | 0 |
| uncapped | idle | official | - | - | - | - | 3151.9 | 223.5 | 720.8 | - | |
| uncapped | idle | fork | 144.0 | 144.0 | 62.2 | 331.0 | 3111.9 | 223.2 | 702.5 | - | 144,144,144,144,144 |
| scene | idle | fork | 32.0 | 32.0 | 14.3 | 48.1 | 737.8 | 55.4 | 99.9 | - | 1,8,16,32.03,0 |
| idle | idle | fork | 0.0 | 0.0 | 0.0 | 0.0 | 4.9 | 0.9 | 15.8 | - | 0,0,0,0,0 |
| trail | cursor | official | - | - | - | - | 1528.2 | 178.3 | 796.8 | - | |
| trail | cursor | fork | 144.0 | 144.0 | 38.3 | 126.2 | 1483.5 | 169.5 | 808.9 | - | 144 |
| trail-tuned | cursor | fork | 30.0 | 30.5 | 11.0 | 20.5 | 364.8 | 45.6 | 97.0 | - | 29.46 |
| uncapped | boo | official | - | - | - | - | 3136.7 | 358.7 | 2913.5 | - | |
| uncapped | boo | fork | 144.0 | 144.0 | 38.5 | 343.3 | 3203.6 | 299.8 | 716.5 | - | 144,144,144,144,144 |
| scene | boo | fork | 47.0 | 91.4 | 12.8 | 76.7 | 1047.5 | 200.6 | 196.1 | - | 1,8,16,46.99,0 |
| none | cat | official | - | - | - | - | 1599.5 | 2179.5 | 315.1 | 160.6 | |
| none | cat | fork | 144.0 | 144.0 | 12.0 | 92.9 | 1634.3 | 2127.2 | 317.2 | 162.8 | |

## Feature check

One round of the fork with `--check --workload all`. Every rate was as
expected. The pictures of `jump`, `enter` and `resize` weren't checked, since
the Screen Recording permission was off, and `battery` was skipped, since
the Mac was on power.

| Config | Workload | fps | draws | draw_ms | gpu_ms | gpu_mw | app_cpu_ms | wakeups | shaders |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| glow-tuned | idle | 30.1 | 30.1 | 12.0 | 43.6 | 649.6 | 49.2 | 104.6 | 30.05 |
| glow | idle | 144.0 | 144.0 | 31.4 | 283.1 | 2756.7 | 162.5 | 1031.7 | 144 |
| idle | idle | 0.0 | 0.0 | 0.0 | 0.0 | 7.0 | 0.7 | 16.0 | 0,0,0,0,0 |
| scene | idle | 32.0 | 32.0 | 14.0 | 47.8 | 736.2 | 54.6 | 105.2 | 1,8,16,32.01,0 |
| trail-tuned | idle | 0.0 | 0.0 | 0.0 | 0.0 | 4.8 | 0.8 | 17.2 | 0 |
| uncapped | idle | 144.0 | 144.0 | 53.9 | 340.6 | 3074.6 | 204.3 | 925.2 | 144,144,144,144,144 |
| idle | boo | 45.6 | 93.2 | 12.5 | 73.4 | 1024.5 | 206.6 | 209.0 | 1,8,16,45.6,0 |
| scene | boo | 46.5 | 91.8 | 13.2 | 76.5 | 1040.3 | 207.9 | 192.6 | 1,8,16,46.46,0 |
| leftover | cursor | 29.9 | 30.4 | 10.5 | 20.5 | 362.7 | 43.6 | 91.4 | 29.45 |
| scene | cursor | 46.6 | 47.1 | 18.3 | 58.7 | 853.3 | 70.9 | 130.4 | 1,8,16,32.6,30.05 |
| trail-tuned | cursor | 29.9 | 30.4 | 10.9 | 20.4 | 364.5 | 45.3 | 103.6 | 29.45 |
| idle | unfocused | 0.0 | 0.0 | 0.0 | 0.0 | 5.1 | 0.6 | 2.6 | 0,0,0,0,0 |
| scene | unfocused | 5.0 | 5.0 | 3.5 | 9.2 | 130.0 | 13.8 | 16.3 | 1,5,5,5,0 |
| scene | reload | 32.0 | 32.0 | 14.3 | 48.0 | 730.3 | 55.2 | 107.0 | 1,8,16.04,32.03,0 |
| leftover | jump | 0.0 | 0.0 | 0.0 | 0.0 | 5.0 | 0.8 | 16.9 | 0 |
| enter | enter | 144.0 | 144.0 | 37.0 | 132.5 | 1527.6 | 167.0 | 787.8 | 144 |
| idle | wake | 15.8 | 16.3 | 7.1 | 26.1 | 367.1 | 29.5 | 64.8 | 0.5,3.95,7.91,15.8,0 |
| resize | resize | 10.0 | 10.0 | 4.5 | 5.2 | 98.4 | 21.6 | 47.0 | 1,5,10 |
