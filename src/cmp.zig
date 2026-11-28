// Copyright (c) 2026 EisenWild <eisenofdaemon@national.shitposting.agency>
// SPDX-License-Identifier: Apache-2.0

const std = @import("std");
const lib = @import("lib.zig");

const HELP =
    \\Usage: cmp [OPTION]... FILE1 [FILE2 [SKIP1 [SKIP2]]]
    \\Compare two files byte by byte.
    \\If FILE2 is omitted or is -, read standard input.
    \\
    \\  -b, --print-bytes          print differing bytes
    \\  -i, --ignore-initial=SKIP  skip the first SKIP bytes of both inputs
    \\  -l, --verbose              output byte numbers and differing byte values
    \\  -n, --bytes=LIMIT          compare at most LIMIT bytes
    \\  -s, --silent, --quiet      suppress all normal output
    \\      --help                 display this help and exit
    \\      --version              output version information and exit
    \\
;

const Options = struct {
    silent: bool = false,
    verbose: bool = false,
    print_bytes: bool = false,
    skip1: u64 = 0,
    skip2: u64 = 0,
    limit: ?u64 = null,
};

pub fn main(init: std.process.Init) !u8 {
    const alloc = init.arena.allocator();
    const args = try init.minimal.args.toSlice(alloc);

    if (args.len > 1) {
        if (std.mem.eql(u8, args[1], "--version")) {
            lib.printVersion(init.io, "cmp");
            return 0;
        }
        if (std.mem.eql(u8, args[1], "--help")) {
            lib.out(init.io, HELP);
            return 0;
        }
    }

    var opts = Options{};
    var operands_start: usize = 1;
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a: []const u8 = args[i];
        if (std.mem.eql(u8, a, "--")) {
            i += 1;
            break;
        } else if (std.mem.eql(u8, a, "-s") or std.mem.eql(u8, a, "--silent") or
            std.mem.eql(u8, a, "--quiet"))
        {
            opts.silent = true;
        } else if (std.mem.eql(u8, a, "-l") or std.mem.eql(u8, a, "--verbose")) {
            opts.verbose = true;
        } else if (std.mem.eql(u8, a, "-b") or std.mem.eql(u8, a, "--print-bytes")) {
            opts.print_bytes = true;
        } else if (std.mem.eql(u8, a, "-i") or std.mem.eql(u8, a, "--ignore-initial")) {
            i += 1;
            if (i >= args.len) {
                lib.usageError(init.io, "cmp", "option requires an argument");
                return 2;
            }
            parseSkip(args[i], &opts) catch {
                lib.eprint(init.io, "cmp: invalid --ignore-initial value '{s}'\n", .{args[i]});
                return 2;
            };
        } else if (std.mem.startsWith(u8, a, "-i") and a.len > 2) {
            parseSkip(a[2..], &opts) catch {
                lib.eprint(init.io, "cmp: invalid --ignore-initial value '{s}'\n", .{a[2..]});
                return 2;
            };
        } else if (std.mem.eql(u8, a, "-n") or std.mem.eql(u8, a, "--bytes")) {
            i += 1;
            if (i >= args.len) {
                lib.usageError(init.io, "cmp", "option requires an argument");
                return 2;
            }
            opts.limit = std.fmt.parseInt(u64, args[i], 10) catch {
                lib.eprint(init.io, "cmp: invalid --bytes value '{s}'\n", .{args[i]});
                return 2;
            };
        } else if (std.mem.startsWith(u8, a, "-n") and a.len > 2) {
            opts.limit = std.fmt.parseInt(u64, a[2..], 10) catch {
                lib.eprint(init.io, "cmp: invalid --bytes value '{s}'\n", .{a[2..]});
                return 2;
            };
        } else if (a.len > 1 and a[0] == '-') {
            lib.usageError(init.io, "cmp", "invalid option");
            return 2;
        } else {
            break;
        }
    }
    operands_start = i;

    const operands = args[operands_start..];
    if (operands.len == 0) {
        lib.usageError(init.io, "cmp", "missing operand");
        return 2;
    }

    const p1 = operands[0];
    const p2: []const u8 = if (operands.len >= 2) operands[1] else "-";
    if (operands.len >= 3) opts.skip1 = std.fmt.parseInt(u64, operands[2], 10) catch 0;
    if (operands.len >= 4) opts.skip2 = std.fmt.parseInt(u64, operands[3], 10) catch 0;

    const d1_all = lib.readPath(init.io, alloc, p1, lib.default_limit) catch |err| {
        lib.eprint(init.io, "cmp: {s}: {s}\n", .{ p1, lib.errText(err) });
        return 2;
    };
    defer alloc.free(d1_all);

    const d2_all = lib.readPath(init.io, alloc, p2, lib.default_limit) catch |err| {
        lib.eprint(init.io, "cmp: {s}: {s}\n", .{ p2, lib.errText(err) });
        return 2;
    };
    defer alloc.free(d2_all);

    const s1: usize = @intCast(@min(opts.skip1, d1_all.len));
    const s2: usize = @intCast(@min(opts.skip2, d2_all.len));
    var d1 = d1_all[s1..];
    var d2 = d2_all[s2..];
    if (opts.limit) |lim| {
        const n: usize = @intCast(lim);
        d1 = d1[0..@min(d1.len, n)];
        d2 = d2[0..@min(d2.len, n)];
    }

    var buf: [8192]u8 = undefined;
    var w = std.Io.File.stdout().writer(init.io, &buf);
    const out = &w.interface;
    defer out.flush() catch {};

    const common = @min(d1.len, d2.len);
    var line: u64 = 1;
    var diffs: u64 = 0;

    var j: usize = 0;
    while (j < common) : (j += 1) {
        if (d1[j] != d2[j]) {
            diffs += 1;
            if (!opts.silent) {
                if (opts.verbose) {
                    try out.print("{d} {o:0>3} {o:0>3}\n", .{ j + 1, d1[j], d2[j] });
                } else {
                    try out.print("{s} {s} differ: byte {d}, line {d}", .{ p1, p2, j + 1, line });
                    if (opts.print_bytes) {
                        var nb1: [8]u8 = undefined;
                        var nb2: [8]u8 = undefined;
                        try out.print(" is {o:0>3} {s} {o:0>3} {s}", .{
                            d1[j], byteName(d1[j], &nb1), d2[j], byteName(d2[j], &nb2),
                        });
                    }
                    try out.writeByte('\n');
                    return 1;
                }
            } else {
                return 1;
            }
        }
        if (d1[j] == '\n') line += 1;
    }

    if (diffs > 0) return 1;

    if (d1.len != d2.len) {
        const shorter = if (d1.len < d2.len) p1 else p2;
        if (!opts.silent) {
            try out.print("cmp: EOF on {s} after byte {d}, in line {d}\n", .{ shorter, common, line });
        }
        return 1;
    }

    return 0;
}

