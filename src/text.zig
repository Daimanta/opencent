const std = @import("std");
const E = @import("engine.zig");
const sys = @import("sys.zig");
const globals = @import("globals.zig");

const static_translation = @import("translations/static.zig");
const dutch = @import("translations/dutch.zig");


/// The text with this id in the current language (English where a translation has none).
pub fn get_fixed_string(id: static_translation.Id) []const u8 {
    const texts: *const static_translation.Text = switch (globals.globals.language) {
        .english => &static_translation.english,
        .dutch => &dutch.text,
    };
    return switch (id) {
        inline else => |tag| @field(texts, @tagName(tag)),
    };
}

/// get_fixed_string for a table entry that may have no text: "" for null.
pub fn get_optional_string(id: ?static_translation.Id) []const u8 {
    return if (id) |i| get_fixed_string(i) else "";
}
