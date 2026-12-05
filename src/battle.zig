//! The land battle: port of overlay 2 (entry ovl2 0xDF54). A real-time fight
//! on a 48x48 grid drawn in isometric projection. Units (cohorts, cavalry, elephants and the two
//! generals) follow up to three orders from the chosen tactic, then seek the nearest enemy;
//! combat, casualties, morale and routing as in the original.

const std = @import("std");
const E = @import("engine.zig");
const ds = @import("ds.zig");
const C = @import("constants.zig");
const sys = @import("sys.zig");
const text_import = @import("text.zig");
const sttx = @import("translations/static.zig");
const G = E.gfx_vars;
const data_import = @import("data.zig");

const GRID = 48;
const ORD_NONE = 0x80; // empty order
const ORD_STEPS = 0x3F; // order: direction << ORD_DIR | steps
const ORD_DIR = 6;
const ORD_DIR_MASK = 0xC0;
const CAV_PER_UNIT = 150; // men per unit when an army is split into units
const INF_PER_UNIT = 500;
const ELEPH_PER_UNIT = 20;
const ISO_X0 = 0xA4; // isometric projection of grid (0, 0)
const ISO_Y0 = 0x4A;
const ORD_CHARGE = 0x4B; // elephants charge
const ELEPHANT_SLOT = 0xFE; // placement slot of the elephants
const CELL_BLOCKED = 0xFE; // grid cell outside the field
const CELL_HIT = 0xFF; // collide(): another unit is in the way
const TURN_PENDING = 0xFFFF;
const FIELD_END = 0x2C; // rows 1 and FIELD_END: a unit leaving the field
const MAX_DRAWS = 64;
const ENEMY_FRAMES = 0xBF; // enemy sprites follow the Roman ones
const N_SETS = 6;
const TACTICS_SIZE = 629; // bytes of tactics.lzw
const FANFARE_TICKS = 0x1B0;
const FRAME_TICKS = 12; // about 6 frames a second
const COHORT_MAX = 500; // most men in a Roman cohort
const MAX_UNITS = 256; // unit numbers are grid cell values (below CELL_BLOCKED)
// tables in DGROUP (ovl2)
const UNIT_W = 0x6AE8; // u8 by unit type: footprint
const UNIT_H = 0x6AEC;
const ATTACK_FACTOR = 0x6AF0; // u8 [attacker type][target type][facing difference]
const MEN_PER_ROLL = 0x6B14; // u8 by type
const MELEE_CHANCE = 0x6B18; // rows by units left: by morale / 25
const ANIM_FIRST = 0x6B28; // u16 first frame per animation
const ANIM_LEN = 0x6BD0; // u8 frames per animation
const ANIM_INDEX = 0x6C24; // u8 [action][type][direction]
const ANIM_SEQ = 0x6DA6; // u16 frame sequence per animation (0xFF = use the counter)
const ANIM_OFFSETS = 0x719C; // u16 per animation: frame position offsets
const UNIT_ANIM = 0x7244; // u8 [type][side]
const NEXT_ACTION = 0x724C; // u8 action that follows each action
const COLOUR_MAP = 0x7252; // 16 bytes: nibble remap for enemy sprite sets
const ENEMY_COLOUR = 0x7256; // COLOUR_MAP[4]: the enemy colour
const PEOPLE_COLOUR = 0x7262; // u8 per province
const SPRITE_SETS = 0x727E; // 10 bytes per set: u16 first frame, +4 name, +8 enemy set
const N_SPRITE_SETS = 7;
const M_FORMATION = 0x73B6; // "Choose Formation"
const M_TACTIC = 0x73C8; // "Choose Tactic"
const ELEPHANT_X = 0x73DA; // u8 x 6 per formation: where the enemy elephants stand
const ELEPHANT_Y = 0x73F8; // u8 per formation
const ENEMY_UNITS = 0x73FE; // u16
const ROMAN_UNITS = 0x7400; // u16
const MEN_PER_COHORT = 0x7402; // u16 by difficulty
const STEP_DX = 0x740A; // s8 [old facing][facing]
const STEP_DY = 0x741A;
const BUTTONS = 0x748E; // 4 rects {x0,y0,x1,y1}
const BUTTON_LABELS = 0x74AE; // string pointers
const RELEASE_WORD = 0x74B6; // string pointers: "Release", " The Legion!", " Cohort"
const THE_LEGION_WORD = 0x74B8;
const COHORT_WORD = 0x74BA;
const NEAR_DX = 0x74BC; // s8 dx, dy x 12: cells around a click
const NEAR_DY = 0x74BD;
const UNIT_TYPE_WORDS = 0x753C; // string pointers: " Cavalry", ...
const GENERAL_WORD = 0x7542;
const MORALE_COLOURS = 0x7544; // u16 text colour by morale / 25
const FORMATIONS = 0x76EC; // u16 per formation: placement data
const TACTICS = 0x76F6; // 10 bytes per (formation * 5 + tactic)
const ENEMY_FORMATION_PCT = 0x77F0;
const ENEMY_TACTIC_PCT = 0x7986;
const DEFEAT_TEXT = 0x7AD4; // string pointers for the report
const VICTORY_TEXT = 0x7AD6;
const VICTORY_TITLE = 0x7AD8;
const DEFEAT_TITLE = 0x7ADA;
const SONG_INTRO = 0xC2A6; // u8 song numbers chosen for this battle
const SONG_BATTLE = 0xC2A7;

/// The kinds of units (the order of the game's tables by type).
const UnitType = enum(u8) { cavalry, elephants, infantry, general };
const UnitState = enum(u8) { init, normal, melee, rout, gone };
const A_DIE = 4; // the death animation

/// An 18-byte unit record at [DS:0xC292].
const Unit = struct {
    men: i16 = 0, // +0
    x: i8 = 0, // +2, +3 grid position
    y: i8 = 0,
    turn: u16 = 0, // +4 facing change pending
    ord: [3]u8 = .{ 0, 0, 0 }, // +6..+8: dir << 6 | steps, 0x80 = none
    anim: u8 = 0, // +9
    type: UnitType = .cavalry, // +0x0A
    side: u8 = 0, // +0x0B
    morale: i8 = 0, // +0x0C
    state: UnitState = .init, // +0x0D
    facing: u8 = 0, // +0x0E
    frame: u8 = 0, // +0x0F
    act: u8 = 0, // +0x10 action (low nibble)
    next: u8 = 0, // +0x11
};

var U: [MAX_UNITS]Unit = @splat(.{}); // DS:0xC292
var S: [MAX_UNITS]i16 = @splat(0); // DS:0xC296 strength at the start of the frame
var N: i32 = 0; // DS:0xC294 units + 1
var Gr: [GRID * GRID]u8 = @splat(0); // DS:0xC2AE
var s_general: i32 = 0; // DS:0xC298 Roman general's unit
var s_cmd: i32 = 0; // DS:0xC28C commander
var s_eleph_panic = [2]bool{ false, false }; // DS:0xC28E
var s_moved = [2]i32{ 0, 0 }; // DS:0xC2B0
var s_idle = [2]i32{ 0, 0 }; // DS:0xAA4E
var s_end: i32 = 0; // DS:0xAA4C
var s_next_unit: i32 = 0; // DS:0xAA4A
var s_terrain: u8 = 0; // DS:0xA926
var s_efor: u8 = 0; // DS:0xC2A9 .. 0xC2AD
var s_pfor: u8 = 0;
var s_etac: u8 = 0;
var s_ptac: u8 = 0;
var s_aggressive: u8 = 0;
var s_tactics: ?[]u8 = null; // DS:0x76EA tactics.lzw
var s_field: [E.SCR_W * E.SCR_H]u8 = @splat(0); // battlefield background
var s_frame: [E.SCR_W * E.SCR_H]u8 = @splat(0);
var s_sets: [N_SPRITE_SETS]E.SpriteSet = @splat(.{}); // table DS:0x727E

/// The enemy army, DS:0xC29A.. (copy of enemy record +2..+0x0D).
const Army = struct { home: u16 = 0, cav: u16 = 0, inf: u16 = 0, active: u16 = 0, eleph: u8 = 0, aggr: u8 = 0, courage: u8 = 0, pad: u8 = 0 };
var A: Army = .{};

fn unit(i: i32) *Unit {
    return &U[@intCast(i)];
}
/// Footprint of a unit type in grid cells: W width, H height.
fn W(t: UnitType) i32 {
    return E.dsU8(UNIT_W + @as(u32, @intFromEnum(t)));
}
fn H(t: UnitType) i32 {
    return E.dsU8(UNIT_H + @as(u32, @intFromEnum(t)));
}
/// The grid cell at (x, y); CELL_BLOCKED outside the field.
fn cell(x: i32, y: i32) u8 {
    return if (x < 0 or y < 0 or x >= GRID or y >= GRID) CELL_BLOCKED else Gr[@intCast(x * GRID + y)];
}
/// An int truncated to the original's 8 bits.
fn b8(v: i32) u8 {
    return @truncate(@as(u32, @bitCast(v)));
}
fn s8of(v: i32) i8 {
    return @bitCast(b8(v));
}
/// A signed DGROUP byte.
fn dsS8(a: u32) i32 {
    return @as(i8, @bitCast(E.dsU8(a)));
}
fn iabs(v: i32) i32 {
    return @intCast(@abs(v));
}

