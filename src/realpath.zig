// Copyright (c) 2026 EisenWild <eisenofdaemon@national.shitposting.agency>
// SPDX-License-Identifier: Apache-2.0

const std = @import("std");
const lib = @import("lib.zig");

const HELP =
    \\Usage: realpath [OPTION]... FILE...
    \\Print the resolved absolute file name.
    \\
    \\  -e, --canonicalize-existing  all components must exist
    \\  -m, --canonicalize-missing   no components need exist
    \\  -z, --zero                   end each output line with NUL, not newline
    \\      --help                   display this help and exit
    \\      --version                output version information and exit
    \\
    \\By default, all but the last component must exist.
    \\
;

const Mode = enum { default, existing, missing };

pub fn main(init: std.process.Init) !u8 {
    const alloc = init.arena.allocator();
    const args = try init.minimal.args.toSlice(alloc);

    if (args.len > 1) {
        if (std.mem.eql(u8, args[1], "--version")) {
            lib.printVersion(init.io, "realpath");
            return 0;
        }
        if (std.mem.eql(u8, args[1], "--help")) {
            lib.out(init.io, HELP);
            return 0;
        }
    }

    var mode: Mode = .default;
    var terminator: u8 = '\n';
    var paths_start: usize = 1;
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a: []const u8 = args[i];
        if (std.mem.eql(u8, a, "--")) {
            i += 1;
            break;
        } else if (std.mem.eql(u8, a, "-e") or std.mem.eql(u8, a, "--canonicalize-existing")) {
            mode = .existing;
        } else if (std.mem.eql(u8, a, "-m") or std.mem.eql(u8, a, "--canonicalize-missing")) {
            mode = .missing;
        } else if (std.mem.eql(u8, a, "-z") or std.mem.eql(u8, a, "--zero")) {
            terminator = 0;
        } else if (a.len > 1 and a[0] == '-') {
            lib.usageError(init.io, "realpath", "invalid option");
            return 1;
        } else {
            break;
        }
    }
    paths_start = i;

    const paths = args[paths_start..];
    if (paths.len == 0) {
        lib.usageError(init.io, "realpath", "missing operand");
        return 1;
    }

    var buf: [8192]u8 = undefined;
    var w = std.Io.File.stdout().writer(init.io, &buf);
    const out = &w.interface;
    defer out.flush() catch {};

    var status: u8 = 0;
    for (paths) |p| {
        const resolved = resolve(init.io, alloc, p, mode) catch |err| {
            lib.eprint(init.io, "realpath: {s}: {s}\n", .{ p, lib.errText(err) });
            status = 1;
            continue;
        };
        defer alloc.free(resolved);
        try out.print("{s}", .{resolved});
        try out.writeByte(terminator);
    }
    return status;
}

fn resolve(io: std.Io, alloc: std.mem.Allocator, path: []const u8, mode: Mode) ![]u8 {
    switch (mode) {
        .existing => {
            const resolved = try std.Io.Dir.cwd().realPathFileAlloc(io, path, alloc);
            return resolved;
        },
        .missing => return lexical(io, alloc, path),
        .default => {
            return std.Io.Dir.cwd().realPathFileAlloc(io, path, alloc) catch |err| switch (err) {
                error.FileNotFound => {
                    const dir = std.fs.path.dirname(path) orelse ".";
                    const base = std.fs.path.basename(path);
                    const parent = try std.Io.Dir.cwd().realPathFileAlloc(io, dir, alloc);
                    defer alloc.free(parent);
                    return std.fs.path.join(alloc, &.{ parent, base });
                },
                else => return err,
            };
        },
    }
}

fn lexical(io: std.Io, alloc: std.mem.Allocator, path: []const u8) ![]u8 {
    if (std.fs.path.isAbsolute(path)) {
        return std.fs.path.resolve(alloc, &.{path});
    }
    const cwd = try std.process.currentPathAlloc(io, alloc);
    defer alloc.free(cwd);
    return std.fs.path.resolve(alloc, &.{ cwd, path });
}
