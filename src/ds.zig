//! DGROUP layout: names for the addresses and values of the original game's data segment
//! (records and their fields, counts and ids, scalars, tables, and every string the port uses,
//! named after its text).

pub const std = @import("std");

pub const N_PROVINCES = 27; // locations 0-26 are provinces ...
pub const N_LOCATIONS = 37;
pub const N_LEGIONS = 12; // saved legion records
pub const N_COMMANDERS = 24;
pub const N_FLEETS = 6; // 0-2 Roman, 3-5 enemy
pub const N_ROMAN_FLEETS = 3;
pub const N_ENEMIES = 14; // enemy armies 0-10 on land, 11-13 the crews of enemy fleets
pub const N_LAND_ENEMIES = 11;
pub const N_NEIGHBOURS = 8;
pub const N_RANK_STEPS = 8; // thresholds at RANK_THRESHOLDS
pub const N_SHIP_TYPES = 3;
pub const N_DIFF = 4;

pub const DGROUP_SIZE = 0x10000; // the whole 64 KB data segment
pub const NONE = 0xFF; // empty record / no legion, fleet, commander
pub const FLAG_ON = 0xFFFF; // the game's 16-bit "true" (flags, visibility, redraw)
pub const FIRST_SEA = 27; // ... 27-36 are sea zones
pub const GARRISON = 12; // legion record 12 = the Rome garrison (not saved)
pub const ARMY_AT_SEA = 6; // temporary fleet record for an enemy army at sea (root 0x5344)
pub const REBELS = 0xFF; // land_battle enemy: the rebels of the province

pub const ITALIA = 0; // province ids (record order, see PROVINCE_NAMES)
pub const CARTHAGO = 1;
pub const AEGYPTUS = 2;

pub const LEVEL_STEP = 25; // courage, morale: 4 levels of 25 (COURAGE_NAMES, MORALE_NAMES)
pub const MORALE_RESTLESS = 2;
pub const MORALE_CONTENT = 3; // highest morale level

pub const RANK_TRIBUNE = 2; // may raise cavalry
pub const RANK_CONSUL = 6; // may raise consular armies
pub const RANK_CAESAR = 8; // end of the game
pub const PRESTIGE_MAX = 0x100;

pub const DIFF_MIXED = 4; // name index "Fine Tuning", shown when the four differ
pub const SCREEN_FILL = 0x74; // the value of DS:0x6344 (MCGA): lower part of province screens
pub const PANEL_COLOR = 0x1A; // the value of DS:0x6346 (MCGA): panel background
pub const ERASE_COLOR = 0x10C; // the value of DS:0x6348 (MCGA): fg 12 via LUT 1 = panel colour

pub const PROVINCES = 0x526C;
pub const LEGIONS = 0x1918;
pub const FLEETS = 0x110E;
pub const ENEMIES = 0xC112;
pub const COMMANDERS = 0x1A1C;

pub const LEGION_NO_MAX = 50;
pub const MIN_RECRUITS = 100; // manpower needed to raise a legion

pub const SHIP_CAPACITY = 0x8EDE; // u8 men per ship, by type {50, 100, 200}
pub const MAX_ON_BOARD = 10000; // most men a fleet carries
pub const CAV_SPACE = 4; // a horseman takes the room of four foot soldiers
pub const FIRST_ENEMY_FLEET = 3;
pub const ENEMY_FLEET_TYPE = 0x3D90; // u16 ship type per enemy fleet (3-5)
pub const ENEMY_FLEET_MAX = 0x3D96; // u16 most ships per enemy fleet
pub const FIRST_FLEET_CREW = N_LAND_ENEMIES; // enemy army 11 + k = the crew of enemy fleet 3 + k

/// EN_TYPE: where an enemy army goes.
pub const EnemyType = enum(u8) { to_rome, wanders, _ };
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

