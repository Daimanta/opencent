const std = @import("std");
const Io = std.Io;
const ds = @import("ds.zig");
const C = @import("constants.zig");

/// The state of the game being played: everything a save game holds (see save.zig, which reads
/// and writes it in the original's file format), plus the records the original keeps outside
/// its save (the Rome garrison, the enemy army at sea and the gladiators' big cats). The code reads and changes
/// these fields directly; none of them lives in DGROUP any more.
pub const GameState = struct {
    save_name: [C.SAVE_NAME_LEN]u8, // the description given when saving
    difficulty: [C.N_DIFF]u8, // level by C.Game
    provinces: [C.N_PROVINCES]ds.province_struct,
    legions: [C.N_LEGIONS + 1]ds.legion_struct, // + C.GARRISON, the Rome garrison (not saved)
    fleets: [C.N_FLEETS + 1]ds.fleet_struct, // + C.ARMY_AT_SEA, an enemy army at sea (not saved)
    enemies: [C.N_ENEMIES]ds.enemy_struct,
    gladiators: [C.N_GLADIATORS + C.N_CATS]ds.gladiator_struct, // + the big cats (not saved)
    commanders: [C.N_COMMANDERS]ds.commander_struct,
    rank: u8,
    popularity: u8, // 0-100
    talents: u16,
    prestige: i16, // 0-256
    turns: u16, // years played; the year is 275 - turns BC
    tribute_policy: u8, // C.Tribute: the general policy for new provinces
    race_skill: u8, // the chariot race opponents' skill, 0x4B-0x5F
    race_odds: [C.N_CHARIOT_TYPES]u8, // betting odds by chariot type
    last_show_turn: u16, // one gladiator show per turn
    last_race_turn: u16, // one chariot race per turn
    amphitheatre: u16, // C.FLAG_ON once built
    games_chance_rome: i8, // % per year that Rome demands games
    games_chance_gov: i8, // % per year that a governor asks for games
    games_governor: u8, // the province of the governor who asked
    games_wanted_rome: u16, // C.FLAG_ON: demanded
    games_wanted_gov: u16, // C.FLAG_ON: asked
    events_happened: [C.N_EVENTS]u16, // C.FLAG_ON after a one-off event
    // for the end summary
    enemy_losses: u32, // enemy soldiers slain
    roman_losses: u32, // legionnaires killed
    enemy_ships_sunk: u32,
    roman_ships_sunk: u32,
    tribute_total: u32, // talents of tribute collected
    bet_winnings: u32, // talents won at the races
    plunder_total: u32, // talents gained by plundering
    battles: u16, // land battles fought
    victories: u16, // land battles won
    fleet_battles: u16,
    fleet_victories: u16,
    games_held: u16,
    races_entered: u16,
    races_won: u16,
    allies: u16, // alliances made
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
    .game = undefined, // filled by data.dataInit
};

const Language = enum {
    english,
    dutch
};
