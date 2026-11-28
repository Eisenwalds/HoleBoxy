// Copyright (c) 2026 EisenWild <eisenofdaemon@national.shitposting.agency>
// SPDX-License-Identifier: Apache-2.0

const std = @import("std");
const lib = @import("lib.zig");

const HELP =
    \\Usage: rev [OPTION]... [FILE]...
    \\Reverse the order of characters in every line.
    \\With no FILE, or when FILE is -, read standard input.
    \\
    \\      --help     display this help and exit
    \\      --version  output version information and exit
    \\
;

pub fn main(init: std.process.Init) !u8 {
    const alloc = init.arena.allocator();
    const args = try init.minimal.args.toSlice(alloc);

    if (args.len > 1) {
        if (std.mem.eql(u8, args[1], "--version")) {
            lib.printVersion(init.io, "rev");
            return 0;
        }
        if (std.mem.eql(u8, args[1], "--help")) {
            lib.out(init.io, HELP);
            return 0;
        }
    }

    var files_start: usize = 1;
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a: []const u8 = args[i];
        if (std.mem.eql(u8, a, "--")) {
            i += 1;
            break;
        } else if (a.len > 1 and a[0] == '-') {
            lib.usageError(init.io, "rev", "invalid option");
            return 1;
        } else {
            break;
        }
    }
    files_start = i;

    var buf: [8192]u8 = undefined;
    var w = std.Io.File.stdout().writer(init.io, &buf);
    const out = &w.interface;
    defer out.flush() catch {};

    const files = args[files_start..];
    if (files.len == 0) {
        const data = lib.readAll(init.io, alloc, std.Io.File.stdin(), lib.default_limit) catch {
            lib.eprint(init.io, "rev: standard input: read error\n", .{});
            return 1;
        };
        defer alloc.free(data);
        try reverseLines(out, data);
        return 0;
    }

    var status: u8 = 0;
    for (files) |p| {
        const data = lib.readPath(init.io, alloc, p, lib.default_limit) catch |err| {
            lib.eprint(init.io, "rev: {s}: {s}\n", .{ p, lib.errText(err) });
            status = 1;
            continue;
        };
        defer alloc.free(data);
        try reverseLines(out, data);
    }
    return status;
}

fn reverseLines(out: *std.Io.Writer, data: []const u8) !void {
    var idx: usize = 0;
    while (idx < data.len) {
        const nl = std.mem.indexOfScalarPos(u8, data, idx, '\n');
        const end = if (nl) |p| p else data.len;

        var j = end;
        while (j > idx) {
            j -= 1;
            try out.writeByte(data[j]);
        }
        if (nl != null) try out.writeByte('\n');

        idx = if (nl) |p| p + 1 else data.len;
    }
}
