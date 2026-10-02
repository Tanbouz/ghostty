//! When each custom shader runs: whether it's due and when the animation
//! needs to wake next, from its options and the renderer's state at one
//! point in time. It works only on plain values, so it's tested here
//! without a renderer. The renderer makes one
//! for each decision, see `customShaderSchedule` in generic.zig.
const CustomShaderSchedule = @This();

const std = @import("std");
const configpkg = @import("../config.zig");

const Options = configpkg.Config.CustomShader.Options;
const Timestamp = std.Io.Timestamp;

/// The most custom shaders that can be drawn behind the terminal, see the
/// `background` option of `custom-shader`.
pub const max_background_layers = 4;

/// The time the decisions are for.
now: Timestamp,

/// The shortest time between animation timer wakes. The display link
/// can draw more often on a faster display.
draw_interval_ms: u64,

/// The time between the display's refreshes, null if it isn't known.
refresh_interval_ns: ?u64 = null,

/// Whether the terminal is focused.
focused: bool = true,

/// `custom-shader-animation`.
animation: configpkg.CustomShaderAnimation = .true,

/// When the cursor last changed, null if it hasn't.
cursor_changed: ?Timestamp = null,

/// When the terminal last had activity, null if it hasn't.
activity: ?Timestamp = null,

/// `custom-shader-unfocused-fps`, `0` for none.
unfocused_fps: u8 = 0,

/// Whether the computer is saving power, see `os.savingPower`.
saving_power: bool = false,

/// `custom-shader-power-saving-fps`, `0` for none.
power_saving_fps: u8 = 0,

/// `custom-shader-idle`, `0` for never.
idle_ms: u64 = 0,

/// True within the `cursor-duration` of a shader of a cursor change.
pub fn cursorActive(self: CustomShaderSchedule, options: Options) bool {
    return self.cursorRemainingNs(options) > 0;
}

fn cursorRemainingNs(self: CustomShaderSchedule, options: Options) i96 {
    const changed = self.cursor_changed orelse return 0;
    const duration_ns: i96 = options.@"cursor-duration".duration;
    return duration_ns - changed.durationTo(self.now).nanoseconds;
}

/// True once the terminal has had no activity for `custom-shader-idle`,
/// which stops the shader animation.
pub fn idle(self: CustomShaderSchedule) bool {
    if (self.idle_ms == 0) return false;
    const activity = self.activity orelse return false;
    return self.msSince(activity) >= self.idle_ms;
}

/// True while the shaders animate: always with `custom-shader-animation =
/// always`, while the terminal is focused with `true`, and never with
/// `false`, nor once the terminal is `idle`. While they don't, no shader
/// is `due` except one that hasn't run yet.
pub fn animating(self: CustomShaderSchedule) bool {
    if (self.idle()) return false;
    return switch (self.animation) {
        .false => false,
        .true => self.focused,
        .always => true,
    };
}

/// The frame rate cap of a shader right now: its `cursor-fps` shortly
/// after the cursor changed, otherwise its `fps`, lowered to
/// `custom-shader-unfocused-fps` while the terminal isn't focused and to
/// `custom-shader-power-saving-fps` while saving power. `0` means uncapped.
pub fn fps(self: CustomShaderSchedule, options: Options) u8 {
    var value = value: {
        if (options.@"cursor-fps") |cursor_fps| {
            if (self.cursorActive(options)) break :value cursor_fps;
        }
        break :value options.fps;
    };
    if (!self.focused) value = capped(value, self.unfocused_fps);
    if (self.saving_power) value = capped(value, self.power_saving_fps);
    return value;
}

/// A frame rate lowered to `limit`, never raised. `0` is uncapped for
/// both.
fn capped(value: u8, limit: u8) u8 {
    if (limit == 0) return value;
    return if (value == 0) limit else @min(value, limit);
}

