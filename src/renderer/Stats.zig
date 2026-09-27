//! Frame statistics for measuring the renderer, such as the cost of custom
//! shaders. They're off unless the `GHOSTTY_RENDERER_STATS` environment
//! variable is set to a report interval in seconds:
//!
//!     GHOSTTY_RENDERER_STATS=5 GHOSTTY_LOG=stderr ghostty
//!
//! Every interval, each terminal's renderer logs one line with the scope
//! `renderer_stats`, and these rates per second over the interval:
//!
//!   * `fps` - Frames drawn.
//!   * `draws` - Draw calls, including those that found nothing to draw,
//!     which is about how often the renderer woke up to draw.
//!   * `draw_ms` - Milliseconds spent in draw calls. It's the time from
//!     the start to the end of each call, so it includes waiting for the
//!     draw lock and for a frame to be free, not only CPU time.
//!   * `gpu_ms` - Milliseconds the GPU spent on the drawn frames, from the
//!     start to the end of each frame's work, or `-` if the graphics API
//!     doesn't report it (only Metal does). This includes gaps between
//!     render passes, so it's higher than the shader time a GPU trace
//!     shows, but it moves with it.
//!   * `terminal` - Times the terminal itself was drawn. It's skipped
//!     when the first shader that reads it isn't due and only shaders
//!     after it are, since they read that shader's saved output.
//!   * `shaders` - Runs of each custom shader, in the order they're listed.
//!
//! It also logs `focused`, whether the terminal was focused at the end of
//! the interval (`1` or `0`), since unfocused terminals can animate at
//! other rates.
//!
//! The counters are atomic because frames complete on another thread and
//! the main thread can draw too.
const Stats = @This();

const std = @import("std");
const Allocator = std.mem.Allocator;
const global = @import("../global.zig");

const log = std.log.scoped(.renderer_stats);

/// The most custom shaders counted individually.
const max_shaders = 8;

const Counter = std.atomic.Value(u64);

/// How often to report, zero if the statistics are off.
interval_ms: u64 = 0,

/// When the current interval started.
start: std.Io.Timestamp = .zero,

draws: Counter = .init(0),
frames: Counter = .init(0),
draw_ns: Counter = .init(0),
gpu_ns: Counter = .init(0),
gpu_frames: Counter = .init(0),
terminal: Counter = .init(0),
shaders: [max_shaders]Counter = @splat(.init(0)),

/// Reads the interval from the environment. The statistics are off if it's
/// unset or invalid.
pub fn init(alloc: Allocator) Stats {
    const value = global.environ().getAlloc(
        alloc,
        "GHOSTTY_RENDERER_STATS",
    ) catch return .{};
    defer alloc.free(value);
    const seconds = std.fmt.parseInt(u32, value, 10) catch {
        log.warn("invalid GHOSTTY_RENDERER_STATS={s}, expected seconds", .{value});
        return .{};
    };
    return .{
        .interval_ms = @as(u64, seconds) * std.time.ms_per_s,
        .start = .now(global.io(), .awake),
    };
}

pub fn enabled(self: *const Stats) bool {
    return self.interval_ms > 0;
}

/// A draw call that started at `start` has finished.
pub fn draw(self: *Stats, start: std.Io.Timestamp) void {
    const now: std.Io.Timestamp = .now(global.io(), .awake);
    const ns = start.durationTo(now).nanoseconds;
    _ = self.draws.fetchAdd(1, .monotonic);
    _ = self.draw_ns.fetchAdd(@intCast(@max(ns, 0)), .monotonic);
}

/// A frame was drawn.
pub fn frame(self: *Stats) void {
    if (!self.enabled()) return;
    _ = self.frames.fetchAdd(1, .monotonic);
}

/// The terminal was drawn.
pub fn terminalPass(self: *Stats) void {
    if (!self.enabled()) return;
    _ = self.terminal.fetchAdd(1, .monotonic);
}

/// The custom shader at index `i` ran.
pub fn shaderRun(self: *Stats, i: usize) void {
    if (!self.enabled() or i >= max_shaders) return;
    _ = self.shaders[i].fetchAdd(1, .monotonic);
}

