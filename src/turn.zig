//! End Turn: port of root 0x09BA (year processing) and the routines it calls: revolts 0x0D13,
//! enemy armies 0x4C44 / 0x4DD5 / 0x4E4D / 0x4EE1 / 0x4F47, random events 0x1E96, games
//! requests 0x21A2, prestige 0x7354, rank 0x7302. Game state is read and
//! written in DGROUP at the original addresses, so saves stay compatible. The arithmetic keeps
//! the original's 8- and 16-bit widths (and its overflows).
//!
//! Battles: land ovl2 0xDF54 (battle), naval ovl5 0xB15A (naval).

const std = @import("std");
const E = @import("engine.zig");
const ds = @import("ds.zig");
const text_import = @import("text.zig");
const data_import = @import("data.zig");
const sttx = @import("translations/static.zig");

const ROMAN_HUNDREDS = 0x4F82; // string pointers for Roman numerals
const ROMAN_TENS = 0x4F6E;
const ROMAN_ONES = 0x4F5A;
const ROMAN_MAX = 999;
// revolts (root 0x0D13): message parts, string pointers
const MSG_REBELLION_IN = 0x1B4; // "A Rebellion in "
const MSG_REBELLION_END = 0x1B8; // "!!\n"
const MSG_MEETS_REBELS = 0x1BE; // " meets the rebel army on the field of battle."
const MSG_REBELS_IN = 0x1C0; // "Rebellious citizens in "
const MSG_LOST_PROVINCE = 0x1C4; // "throw off the Roman yoke! You have lost a province."
const MSG_REVOLT_IN = 0x1C6; // "The Revolt in "
const MSG_FAILS = 0x1CA; // " Fails!"
// enemies (root 0x4C44, 0x4DD5, 0x4E4D)
const INVASION_CHANCE = 0x3D9C; // u8 % per year, +10 a year up to 50, reset to 10
const RISING_CHANCE = 0x3D52; // u8 % that a free province rises, by owned / 5
const GREAT_ENEMY_PCT = 0x3D2E; // u8 x 7 per era: chance of each great enemy
const GREAT_ENEMY_LOC = 0x3D58; // u8 where each great enemy appears
const GREAT_ENEMY_HOME = 0x3D60; // u8 its home province
const N_GREAT_ENEMIES = 7;
const FIRST_RISING = 7; // enemy armies 7-10 are risings of free provinces
const MSG_ARMY_FROM = 0x3D7A; // "An army from " ... " invades " ... " meets the enemy on the "
const MSG_INVADES = 0x3D7E;
const MSG_NEWLINE = 0x3D82;
const MSG_MEETS_ENEMY = 0x3D88;
const MSG_FIELD = 0x3D8C; // "field of battle."
const MSG_WAVES = 0x3D8E; // "rolling waves of destiny."
// random events (root 0x1E96)
const EVENTS = 0x0F02; // {u8 kind (0 once, 1 repeatable), s8 prestige, s8 talents} x 19
const N_EVENTS = 19;
const EVENT_HAPPENED = 0x0EDC; // u16 per event: 0xFFFF after a one-off event
const EVENT_TEXTS = 0x0F48; // string pointers
const EV_STORM_AT_SEA = 0;
const EV_STORM_ANCHOR = 1;
const EV_PROMOTION = 2;
const EV_DISEASE = 3;
const EVENT_CHANCE = 20; // % per year
const MSG_STORMS = 0x0F3C; // "Storms rage across Mare Nostrum!!  The navy "
const MSG_SHIPS_LOST = 0x0F3E; // " ships are lost."
const MSG_CAUGHT = 0x0F40; // "is caught at sea!  "
const MSG_AT_ANCHOR = 0x0F42; // "rides at anchor but "
const MSG_DISEASE = 0x0F44; // "A mysterious disease decimates your legion in "
const MSG_TENTH_MAN = 0x0F46;
const STORM_SEA_END = 0x22; // storms hit fleets in seas 27-33
const TALENTS_HALF = -128; // event talents: lose half this year's tribute
const TALENTS_ALL = 127; // ... or all of it
const RANK_CAESAR = 8;
const MAX_STATUS: ds.ProvinceStatus = .citizens; // promotion stops here

/// Truncations to the original's widths.
inline fn u8of(v: i32) u8 {
    return @truncate(@as(u32, @bitCast(v)));
}
inline fn u16of(v: i32) u16 {
    return @truncate(@as(u32, @bitCast(v)));
}
inline fn s8(v: u8) i32 {
    return @as(i8, @bitCast(v));
}

/// Name of province p.
fn provName(p: i32) []const u8 {
    return strAt(ds.PROVINCE_NAMES + 2 * @as(u32, @intCast(p)));
}
/// The string a DGROUP string pointer points to.
fn strAt(ptr_off: u32) []const u8 {
    return E.dsStr(E.dsU16(ptr_off));
}

/// min(v + d, cap) (root 0x04FA).
fn addCap(v: i32, d: i32, cap: i32) i32 {
    return @min(v + d, cap);
}
/// max(v - d, floor) (root 0x050F).
fn subFloor(v: i32, d: i32, lim: i32) i32 {
    return @max(v - d, lim);
}

/// Changes prestige by d, kept within 0..PRESTIGE_MAX.
pub fn prestige(d: i32) void { // root 0x7354
    const s: i32 = E.dsS16(ds.PRESTIGE);
    E.dsW16(ds.PRESTIGE, u16of(if (d >= 0) addCap(s, d, ds.PRESTIGE_MAX) else subFloor(s, -d, 0)));
}

