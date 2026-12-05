//! The original game's constant values: counts, ids, levels, limits, colours and the enums of
//! its record fields. The addresses of the data segment (DGROUP) are in ds.zig.

// ---- counts ----
pub const N_PROVINCES = 27; // locations 0-26 are provinces ...
pub const FIRST_SEA = 27; // ... 27-36 are sea zones
pub const N_LOCATIONS = 37;
pub const N_LEGIONS = 12; // saved legion records
pub const N_COMMANDERS = 24;
pub const N_FLEETS = 6; // 0-2 Roman, 3-5 enemy
pub const N_ROMAN_FLEETS = 3;
pub const FIRST_ENEMY_FLEET = 3;
pub const N_ENEMIES = 14; // enemy armies 0-10 on land, 11-13 the crews of enemy fleets
pub const N_LAND_ENEMIES = 11;
pub const FIRST_FLEET_CREW = N_LAND_ENEMIES; // enemy army 11 + k = the crew of enemy fleet 3 + k
pub const N_NEIGHBOURS = 8;
pub const N_RANK_STEPS = 8; // thresholds at RANK_THRESHOLDS
pub const N_SHIP_TYPES = 3;
pub const N_DIFF = 4;
pub const N_GLADIATORS = 10; // the gladiator school (saved) ...
pub const N_CATS = 3; // ... and the three big cats after them (records 10-12, not saved)
pub const N_EVENTS = 19; // random events at the end of a turn
pub const N_CHARIOT_TYPES = 3; // light, medium, heavy
pub const SAVE_NAME_LEN = 48; // the description of a save game
pub const SAVE_VERSION = "10A\x00"; // the first bytes of a save game, checked on load

// ---- special values and record numbers ----
pub const NONE = 0xFF; // empty record / no legion, fleet, commander
pub const FLAG_ON = 0xFFFF; // the game's 16-bit "true" (flags, visibility, redraw)
pub const GARRISON = 12; // legion record 12 = the Rome garrison (not saved)
pub const ARMY_AT_SEA = 6; // temporary fleet record for an enemy army at sea (root 0x5344)
pub const REBELS = 0xFF; // land_battle enemy: the rebels of the province

// ---- province ids (record order, see PROVINCE_NAMES) ----
pub const ITALIA = 0;
pub const CARTHAGO = 1;
pub const AEGYPTUS = 2;

// ---- levels, ranks and limits ----
pub const LEVEL_STEP = 25; // courage, morale: 4 levels of 25 (COURAGE_NAMES, MORALE_NAMES)
pub const MORALE_RESTLESS = 2;
pub const MORALE_CONTENT = 3; // highest morale level
pub const RANK_TRIBUNE = 2; // may raise cavalry
pub const RANK_CONSUL = 6; // may raise consular armies
pub const RANK_CAESAR = 8; // end of the game
pub const PRESTIGE_MAX = 0x100;
pub const DIFF_MIXED = 4; // name index "Fine Tuning", shown when the four differ
pub const LEGION_NO_MAX = 50;
pub const MIN_RECRUITS = 100; // manpower needed to raise a legion
pub const MAX_ON_BOARD = 10000; // most men a fleet carries
pub const CAV_SPACE = 4; // a horseman takes the room of four foot soldiers
pub const GAMES_CHANCE_MIN = 10; // chances drop back to this when games are held

// ---- colours ----
pub const SCREEN_FILL = 0x74; // the value of DS:0x6344 (MCGA): lower part of province screens
pub const PANEL_COLOR = 0x1A; // the value of DS:0x6346 (MCGA): panel background
pub const ERASE_COLOR = 0x10C; // the value of DS:0x6348 (MCGA): fg 12 via LUT 1 = panel colour

// ---- menus ----
pub const MENU_MARKERS_ON = 0xFFFF; // MENU_MODE: markers shown
pub const MITEM_TEXT_DX = 11; // item text starts right of the marker
pub const MENU_TITLE_DY = 6;

