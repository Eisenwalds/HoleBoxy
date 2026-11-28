// Copyright (c) 2026 EisenWild <eisenofdaemon@national.shitposting.agency>
// SPDX-License-Identifier: Apache-2.0

const std = @import("std");
const lib = @import("lib.zig");

const HELP =
    \\Usage: rm [OPTION]... [FILE]...
    \\Remove (unlink) the FILE(s).
    \\
    \\  -d, --dir            remove empty directories
    \\  -f, --force          ignore nonexistent files and arguments, never prompt
    \\  -r, -R, --recursive  remove directories and their contents recursively
    \\  -v, --verbose        explain what is being done
    \\      --help           display this help and exit
    \\      --version        output version information and exit
    \\
;

const Options = struct {
    force: bool = false,
    recursive: bool = false,
    dir: bool = false,
    verbose: bool = false,
};

pub fn main(init: std.process.Init) !u8 {
    const alloc = init.arena.allocator();
    const args = try init.minimal.args.toSlice(alloc);

    if (args.len > 1) {
        if (std.mem.eql(u8, args[1], "--version")) {
            lib.printVersion(init.io, "rm");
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
        } else if (std.mem.eql(u8, a, "-f") or std.mem.eql(u8, a, "--force")) {
            opts.force = true;
        } else if (std.mem.eql(u8, a, "-r") or std.mem.eql(u8, a, "-R") or
            std.mem.eql(u8, a, "--recursive"))
        {
            opts.recursive = true;
        } else if (std.mem.eql(u8, a, "-d") or std.mem.eql(u8, a, "--dir")) {
            opts.dir = true;
        } else if (std.mem.eql(u8, a, "-v") or std.mem.eql(u8, a, "--verbose")) {
            opts.verbose = true;
        } else if (a.len > 1 and a[0] == '-') {
            lib.usageError(init.io, "rm", "invalid option");
            return 1;
        } else {
            break;
        }
    }
    files_start = i;

    const files = args[files_start..];
    if (files.len == 0) {
        if (!opts.force) {
            lib.usageError(init.io, "rm", "missing operand");
            return 1;
        }
        return 0;
    }

    var status: u8 = 0;
    for (files) |p| {
        removePath(init.io, p, opts) catch |err| {
            if (opts.force and err == error.FileNotFound) continue;
            lib.eprint(init.io, "rm: cannot remove '{s}': {s}\n", .{ p, lib.errText(err) });
            status = 1;
            continue;
        };
        if (opts.verbose) lib.printOut(init.io, "removed '{s}'\n", .{p});
    }
    return status;
}

fn removePath(io: std.Io, path: []const u8, opts: Options) !void {
    if (std.mem.eql(u8, path, "/")) return error.InvalidArgument;
    const cwd = std.Io.Dir.cwd();

    cwd.deleteFile(io, path) catch |err| switch (err) {
        error.IsDir => {
            if (opts.recursive) {
                try cwd.deleteTree(io, path);
            } else if (opts.dir) {
                try cwd.deleteDir(io, path);
            } else {
                return error.IsDir;
            }
        },
        error.FileNotFound => {
            if (!opts.force) return err;
        },
        else => return err,
    };
}
