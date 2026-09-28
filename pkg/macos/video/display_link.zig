const std = @import("std");
const c = @import("c.zig").c;

pub const DisplayLink = opaque {
    pub const Error = error{
        CreationFailed,
        InvalidOperation,
    };

    pub fn createWithActiveCGDisplays() Error!*DisplayLink {
        var result: ?*DisplayLink = null;
        if (c.CVDisplayLinkCreateWithActiveCGDisplays(
            @ptrCast(&result),
        ) != c.kCVReturnSuccess)
            return error.CreationFailed;

        return result orelse error.CreationFailed;
    }

    pub fn release(self: *DisplayLink) void {
        c.CVDisplayLinkRelease(@ptrCast(self));
    }

    pub fn start(self: *DisplayLink) Error!void {
        if (c.CVDisplayLinkStart(@ptrCast(self)) != c.kCVReturnSuccess)
            return error.InvalidOperation;
    }

    pub fn stop(self: *DisplayLink) Error!void {
        if (c.CVDisplayLinkStop(@ptrCast(self)) != c.kCVReturnSuccess)
            return error.InvalidOperation;
    }

    pub fn isRunning(self: *DisplayLink) bool {
        return c.CVDisplayLinkIsRunning(@ptrCast(self)) != 0;
    }

    /// The time between refreshes of the current display, in
    /// nanoseconds, or null if it isn't known.
    pub fn nominalRefreshPeriodNs(self: *DisplayLink) ?u64 {
        return periodNs(c.CVDisplayLinkGetNominalOutputVideoRefreshPeriod(@ptrCast(self)));
    }

    /// The time between refreshes of the given display, in nanoseconds,
    /// or null if it isn't known. This doesn't need a display link of
    /// its own to be bound to the display first, so it is right as soon
    /// as the display is known.
    pub fn displayRefreshPeriodNs(display_id: c.CGDirectDisplayID) ?u64 {
        var result: ?*DisplayLink = null;
        if (c.CVDisplayLinkCreateWithCGDisplay(
            display_id,
            @ptrCast(&result),
        ) != c.kCVReturnSuccess) return null;
        const link = result orelse return null;
        defer link.release();
        return link.nominalRefreshPeriodNs();
    }

    fn periodNs(period: c.CVTime) ?u64 {
        if (period.flags & c.kCVTimeIsIndefinite != 0) return null;
        if (period.timeValue <= 0 or period.timeScale <= 0) return null;
        return @intCast(@divTrunc(
            @as(i128, period.timeValue) * std.time.ns_per_s,
            period.timeScale,
        ));
    }

    pub fn setCurrentCGDisplay(
        self: *DisplayLink,
        display_id: c.CGDirectDisplayID,
    ) Error!void {
        if (c.CVDisplayLinkSetCurrentCGDisplay(
            @ptrCast(self),
            display_id,
        ) != c.kCVReturnSuccess)
            return error.InvalidOperation;
    }

    // Note: this purposely throws away a ton of arguments I didn't need.
    // It would be trivial to refactor this into Zig types and properly
    // pass this through.
    pub fn setOutputCallback(
        self: *DisplayLink,
        comptime Userdata: type,
        comptime callbackFn: *const fn (*DisplayLink, ?*Userdata) void,
        userinfo: ?*Userdata,
    ) Error!void {
        if (c.CVDisplayLinkSetOutputCallback(
            @ptrCast(self),
            @ptrCast(&(struct {
                fn callback(
                    displayLink: *DisplayLink,
                    inNow: *const c.CVTimeStamp,
                    inOutputTime: *const c.CVTimeStamp,
                    flagsIn: c.CVOptionFlags,
                    flagsOut: *c.CVOptionFlags,
                    inner_userinfo: ?*anyopaque,
                ) callconv(.c) c.CVReturn {
                    _ = inNow;
                    _ = inOutputTime;
                    _ = flagsIn;
                    _ = flagsOut;

                    callbackFn(
                        displayLink,
                        @ptrCast(@alignCast(inner_userinfo)),
                    );
                    return c.kCVReturnSuccess;
                }
            }).callback),
            userinfo,
        ) != c.kCVReturnSuccess)
            return error.InvalidOperation;
    }
};