// ---- enums of record fields ----

/// EN_TYPE: where an enemy army goes.
pub const EnemyType = enum(u8) { to_rome, wanders, _ };
/// CM_STATE: a commander's state.
pub const CommanderStatus = enum(u8) {
    serving = 0,
    available = 1,
    dead = 2
};
/// The four games with their own difficulty level (DIFFICULTY[game]).
pub const Game = enum(u8) { land, race, gladiators, naval };
/// PV_TRIBUTE, PV_TRIBUTE_MAX, TRIBUTE_POLICY: the share of a province's wealth Rome takes.
pub const Tribute = enum(u8) { none, quarter, half, three_quarters, all, _ };
/// LG_STATUS, FL_STATUS: what a legion or fleet did this turn (none: an empty fleet record).
pub const UnitStatus = enum(u8) { ready, moved, forming, none = NONE, _ };
/// LG_TYPE (none: an empty legion record).
pub const LegionType = enum(u8) { infantry, cavalry, army, none = NONE, _ }; // army: consular army
/// PV_STATUS: how a province stands with Rome, in promotion order (the game also uses the
/// number: wealth, popularity).
pub const ProvinceStatus = enum(u8) { free, occupied, ally, colony, citizens, _ };

// ---- tables (read-only data of the original's DGROUP, extracted from OVL0.OVL) ----

pub const N_LEGION_TYPES = 3; // infantry, cavalry, consular army (LegionType)
pub const N_RANKS = RANK_CAESAR + 1;

/// Men per ship, by ship type (trireme, quinquereme, galleon). DS:0x8EDE.
pub const SHIP_CAPACITY = [N_SHIP_TYPES]u8{ 50, 100, 200 };
/// Talents per ship, by ship type. DS:0x11EE + 14 * type + 0x0D.
pub const SHIP_COST = [N_SHIP_TYPES]u8{ 5, 10, 20 };
/// Ship type of each enemy fleet (fleets 3-5). DS:0x3D90.
pub const ENEMY_FLEET_TYPE = [N_FLEETS - FIRST_ENEMY_FLEET]u8{ 1, 2, 1 };
/// Most ships of each enemy fleet. DS:0x3D96.
pub const ENEMY_FLEET_MAX = [N_FLEETS - FIRST_ENEMY_FLEET]u16{ 50, 100, 30 };
/// Prestige needed for each rank above the first. DS:0x594E.
pub const RANK_THRESHOLDS = [N_RANK_STEPS]i16{ 10, 30, 60, 90, 120, 150, 190, 255 };
/// Legions and fleets allowed, by rank. DS:0x595E, DS:0x5968.
pub const LEGION_LIMIT = [N_RANKS]u8{ 1, 2, 3, 4, 6, 8, 10, 12, 12 };
pub const FLEET_LIMIT = [N_RANKS]u8{ 0, 0, 1, 1, 2, 2, 3, 3, 3 };
/// Full strength and the talents to raise a legion, by legion type. DS:0x1AAC, 0x1AB2, 0x1EC8.
pub const LEGION_MAX_INF = [N_LEGION_TYPES]i16{ 4200, 4200, 6000 };
pub const LEGION_MAX_CAV = [N_LEGION_TYPES]i16{ 0, 300, 600 };
pub const RAISE_COST = [N_LEGION_TYPES]u8{ 20, 30, 60 };
/// Distance to Rome of the seas (location FIRST_SEA + i); provinces have their own field.
/// DS:0x3D55 + location.
pub const SEA_DIST_ROME = [N_LOCATIONS - FIRST_SEA]u8{ 3, 2, 2, 2, 1, 1, 2, 3, 3, 3 };
/// The provinces in alphabetical order (the province list). DS:0x5718.
pub const PROVINCE_ORDER = [N_PROVINCES]u8{ 2, 11, 18, 20, 9, 23, 1, 10, 17, 14, 13, 4, 12, 15, 0, 3, 16, 19, 24, 5, 8, 22, 26, 25, 21, 6, 7 };