/// Recomputes the rank from prestige (never lowered; Caesar only while every province is
/// Roman).
fn rankUpdate() void { // root 0x7302
    var i: u32 = 0;
    while (i < RANK_CAESAR and E.dsS16(ds.RANK_THRESHOLDS + 2 * i) < E.dsS16(ds.PRESTIGE)) i += 1;
    if (E.dsU8(ds.RANK) < i) E.dsW8(ds.RANK, @intCast(i));
    if (E.dsU8(ds.RANK) == RANK_CAESAR) { // Caesar needs every province
        var p: i32 = 0;
        while (p < ds.N_PROVINCES) : (p += 1) {
            if (data_import.get_province(p).get_province_status() == .free) {
                E.dsW8(ds.RANK, RANK_CAESAR - 1);
                break;
            }
        }
    }
}

var s_roman: E.Text(24) = .{}; // DS:0xC072

/// Formats n (0-999) as a Roman numeral.
pub fn roman(n: u32) []const u8 { // root 0x675C -> DS:0xC072
    s_roman = .{};
    if (n > ROMAN_MAX) return s_roman.append(text_import.get_fixed_string(sttx.STR_OOPS)).z();
    return s_roman.append(strAt(ROMAN_HUNDREDS + 2 * (n / 100))).append(strAt(ROMAN_TENS + 2 * (n / 10 % 10)))
        .append(strAt(ROMAN_ONES + 2 * (n % 10))).z();
}

/// Distance of a location to Rome (provinces and seas have separate tables).
fn distToRome(loc: i32) i32 { // province +0x1E, seas DS:0x3D55
    const province = data_import.get_province(loc);
    return if (loc < ds.FIRST_SEA) province.dist_rome else E.dsU8(ds.SEA_DIST_ROME + @as(u32, @intCast(loc)));
}

/// Popularity after losing a province: |(5 - status) * pop| / 4 (0x0D38, 0x5195).
fn losePopularity(status: ds.ProvinceStatus) void {
    const v = (5 - @as(i32, @intFromEnum(status))) * E.dsU8(ds.POPULARITY);
    E.dsW8(ds.POPULARITY, u8of(@as(i32, @intCast(@abs(v))) >> 2));
}

/// Prestige lost with a province: 5 for the small ones, 30 for Aegyptus, 15 otherwise.
fn lostPrestige(p: i32) void {
    prestige(if (p > 5) -5 else if (p == ds.AEGYPTUS) -30 else -15);
}
/// Prestige won with a province.
fn wonPrestige(p: i32) void {
    prestige(if (p > 5) 5 else if (p == ds.AEGYPTUS) 30 else 15);
}

// ---- legions and fleets ----

/// Disbands legion i; its commander becomes available again.
pub fn legionDestroy(i: i32) void { // root 0x4814
    var legion = data_import.get_legion(i);
    legion.set_type(.none);
    const cmd = legion.commander;
    if (cmd < ds.N_COMMANDERS) {
        var commander = data_import.get_commander(cmd);
        if (commander.get_commander_status() != .dead) {
            commander.set_commander_status(.available);
            data_import.write_commander(cmd, commander);
        }
    }
    legion.location = ds.NONE;
    const f = legion.fleet;
    if (f != ds.NONE) {
        var fleet = data_import.get_fleet(legion.fleet);
        fleet.remove_legion();
        data_import.write_fleet(f, fleet);
        legion.fleet = ds.NONE;
    }
    data_import.write_legion(i, legion);
}

/// Gives legion i a random available commander.
pub fn assignCommander(i: i32) void { // root 0x4731
    var legion = data_import.get_legion(i);
    if (legion.get_type() == .none) return;
    var cand: [ds.N_COMMANDERS]u8 = undefined;
    var n: usize = 0;
    var cm: u8 = 0;
    while (cm < ds.N_COMMANDERS) : (cm += 1) {
        const commander = data_import.get_commander(cm);
        if (commander.get_commander_status() == .available) {
            cand[n] = cm;
            n += 1;
        }
    }
    if (n == 0) {
        cm = 0;
        while (cm < ds.N_COMMANDERS) : (cm += 1) {
            var commander = data_import.get_commander(cm);
            if (commander.get_commander_status() != .serving) {
                commander.set_commander_status(.available);
                data_import.write_commander(cm, commander);
                cand[n] = cm;
                n += 1;
            }
        }
    }
    if (n == 0) return; // (the original reads garbage here)
    const chosen = cand[@intCast(E.rng(@intCast(n)))];
    var commander = data_import.get_commander(chosen);
    legion.commander = chosen;
    data_import.write_legion(i, legion);
    commander.set_commander_status(.serving);
    data_import.write_commander(chosen, commander);
    var b: E.Text(160) = .{};
    _ = b.append(E.dsStr(commander.name_pointer)).append(text_import.get_fixed_string(sttx.STR_IS_ASSIGNED_TO_COMMAND))
        .append(roman(legion.number)).append(legion.get_name());
    E.messageBox(b.z());
}

