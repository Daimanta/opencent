const std = @import("std");
const Io = std.Io;

pub const DGROUP_SIZE = 0x10000; // the whole 64 KB data segment

const globals_type = struct {
    s_dir: [1024]u8,
    s_dg: [DGROUP_SIZE]u8,
    language: Language,
    init: std.process.Init,
};

pub var globals: globals_type = .{
    .s_dir = @splat(0),
    .s_dg = @splat(0), // DGROUP image, the whole 64 KB segment
    .language = .english,
    .init = undefined
};

const Language = enum {
    english,
    dutch
};
