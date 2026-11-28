// Copyright (c) 2026 EisenWild <eisenofdaemon@national.shitposting.agency>
// SPDX-License-Identifier: Apache-2.0

const std = @import("std");
const lib = @import("lib.zig");

const HELP =
    \\Usage: echo [SHORT-OPTION]... [STRING]...
    \\Echo the STRING(s) to standard output.
    \\
    \\  -n             do not output the trailing newline
    \\  -e             enable interpretation of backslash escapes
    \\  -E             disable interpretation of backslash escapes (default)
    \\      --help     display this help and exit
    \\      --version  output version information and exit
    \\
    \\If -e is in effect, the following sequences are recognized:
    \\  \\a \\b \\c \\e \\f \\n \\r \\t \\v \\\\ \\0NNN \\xHH
    \\
;

pub fn main(init: std.process.Init) !u8 {
    const alloc = init.arena.allocator();
    const args = try init.minimal.args.toSlice(alloc);

    if (args.len > 1) {
        if (std.mem.eql(u8, args[1], "--version")) {
            lib.printVersion(init.io, "echo");
            return 0;
        }
        if (std.mem.eql(u8, args[1], "--help")) {
            lib.out(init.io, HELP);
            return 0;
        }
    }

    var newline = true;
    var escapes = false;

    var i: usize = 1;
    while (i < args.len and isOptionCluster(args[i])) : (i += 1) {
        for (args[i][1..]) |c| switch (c) {
            'n' => newline = false,
            'e' => escapes = true,
            'E' => escapes = false,
            else => unreachable,
        };
    }

    var buf: [8192]u8 = undefined;
    var w = std.Io.File.stdout().writer(init.io, &buf);
    const out = &w.interface;
    defer out.flush() catch {};

    var stopped = false;
    for (args[i..], 0..) |arg, idx| {
        if (idx != 0) out.writeByte(' ') catch return 1;
        if (escapes) {
            if (!writeEscaped(out, arg)) {
                stopped = true;
                break;
            }
        } else {
            out.writeAll(arg) catch return 1;
        }
    }

    if (newline and !stopped) out.writeByte('\n') catch return 1;
    return 0;
}

fn isOptionCluster(arg: []const u8) bool {
    if (arg.len < 2 or arg[0] != '-') return false;
    for (arg[1..]) |c| {
        if (c != 'n' and c != 'e' and c != 'E') return false;
    }
    return true;
}

/// Interpret backslash escapes. Returns false when `\c` was seen, which
/// suppresses all further output including the trailing newline.
fn writeEscaped(out: *std.Io.Writer, s: []const u8) bool {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] != '\\' or i + 1 >= s.len) {
            out.writeByte(s[i]) catch return true;
            continue;
        }
        i += 1;
        switch (s[i]) {
            'a' => out.writeByte(0x07) catch return true,
            'b' => out.writeByte(0x08) catch return true,
            'c' => return false,
            'e' => out.writeByte(0x1b) catch return true,
            'f' => out.writeByte(0x0c) catch return true,
            'n' => out.writeByte('\n') catch return true,
            'r' => out.writeByte('\r') catch return true,
            't' => out.writeByte('\t') catch return true,
            'v' => out.writeByte(0x0b) catch return true,
            '\\' => out.writeByte('\\') catch return true,
            '0' => {
                var val: u8 = 0;
                var n: usize = 0;
                while (n < 3 and i + 1 < s.len and s[i + 1] >= '0' and s[i + 1] <= '7') : (n += 1) {
                    i += 1;
                    val = val * 8 + (s[i] - '0');
                }
                out.writeByte(val) catch return true;
            },
            'x' => {
                var val: u8 = 0;
                var n: usize = 0;
                while (n < 2 and i + 1 < s.len and isHex(s[i + 1])) : (n += 1) {
                    i += 1;
                    val = val * 16 + hexVal(s[i]);
                }
                if (n == 0) {
                    out.writeAll("\\x") catch return true;
                } else {
                    out.writeByte(val) catch return true;
                }
            },
            else => {
                out.writeByte('\\') catch return true;
                out.writeByte(s[i]) catch return true;
            },
        }
    }
    return true;
}

fn isHex(c: u8) bool {
    return (c >= '0' and c <= '9') or (c >= 'a' and c <= 'f') or (c >= 'A' and c <= 'F');
}

fn hexVal(c: u8) u8 {
    return switch (c) {
        '0'...'9' => c - '0',
        'a'...'f' => c - 'a' + 10,
        'A'...'F' => c - 'A' + 10,
        else => 0,
    };
}