/// Fleet capacity for a legion on board (root 0x3A30); cavalry counts four times. Returns the
/// men left behind.
pub fn fleetLoad(f: i32, i: i32, cav: *u32, inf: *u32) i32 {
    var cap: u32 = 0;
    var t: u32 = 0;
    const fleet = data_import.get_fleet(f);
    while (t < ds.N_SHIP_TYPES) : (t += 1) cap +%= @as(u32, fleet.get_ship_number(@intCast(t))) * E.dsU8(ds.SHIP_CAPACITY + t);
    var room: u32 = @min(cap, ds.MAX_ON_BOARD);
    var left: u32 = 0;
    const legion = data_import.get_legion(i);
    cav.* = legion.cavalry;
    inf.* = legion.infantry;
    if (@as(u16, @truncate(cav.* *% ds.CAV_SPACE)) >= room) {
        left = cav.* -% room / ds.CAV_SPACE;
        cav.* = room / ds.CAV_SPACE;
        room = 0;
    } else room -%= cav.* *% ds.CAV_SPACE;
    if (inf.* >= room) {
        left +%= inf.* - room;
        inf.* = room;
    }
    return @bitCast(left);
}

/// Enemy fleets based in province p are re-formed (root 0x5444).
fn reformFleets(p: i32) void {
    var k: u32 = 0;
    while (k < ds.N_FLEETS - ds.FIRST_ENEMY_FLEET) : (k += 1) {
        const f: i32 = @intCast(ds.FIRST_ENEMY_FLEET + k);
        var fleet = data_import.get_fleet(f);
        if (fleet.home != p) continue;
        const total: u32 = fleet.get_number_of_ships();
        fleet.set_ship_number(0, 0);
        fleet.set_ship_number(1, 0);
        fleet.set_ship_number(2, 0);
        const ty: u32 = E.dsU16(ds.ENEMY_FLEET_TYPE + 2 * k);
        fleet.set_ship_number(@intCast(ty), E.dsU16(ds.ENEMY_FLEET_MAX + 2 * k));
        if (total == 0) {
            fleet.set_ship_number(@intCast(ty), fleet.get_ship_number(@intCast(ty)) / 5);
        }
        fleet.set_status(.ready);
        data_import.write_fleet(f, fleet);
    }
}

// ---- battles ----

/// ovl2 0xDF54(location, legion, enemy): nonzero = Rome wins. enemy 0xFF = rebels.
pub fn battleLand(loc: i32, legion: i32, enemy: i32) i32 {
    return E.landBattle(loc, legion, enemy);
}

/// ovl5 0xB15A(Roman fleet, enemy fleet; 6 = an army at sea, set up by root 0x5344).
pub fn battleNaval(f: i32, ef: i32, army: i32) E.NavalResult {
    if (ef == ds.ARMY_AT_SEA) E.armyFleet(army);
    return E.navalBattle(f, ef);
}

/// Our fleet retreats to a neighbouring sea no farther from Rome without enemy ships (root
/// 0x5264).
pub fn fleetRetreat(f: i32) void {
    var fleet = data_import.get_fleet(f);
    const loc = fleet.sea;
    const d = E.dsU8(ds.SEA_DIST_ROME + @as(u32, @intCast(loc)));
    const neighbours = data_import.get_neighbours(loc);
    for (0..ds.N_NEIGHBOURS) |k| {
        const n: u8 = neighbours[k];
        if (n == ds.NONE or n < ds.FIRST_SEA or E.dsU8(ds.SEA_DIST_ROME + @as(u32, @intCast(n))) > d) continue;
        var blocked = false;
        var e: i32 = ds.FIRST_ENEMY_FLEET;
        while (e < ds.N_FLEETS) : (e += 1) {
            const enemy_fleet = data_import.get_fleet(e);
            if (enemy_fleet.sea == n and enemy_fleet.get_status() != .none) blocked = true;
        }
        if (blocked) continue;

        fleet.sea = @intCast(n);
        fleet.set_status(.moved);
        data_import.write_fleet(f, fleet);
        if (fleet.has_legion()) {
            var legion = data_import.get_legion(fleet.legion);
            legion.location = @intCast(n);
            data_import.write_legion(fleet.legion, legion);
        }

        return;
    }
    E.messageBox(text_import.get_fixed_string(sttx.STR_YOUR_FLEET_HAS_NOWHERE_TO));
    fleet.set_status(.none);
    data_import.write_fleet(f, fleet);
    if (fleet.has_legion()) legionDestroy(fleet.legion); // also takes it off the fleet
}

// ---- revolts (root 0x0D13) ----

/// Checks province p for a revolt; the legions there fight the rebels.
fn revolt(p: i32) void {
    var province = data_import.get_province(p);

    const margin: i8 = province.unrest -% province.morale_base;
    if (margin <= province.loyalty) return;
    losePopularity(province.get_province_status());
    lostPrestige(p);
    province.status = @intFromEnum(ds.ProvinceStatus.free);
    province.revolt = ds.NONE;
    province.native_infantry = u16of(20 * @as(i32, province.unrest) + province.manpower); // rebel army
    province.native_cavalry = 0;
    data_import.write_province(p, province);

    var i: i32 = 0;
    while (i < ds.N_LEGIONS) : (i += 1) {
        const legion = data_import.get_legion(i);
        if (legion.location != p) continue;
        var b: E.Text(256) = .{};
        _ = b.append(strAt(MSG_REBELLION_IN)).append(provName(p)).append(strAt(MSG_REBELLION_END))
            .append(roman(legion.number)).append(legion.get_name()).append(strAt(MSG_MEETS_REBELS));
        E.messageBox(b.z()); // "A Rebellion in ...!!"
        if (battleLand(p, i, ds.REBELS) != 0) {
            province = data_import.get_province(p); // the battle changed it
            province.set_province_status(.occupied);
            province.revolt = 0;
            data_import.write_province(p, province);
            wonPrestige(p);
            break;
        }
        legionDestroy(i);
        E.mapDrawAt(p);
    }
    province = data_import.get_province(p);
    var b: E.Text(256) = .{};
    if (province.revolt == 0) {
        _ = b.append(strAt(MSG_REVOLT_IN)).append(provName(p)).append(strAt(MSG_FAILS));
    } else {
        reformFleets(p);
        _ = b.append(strAt(MSG_REBELS_IN)).append(provName(p)).append(strAt(MSG_LOST_PROVINCE));
    }
    E.messageBox(b.z());
}

