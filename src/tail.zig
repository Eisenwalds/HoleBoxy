// Copyright (c) 2026 EisenWild <eisenofdaemon@national.shitposting.agency>
// SPDX-License-Identifier: Apache-2.0

const std = @import("std");
const lib = @import("lib.zig");

const HELP =
    \\Usage: tail [OPTION]... [FILE]...
    \\Print the last 10 lines of each FILE to standard output.
    \\With no FILE, or when FILE is -, read standard input.
    \\
    \\  -c, --bytes=NUM   output the last NUM bytes
    \\  -n, --lines=NUM   output the last NUM lines instead of the last 10
    \\  -q, --quiet       never print headers giving file names
    \\  -v, --verbose     always print headers giving file names
    \\      --help        display this help and exit
    \\      --version     output version information and exit
    \\
    \\NUM may have a multiplier suffix: b, k, m, g (1024-based).
    \\
;

const Mode = enum { lines, bytes };

const Options = struct {
    mode: Mode = .lines,
    count: u64 = 10,
    quiet: bool = false,
    verbose: bool = false,
};

pub fn main(init: std.process.Init) !u8 {
    const alloc = init.arena.allocator();
    const args = try init.minimal.args.toSlice(alloc);

    if (args.len > 1) {
        if (std.mem.eql(u8, args[1], "--version")) {
            lib.printVersion(init.io, "tail");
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
        } else if (std.mem.eql(u8, a, "-q") or std.mem.eql(u8, a, "--quiet") or
            std.mem.eql(u8, a, "--silent"))
        {
            opts.quiet = true;
        } else if (std.mem.eql(u8, a, "-v") or std.mem.eql(u8, a, "--verbose")) {
            opts.verbose = true;
        } else if (std.mem.eql(u8, a, "-n") or std.mem.eql(u8, a, "--lines") or
            std.mem.eql(u8, a, "-c") or std.mem.eql(u8, a, "--bytes"))
        {
            opts.mode = if (a[1] == 'c') .bytes else .lines;
            i += 1;
            if (i >= args.len) {
                lib.usageError(init.io, "tail", "option requires an argument");
                return 1;
            }
            opts.count = parseCount(args[i]) orelse {
                lib.eprint(init.io, "tail: invalid number: '{s}'\n", .{args[i]});
                return 1;
            };
        } else if (a.len > 2 and (std.mem.startsWith(u8, a, "-n") or std.mem.startsWith(u8, a, "-c"))) {
            opts.mode = if (a[1] == 'c') .bytes else .lines;
            opts.count = parseCount(a[2..]) orelse {
                lib.eprint(init.io, "tail: invalid number: '{s}'\n", .{a[2..]});
                return 1;
            };
        } else if (a.len > 1 and a[0] == '-') {
            lib.usageError(init.io, "tail", "invalid option");
            return 1;
        } else {
            break;
        }
    }
    files_start = i;

    const files = args[files_start..];
    const use_stdin = files.len == 0;
    const show_headers = !opts.quiet and (opts.verbose or files.len > 1);

    var buf: [8192]u8 = undefined;
    var w = std.Io.File.stdout().writer(init.io, &buf);
    const out = &w.interface;
    defer out.flush() catch {};

    var status: u8 = 0;
    if (use_stdin) {
        const data = lib.readAll(init.io, alloc, std.Io.File.stdin(), lib.default_limit) catch {
            lib.eprint(init.io, "tail: standard input: read error\n", .{});
            return 1;
        };
        defer alloc.free(data);
        emit(out, data, opts) catch return 1;
        return 0;
    }

    for (files, 0..) |p, idx| {
        const data = lib.readPath(init.io, alloc, p, lib.default_limit) catch |err| {
            lib.eprint(init.io, "tail: {s}: {s}\n", .{ p, lib.errText(err) });
            status = 1;
            continue;
        };
        defer alloc.free(data);

        if (show_headers) {
            if (idx > 0) try out.writeByte('\n');
            try out.print("==> {s} <==\n", .{p});
        }
        emit(out, data, opts) catch return 1;
    }
    return status;
}

fn emit(out: *std.Io.Writer, data: []const u8, opts: Options) !void {
    if (opts.count == 0 or data.len == 0) return;

    if (opts.mode == .bytes) {
        const n: usize = @intCast(@min(@as(u64, data.len), opts.count));
        try out.writeAll(data[data.len - n ..]);
        return;
    }

    var remaining = opts.count;
    var end = data.len;
    if (data[end - 1] == '\n') end -= 1;

    var idx = end;
    while (idx > 0) {
        idx -= 1;
        if (data[idx] == '\n') {
            remaining -= 1;
            if (remaining == 0) {
                try out.writeAll(data[idx + 1 ..]);
                return;
            }
        }
    }
    try out.writeAll(data);
}

fn parseCount(s: []const u8) ?u64 {
    if (s.len == 0) return null;
    var mult: u64 = 1;
    var end = s.len;
    switch (s[s.len - 1]) {
        'b' => {
            mult = 512;
            end -= 1;
        },
        'k', 'K' => {
            mult = 1024;
            end -= 1;
        },
        'm', 'M' => {
            mult = 1024 * 1024;
            end -= 1;
        },
        'g', 'G' => {
            mult = 1024 * 1024 * 1024;
            end -= 1;
        },
        else => {},
    }
    if (end == 0) return null;
    const n = std.fmt.parseInt(u64, s[0..end], 10) catch return null;
    return n * mult;
}
