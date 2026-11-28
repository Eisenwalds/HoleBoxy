// Copyright (c) 2026 EisenWild <eisenofdaemon@national.shitposting.agency>
// SPDX-License-Identifier: Apache-2.0

const std = @import("std");
const lib = @import("lib.zig");

const HELP =
    \\Usage: tr [OPTION]... SET1 [SET2]
    \\Translate, squeeze, and/or delete characters from standard input,
    \\writing to standard output.
    \\
    \\  -c, -C, --complement    use the complement of SET1
    \\  -d, --delete            delete characters in SET1, do not translate
    \\  -s, --squeeze-repeats   replace each sequence of a repeated character
    \\                          that is listed in the last specified SET,
    \\                          with a single occurrence of that character
    \\      --help              display this help and exit
    \\      --version           output version information and exit
    \\
    \\SETs may contain ranges (a-z), escapes (\\n, \\t, \\0NNN, \\xHH) and
    \\character classes such as [:alpha:], [:digit:], [:space:].
    \\
;

const Options = struct {
    complement: bool = false,
    delete: bool = false,
    squeeze: bool = false,
};

pub fn main(init: std.process.Init) !u8 {
    const alloc = init.arena.allocator();
    const args = try init.minimal.args.toSlice(alloc);

    if (args.len > 1) {
        if (std.mem.eql(u8, args[1], "--version")) {
            lib.printVersion(init.io, "tr");
            return 0;
        }
        if (std.mem.eql(u8, args[1], "--help")) {
            lib.out(init.io, HELP);
            return 0;
        }
    }

    var opts = Options{};
    var sets_start: usize = 1;
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a: []const u8 = args[i];
        if (std.mem.eql(u8, a, "--")) {
            i += 1;
            break;
        } else if (std.mem.eql(u8, a, "-c") or std.mem.eql(u8, a, "-C") or
            std.mem.eql(u8, a, "--complement"))
        {
            opts.complement = true;
        } else if (std.mem.eql(u8, a, "-d") or std.mem.eql(u8, a, "--delete")) {
            opts.delete = true;
        } else if (std.mem.eql(u8, a, "-s") or std.mem.eql(u8, a, "--squeeze-repeats")) {
            opts.squeeze = true;
        } else if (a.len > 1 and a[0] == '-' and a[1] != '-') {
            for (a[1..]) |c| switch (c) {
                'c', 'C' => opts.complement = true,
                'd' => opts.delete = true,
                's' => opts.squeeze = true,
                else => {
                    lib.usageError(init.io, "tr", "invalid option");
                    return 1;
                },
            };
        } else if (a.len > 1 and a[0] == '-') {
            lib.usageError(init.io, "tr", "invalid option");
            return 1;
        } else {
            break;
        }
    }
    sets_start = i;

    const sets = args[sets_start..];
    if (sets.len == 0) {
        lib.usageError(init.io, "tr", "missing operand");
        return 1;
    }
    if (!opts.delete and !opts.squeeze and sets.len < 2) {
        lib.usageError(init.io, "tr", "missing operand after SET1");
        return 1;
    }
    if (sets.len > 2) {
        lib.usageError(init.io, "tr", "extra operand");
        return 1;
    }

    var set1 = try parseSet(alloc, sets[0]);
    defer alloc.free(set1);

    const set2: ?[]u8 = if (sets.len > 1) try parseSet(alloc, sets[1]) else null;
    defer if (set2) |s| alloc.free(s);

    if (opts.complement) {
        const comp = try complementSet(alloc, set1);
        alloc.free(set1);
        set1 = comp;
    }

    var in1 = [_]bool{false} ** 256;
    for (set1) |c| in1[c] = true;

    var in2 = [_]bool{false} ** 256;
    if (set2) |s| {
        for (s) |c| in2[c] = true;
    }

    // Translation table.
    var map: [256]u8 = undefined;
    for (&map, 0..) |*m, c| m.* = @intCast(c);
    if (!opts.delete) {
        if (set2) |s2| {
            if (s2.len == 0) {
                lib.usageError(init.io, "tr", "SET2 must not be empty when translating");
                return 1;
            }
            for (set1, 0..) |c, idx| {
                map[c] = s2[@min(idx, s2.len - 1)];
            }
        }
    }

    var squeeze_set: []const u8 = &[_]u8{};
    if (opts.squeeze) {
        squeeze_set = if (set2) |s2| s2 else set1;
    }

    var in_squeeze = [_]bool{false} ** 256;
    for (squeeze_set) |c| in_squeeze[c] = true;

    const data = lib.readAll(init.io, alloc, std.Io.File.stdin(), lib.default_limit) catch {
        lib.eprint(init.io, "tr: standard input: read error\n", .{});
        return 1;
    };
    defer alloc.free(data);

    var buf: [8192]u8 = undefined;
    var w = std.Io.File.stdout().writer(init.io, &buf);
    const out = &w.interface;
    defer out.flush() catch {};

    var have_prev = false;
    var prev: u8 = 0;

    for (data) |c| {
        if (opts.delete) {
            if (in1[c]) continue;
            const oc = c;
            if (opts.squeeze and have_prev and in_squeeze[oc] and oc == prev) continue;
            try out.writeByte(oc);
            have_prev = true;
            prev = oc;
        } else {
            const oc = map[c];
            if (opts.squeeze and have_prev and in_squeeze[oc] and oc == prev) continue;
            try out.writeByte(oc);
            have_prev = true;
            prev = oc;
        }
    }
    return 0;
}

