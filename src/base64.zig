// Copyright (c) 2026 EisenWild <eisenofdaemon@national.shitposting.agency>
// SPDX-License-Identifier: Apache-2.0

const std = @import("std");
const lib = @import("lib.zig");

const HELP =
    \\Usage: base64 [OPTION]... [FILE]
    \\Base64 encode or decode FILE, or standard input, to standard output.
    \\With no FILE, or when FILE is -, read standard input.
    \\
    \\  -d, --decode          decode data
    \\  -i, --ignore-garbage  when decoding, ignore non-alphabet characters
    \\  -w, --wrap=COLS       wrap encoded lines after COLS characters (default 76)
    \\                        use 0 to disable line wrapping
    \\      --help            display this help and exit
    \\      --version         output version information and exit
    \\
;

const ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

pub fn main(init: std.process.Init) !u8 {
    const alloc = init.arena.allocator();
    const args = try init.minimal.args.toSlice(alloc);

    if (args.len > 1) {
        if (std.mem.eql(u8, args[1], "--version")) {
            lib.printVersion(init.io, "base64");
            return 0;
        }
        if (std.mem.eql(u8, args[1], "--help")) {
            lib.out(init.io, HELP);
            return 0;
        }
    }

    var decode = false;
    var ignore_garbage = false;
    var wrap: usize = 76;
    var files_start: usize = 1;

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a: []const u8 = args[i];
        if (std.mem.eql(u8, a, "--")) {
            i += 1;
            break;
        } else if (std.mem.eql(u8, a, "-d") or std.mem.eql(u8, a, "--decode")) {
            decode = true;
        } else if (std.mem.eql(u8, a, "-i") or std.mem.eql(u8, a, "--ignore-garbage")) {
            ignore_garbage = true;
        } else if (std.mem.eql(u8, a, "-w") or std.mem.eql(u8, a, "--wrap")) {
            i += 1;
            if (i >= args.len) {
                lib.usageError(init.io, "base64", "option requires an argument -- 'w'");
                return 1;
            }
            wrap = parseWrap(args[i]) orelse {
                lib.eprint(init.io, "base64: invalid wrap size: '{s}'\n", .{args[i]});
                return 1;
            };
        } else if (std.mem.startsWith(u8, a, "-w") and a.len > 2) {
            wrap = parseWrap(a[2..]) orelse {
                lib.eprint(init.io, "base64: invalid wrap size: '{s}'\n", .{a[2..]});
                return 1;
            };
        } else if (a.len > 1 and a[0] == '-') {
            lib.usageError(init.io, "base64", "invalid option");
            return 1;
        } else {
            break;
        }
    }
    files_start = i;

    const files = args[files_start..];
    var input: std.ArrayList(u8) = .empty;
    defer input.deinit(alloc);

    if (files.len == 0) {
        const chunk = lib.readAll(init.io, alloc, std.Io.File.stdin(), lib.default_limit) catch {
            lib.eprint(init.io, "base64: standard input: read error\n", .{});
            return 1;
        };
        defer alloc.free(chunk);
        try input.appendSlice(alloc, chunk);
    } else {
        for (files) |p| {
            const chunk = lib.readPath(init.io, alloc, p, lib.default_limit) catch |err| {
                lib.eprint(init.io, "base64: {s}: {s}\n", .{ p, lib.errText(err) });
                return 1;
            };
            defer alloc.free(chunk);
            try input.appendSlice(alloc, chunk);
        }
    }

    var buf: [8192]u8 = undefined;
    var w = std.Io.File.stdout().writer(init.io, &buf);
    const out = &w.interface;
    defer out.flush() catch {};

    if (decode) {
        decodeTo(out, input.items, ignore_garbage) catch {
            lib.eprint(init.io, "base64: invalid input\n", .{});
            return 1;
        };
    } else {
        try encodeTo(out, input.items, wrap);
    }
    return 0;
}

fn parseWrap(s: []const u8) ?usize {
    if (s.len == 0) return null;
    for (s) |c| if (c < '0' or c > '9') return null;
    return std.fmt.parseInt(usize, s, 10) catch null;
}