// ---- enemy armies ----

/// Puts enemy army e in a free province with its home province's troops.
fn enemyPlace(e: i32, loc: i32, home: i32) void { // root 0x4EE1
    const province = data_import.get_province(loc);
    if (province.get_province_status() != .free) return;
    var enemy = data_import.get_enemy(e);
    enemy.location = @intCast(loc);
    enemy.home = @intCast(home);
    enemy.infantry = province.infantry_max;
    enemy.cavalry = province.cavalry_max;
    enemy.elephants = province.elephants;
    enemy.aggresion = province.aggression;
    enemy.courage = province.courage;
    enemy.active = ds.FLAG_ON; // active
    data_import.write_enemy(e, enemy);
}

/// Whether enemy army e exists.
fn active(e: i32) bool {
    return data_import.get_enemy(e).active != 0;
}

/// A free province rises: a new wandering or marching army in enemy slots 7-10.
fn spawnNative() void { // root 0x4E4D
    var e: i32 = FIRST_RISING;
    while (e < ds.N_LAND_ENEMIES and active(e)) e += 1;
    if (e >= ds.N_LAND_ENEMIES) return;
    var any = false;
    var p: i32 = 1;
    while (p < ds.FIRST_SEA) : (p += 1) {
        if (data_import.get_province(p).get_province_status() == .free) any = true;
    }
    if (!any) return;
    p = E.rng(ds.N_PROVINCES - 1) + 1; // not Italia
    while (data_import.get_province(p).get_province_status() != .free) p = E.rng(ds.N_PROVINCES - 1) + 1;
    var enemy = data_import.get_enemy(e);
    enemy.set_type(if (E.rng(10) > 4) .to_rome else .wanders);
    data_import.write_enemy(e, enemy);
    enemyPlace(e, p, p);
}

/// A great enemy invades (chances by era): Carthage, the Gauls, ...
fn spawnForeign() void { // root 0x4DD5
    const g: u32 = @min((@as(u32, E.dsU16(ds.TURNS)) -% 5) >> 3, 4);
    const r = E.rng(100);
    var sum: i32 = 0;
    var e: u32 = 0;
    while (e < N_GREAT_ENEMIES) : (e += 1) {
        sum += E.dsU8(GREAT_ENEMY_PCT + N_GREAT_ENEMIES * g + e);
        if (sum > r) break;
    }
    const ei: i32 = @intCast(e);
    if (active(ei)) return spawnNative();
    var enemy = data_import.get_enemy(ei);
    enemy.set_type(.to_rome);
    data_import.write_enemy(ei, enemy);
    enemyPlace(ei, E.dsU8(GREAT_ENEMY_LOC + e), E.dsU8(GREAT_ENEMY_HOME + e));
}

/// Shows the "An army from ... invades ..." message before a battle.
pub fn battleMessage(e: i32, loc: i32, num: i32, name: []const u8) void { // root 0x4BCC
    var b: E.Text(256) = .{};
    _ = b.append(strAt(MSG_ARMY_FROM)).append(provName(data_import.get_enemy(e).home)).append(strAt(MSG_INVADES))
        .append(provName(loc)).append(strAt(MSG_NEWLINE)).append(roman(@bitCast(num))).append(name).append(strAt(MSG_MEETS_ENEMY))
        .append(if (loc >= ds.FIRST_SEA) strAt(MSG_WAVES) else strAt(MSG_FIELD));
    E.messageBox(b.z());
}

