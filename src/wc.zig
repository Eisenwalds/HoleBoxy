// Copyright (c) 2026 EisenWild <eisenofdaemon@national.shitposting.agency>
// SPDX-License-Identifier: Apache-2.0

const std = @import("std");
const lib = @import("lib.zig");

const HELP =
    \\Usage: wc [OPTION]... [FILE]...
    \\   or: wc [OPTION]... --files0-from=F
    \\Print newline, word, and byte counts for each FILE, and a total line if
    \\more than one FILE is given.  With no FILE, or when FILE is -, read
    \\standard input.
    \\
    \\  -c, --bytes            print the byte counts
    \\  -m, --chars            print the character counts
    \\  -l, --lines            print the newline counts
    \\  -L, --max-line-length  print the maximum display width
    \\  -w, --words            print the word counts
    \\      --help             display this help and exit
    \\      --version          output version information and exit
    \\
;

const Counts = struct {
    lines: u64 = 0,
    words: u64 = 0,
    chars: u64 = 0,
    bytes: u64 = 0,
    max_line: u64 = 0,

    fn add(a: *Counts, b: Counts) void {
        a.lines += b.lines;
        a.words += b.words;
        a.chars += b.chars;
        a.bytes += b.bytes;
        a.max_line = @max(a.max_line, b.max_line);
    }
};

const Options = struct {
    lines: bool = false,
    words: bool = false,
    chars: bool = false,
    bytes: bool = false,
    max_line: bool = false,

    fn any(self: Options) bool {
        return self.lines or self.words or self.chars or self.bytes or self.max_line;
    }
};

pub fn main(init: std.process.Init) !u8 {
    const alloc = init.arena.allocator();
    const args = try init.minimal.args.toSlice(alloc);

    if (args.len > 1) {
        if (std.mem.eql(u8, args[1], "--version")) {
            lib.printVersion(init.io, "wc");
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
        } else if (std.mem.eql(u8, a, "-l") or std.mem.eql(u8, a, "--lines")) {
            opts.lines = true;
        } else if (std.mem.eql(u8, a, "-w") or std.mem.eql(u8, a, "--words")) {
            opts.words = true;
        } else if (std.mem.eql(u8, a, "-c") or std.mem.eql(u8, a, "--bytes")) {
            opts.bytes = true;
        } else if (std.mem.eql(u8, a, "-m") or std.mem.eql(u8, a, "--chars")) {
            opts.chars = true;
        } else if (std.mem.eql(u8, a, "-L") or std.mem.eql(u8, a, "--max-line-length")) {
            opts.max_line = true;
        } else if (a.len > 1 and a[0] == '-') {
            lib.usageError(init.io, "wc", "invalid option");
            return 1;
        } else {
            break;
        }
    }
    files_start = i;

    if (!opts.any()) {
        opts.lines = true;
        opts.words = true;
        opts.bytes = true;
    }

    const files = args[files_start..];
    const use_stdin = files.len == 0;

    var total = Counts{};
    var results = std.ArrayList(struct { name: []const u8, counts: Counts }) .empty;
    defer results.deinit(alloc);

    var status: u8 = 0;
    if (use_stdin) {
        const data = lib.readAll(init.io, alloc, std.Io.File.stdin(), lib.default_limit) catch {
            lib.eprint(init.io, "wc: standard input: read error\n", .{});
            return 1;
        };
        defer alloc.free(data);
        const c = count(data);
        try results.append(alloc, .{ .name = "", .counts = c });
        total.add(c);
    } else {
        for (files) |p| {
            const data = lib.readPath(init.io, alloc, p, lib.default_limit) catch |err| {
                lib.eprint(init.io, "wc: {s}: {s}\n", .{ p, lib.errText(err) });
                status = 1;
                continue;
            };
            defer alloc.free(data);
            const c = count(data);
            try results.append(alloc, .{ .name = p, .counts = c });
            total.add(c);
        }
    }

    const show_name = !use_stdin and files.len > 0;
    var width: usize = 1;
    if (!show_name) {
        width = 7;
    } else if (results.items.len > 1) {
        for (results.items) |r| width = @max(width, digits(measure(r.counts, opts)));
        width = @max(width, digits(measure(total, opts)));
    }

    var buf: [8192]u8 = undefined;
    var w = std.Io.File.stdout().writer(init.io, &buf);
    const out = &w.interface;
    defer out.flush() catch {};

    for (results.items) |r| {
        printCounts(out, r.counts, opts, width) catch return 1;
        if (show_name) out.print(" {s}", .{r.name}) catch return 1;
        out.writeByte('\n') catch return 1;
    }
    if (results.items.len > 1) {
        printCounts(out, total, opts, width) catch return 1;
        out.writeAll(" total\n") catch return 1;
    }
    return status;
}

fn measure(c: Counts, opts: Options) u64 {
    var m: u64 = 0;
    if (opts.lines) m = @max(m, c.lines);
    if (opts.words) m = @max(m, c.words);
    if (opts.chars) m = @max(m, c.chars);
    if (opts.bytes) m = @max(m, c.bytes);
    if (opts.max_line) m = @max(m, c.max_line);
    return m;
}

fn printCounts(out: *std.Io.Writer, c: Counts, opts: Options, width: usize) !void {
    var first = true;
    if (opts.lines) {
        try out.print("{d:[1]}", .{ c.lines, width });
        first = false;
    }
    if (opts.words) {
        if (!first) try out.writeByte(' ');
        try out.print("{d:[1]}", .{ c.words, width });
        first = false;
    }
    if (opts.chars) {
        if (!first) try out.writeByte(' ');
        try out.print("{d:[1]}", .{ c.chars, width });
        first = false;
    }
    if (opts.bytes) {
        if (!first) try out.writeByte(' ');
        try out.print("{d:[1]}", .{ c.bytes, width });
        first = false;
    }
    if (opts.max_line) {
        if (!first) try out.writeByte(' ');
        try out.print("{d:[1]}", .{ c.max_line, width });
    }
}

fn digits(n: u64) usize {
    var v = n;
    var d: usize = 1;
    while (v >= 10) : (v /= 10) d += 1;
    return d;
}

fn count(data: []const u8) Counts {
    var c = Counts{ .bytes = data.len, .chars = utf8Length(data) };
    var in_word = false;
    var line_len: u64 = 0;

    for (data) |ch| {
        if (ch == '\n') {
            c.lines += 1;
            c.max_line = @max(c.max_line, line_len);
            line_len = 0;
            in_word = false;
            continue;
        }
        if (isSpace(ch)) {
            in_word = false;
        } else if (!in_word) {
            in_word = true;
            c.words += 1;
        }
        line_len += 1;
    }
    c.max_line = @max(c.max_line, line_len);
    return c;
}

fn isSpace(ch: u8) bool {
    return ch == ' ' or ch == '\t' or ch == '\n' or ch == '\r' or ch == 0x0b or ch == 0x0c;
}

fn utf8Length(data: []const u8) u64 {
    var n: u64 = 0;
    for (data) |ch| {
        if ((ch & 0xc0) != 0x80) n += 1;
    }
    return n;
}