// ---- grid ----

/// A unit's footprint in grid cells, width and height swapped for some facings.
fn extent(u: *const Unit, swap_on_odd: bool, ex: *i32, ey: *i32) void {
    const w = W(u.type);
    const h = H(u.type);
    const odd = u.facing == 1 or u.facing == 3;
    if (odd == swap_on_odd) {
        ex.* = h;
        ey.* = w;
    } else {
        ex.* = w;
        ey.* = h;
    }
}

/// Clears a unit's cells in the battle grid.
fn gridRemove(i: i32) void { // 0xCB6C
    var ex: i32 = 0;
    var ey: i32 = 0;
    extent(unit(i), false, &ex, &ey);
    var a: i32 = 0;
    while (a < ex) : (a += 1) {
        var b: i32 = 0;
        while (b < ey) : (b += 1) {
            const x = unit(i).x + a;
            const y = unit(i).y + b;
            if (x >= 0 and y >= 0 and x < GRID and y < GRID and Gr[@intCast(x * GRID + y)] == i) Gr[@intCast(x * GRID + y)] = 0;
        }
    }
}

/// Marks a unit's cells in the battle grid (unless it has left the field).
fn gridPlace(i: i32) void { // 0xCA85
    if (unit(i).state == .gone) return;
    var ex: i32 = 0;
    var ey: i32 = 0;
    extent(unit(i), false, &ex, &ey);
    var a: i32 = 0;
    while (a < ex) : (a += 1) {
        var b: i32 = 0;
        while (b < ey) : (b += 1) {
            const x = unit(i).x + a;
            const y = unit(i).y + b;
            if (x < 0 or y < 0 or x >= GRID or y >= GRID) continue;
            const g = &Gr[@intCast(x * GRID + y)];
            if (g.* == 0) g.* = b8(i);
            if (g.* == CELL_BLOCKED) {
                unit(i).state = .gone;
                gridRemove(i);
                return;
            }
        }
    }
}

/// What blocks a unit's next position: 0 free, CELL_BLOCKED the edge, CELL_HIT another unit.
fn collide(i: i32, enemies_only: bool) i32 { // 0xC817 / 0xC8C0
    var ex: i32 = 0;
    var ey: i32 = 0;
    var r: i32 = 0;
    extent(unit(i), true, &ex, &ey);
    var a: i32 = 0;
    while (a < ex) : (a += 1) {
        var b: i32 = 0;
        while (b < ey) : (b += 1) {
            const cl = cell(unit(i).x + a, unit(i).y + b);
            if (cl == CELL_BLOCKED) {
                r = CELL_BLOCKED;
            } else if (cl != 0 and cl != i and (!enemies_only or U[cl].side != unit(i).side)) r = CELL_HIT;
        }
    }
    return r;
}

/// Collects the grid cells just ahead of a unit in direction dir.
fn front(i: i32, dir: i32, out: *[4]u8) void { // 0xC978
    const u = unit(i);
    const w = W(u.type);
    const h = H(u.type);
    const x: i32 = u.x;
    const y: i32 = u.y;
    var k: i32 = 0;
    while (k < w) : (k += 1) {
        out[@intCast(k)] = switch (dir) {
            0 => cell(x + h, y + k),
            1 => cell(x + k, y + h),
            2 => cell(x - 1, y + k),
            else => cell(x + k, y - 1),
        };
    }
}

/// True if a front cell holds a unit (of either side).
fn isUnit(v: u8) bool {
    return v != 0 and v < CELL_BLOCKED;
}

// ---- orders ----

/// Sets the action that follows the current one (unless the unit is dying).
fn setNext(i: i32, a: i32) void { // 0xB955
    if (unit(i).next != A_DIE) unit(i).next = b8(a);
}

/// A unit's morale, raised by the general's charisma when he is near (and alive).
fn effMorale(i: i32) i32 { // 0xB7EE
    const m: i32 = unit(i).morale;
    const commander = data_import.get_commander(s_cmd);
    if (commander.get_commander_status() == .serving and unit(i).side == 0) {
        const d = iabs(@as(i32, unit(s_general).x) - unit(i).x);
        const e = iabs(@as(i32, unit(s_general).y) - unit(i).y);
        const b = @max(commander.charisma - e - d, 0);
        return b8(m + b);
    }
    return b8(m);
}

/// Makes a unit flee towards its own edge of the field.
fn rout(i: i32) void { // 0xD0BE
    const u = unit(i);
    if (u.state == .gone) return;
    const dir: i32 = if (u.side == 1) 3 else 1;
    const n: i32 = if (u.side == 1) u.y else FIELD_END - @as(i32, u.y);
    u.ord[0] = b8(dir << ORD_DIR | (n & ORD_STEPS));
    if (u.facing != dir) u.turn = TURN_PENDING;
}

/// Points a unit at the nearest enemy unit.
fn seek(i: i32) void { // 0xB613
    const u = unit(i);
    var best: i32 = 0;
    var bd: u32 = 0xFFFF;
    var j: i32 = 1;
    while (j < N) : (j += 1) {
        const v = unit(j);
        if (v.side == u.side or v.state == .gone or v.state == .rout) continue;
        const dx = @as(i32, u.y) - v.y;
        const dy = @as(i32, u.x) - v.x;
        const d: u32 = (@as(u32, @as(u16, @truncate(@as(u32, @bitCast(dx * dx))))) + @as(u16, @truncate(@as(u32, @bitCast(dy * dy))))) & 0xFFFF;
        if (d < bd or (d == bd and v.type == .general)) {
            best = j;
            bd = d;
        }
    }
    if (best == 0) {
        u.ord[0] = ORD_NONE;
        return;
    }
    const dx = @as(i32, u.x) - unit(best).x;
    const dy = @as(i32, u.y) - unit(best).y;
    var o1 = b8(@as(i32, if (dx > 0) 2 else 0) << ORD_DIR | @divTrunc(iabs(dx) + 1, 2));
    var o2 = b8(@as(i32, if (dy > 0) 3 else 1) << ORD_DIR | @divTrunc(iabs(dy) + 1, 2));
    if (dy > dx) std.mem.swap(u8, &o1, &o2);
    if (o1 & ORD_STEPS != 0) {
        u.ord[0] = o1;
        var f = [4]u8{ 0, 0, 0, 0 };
        front(i, o1 >> ORD_DIR, &f);
        for (f[0..2]) |v| { // a friend in the way: take the other axis
            if (isUnit(v) and U[v].side == u.side) u.ord[0] = o2;
        }
    } else u.ord[0] = o2;
    u.turn = TURN_PENDING;
}

/// Drops the first order; the others move up.
fn shiftOrders(u: *Unit) void {
    u.ord[0] = u.ord[1];
    u.ord[1] = u.ord[2];
    u.ord[2] = ORD_NONE;
}

/// Moves a unit one step along its current order; -1 if it moved.
fn move(i: i32) i32 { // 0xCDF7
    const u = unit(i);
    if (u.men == 0 or u.state == .gone or u.act == A_DIE or (u.act & 0xF) == 2) return 0;
    const o = u.ord[0];
    var n: i32 = o & ORD_STEPS;
    var moved: i32 = 0;
    if (o == ORD_NONE or n == 0) {
        if (u.state == .melee) {
            seek(i);
            return -1;
        }
        return 0;
    }
    const sx = u.x;
    const sy = u.y;
    gridRemove(i);
    var d: i32 = (o >> ORD_DIR) & 3;
    switch (d) {
        0 => u.x +%= 1,
        1 => u.y +%= 1,
        2 => u.x -%= 1,
        else => u.y -%= 1,
    }
    n -= 1;
    setNext(i, 1);
    if (u.state == .rout and u.type != .elephants) {
        if (collide(i, true) == CELL_HIT) {
            n += 1;
            u.x = sx;
            u.y = sy;
            setNext(i, 0);
            moved = 0;
        } else moved = -1;
    } else if (collide(i, false) != CELL_HIT) {
        moved = -1;
    } else { // blocked by a unit
        n += 1;
        u.x = sx;
        u.y = sy;
        var f = [4]u8{ 0, 0, 0, 0 };
        var enemy = false;
        front(i, u.facing, &f);
        for (f[0..2]) |v| {
            if (isUnit(v) and U[v].side != u.side) enemy = true;
        }
        setNext(i, 0);
        moved = 0;
        if (!enemy and u.state == .melee) {
            u.ord[0] = ORD_NONE;
            seek(i);
            d = (u.ord[0] >> ORD_DIR) & 3;
            n = u.ord[0] & ORD_STEPS;
        }
    }
    if (n != 0) {
        u.ord[0] = b8(d << ORD_DIR | n);
    } else {
        u.turn = TURN_PENDING;
        if (u.state == .melee) {
            seek(i);
            moved = -1;
        } else shiftOrders(u);
    }
    gridPlace(i);
    if (u.y == 1 or u.y == FIELD_END) { // left the field
        u.state = .gone;
        gridRemove(i);
    }
    s_moved[u.side] = moved;
    return moved;
}