/// The time between frames of a shader, or zero if it's uncapped. This
/// doesn't depend on the display's refresh rate, which can be out of date,
/// such as after the display's settings change, so the cap always holds.
pub fn intervalNs(self: CustomShaderSchedule, options: Options) i96 {
    const value = self.fps(options);
    if (value == 0) return 0;
    return @divTrunc(std.time.ns_per_s, @as(i96, value));
}

/// True if the display link should wake us on every refresh: the shader
/// is uncapped, or its frame rate is at or above the display's refresh
/// rate or too high for the animation timer to keep up.
pub fn everyRefresh(self: CustomShaderSchedule, options: Options) bool {
    const draw_ns: i96 = self.draw_interval_ms * std.time.ns_per_ms;
    const refresh_ns: i96 = self.refresh_interval_ns orelse 0;
    return self.intervalNs(options) <= @max(draw_ns, refresh_ns);
}

/// False if a shader is skipped right now because of its `cursor-only`
/// option: the cursor hasn't changed within
/// its `cursor-duration`, so its output would be its input.
/// Background layers are always active.
pub fn active(
    self: CustomShaderSchedule,
    options: Options,
    background: bool,
) bool {
    if (!options.@"cursor-only" or background) return true;
    return self.cursorActive(options);
}

/// Nanoseconds until whether a shader is `active` differs from
/// `was_active`, what it was at the last draw, zero or less if it does
/// already, or null if it doesn't change by itself. A `cursor-only`
/// shader stops being active when its `cursor-duration` ends,
/// and the screen keeps its last output until a frame is drawn without
/// it, so that frame is due then. It only becomes active again on a
/// cursor change, which comes with a terminal change and so a frame of
/// its own.
pub fn activeChangeInNs(
    self: CustomShaderSchedule,
    options: Options,
    background: bool,
    was_active: bool,
) ?i96 {
    if (self.active(options, background) != was_active) return 0;
    if (!was_active or !options.@"cursor-only" or background) return null;
    return self.cursorRemainingNs(options);
}

/// Nanoseconds until a shader that last ran at `last_run` is due, zero
/// or less if it's due already. An uncapped shader, or one that hasn't
/// run, is always due.
pub fn dueInNs(
    self: CustomShaderSchedule,
    options: Options,
    last_run: ?Timestamp,
) i96 {
    const last = last_run orelse return 0;
    const interval = self.intervalNs(options);
    if (interval == 0) return 0;
    return interval - last.durationTo(self.now).nanoseconds;
}

/// Wake when the shader is due or its `cursor-fps` expires, whichever
/// comes first. Its normal rate may then make it due sooner. This only
/// affects the timer, so an early wake can't run the shader early.
pub fn wakeInNs(
    self: CustomShaderSchedule,
    options: Options,
    last_run: ?Timestamp,
) i96 {
    const due_ns = self.dueInNs(options, last_run);
    if (options.@"cursor-fps" == null) return due_ns;
    const remaining = self.cursorRemainingNs(options);
    return if (remaining > 0) @min(remaining, due_ns) else due_ns;
}

/// The time to record as the last run of a shader that runs now and last
/// ran at `last_run`. When it runs close to when it was due, that's the
/// time it was due: the animation wakes a little late, and recording when
/// it actually ran would push every later frame back by that much,
/// lowering the rate and drifting against the display's refreshes. A
/// shader that runs early, such as for a terminal change, or falls a
/// whole frame behind starts over from now rather than catching up.
pub fn runTime(
    self: CustomShaderSchedule,
    options: Options,
    last_run: ?Timestamp,
) Timestamp {
    const last = last_run orelse return self.now;
    const interval = self.intervalNs(options);
    if (interval == 0) return self.now;
    const late = last.durationTo(self.now).nanoseconds - interval;
    if (late < -self.tickSlackNs() or late >= interval) return self.now;
    return last.addDuration(.{ .nanoseconds = interval });
}

