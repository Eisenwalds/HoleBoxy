// Copyright (c) 2026 EisenWild <eisenofdaemon@national.shitposting.agency>
// SPDX-License-Identifier: Apache-2.0

const std = @import("std");

const HELP =
    \\Usage: sleep NUMBER[SUFFIX]...
    \\Pause for NUMBER seconds. SUFFIX may be s, m, h, or d.
    \\      --help     display this help and exit
    \\      --version  output version information and exit
    \\
;

pub fn main(init: std.process.Init) !u8 {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len > 1) {
        if (std.mem.eql(u8, args[1], "--version")) { printVersion(init.io, "sleep"); return 0; }
        if (std.mem.eql(u8, args[1], "--help")) { printHelp(init.io, HELP); return 0; }
    }
    if (args.len < 2) {
        printErr(init.io, "sleep: missing operand\nTry 'sleep --help' for more information.\n");
        return 1;
    }

    var total: f64 = 0;
    for (args[1..]) |a| {
        const secs = parseDuration(a) orelse {
            printErr(init.io, "sleep: invalid time interval\n");
            return 1;
        };
        total += secs;
    }
    if (total > 0) {
        const nanoseconds: u64 = @intFromFloat(total * @as(f64, @floatFromInt(std.time.ns_per_s)));
        try std.Io.Clock.Duration.sleep(.{ .clock = .awake, .raw = .fromNanoseconds(nanoseconds) }, init.io);
    }
    return 0;
}

fn parseDuration(s: []const u8) ?f64 {
    if (s.len == 0) return null;
    var mult: f64 = 1;
    var end = s.len;
    switch (s[s.len - 1]) {
        's' => { mult = 1; end -= 1; },
        'm' => { mult = 60; end -= 1; },
        'h' => { mult = 3600; end -= 1; },
        'd' => { mult = 86400; end -= 1; },
        else => {},
    }
    if (end == 0) return null;
    const n = std.fmt.parseFloat(f64, s[0..end]) catch return null;
    if (n < 0) return null;
    return n * mult;
}

fn printHelp(io: std.Io, text: []const u8) void {
    var buf: [1024]u8 = undefined;
    var w = std.Io.File.stdout().writer(io, &buf);
    w.interface.writeAll(text) catch {};
    w.interface.flush() catch {};
}
fn printVersion(io: std.Io, name: []const u8) void {
    var buf: [256]u8 = undefined;
    var w = std.Io.File.stdout().writer(io, &buf);
    w.interface.print("{s} (HoleBoxy) 0.1.0\n", .{name}) catch {};
    w.interface.flush() catch {};
}
fn printErr(io: std.Io, msg: []const u8) void {
    var buf: [256]u8 = undefined;
    var w = std.Io.File.stderr().writer(io, &buf);
    w.interface.writeAll(msg) catch {};
    w.interface.flush() catch {};
}