fn complementSet(alloc: std.mem.Allocator, set: []const u8) ![]u8 {
    var present = [_]bool{false} ** 256;
    for (set) |c| present[c] = true;

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    var c: usize = 0;
    while (c < 256) : (c += 1) {
        if (!present[c]) try out.append(alloc, @intCast(c));
    }
    return out.toOwnedSlice(alloc);
}

fn parseSet(alloc: std.mem.Allocator, spec: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);

    var i: usize = 0;
    while (i < spec.len) {
        if (spec[i] == '\\') {
            i += 1;
            if (i >= spec.len) {
                try out.append(alloc, '\\');
                break;
            }
            switch (spec[i]) {
                'a' => try out.append(alloc, 0x07),
                'b' => try out.append(alloc, 0x08),
                'f' => try out.append(alloc, 0x0c),
                'n' => try out.append(alloc, '\n'),
                'r' => try out.append(alloc, '\r'),
                't' => try out.append(alloc, '\t'),
                'v' => try out.append(alloc, 0x0b),
                '\\' => try out.append(alloc, '\\'),
                '0' => {
                    var val: u16 = 0;
                    var n: usize = 0;
                    while (n < 3 and i + 1 < spec.len and spec[i + 1] >= '0' and spec[i + 1] <= '7') : (n += 1) {
                        i += 1;
                        val = val * 8 + (spec[i] - '0');
                    }
                    try out.append(alloc, @intCast(val & 0xff));
                },
                'x' => {
                    var val: u16 = 0;
                    var n: usize = 0;
                    while (n < 2 and i + 1 < spec.len and isHex(spec[i + 1])) : (n += 1) {
                        i += 1;
                        val = val * 16 + hexVal(spec[i]);
                    }
                    try out.append(alloc, @intCast(val & 0xff));
                },
                else => try out.append(alloc, spec[i]),
            }
            i += 1;
            continue;
        }

        if (spec[i] == '[' and i + 1 < spec.len and spec[i + 1] == ':') {
            if (std.mem.indexOfPos(u8, spec, i + 2, ":]")) |end| {
                const name = spec[i + 2 .. end];
                try appendClass(alloc, &out, name);
                i = end + 2;
                continue;
            }
        }

        if (i + 2 < spec.len and spec[i + 1] == '-') {
            const start = spec[i];
            const stop = spec[i + 2];
            if (start <= stop) {
                var c: usize = start;
                while (c <= stop) : (c += 1) try out.append(alloc, @intCast(c));
            }
            i += 3;
            continue;
        }

        try out.append(alloc, spec[i]);
        i += 1;
    }
    return out.toOwnedSlice(alloc);
}

fn appendClass(alloc: std.mem.Allocator, out: *std.ArrayList(u8), name: []const u8) !void {
    var c: usize = 0;
    while (c < 256) : (c += 1) {
        const ch: u8 = @intCast(c);
        const member = if (std.mem.eql(u8, name, "alpha"))
            std.ascii.isAlphabetic(ch)
        else if (std.mem.eql(u8, name, "digit"))
            std.ascii.isDigit(ch)
        else if (std.mem.eql(u8, name, "alnum"))
            std.ascii.isAlphanumeric(ch)
        else if (std.mem.eql(u8, name, "lower"))
            std.ascii.isLower(ch)
        else if (std.mem.eql(u8, name, "upper"))
            std.ascii.isUpper(ch)
        else if (std.mem.eql(u8, name, "space"))
            std.ascii.isWhitespace(ch)
        else if (std.mem.eql(u8, name, "blank"))
            (ch == ' ' or ch == '\t')
        else if (std.mem.eql(u8, name, "punct"))
            std.ascii.isPunctuation(ch)
        else if (std.mem.eql(u8, name, "cntrl"))
            std.ascii.isControl(ch)
        else if (std.mem.eql(u8, name, "print"))
            std.ascii.isPrint(ch)
        else if (std.mem.eql(u8, name, "graph"))
            (ch > 32 and ch < 127)
        else if (std.mem.eql(u8, name, "xdigit"))
            isHex(ch)
        else
            false;

        if (member) try out.append(alloc, ch);
    }
}

fn isHex(c: u8) bool {
    return (c >= '0' and c <= '9') or (c >= 'a' and c <= 'f') or (c >= 'A' and c <= 'F');
}

fn hexVal(c: u8) u8 {
    return switch (c) {
        '0'...'9' => c - '0',
        'a'...'f' => c - 'a' + 10,
        'A'...'F' => c - 'A' + 10,
        else => 0,
    };
}
