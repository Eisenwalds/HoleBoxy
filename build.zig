// Copyright (c) 2026 EisenWild <eisenofdaemon@national.shitposting.agency>
// SPDX-License-Identifier: Apache-2.0

const std = @import("std");

/// Every utility in the collection. Each name maps to `src/<name>.zig`,
/// which must define `pub fn main`.
const utils = [_][]const u8{
    // File management
    "catty",  "chmod",   "cp",    "ll",     "ln",     "mkdir",
    "mv",     "pwd",     "rm",    "rmdir",  "touch",  "truncate",
    "tee",    "sync",    "realpath",
    // Text processing
    "base64", "cksum",   "cmp",   "cut",    "head",   "tail",
    "sort",   "printf",  "seq",   "uniq",   "wc",     "rev",
    "tr",     "sha256sum",
    // Shell and environment
    "basename", "dirname", "date",   "echo",  "env",  "false",
    "logname",  "nproc",   "printenv", "sleep", "test", "true",
    "whoami",   "yes",
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{
        .preferred_optimize_mode = .ReleaseSmall,
    });

    for (utils) |name| {
        const exe = b.addExecutable(.{
            .name = name,
            .root_module = b.createModule(.{
                .root_source_file = b.path(b.fmt("src/{s}.zig", .{name})),
                .target = target,
                .optimize = optimize,
                .link_libc = true,
            }),
        });
        b.installArtifact(exe);
    }

    // `zig build test` builds and installs everything, then runs the
    // regression suite against `zig-out/bin`.
    const run_tests = b.addSystemCommand(&.{ "bash", "tests/run.sh" });
    run_tests.step.dependOn(b.getInstallStep());
    run_tests.setEnvironmentVariable("HOLEBOXY_BIN", b.getInstallPath(.bin, ""));

    const test_step = b.step("test", "Build and run the regression test suite");
    test_step.dependOn(&run_tests.step);
}