/// Moves an enemy army: wanderers to any neighbour, the others towards Rome; fights what is
/// there.
fn enemyMove(e: i32) void { // root 0x4F47
    var enemy = data_import.get_enemy(e);
    const loc: i32 = enemy.location;
    var cand: [ds.N_NEIGHBOURS]i32 = undefined;
    var n: usize = 0;
    if (enemy.get_type() == .wanders) { // wanders to any neighbour
        const neighbours = data_import.get_neighbours(loc);
        for (0..ds.N_NEIGHBOURS) |k| {
            const nb: i32 = neighbours[k];
            if (nb != ds.NONE) {
                cand[n] = nb;
                n += 1;
            }
        }
    } else {
        if (loc == ds.ITALIA) { // (the original continues with garbage)
            enemy.active = 0;
            data_import.write_enemy(e, enemy);
            return;
        }
        const d = distToRome(loc);
        const neighbours = data_import.get_neighbours(loc);
        for (0..ds.N_NEIGHBOURS) |k| {
            const nb: i32 = neighbours[k];
            if (nb != ds.NONE and distToRome(nb) < d) {
                cand[n] = nb;
                n += 1;
            }
        }
    }
    if (n == 0) return; // (the original reads garbage here)
    const to = cand[@intCast(E.rng(@intCast(n)))];

    if (to >= ds.FIRST_SEA) { // at sea: meets the Roman fleets
        enemy.location = @intCast(to);
        data_import.write_enemy(e, enemy);
        var f: i32 = 0;
        while (f < ds.N_ROMAN_FLEETS) : (f += 1) {
            const fleet = data_import.get_fleet(f);
            if (fleet.get_status() == .none or fleet.sea != to) continue;
            battleMessage(e, to, 0, strAt(ds.FLEET_NAMES + 2 * @as(u32, @intCast(f))));
            const r = battleNaval(f, ds.ARMY_AT_SEA, e); // 0x5344 sets up fleet record 6
            if (r.enemy_gone) return;
            if (r.retreat) fleetRetreat(f);
        }
        return;
    }
    const G = ds.GARRISON;
    if (to == ds.ITALIA) { // Rome's own garrison, legion record 12
        var legion = data_import.get_legion(G);
        legion.courage = data_import.get_province(ds.ITALIA).courage;
        legion.set_type(.army);
        legion.remove_fleet();
        legion.number = 0;
        legion.location = 0;
        legion.set_status(.ready);
        legion.met_elephants = 0;
        legion.home = 0;
        data_import.write_legion(G, legion);
    }
    var i: i32 = 0;
    while (i < ds.N_LEGIONS) : (i += 1) {
        const legion = data_import.get_legion(i);
        if (legion.get_type() == .none or legion.location != to) continue;
        battleMessage(e, to, legion.number, legion.get_name());
        if (battleLand(to, i, e) != 0) {
            enemy = data_import.get_enemy(e); // the battle changed it
            enemy.active = 0;
            data_import.write_enemy(e, enemy);
            break;
        }
    }
    var italia = data_import.get_province(ds.ITALIA);
    if (to == ds.ITALIA and active(e) and italia.status != @intFromEnum(ds.ProvinceStatus.free)) {
        var b: E.Text(160) = .{};
        _ = b.append(text_import.get_fixed_string(sttx.STR_THE_MARAUDING_ARMY_OF)).append(provName(enemy.home)).append(text_import.get_fixed_string(sttx.STR_MEETS_THE_ROMAN_GARRISON));
        E.messageBox(b.z()); // "The Marauding Army of ... Meets the Roman Garrison"
        const cmd = data_import.get_legion(G).commander;
        if (cmd == ds.NONE or data_import.get_commander(cmd).get_commander_status() == .serving) assignCommander(G);
        var legion = data_import.get_legion(G); // after assignCommander
        legion.infantry = italia.native_infantry;
        legion.cavalry = italia.native_cavalry;
        data_import.write_legion(G, legion);
        if (battleLand(0, G, e) != 0) {
            legion = data_import.get_legion(G);
            italia = data_import.get_province(ds.ITALIA); // the battle changed it
            italia.native_infantry = legion.infantry;
            italia.native_cavalry = legion.cavalry;
            data_import.write_province(ds.ITALIA, italia);
            enemy = data_import.get_enemy(e);
            enemy.active = 0;
            data_import.write_enemy(e, enemy);
        }
    }
    if (!active(e)) return;
    i = 0;
    while (i < ds.N_LEGIONS) : (i += 1) {
        if (data_import.get_legion(i).location == to) legionDestroy(i);
    }
    enemy = data_import.get_enemy(e); // the battles changed it
    enemy.location = @intCast(to);
    data_import.write_enemy(e, enemy);
    var to_province = data_import.get_province(to);
    const st = to_province.get_province_status();
    if (st == .free) return;
    losePopularity(st); // the province falls
    to_province.revolt = ds.NONE;
    to_province.status = @intFromEnum(ds.ProvinceStatus.free);
    data_import.write_province(to, to_province);
    reformFleets(to);
    lostPrestige(to);
}

/// The enemies' part of the year: moves, invasions, risings, regrowth and enemy fleets.
fn enemiesTurn() void { // root 0x4C44
    if (E.dsU16(ds.TURNS) < 5) return;
    var e: i32 = 0;
    while (e < ds.N_LAND_ENEMIES) : (e += 1) {
        if (active(e)) enemyMove(e);
    }
    E.dsW8(INVASION_CHANCE, u8of(addCap(E.dsU8(INVASION_CHANCE), 10, 50)));
    if (E.rng(100) < E.dsU8(INVASION_CHANCE)) {
        spawnForeign();
        E.dsW8(INVASION_CHANCE, 10);
    } else {
        var n: u32 = 0;
        var p: i32 = 0;
        while (p < ds.N_PROVINCES) : (p += 1) {
            if (data_import.get_province(p).get_province_status() != .free) n += 1;
        }
        if (E.dsU8(RISING_CHANCE + n / 5) > E.rng(100)) spawnNative();
    }
    e = 0;
    while (e < ds.N_LAND_ENEMIES) : (e += 1) { // armies regain strength
        var enemy = data_import.get_enemy(e);
        if (!enemy.is_active()) continue;
        const h: i32 = enemy.home;
        const enemy_province = data_import.get_province(h);
        enemy.infantry = @truncate(@min(@as(u32, enemy_province.infantry_max), @as(u32, enemy.infantry) + 100));
        enemy.cavalry = @truncate(@min(@as(u32, enemy_province.cavalry_max), @as(u32, enemy.cavalry) + 20));
        data_import.write_enemy(e, enemy);
    }
    var k: u32 = 0;
    while (k < ds.N_FLEETS - ds.FIRST_ENEMY_FLEET) : (k += 1) { // enemy fleets 3-5 grow; crews -> armies 11-13
        const f: i32 = @intCast(ds.FIRST_ENEMY_FLEET + k);
        var fleet = data_import.get_fleet(f);
        const en: i32 = @intCast(ds.FIRST_FLEET_CREW + k);
        if (fleet.get_status() == .none) continue;
        const t: u32 = E.dsU16(ds.ENEMY_FLEET_TYPE + 2 * k);
        var enemy = data_import.get_enemy(en);
        var cap: u32 = @min(@as(u32, enemy.infantry) + 100, 8000);
        if (fleet.get_ship_number(@intCast(t)) < E.dsU16(ds.ENEMY_FLEET_MAX + 2 * k)) {
            fleet.set_ship_number(@intCast(t), fleet.get_ship_number(@intCast(t)) +% 1);
        }
        const n_ships: u32 = fleet.get_ship_number(@intCast(t));
        const men: u32 = @as(u16, @truncate(n_ships *% E.dsU8(ds.SHIP_CAPACITY + t)));
        cap = @min(cap, men);
        enemy.infantry = @truncate(cap);
        data_import.write_enemy(en, enemy);
        if (n_ships != 0) {
            fleet.men_per_ship = @truncate(cap / n_ships);
        }
        data_import.write_fleet(f, fleet);
    }
}