/// Turns a unit towards the direction of its next order.
fn turn(i: i32) void { // 0xCCAC
    const u = unit(i);
    if (u.ord[0] & ORD_STEPS == 0) {
        u.turn = 0;
        return;
    }
    gridRemove(i);
    const old: i32 = u.facing;
    const dir: i32 = (u.ord[0] >> ORD_DIR) & 3;
    if (dir == old) {
        u.turn = 0;
    } else if (u.type == .infantry) {
        u.turn = 0;
        u.facing = b8(dir);
        setNext(i, 0);
    } else {
        const sx = u.x;
        const sy = u.y;
        u.facing = b8(if (iabs(dir - old) == 2) @divTrunc(dir + old, 2) else dir);
        if (u.type == .elephants or u.type == .general) {
            const k: u32 = @intCast(old * 4 + u.facing);
            u.x = s8of(@as(i32, u.x) + dsS8(STEP_DX + k));
            u.y = s8of(@as(i32, u.y) + dsS8(STEP_DY + k));
        }
        if (collide(i, false) == CELL_HIT) {
            u.x = sx;
            u.y = sy;
            u.facing = b8(old);
            setNext(i, 0);
        } else {
            if (u.facing == dir) u.turn = 0;
            setNext(i, old << 4 | 2);
        }
    }
    gridPlace(i);
}

/// A panicking elephant charges in a random direction, trampling whoever is there.
fn elephantRampage(i: i32) void { // 0xD042
    const u = unit(i);
    if (u.men == 0) return;
    const old: i32 = u.facing;
    gridRemove(i);
    const dir = if (E.rng(3) != 0) old else E.rng(4);
    if (dir != old) u.turn = TURN_PENDING;
    u.ord[1] = b8(dir << ORD_DIR | 2);
    gridPlace(i);
}

// ---- combat ----

/// The general has fallen: every unit of his side loses morale.
fn generalFalls(side: u8) void { // 0xB515
    var j: i32 = 1;
    while (j < N) : (j += 1) {
        const v = unit(j);
        if (v.side != side or v.state == .gone) continue;
        v.morale = s8of(@max(@as(i32, v.morale) - 15, 0));
        if (v.morale < E.rng(100)) {
            v.state = .rout;
            rout(j);
        }
    }
}

/// Damage of attacker a against target t (unit types, facing, difficulty).
fn damage(a: *const Unit, t: *const Unit) i32 { // 0xB349
    var f: i32 = E.dsU8(ATTACK_FACTOR + (@as(u32, @intFromEnum(a.type)) * 3 + @intFromEnum(t.type)) * 4 + ((@as(u32, a.facing) -% t.facing) & 3));
    switch (E.difficulty(.land)) {
        0 => if (t.side == 0) {
            f = b8(@divTrunc(3 * f, 2));
        },
        2 => if (t.side == 1) {
            f = b8(@divTrunc(5 * f, 4));
        },
        3 => if (t.side == 1) {
            f = b8(@divTrunc(3 * f, 2));
        },
        else => {},
    }
    const per: i32 = if (f != 0) @divTrunc(0x40, f) else 0x40;
    const rolls = @divTrunc(@as(i32, a.men), E.dsU8(MEN_PER_ROLL + @as(u32, @intFromEnum(a.type)))) + 1;
    var d: i32 = 0;
    var k: i32 = 0;
    while (k < rolls) : (k += 1) d += E.rng(per + 1);
    if (t.type != .elephants and d < 1) d = 1;
    return d;
}

/// A unit attacks the enemies in front of it.
fn fight(i: i32) void { // 0xB110
    const u = unit(i);
    if (u.men == 0) return;
    if ((u.type != .elephants and u.state == .rout) or u.state == .gone) return;
    var f = [4]u8{ 0, 0, 0, 0 };
    front(i, u.facing, &f);
    var k: i32 = 0;
    while (k < W(u.type)) : (k += 1) {
        const v: i32 = f[@intCast(k)];
        if (v == 0 or v >= CELL_BLOCKED) continue;
        const t = unit(v);
        if (t.side == u.side and u.type != .elephants) continue;
        setNext(i, 3);
        if (u.type == .elephants and s_eleph_panic[u.side]) { // never true in practice
            const m = @max(effMorale(v) - 25, 0);
            if (E.rng(100) > m) {
                t.state = .rout;
                rout(v);
            }
        }
        if (t.act == 0 and (u.state != .rout and u.state != .gone)) { // the attacked unit turns to face
            const d: i32 = (@as(i32, u.facing) + 2) & 3;
            if (t.facing != d) {
                t.turn = TURN_PENDING;
                t.ord[0] = b8(d << ORD_DIR | 1);
            }
        }
        var s: i32 = S[@intCast(v)];
        if (t.type == .general) {
            t.men -%= 1;
            if (t.men == 0) {
                setNext(v, A_DIE);
                generalFalls(t.side);
                if (t.side == 0) {
                    var commander = data_import.get_commander(s_cmd);
                    commander.set_commander_status(.dead);
                    data_import.write_commander(s_cmd, commander);
                }
            }
        } else {
            s -= if (u.type == .general) 0 else damage(u, t);
            if (s < 0) s = 0;
        }
        S[@intCast(v)] = @truncate(s);
    }
}

/// Removes the dead: units without men leave the field; morale drops for the rest.
fn casualties() void { // 0xB435
    var i: i32 = 1;
    while (i < N) : (i += 1) {
        const u = unit(i);
        if (u.men == 0 or u.type == .general) continue;
        const loss: i32 = @as(i32, u.men) - S[@intCast(i)];
        if (@as(i16, @truncate(loss << 4)) > u.men) {
            const m: i8 = s8of(@as(i32, u.morale) - b8(@divTrunc(loss, 2)));
            u.morale = @max(m, 0);
            if (u.morale < 50 and E.rng(100) > 2 * effMorale(i)) {
                u.state = .rout;
                rout(i);
            }
        } else if (u.type == .elephants and loss != 0 and E.rng(100) > 75) {
            u.state = .rout;
            rout(i);
        }
        u.men = S[@intCast(i)];
        if (u.men == 0) setNext(i, A_DIE);
    }
}

/// The enemy's orders for one unit: hold or advance according to its tactic.
fn enemyAi(i: i32, frame: i32) void { // 0xB57C
    if (frame <= 15) return;
    var alive: i32 = 0;
    var j: i32 = 1;
    while (j < N) : (j += 1) {
        if (unit(j).state != .gone) alive += 1;
    }
    alive = @min(alive, 13);
    const row: u32 = MELEE_CHANCE +% (@as(u32, @bitCast(alive - 1)) & 0xFC);
    if (unit(i).state != .normal) return;
    const r = E.rng(100);
    const chance: u16 = @truncate(@as(u32, @bitCast(@as(i32, A.aggr) - E.dsU8(row + @as(u32, @intCast(@divTrunc(@as(i32, unit(i).morale), 25)))))));
    if (chance < r) unit(i).state = .melee;
}

// ---- animation and drawing ----

const Draw = struct { pos: u16 = 0, idx: u16 = 0, frame: u8 = 0, anim: u8 = 0 };
var s_draw: [MAX_DRAWS]Draw = @splat(.{}); // DS:0xA92A
var s_ndraw: usize = 0; // DS:0xA928

/// Advances a unit's animation; a unit whose death animation ended leaves the field.
fn animate(i: i32) void { // 0xB878
    const u = unit(i);
    if (u.act == A_DIE) {
        u.state = .gone;
        gridRemove(i);
        return;
    }
    const a: u32 = u.next & 0xF;
    const d: u32 = if (a == 2) (u.next & 0x30) >> 4 else u.facing;
    var ix: i32 = E.dsU8(ANIM_INDEX + (a * 4 + @intFromEnum(u.type)) * 4 + d);
    if (a == 2 and (u.facing == 2 or u.facing == 1)) ix += 1;
    u.anim = b8(ix);
    u.act = u.next;
    u.next = E.dsU8(NEXT_ACTION + @as(u32, u.next & 0xF));
}