/// A point on the map.
pub const Point = struct { x: i16, y: i16 };
/// Map coordinates of the units at each location. DS:0x1AB8.
pub const LOCATION_XY = [N_LOCATIONS]Point{
    .{ .x = 125, .y = 114 }, // 0
    .{ .x = 121, .y = 176 }, // 1
    .{ .x = 265, .y = 171 }, // 2
    .{ .x = 191, .y = 134 }, // 3
    .{ .x = 66, .y = 96 }, // 4
    .{ .x = 310, .y = 86 }, // 5
    .{ .x = 280, .y = 119 }, // 6
    .{ .x = 193, .y = 105 }, // 7
    .{ .x = 234, .y = 90 }, // 8
    .{ .x = 225, .y = 126 }, // 9
    .{ .x = 260, .y = 115 }, // 10
    .{ .x = 101, .y = 81 }, // 11
    .{ .x = 97, .y = 60 }, // 12
    .{ .x = 140, .y = 93 }, // 13
    .{ .x = 176, .y = 79 }, // 14
    .{ .x = 48, .y = 142 }, // 15
    .{ .x = 33, .y = 191 }, // 16
    .{ .x = 199, .y = 194 }, // 17
    .{ .x = 304, .y = 131 }, // 18
    .{ .x = 307, .y = 105 }, // 19
    .{ .x = 275, .y = 87 }, // 20
    .{ .x = 142, .y = 147 }, // 21
    .{ .x = 109, .y = 134 }, // 22
    .{ .x = 50, .y = 57 }, // 23
    .{ .x = 83, .y = 109 }, // 24
    .{ .x = 250, .y = 48 }, // 25
    .{ .x = 155, .y = 53 }, // 26
    .{ .x = 254, .y = 144 }, // 27
    .{ .x = 220, .y = 138 }, // 28
    .{ .x = 194, .y = 159 }, // 29
    .{ .x = 144, .y = 166 }, // 30
    .{ .x = 171, .y = 144 }, // 31
    .{ .x = 125, .y = 130 }, // 32
    .{ .x = 91, .y = 147 }, // 33
    .{ .x = 8, .y = 172 }, // 34
    .{ .x = 15, .y = 78 }, // 35
    .{ .x = 218, .y = 81 }, // 36
};
/// The neighbours of each location, NONE = unused. DS:0x50EC.
pub const NEIGHBOURS = [N_LOCATIONS][N_NEIGHBOURS]u8{
    .{ 32, 11, 13, 21, 24, 31, NONE, NONE }, // 0
    .{ 30, 16, 17, NONE, NONE, NONE, NONE, NONE }, // 1
    .{ 27, 6, 17, 18, NONE, NONE, NONE, NONE }, // 2
    .{ 28, 7, 13, 31, NONE, NONE, NONE, NONE }, // 3
    .{ 35, 11, 12, 15, 24, NONE, NONE, NONE }, // 4
    .{ 19, 20, NONE, NONE, NONE, NONE, NONE, NONE }, // 5
    .{ 27, 2, 10, 18, 19, 20, NONE, NONE }, // 6
    .{ 36, 3, 8, 9, 13, 14, 28, NONE }, // 7
    .{ 36, 7, 9, 20, NONE, NONE, NONE, NONE }, // 8
    .{ 28, 7, 8, 10, 20, NONE, NONE, NONE }, // 9
    .{ 27, 6, 9, 20, NONE, NONE, NONE, NONE }, // 10
    .{ 0, 4, 12, 13, 24, NONE, NONE, NONE }, // 11
    .{ 35, 4, 11, 13, 26, NONE, NONE, NONE }, // 12
    .{ 31, 0, 3, 7, 11, 12, 14, 26 }, // 13
    .{ 36, 7, 13, 26, NONE, NONE, NONE, NONE }, // 14
    .{ 33, 4, 24, 34, NONE, NONE, NONE, NONE }, // 15
    .{ 33, 1, 34, NONE, NONE, NONE, NONE, NONE }, // 16
    .{ 29, 1, 2, NONE, NONE, NONE, NONE, NONE }, // 17
    .{ 2, 6, 19, NONE, NONE, NONE, NONE, NONE }, // 18
    .{ 5, 6, 18, 20, NONE, NONE, NONE, NONE }, // 19
    .{ 36, 5, 6, 8, 9, 10, 19, 25 }, // 20
    .{ 31, 0, 30, 32, NONE, NONE, NONE, NONE }, // 21
    .{ 32, 30, 33, NONE, NONE, NONE, NONE, NONE }, // 22
    .{ 35, NONE, NONE, NONE, NONE, NONE, NONE, NONE }, // 23
    .{ 33, 0, 4, 11, 15, NONE, NONE, NONE }, // 24
    .{ 36, 20, 26, NONE, NONE, NONE, NONE, NONE }, // 25
    .{ 36, 12, 13, 14, 25, NONE, NONE, NONE }, // 26
    .{ 2, 6, 10, 28, 29, NONE, NONE, NONE }, // 27
    .{ 3, 7, 9, 27, 29, 31, 36, NONE }, // 28
    .{ 17, 27, 28, 30, 31, NONE, NONE, NONE }, // 29
    .{ 1, 21, 22, 29, 31, 32, 33, NONE }, // 30
    .{ 0, 3, 13, 21, 28, 29, 30, 32 }, // 31
    .{ 0, 21, 22, 30, 31, 33, NONE, NONE }, // 32
    .{ 15, 16, 22, 24, 30, 32, 34, NONE }, // 33
    .{ 15, 16, 33, 35, NONE, NONE, NONE, NONE }, // 34
    .{ 4, 12, 23, 34, NONE, NONE, NONE, NONE }, // 35
    .{ 7, 8, 14, 20, 25, 26, 28, NONE }, // 36
};

