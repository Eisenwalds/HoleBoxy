// Copyright (c) 2026 EisenWild <eisenofdaemon@national.shitposting.agency>
// SPDX-License-Identifier: Apache-2.0

//! Shared helpers for the HoleBoxy utilities.
//!
//! Every utility is a standalone executable, but they all agree on a few
//! conventions: version banners go to standard output, diagnostics go to
//! standard error, and `-` means standard input.

const std = @import("std");

pub const project = "HoleBoxy";
pub const version = "0.1.0";
pub const license = "Apache-2.0";
pub const copyright = "Copyright (c) 2026 EisenWild. All Rights Reserved.";

/// Largest input a utility will buffer in memory.
pub const default_limit: usize = 256 * 1024 * 1024;

/// Write raw text to standard output.
pub fn out(io: std.Io, text: []const u8) void {
    var buf: [8192]u8 = undefined;
    var w = std.Io.File.stdout().writer(io, &buf);
    w.interface.writeAll(text) catch {};
    w.interface.flush() catch {};
}

/// Print a formatted message to standard output.
pub fn printOut(io: std.Io, comptime fmt: []const u8, args: anytype) void {
    var buf: [8192]u8 = undefined;
    var w = std.Io.File.stdout().writer(io, &buf);
    defer w.interface.flush() catch {};
    w.interface.print(fmt, args) catch {};
}

/// Print a formatted diagnostic to standard error.
pub fn eprint(io: std.Io, comptime fmt: []const u8, args: anytype) void {
    var buf: [4096]u8 = undefined;
    var w = std.Io.File.stderr().writer(io, &buf);
    defer w.interface.flush() catch {};
    w.interface.print(fmt, args) catch {};
}

/// Print the standard `--version` banner for a utility.
pub fn printVersion(io: std.Io, name: []const u8) void {
    printOut(io, "{s} ({s}) {s}\n", .{ name, project, version });
    printOut(io, "{s}\n", .{copyright});
    printOut(io, "License {s}: <https://www.apache.org/licenses/LICENSE-2.0>\n", .{license});
}

/// Read `file` to end of stream into a newly allocated buffer.
pub fn readAll(
    io: std.Io,
    alloc: std.mem.Allocator,
    file: std.Io.File,
    limit: usize,
) ![]u8 {
    var list: std.ArrayList(u8) = .empty;
    errdefer list.deinit(alloc);

    var rbuf: [8192]u8 = undefined;
    var reader = file.reader(io, &rbuf);
    var chunk: [8192]u8 = undefined;

    while (true) {
        const n = try reader.interface.readSliceShort(&chunk);
        if (n == 0) break;
        if (list.items.len + n > limit) return error.StreamTooLong;
        try list.appendSlice(alloc, chunk[0..n]);
    }
    return list.toOwnedSlice(alloc);
}

/// Read a named file, or standard input when `path` is `-`.
pub fn readPath(
    io: std.Io,
    alloc: std.mem.Allocator,
    path: []const u8,
    limit: usize,
) ![]u8 {
    if (isStdin(path)) return readAll(io, alloc, std.Io.File.stdin(), limit);
    const file = try std.Io.Dir.cwd().openFile(io, path, .{});
    defer file.close(io);
    return readAll(io, alloc, file, limit);
}

/// True when a path operand means "standard input".
pub fn isStdin(path: []const u8) bool {
    return std.mem.eql(u8, path, "-");
}

/// Split `data` into lines without their terminating newline.
///
/// A trailing newline does not produce an extra empty line, matching the
/// behavior of the text utilities.
pub fn splitLines(alloc: std.mem.Allocator, data: []const u8) ![][]const u8 {
    var lines: std.ArrayList([]const u8) = .empty;
    errdefer lines.deinit(alloc);

    var start: usize = 0;
    var i: usize = 0;
    while (i < data.len) : (i += 1) {
        if (data[i] == '\n') {
            try lines.append(alloc, data[start..i]);
            start = i + 1;
        }
    }
    if (start < data.len) try lines.append(alloc, data[start..]);
    return lines.toOwnedSlice(alloc);
}

/// Print a "Try --help" style usage hint to standard error.
pub fn usageError(io: std.Io, name: []const u8, message: []const u8) void {
    eprint(io, "{s}: {s}\n", .{ name, message });
    eprint(io, "Try '{s} --help' for more information.\n", .{name});
}

/// Map a Zig error to the system message a user would expect.
pub fn errText(err: anyerror) []const u8 {
    return switch (err) {
        error.FileNotFound => "No such file or directory",
        error.AccessDenied, error.PermissionDenied => "Permission denied",
        error.IsDir => "Is a directory",
        error.NotDir => "Not a directory",
        error.DirNotEmpty => "Directory not empty",
        error.PathAlreadyExists => "File exists",
        error.SymLinkLoop => "Too many levels of symbolic links",
        error.NameTooLong => "File name too long",
        error.NoSpaceLeft => "No space left on device",
        error.ReadOnlyFileSystem => "Read-only file system",
        error.StreamTooLong => "File too large",
        error.BrokenPipe => "Broken pipe",
        error.InvalidArgument => "Invalid argument",
        else => @errorName(err),
    };
}