/// Queues a unit's sprite for drawing (sorted by depth later).
fn addDraw(i: i32, advance: bool) void { // 0xB97D
    const u = unit(i);
    if (u.state == .gone or s_ndraw >= MAX_DRAWS) return;
    const seq: u32 = E.dsU16(ANIM_SEQ + 2 * @as(u32, u.anim));
    const f: u32 = if (E.dsU8(seq) == 0xFF) u.frame else E.dsU8(seq + u.frame);
    const e = &s_draw[s_ndraw];
    s_ndraw += 1;
    e.pos = @as(u16, @as(u8, @bitCast(u.y))) << 8 | @as(u16, @bitCast(@as(i16, u.x)));
    e.idx = @truncate(f + E.dsU16(ANIM_FIRST + 2 * @as(u32, u.anim)) + @as(u32, if (u.side == 1) ENEMY_FRAMES else 0));
    e.frame = u.frame;
    e.anim = u.anim;
    if (advance) {
        u.frame +%= 1;
        if (u.frame >= E.dsU8(ANIM_LEN + @as(u32, u.anim))) u.frame = 0;
    }
}

/// Isometric projection: grid (x, y) to screen coordinates.
fn toScreen(x: i32, y: i32, sx: *i32, sy: *i32) void { // 0xC7E0
    sx.* = (x - y) * 8 + ISO_X0;
    sy.* = (x + y) * 4 - ISO_Y0;
}

/// Sort order of the draws: back to front by the position word (as a signed number).
fn byPos(_: void, a: Draw, b: Draw) bool { // 0xBD97
    return @as(i16, @bitCast(a.pos)) < @as(i16, @bitCast(b.pos));
}

/// Draws the queued unit sprites back to front.
fn drawUnits() void { // 0xBA7F + 0xBAA2
    std.sort.insertion(Draw, s_draw[0..s_ndraw], {}, byPos); // stable, like the C library's merge sort
    for (s_draw[0..s_ndraw]) |e| {
        var sx: i32 = 0;
        var sy: i32 = 0;
        toScreen(@as(i8, @bitCast(@as(u8, @truncate(e.pos)))), @as(i8, @bitCast(@as(u8, @truncate(e.pos >> 8)))), &sx, &sy);
        var set: u32 = 0;
        while (set < N_SETS and E.dsU16(SPRITE_SETS + 10 * set) > e.idx) set += 1;
        const local = @as(i32, e.idx) - E.dsU16(SPRITE_SETS + 10 * set);
        if (local < 0 or local >= s_sets[set].count()) continue;
        const offs: u32 = E.dsU16(ANIM_OFFSETS + 2 * @as(u32, e.anim));
        E.gfxDrawPic(&s_sets[set].frames[@intCast(local)], sx + dsS8(offs + 2 * @as(u32, e.frame)), sy + dsS8(offs + 2 * @as(u32, e.frame) + 1) - 4);
    }
}

/// Draws one battle frame: the field, then the units, then presents it.
fn render() void { // 0xBBAE background, draw, 0x68AB flip
    s_frame = s_field;
    const old = G.g_dst;
    G.g_dst = &s_frame;
    drawUnits();
    G.g_dst = old;
    G.g_fb = s_frame;
}

/// Queues and draws all units still on the field.
fn drawAll() void { // 0xBB7D
    s_ndraw = 0;
    var i: i32 = 1;
    while (i < N) : (i += 1) {
        if (unit(i).state != .gone) addDraw(i, false);
    }
    render();
}

// ---- setting up ----

/// Marks a grid cell as outside the field.
fn block(x: i32, y: i32) void { // 0xC14E
    if (x >= 0 and x < GRID and y >= 0 and y < GRID) Gr[@intCast(x * GRID + y)] = CELL_BLOCKED;
}

/// Draws a picture of the archive into the current target.
fn drawCbm(a: *const E.Archive, name: []const u8) void {
    var p: E.PicFile = undefined;
    if (E.picLoad(&p, a, name)) {
        E.gfxDrawPic(&p.pic, 0, 0);
        E.picFree(&p);
    }
}

/// Loads the battlefield picture for a province's terrain and the unit sprite sets.
fn loadField(loc: i32) bool { // 0xBBC7
    var a: E.Archive = undefined;
    s_terrain = data_import.get_province(loc).terrain;
    if (!E.arcOpen(&a, "BATL")) return false;
    @memset(&s_field, 0);
    const old = G.g_dst;
    G.g_dst = &s_field;
    if (s_terrain == 1) {
        drawCbm(&a, "desert.cbm");
    } else {
        drawCbm(&a, "battlenw.cbm");
        drawCbm(&a, "water.cbm");
    }
    G.g_dst = old;
    const barb = (loc >= 11 and loc <= 14) or (loc >= 23 and loc <= 26); // northern peoples
    E.dsW8(ENEMY_COLOUR, E.dsU8(PEOPLE_COLOUR + @as(u32, A.home))); // their colour
    var map: [16]u8 = undefined;
    @memcpy(&map, E.dsPtr(COLOUR_MAP)[0..16]);
    var ok = true;
    for (&s_sets, 0..) |*set, si| {
        const s: u32 = @intCast(si);
        var name: E.Text(8) = .{};
        _ = name.append(E.dsStr(SPRITE_SETS + 10 * s + 4));
        if (barb and (s == 1 or s == 3)) name.buf[0] = 'b';
        if (!E.spritesLoad(set, &a, name.z())) ok = false;
        if (E.dsU16(SPRITE_SETS + 10 * s + 8) != 0) { // enemy sets: nibble 4 -> their colour
            for (0..set.frames.len) |k| {
                const f = &set.frames[k];
                f.key = map[f.key & 0xF];
                const px = @constCast(f.pix.?);
                for (0..@as(usize, f.bpr) * f.h) |n| px[n] = map[px[n] >> 4] << 4 | map[px[n] & 0xF];
            }
        }
    }
    E.dsW8(ENEMY_COLOUR, 1);
    E.arcClose(&a);
    E.dsW8(SONG_INTRO, if (barb) 9 else 11); // intro and battle songs
    E.dsW8(SONG_BATTLE, if (barb) 10 else 12);
    return ok;
}

/// Splits an army into units of `per` men each and adds them to one side.
fn makeUnits(atotal: i32, per: i32, t: UnitType, facing: u8, side: u8, courage: i32) void { // 0xC61C
    var total = atotal;
    while (total > 0) {
        const u = unit(s_next_unit);
        u.* = .{
            .side = side,
            .type = t,
            .facing = facing,
            .turn = TURN_PENDING,
            .men = @truncate(@min(per, total)),
            .morale = s8of(courage),
            .anim = E.dsU8(UNIT_ANIM + @as(u32, @intFromEnum(t)) * 2 + side),
            .ord = .{ ORD_NONE, ORD_NONE, ORD_NONE },
        };
        total -= per;
        s_next_unit += 1;
    }
}

/// Builds both armies from the legion and the enemy record; false if they do not fit.
fn makeArmies(legion: i32) bool { // 0xC183
    const legion_strct = data_import.get_legion(legion);
    const inf: u32 = legion_strct.infantry;
    const cav: u32 = legion_strct.cavalry;
    var per: u32 = E.dsU16(MEN_PER_COHORT + 2 * @as(u32, E.difficulty(.land)));
    per = @min(@max(per, (inf + 11) / 12), COHORT_MAX);
    const en: u32 = (@as(u32, A.eleph) + 19) / 20 + 1 + (@as(u32, A.cav) + 149) / 150 + (@as(u32, A.inf) + 499) / 500;
    const ro: u32 = (cav + 149) / 150 + 1 + (inf + per - 1) / per;
    E.dsW16(ENEMY_UNITS, @truncate(en));
    E.dsW16(ROMAN_UNITS, @truncate(ro));
    if (en + ro + 1 > MAX_UNITS) return false;
    N = @intCast(en + ro + 1);
    U = @splat(.{});
    S = @splat(0);
    s_next_unit = 1;
    const cr: i32 = legion_strct.courage;
    makeUnits(@intCast(cav), CAV_PER_UNIT, .cavalry, 3, 0, cr);
    makeUnits(@intCast(inf), @intCast(per), .infantry, 3, 0, cr);
    s_general = s_next_unit;
    makeUnits(5, 5, .general, 3, 0, cr);
    makeUnits(A.eleph, ELEPH_PER_UNIT, .elephants, 1, 1, A.courage);
    makeUnits(A.cav, CAV_PER_UNIT, .cavalry, 1, 1, A.courage);
    makeUnits(A.inf, INF_PER_UNIT, .infantry, 1, 1, A.courage);
    makeUnits(5, 5, .general, 1, 1, A.courage);
    N = s_next_unit;
    return true;
}

/// Shifts a unit by the offset stored at offs (added or subtracted).
fn place(u: *Unit, offs: u32, add: bool) void { // 0xC745
    const ox = dsS8(offs);
    const oy = dsS8(offs + 1);
    u.x = s8of(@as(i32, u.x) + (if (add) ox else -ox));
    u.y = s8of(@as(i32, u.y) + (if (add) oy else -oy));
}