/// True if a shader that last ran at `last_run` should run now. While the
/// shaders aren't `animating`, only a shader that hasn't run yet is due,
/// so that its output exists: the others keep their last output until
/// what they read changes, and the renderer runs them for that.
pub fn due(
    self: CustomShaderSchedule,
    options: Options,
    last_run: ?Timestamp,
) bool {
    if (!self.animating()) return last_run == null;
    return self.dueInNs(options, last_run) <= self.tickSlackNs();
}

/// How early a frame may run and still count as due. The display link
/// ticks every few milliseconds, so a tick that lands a hair before the
/// deadline would otherwise push the frame to the next tick and make the
/// animation judder.
fn tickSlackNs(self: CustomShaderSchedule) i96 {
    return self.draw_interval_ms * std.time.ns_per_ms / 2;
}

/// The milliseconds until the animation needs to wake, given the soonest
/// `wakeInNs` of the active shaders, or null if none is active and nothing
/// animates. Also used for the soonest `activeChangeInNs`. Never less than
/// `draw_interval_ms`.
pub fn wakeMs(self: CustomShaderSchedule, soonest_due_ns: ?i96) ?u64 {
    const ns = soonest_due_ns orelse return null;
    if (ns <= 0) return self.draw_interval_ms;
    const ms: u64 = @intCast(std.math.divCeil(
        i96,
        ns,
        std.time.ns_per_ms,
    ) catch unreachable);
    return @max(ms, self.draw_interval_ms);
}

fn msSince(self: CustomShaderSchedule, t: Timestamp) u64 {
    const ns = t.durationTo(self.now).nanoseconds;
    if (ns <= 0) return 0;
    return @intCast(@divTrunc(ns, std.time.ns_per_ms));
}

/// How many of the first shaders are drawn behind the terminal, given
/// their `background` options: shaders count until the first without it,
/// up to `max_background_layers`.
pub fn backgroundLayers(backgrounds: []const bool) usize {
    const max = @min(backgrounds.len, max_background_layers);
    var n: usize = 0;
    while (n < max and backgrounds[n]) n += 1;
    return n;
}

/// The size of a shader's output for a screen of `width` by `height`,
/// divided by its `scale` and rounded up so it covers the screen.
pub fn stageSize(width: usize, height: usize, scale: usize) struct { usize, usize } {
    return .{
        std.math.divCeil(usize, width, scale) catch unreachable,
        std.math.divCeil(usize, height, scale) catch unreachable,
    };
}

fn at(ms: i96) Timestamp {
    return .{ .nanoseconds = ms * std.time.ns_per_ms };
}

fn testSchedule(now_ms: i96) CustomShaderSchedule {
    return .{ .now = at(now_ms), .draw_interval_ms = 8 };
}

test "fps" {
    const testing = std.testing;
    var s = testSchedule(10_000);
    s.unfocused_fps = 5;

    const plain: Options = .{ .fps = 30 };
    const cursor: Options = .{ .fps = 1, .@"cursor-fps" = 60 };
    const uncapped: Options = .{};

    // Focused, no cursor change.
    try testing.expectEqual(30, s.fps(plain));
    try testing.expectEqual(1, s.fps(cursor));
    try testing.expectEqual(0, s.fps(uncapped));

    // Shortly after a cursor change, and after the duration.
    s.cursor_changed = at(9_500);
    try testing.expectEqual(60, s.fps(cursor));
    try testing.expectEqual(30, s.fps(plain));
    s.cursor_changed = at(9_000);
    try testing.expectEqual(1, s.fps(cursor));

    // Unfocused lowers every rate, including uncapped, but never raises.
    s.focused = false;
    try testing.expectEqual(5, s.fps(plain));
    try testing.expectEqual(1, s.fps(cursor));
    try testing.expectEqual(5, s.fps(uncapped));
    s.unfocused_fps = 0;
    try testing.expectEqual(30, s.fps(plain));

    // Saving power lowers every rate the same way, only while saving.
    s.focused = true;
    s.power_saving_fps = 10;
    try testing.expectEqual(30, s.fps(plain));
    s.saving_power = true;
    try testing.expectEqual(10, s.fps(plain));
    try testing.expectEqual(1, s.fps(cursor));
    try testing.expectEqual(10, s.fps(uncapped));
    s.cursor_changed = at(9_500);
    try testing.expectEqual(10, s.fps(cursor));

    // With both, the lower one applies.
    s.focused = false;
    s.unfocused_fps = 5;
    try testing.expectEqual(5, s.fps(plain));
    s.unfocused_fps = 20;
    try testing.expectEqual(10, s.fps(plain));
}

