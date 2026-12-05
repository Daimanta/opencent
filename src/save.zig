//! Save games in the original's file format: the game state (globals.GameState) written field
//! by field, little-endian, in the order of the original's save table (DS:0x5BDE). Reading and
//! writing share one description of the layout (`layout`), so the two cannot drift apart.

const std = @import("std");
const ds = @import("ds.zig");
const C = @import("constants.zig");
const GameState = @import("globals.zig").GameState;

/// Bytes of a save game.
pub const SIZE = 1780;

/// Reads or writes the fields of a save image in order.
const Codec = struct {
    buf: []u8,
    pos: usize = 0,
    reading: bool,

    fn take(c: *Codec, n: usize) []u8 {
        const b = c.buf[c.pos..][0..n];
        c.pos += n;
        return b;
    }
    fn bytes(c: *Codec, v: []u8) void {
        const b = c.take(v.len);
        if (c.reading) @memcpy(v, b) else @memcpy(b, v);
    }
    fn int(c: *Codec, comptime T: type, v: *T) void {
        const b = c.take(@sizeOf(T))[0..@sizeOf(T)];
        if (c.reading) v.* = std.mem.readInt(T, b, .little) else std.mem.writeInt(T, b, v.*, .little);
    }
    fn ints(c: *Codec, comptime T: type, v: []T) void {
        for (v) |*x| c.int(T, x);
    }
    /// A table of records, each in the original's byte layout (packed structs: their bits,
    /// extern structs: their bytes).
    fn records(c: *Codec, comptime R: type, v: []R) void {
        const is_packed = @typeInfo(R).@"struct".layout == .@"packed";
        const n = if (is_packed) @bitSizeOf(R) / 8 else @sizeOf(R);
        for (v) |*r| {
            const b = c.take(n)[0..n];
            if (c.reading) {
                r.* = if (is_packed) @bitCast(b.*) else std.mem.bytesToValue(R, b);
            } else {
                b.* = if (is_packed) @bitCast(r.*) else std.mem.toBytes(r.*)[0..n].*;
            }
        }
    }
};

/// The save game layout: the original's save table, block by block.
fn layout(c: *Codec, g: *GameState) void {
    var version: [C.SAVE_VERSION.len]u8 = C.SAVE_VERSION.*;
    c.bytes(&version); // DS:0x5B0E (checked by read before)
    c.bytes(&g.save_name); // DS:0xA8F0
    c.bytes(&g.difficulty); // DS:0x048E
    c.records(ds.province_struct, &g.provinces); // DS:0x526C
    c.records(ds.legion_struct, g.legions[0..C.N_LEGIONS]); // DS:0x1918 (not the garrison)
    c.records(ds.fleet_struct, g.fleets[0..C.N_FLEETS]); // DS:0x110E (not the army at sea)
    c.records(ds.enemy_struct, &g.enemies); // DS:0xC112
    c.records(ds.gladiator_struct, g.gladiators[0..C.N_GLADIATORS]); // DS:0x7E3E (not the cats)
    c.int(u8, &g.rank); // DS:0x5971
    c.int(u8, &g.popularity); // DS:0x634E
    c.int(u16, &g.talents); // DS:0x634A
    c.int(i16, &g.prestige); // DS:0x594A
    c.int(u16, &g.turns); // DS:0x634C
    c.int(u8, &g.race_skill); // DS:0x8BA6
    c.int(u16, &g.last_show_turn); // DS:0x154C
    c.int(u16, &g.last_race_turn); // DS:0x154E
    c.int(u16, &g.amphitheatre); // DS:0x154A
    c.records(ds.commander_struct, &g.commanders); // DS:0x1A1C
    c.bytes(&g.race_odds); // DS:0x87EE
    c.int(u32, &g.enemy_losses); // DS:0xC082
    c.int(u32, &g.roman_losses);
    c.int(u32, &g.enemy_ships_sunk);
    c.int(u32, &g.roman_ships_sunk);
    c.int(u32, &g.tribute_total);
    c.int(u32, &g.bet_winnings);
    c.int(u32, &g.plunder_total);
    c.int(u16, &g.battles); // DS:0xC0F8
    c.int(u16, &g.victories);
    c.int(u16, &g.fleet_battles);
    c.int(u16, &g.fleet_victories);
    c.int(u16, &g.games_held);
    c.int(u16, &g.races_entered);
    c.int(u16, &g.races_won);
    c.int(u16, &g.allies);
    c.int(i8, &g.games_chance_rome); // DS:0x0ED4
    c.int(i8, &g.games_chance_gov);
    c.int(u8, &g.games_governor);
    c.int(u16, &g.games_wanted_rome); // DS:0x0ED8
    c.int(u16, &g.games_wanted_gov);
    c.int(u8, &g.tribute_policy); // DS:0x5FC0
    c.ints(u16, &g.events_happened); // DS:0x0EDC
    std.debug.assert(c.pos == SIZE);
}

/// Whether b is a save game: its size and version.
pub fn valid(b: []const u8) bool {
    return b.len == SIZE and std.mem.eql(u8, b[0..C.SAVE_VERSION.len], C.SAVE_VERSION);
}

/// Fills the saved fields of g from a save image (the others keep their values); false if b is
/// not a save game.
pub fn read(b: []const u8, g: *GameState) bool {
    if (!valid(b)) return false;
    var copy: [SIZE]u8 = b[0..SIZE].*;
    var c: Codec = .{ .buf = &copy, .reading = true };
    layout(&c, g);
    return true;
}

/// The save image of g.
pub fn write(g: *const GameState) [SIZE]u8 {
    var out: [SIZE]u8 = undefined;
    var c: Codec = .{ .buf = &out, .reading = false };
    var tmp = g.*; // layout takes the fields by pointer
    layout(&c, &tmp);
    return out;
}
