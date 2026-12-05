//! DGROUP layout: names for the addresses in the original game's data segment (records and
//! their fields, scalars and tables) and the record structs. The game's constant values (counts,
//! ids, levels, enums) are in constants.zig.

pub const std = @import("std");
const C = @import("constants.zig");

pub const DGROUP_SIZE = 0x10000; // the whole 64 KB data segment

pub const PROVINCES = 0x526C;
pub const LEGIONS = 0x1918;
pub const FLEETS = 0x110E;
pub const GLADIATORS = 0x7E3E;


pub const MENU_X0 = 0; // s16
pub const MENU_Y0 = 2;
pub const MENU_X1 = 4;
pub const MENU_Y1 = 6;
pub const MENU_COLOR = 8; // u16 text colour
pub const MENU_ITEMS = 10; // u16 address of the items
pub const MENU_TITLE = 12; // u16 string address
pub const MENU_COUNT = 14; // u8
pub const MENU_GROUP = 15; // u8 nonzero = one bracket for all items
pub const MENU_MODE = 16; // u16 C.MENU_MARKERS_ON = markers shown
pub const MITEM_SIZE = 12;
pub const MITEM_TEXT = 0; // u16 string address
pub const MITEM_KEY = 2; // u8 hotkey
pub const MITEM_DISABLED = 3; // u8
pub const MITEM_X0 = 4; // s16 rect relative to the menu
pub const MITEM_Y0 = 6;
pub const MITEM_X1 = 8;
pub const MITEM_Y1 = 10;
pub const CUR_PROVINCE = 0xC080; // u8 province whose screen is open
pub const MUSIC_ON = 0x3EE9; // u8 0xFF = on
pub const SAVE_TABLE = 0x5BDE; // {u16 address, u16 size} per save block, ended by size 0 (only read at start: data.initialState)
pub const FONT_MAIN = 0xA05C; // font descriptor used everywhere (ovl1 0xB1D0)
pub const FONT_DESC = 0x9B56; // 10 bytes: u16 widths, y offsets, bitmap; u8 height, leading, spacing, shift
pub const FONT_DESC_SIZE = 10;
pub const FONT_HEIGHT = 0x9B5C; // u8
pub const FONT_LEADING = 0x9B5D; // u8
pub const FONT_SPACING = 0x9B5E; // u8
pub const SHIP_TYPES = 0x11EE; // 14 bytes per ship type: name (the cost at +0x0D is C.SHIP_COST)
pub const SHIP_TYPE_SIZE = 14;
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
    tribute: u8, // C.Tribute
    tribute_max: u8, // C.Tribute: highest policy the province accepts
    treasure: u8, // what plundering yields
    status: u8, // C.ProvinceStatus
    formation: u8, // enemy battle formation style
    revolt: u8, // nonzero = in revolt (0xFF)
    legion_no: u8, // number of the legion
    years: u8, // years since last state
    dist_rome: u8, // distance to rome
    _padding: u8, // for reading effectively

    pub fn get_province_status(self: *const @This()) C.ProvinceStatus {
        return @enumFromInt(self.status);
    }

    pub fn set_province_status(self: *@This(), status: C.ProvinceStatus) void {
        self.status = @intFromEnum(status);
    }

    pub fn get_morale(self: *const @This()) i32 {
        const v = @divTrunc(@as(i32, self.morale_base) + self.loyalty - self.unrest, C.LEVEL_STEP);
        return std.math.clamp(v, 0, C.MORALE_CONTENT);
    }

    pub fn get_tribute(self: *const @This()) C.Tribute {
        return @enumFromInt(self.tribute);
    }

    pub fn set_tribute(self: *@This(), tribute: C.Tribute) void {
        self.tribute = @intFromEnum(tribute);
    }
};

pub const commander_struct = packed struct {
    name_pointer: u16, // Pointer to null-terminated name string
    charisma: u8, // charisma value
    voice: u8, // voice range value
    state: u8, // readiness state
    _padding: u8,

    pub fn get_commander_status(self: *const @This()) C.CommanderStatus {
        return @enumFromInt(self.state);
    }

    pub fn set_commander_status(self: *@This(), status: C.CommanderStatus) void {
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

    pub fn get_type(self: *const @This()) C.LegionType {
        return @enumFromInt(self.type);
    }

    pub fn set_type(self: *@This(), legion_type: C.LegionType) void {
        self.type = @intFromEnum(legion_type);
    }

    pub fn remove_fleet(self: *@This()) void {
        self.fleet = C.NONE;
    }

    pub fn get_status(self: *const @This()) C.UnitStatus {
        return @enumFromInt(self.status);
    }

    pub fn set_status(self: *@This(), status: C.UnitStatus) void {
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
        return self.legion != C.NONE;
    }

    pub fn remove_legion(self: *@This()) void {
        self.legion = C.NONE;
    }

    pub fn get_status(self: *const @This()) C.UnitStatus {
        return @enumFromInt(self.status);
    }

    pub fn set_status(self: *@This(), status: C.UnitStatus) void {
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

    pub fn get_type(self: *const @This()) C.EnemyType {
        return @enumFromInt(self.type);
    }

    pub fn set_type(self: *@This(), enemy_type: C.EnemyType) void {
        self.type = @intFromEnum(enemy_type);
    }

    pub fn is_active(self: *const @This()) bool {
        return self.active != 0;
    }
};

/// A gladiator of the school (10 bytes; extern, so the code can point at a field).
pub const gladiator_struct = extern struct {
    name_pointer: u16, // DGROUP string: "Maximus", ...
    number: u8, // shown as a Roman number after the name (1: none)
    won: u8, // bouts won
    lost: u8, // bouts lost
    status: u8, // nonzero while chosen for a show or offered
    style: u8, // fighting style (4 = the cat)
    kind: u8, // sprite set; frame in the selection screen
    level: u8, // training level
    _padding: u8,

    comptime {
        @import("std").debug.assert(@sizeOf(@This()) == 10);
    }
};