test "intervalNs" {
    const testing = std.testing;
    const s = testSchedule(0);
    try testing.expectEqual(100 * std.time.ns_per_ms, s.intervalNs(.{ .fps = 10 }));
    try testing.expectEqual(0, s.intervalNs(.{}));
    try testing.expectEqual(4_166_666, s.intervalNs(.{ .fps = 240 }));
    // The timer never wakes faster than the draw interval.
    try testing.expectEqual(8, s.wakeMs(s.intervalNs(.{ .fps = 240 })));
}

test "everyRefresh" {
    const testing = std.testing;
    const s = testSchedule(0);
    try testing.expect(s.everyRefresh(.{}));
    try testing.expect(s.everyRefresh(.{ .fps = 240 }));
    // 125 fps is exactly the 8 ms draw interval.
    try testing.expect(s.everyRefresh(.{ .fps = 125 }));
    try testing.expect(!s.everyRefresh(.{ .fps = 60 }));

    // On a 60 Hz display, any cap at or above 60 follows the display.
    var slow = s;
    slow.refresh_interval_ns = 16_666_667;
    try testing.expect(slow.everyRefresh(.{ .fps = 60 }));
    try testing.expect(slow.everyRefresh(.{ .fps = 90 }));
    try testing.expect(!slow.everyRefresh(.{ .fps = 59 }));

    // A fast display can also pace a shader at the timer's limit.
    var fast = s;
    fast.refresh_interval_ns = 6_944_444;
    try testing.expect(fast.everyRefresh(.{ .fps = 125 }));
    try testing.expect(!fast.everyRefresh(.{ .fps = 120 }));
}

test "a fast display can draw more often than the timer" {
    const testing = std.testing;
    var s = testSchedule(0);
    s.refresh_interval_ns = 6_944_444; // 144 Hz
    for ([_]u8{ 0, 144, 255 }) |rate| {
        const options: Options = .{ .fps = rate };
        var last = s.now;
        for (0..144) |_| {
            s.now = s.now.addDuration(.{ .nanoseconds = s.refresh_interval_ns.? });
            try testing.expect(s.due(options, last));
            last = s.runTime(options, last);
        }
    }
}

/// How often a shader runs in a second of draws `tick_ns` apart.
fn testRuns(refresh_ns: ?u64, tick_ns: i96, rate: u8) usize {
    var s = testSchedule(0);
    s.refresh_interval_ns = refresh_ns;
    const options: Options = .{ .fps = rate };
    var last = s.now;
    var runs: usize = 0;
    while (s.now.nanoseconds + tick_ns <= std.time.ns_per_s) {
        s.now = s.now.addDuration(.{ .nanoseconds = tick_ns });
        if (!s.due(options, last)) continue;
        last = s.runTime(options, last);
        runs += 1;
    }
    return runs;
}

test "fps holds whatever the display's refresh rate" {
    const testing = std.testing;
    // On a still faster display, 240 Hz.
    try testing.expectEqual(144, testRuns(4_166_666, 4_166_666, 144));
    // The known refresh rate, 60 Hz, is wrong: it's 144 Hz.
    try testing.expectEqual(60, testRuns(16_666_666, 6_944_444, 60));
    // Unknown, and terminal output draws far more often.
    try testing.expectEqual(125, testRuns(null, 1_500_000, 125));
}

