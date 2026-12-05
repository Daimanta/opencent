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
