// Copyright (c) 2026 EisenWild <eisenofdaemon@national.shitposting.agency>
// SPDX-License-Identifier: Apache-2.0

const std = @import("std");

pub fn main() !u8 {
    std.posix.sync();
    return 0;
}