// ---- names (string tables of the original's DGROUP, extracted from OVL0.OVL) ----

/// Province and sea names, by location. DS:0x5222.
pub const LOCATION_NAMES = [N_LOCATIONS][]const u8{
    "Italia", // 0
    "Carthago", // 1
    "Aegyptus", // 2
    "Macedonia", // 3
    "Gaul", // 4
    "Parthia", // 5
    "Syria", // 6
    "Thracia", // 7
    "Pontus", // 8
    "Asia", // 9
    "Cilicia", // 10
    "Alpes", // 11
    "Germania", // 12
    "Dalmatia", // 13
    "Dacia", // 14
    "Hispania", // 15
    "Mauretania", // 16
    "Cyrenaica", // 17
    "Arabia", // 18
    "Mesopotamia", // 19
    "Armenia", // 20
    "Sicilia", // 21
    "Sardinia", // 22
    "Britannia", // 23
    "Narbonensis", // 24
    "Scythia", // 25
    "Sarmatia", // 26
    "Mare Aegyptus", // 27
    "Mare Aegean", // 28
    "Mare Nostrum", // 29
    "Mare Nostrum", // 30
    "Mare Adriaticum", // 31
    "Mare Tyrrhenum", // 32
    "Mare Nostrum", // 33
    "Oceanus Atlanticus", // 34
    "Mare Germanicum", // 35
    "Pontus Euxinus", // 36
};
/// The leader of each province. DS:0x5F1C.
pub const LEADER_NAMES = [N_PROVINCES][]const u8{
    "Cinna", // 0
    "Hannibal", // 1
    "Cleopatra", // 2
    "Philip of Macedon", // 3
    "Vercingetorix", // 4
    "Darius the Great", // 5
    "Antiochus", // 6
    "Thorax of Thrace", // 7
    "Mithridates", // 8
    "Attalus", // 9
    "Absolna the Rotten", // 10
    "Vindelic", // 11
    "Arminius", // 12
    "Bato", // 13
    "Decebalus", // 14
    "Hasdrubal", // 15
    "King Juba", // 16
    "Bocchus", // 17
    "Mamud the Terrible", // 18
    "Horaxus", // 19
    "Bertonus", // 20
    "Hamilcar", // 21
    "Darminus", // 22
    "Caswallon", // 23
    "Galba", // 24
    "Chrysogones", // 25
    "Malodor the Impaler", // 26
};
/// Legion names, by the province where a legion is raised (5 characters at most). DS:0x1C2E.
pub const LEGION_NAMES = [N_PROVINCES][]const u8{
    " Ital", // 0
    " Car", // 1
    " Aeg", // 2
    " Mac", // 3
    " Gaul", // 4
    " Par", // 5
    " Syr", // 6
    " Thr", // 7
    " Pont", // 8
    " Asia", // 9
    " Cil", // 10
    " Alp", // 11
    " Germ", // 12
    " Dalm", // 13
    " Dac", // 14
    " Hisp", // 15
    " Maur", // 16
    " Cyrn", // 17
    " Arab", // 18
    " Mes", // 19
    " Arm", // 20
    " Sic", // 21
    " Sard", // 22
    " Brit", // 23
    " Narb", // 24
    " Scy", // 25
    " Sar", // 26
};
/// Fleet names; the last one is the army at sea (ARMY_AT_SEA). DS:0x1100.
pub const FLEET_NAMES = [N_FLEETS + 1][]const u8{
    "Fleet I", // 0
    "Fleet II", // 1
    "Fleet III", // 2
    "Carthaginian Fleet", // 3
    "Aegyptian Fleet", // 4
    "Macedonian Fleet", // 5
    "Marauding Fleet", // 6
};
/// Legion and fleet status, by UnitStatus. DS:0x1B54.
pub const UNIT_STATUS_NAMES = [3][]const u8{
    "Ready", // 0
    "Moved", // 1
    "Forming", // 2
};
/// Legion types, by LegionType. DS:0x1C64.
pub const LEGION_TYPE_NAMES = [N_LEGION_TYPES][]const u8{
    "Inf", // 0
    "Cav", // 1
    "Army", // 2
};
/// Province status, by ProvinceStatus (a free province shows nothing). DS:0x57B2.
pub const STATUS_NAMES = [5][]const u8{
    "", // 0
    "Occupied", // 1
    "Ally", // 2
    "Colony", // 3
    "Citizens", // 4
};
/// Morale levels. DS:0x5734.
pub const MORALE_NAMES = [MORALE_CONTENT + 1][]const u8{
    "Rebellious", // 0
    "Angry", // 1
    "Restless", // 2
    "Content", // 3
};
/// Courage levels (courage / LEVEL_STEP). DS:0x7486.
pub const COURAGE_NAMES = [4][]const u8{
    "Panicky", // 0
    "Weak", // 1
    "Good", // 2
    "Fierce", // 3
};
/// Ranks. DS:0x5972.
pub const RANK_NAMES = [N_RANKS][]const u8{
    "Officer", // 0
    "Centurion", // 1
    "Tribune", // 2
    "Legatus", // 3
    "General", // 4
    "Praetor", // 5
    "Consul", // 6
    "Proconsul", // 7
    "Caesar", // 8
};
/// Difficulty levels, then "Fine Tuning" (DIFF_MIXED). DS:0x0484.
pub const DIFFICULTY_NAMES = [N_DIFF + 1][]const u8{
    "Galley Slave", // 0
    "Legionnaire", // 1
    "Senator", // 2
    "Emperor", // 3
    "Fine Tuning", // 4
};

/// The name of a courage level. The original reads past the table for courage 100 and more
/// (bytes that are not a name); here those show the highest level.
pub fn courageName(level: u32) []const u8 {
    return COURAGE_NAMES[@min(level, COURAGE_NAMES.len - 1)];
}
