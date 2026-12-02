const std = @import("std");
const E = @import("engine.zig");
const sys = @import("sys.zig");
const globals = @import("globals.zig");

const static_translation = @import("translations//static.zig");
const dutch = @import("translations/dutch.zig");


pub fn get_fixed_string(offset: u32) []const u8 {
    return switch (globals.globals.language) {
        .english => static_translation.dsStr(offset),
        .dutch => dutch.translate(offset),
    };
}
