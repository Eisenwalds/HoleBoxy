// Copyright (c) 2026 EisenWild <eisenofdaemon@national.shitposting.agency>
// SPDX-License-Identifier: Apache-2.0

const std = @import("std");
const lib = @import("lib.zig");

const HELP =
    \\Usage: catty [OPTION]... [FILE]...
    \\Concatenate FILE(s) to standard output.  With no FILE, or when FILE is -,
    \\read standard input.
    \\
    \\  -b, --number-nonblank   number nonempty output lines, overrides -n
    \\  -E, --show-ends         display $ at end of each line
    \\  -n, --number            number all output lines
    \\  -s, --squeeze-blank     suppress repeated empty output lines
    \\      --help              display this help and exit
    \\      --version           output version information and exit
    \\
;

const Options = struct {
    number: bool = false,
    number_nonblank: bool = false,
    show_ends: bool = false,
    squeeze: bool = false,
};

pub fn main(init: std.process.Init) !u8 {
    const alloc = init.arena.allocator();
    const args = try init.minimal.args.toSlice(alloc);

    if (args.len > 1) {
        if (std.mem.eql(u8, args[1], "--version")) {
            lib.printVersion(init.io, "catty");
            return 0;
        }
        if (std.mem.eql(u8, args[1], "--help")) {
            lib.out(init.io, HELP);
            return 0;
        }
    }

    var opts = Options{};
    var files_start: usize = 1;
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a: []const u8 = args[i];
        if (std.mem.eql(u8, a, "--")) {
            i += 1;
            break;
        } else if (std.mem.eql(u8, a, "-n") or std.mem.eql(u8, a, "--number")) {
            opts.number = true;
        } else if (std.mem.eql(u8, a, "-b") or std.mem.eql(u8, a, "--number-nonblank")) {
            opts.number_nonblank = true;
            opts.number = true;
        } else if (std.mem.eql(u8, a, "-E") or std.mem.eql(u8, a, "--show-ends")) {
            opts.show_ends = true;
        } else if (std.mem.eql(u8, a, "-s") or std.mem.eql(u8, a, "--squeeze-blank")) {
            opts.squeeze = true;
        } else if (std.mem.eql(u8, a, "-u")) {
            // accepted for compatibility; output is already unbuffered enough
        } else if (a.len > 1 and a[0] == '-') {
            lib.usageError(init.io, "catty", "invalid option");
            return 1;
        } else {
            break;
        }
    }
    files_start = i;

    const files = args[files_start..];

    var data: std.ArrayList(u8) = .empty;
    defer data.deinit(alloc);

    if (files.len == 0) {
        const chunk = lib.readAll(init.io, alloc, std.Io.File.stdin(), lib.default_limit) catch {
            lib.eprint(init.io, "catty: standard input: read error\n", .{});
            return 1;
        };
        defer alloc.free(chunk);
        try data.appendSlice(alloc, chunk);
    } else {
        var status: u8 = 0;
        for (files) |p| {
            const chunk = lib.readPath(init.io, alloc, p, lib.default_limit) catch |err| {
                lib.eprint(init.io, "catty: {s}: {s}\n", .{ p, lib.errText(err) });
                status = 1;
                continue;
            };
            defer alloc.free(chunk);
            try data.appendSlice(alloc, chunk);
        }
        if (status != 0) {
            // Still emit what was read successfully before reporting failure.
            try emit(init.io, data.items, opts);
            return status;
        }
    }

    emit(init.io, data.items, opts) catch return 1;
    return 0;
}

fn emit(io: std.Io, data: []const u8, opts: Options) !void {
    var buf: [8192]u8 = undefined;
    var w = std.Io.File.stdout().writer(io, &buf);
    const out = &w.interface;
    defer out.flush() catch {};

    var idx: usize = 0;
    var line_no: u64 = 0;
    var prev_blank = false;

    while (idx < data.len) {
        const nl = std.mem.indexOfScalarPos(u8, data, idx, '\n');
        const end = if (nl) |p| p else data.len;
        const content = data[idx..end];
        const blank = content.len == 0;

        if (opts.squeeze and blank and prev_blank) {
            idx = if (nl) |p| p + 1 else data.len;
            continue;
        }
        prev_blank = blank;

        const number_this = opts.number and (!opts.number_nonblank or !blank);
        if (number_this) {
            line_no += 1;
            try out.print("{d:6}\t", .{line_no});
        }
        try out.writeAll(content);
        if (opts.show_ends) try out.writeByte('$');
        if (nl != null) try out.writeByte('\n');

        idx = if (nl) |p| p + 1 else data.len;
    }
}
