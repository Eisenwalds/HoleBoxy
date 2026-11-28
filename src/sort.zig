// Copyright (c) 2026 EisenWild <eisenofdaemon@national.shitposting.agency>
// SPDX-License-Identifier: Apache-2.0

const std = @import("std");
const lib = @import("lib.zig");

const HELP =
    \\Usage: sort [OPTION]... [FILE]...
    \\Write sorted concatenation of all FILE(s) to standard output.
    \\With no FILE, or when FILE is -, read standard input.
    \\
    \\  -b, --ignore-leading-blanks  ignore leading blanks
    \\  -f, --ignore-case            fold lower case to upper case characters
    \\  -n, --numeric-sort           compare according to string numerical value
    \\  -o, --output=FILE            write result to FILE instead of standard output
    \\  -r, --reverse                reverse the result of comparisons
    \\  -u, --unique                 output only the first of an equal run
    \\      --help                   display this help and exit
    \\      --version                output version information and exit
    \\
;

const Options = struct {
    reverse: bool = false,
    numeric: bool = false,
    unique: bool = false,
    fold: bool = false,
    blanks: bool = false,
    output: ?[]const u8 = null,
};

pub fn main(init: std.process.Init) !u8 {
    const alloc = init.arena.allocator();
    const args = try init.minimal.args.toSlice(alloc);

    if (args.len > 1) {
        if (std.mem.eql(u8, args[1], "--version")) {
            lib.printVersion(init.io, "sort");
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
        } else if (std.mem.eql(u8, a, "-r") or std.mem.eql(u8, a, "--reverse")) {
            opts.reverse = true;
        } else if (std.mem.eql(u8, a, "-n") or std.mem.eql(u8, a, "--numeric-sort")) {
            opts.numeric = true;
        } else if (std.mem.eql(u8, a, "-u") or std.mem.eql(u8, a, "--unique")) {
            opts.unique = true;
        } else if (std.mem.eql(u8, a, "-f") or std.mem.eql(u8, a, "--ignore-case")) {
            opts.fold = true;
        } else if (std.mem.eql(u8, a, "-b") or std.mem.eql(u8, a, "--ignore-leading-blanks")) {
            opts.blanks = true;
        } else if (std.mem.eql(u8, a, "-o") or std.mem.eql(u8, a, "--output")) {
            i += 1;
            if (i >= args.len) {
                lib.usageError(init.io, "sort", "option requires an argument -- 'o'");
                return 1;
            }
            opts.output = args[i];
        } else if (std.mem.startsWith(u8, a, "--output=")) {
            opts.output = a["--output=".len..];
        } else if (std.mem.startsWith(u8, a, "-o") and a.len > 2) {
            opts.output = a[2..];
        } else if (a.len > 1 and a[0] == '-' and a[1] != '-') {
            for (a[1..]) |c| switch (c) {
                'r' => opts.reverse = true,
                'n' => opts.numeric = true,
                'u' => opts.unique = true,
                'f' => opts.fold = true,
                'b' => opts.blanks = true,
                else => {
                    lib.usageError(init.io, "sort", "invalid option");
                    return 1;
                },
            };
        } else if (a.len > 1 and a[0] == '-') {
            lib.usageError(init.io, "sort", "invalid option");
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
            lib.eprint(init.io, "sort: standard input: read error\n", .{});
            return 1;
        };
        defer alloc.free(chunk);
        try data.appendSlice(alloc, chunk);
    } else {
        var status: u8 = 0;
        for (files) |p| {
            const chunk = lib.readPath(init.io, alloc, p, lib.default_limit) catch |err| {
                lib.eprint(init.io, "sort: {s}: {s}\n", .{ p, lib.errText(err) });
                status = 1;
                continue;
            };
            defer alloc.free(chunk);
            try data.appendSlice(alloc, chunk);
        }
        if (status != 0) return status;
    }

    const lines = try lib.splitLines(alloc, data.items);
    defer alloc.free(lines);

    std.mem.sort([]const u8, lines, opts, lessThan);

    var file_buf: [8192]u8 = undefined;
    var file_writer: ?std.Io.File.Writer = null;
    var out_file: ?std.Io.File = null;
    defer if (out_file) |f| f.close(init.io);

    var stdout_buf: [8192]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(init.io, &stdout_buf);
    const out: *std.Io.Writer = blk: {
        if (opts.output) |path| {
            const f = std.Io.Dir.cwd().createFile(init.io, path, .{}) catch |err| {
                lib.eprint(init.io, "sort: {s}: {s}\n", .{ path, lib.errText(err) });
                return 1;
            };
            out_file = f;
            file_writer = .init(f, init.io, &file_buf);
            break :blk &file_writer.?.interface;
        }
        break :blk &stdout_writer.interface;
    };
    defer out.flush() catch {};

    var previous: ?[]const u8 = null;
    for (lines) |line| {
        if (opts.unique) {
            if (previous) |p| {
                if (std.mem.eql(u8, p, line)) continue;
            }
            previous = line;
        }
        try out.print("{s}\n", .{line});
    }
    return 0;
}

fn lessThan(opts: Options, a: []const u8, b: []const u8) bool {
    const ord = compare(opts, a, b);
    return if (opts.reverse) ord == .gt else ord == .lt;
}

fn compare(opts: Options, a: []const u8, b: []const u8) std.math.Order {
    var x = a;
    var y = b;
    if (opts.blanks) {
        x = std.mem.trimStart(u8, x, " \t");
        y = std.mem.trimStart(u8, y, " \t");
    }
    if (opts.numeric) {
        const o = std.math.order(number(x), number(y));
        if (o != .eq) return o;
    }
    if (opts.fold) return orderIgnoreCase(x, y);
    return std.mem.order(u8, x, y);
}

fn number(s: []const u8) f64 {
    const trimmed = std.mem.trim(u8, s, " \t");
    return std.fmt.parseFloat(f64, trimmed) catch 0;
}

fn orderIgnoreCase(a: []const u8, b: []const u8) std.math.Order {
    const n = @min(a.len, b.len);
    var i: usize = 0;
    while (i < n) : (i += 1) {
        const ca = std.ascii.toLower(a[i]);
        const cb = std.ascii.toLower(b[i]);
        if (ca != cb) return std.math.order(ca, cb);
    }
    return std.math.order(a.len, b.len);
}