test "due" {
    const testing = std.testing;
    const s = testSchedule(1_000);
    const options: Options = .{ .fps = 10 };

    // Never ran, or uncapped: due.
    try testing.expect(s.due(options, null));
    try testing.expect(s.due(.{}, at(999)));

    // 100 ms interval: 60 ms in, 40 ms to go.
    try testing.expectEqual(40 * std.time.ns_per_ms, s.dueInNs(options, at(940)));
    try testing.expect(!s.due(options, at(940)));

    // Within half the draw interval of the deadline counts as due.
    try testing.expect(s.due(options, at(904)));
    try testing.expect(!s.due(options, at(905)));
    try testing.expect(s.due(options, at(800)));

    // Not animating: only a shader that never ran is due.
    var stopped = s;
    stopped.animation = .false;
    try testing.expect(stopped.due(options, null));
    try testing.expect(!stopped.due(options, at(800)));
    try testing.expect(!stopped.due(.{}, at(999)));
}

test "animating" {
    const testing = std.testing;
    var s = testSchedule(60_000);
    try testing.expect(s.animating());
    s.focused = false;
    try testing.expect(!s.animating());
    s.animation = .always;
    try testing.expect(s.animating());
    s.animation = .false;
    s.focused = true;
    try testing.expect(!s.animating());

    // Idle stops it even with `always`.
    s.animation = .always;
    s.activity = at(29_000);
    s.idle_ms = 30_000;
    try testing.expect(!s.animating());
    s.activity = at(30_001);
    try testing.expect(s.animating());
}

test "wake when cursor-fps expires before the next frame" {
    const testing = std.testing;
    var s = testSchedule(0);
    s.refresh_interval_ns = 6_944_444;
    s.cursor_changed = s.now;
    const options: Options = .{
        .@"cursor-fps" = 1,
        .@"cursor-duration" = .{ .duration = 100 * std.time.ns_per_ms },
    };

    // The timer wakes at 100 ms even though the next frame is 1 s away.
    try testing.expect(!s.everyRefresh(options));
    try testing.expectEqual(100, s.wakeMs(s.wakeInNs(options, at(0))));
    s.now = at(99);
    try testing.expect(!s.due(options, at(0)));
    s.now = at(100);
    try testing.expect(s.due(options, at(0)));
    try testing.expect(s.everyRefresh(options));

    // A slower normal rate resumes without an extra frame at expiry.
    var slow = options;
    slow.fps = 1;
    slow.@"cursor-fps" = 30;
    s.now = at(0);
    try testing.expectEqual(34, s.wakeMs(s.wakeInNs(slow, at(0))));
    s.now = at(100);
    try testing.expect(!s.due(slow, at(67)));
    try testing.expectEqual(967, s.wakeMs(s.wakeInNs(slow, at(67))));
}

test "runTime" {
    const testing = std.testing;
    const s = testSchedule(1_000);
    const options: Options = .{ .fps = 10 };

    // Never ran, or uncapped: now.
    try testing.expectEqual(at(1_000), s.runTime(options, null));
    try testing.expectEqual(at(1_000), s.runTime(.{}, at(900)));

    // Close to when it was due, on time, late or early: the due time.
    try testing.expectEqual(at(1_000), s.runTime(options, at(900)));
    try testing.expectEqual(at(998), s.runTime(options, at(898)));
    try testing.expectEqual(at(1_003), s.runTime(options, at(903)));
    try testing.expectEqual(at(901), s.runTime(options, at(801)));

    // Early for another reason, or a whole frame behind: now.
    try testing.expectEqual(at(1_000), s.runTime(options, at(905)));
    try testing.expectEqual(at(1_000), s.runTime(options, at(800)));
}