/// Puts a unit at the formation's start point.
fn atStart(u: *Unit, start: u32) void {
    u.x = @bitCast(@as(u8, @truncate(start)));
    u.y = @bitCast(@as(u8, @truncate(start >> 8)));
}

/// Places one side's units in formation f.
fn deploy(f: u32, side: u8, add: bool) void { // 0xC322
    const base: u32 = E.dsU16(FORMATIONS + 2 * f);
    const start: u32 = E.dsU16(base + 0x24 + 2 * @as(u32, side));
    if (side == 1) { // elephants in front
        var k: u32 = 0;
        var i: i32 = 1;
        while (i < N) : (i += 1) {
            if (unit(i).type != .elephants) continue;
            unit(i).x = @bitCast(E.dsU8(ELEPHANT_X + 6 * f + k));
            unit(i).y = @bitCast(E.dsU8(ELEPHANT_Y + f));
            gridPlace(i);
            unit(i).ord[0] = ELEPHANT_SLOT;
            k += 1;
        }
    }
    var i: i32 = 1;
    var slot: u32 = 0;
    while (slot < 4) : (slot += 1) { // the first four cavalry units
        while (i < N) : (i += 1) {
            const u = unit(i);
            if (u.side == side and u.type == .cavalry and u.x == 0 and u.y == 0) break;
        }
        if (i >= N) break;
        const u = unit(i);
        const s: u32 = E.dsU8(base + 0x28 + slot);
        atStart(u, start);
        place(u, base + 2 + 2 * s, add);
        if (side == 1) {
            u.x -%= 1;
            u.y -%= 1;
        }
        u.ord[0] = @truncate(s);
        gridPlace(i);
        i += 1;
    }
    var counter: u32 = 0;
    i = 1;
    while (i < N) : (i += 1) { // everyone else
        const u = unit(i);
        if (u.side != side or u.ord[0] != ORD_NONE) continue;
        var s: u32 = 0;
        var placed = false;
        while (!placed and counter <= 0x11) {
            const general = u.type == .general;
            if (general) {
                s = 0x10;
            } else {
                s = counter;
                counter += 1;
            }
            atStart(u, start);
            place(u, base + 2 + 2 * s, add);
            if (side == 1) {
                u.x = s8of(@as(i32, u.x) + 1 - W(u.type));
                if (u.type != .infantry) u.y -%= 1;
            }
            placed = collide(i, false) == 0 or general;
        }
        if (placed) {
            u.ord[0] = @truncate(s);
            gridPlace(i);
        }
    }
}

/// Gives every unit of a side the orders of a tactic.
fn giveTactic(rec: u32, side: u8) void { // 0xC555
    var i: i32 = 1;
    while (i < N) : (i += 1) {
        const u = unit(i);
        if (u.side != side) continue;
        const slot = u.ord[0];
        u.ord[0] = ORD_NONE;
        if (slot == ELEPHANT_SLOT) {
            u.ord[0] = ORD_CHARGE;
        } else {
            for (0..3) |k| {
                const p: u32 = E.dsU16(rec + 2 + 2 * @as(u32, @intCast(k)));
                if (p == 0xFFFF) {
                    u.ord[k] = ORD_NONE;
                    continue;
                }
                const b: u8 = if (s_tactics) |t| t[(p + slot) % TACTICS_SIZE] else ORD_NONE;
                var dir: u8 = b >> ORD_DIR;
                const n = b & ORD_STEPS;
                if (u.side == 1) dir = (dir + 2) & 3;
                u.ord[k] = dir << ORD_DIR | n;
            }
        }
        u.state = .normal;
    }
}

/// Address of tactic k of formation f.
fn tactic(f: u32, k: u32) u32 {
    return TACTICS + 10 * (f * 5 + k);
}

/// Picks an entry from a percentage table: the first k (up to 4) where the sum passes r.
fn pickPct(table: u32, r: i32) u8 {
    var sum: i32 = 0;
    var k: u8 = 0xFF;
    while (true) {
        k +%= 1;
        sum += E.dsU8(table +% k);
        if (!(sum <= r and k < 4)) break;
    }
    return k;
}

/// Prepares a battle: loads everything, builds and places both armies, asks for formation and
/// tactic.
fn setup(loc: i32, legion: i32) bool { // 0xBE6C
    @memset(&Gr, 0);
    var k: i32 = 0;
    while (k < 19) : (k += 1) block(18 - k, k);
    k = 0;
    while (k < 24) : (k += 1) {
        block(k, k + 23);
        block(43 - k, 23 - k);
    }
    k = 0;
    while (k < 20) : (k += 1) block(24 + k, 47 - k);
    k = 19;
    while (k <= 21) : (k += 1) block(0, k);
    block(19, 0);
    if (!loadField(loc)) return false;
    var a: E.Archive = undefined;
    if (E.arcOpen(&a, "BATL")) {
        s_tactics = E.arcLoad(&a, "tactics.lzw");
        E.arcClose(&a);
    }
    if (s_tactics != null and s_tactics.?.len < TACTICS_SIZE) {
        sys.free(s_tactics);
        s_tactics = null;
    }
    G.g_fb = s_field;
    E.gfxSaveRect(0, 0, E.SCR_W - 1, E.SCR_H - 1);
    E.menuDraw(M_FORMATION, .bevel); // "Choose Formation"
    if (!makeArmies(legion)) return false;
    const style: i32 = data_import.get_province(A.home).formation;
    const size: i32 = (@as(i32, E.dsU16(ENEMY_UNITS)) - 2) >> 2;
    const row: u32 = @bitCast((style * 4 + size) * 5);
    s_efor = pickPct(ENEMY_FORMATION_PCT +% row, E.rng(100));
    const sel = E.menuRun(M_FORMATION);
    if (sel == E.MENU_CANCEL) return false;
    s_pfor = b8(sel);
    deploy(s_pfor, 0, true);
    deploy(s_efor, 1, false);
    E.gfxCopyBg(0, 0, E.SCR_W - 1, E.SCR_H - 1);
    drawAll();
    E.gfxSaveRect(0, 0, E.SCR_W - 1, E.SCR_H - 1);
    const items: u32 = E.dsU16(M_TACTIC + ds.MENU_ITEMS);
    var t: u32 = 0;
    while (t < 4) : (t += 1) E.dsW16(items + ds.MITEM_SIZE * t, E.dsU16(tactic(s_pfor, t)));
    const p: u32 = E.dsU16(ENEMY_TACTIC_PCT + 2 * @as(u32, @bitCast(style * 5 + s_efor)));
    if (p != 0) {
        s_etac = pickPct(p + @as(u32, s_pfor) * 5, E.rng(100));
    } else s_etac = b8(E.rng(4));
    s_aggressive = E.dsU8(tactic(s_efor, s_etac) + 8);
    E.menuDraw(M_TACTIC, .bevel); // "Choose Tactic"
    const tac = E.menuRun(M_TACTIC);
    if (tac == E.MENU_CANCEL) return false;
    s_ptac = b8(tac);
    E.gfxCopyBg(0, 0, E.SCR_W - 1, E.SCR_H - 1);
    giveTactic(tactic(s_pfor, s_ptac), 0);
    giveTactic(tactic(s_efor, s_etac), 1);
    return true;
}

// ---- commanding during the battle (0xD122, 0xD1C8, 0xD36A ...) ----

/// Draws a 3x3 dot.
fn dot(x: i32, y: i32) void { // root 0x0524
    E.gfxFillRect(x - 1, y - 1, x + 1, y + 1);
}

/// Draws a dotted line (the order arrows).
fn dottedLine(ax0: i32, ay0: i32, x1: i32, y1: i32) void { // root 0x97E2 with 0x0524
    var x0 = ax0;
    var y0 = ay0;
    const dx = iabs(x1 - x0);
    const dy = -iabs(y1 - y0);
    const sx: i32 = if (x0 < x1) 1 else -1;
    const sy: i32 = if (y0 < y1) 1 else -1;
    var e = dx + dy;
    while (true) {
        dot(x0, y0);
        if (x0 == x1 and y0 == y1) break;
        const e2 = 2 * e;
        if (e2 >= dy) {
            e += dy;
            x0 += sx;
        }
        if (e2 <= dx) {
            e += dx;
            y0 += sy;
        }
    }
}

/// Screen centre of a unit of this type and facing at grid (x, y).
fn centre(t: UnitType, facing: i32, x: i32, y: i32, cx: *i32, cy: *i32) void { // 0xDC1B
    var w = W(t);
    var h = H(t);
    if (facing == 2 or facing == 0) std.mem.swap(i32, &w, &h);
    var a: i32 = 0;
    var b: i32 = 0;
    var cc: i32 = 0;
    var d: i32 = 0;
    toScreen(x, y, &a, &b);
    toScreen(s8of(x + w), s8of(y + h), &cc, &d);
    cx.* = @divTrunc(cc + a, 2);
    cy.* = @divTrunc(d + b - 8, 2);
}