pub const MENU_X0 = 0; // s16
pub const MENU_Y0 = 2;
pub const MENU_X1 = 4;
pub const MENU_Y1 = 6;
pub const MENU_COLOR = 8; // u16 text colour
pub const MENU_ITEMS = 10; // u16 address of the items
pub const MENU_TITLE = 12; // u16 string address
pub const MENU_COUNT = 14; // u8
pub const MENU_GROUP = 15; // u8 nonzero = one bracket for all items
pub const MENU_MODE = 16; // u16 MENU_MARKERS_ON = markers shown
pub const MENU_MARKERS_ON = 0xFFFF;
pub const MITEM_SIZE = 12;
pub const MITEM_TEXT = 0; // u16 string address
pub const MITEM_KEY = 2; // u8 hotkey
pub const MITEM_DISABLED = 3; // u8
pub const MITEM_X0 = 4; // s16 rect relative to the menu
pub const MITEM_Y0 = 6;
pub const MITEM_X1 = 8;
pub const MITEM_Y1 = 10;
pub const MITEM_TEXT_DX = 11; // item text starts right of the marker
pub const MENU_TITLE_DY = 6;
pub const DIFFICULTY = 0x048E; // u8 x 4: level by Game
pub const TALENTS = 0x634A; // u16
pub const TURNS = 0x634C; // u16 years played; year = 275 - n BC
pub const POPULARITY = 0x634E; // u8 0-100
pub const PRESTIGE = 0x594A; // s16 0-256
pub const RANK = 0x5971; // u8
pub const TRIBUTE_POLICY = 0x5FC0; // u8 Tribute: general policy for new provinces
pub const CUR_PROVINCE = 0xC080; // u8 province whose screen is open
pub const GAMES_HELD = 0xC100; // u16
pub const BATTLES = 0xC0F8; // u16 land battles fought (end summary)
pub const VICTORIES = 0xC0FA; // u16 land battles won
pub const ROMAN_LOSSES = 0xC086; // u32 legionnaires killed
pub const ENEMY_LOSSES = 0xC082; // u32 enemy soldiers slain
pub const ALLIES = 0xC106; // u16 alliances made (end summary)
pub const FLEET_BATTLES = 0xC0FC; // u16 naval battles fought
pub const FLEET_VICTORIES = 0xC0FE;
pub const ROMAN_SHIPS_SUNK = 0xC08E; // u32
pub const ENEMY_SHIPS_SUNK = 0xC08A; // u32
pub const TRIBUTE_TOTAL = 0xC092; // u32 talents of tribute collected (end summary)
pub const LAST_SHOW_TURN = 0x154C; // u16 turn of the last gladiator show (one per turn)
pub const MUSIC_ON = 0x3EE9; // u8 0xFF = on
pub const SAVE_VERSION = 0x5B0E; // "10A\0", checked on load
pub const SAVE_VERSION_LEN = 4;
pub const SAVE_TABLE = 0x5BDE; // {u16 address, u16 size} per save block, ended by size 0
pub const LAST_RACE_TURN = 0x154E; // u16 turn of the last chariot race (one per turn)
pub const AMPHITHEATRE = 0x154A; // u16 0xFFFF = built
pub const FONT_MAIN = 0xA05C; // font descriptor used everywhere (ovl1 0xB1D0)
pub const GAMES_CHANCE_ROME = 0x0ED4; // s8 % per year that Rome demands games
pub const GAMES_CHANCE_GOV = 0x0ED5; // s8 % per year that a governor asks
pub const GAMES_GOVERNOR = 0x0ED6; // u8 province of the governor who asked
pub const GAMES_WANTED_ROME = 0x0ED8; // u16 0xFFFF = demanded
pub const GAMES_WANTED_GOV = 0x0EDA; // u16 0xFFFF = asked
pub const GAMES_CHANCE_MIN = 10; // chances drop back to this when games are held
pub const FONT_DESC = 0x9B56; // 10 bytes: u16 widths, y offsets, bitmap; u8 height, leading, spacing, shift
pub const FONT_DESC_SIZE = 10;
pub const FONT_HEIGHT = 0x9B5C; // u8
pub const FONT_LEADING = 0x9B5D; // u8
pub const FONT_SPACING = 0x9B5E; // u8
pub const PROVINCE_NAMES = 0x5222; // u16 string pointers, by province id
pub const LEADER_NAMES = 0x5F1C; // u16 string pointers, by province id
pub const FLEET_NAMES = 0x1100; // u16 string pointers, by fleet
pub const UNIT_STATUS_NAMES = 0x1B54; // "Ready", "Moved", "Forming"
pub const COURAGE_NAMES = 0x7486; // by courage / 25
pub const DIFFICULTY_NAMES = 0x0484; // "Galley Slave" ... "Emperor", then "Fine Tuning" (DIFF_MIXED)
pub const RANK_THRESHOLDS = 0x594E; // s16 x 8: prestige needed for each rank
pub const LEGION_MAX_INF = 0x1AAC; // s16 by legion type
pub const LEGION_MAX_CAV = 0x1AB2; // s16 by legion type
pub const LOC_XY = 0x1AB8; // s16 x, y per location (map coordinates of units)
pub const NEIGHBOURS = 0x50EC; // u8 x 8 per location, NONE = unused
pub const SEA_DIST_ROME = 0x3D55; // u8 by location (seas only)
pub const CONTINUE_PROMPT = 0x3E40; // u16 pointer: "Click to continue" / "Hit any key to continue"
pub const STATUS_NAMES = 0x57B2; // by ProvinceStatus: "not Roman", "Occupied", ...
pub const MORALE_NAMES = 0x5734; // "Rebellious", "Angry", "Restless", "Content"
pub const PROVINCE_ORDER = 0x5718; // u8 x 27: provinces in alphabetical order
pub const RANK_NAMES = 0x5972; // by rank
pub const LEGION_TYPE_NAMES = 0x1C64; // "Inf", "Cav", "Army"
pub const PLUNDER_TOTAL = 0xC09A; // u32 talents gained by plundering (end summary)
pub const RAISE_COST = 0x1EC8; // u8 talents to raise a legion, by type {20, 30, 60}
pub const LEGION_NAMES = 0x1C2E; // string pointer per province: " Ital", " Gaul", ...
pub const LEGION_LIMIT = 0x595E; // u8 legions allowed, by rank
pub const FLEET_LIMIT = 0x5968; // u8 fleets allowed, by rank
pub const SHIP_TYPES = 0x11EE; // 14 bytes per ship type: name, cost at +0x0D
pub const SHIP_TYPE_SIZE = 14;
pub const SHIP_COST_OFF = 0x0D;
pub const MENU_UNIT_LIST = 0x1B7E; // the local legion / fleet list as a menu (rows 1-3)

