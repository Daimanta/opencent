const std = @import("std");
const E = @import("engine.zig");
const sys = @import("sys.zig");
const globals = @import("globals.zig");

const static_translation = @import("translations//static.zig");
const dutch = @import("translations/dutch.zig");


pub fn get_fixed_string(offset: u32) []const u8 {
    std.debug.print("Get fixed string", .{});
    return switch (globals.globals.language) {
        .english => static_translation.dsStr(offset),
        .dutch => dutch.translate(offset),
    };
}

pub fn main(init: std.process.Init) !void {
    globals.globals.init = init;
    const found = E.dataInit(".");
    _ = found;
    std.debug.print("{s}\n", .{get_fixed_string(static_translation.STR_THE_GODS_FROWN)});
}