/// Sine table of the general's voice circle.
const VOICE_SIN = [16]i32{ 16, 15, 11, 6, 0, -6, -11, -15, -16, -15, -11, -6, 0, 6, 11, 15 };

/// Draws a unit's planned orders as dotted lines.
fn showOrders(i: i32) void { // 0xDA65
    const u = unit(i);
    if (u.state == .gone) return;
    G.g_color = 1;
    var px: [4]i32 = undefined;
    var py: [4]i32 = undefined;
    var x: i32 = u.x;
    var y: i32 = u.y;
    centre(u.type, u.facing, x, y, &px[0], &py[0]);
    for (0..3) |k| {
        px[k + 1] = -1;
        py[k + 1] = -1;
        const o = u.ord[k];
        if (o == ORD_NONE) {
            dot(px[0], py[0]);
            continue;
        }
        const n: i32 = o & ORD_STEPS;
        switch (o >> ORD_DIR) {
            0 => x += n,
            1 => y += n,
            2 => x -= n,
            else => y -= n,
        }
        centre(u.type, (o >> ORD_DIR) & 3, s8of(x), s8of(y), &px[k + 1], &py[k + 1]);
    }
    for (1..4) |k| {
        if (px[k] != -1 and px[k - 1] != -1) dottedLine(px[k - 1], py[k - 1], px[k], py[k]);
    }
    if (u.type == .general) { // the general's voice
        const r = data_import.get_commander(s_cmd).voice;
        var a: usize = 0;
        while (a < 64) : (a += 1) {
            const dx = @divTrunc(VOICE_SIN[(a / 4) % 16] * r, 16);
            const dy = @divTrunc(VOICE_SIN[((a / 4) + 4) % 16] * r, 16);
            var sx: i32 = 0;
            var sy: i32 = 0;
            toScreen(@as(i32, u.x) + dx, @as(i32, u.y) + dy, &sx, &sy);
            dot(sx, sy);
        }
    }
}

/// u16 string pointer number i of a table at DS:table.
fn tableStr(table: u32, i: u32) []const u8 {
    return E.dsStr(E.dsU16(table + 2 * i));
}

/// Shows a unit's info box: type, men, morale.
fn unitInfo(i: i32) void { // 0xDCA2
    const u = unit(i);
    if (u.men == 0) return;
    var sx: i32 = 0;
    var sy: i32 = 0;
    const lh = @as(i32, E.dsU8(ds.FONT_HEIGHT)) + E.dsU8(ds.FONT_LEADING);
    toScreen(u.x, u.y, &sx, &sy);
    const x0: i32 = if (sx < E.SCR_CX) 0xF7 else 2;
    var b: E.Text(160) = .{};
    if (u.type != .general) {
        E.gfxBevelBox(C.PANEL_COLOR, x0, 0x18, x0 + 0x46, 0x40);
        _ = b.append(E.roman(@intCast(i))).append(if (u.side == 1) text_import.get_fixed_string(.unit) else tableStr(COHORT_WORD, 0));
        G.g_text_color = E.COL_WHITE;
        E.textDraw(b.z(), x0 + 5, 0x1D);
        var m: E.Text(160) = .{};
        _ = m.d(u.men).append(tableStr(UNIT_TYPE_WORDS, @intFromEnum(u.type)));
        E.textDraw(m.z(), x0 + 5, lh + 0x1D);
        if (u.state == .rout) {
            G.g_text_color = E.COL_PROMPT;
            E.textDraw(text_import.get_fixed_string(.panicked), x0 + 5, 2 * lh + 0x1D);
        } else {
            const lvl: u32 = @intCast(@divTrunc(@as(i32, u.morale), 25));
            G.g_text_color = E.dsU16(MORALE_COLOURS + 2 * lvl);
            E.textDraw(tableStr(ds.COURAGE_NAMES, lvl), x0 + 5, 2 * lh + 0x1D);
        }
        return;
    }
    if (u.side == 1) {
        _ = b.append(tableStr(GENERAL_WORD, 0));
    } else {
        const commander = data_import.get_commander(s_cmd);
        _ = b.append(E.dsStr(commander.name_pointer)).append(text_import.get_fixed_string(.charisma)).d(commander.charisma)
        .append(text_import.get_fixed_string(.voice)).d(commander.voice);
    }
    const s = b.z();
    const r = E.textBox(s, 0, 0, 0, 0);
    const w = @as(i32, r.x1) - r.x0 + 14;
    const h = @as(i32, r.y1) - r.y0 + 14;
    var bx0: i32 = undefined;
    var bx1: i32 = undefined;
    if (sx < E.SCR_CX) {
        bx1 = 0x13D;
        bx0 = 0x13D - w;
    } else {
        bx0 = 2;
        bx1 = w + 2;
    }
    E.gfxBevelBox(C.PANEL_COLOR, bx0, 0x18, bx1, h + 0x18);
    G.g_text_color = E.COL_WHITE;
    E.textDrawCentered(s, @divTrunc(bx0 + bx1, 2), 0x18 + 7);
}

/// True if unit i is within reach of the general's voice.
fn inVoice(i: i32) bool { // 0xD8DD
    const commander = data_import.get_commander(s_cmd);
    if (commander.get_commander_status() != .serving) return false;
    const dx = @as(i32, unit(s_general).x) - unit(i).x;
    const dy = @as(i32, unit(s_general).y) - unit(i).y;
    const v: u32 = commander.voice;
    return @as(u16, @truncate(v * v)) >= @as(u16, @truncate(@as(u32, @bitCast(dx * dx + dy * dy))));
}

/// Screen coordinates to grid cell (the inverse projection).
fn gridAt(mx: i32, my: i32, gx: *i32, gy: *i32) void { // 0xC782
    const a = (my - 2) * 2;
    const cc = mx - 4;
    var d = a - cc;
    gx.* = @divTrunc(a + cc, 16);
    if (d < 0) d -= 15;
    gy.* = @divTrunc(d, 16) + 0x14;
}

/// The unit at or around a grid cell, or 0.
fn unitNear(gx: i32, gy: i32) i32 { // 0xD30D
    var k: u32 = 0;
    while (k < 12) : (k += 1) {
        const cl = cell(gx + dsS8(NEAR_DX + 2 * k), gy + dsS8(NEAR_DY + 2 * k));
        if (isUnit(cl)) return cl;
    }
    return 0;
}

/// Builds a move order from a unit's position to a grid cell.
fn orderTo(i: i32, gx: i32, gy: i32) u8 { // 0xCC1E
    const dx = @as(i32, unit(i).x) - gx;
    const dy = @as(i32, unit(i).y) - gy;
    const ax = iabs(dx);
    const ay = iabs(dy);
    const n = @max(ay, ax);
    var d: i32 = 0;
    if (n != 0) {
        if (ay <= ax) {
            d = if (dx == ax) 2 else 0;
        } else d = if (dy == ay) 3 else 1;
    }
    return b8(d << ORD_DIR | (n & ORD_STEPS));
}

/// Draws the four command buttons (Select, Done, Melee, Retreat).
fn buttons() void { // 0xD95D
    var k: u32 = 0;
    while (k < 4) : (k += 1) {
        const r = BUTTONS + 8 * k;
        E.gfxBevelBox(C.PANEL_COLOR, E.dsS16(r), E.dsS16(r + 2), E.dsS16(r + 4), E.dsS16(r + 6));
        G.g_text_color = E.COL_WHITE;
        E.textDraw(tableStr(BUTTON_LABELS, k), @as(i32, E.dsS16(r)) + 5, @as(i32, E.dsS16(r + 2)) + 5);
    }
}

/// Which button a key or click means: 0 select, 1 done, 2 melee, 3 retreat, 4 the field.
fn whichButton(key: i32) i32 { // 0xD9A8
    switch (key) {
        'S' => return 0,
        'D' => return 1,
        'M' => return 2,
        'R' => return 3,
        else => {},
    }
    if (key != 0) return 4;
    var mx: i32 = 0;
    var my: i32 = 0;
    E.uiMousePos(&mx, &my);
    var k: u32 = 0;
    while (k < 4) : (k += 1) {
        const r = BUTTONS + 8 * k;
        if (mx >= E.dsS16(r) and mx <= E.dsS16(r + 4) and my >= E.dsS16(r + 2) and my <= E.dsS16(r + 6)) return @intCast(k);
    }
    return 4;
}