pub const province_struct = packed struct {
    infantry_max: u16, // native infantry regrows up to this
    cavalry_max: u16, // native cavalry maximum
    native_infantry: u16, // native (or rebel) infantry
    native_cavalry: u16, //native cavalry
    manpower: u16, // current manpower
    population: u16, // caps the manpower
    wealth: u8, // this year's wealth = PV_PROSPERITY * status / 4
    terrain: u8, // battle terrain (1 = desert)
    courage: u8, // courage level
    aggression: u8, // agression level
    elephants: u8, // generated armies have elephants
    morale_base: i8, // morale = (base + loyalty - unrest) / 25
    unrest: i8, // unrest value
    prosperity: u8, // halved by plundering
    loyalty: i8, // loyalty value
    last_tax: u8, // last tax received
    tribute: u8, // Tribute
    tribute_max: u8, // Tribute: highest policy the province accepts
    treasure: u8, // what plundering yields
    status: u8, // ProvinceStatus
    formation: u8, // enemy battle formation style
    revolt: u8, // nonzero = in revolt (0xFF)
    legion_no: u8, // number of the legion
    years: u8, // years since last state
    dist_rome: u8, // distance to rome
    _padding: u8, // for reading effectively

    pub fn get_province_status(self: *const @This()) ProvinceStatus {
        return @enumFromInt(self.status);
    }

    pub fn set_province_status(self: *@This(), status: ProvinceStatus) void {
        self.status = @intFromEnum(status);
    }

    pub fn get_morale(self: *const @This()) i32 {
        const v = @divTrunc(@as(i32, self.morale_base) + self.loyalty - self.unrest, LEVEL_STEP);
        return std.math.clamp(v, 0, MORALE_CONTENT);
    }

    pub fn get_tribute(self: *const @This()) Tribute {
        return @enumFromInt(self.tribute);
    }

    pub fn set_tribute(self: *@This(), tribute: Tribute) void {
        self.tribute = @intFromEnum(tribute);
    }
};

pub const commander_struct = packed struct {
    name_pointer: u16, // Pointer to null-terminated name string
    charisma: u8, // charisma value
    voice: u8, // voice range value
    state: u8, // readiness state
    _padding: u8,

    pub fn get_commander_status(self: *const @This()) CommanderStatus {
        return @enumFromInt(self.state);
    }

    pub fn set_commander_status(self: *@This(), status: CommanderStatus) void {
        self.state = @intFromEnum(status);
    }
};

