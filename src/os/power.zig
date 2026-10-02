const std = @import("std");
const builtin = @import("builtin");
const macos = @import("macos");
const objc = @import("objc");

/// True if the computer is saving power: it runs on battery, Low Power
/// Mode is on, or it's hot enough that the system is slowing down. Only
/// macOS reports this so far; elsewhere it's always false. It's cheap
/// enough to call every few seconds, from any thread.
pub fn savingPower() bool {
    return switch (builtin.target.os.tag) {
        .macos => onBattery() or lowPowerOrHot(),
        else => false,
    };
}

/// True if the computer runs on battery. The time remaining estimate is
/// unlimited when it runs on a power adapter, or has no battery.
fn onBattery() bool {
    return macos.c.IOPSGetTimeRemainingEstimate() !=
        macos.c.kIOPSTimeRemainingUnlimited;
}

/// True if Low Power Mode is on, or the thermal state is serious or
/// critical, when the system asks apps to use less CPU and GPU.
fn lowPowerOrHot() bool {
    const NSProcessInfo = objc.getClass("NSProcessInfo") orelse return false;
    const info = NSProcessInfo.msgSend(objc.Object, objc.sel("processInfo"), .{});
    if (info.msgSend(bool, objc.sel("isLowPowerModeEnabled"), .{})) return true;

    // NSProcessInfoThermalStateSerious, and Critical after it.
    const serious = 2;
    return info.msgSend(c_long, objc.sel("thermalState"), .{}) >= serious;
}

test savingPower {
    // The answer depends on the machine; this checks that it links and
    // runs.
    _ = savingPower();
}