/// Melee: the unit attacks in the direction of the order.
fn meleeUnit(i: i32, o: u8) void { // 0xD818
    const u = unit(i);
    if (u.type == .general) return;
    const n = u.ord[0] & ORD_STEPS;
    var b: E.Text(96) = .{};
    _ = b.append(tableStr(RELEASE_WORD, 0)).append(tableStr(COHORT_WORD, 0)).append(text_import.get_fixed_string(.space)).append(E.roman(@intCast(i)));
    E.messageBox(b.z());
    if (u.state == .melee) {
        u.ord[0] &= ORD_DIR_MASK;
        u.state = .normal;
    }
    if (u.state == .normal) {
        u.state = .melee;
        seek(i);
        if (n != 0) {
            u.ord[1] = u.ord[0];
            u.ord[0] = o;
        }
    }
}

/// Retreat: the unit runs away from the battle.
fn retreatUnit(i: i32, o: u8) void { // 0xD7AC
    const u = unit(i);
    const n = u.ord[0] & ORD_STEPS;
    E.messageBox(text_import.get_fixed_string(.run_away));
    if (u.state == .gone) return;
    if (u.state == .melee) u.state = .normal;
    rout(i);
    if (n != 0) {
        u.ord[1] = u.ord[0];
        u.ord[0] = o;
    }
}

/// Restores the screen saved before the command boxes.
fn restore() void {
    E.gfxCopyBg(0, 0, E.SCR_W - 1, E.SCR_H - 1);
}

/// The key from the last uiGetInput, upper case (0 for a click).
fn keyOf(in: E.Input) i32 {
    if (in != .key) return 0;
    const k = E.ui_vars.g_key;
    return if (k >= 'a' and k <= 'z') k - 32 else k;
}

/// A click on the field: select a unit, or give the selected unit a move order.
fn commandUnit() void { // 0xD36A
    var mx: i32 = 0;
    var my: i32 = 0;
    var gx: i32 = 0;
    var gy: i32 = 0;
    E.uiMousePos(&mx, &my);
    gridAt(mx, my, &gx, &gy);
    var i: i32 = cell(gx, gy);
    if (i == 0) i = unitNear(gx, gy);
    if (i == 0 or i >= CELL_BLOCKED) return;
    if (unit(i).side != 0) {
        unitInfo(i);
        E.uiWaitRelease();
        _ = E.uiGetInput();
        restore();
        return;
    }
    E.gfxSaveRect(0, 0, E.SCR_W - 1, E.SCR_H - 1);
    unitInfo(i);
    showOrders(i);
    const can = inVoice(i);
    E.uiWaitRelease();
    if (unit(i).state == .rout or !can) {
        _ = E.uiGetInput();
        restore();
        return;
    }
    const o0 = unit(i).ord[0];
    const o: u8 = (o0 & ORD_DIR_MASK) | @as(u8, if (o0 & ORD_STEPS != 0) 1 else 0);
    const in = E.uiGetInput();
    const key = keyOf(in);
    if (in == .key and key == E.KEY_ESC) return restore();
    E.uiMousePos(&mx, &my);
    gridAt(mx, my, &gx, &gy);
    var j: i32 = cell(gx, gy);
    if (j != i) j = unitNear(gx, gy);
    if (in == .left and j == i) { // drag from the unit to where it should go
        var changed = false;
        var lx = gx;
        var ly = gy;
        while (true) {
            var b: i32 = 0;
            _ = E.uiFrame(&b);
            if (b == 0 or E.intro_vars.g_quit) break;
            E.uiMousePos(&mx, &my);
            gridAt(mx, my, &gx, &gy);
            if (gx == lx and gy == ly) continue;
            changed = true;
            lx = gx;
            ly = gy;
            restore();
            unit(i).ord[0] = orderTo(i, gx, gy);
            unit(i).ord[1] = ORD_NONE;
            unit(i).ord[2] = ORD_NONE;
            showOrders(i);
        }
        if (changed) {
            unit(i).turn = TURN_PENDING;
            unit(i).state = .normal;
        }
        return restore();
    }
    restore();
    const k = whichButton(if (in != .key) 0 else key);
    if (k == 2) {
        meleeUnit(i, o);
    } else if (k == 3) retreatUnit(i, o);
}

/// The command screen between turns; true = back to the battle.
fn commandScreen() bool { // 0xD1C8
    restore();
    buttons();
    const in = E.uiGetInput();
    const key = keyOf(in);
    if (in == .key and key == E.KEY_ESC) return true;
    if (in == .key and key != 'M' and key != 'R' and key != 'D' and key != 'S') return false;
    switch (whichButton(key)) {
        0 => { // Select Roman Unit: show all orders
            E.gfxSaveRect(0, 0, E.SCR_W - 1, E.SCR_H - 1);
            var i: i32 = 1;
            while (i < N) : (i += 1) {
                if (unit(i).side == 0) showOrders(i);
            }
            E.uiWaitClick();
            restore();
            return false;
        },
        1 => { // Done
            E.uiWaitRelease();
            return true;
        },
        2 => { // Melee: "Release The Legion!"
            var b: E.Text(64) = .{};
            E.messageBox(b.append(tableStr(RELEASE_WORD, 0)).append(tableStr(THE_LEGION_WORD, 0)).z());
            var i: i32 = 1;
            while (i < N) : (i += 1) {
                const u = unit(i);
                if (u.side != 0) continue;
                if (u.state == .melee) {
                    u.ord[0] &= ORD_DIR_MASK;
                    u.state = .normal;
                }
                if (u.state != .normal) continue;
                if (u.type != .general) {
                    u.state = .melee;
                    seek(i);
                } else u.ord[0] &= ORD_DIR_MASK;
            }
            E.uiWaitRelease();
            return true;
        },
        3 => { // Retreat
            E.messageBox(text_import.get_fixed_string(.run_away_run_away));
            var i: i32 = 1;
            while (i < N) : (i += 1) {
                const u = unit(i);
                if (u.side != 0 or u.state == .gone) continue;
                if (u.state == .melee) u.state = .normal;
                rout(i);
            }
            E.uiWaitRelease();
            return true;
        },
        else => {
            commandUnit();
            E.uiWaitRelease();
            return false;
        },
    }
}

/// Shows the command screen until the player is done.
fn commands() void { // 0xD122
    E.gfxSaveRect(0, 0, E.SCR_W - 1, E.SCR_H - 1);
    while (!E.intro_vars.g_quit and !commandScreen()) {}
    restore();
}

// ---- the end ----

/// True when the battle is over: one side has no units left on the field (for a while).
fn over() bool { // 0xE5E8
    var rome = false;
    var enemy = false;
    var i: i32 = 1;
    while (i < N) : (i += 1) {
        const u = unit(i);
        if (u.men == 0 or u.type == .general or u.state == .gone or u.state == .rout) continue;
        if (u.side != 0) {
            enemy = true;
        } else rome = true;
    }
    if (rome and enemy) return false;
    s_end += 1;
    return s_end > 30;
}

/// Draws a number right-aligned at x (or starting at x).
fn num(v: u32, x: i32, y: i32, right: bool) void {
    var b: E.Text(12) = .{};
    const s = b.d(v).z();
    E.textDraw(s, if (right) x - E.textWidth(s) else x, y);
}

/// Adds to a DGROUP u32 counter.
fn add32(a: u32, v: u32) void {
    const t = (E.dsU16(a) | @as(u32, E.dsU16(a + 2)) << 16) +% v;
    E.dsW16(a, @truncate(t));
    E.dsW16(a + 2, @truncate(t >> 16));
}