test "active" {
    const testing = std.testing;
    var s = testSchedule(10_000);
    const cursor_only: Options = .{
        .@"cursor-only" = true,
        .@"cursor-duration" = .{ .duration = 500 * std.time.ns_per_ms },
    };

    try testing.expect(s.active(.{}, false));
    try testing.expect(!s.active(cursor_only, false));
    try testing.expect(s.active(cursor_only, true));
    s.cursor_changed = at(9_600);
    try testing.expect(s.active(cursor_only, false));
    s.cursor_changed = at(9_500);
    try testing.expect(!s.active(cursor_only, false));

    // Each shader has its own duration.
    try testing.expect(s.active(.{ .@"cursor-only" = true }, false));
}

test "activeChangeInNs" {
    const testing = std.testing;
    var s = testSchedule(10_000);
    const cursor_only: Options = .{
        .@"cursor-only" = true,
        .@"cursor-duration" = .{ .duration = 500 * std.time.ns_per_ms },
    };

    // Never skipped: never changes.
    try testing.expectEqual(null, s.activeChangeInNs(.{}, false, true));
    try testing.expectEqual(null, s.activeChangeInNs(cursor_only, true, true));

    // Skipped, as at the last draw: only a cursor change, which draws
    // anyway, makes it active again.
    try testing.expectEqual(null, s.activeChangeInNs(cursor_only, false, false));

    // Active: changes when the duration ends, 300 ms from now.
    s.cursor_changed = at(9_800);
    try testing.expectEqual(
        300 * std.time.ns_per_ms,
        s.activeChangeInNs(cursor_only, false, true),
    );
    // Just before the end it's still active.
    s.cursor_changed = at(9_501);
    try testing.expect(s.active(cursor_only, false));
    try testing.expectEqual(
        std.time.ns_per_ms,
        s.activeChangeInNs(cursor_only, false, true),
    );

    // Changed since the last draw, either way: due now.
    s.cursor_changed = at(9_500);
    try testing.expectEqual(0, s.activeChangeInNs(cursor_only, false, true));
    s.cursor_changed = at(9_800);
    try testing.expectEqual(0, s.activeChangeInNs(cursor_only, false, false));
}

test "idle" {
    const testing = std.testing;
    var s = testSchedule(60_000);
    s.activity = at(29_000);
    try testing.expect(!s.idle());
    s.idle_ms = 30_000;
    try testing.expect(s.idle());
    s.activity = at(30_001);
    try testing.expect(!s.idle());
    s.activity = null;
    try testing.expect(!s.idle());
}

test "wakeMs" {
    const testing = std.testing;
    const s = testSchedule(0);
    try testing.expectEqual(null, s.wakeMs(null));
    try testing.expectEqual(8, s.wakeMs(0));
    try testing.expectEqual(8, s.wakeMs(-5 * std.time.ns_per_ms));
    try testing.expectEqual(8, s.wakeMs(3 * std.time.ns_per_ms));
    // Rounded up, so the wake never comes before the shader is due.
    try testing.expectEqual(34, s.wakeMs(33_300_000));
    try testing.expectEqual(1000, s.wakeMs(std.time.ns_per_s));
}

test "backgroundLayers" {
    const testing = std.testing;
    try testing.expectEqual(0, backgroundLayers(&.{}));
    try testing.expectEqual(0, backgroundLayers(&.{ false, true }));
    try testing.expectEqual(2, backgroundLayers(&.{ true, true, false, true }));
    try testing.expectEqual(4, backgroundLayers(&.{ true, true, true, true, true }));
}

test "stageSize" {
    const testing = std.testing;
    {
        const width, const height = stageSize(1001, 601, 1);
        try testing.expectEqual(1001, width);
        try testing.expectEqual(601, height);
    }
    {
        const width, const height = stageSize(1000, 600, 4);
        try testing.expectEqual(250, width);
        try testing.expectEqual(150, height);
    }
    {
        // Rounded up, so the enlarged output covers the screen.
        const width, const height = stageSize(1001, 601, 3);
        try testing.expectEqual(334, width);
        try testing.expectEqual(201, height);
    }
}
