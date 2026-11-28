// Copyright (c) 2026 EisenWild <eisenofdaemon@national.shitposting.agency>
// SPDX-License-Identifier: Apache-2.0

const std = @import("std");
const lib = @import("lib.zig");

const HELP =
    \\Usage: mv [OPTION]... SOURCE... DIRECTORY
    \\   or: mv [OPTION]... SOURCE DEST
    \\Rename SOURCE to DEST, or move SOURCE(s) to DIRECTORY.
    \\
    \\  -f, --force       do not prompt before overwriting
    \\  -n, --no-clobber  do not overwrite an existing file
    \\  -v, --verbose     explain what is being done
    \\      --help        display this help and exit
    \\      --version     output version information and exit
    \\
;

const Options = struct {
    no_clobber: bool = false,
    verbose: bool = false,
};

pub fn main(init: std.process.Init) !u8 {
    const alloc = init.arena.allocator();
    const args = try init.minimal.args.toSlice(alloc);

    if (args.len > 1) {
        if (std.mem.eql(u8, args[1], "--version")) {
            lib.printVersion(init.io, "mv");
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
        } else if (std.mem.eql(u8, a, "-f") or std.mem.eql(u8, a, "--force")) {
            // Overwriting is already the default.
        } else if (std.mem.eql(u8, a, "-n") or std.mem.eql(u8, a, "--no-clobber")) {
            opts.no_clobber = true;
        } else if (std.mem.eql(u8, a, "-v") or std.mem.eql(u8, a, "--verbose")) {
            opts.verbose = true;
        } else if (a.len > 1 and a[0] == '-') {
            lib.usageError(init.io, "mv", "invalid option");
            return 1;
        } else {
            break;
        }
    }
    operands_start = i;

    const operands = args[operands_start..];
    if (operands.len == 0) {
        lib.usageError(init.io, "mv", "missing file operand");
        return 1;
    }
    if (operands.len == 1) {
        lib.eprint(init.io, "mv: missing destination file operand after '{s}'\n", .{operands[0]});
        return 1;
    }

    const dest = operands[operands.len - 1];
    const sources = operands[0 .. operands.len - 1];
    const dest_is_dir = isDirectory(init.io, dest);

    if (sources.len > 1 and !dest_is_dir) {
        lib.eprint(init.io, "mv: target '{s}' is not a directory\n", .{dest});
        return 1;
    }

    var status: u8 = 0;
    for (sources) |src| {
        moveOne(init.io, alloc, src, dest, dest_is_dir, opts) catch |err| {
            lib.eprint(init.io, "mv: cannot move '{s}' to '{s}': {s}\n", .{ src, dest, lib.errText(err) });
            status = 1;
        };
    }
    return status;
}

fn isDirectory(io: std.Io, path: []const u8) bool {
    const d = std.Io.Dir.cwd().openDir(io, path, .{}) catch return false;
    var dir = d;
    dir.close(io);
    return true;
}

fn pathExists(io: std.Io, path: []const u8) bool {
    const f = std.Io.Dir.cwd().openFile(io, path, .{}) catch return false;
    f.close(io);
    return true;
}

fn moveOne(
    io: std.Io,
    alloc: std.mem.Allocator,
    src: []const u8,
    dest: []const u8,
    dest_is_dir: bool,
    opts: Options,
) !void {
    const target = if (dest_is_dir)
        try std.fs.path.join(alloc, &.{ dest, std.fs.path.basename(src) })
    else
        try alloc.dupe(u8, dest);
    defer alloc.free(target);

    if (opts.no_clobber and pathExists(io, target)) return;

    const cwd = std.Io.Dir.cwd();
    if (cwd.rename(src, cwd, target, io)) |_| {
        if (opts.verbose) lib.printOut(io, "renamed '{s}' -> '{s}'\n", .{ src, target });
        return;
    } else |err| switch (err) {
        error.CrossDevice => {
            try copyAndDelete(io, alloc, src, target);
            if (opts.verbose) lib.printOut(io, "moved '{s}' -> '{s}'\n", .{ src, target });
        },
        else => return err,
    }
}

fn copyAndDelete(io: std.Io, alloc: std.mem.Allocator, src: []const u8, dest: []const u8) !void {
    const cwd = std.Io.Dir.cwd();
    if (isDirectory(io, src)) {
        try copyTree(io, alloc, src, dest);
        try cwd.deleteTree(io, src);
    } else {
        if (std.fs.path.dirname(dest)) |parent| {
            if (parent.len > 0) try cwd.createDirPath(io, parent);
        }
        try cwd.copyFile(src, cwd, dest, io, .{});
        try cwd.deleteFile(io, src);
    }
}

fn copyTree(io: std.Io, alloc: std.mem.Allocator, src: []const u8, dest: []const u8) !void {
    const cwd = std.Io.Dir.cwd();
    try cwd.createDirPath(io, dest);

    var src_dir = try cwd.openDir(io, src, .{ .iterate = true });
    defer src_dir.close(io);

    var walker = try src_dir.walk(alloc);
    defer walker.deinit();

    while (try walker.next(io)) |entry| {
        const out_path = try std.fs.path.join(alloc, &.{ dest, entry.path });
        defer alloc.free(out_path);

        switch (entry.kind) {
            .file => {
                if (std.fs.path.dirname(out_path)) |parent| {
                    try cwd.createDirPath(io, parent);
                }
                try src_dir.copyFile(entry.path, cwd, out_path, io, .{});
            },
            .directory => try cwd.createDirPath(io, out_path),
            .sym_link => {
                var buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
                const target = buf[0..try src_dir.readLink(io, entry.path, &buf)];
                try cwd.symLink(io, target, out_path, .{});
            },
            else => {},
        }
    }
}
