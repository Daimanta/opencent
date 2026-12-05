const std = @import("std");
const Io = std.Io;
const ds = @import("ds.zig");
const C = @import("constants.zig");

/// The game's records while it is played. They are read from DGROUP when the data is loaded,
/// a game is loaded or a new game starts, and written back to DGROUP before a save (and before
/// a load, so the records a save game leaves out keep their values), so save games keep the
/// original format.
pub const GameState = struct {
    provinces: [C.N_PROVINCES]ds.province_struct,
    legions: [C.N_LEGIONS + 1]ds.legion_struct, // + C.GARRISON, the Rome garrison (not saved)
    fleets: [C.N_FLEETS + 1]ds.fleet_struct, // + C.ARMY_AT_SEA, an enemy army at sea (not saved)
    enemies: [C.N_ENEMIES]ds.enemy_struct,
    commanders: [C.N_COMMANDERS]ds.commander_struct,
};

pub const DGROUP_SIZE = 0x10000; // the whole 64 KB data segment

const globals_type = struct {
    s_dir: [1024]u8,
    s_dg: [DGROUP_SIZE]u8,
    language: Language,
    init: std.process.Init,
    game: GameState,
};

pub var globals: globals_type = .{
    .s_dir = @splat(0),
    .s_dg = @splat(0), // DGROUP image, the whole 64 KB segment
    .language = .english,
    .init = undefined,
    .game = undefined, // filled by data.stateFromDgroup
};

const Language = enum {
    english,
    dutch
};