/// A frame took `seconds` of GPU time.
pub fn gpuTime(self: *Stats, seconds: f64) void {
    if (!self.enabled() or !(seconds >= 0)) return;
    const ns: u64 = @intFromFloat(seconds * std.time.ns_per_s);
    _ = self.gpu_ns.fetchAdd(ns, .monotonic);
    _ = self.gpu_frames.fetchAdd(1, .monotonic);
}

/// Logs the rates since the last report and starts a new interval.
/// `shader_count` is the number of custom shaders loaded, and `focused`
/// whether the terminal is focused.
pub fn report(self: *Stats, shader_count: usize, focused: bool) void {
    const now: std.Io.Timestamp = .now(global.io(), .awake);
    const elapsed: f64 = @floatFromInt(self.start.durationTo(now).nanoseconds);
    self.start = now;
    if (elapsed <= 0) return;
    const s = elapsed / std.time.ns_per_s;

    const frames = self.frames.swap(0, .monotonic);
    const gpu_frames = self.gpu_frames.swap(0, .monotonic);
    const gpu_ns = self.gpu_ns.swap(0, .monotonic);

    var gpu_buf: [32]u8 = undefined;
    const gpu: []const u8 = if (frames > 0 and gpu_frames == 0)
        "-"
    else
        std.fmt.bufPrint(&gpu_buf, "{d:.2}", .{ms(gpu_ns) / s}) catch "?";

    var shaders_buf: [max_shaders * 8]u8 = undefined;
    var shaders: std.Io.Writer = .fixed(&shaders_buf);
    for (&self.shaders, 0..) |*counter, i| {
        // Reset the ones that aren't loaded any more too, or their old runs
        // would count if a shader is added again.
        const runs: f64 = @floatFromInt(counter.swap(0, .monotonic));
        if (i >= shader_count) continue;
        if (i > 0) shaders.writeByte(',') catch break;
        shaders.print("{d:.1}", .{runs / s}) catch break;
    }

    log.info(
        "fps={d:.1} draws={d:.1} draw_ms={d:.2} gpu_ms={s} terminal={d:.1} shaders={s} focused={d}",
        .{
            @as(f64, @floatFromInt(frames)) / s,
            @as(f64, @floatFromInt(self.draws.swap(0, .monotonic))) / s,
            ms(self.draw_ns.swap(0, .monotonic)) / s,
            gpu,
            @as(f64, @floatFromInt(self.terminal.swap(0, .monotonic))) / s,
            shaders.buffered(),
            @intFromBool(focused),
        },
    );
}

fn ms(ns: u64) f64 {
    return @as(f64, @floatFromInt(ns)) / std.time.ns_per_ms;
}

test "off by default" {
    var stats: Stats = .{};
    try std.testing.expect(!stats.enabled());
    stats.frame();
    stats.shaderRun(0);
    stats.gpuTime(0.001);
    try std.testing.expectEqual(0, stats.frames.load(.monotonic));
    try std.testing.expectEqual(0, stats.shaders[0].load(.monotonic));
    try std.testing.expectEqual(0, stats.gpu_frames.load(.monotonic));
}

test "report resets shaders that were removed" {
    var stats: Stats = .{ .interval_ms = 1000 };
    stats.shaderRun(0);
    stats.shaderRun(1);
    stats.report(1, true);
    try std.testing.expectEqual(0, stats.shaders[0].load(.monotonic));
    try std.testing.expectEqual(0, stats.shaders[1].load(.monotonic));
}

test "counts when on" {
    var stats: Stats = .{ .interval_ms = 1000 };
    stats.frame();
    stats.frame();
    stats.shaderRun(1);
    stats.shaderRun(max_shaders);
    stats.gpuTime(0.002);
    try std.testing.expectEqual(2, stats.frames.load(.monotonic));
    try std.testing.expectEqual(1, stats.shaders[1].load(.monotonic));
    try std.testing.expectEqual(2 * std.time.ns_per_ms, stats.gpu_ns.load(.monotonic));
}