// ---- games requests (root 0x21A2) and random events (root 0x1E96) ----

/// Rome or a governor may demand games; the chances grow every year.
fn gamesRequests() void {
    if (E.dsU16(ds.GAMES_WANTED_GOV) == 0 and E.rng(100) < s8(E.dsU8(ds.GAMES_CHANCE_ROME))) E.dsW16(ds.GAMES_WANTED_ROME, ds.FLAG_ON);
    if (E.dsU16(ds.GAMES_WANTED_ROME) == 0 and E.rng(100) < s8(E.dsU8(ds.GAMES_CHANCE_GOV))) E.dsW16(ds.GAMES_WANTED_GOV, ds.FLAG_ON);
    E.dsW8(ds.GAMES_CHANCE_ROME, u8of(addCap(s8(E.dsU8(ds.GAMES_CHANCE_ROME)), 5, 100)));
    E.dsW8(ds.GAMES_CHANCE_GOV, u8of(addCap(s8(E.dsU8(ds.GAMES_CHANCE_GOV)), 5, 100)));
    if (E.dsU16(ds.GAMES_WANTED_ROME) != 0) { // Rome wants games
        if (data_import.get_province(ds.ITALIA).get_province_status() == .citizens) E.messageBox(text_import.get_fixed_string(sttx.STR_THE_PEOPLE_OF_ROME_ARE_BORED));
        return;
    }
    if (E.dsU16(ds.GAMES_WANTED_GOV) == 0) return;
    if (E.dsU8(ds.GAMES_GOVERNOR) == 0) { // pick a governor
        var n: i32 = 0;
        var p: i32 = 1;
        while (p < ds.FIRST_SEA) : (p += 1) {
            if (data_import.get_province(p).get_province_status() != .free) n += 1;
        }
        if (n > 0) {
            var r: i32 = s8(u8of(E.rng(n)));
            E.dsW8(ds.GAMES_GOVERNOR, 1);
            p = 1;
            while (p < ds.FIRST_SEA) : (p += 1) {
                if (data_import.get_province(p).get_province_status() == .free) continue;
                if (r == 0) {
                    E.dsW8(ds.GAMES_GOVERNOR, @intCast(p));
                    break;
                }
                r -= 1;
            }
        }
    }
    if (E.dsU8(ds.GAMES_GOVERNOR) != 0) {
        var b: E.Text(200) = .{};
        _ = b.append(text_import.get_fixed_string(sttx.STR_THE_GOVERNOR_OF)).append(provName(s8(E.dsU8(ds.GAMES_GOVERNOR)))).append(text_import.get_fixed_string(sttx.STR_REQUESTS_THAT_GAMES_BE_HELD));
        E.messageBox(b.z());
    } else E.dsW16(ds.GAMES_WANTED_GOV, 0);
}

/// A storm: each Roman fleet at sea loses pct% of its ships (and the men they carried).
fn storm(pct: u32) u32 { // events 0/1: ships lost at sea
    var lost: u32 = 0;
    var f: i32 = 0;
    while (f < ds.N_ROMAN_FLEETS) : (f += 1) {
        var fleet = data_import.get_fleet(f);
        if (fleet.get_status() == .none or fleet.sea >= STORM_SEA_END) continue;
        var left: u32 = 0;
        var t: u8 = 0;
        while (t < ds.N_SHIP_TYPES) : (t += 1) {
            const cnt: u32 = fleet.get_ship_number(t);
            if (cnt == 0) continue;
            var l = cnt * pct / 100;
            if (l == 1) l = 2;
            lost +%= l;
            fleet.set_ship_number(t, @truncate(cnt -% l));
            left +%= @as(u16, @truncate(cnt -% l));
        }
        data_import.write_fleet(f, fleet);
        const i = fleet.legion;
        if (i == ds.NONE) continue;
        var cav: u32 = 0;
        var inf: u32 = 0;
        _ = fleetLoad(f, i, &cav, &inf); // men who no longer fit are lost
        var legion = data_import.get_legion(i);
        legion.cavalry = @truncate(cav);
        legion.infantry = @truncate(inf);
        data_import.write_legion(i, legion);
        if (left != 0) {
            fleet.men_per_ship = @truncate(@as(u32, @as(u16, @truncate(cav *% ds.CAV_SPACE +% inf))) / left);
            data_import.write_fleet(f, fleet);
        }
    }
    return lost;
}