/// Ends the battle: counts losses, updates the legion and the enemy, shows the report. true =
/// Rome won.
fn result(loc: i32, legion: i32) bool { // 0xE24A
    var rc: u32 = 0;
    var ri: u32 = 0;
    var ec: u32 = 0;
    var ee: u32 = 0;
    var ei: u32 = 0;
    var won = false;
    E.musicStop();
    var i: i32 = 1;
    while (i < N) : (i += 1) {
        const u = unit(i);
        if (u.men == 0) continue;
        const men: u32 = @as(u16, @bitCast(u.men));
        if (u.side == 0) {
            if (u.state != .rout and u.state != .gone and u.type != .general) won = true;
            if (u.type == .cavalry) rc += men;
            if (u.type == .infantry) ri += men;
        } else {
            if (u.type == .cavalry) ec += men;
            if (u.type == .elephants) ee += men;
            if (u.type == .infantry) ei += men;
        }
    }
    var legion_strct = data_import.get_legion(legion);
    const rlost: u32 = @as(u16, @truncate(@as(u32, legion_strct.infantry) +% legion_strct.cavalry -% ri -% rc));
    const rleft = ri + rc;
    legion_strct.cavalry = @truncate(rc);
    legion_strct.infantry = @truncate(ri);
    data_import.write_legion(legion, legion_strct);
    const elost: u32 = @as(u16, @truncate(@as(u32, A.eleph) -% ei -% ee -% ec +% A.inf +% A.cav));
    const eleft = ei + ec;
    A.cav = @truncate(ec);
    A.eleph = @truncate(ee);
    A.inf = @truncate(ei);
    if (won) {
        A.active = 0;
        const cr = legion_strct.courage;
        legion_strct.courage = if (cr > 0x5E) 0x63 else cr + 5;
        if (loc == A.home) { // rebels go back to work
            var province = data_import.get_province(loc);
            province.manpower = @min(province.population, eleft);
            data_import.write_province(loc, province);
        }
        const neighbours = C.NEIGHBOURS[@intCast(loc)];
        for (0..C.N_NEIGHBOURS) |k| {
            const nb: i32 = neighbours[k];
            if (nb < C.N_PROVINCES) {
                var province = data_import.get_province(nb);
                province.morale_base = @intCast(@min(@as(i32, province.morale_base) + 25, 100));
                data_import.write_province(nb, province);
            }
        }
    } else if (legion_strct.cavalry == 0 and legion_strct.infantry == 0) {
        data_import.write_legion(legion, legion_strct);
        E.legionDestroy(legion);
        legion_strct = data_import.get_legion(legion);
    } else {
        const cr: i32 = legion_strct.courage;
        legion_strct.courage = @intCast(@max(cr - 5, 0));
    }
    data_import.write_legion(legion, legion_strct);

    var legname: E.Text(40) = .{};
    _ = legname.append(E.roman(legion_strct.number)).append(legion_strct.get_name());
    const lname = legname.z();
    if (won) E.dsW16(ds.VICTORIES, E.dsU16(ds.VICTORIES) +% 1);
    const S_ = E.dsStr;
    var b: E.Text(700) = .{};
    const commander = data_import.get_commander(s_cmd);
    _ = b.append(tableStr(if (won) VICTORY_TITLE else DEFEAT_TITLE, 0)).append(text_import.get_fixed_string(.the_legionnaires_of)).append(lname).append(text_import.get_fixed_string(.have_met_the_army_of))
        .append(tableStr(ds.PROVINCE_NAMES, A.home)).append(text_import.get_fixed_string(.on_the_field_of_battle)).append(tableStr(ds.LEADER_NAMES, A.home))
        .append(text_import.get_fixed_string(.s_army_used_the)).append(tableStr(tactic(s_efor, s_etac), 0)).append(text_import.get_fixed_string(.tactic_against_the))
        .append(tableStr(tactic(s_pfor, s_ptac), 0)).append(text_import.get_fixed_string(.of)).append(S_(commander.name_pointer)).append(text_import.get_fixed_string(.and_the_outcome_was))
        .append(tableStr(if (won) VICTORY_TEXT else DEFEAT_TEXT, 0)).append(lname).append(text_import.get_fixed_string(.vs)).append(tableStr(ds.PROVINCE_NAMES, A.home))
        .append(text_import.get_fixed_string(.casualties_survivors)); // "\nCasualties\nSurvivors"
    const text = b.z();
    const r = E.textBox(text, E.textWidth(tableStr(DEFEAT_TEXT, 0)), 0, E.SCR_CX, E.SCR_CY);
    const x0: i32 = @as(i16, r.x0 -% 7);
    const y0: i32 = @as(i16, r.y0 -% 7);
    const x1: i32 = @as(i16, r.x1 +% 7);
    const y1: i32 = @as(i16, r.y1 +% 7);
    E.musicPlay(E.dsU8(SONG_INTRO));
    E.gfxBevelBox(C.PANEL_COLOR, x0, y0, x1, y1);
    G.g_text_color = E.COL_BLACK;
    E.textDrawCentered(text, @divTrunc(x0 + x1, 2), y0 + 7);
    num(rlost, 0x78, 0x8A, true);
    num(elost, 0xC4, 0x8A, false);
    num(rleft, 0x78, 0x95, true);
    num(eleft, 0xC4, 0x95, false);
    add32(ds.ROMAN_LOSSES, rlost);
    add32(ds.ENEMY_LOSSES, elost);
    E.uiWaitClick();
    if (data_import.get_commander(s_cmd).get_commander_status() == .dead and legion_strct.get_type() != .none) E.assignCommander(legion);
    return won;
}

// ---- the battle (ovl2 0xDF54) ----

/// Frees the battle's sprites and tactics.
fn freeAll() void {
    for (&s_sets) |*set| E.spritesFree(set);
    sys.free(s_tactics);
    s_tactics = null;
}

/// One battle frame: every unit moves, turns or fights, then casualties and drawing.
fn battleFrame(frame: i32) void {
    s_ndraw = 0;
    E.timerMark(0);
    var i: i32 = 1;
    while (i < N) : (i += 1) S[@intCast(i)] = unit(i).men;
    i = 1;
    while (i < N) : (i += 1) {
        const u = unit(i);
        if (u.state == .gone) continue;
        if (u.frame == 0) {
            if (u.turn == 0) {
                if (move(i) == 0) fight(i);
                if (u.state == .rout and u.type == .elephants) elephantRampage(i);
            } else turn(i);
            if (u.side == 1) enemyAi(i, frame);
            animate(i);
        }
        addDraw(i, true);
    }
    casualties();
    render();
}

/// A land battle (overlay 2) between a legion and an enemy army or the rebels; 1 = Rome won.
pub fn landBattle(loc: i32, legion: i32, enemy: i32) i32 {
    var won = false;
    E.musicStop();
    var legion_strct = data_import.get_legion(legion);
    s_cmd = legion_strct.commander;
    if (s_cmd >= C.N_COMMANDERS) s_cmd = 0;
    E.dsW16(ds.BATTLES, E.dsU16(ds.BATTLES) +% 1);
    if (enemy == C.REBELS) { // rebels: the province's own army
        const province = data_import.get_province(loc);

        A.inf = province.native_infantry;
        A.cav = province.native_cavalry;
        A.eleph = province.elephants;
        A.aggr = province.aggression;
        A.courage = province.courage;
        A.home = @intCast(loc);
        A.active = 0xFFFF;
    } else {
        const enemy_army = data_import.get_enemy(enemy);
        A.home = enemy_army.home;
        A.cav = enemy_army.cavalry;
        A.inf = enemy_army.infantry;
        A.active = enemy_army.active;
        A.eleph = enemy_army.elephants;
        A.aggr = enemy_army.aggresion;
        A.courage = enemy_army.courage;
        A.pad = enemy_army.pad;
    }
    if (A.active == 0) return 1;
    s_end = 0;
    N = 0;
    s_tactics = null;
    s_sets = @splat(.{});
    defer {
        E.musicStop();
        freeAll();
    }
    if (!setup(loc, legion)) return 0;
    s_eleph_panic = .{ legion_strct.met_elephants == 0, false };
    if (A.eleph != 0) {
       legion_strct.met_elephants = 0xFF;
    }
    data_import.write_legion(legion, legion_strct);
    s_moved = .{ 0, 0 };
    s_idle = .{ 0, 0 };
    if (E.dsU8(ds.MUSIC_ON) == C.NONE) { // fanfare first
        E.timerMark(2);
        E.musicPlay(E.dsU8(SONG_INTRO));
        while (E.timerElapsed(2) < FANFARE_TICKS and !E.intro_vars.g_quit) _ = E.sysFrame();
    }
    E.musicPlay(E.dsU8(SONG_BATTLE));
    var frame: i32 = 0;
    while (!E.intro_vars.g_quit and !over()) : (frame += 1) {
        battleFrame(frame);
        var wanted = false;
        while (E.timerElapsed(0) < FRAME_TICKS and !E.intro_vars.g_quit) { // 0x011F(12): about 6 frames a second
            var b: i32 = 0;
            const k = E.uiFrame(&b);
            if (b != 0 or k == ' ' or k == E.KEY_ENTER or k == '+' or k == E.KEY_FIRE_ALT) wanted = true;
        }
        if (wanted) {
            E.uiWaitRelease();
            commands();
        }
        for (0..2) |s| {
            s_idle[s] = if (s_moved[s] != 0) 0 else s_idle[s] + 1;
            s_moved[s] = 0;
        }
        if (s_aggressive == 1 and s_idle[1] >= 10) {
            var i: i32 = 1;
            while (i < N) : (i += 1) {
                if (unit(i).side == 1 and unit(i).state == .normal) unit(i).state = .melee;
            }
        }
    }
    if (!E.intro_vars.g_quit) won = result(loc, legion);
    if (A.home != loc) { // the army's record
        if (enemy != C.REBELS) {
            var enemy_army = data_import.get_enemy(enemy);
            enemy_army.home = A.home;
            enemy_army.cavalry = A.cav;
            enemy_army.infantry = A.inf;
            enemy_army.active = A.active;
            enemy_army.elephants = A.eleph;
            data_import.write_enemy(enemy, enemy_army);
        }
    } else if (!won) {
        var province = data_import.get_province(loc);
        province.native_cavalry = A.cav;
        province.elephants = A.eleph;
        province.native_infantry = A.inf;
        data_import.write_province(loc, province);
    }
    return @intFromBool(won);
}