fn encodeTo(out: *std.Io.Writer, data: []const u8, wrap: usize) !void {
    var col: usize = 0;
    var i: usize = 0;
    while (i + 2 < data.len) : (i += 3) {
        const triple = (@as(u32, data[i]) << 16) |
            (@as(u32, data[i + 1]) << 8) |
            data[i + 2];
        try emitChar(out, ALPHABET[(triple >> 18) & 0x3f], wrap, &col);
        try emitChar(out, ALPHABET[(triple >> 12) & 0x3f], wrap, &col);
        try emitChar(out, ALPHABET[(triple >> 6) & 0x3f], wrap, &col);
        try emitChar(out, ALPHABET[triple & 0x3f], wrap, &col);
    }
    const rem = data.len - i;
    if (rem == 1) {
        const triple = @as(u32, data[i]) << 16;
        try emitChar(out, ALPHABET[(triple >> 18) & 0x3f], wrap, &col);
        try emitChar(out, ALPHABET[(triple >> 12) & 0x3f], wrap, &col);
        try emitChar(out, '=', wrap, &col);
        try emitChar(out, '=', wrap, &col);
    } else if (rem == 2) {
        const triple = (@as(u32, data[i]) << 16) | (@as(u32, data[i + 1]) << 8);
        try emitChar(out, ALPHABET[(triple >> 18) & 0x3f], wrap, &col);
        try emitChar(out, ALPHABET[(triple >> 12) & 0x3f], wrap, &col);
        try emitChar(out, ALPHABET[(triple >> 6) & 0x3f], wrap, &col);
        try emitChar(out, '=', wrap, &col);
    }
    if (col != 0) try out.writeByte('\n');
}

fn emitChar(out: *std.Io.Writer, c: u8, wrap: usize, col: *usize) !void {
    if (wrap > 0 and col.* == wrap) {
        try out.writeByte('\n');
        col.* = 0;
    }
    try out.writeByte(c);
    col.* += 1;
}

fn decodeTo(out: *std.Io.Writer, data: []const u8, ignore_garbage: bool) !void {
    var quad: [4]u8 = undefined;
    var qn: usize = 0;
    var padding: usize = 0;

    for (data) |c| {
        if (c == '\n' or c == '\r' or c == ' ' or c == '\t' or c == 0x0b or c == 0x0c) continue;

        if (c == '=') {
            if (qn < 2 or padding > 0) return error.InvalidBase64;
            quad[qn] = c;
            qn += 1;
            padding += 1;
            if (qn == 4) {
                try flushQuad(out, quad);
                qn = 0;
                padding = 0;
            }
            continue;
        }

        if (decodeChar(c) == null) {
            if (ignore_garbage) continue;
            return error.InvalidBase64;
        }
        if (padding > 0) return error.InvalidBase64;

        quad[qn] = c;
        qn += 1;
        if (qn == 4) {
            try flushQuad(out, quad);
            qn = 0;
        }
    }
    if (qn != 0) return error.InvalidBase64;
}

fn flushQuad(out: *std.Io.Writer, quad: [4]u8) !void {
    const v0 = decodeChar(quad[0]) orelse return error.InvalidBase64;
    const v1 = decodeChar(quad[1]) orelse return error.InvalidBase64;
    const v2: u8 = if (quad[2] == '=') 0 else decodeChar(quad[2]) orelse return error.InvalidBase64;
    const v3: u8 = if (quad[3] == '=') 0 else decodeChar(quad[3]) orelse return error.InvalidBase64;

    if (quad[2] == '=' and quad[3] != '=') return error.InvalidBase64;

    const triple = (@as(u32, v0) << 18) |
        (@as(u32, v1) << 12) |
        (@as(u32, v2) << 6) |
        @as(u32, v3);

    try out.writeByte(@intCast((triple >> 16) & 0xff));
    if (quad[2] != '=') try out.writeByte(@intCast((triple >> 8) & 0xff));
    if (quad[3] != '=') try out.writeByte(@intCast(triple & 0xff));
}

fn decodeChar(c: u8) ?u8 {
    if (c >= 'A' and c <= 'Z') return c - 'A';
    if (c >= 'a' and c <= 'z') return c - 'a' + 26;
    if (c >= '0' and c <= '9') return c - '0' + 52;
    if (c == '+') return 62;
    if (c == '/') return 63;
    return null;
}