/// The year-end extras: games requests, then a random event with a 20% chance.
fn randomEvent(income: u32) void {
    gamesRequests();
    if (E.dsU16(ds.GAMES_WANTED_ROME) != 0 or E.dsU16(ds.GAMES_WANTED_GOV) != 0 or E.rng(100) >= EVENT_CHANCE) return;
    var ev: u32 = undefined;
    while (true) {
        ev = @intCast(E.rng(N_EVENTS));
        const kind = E.dsU8(EVENTS + 3 * ev);
        if ((kind == 0 and E.dsU16(EVENT_HAPPENED + 2 * ev) == 0) or kind == 1) break;
    }
    E.dsW16(EVENT_HAPPENED + 2 * ev, ds.FLAG_ON); // one-off events happen once
    var b: E.Text(400) = .{};
    if (ev <= EV_STORM_ANCHOR) {
        const lost = storm(@as(u32, if (ev == EV_STORM_AT_SEA) 10 else 0) + @as(u32, @intCast(E.rng(10))));
        if (lost == 0) return;
        _ = b.append(strAt(MSG_STORMS)).append(strAt(if (ev == EV_STORM_AT_SEA) MSG_CAUGHT else MSG_AT_ANCHOR)).d(lost).append(strAt(MSG_SHIPS_LOST));
    } else if (ev == EV_PROMOTION) { // the name of the next rank
        _ = b.append(strAt(EVENT_TEXTS + 2 * ev)).append(strAt(ds.RANK_NAMES + 2 + 2 * @as(u32, E.dsU8(ds.RANK)))).append(text_import.get_fixed_string(sttx.STR_PERIOD));
    } else if (ev == EV_DISEASE) { // plague: always legion 0's location (rng(0))
        var any = false;
        var i: i32 = 0;
        while (i < ds.N_LEGIONS) : (i += 1) {
            if (data_import.get_legion(i).get_type() != .none) any = true;
        }
        if (!any) return;
        const loc = data_import.get_legion(0).location;
        if (loc >= ds.N_LOCATIONS) return; // (in the original legion 0 may not exist)
        i = 0;
        while (i < ds.N_LEGIONS) : (i += 1) {
            var legion = data_import.get_legion(i);
            if (legion.location == loc) {
                const inf = legion.infantry;
                legion.infantry = inf - inf / 10;
                data_import.write_legion(i, legion);
            }
        }
        _ = b.append(strAt(MSG_DISEASE)).append(provName(loc)).append(strAt(MSG_TENTH_MAN));
    } else _ = b.append(strAt(EVENT_TEXTS + 2 * ev));
    prestige(s8(E.dsU8(EVENTS + 1 + 3 * ev)));
    const m = s8(E.dsU8(EVENTS + 2 + 3 * ev));
    var t: u32 = E.dsU16(ds.TALENTS);
    if (m == TALENTS_HALF) {
        t -%= income >> 1;
    } else if (m == TALENTS_ALL) {
        t -%= income;
    } else if (m < 0) {
        t = if (@as(u32, @intCast(-m)) < t) t - @as(u32, @intCast(-m)) else 0;
    } else t += @intCast(m);
    E.dsW16(ds.TALENTS, @truncate(t));
    E.messageBox(b.z());
}

// ---- the year (root 0x09BA) ----

/// The province's loyalty (+0x14) for this year: 16-bit arithmetic as in the original,
/// including its overflows.
fn loyalty(province: ds.province_struct, st: ds.ProvinceStatus, pop: u32, wealth: i32, is_italia: bool) u8 {
    const q: u32 = if (pop != 0) @as(u32, @as(u16, @truncate(50 * @as(u32, province.manpower)))) / pop else 0;
    const tax_part: i16 = @truncate(@divTrunc(@as(i32, @as(i16, @truncate(@as(i32, province.last_tax) * -50))), wealth + 1));
    const l: u16 = u16of(@as(i32, @intCast(q)) + tax_part + 50);
    const pop8: u32 = E.dsU8(ds.POPULARITY);
    const v: i16 = if (is_italia)
        @bitCast(@as(u16, @truncate(@as(u64, @bitCast(@divTrunc(@as(i64, pop8 * l) * E.dsS16(ds.PRESTIGE), 25500))))))
    else
        @bitCast(@as(u16, @truncate((@as(u32, @bitCast(@as(i32, @intCast(pop8)) * @intFromEnum(st))) *% l) / 400)));
    return @intCast(std.math.clamp(v, 1, 99));
}