fn parseSkip(s: []const u8, opts: *Options) !void {
    if (std.mem.indexOfScalar(u8, s, ':')) |colon| {
        opts.skip1 = try std.fmt.parseInt(u64, s[0..colon], 10);
        opts.skip2 = try std.fmt.parseInt(u64, s[colon + 1 ..], 10);
    } else {
        opts.skip1 = try std.fmt.parseInt(u64, s, 10);
        opts.skip2 = opts.skip1;
    }
}

fn byteName(b: u8, buf: *[8]u8) []const u8 {
    if (b >= 32 and b <= 126) {
        buf[0] = b;
        return buf[0..1];
    }
    switch (b) {
        0 => return "^@",
        1...26 => {
            buf[0] = '^';
            buf[1] = b + 64;
            return buf[0..2];
        },
        27 => return "^[",
        28...31 => {
            buf[0] = '^';
            buf[1] = b + 64;
            return buf[0..2];
        },
        127 => return "^?",
        else => {
            const lo = b & 0x7f;
            buf[0] = 'M';
            buf[1] = '-';
            if (lo >= 32 and lo <= 126) {
                buf[2] = lo;
                return buf[0..3];
            }
            buf[2] = '^';
            buf[3] = lo + 64;
            return buf[0..4];
        },
    }
}
