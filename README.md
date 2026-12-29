# Ghostty with cheaper custom shaders, simply by limiting their fps

A personal experiment: an unofficial fork of
[Ghostty](https://github.com/ghostty-org/ghostty) that makes custom shaders cheap
enough to leave on all day, even on battery. It isn't affiliated with or endorsed
by the Ghostty project. If you don't use custom shaders, use
[the original](https://ghostty.org).

**Everything this fork adds was written by AI agents, and its owner hasn't
read the code.** See the [AI disclaimer](#ai-disclaimer).

## What it saves

In the focused window, Ghostty runs every custom shader on every refresh of the
display, even when nothing on screen changes. This fork can run each shader less
often, or not at all while it isn't needed.

Measured with shaders from
[hackrdotsh/ghostty-shaders](https://github.com/hackrdotsh/ghostty-shaders/tree/6b3e4d1c88e62989e5fa626a9fa59b4a8664ce6f)
in one window of 160 × 45 characters, on an M1 Max with a 4K display at 144 Hz,
December 2026. GPU power, and CPU use as a share of one core:

| Shader | Setting in this fork | Ghostty 1.4.0 | This fork |
| --- | --- | --- | --- |
| `starfield`, always moving | 60 fps | 6646 mW, 16% | 2653 mW, 8% |
| | 30 fps | 6646 mW, 16% | 1343 mW, 5% |
| | Stops when idle | 6646 mW, 16% | 2 mW, 0.1% |
| `bloom`, a still effect | 1 fps, and when the text changes | 3516 mW, 18% | 28 mW, 0.7% |
| `cursor_blaze`, cursor still | Only when the cursor moves | 1525 mW, 18% | 2 mW, 0.1% |
| `cursor_blaze`, jumping every 2 s | The same, at 60 fps | 1553 mW, 18% | 197 mW, 3% |
| `bloom` and `cursor_blaze`, idle | Both | 3630 mW, 18% | 30 mW, 0.6% |

The saving comes mostly from drawing fewer frames, so it's smaller on a 60 Hz
display, and a moving shader looks less smooth at a lower rate. For a still effect
used alone, `custom-shader-animation = false` in official Ghostty should save
nearly as much, but it also freezes cursor trails and animated shaders.

Without the options, the fork draws 144 frames a second and uses about the same
GPU power as Ghostty. See
[all results](test/shader-perf/RESULTS.md) and
[how they were measured](BENCHMARK.md).

## Options

| Option | What it does |
| --- | --- |
| `fps` | Limits the frame rate of one shader |
| `background` | Draws a shader behind the text, like an animated wallpaper |
| `downscale` | Draws a background shader smaller and enlarges it, which is cheaper but blocky. The text stays sharp |
| `cursor-only` | Runs a shader only for a moment after the cursor moves, such as for a trail |
| `cursor-fps` | Gives a shader a different frame rate for that moment |
| `custom-shader-idle` | Stops all shaders after a time without activity, until you type or something changes |
| `custom-shader-unfocused-fps` | Limits the frame rate of every shader in unfocused terminals |
| `custom-shader-power-saving-fps` | Limits the frame rate of every shader on battery, in Low Power Mode or while the computer is hot (macOS) |

For example:

    custom-shader = path:waves.glsl,background:true,downscale:3,fps:15
    custom-shader = path:cursor.glsl,cursor-fps:60,cursor-only:true
    custom-shader-idle = 30s

All are off by default. The full documentation is under `custom-shader` in
`ghostty +show-config --default --docs`.

A few fixes are always on. The one you may notice is that when you press enter, a
cursor trail now starts where the cursor was. In official Ghostty, it can start at the beginning of
the new line instead.

## Building (macOS)

There are no prebuilt downloads. You need Xcode and the Zig version in
`build.zig.zon`:

    xcodebuild -downloadComponent MetalToolchain
    zig build -Doptimize=ReleaseFast

This creates `zig-out/Ghostty.app`. It has the same name as the official app and
uses the same settings. Copying it to `/Applications` replaces the official app, so
keep a copy of that first. Set `auto-update = off`, or an official release can
replace the fork.

## AI disclaimer

AI agents wrote everything this fork adds: code, comments, commit messages and
notes. They also ran the measurements. Nearly all of it is by Claude, with a few
fixes by Codex. The owner chose the features and rules and uses the
build daily on a Mac, but hasn't read the code, and no other person has either
(unless you just did?).

It passes its unit tests, but was only measured on one Mac. On Linux, an earlier
version was tried briefly on one PC. Use it at your own risk, and don't report
its bugs to Ghostty.

## License

MIT, the same as Ghostty, see [LICENSE](LICENSE). The name Ghostty belongs to the
Ghostty project.

## What the fork changes

Each commit is one feature or fix, oldest first. "Code / tests" is roughly how many
lines of each it adds, not counting comments and documentation. The numbers under
"Benefit" were measured on an M1 Max with a 144 Hz display. "Option" is the setting
that turns a change on. All of them are off by default.

| # | Commit | Code / tests | Option | In plain words | Benefit |
| --- | --- | --- | --- | --- | --- |
| 1 | `metal: call objc accessors directly on per-frame paths` | ~30 / 0 | Always on | Ghostty looked up the graphics system's phone number in the phone book before every call, on every frame. Now it knows the number by heart. | Should save a little CPU on every frame. Not measured on its own |
| 2 | `opengl: size the viewport to the render target texture` | ~20 / 0 | Always on | Tells the painter how big the canvas is, so a small picture doesn't come out cropped. Linux only. We tried it on one Linux PC and the whole picture showed up, so fingers uncrossed. | No saving by itself. Lets `downscale` work on Linux |
| 3 | `termio: don't wake the renderer during synchronized output` | 3 / 0 | Always on | Some programs say "wait, I'm still drawing". Ghostty peeked anyway, thousands of times a second, like a kid asking "are we there yet?". Now it waits until they're done. | 24% less CPU in `+boo` without shaders. Should help other programs that draw this way |
| 4 | `renderer: don't redraw for a cursor blink that changes nothing` | ~20 / ~40 | Always on | A cursor that doesn't blink was still being repainted every 0.6 seconds, in case it had blinked. It hadn't. Now Ghostty takes its word for it. | An idle window stops redrawing, even without shaders. Only if the cursor is set not to blink |
| 5 | `renderer: resolve cell-relative colors for custom shaders` | ~60 / ~40 | Always on | You can tell Ghostty "make the cursor's text the same color as the letter under it". Shaders that asked for that color got gibberish, or a crash. Now they get the color. | Fixes a crash and wrong colors |
| 6 | `renderer: ignore brief stops in a custom shader's previous cursor` | ~30 / ~50 | Always on | When you press enter, the cursor pops by the start of the line for an instant. Trails used to start there. Now they start where you actually were. | Trails start in the right place after you press enter |
| 7 | `renderer: cache each custom shader's output in its own texture` | ~70 / 0 | Always on | Ghostty used to throw away each shader's picture as soon as the next one was drawn. Now it keeps them, like a kid's drawings on the fridge, so a slow shader's last picture can be shown again instead of redrawn. The next change needs this. | No saving by itself. `fps` needs it |
| 8 | `renderer: add per-shader custom-shader options, starting with fps` | ~410 / ~180 | `fps` | Ghostty redraws every shader each time the screen refreshes, which can be 144 times a second. Now you can set a lower number for each one. If a shader shows clouds drifting slowly by, 30 times a second is plenty. Nobody was watching that closely. | `starfield` at 30 fps uses 80% less GPU power |
| 9 | `renderer: pace capped shader animation with the animation timer` | ~80 / ~70 | Automatic when a frame rate is limited | Instead of asking "is it time yet?" on every screen refresh, Ghostty sets an alarm and naps until the next picture is due. Naps are efficient. | About 20% less CPU with three shaders at 30 fps |
| 10 | `renderer: add cursor-fps option for custom shaders` | ~40 / ~50 | `cursor-fps`, `cursor-duration` | A cursor effect sprints right after the cursor moves, and strolls the rest of the time. | Smooth trails, slow the rest of the time. Limiting `cursor_blaze` to 60 fps halved its GPU power while the cursor jumps |
| 11 | `renderer: add custom-shader-idle` | ~40 / ~60 | `custom-shader-idle` | If nothing happens for a while, the animation falls asleep, like the rest of us in a long meeting. It wakes up when you type or come back. | Idle `starfield` drops from 6.6 W to almost nothing |
| 12 | `renderer: add background and downscale options for custom shaders` | ~150 / ~50 | `background`, `downscale` | Hangs a shader behind your text like a poster, so typing doesn't mean repainting it. If you like, it can be painted small and blown up, which is far less work. It comes out blocky, but we call that a style. The text stays sharp. | `downscale:2` cuts a background's GPU power by about half. `background` alone saves 16% while text is printing, and nothing when idle |
| 13 | `renderer: add custom-shader-unfocused-fps` | ~20 / ~10 | `custom-shader-unfocused-fps` | Windows you aren't using move in slow motion. You weren't looking anyway. | Unfocused `starfield` at 5 fps uses 97% less GPU power than at full speed. Only matters with `custom-shader-animation = always`, since unfocused windows stop by default |
| 14 | `renderer: add cursor-only option for custom shaders` | ~130 / ~60 | `cursor-only` | A cursor trail is only drawn while there is a trail to see. The rest of the time it's off the clock and costs nothing. | A trail costs almost nothing until the cursor moves |
| 15 | `renderer: add custom-shader-power-saving-fps` | ~70 / ~20 | `custom-shader-power-saving-fps` | On battery, in Low Power Mode, or when the laptop is hot, every shader slows down. Pretty clouds aren't worth a dead laptop. | Should make the battery last longer. Not measured on battery yet, and macOS only |
| 16 | `renderer: add GHOSTTY_RENDERER_STATS frame statistics` | ~150 / ~30 | `GHOSTTY_RENDERER_STATS` (environment variable) | A speedometer: Ghostty can report how many pictures it draws and how hard the graphics chip works. A fitness tracker, minus the guilt. (A measuring aid.) | Shows what a shader really costs |
| 17 | `test: add shader-perf measuring script` | ~300 / 0 | Not in the app | A stopwatch that runs different setups in turn and compares their cost. It needs you to keep your hands off the Mac, which is the hard part. (A measuring aid.) | Fair comparisons between setups and versions |
| 18 | `test: add feature benchmark for the fork's shaders` | ~390 / 0 | Not in the app | A test drive that checks the shader features still work, with a square that crosses a grid eight steps a second. It's as thrilling as it sounds. (A measuring aid, needs 16 and 17.) | Shows quickly if an update broke a feature |
| 19 | `test: record benchmark results` | docs only | Not in the app | The scores from the last test drive, up on the fridge next to the shader pictures. (Needs 18.) | Numbers you can check |
| 20 | `fork: replace the README` | docs only | Not in the app | A new sign on the front door, so visitors know whose house this is. You're reading it. The old sign is kept safe upstream. (Always last, so it's the first to go.) | Nobody mistakes this for official Ghostty |

## Maintaining this fork

<details>
<summary>Notes for whoever keeps the fork current, mostly the AI agent</summary>

### Layout

- `origin` is upstream, `ghostty-org/ghostty`. `fork` is `Tanbouz/ghostty`: its
  `main` mirrors upstream, and `custom-shader-perf` holds the fork.
- Most of the code is in `src/renderer/generic.zig` (shared by Metal and OpenGL)
  and `src/config/Config.zig`. When each shader runs is decided in
  `src/renderer/CustomShaderSchedule.zig`, which works on plain values and has
  its own tests.
- To type-check OpenGL on macOS, run
  `zig build -Drenderer=opengl -Demit-macos-app=false`. Only the upstream error
  in `pkg/opengl/egl.zig` is expected.

### Commit rules

The branch is kept as if it were written right the first time:

1. One change per commit, with an upstream-style `area: description` subject.
   New config options have no `Available since:`, since no upstream release has
   them.
2. Every commit stands alone: it's formatted, builds, passes the tests below, and
   its comments and docs match its code.
3. A later commit never redoes, moves or fixes an earlier fork commit's code. Fold
   the fix into the commit that introduced it. The branch is rewritten often, so
   don't base work on it without expecting to rebase.
4. Order: fixes to upstream code, shared infrastructure, features in dependency
   order, measuring aids, and last this README. Drop the README commit first if
   anything here ever goes to upstream.
5. No feature depends on the measuring aids. Each documents itself in
   BENCHMARK.md and has a row in the table above. Drop them from the newest down.
6. Messages explain why, not only what changed. A performance change quotes a
   measurement when one exists; full results go in RESULTS.md.
7. Scheduling rules go in `CustomShaderSchedule.zig`, in the commit of the feature
   they're for, with tests.

### Updating from upstream

See what upstream changed in the files the fork changes:

    git fetch origin
    git diff main origin/main -- $(git diff --name-only main custom-shader-perf)

Drop a fork commit that upstream made redundant, and adapt the others to
upstream's new code. Then update and rebase:

    git switch main && git merge --ff-only origin/main
    git push fork main
    git branch -f backup/custom-shader-perf-pre-rebase custom-shader-perf
    git switch custom-shader-perf && git rebase main

Resolve each conflict in the commit that introduced the code, and keep this
README over upstream's. Compare the commits before and after with
`git range-diff`, and check each one on its own:

    git rebase main -x 'zig fmt --check src/ &&
        zig build -Demit-macos-app=false &&
        zig build test -Demit-macos-app=false -Dtest-filter=config \
            -Dtest-filter=renderer -Dtest-filter=savingPower \
            -Dtest-filter=termio'

Then build the app, run the feature benchmark with `--check` (see
[BENCHMARK.md](BENCHMARK.md)). If the numbers changed, update RESULTS.md, rerun its
"Known shaders" and update "What it saves" above.

The checks fill `.zig-cache` fast (93 GB once). It only holds build output, so
delete it when it grows. Keep `zig-out/share`, which the Xcode project copies
from.

</details>
