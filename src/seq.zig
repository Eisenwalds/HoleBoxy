// Copyright (c) 2026 EisenWild <eisenofdaemon@national.shitposting.agency>
// SPDX-License-Identifier: Apache-2.0

const std = @import("std");
const lib = @import("lib.zig");

const HELP =
    \\Usage: seq [OPTION]... LAST
    \\   or: seq [OPTION]... FIRST LAST
    \\   or: seq [OPTION]... FIRST INCREMENT LAST
    \\Print numbers from FIRST to LAST, in steps of INCREMENT.
    \\
    \\  -f, --format=FORMAT      use printf(3) style FORMAT
    \\  -s, --separator=STRING   use STRING to separate numbers (default: \n)
    \\  -w, --equal-width        equalize width by padding with leading zeroes
    \\      --help               display this help and exit
    \\      --version            output version information and exit
    \\
;

extern "c" fn snprintf(str: [*]u8, size: usize, format: [*:0]const u8, ...) c_int;

const Options = struct {
    separator: []const u8 = "\n",
    format: ?[]const u8 = null,
    equal_width: bool = false,
};

pub fn main(init: std.process.Init) !u8 {
    const alloc = init.arena.allocator();
    const args = try init.minimal.args.toSlice(alloc);

    if (args.len > 1) {
        if (std.mem.eql(u8, args[1], "--version")) {
            lib.printVersion(init.io, "seq");
            return 0;
        }
        if (std.mem.eql(u8, args[1], "--help")) {
            lib.out(init.io, HELP);
            return 0;
        }
    }

    var opts = Options{};
    var nums_start: usize = 1;
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a: []const u8 = args[i];
        if (std.mem.eql(u8, a, "--")) {
            i += 1;
            break;
        } else if (std.mem.eql(u8, a, "-s") or std.mem.eql(u8, a, "--separator")) {
            i += 1;
            if (i >= args.len) {
                lib.usageError(init.io, "seq", "option requires an argument -- 's'");
                return 1;
            }
            opts.separator = args[i];
        } else if (std.mem.startsWith(u8, a, "-s") and a.len > 2) {
            opts.separator = a[2..];
        } else if (std.mem.eql(u8, a, "-f") or std.mem.eql(u8, a, "--format")) {
            i += 1;
            if (i >= args.len) {
                lib.usageError(init.io, "seq", "option requires an argument -- 'f'");
                return 1;
            }
            opts.format = args[i];
        } else if (std.mem.startsWith(u8, a, "-f") and a.len > 2) {
            opts.format = a[2..];
        } else if (std.mem.eql(u8, a, "-w") or std.mem.eql(u8, a, "--equal-width")) {
            opts.equal_width = true;
        } else if (a.len > 1 and a[0] == '-') {
            if (std.fmt.parseFloat(f64, a)) |_| {
                nums_start = i;
                break;
            } else |_| {
                lib.usageError(init.io, "seq", "invalid option");
                return 1;
            }
        } else {
            break;
        }
    }
    nums_start = i;

    const nums = args[nums_start..];
    var first: f64 = 1;
    var step: f64 = 1;
    var last: f64 = undefined;
    var precision: usize = 0;

    switch (nums.len) {
        1 => {
            last = parseNumber(init.io, nums[0]) catch return 1;
            precision = decimals(nums[0]);
        },
        2 => {
            first = parseNumber(init.io, nums[0]) catch return 1;
            last = parseNumber(init.io, nums[1]) catch return 1;
            precision = @max(decimals(nums[0]), decimals(nums[1]));
        },
        3 => {
            first = parseNumber(init.io, nums[0]) catch return 1;
            step = parseNumber(init.io, nums[1]) catch return 1;
            last = parseNumber(init.io, nums[2]) catch return 1;
            precision = @max(decimals(nums[0]), @max(decimals(nums[1]), decimals(nums[2])));
        },
        else => {
            lib.usageError(init.io, "seq", "missing operand");
            return 1;
        },
    }

    if (step == 0) {
        lib.eprint(init.io, "seq: invalid zero increment value\n", .{});
        return 1;
    }

    var width: usize = 0;
    if (opts.equal_width) {
        var b1: [64]u8 = undefined;
        var b2: [64]u8 = undefined;
        width = @max(formatNumber(&b1, first, precision, 0, opts.format).len, formatNumber(&b2, last, precision, 0, opts.format).len);
    }

    var buf: [8192]u8 = undefined;
    var w = std.Io.File.stdout().writer(init.io, &buf);
    const out = &w.interface;
    defer out.flush() catch {};

    const eps = @abs(step) * 1e-9;
    var cur = first;
    var count: usize = 0;

    if (step > 0) {
        while (cur <= last + eps) : (cur += step) {
            if (count > 0) try out.writeAll(opts.separator);
            var nb: [64]u8 = undefined;
            try out.writeAll(formatNumber(&nb, cur, precision, width, opts.format));
            count += 1;
            if (count > 10_000_000) break;
        }
    } else {
        while (cur >= last - eps) : (cur += step) {
            if (count > 0) try out.writeAll(opts.separator);
            var nb: [64]u8 = undefined;
            try out.writeAll(formatNumber(&nb, cur, precision, width, opts.format));
            count += 1;
            if (count > 10_000_000) break;
        }
    }
    if (count > 0) try out.writeByte('\n');
    return 0;
}

fn parseNumber(io: std.Io, s: []const u8) !f64 {
    return std.fmt.parseFloat(f64, s) catch {
        lib.eprint(io, "seq: invalid floating point argument: '{s}'\n", .{s});
        return error.InvalidNumber;
    };
}

fn decimals(s: []const u8) usize {
    const dot = std.mem.indexOfScalar(u8, s, '.') orelse return 0;
    var n: usize = 0;
    var i = dot + 1;
    while (i < s.len and s[i] >= '0' and s[i] <= '9') : (i += 1) n += 1;
    return n;
}

fn formatNumber(buf: []u8, value: f64, precision: usize, width: usize, format: ?[]const u8) []const u8 {
    var z: [64]u8 = undefined;
    const fmt_slice: []const u8 = if (format) |f|
        f
    else if (width > 0)
        "%0*.*f"
    else
        "%.*f";

    const n = @min(fmt_slice.len, z.len - 1);
    @memcpy(z[0..n], fmt_slice[0..n]);
    z[n] = 0;

    const rc: c_int = if (format != null)
        snprintf(buf.ptr, buf.len, @ptrCast(&z), value)
    else if (width > 0)
        snprintf(buf.ptr, buf.len, @ptrCast(&z), @as(c_int, @intCast(width)), @as(c_int, @intCast(precision)), value)
    else
        snprintf(buf.ptr, buf.len, @ptrCast(&z), @as(c_int, @intCast(precision)), value);

    if (rc <= 0) return "";
    const len: usize = @min(@as(usize, @intCast(rc)), buf.len - 1);
    return buf[0..len];
}
