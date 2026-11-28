// Copyright (c) 2026 EisenWild <eisenofdaemon@national.shitposting.agency>
// SPDX-License-Identifier: Apache-2.0

const std = @import("std");
const lib = @import("lib.zig");

const HELP =
    \\Usage: sha256sum [OPTION]... [FILE]...
    \\Print or check SHA256 (256-bit) checksums.
    \\With no FILE, or when FILE is -, read standard input.
    \\
    \\  -b, --binary   read in binary mode (default on all platforms)
    \\  -t, --text     read in text mode
    \\      --help     display this help and exit
    \\      --version  output version information and exit
    \\
;

const Sha256 = std.crypto.hash.sha2.Sha256;

pub fn main(init: std.process.Init) !u8 {
    const alloc = init.arena.allocator();
    const args = try init.minimal.args.toSlice(alloc);

    if (args.len > 1) {
        if (std.mem.eql(u8, args[1], "--version")) {
            lib.printVersion(init.io, "sha256sum");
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
        } else if (std.mem.eql(u8, a, "-b") or std.mem.eql(u8, a, "--binary") or
            std.mem.eql(u8, a, "-t") or std.mem.eql(u8, a, "--text"))
        {
            // Binary and text mode are identical here; accepted for compatibility.
        } else if (a.len > 1 and a[0] == '-') {
            lib.usageError(init.io, "sha256sum", "invalid option");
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
            lib.eprint(init.io, "sha256sum: standard input: read error\n", .{});
            return 1;
        };
        defer alloc.free(data);
        try printSum(out, data, "-");
        return 0;
    }

    var status: u8 = 0;
    for (files) |p| {
        const data = lib.readPath(init.io, alloc, p, lib.default_limit) catch |err| {
            lib.eprint(init.io, "sha256sum: {s}: {s}\n", .{ p, lib.errText(err) });
            status = 1;
            continue;
        };
        defer alloc.free(data);
        try printSum(out, data, p);
    }
    return status;
}

fn printSum(out: *std.Io.Writer, data: []const u8, name: []const u8) !void {
    var digest: [Sha256.digest_length]u8 = undefined;
    Sha256.hash(data, &digest, .{});
    for (digest) |b| try out.print("{x:0>2}", .{b});
    try out.print("  {s}\n", .{name});
}
