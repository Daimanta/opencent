const std = @import("std");
const static = @import("static.zig");

pub fn translate(offset: u32) []const u8 {
    std.debug.print("offset: {d}\n", .{offset});
    if (offset == static.STR_REALLY_QUIT_2) return "Echt stoppen?";
    if (offset == static.STR_SIC_TRANSIT_GLORIA_MUNDI) return "-";
    if (offset == static.STR_DIFFICULTY_MENU) return "Moeilijkheidsniveau's";
    if (offset == static.STR_REALLY_QUIT) return "Echt stoppen?";
    if (offset == static.STR_PERIOD) return ".";
    if (offset == static.STR_THE_PEOPLE_OF_ROME_ARE_BORED) return "-";
    if (offset == static.STR_THE_GOVERNOR_OF) return "De goeverneur van ";
    if (offset == static.STR_REQUESTS_THAT_GAMES_BE_HELD) return "-";
    return static.dsStr(offset);
}