/// A legion record (20 bytes). An extern struct rather than a packed one, so the name can be an
/// array: get_name gives a slice of it.
pub const legion_struct = extern struct {
    name: [6]u8, // " Ital" ..., ends with a 0
    infantry: u16, // number of infantry
    cavalry: u16, // number of cavalry
    number: u8, // legion no.
    courage: u8, // courage value
    location: u8, // current location
    type: u8, // legion_type
    status: u8, // status
    met_elephants: u8, // has met elephants, 0XFF if yet
    commander: u8, // commander no.
    fleet: u8, // fleet reference, 0 for none
    home: u8, // home province
    _padding: u8,

    comptime {
        std.debug.assert(@sizeOf(@This()) == 20);
    }

    pub fn get_type(self: *const @This()) LegionType {
        return @enumFromInt(self.type);
    }

    pub fn set_type(self: *@This(), legion_type: LegionType) void {
        self.type = @intFromEnum(legion_type);
    }


    pub fn remove_fleet(self: *@This()) void {
        self.fleet = NONE;
    }

    pub fn get_status(self: *const @This()) UnitStatus {
        return @enumFromInt(self.status);
    }

    pub fn set_status(self: *@This(), status: UnitStatus) void {
        self.status = @intFromEnum(status);
    }

    /// The name, up to its terminating 0 (valid as long as this record lives).
    pub fn get_name(self: *const @This()) []const u8 {
        return std.mem.sliceTo(&self.name, 0);
    }

    /// Sets the name (at most 5 characters, the 6th byte ends the string).
    pub fn set_name(self: *@This(), name: []const u8) void {
        const n = @min(name.len, self.name.len - 1);
        self.name = @splat(0);
        @memcpy(self.name[0..n], name[0..n]);
    }

};

pub const fleet_struct = packed struct {
    triremes: u16, // number of triremes;
    quinqueremes: u16, // number of quinqueremes
    galleons: u16, // number of galleons
    sea: u8, // current location
    home: u8, // home province
    status: u8, // status
    legion: u8, // legions on board
    men_per_ship: u8, // men per ship
    _padding: u8,

    pub fn has_legion(self: *const @This()) bool {
        return self.legion != NONE;
    }

    pub fn remove_legion(self: *@This()) void {
        self.legion = NONE;
    }

    pub fn get_status(self: *const @This()) UnitStatus {
        return @enumFromInt(self.status);
    }

    pub fn set_status(self: *@This(), status: UnitStatus) void {
        self.status = @intFromEnum(status);
    }

    pub fn get_ship_number(self: *const @This(), type_number: u8) u16 {
        if (type_number == 0) return self.triremes;
        if (type_number == 1) return self.quinqueremes;
        return self.galleons;
    }

    pub fn set_ship_number(self: *@This(), type_number: u8, amount: u16) void {
        if (type_number == 0) {
            self.triremes = amount;
            return;
        }
        if (type_number == 1) {
            self.quinqueremes = amount;
            return;
        }
        self.galleons = amount;
        return;
    }

    pub fn get_number_of_ships(self: *const @This()) u32 {
        return @as(u32, self.triremes) + self.quinqueremes + self.galleons;
    }

    pub fn exists(self: *const @This()) bool {
        return self.get_status() != .none;
    }
};

pub const enemy_struct = packed struct {
    type: u8, // enemy type
    location: u8, // current location
    home: u16, // home location
    cavalry: u16, // number of cavalry
    infantry: u16, // number of infantry
    active: u16, // is active
    elephants: u8, // has elephants
    aggresion: u8, // aggression level
    courage: u8, // courage value
    pad: u8, // likely unused

    pub fn get_type(self: *const @This()) EnemyType {
        return @enumFromInt(self.type);
    }

    pub fn set_type(self: *@This(), enemy_type: EnemyType) void {
        self.type = @intFromEnum(enemy_type);
    }

    pub fn is_active(self: *const @This()) bool {
        return self.active != 0;
    }
};

// ---- record and table addresses ----
pub fn LOC_X(l: i32) u32 { return LOC_XY +% 4 *% @as(u32, @intCast(l)); }
pub fn LOC_Y(l: i32) u32 { return LOC_XY +% 2 +% 4 *% @as(u32, @intCast(l)); }