/// End Turn: the whole year (legions, provinces, revolts, enemies, prestige, rank, events).
pub fn endTurn() void {
    var income: u32 = 0;
    E.dsW8(ds.POPULARITY, u8of(addCap(E.dsU8(ds.POPULARITY), 5, 100)));
    var italia = data_import.get_province(ds.ITALIA);
    if (E.dsU16(ds.GAMES_WANTED_ROME) != 0) { // games demanded and not held
        italia.unrest = @bitCast(u8of(addCap(italia.unrest, 15, 100)));
        data_import.write_province(ds.ITALIA, italia);
    } else if (E.dsU16(ds.GAMES_WANTED_GOV) != 0) {
        var games_province = data_import.get_province(s8(E.dsU8(ds.GAMES_GOVERNOR)));
        games_province.unrest = @bitCast(u8of(addCap(games_province.unrest, 15, 100)));
        data_import.write_province(s8(E.dsU8(ds.GAMES_GOVERNOR)), games_province);
    }
    var i: i32 = 0;
    while (i < ds.N_LEGIONS) : (i += 1) { // legions rest and recruit
        var legion = data_import.get_legion(i);
        if (legion.get_type() == .none) continue;
        legion.set_status(.ready);
        legion.courage = u8of(addCap(legion.courage, 2, 99));
        data_import.write_legion(i, legion);
        if (legion.fleet != ds.NONE) continue;
        const ty: u32 = legion.type;
        legion.infantry = u16of(addCap(@as(i16, @bitCast(legion.infantry)), 100, E.dsS16(ds.LEGION_MAX_INF + 2 * ty)));
        if (legion.get_type() != .infantry) {
            legion.cavalry = u16of(addCap(@as(i16, @bitCast(legion.cavalry)), 10, E.dsS16(ds.LEGION_MAX_CAV + 2 * ty)));
        }
        data_import.write_legion(i, legion);
    }
    var f: i32 = 0;
    while (f < ds.N_ROMAN_FLEETS) : (f += 1) {
        var f_fleet = data_import.get_fleet(f);
        if (f_fleet.get_status() != .none) {
            f_fleet.set_status(.ready);
        }
        data_import.write_fleet(f, f_fleet);
    }

    var p: i32 = 0;
    while (p < ds.FIRST_SEA) : (p += 1) {
        var province = data_import.get_province(p);
        var st = province.get_province_status();
        province.years +%= 1;

        if (st == .free or p == 0) { // native army regrows
            province.native_infantry = u16of(addCap(@as(i16, @bitCast(province.native_infantry)), 100, @as(i16, @bitCast(province.infantry_max))));
            province.native_cavalry = u16of(addCap(@as(i16, @bitCast(province.native_cavalry)), 25, @as(i16, @bitCast(province.cavalry_max))));
        }
        data_import.write_province(p, province);
        if (st == .free) continue;
        const pop: u32 = province.population;
        const grow: u32 = @max(pop / 40, 50);
        province.manpower = u16of(addCap(@as(i16, @bitCast(province.manpower)), @intCast(grow), @as(i16, @bitCast(@as(u16, @truncate(pop))))));
        const wealth: i32 = (@as(i32, province.prosperity) * @intFromEnum(st)) >> 2;
        var unrest: i32 = province.unrest;
        var tax: i32 = -1;
        switch (province.get_tribute()) { // tribute policy
            .none => {
                tax = 0;
                unrest = subFloor(unrest, 10, 0);
            },
            .quarter => {
                tax = wealth >> 2;
                unrest = subFloor(unrest, 5, 0);
            },
            .half => {
                tax = @divTrunc(wealth, 2);
                unrest = addCap(unrest, 5, 100);
            },
            .three_quarters => {
                tax = @divTrunc(wealth * 3, 4);
                unrest = addCap(unrest, 10, 100);
            },
            .all => {
                tax = wealth;
                unrest = addCap(unrest, 20, 100);
            },
            _ => {},
        }
        if (tax >= 0) province.last_tax = u8of(tax);
        if (province.tribute_max < province.tribute) { // policy above the allowed level
            const pp = E.dsU8(ds.POPULARITY);
            E.dsW8(ds.POPULARITY, if (pp < 15) 0 else pp - 15);
            // (the original also adds 30 to unrest here, but overwrites it right after)
        }
        unrest = s8(u8of(unrest));
        province.unrest = @bitCast(u8of(@max(unrest, 1)));
        province.wealth = u8of(wealth);
        province.loyalty = @bitCast(loyalty(province, st, pop, wealth, p == ds.ITALIA));
        data_import.write_province(p, province);
        revolt(p);
        province = data_import.get_province(p); // revolt may have changed it
        st = province.get_province_status();
        if (st == .free or data_import.get_province(ds.ITALIA).get_province_status() == .free) continue;
        income += province.last_tax;
        if (u8of(25 * @as(i32, @intFromEnum(st))) < E.dsU8(ds.POPULARITY) and province.years > 5 and province.get_morale() >= ds.MORALE_RESTLESS) {
            province.years = 0; // promotion: occupied -> ally -> ...
            data_import.write_province(p, province);
            if (@intFromEnum(st) >= @intFromEnum(MAX_STATUS)) {
                province.set_province_status(MAX_STATUS);
            } else {
                province.set_province_status(@enumFromInt(@intFromEnum(st) + 1));
                prestige(1);
            }
        }
        data_import.write_province(p, province);
    }
    enemiesTurn();
    if (E.dsU8(ds.POPULARITY) > 75) prestige(1);
    rankUpdate();
    E.dsW16(ds.TURNS, E.dsU16(ds.TURNS) +% 1);
    E.mapDraw();
    E.dsW16(ds.TALENTS, @truncate(E.dsU16(ds.TALENTS) +% income));
    // 32-bit tribute total; the original indexes province 27 here (one past the table)
    var tot: u32 = E.dsU16(ds.TRIBUTE_TOTAL) | @as(u32, E.dsU16(ds.TRIBUTE_TOTAL + 2)) << 16;
    tot +%= data_import.get_province(p).last_tax;
    E.dsW16(ds.TRIBUTE_TOTAL, @truncate(tot));
    E.dsW16(ds.TRIBUTE_TOTAL + 2, @truncate(tot >> 16));
    if (E.dsU16(ds.TURNS) > 4) randomEvent(income);
}

/// Checks after every action in the main loop (root 0x096E-0x09A4). Returns 1 when the game
/// ends.
pub fn gameOverCheck() bool {
    var any = false;
    var p: i32 = 0;
    while (p < ds.N_PROVINCES) : (p += 1) {
        if (data_import.get_province(p).get_province_status() != .free) any = true;
    }
    if (!any) {
        E.messageBox(text_import.get_fixed_string(sttx.STR_SIC_TRANSIT_GLORIA_MUNDI));
        return true;
    }
    if (E.dsU8(ds.RANK) == RANK_CAESAR) { // ovl4 0xDF88: end summary
        E.endSummary();
        return true;
    }
    return false;
}
