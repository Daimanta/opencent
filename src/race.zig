//! The chariot race: port of overlay 4 (entry ovl4 0xD0BA), and the end of the game (summary,
//! triumph). A close transliteration that keeps the race state in DGROUP at the
//! original addresses. Four chariots (3 = the player) run three laps of a 0x170-step track; the
//! view scrolls with the player, the other chariots are placed by their distance to him.

const std = @import("std");
const E = @import("engine.zig");
const ds = @import("ds.zig");
const game = &@import("globals.zig").globals.game;
const data_import = @import("data.zig");
const C = @import("constants.zig");
const sys = @import("sys.zig");
const text_import = @import("text.zig");
const sttx = @import("translations/static.zig");
const G = E.gfx_vars;

const BACK = 0x11; // track colour in MCGA ([bp-0xA] of 0xC30E)

/// Chariot record field f of chariot i.
fn CH(i: i32, f: u32) u32 {
    return 0xC2BE +% 0x12 *% @as(u32, @bitCast(@as(i32, @intCast(i)))) +% f;
}
/// Per-chariot variables: track index at the start of the frame, track index 0..0x16F,
/// finishing frame (0xFFFF), last horse regeneration, x across the track (lane = x >> 4),
/// screen y.
fn PREV(i: i32) u32 {
    return 0xC30A +% 4 *% @as(u32, @intCast(i));
}
fn POS(i: i32) u32 {
    return 0xC30C +% 4 *% @as(u32, @intCast(i));
}
fn FIN(i: i32) u32 {
    return 0xC31A +% 2 *% @as(u32, @intCast(i));
}
fn WHIPT(i: i32) u32 {
    return 0xC324 +% 2 *% @as(u32, @intCast(i));
}
fn LAT(i: i32) u32 {
    return 0xC334 +% 4 *% @as(u32, @intCast(i));
}
fn SY(i: i32) u32 {
    return 0xC336 +% 4 *% @as(u32, @intCast(i));
}
const FRAME = 0xC322; // frame counter
const OVER = 0xC32C;
const LEADLAP = 0xC350;
const PLAYER = 3; // chariot 3 is ours
const N_CHARIOTS = 4;
const TRACK_LEN = 0x170; // track points
// chariot record fields
const CF_DIST = 0x00; // u16 distance in the lap (x 75 = track index)
const CF_ACTIVE = 0x04; // u16
const CF_LAPS = 0x06; // u8
const CF_HOME = 0x07; // u8 home province
const CF_TYPE = 0x08; // u8 0 light, 1 medium, 2 heavy
const CF_MAX_SPEED = 0x09; // u8
const CF_SPEED = 0x0A; // u8 speed setting
const CF_VELOCITY = 0x0B; // u8 actual speed (lower in turns)
const CF_SKID = 0x0C; // u8 0..15
const CF_LAST_CMD = 0x0D; // u8 Command
const CF_CMD = 0x0E; // u8 Command
const CF_STRENGTH = 0x0F; // u8 the chariot ("C" bar)
const CF_HORSES = 0x10; // u8 the horses ("H" bar)
const CF_WRECK = 0x11; // u8 wreck timer
/// A chariot's command (CF_CMD, CF_LAST_CMD, DODGE_DIR). none, whip and the leans are also
/// the driver's poses.
const Command = enum(u8) {
    none = 0,
    whip = 1,
    lean_left = 2,
    lean_right = 3,
    wrecked = 5,
    out = 7,
    slow = 8,
    left = 9,
    right = 10,
    crash = 11,
    _,
};
// DGROUP tables and variables (ovl4)
const NODE_VIS = 0x83A4; // u16 visibility per node
const TREE_NODES = 0x83BC; // u16 per chariot: node frame table
const CHARIOT_FRAMES = 0x83C4; // u8 by type
const CRASH_FRAMES = 0x83C8; // u8 by type
const TREES = 0x83CC; // u16 per chariot: root node R0
const CRASH_OFFSETS = 0x83E4; // u16 by type
const SPEED_ACC = 0x83EA; // u16 fractional scrolling
const PARADE_PHASES = 0x8412; // u8 frames per parade phase
const CROWD_FRAME = 0x8418; // u16
const PLACE_COLOURS = 0x87DE; // u16 text colour by place
const HORSES_BY_TYPE = 0x87E6; // u8 {40, 30, 20}
const CRASH_CHANCE = 0x87EA; // u8 by type
const COST_BY_TYPE = 0x87F2; // u8 {5, 10, 20}
const CHARIOT_PIC = 0x87F6; // u8 frame by type
const STRENGTH_BY_TYPE = 0x87FA; // u8 {10, 15, 20}
const TYPE_NAMES = 0x87FE; // string pointers: "Light Chariot", ...
const STYLE_NAMES = 0x8804; // "Aggressive", ...
const MSG_NO_TALENTS = 0x880A; // string pointers
const MSG_PLACE = 0x880C; // "You Win The Race!", ... by place
const MSG_SURE_NO_RACE = 0x8814;
const MSG_DID_NOT_FINISH = 0x8816;
const COLOUR_NAMES = 0x8818; // "Red", ...
const MSG_BRIBED = 0x881E; // " driver has been paid 10 talents to let you win."
const MSG_HERBS = 0x8820;
const MSG_VESTALS = 0x8822;
const MSG_ONLY_ONCE = 0x8824;
const ROSTER_TURN = 0x892E; // u16 turn the opponents were picked
const SKILL_BY_PLACE = 0x8966; // s8 {8, 4, 0, -2}
const WAYPOINTS = 0x896A; // s16 x, y ... (0xFFFF = 2 hidden points)
const ROSTER_XY = 0x8A8A; // s16 x, y per roster box
const MOUSE_CENTRE_X = 0x8A9A;
const MOUSE_CENTRE_Y = 0x8A9C;
const MOUSE_MOVED = 0x8A9E;
const LANE_SLOWDOWN = 0x8AA0; // u8 by lane
const DODGE_DIR = 0x8BA8; // u8 Command per chariot: held while DODGE_TIMER runs
const DODGE_TIMER = 0x8BAC; // u8 per chariot
const SPECK_MASKS = 0x8BB8; // u16 bottom clip masks
const EPILOGUE = 0x8CCE; // string pointer: "The known world lies at your feet..."
const CRASH_SEEN = 0xAA76;
const AI_VISIBLE = 0xAAB4;
const HERBS_USED = 0xAAB6;
const VESTALS_USED = 0xAAB8;
const BRIBES = 0xAABA; // u8 drivers bribed
const TALENTS_LEFT = 0xAABC;
const AI_TARGET = 0xAABE; // u8 per chariot: target speed in a turn
const AI_SKILL_OF = 0xAAC2; // u8 per chariot
const HUD_SPEED = 0xC32E; // u16 0xFFFF = redraw
const HUD_HORSES = 0xC330;
const HUD_LAPS = 0xC332;
const HUD_CHARIOT = 0xC36C;
const BET = 0xC366; // u16
const AI_STYLE = 0xC368; // u8 per chariot: 0 aggressive, 1 steady, 2 cautious
const VIEW_Y0 = 0x3D; // the track view
const VIEW_Y1 = 0xAA;
const EST_Y = 0x82; // raceest.cbm, background slot 3
const LAP_DIST = 0x6BD0; // CF_DIST per lap
const DIST_PER_POINT = 0x4B;
const MIN_SPEED = 0x14;
const LAT_MAX = 0x118; // lateral position; lane = x >> 4
const SPECKS = 0xAA7A; // {x, y, pattern} x n, ends at HERBS_USED
const PROBE_FRONT = 0x8AE4; // collision probe rects
const PROBE_SIDE = 0x8AEC;
const PROBES = 0x8AB4; // 6 probe rects around a chariot
const M_CHARIOT = 0x88E6; // menus: choose a chariot, prepare, bet, skulduggery
const M_PREPARE = 0x88F8;
const M_BET = 0x890A;
const M_SKULDUGGERY = 0x891C;
/// The items of M_SKULDUGGERY (then Done).
const Skulduggery = enum(u8) { bribe, herbs, vestals, _ };
/// The items of M_PREPARE (then Cancel race).
const Prepare = enum(u8) { race, skulduggery, bet, _ };
const BRIBE_COST = 10; // talents
const HERBS_COST = 0x1E;
const VESTALS_COST = 0x32;
const BET_MAX = 100;
const BET_STEP = 10;
const PLAYER_MAX_SPEED = 0x64;
const AI_MAX_SPEED = 0x6E;
const START_DIST = 0x4074;
const NOT_FINISHED = 0xFFFF; // FIN()
const FONT_HUD = 0xA3B4; // the small font of the S / H / C bars
const MOUSE_HOME_X = 0xA0; // mouse steering re-centres here
const MOUSE_HOME_Y = 0x64;
/// Neighbour slot s (D611: 2 bytes per probe).
fn NB(s: i32) u32 {
    return 0xC344 +% 2 *% @as(u32, @intCast(s));
}

// sprite object nodes in DS
const N_NEXT = 0;
const N_CHILD = 2;
const N_FR = 4; // first frame (index; the original stores a pointer)
const N_OFF = 6;
const N_DX = 8;
const N_DY = 9;
const N_VIS = 0x0A;
const N_N = 0x0C;
const N_CUR = 0x0D;
const N_TICK = 0x0E;
const N_DELAY = 0x0F;

const MED_WHEEL = 0x196 / 14; // `med` frames (the original stores byte offsets of 14-byte headers)
const RACE2_LAUREL = 0x118 / 14;
const RACE2_CROWN = 0x126 / 14;

var s_race: E.SpriteSet = .{}; // DS:0xC2BC
var s_laps: E.SpriteSet = .{}; // DS:0xC306
var s_med: E.SpriteSet = .{}; // DS:0xC352
var s_race2: E.SpriteSet = .{}; // DS:0xC354
var s_gallery: E.PicFile = .{}; // DS:0xC356 (gallery1.cbm)
var s_circus: E.PicFile = .{}; // local circus.cbm
var s_have_gallery = false; // DS:0xC364
var s_est: [E.SCR_W * E.SCR_H]u8 = @splat(0); // raceest.cbm: background slot 3 (DS:0xC0B6)
var s_est_h: usize = 0;
var s_track: [TRACK_LEN][2]i16 = @splat(@splat(0)); // DS:0xC308, built by 0xCC16
var s_tmp: [E.SCR_W * E.SCR_H]u8 = @splat(0);

/// min(v + d, cap) (root 0x04FA); max(v - d, floor) (root 0x050F).
fn addCap(v: i32, d: i32, cap: i32) i32 {
    return @min(v + d, cap);
}
fn subFloor(v: i32, d: i32, lim: i32) i32 {
    return @max(v - d, lim);
}
// Short DGROUP accessors (read s8 / u8 / s16 / u16, write u8 / u16, truncating) for this file.
fn S8(a: u32) i32 {
    return @as(i8, @bitCast(E.dsU8(a)));
}
fn U8(a: u32) i32 {
    return E.dsU8(a);
}
fn S16(a: u32) i32 {
    return E.dsS16(a);
}
fn U16(a: u32) i32 {
    return E.dsU16(a);
}
fn W8(a: u32, v: i64) void {
    E.dsW8(a, @truncate(@as(u64, @bitCast(v))));
}
fn cmdOf(i: i32) Command {
    return @enumFromInt(E.dsU8(CH(i, CF_CMD)));
}
fn lastCmdOf(i: i32) Command {
    return @enumFromInt(E.dsU8(CH(i, CF_LAST_CMD)));
}
fn setCmd(i: i32, c: Command) void {
    E.dsW8(CH(i, CF_CMD), @intFromEnum(c));
}
fn setLastCmd(i: i32, c: Command) void {
    E.dsW8(CH(i, CF_LAST_CMD), @intFromEnum(c));
}
fn setDodge(ui: u32, c: Command) void {
    E.dsW8(DODGE_DIR + ui, @intFromEnum(c));
}
/// The low 8 / 16 bits of v, like the original's byte and word stores.
fn t8(v: i64) u8 {
    return @truncate(@as(u64, @bitCast(v)));
}
fn t16(v: i64) u16 {
    return @truncate(@as(u64, @bitCast(v)));
}
fn W16(a: u32, v: i64) void {
    E.dsW16(a, @truncate(@as(u64, @bitCast(v))));
}
/// Root object of chariot i's sprite tree.
fn obj(i: i32) u32 {
    return E.dsU16(TREES + 2 * @as(u32, @intCast(i)));
}
fn nx(o: u32) u32 {
    return E.dsU16(o + N_NEXT);
}
fn active(i: i32) bool {
    return U16(CH(i, CF_ACTIVE)) != 0;
}

/// Draws a sprite frame if it exists.
fn draw(s: *const E.SpriteSet, f: i32, x: i32, y: i32) void {
    if (f >= 0 and f < s.count()) E.gfxDrawPic(&s.frames[@intCast(f)], x, y);
}

/// Waits until timer 0 reaches n ticks.
fn waitTicks(n: u32) void {
    while (E.timerElapsed(0) < n and !E.intro_vars.g_quit) _ = E.sysFrame();
}
/// Shows the offscreen buffer on the screen (the original's double buffering).
fn present() void { // 0x68AB
    E.gfxTargetScreen();
    E.gfxCopyBg(0, 0, E.SCR_W - 1, E.SCR_H - 1);
    E.gfxTargetBg();
}
/// Copies raceest.cbm (background slot 3) into the current target.
fn blitEst() void { // 0x87BC slot 3
    @memcpy(G.g_dst[EST_Y * E.SCR_W ..][0 .. E.SCR_W * s_est_h], s_est[0 .. E.SCR_W * s_est_h]);
}

/// True on a key or a held mouse button (sets g_quit when the window closes).
fn keyOrClick() bool { // 0x3AA key, or a mouse button held (DS:0xB2)
    var mx: i32 = 0;
    var my: i32 = 0;
    const k = E.platPollKey();
    if (k < 0) {
        E.intro_vars.g_quit = true;
        return true;
    }
    return k > 0 or E.platMouse(&mx, &my) != 0;
}

// ---- sand specks (0xB110, 0xB14C, 0xDE94) ----

/// Draws one sand speck, clipped to the track view.
fn speck(x: i32, ay: i32, apat: u32) void { // 0xDE94, MCGA 0xDEF4
    var y = ay;
    var pat = apat;
    const top = VIEW_Y0 - y; // (the original keeps the unclipped y here)
    const bot = VIEW_Y1 - y;
    if (top >= 0) {
        if (top >= 16) return;
        pat = (pat << @intCast(top)) & 0xFFFF;
        y += top;
    }
    if (bot <= 0) return;
    if (bot < 16) pat &= @intCast(U16(SPECK_MASKS + 2 * @as(u32, @intCast(bot))));
    while (pat != 0) : ({
        pat = (pat << 1) & 0xFFFF;
        y += 1;
    }) {
        if (pat & 0x8000 != 0 and x >= 0 and x < E.SCR_W - 1) {
            const at: usize = @intCast(y * E.SCR_W + x);
            G.g_dst[at] = 0x52;
            G.g_dst[at + 1] = 0x56;
        }
    }
}

/// Scatters the crowd specks over the stands.
fn specksInit() void { // 0xB110
    var a: u32 = SPECKS;
    while (a < HERBS_USED) : (a += 6) {
        W16(a - 2, E.rng(0x4D) * 4 + 5);
        W16(a, 0x2D);
        W16(a, E.rng(0x6D) + 0x2D);
        W16(a + 2, E.rng(0xFFFF));
    }
}

/// Moves and redraws the specks as the view scrolls.
fn specks(move: bool) void { // 0xB14C
    var d: i32 = 0;
    if (move) {
        const acc = U16(SPEED_ACC) + U8(CH(PLAYER, CF_SPEED));
        d = acc >> 4;
        W16(SPEED_ACC, acc & 0xF);
    }
    var a: u32 = SPECKS;
    while (a < HERBS_USED) : (a += 6) {
        speck(S16(a - 2), S16(a), @intCast(U16(a + 2)));
        W16(a, S16(a) + d);
        if (S16(a) > 0xAA) {
            W16(a - 2, E.rng(0x4D) * 4 + 5);
            W16(a, 0x2D);
            W16(a + 2, E.rng(0xFFFF));
        }
    }
}

// ---- sprite objects ----

/// Sets the sprite frames of an object tree from a table.
fn objInit(start: u32, tab: u32, k: *u8) void { // 0xBCD0
    var o = start;
    while (o != 0) : (o = nx(o)) {
        W16(o + N_FR, U8(tab + k.*));
        W16(o + N_VIS, U16(NODE_VIS + 2 * @as(u32, k.*)));
        k.* +%= 1;
        if (U16(o + N_CHILD) != 0) objInit(@intCast(U16(o + N_CHILD)), tab, k);
    }
}

/// Draws a chariot's object tree (horses, chariot, driver) at (x, y).
fn objDraw(start: u32, x: i32, y: i32) void { // 0xBD3A
    var o = start;
    while (o != 0) : (o = nx(o)) {
        if (U16(o + N_VIS) == 0) continue;
        const cur = U8(o + N_CUR);
        const off: u32 = @intCast(U16(o + N_OFF) + 2 * cur);
        const px = S8(o + N_DX) + S8(off) + x;
        const py = S8(o + N_DY) + S8(off + 1) + y;
        draw(&s_race, U16(o + N_FR) + cur, px, py);
        W8(o + N_TICK, U8(o + N_TICK) + 1);
        if (U8(o + N_TICK) > U8(o + N_DELAY)) {
            W8(o + N_TICK, 0);
            W8(o + N_CUR, U8(o + N_CUR) + 1);
            if (U8(o + N_N) <= U8(o + N_CUR)) W8(o + N_CUR, 0);
        }
        if (U16(o + N_CHILD) != 0) objDraw(@intCast(U16(o + N_CHILD)), px, py);
    }
}

/// Sets the frames of a chariot's horses and car for its type.
fn setType(i: i32, t: u32) void { // 0xBBDD
    const r1 = nx(obj(i));
    const r2 = nx(r1);
    W16(r1 + N_FR, U8(CHARIOT_FRAMES + t));
    W16(r2 + N_FR, U8(CRASH_FRAMES + t));
    W16(r2 + N_OFF, U16(CRASH_OFFSETS + 2 * t));
    W16(r1 + N_VIS, C.FLAG_ON);
    W16(r2 + N_VIS, 0);
}

/// Sets the driver's pose: none, whip, lean_left or lean_right.
fn pose(i: i32, p: Command) void { // 0xBA58: driver pose child of R1
    const last = lastCmdOf(i);
    if (last == p or last == .crash) return;
    const first: u32 = @intCast(U16(nx(obj(i)) + N_CHILD));
    if (@intFromEnum(last) >= 4 and @intFromEnum(last) <= 7) return; // wrecked, out (and the unused 4, 6)
    var cn = first;
    for (0..4) |_| {
        W16(cn + N_VIS, 0);
        if (nx(cn) != 0) cn = nx(cn);
    }
    cn = first;
    var k: i32 = 0;
    while (k < @intFromEnum(p)) : (k += 1) {
        if (nx(cn) != 0) cn = nx(cn);
    }
    W16(cn + N_VIS, C.FLAG_ON);
}

// ---- neighbours and collisions ----

const Rect4 = [4]i32;

/// True if two rectangles {x0, y0, x1, y1} overlap (inclusive).
fn overlap(a: *const Rect4, b: *const Rect4) bool { // root 0x81A8
    const x0 = @max(a[0], b[0]);
    const y0 = @max(a[1], b[1]);
    const x1 = @min(a[2], b[2]);
    const y1 = @min(a[3], b[3]);
    return y1 >= y0 and x1 >= x0;
}

/// A probe rectangle from table tab, moved to (x, y).
fn rectAt(tab: u32, x: i32, y: i32) Rect4 {
    return .{ S16(tab) + x, S16(tab + 2) + y, S16(tab + 4) + x, S16(tab + 6) + y };
}

/// Finds what is next to chariot i on each side, ahead and behind (NB slots).
fn neighbours(i: i32) void { // 0xD611
    var a: [N_CHARIOTS]Rect4 = undefined;
    var b: [N_CHARIOTS]Rect4 = undefined;
    for (0..12) |k| W8(NB(0) + @as(u32, @intCast(k)), 0);
    for (0..N_CHARIOTS) |j| {
        a[j] = rectAt(PROBE_FRONT, S16(LAT(@intCast(j))), S16(SY(@intCast(j))));
        b[j] = rectAt(PROBE_SIDE, S16(LAT(@intCast(j))), S16(SY(@intCast(j))));
    }
    var s: u32 = 0;
    while (s < 6) : (s += 1) {
        const p = rectAt(PROBES + 8 * s, S16(LAT(i)), S16(SY(i)));
        var k: u32 = 0;
        var j: i32 = 0;
        while (j < N_CHARIOTS) : (j += 1) {
            if (j == i or !active(j)) continue;
            const ju: usize = @intCast(j);
            if (overlap(&p, &a[ju])) {
                if (2 * s + k < 12) W8(NB(0) + 2 * s + k, (j & 15) | 0x10);
                k += 1;
            }
            if (overlap(&p, &b[ju])) {
                if (2 * s + k < 12) W8(NB(0) + 2 * s + k, (j & 15) | 0x20);
                k += 1;
            }
        }
    }
}

/// Damages a chariot's car by n.
fn hurtChariot(i: i32, n: i32) void { // 0xD56E
    if (S8(CH(i, CF_STRENGTH)) > n) {
        W8(CH(i, CF_STRENGTH), U8(CH(i, CF_STRENGTH)) - n);
    } else W8(CH(i, CF_STRENGTH), 0);
    if (i == PLAYER) W16(HUD_CHARIOT, C.FLAG_ON);
    if (S8(CH(i, CF_STRENGTH)) <= 0 and lastCmdOf(i) != .crash) setCmd(i, .crash);
}

/// Tires a chariot's horses by n.
fn hurtHorses(i: i32, n: i32) void { // 0xD5C0
    if (S8(CH(i, CF_HORSES)) > n) {
        W8(CH(i, CF_HORSES), U8(CH(i, CF_HORSES)) - n);
    } else W8(CH(i, CF_HORSES), 0);
    if (i == PLAYER) W16(HUD_HORSES, C.FLAG_ON);
    W8(CH(i, CF_SPEED), @min(U8(CH(i, CF_MAX_SPEED)), U8(CH(i, CF_SPEED))));
}

/// Two chariots collide: the lighter one takes more damage.
fn bump(a: i32, b: i32, chariot: bool) void { // 0xB9F9: a's type decides
    var n: i32 = 0;
    for (0..2) |_| {
        const r = E.rng(100);
        if (U8(CRASH_CHANCE + @as(u32, @intCast(U8(CH(a, CF_TYPE))))) > r) n += 1;
    }
    if (n == 0) return;
    if (chariot) {
        hurtChariot(b, n);
    } else hurtHorses(b, 1);
}

/// Handles a bump with the chariot found in a neighbour slot.
fn bumpSlot(i: i32, slot: u32) void { // 0xB9A7
    if (!active(i)) return;
    var v = U8(NB(@intCast(slot)));
    const w = U8(NB(@intCast(slot)) + 1);
    if (w & 0x20 != 0 and v & 0x10 != 0) v = w;
    bump(i, v & 15, v & 0x20 != 0);
}

/// Leans into a neighbouring chariot to push it aside.
fn lean(i: i32, slot: u32) void { // 0xB8EC
    if (!active(i)) return;
    var v = U8(NB(@intCast(slot)));
    const w = U8(NB(@intCast(slot)) + 1);
    if (w & 0x10 != 0 and v & 0x20 != 0) v = w;
    if (v & 0x20 != 0) return hurtChariot(v & 15, 1);
    if (v & 0x10 == 0) return;
    const j = v & 15;
    const old = U8(CH(j, CF_SPEED));
    W8(CH(j, CF_SPEED), U8(CH(j, CF_SPEED)) + E.rng(10));
    if (U8(CH(j, CF_SPEED)) < MIN_SPEED) W8(CH(j, CF_SPEED), MIN_SPEED);
    W16(WHIPT(j), U16(FRAME));
    hurtHorses(j, 1);
    if (old != U8(CH(j, CF_SPEED)) and v == 3) W16(HUD_SPEED, C.FLAG_ON);
}

/// Speeds up by d unless something is ahead; true if done.
fn faster(i: i32, d: i32) bool { // 0xB802
    if (U8(NB(4)) != 0) return false;
    W8(CH(i, CF_SPEED), @max(U8(CH(i, CF_SPEED)) + d, MIN_SPEED));
    if (i == PLAYER) W16(HUD_SPEED, C.FLAG_ON);
    return true;
}

/// Slows down unless something is behind; true if done.
fn slower(i: i32) bool { // 0xB840
    if (U8(NB(5)) != 0) return false;
    W8(CH(i, CF_SPEED), @max(U8(CH(i, CF_SPEED)) - 5, MIN_SPEED));
    if (i == PLAYER) W16(HUD_SPEED, C.FLAG_ON);
    return true;
}

/// Moves one step to the right (outside) unless blocked; true if done.
fn goRight(i: i32) bool { // 0xB87E
    if (U8(NB(0)) != 0 or U8(NB(1)) != 0) return false;
    W16(LAT(i), @min(S16(LAT(i)) + 2, LAT_MAX));
    return true;
}

/// Moves one step to the left (inside) unless blocked; true if done.
fn goLeft(i: i32) bool { // 0xB8B6
    if (U8(NB(3)) != 0 or U8(NB(2)) != 0) return false;
    W16(LAT(i), @max(S16(LAT(i)) - 2, 0));
    return true;
}

// ---- per-frame chariot logic ----

/// Screen position of chariot i relative to ours; false if it is out of view.
fn placeOnScreen(i: i32) bool { // 0xBAF5: y from the distance to the player
    var d: i32 = @as(i16, @truncate(U16(PREV(PLAYER)) - U16(PREV(i))));
    if (d > 0) {
        if (d > 0xB8) d -= TRACK_LEN;
    } else if (d < -0xB8) d += TRACK_LEN;
    const y = d * 8 + 0x64;
    var cur = S16(SY(i));
    if (@abs(d) > 0x18 or (cur > 0xAA and y > 0xAA) or (cur < -0x16 and y < -0x16)) {
        W16(SY(i), y);
    } else {
        cur = std.math.clamp(cur, -0x16, 0xAA);
        const m: i32 = @intCast(@min(@abs(y - cur), 4));
        if (cur > y) {
            cur -= m;
        } else if (cur < y) cur += m;
        W16(SY(i), cur);
    }
    return S16(SY(i)) <= 0xAA and S16(SY(i)) >= -0x16;
}

/// A wrecked chariot stops; its horses run on without it.
fn wrecked(i: i32) void { // 0xB6FB
    const r2 = nx(nx(obj(i)));
    W16(r2 + N_VIS, 0);
    W16(nx(r2) + N_VIS, C.FLAG_ON);
    if (U16(CRASH_SEEN) == 0) {
        setCmd(i, .out);
        setLastCmd(i, .out);
        W16(CH(i, CF_ACTIVE), 0);
    }
    W8(CH(i, CF_WRECK), U8(CH(i, CF_WRECK)) + 1);
    if (U8(CH(i, CF_WRECK)) < 0x18) {
        if (U8(CH(PLAYER, CF_SPEED)) > 0x46) {
            _ = slower(i);
        } else _ = faster(i, E.rng(10) + 10);
        if (E.rng(2) == 0) {
            setCmd(i, .left);
            return;
        }
    } else if (i == PLAYER) {
        if (U16(AI_VISIBLE) == 0) {
            for (0..N_CHARIOTS) |j| W16(CH(@intCast(j), CF_ACTIVE), 0);
            W16(nx(nx(nx(obj(3)))) + N_VIS, 0);
            crashScene();
            return;
        }
        if ((U8(CH(i, CF_WRECK)) > 0x30 and U8(CH(i, CF_MAX_SPEED)) < U8(CH(i, CF_SPEED))) or U8(CH(i, CF_SPEED)) > 0x46) _ = slower(i);
    } else if (@divTrunc(U8(CH(i, CF_MAX_SPEED)), 3) < U8(CH(i, CF_SPEED))) _ = slower(i);
    setCmd(i, .right);
}

/// Carries out a chariot's command for this frame (steer, whip, slow, lean).
fn command(i: i32, oldy: i32) void { // 0xB490
    var cmd = cmdOf(i);
    if (cmd == .none or cmd == .left or cmd == .right) {
        if (cmd == .right) {
            if (!goRight(i) and U8(NB(1)) != 0) bumpSlot(i, 1);
        } else if (cmd == .left) {
            if (!goLeft(i) and U8(NB(2)) != 0) bumpSlot(i, 2);
        }
        if (S16(SY(i)) > oldy and U8(NB(5)) != 0) {
            W16(SY(i), oldy);
            bumpSlot(i, 5);
        }
        if (S16(SY(i)) < oldy and U8(NB(4)) != 0) {
            W16(SY(i), oldy);
            bumpSlot(U8(NB(4)) & 15, 5);
        }
    } else if (cmd == .slow) {
        if (!slower(i)) bumpSlot(i, 5);
    }
    const r1 = nx(obj(i));
    const r2 = nx(r1);
    const ready = (U16(r1 + N_VIS) != 0 and U8(r1 + N_CUR) == 0) or (U16(r2 + N_VIS) != 0 and U8(r2 + N_CUR) == 0);
    if (ready) {
        if (U8(CH(i, CF_MAX_SPEED)) < U8(CH(i, CF_SPEED))) {
            W8(CH(i, CF_SPEED), U8(CH(i, CF_MAX_SPEED)));
            if (i == PLAYER) W16(HUD_SPEED, C.FLAG_ON);
        }
        cmd = cmdOf(i);
        switch (cmd) {
            .none, .slow, .left, .right => pose(i, .none),
            .lean_left => if (U8(NB(3)) != 0) {
                lean(i, 3);
                pose(i, .lean_left);
            } else setCmd(i, .whip),
            .lean_right => if (U8(NB(0)) != 0) {
                lean(i, 0);
                pose(i, .lean_right);
            } else setCmd(i, .whip),
            .crash => {
                W16(r1 + N_VIS, 0);
                W16(r2 + N_VIS, C.FLAG_ON);
            },
            else => {},
        }
        if (cmdOf(i) == .whip and U8(NB(4)) == 0) { // the whip
            if (U8(CH(i, CF_HORSES)) != 0) {
                _ = faster(i, E.rng(10) + 10);
                W8(CH(i, CF_HORSES), U8(CH(i, CF_HORSES)) - 1);
                if (i == PLAYER) W16(HUD_HORSES, C.FLAG_ON);
            } else _ = faster(i, E.rng(10));
            pose(i, .whip);
            W16(WHIPT(i), U16(FRAME));
        }
        setLastCmd(i, cmdOf(i));
        setCmd(i, .none);
        if (lastCmdOf(i) == .crash) {
            setCmd(i, .wrecked);
        } else if (lastCmdOf(i) == .wrecked) {
            W16(r2 + N_VIS, 0);
            W16(nx(r2) + N_VIS, C.FLAG_ON);
            setCmd(i, .wrecked);
        }
    }
    objDraw(obj(i), S16(LAT(i)), S16(SY(i)));
}

/// One race frame: advances every chariot, scrolls the view and draws everything.
fn moveAndDraw() void { // 0xB1C0
    W16(AI_VISIBLE, 0);
    W16(FRAME, U16(FRAME) + 1);
    G.g_color = BACK;
    E.gfxTargetBg();
    E.gfxFillRect(0, VIEW_Y0, E.SCR_W - 1, VIEW_Y1);
    for (0..N_CHARIOTS) |i| W16(PREV(@intCast(i)), U16(POS(@intCast(i))));
    E.gfxSetClip(0, VIEW_Y0, E.SCR_W - 1, VIEW_Y1);
    specks(true);
    var i: i32 = 0;
    while (i < N_CHARIOTS) : (i += 1) {
        if (!active(i)) continue;
        neighbours(i);
        var v: i32 = undefined;
        if (U8(NB(4)) == 0) {
            v = U8(CH(i, CF_VELOCITY));
        } else v = @min(U8(CH(U8(NB(4)) & 15, CF_VELOCITY)), U8(CH(i, CF_VELOCITY)));
        if (U8(NB(5)) != 0) {
            const o = U8(CH(U8(NB(5)) & 15, CF_VELOCITY));
            if (o >= v) v = o;
        }
        W16(CH(i, CF_DIST), U16(CH(i, CF_DIST)) + v);
        W16(POS(i), @divTrunc(U16(CH(i, CF_DIST)), DIST_PER_POINT));
        if (U16(POS(i)) >= TRACK_LEN) {
            W16(CH(i, CF_DIST), U16(CH(i, CF_DIST)) - LAP_DIST);
            W16(POS(i), U16(POS(i)) - TRACK_LEN);
            W8(CH(i, CF_LAPS), U8(CH(i, CF_LAPS)) + 1);
            if (S8(CH(i, CF_LAPS)) > S8(LEADLAP)) {
                W16(HUD_LAPS, C.FLAG_ON);
                W8(LEADLAP, U8(LEADLAP) + 1);
                if (S8(LEADLAP) == 2) { // last lap: a white mark at the line
                    E.gfxSetClip(0, 0, E.SCR_W - 1, E.SCR_H - 1);
                    G.g_color = E.COL_WHITE;
                    E.gfxLine(0x78, 0x16, 0x78, 0x1C);
                    E.gfxSetClip(0, VIEW_Y0, E.SCR_W - 1, VIEW_Y1);
                }
            }
        }
        if (U8(CH(i, CF_LAPS)) == 3 and lastCmdOf(i) != .out) {
            setLastCmd(i, .out);
            W16(FIN(i), U16(FRAME));
        }
        const oldy = S16(SY(i));
        const vis = placeOnScreen(i);
        W16(CRASH_SEEN, if (vis) 0xFFFF else 0);
        if (i != PLAYER) {
            W16(AI_VISIBLE, U16(AI_VISIBLE) | @as(i32, if (vis) 0xFFFF else 0));
            if (!vis and lastCmdOf(PLAYER) == .wrecked) {
                setCmd(i, .out);
                setLastCmd(i, .out);
                W16(CH(i, CF_ACTIVE), 0);
            }
        }
        if (lastCmdOf(i) == .wrecked) wrecked(i);
        if (active(i)) command(i, oldy);
    }
    E.gfxSetClip(0, 0, E.SCR_W - 1, E.SCR_H - 1);
    E.gfxTargetScreen();
    E.gfxCopyBg(0, VIEW_Y0, E.SCR_W - 1, VIEW_Y1);
    E.gfxCopyBg(0x68, 0x16, 0x113, 0x27);
    var racing: i32 = 0;
    i = 0;
    while (i < N_CHARIOTS) : (i += 1) { // dots on the overview
        if (!active(i) or U8(CH(i, CF_LAPS)) == 3) continue;
        racing += 1;
        G.g_color = @intCast(U16(PLACE_COLOURS + 2 * @as(u32, @intCast(i))));
        const p: usize = @intCast(@rem(U16(POS(i)), TRACK_LEN));
        if (s_track[p][0] != -1) E.gfxPutPixel(s_track[p][0], s_track[p][1]);
    }
    const last = lastCmdOf(PLAYER);
    if (!active(PLAYER) or last == .out) {
        W16(OVER, C.FLAG_ON);
    } else if (racing == 1 and last != .wrecked and last != .crash) {
        W16(OVER, C.FLAG_ON);
        W16(FIN(PLAYER), U16(FRAME) + 1);
    }
}

/// Whether track index pos is just before a turn / in a turn.
fn beforeTurn(pos: i32) bool {
    return pos > 0x152 or (pos > 0x8E and pos < 0xAC);
}
fn inTurn(pos: i32) bool {
    return (pos != 0 and pos < 0x2A) or (pos > 0xAC and pos < 0xD5);
}
/// The lane (x >> 4, keeping the sign) of chariot i.
fn laneOf(i: i32) i32 {
    const lat = S16(LAT(i));
    const lane: i32 = @intCast(@abs(lat) >> 4);
    return if (lat < 0) -lane else lane;
}

/// The turns: lane-dependent slowdown, skidding at speed, and crashes.
fn turns() void { // 0xD1AA
    var i: i32 = 0;
    while (i < N_CHARIOTS) : (i += 1) {
        if (!active(i) or lastCmdOf(i) == .crash or cmdOf(i) == .crash) continue;
        const pos = U16(POS(i));
        const before = beforeTurn(pos);
        const in = inTurn(pos);
        const r1 = nx(obj(i));
        if (!in and !before) {
            const v = @max(S8(CH(i, CF_SKID)) - 3, 0);
            W8(CH(i, CF_SKID), v);
            W8(r1 + N_DX, v);
            W8(CH(i, CF_VELOCITY), U8(CH(i, CF_SPEED)));
            continue;
        }
        const lane: i32 = @as(u8, @truncate(@as(u32, @bitCast(laneOf(i)))));
        const safe: u8 = @truncate(@as(u32, @bitCast((lane + 15) * 4)));
        if (in) {
            const sp = U8(CH(i, CF_SPEED));
            const q = @divTrunc(U8(LANE_SLOWDOWN + @as(u32, @intCast(lane))) * sp, ((-15) - lane) * 4);
            W8(CH(i, CF_VELOCITY), @as(i32, @as(u8, @truncate(@as(u32, @bitCast(q))))) + sp);
        }
        const over: i32 = @as(i8, @bitCast(safe -% @as(u8, @intCast(U8(CH(i, CF_SPEED))))));
        var t: i32 = if (over > 0) 15 - @min(@divTrunc(over, 4), 15) else 15;
        var cs = S8(CH(i, CF_SKID));
        if (t > cs) {
            cs = @min(cs + 3, t);
        } else if (t < cs) cs = @max(cs - 3, t);
        if (cs < 0) cs = 0;
        W8(CH(i, CF_SKID), cs);
        if (over < 0) {
            t = @as(u8, @truncate(@as(u32, @bitCast(-over))));
            if (in and E.rng(15) < @as(i8, @bitCast(@as(u8, @intCast(t))))) setCmd(i, .crash); // too fast in the turn: crash
        }
        const ts: i32 = @as(i8, @bitCast(@as(u8, @intCast(t))));
        if (in and ts > 8) {
            neighbours(i);
            const a = U8(NB(1));
            const b = U8(NB(1) + 1);
            if (lastCmdOf(i) != .wrecked) {
                var o: i32 = -1;
                if (a & 0x20 != 0) {
                    o = a & 15;
                } else if (b & 0x20 != 0) o = b & 15;
                if (o >= 0) {
                    bump(i, o, true);
                    bump(o, i, true);
                }
            }
            if (a == 0 and b == 0 and lane < 14) W16(LAT(i), S16(LAT(i)) + @divTrunc(ts, 8) + 1); // carried outwards
        }
        W8(r1 + N_DX, @min(U8(CH(i, CF_SKID)), 15));
    }
}

/// AI: swerves right around a chariot in the way; true if it did.
fn dodgeRight(i: i32) bool { // 0xDDED
    const ui: u32 = @intCast(i);
    if (U8(NB(1)) & 15 == 3) {
        setCmd(i, .right);
        setDodge(ui, .right);
    } else if (U8(NB(0)) & 15 == 3) {
        setCmd(i, .lean_right);
        setDodge(ui, .none);
    } else return false;
    W8(DODGE_TIMER + ui, 0x19);
    return true;
}

/// AI: swerves left around a chariot in the way; true if it did.
fn dodgeLeft(i: i32) bool { // 0xDE40
    const ui: u32 = @intCast(i);
    if (U8(NB(2)) & 15 == 3) {
        setCmd(i, .left);
        setDodge(ui, .left);
    } else if (U8(NB(3)) & 15 == 3) {
        setCmd(i, .lean_left);
        setDodge(ui, .none);
    } else return false;
    W8(DODGE_TIMER + ui, 0x19);
    return true;
}

/// Gives an AI chariot a steering command, optionally held for a while.
fn steer(i: i32, cmd: Command, hold: bool) void {
    const ui: u32 = @intCast(i);
    setCmd(i, cmd);
    setDodge(ui, cmd);
    if (hold) W8(DODGE_TIMER + ui, 0x19);
}

/// Distance raced by chariot i (laps and track index, 16 bits).
fn raced(i: i32) i32 {
    return ((S8(CH(i, CF_LAPS)) + 1) * 0x170 + U16(PREV(i))) & 0xFFFF;
}

/// The opponents' driving: speed by style and skill, dodging, lane choice.
fn ai() void { // 0xDAEA
    var lead: i32 = 0;
    var i: i32 = 0;
    while (i < N_CHARIOTS) : (i += 1) lead = @max(lead, raced(i));
    i = 0;
    while (i < PLAYER) : (i += 1) {
        const ui: u32 = @intCast(i);
        const last = lastCmdOf(i);
        if (!active(i) or last == .crash or last == .wrecked) continue;
        const pos = U16(POS(i));
        const before = beforeTurn(pos);
        const in = inTurn(pos);
        var behind = false;
        if (raced(i) < lead) {
            behind = true;
            if (lastCmdOf(PLAYER) == .wrecked) {
                setCmd(i, .slow);
                continue;
            }
        }
        const lane = @min(laneOf(i), 15);
        const lane8: u8 = @truncate(@as(u32, @bitCast(lane)));
        const safe: i32 = @as(u8, @truncate(@as(u32, @bitCast((lane + 14) * 4))));
        neighbours(i);
        if (!before and !in) {
            if (U8(DODGE_TIMER + ui) != 0) {
                W8(DODGE_TIMER + ui, U8(DODGE_TIMER + ui) - 1);
                if (U8(DODGE_TIMER + ui) == 0) setDodge(ui, .none);
                setCmd(i, @enumFromInt(E.dsU8(DODGE_DIR + ui)));
                continue;
            }
            if (dodgeRight(i) or dodgeLeft(i)) continue;
            if (U8(NB(4)) != 0) {
                steer(i, if (lane8 < 7) .right else .left, true);
                continue;
            }
            if (!behind and @as(u8, @truncate(@as(u32, @intCast(U8(CH(i, CF_MAX_SPEED)) + 10)))) <= U8(CH(i, CF_SPEED))) { // the leader wanders
                const r = E.rng(10);
                steer(i, if (r > 6) .right else if (r > 2) .left else .none, true);
                continue;
            }
            if (lane8 > 10 and E.rng(2) == 0) {
                steer(i, .left, true);
                continue;
            }
            setCmd(i, .whip);
            setDodge(ui, .none);
            continue;
        }
        const r = E.rng(100) - U8(AI_SKILL_OF + ui);
        const a: i32 = @intCast(@abs(r));
        const tgt = AI_TARGET + ui;
        var odds: i32 = 0;
        switch (E.difficulty(.race)) { // race difficulty
            0 => {
                if (r < 0) {
                    const st = U8(AI_STYLE + ui);
                    if (st <= 2) {
                        W8(tgt, E.rng(a) + safe);
                        W8(tgt, U8(tgt) - (if (st == 0) a >> 2 else if (st == 1) @divTrunc(a, 2) else (3 * a) >> 2));
                    }
                } else W8(tgt, safe);
            },
            1 => {
                if (r < 0) {
                    const st = U8(AI_STYLE + ui);
                    if (st <= 2) {
                        W8(tgt, E.rng(a) + safe);
                        W8(tgt, U8(tgt) - (if (st == 0) a >> 3 else if (st == 1) a >> 2 else (3 * a) >> 3));
                    }
                } else W8(tgt, safe);
                odds = 3;
            },
            2 => {
                W8(tgt, safe);
                odds = 8;
            },
            3 => {
                W8(tgt, safe);
                odds = 4;
            },
            else => {},
        }
        if (odds != 0 and E.rng(odds) == 0) setCmd(i, .left);
        if (U8(tgt) < U8(CH(i, CF_SPEED))) W8(CH(i, CF_SPEED), U8(tgt));
        if (U8(CH(i, CF_SPEED)) < MIN_SPEED) W8(CH(i, CF_SPEED), MIN_SPEED);
    }
}

// ---- player input (0xCEFC) ----

/// Sets bits in MOUSE_MOVED.
fn moved(bits: i32) void {
    W8(MOUSE_MOVED, U8(MOUSE_MOVED) | bits);
}

/// Reads the player's keys and mouse: speed, steering, whip.
fn input() void {
    const key = E.platPollKey();
    var cmd: ?Command = null;
    var mx: i32 = 0;
    var my: i32 = 0;
    if (key < 0) E.intro_vars.g_quit = true;
    if (!active(PLAYER) or lastCmdOf(PLAYER) == .crash or cmdOf(PLAYER) == .crash) return;
    const b = E.platMouse(&mx, &my);
    W8(MOUSE_MOVED, 0);
    const dx = S16(MOUSE_CENTRE_X) - mx;
    const dy = S16(MOUSE_CENTRE_Y) - my;
    const outside = mx < 0x14 or mx > 0x12C or my < 0x14 or my > 0xB4;
    if (outside) {
        E.platMouseWarp(MOUSE_HOME_X, MOUSE_HOME_Y);
        W16(MOUSE_CENTRE_X, MOUSE_HOME_X);
        W16(MOUSE_CENTRE_Y, MOUSE_HOME_Y);
    }
    const ax = @abs(dx);
    const ay = @abs(dy);
    if (ay < ax) {
        if (ax > 2) {
            if (dx < 0) {
                moved(1);
            } else if (dx > 0) moved(2);
        }
    } else if (ay > 2) {
        if (dy < 0) {
            moved(8);
        } else if (dy > 0) moved(4);
    }
    if (b != 0) cmd = if (b & 3 == 3) .whip else if (b & 2 != 0) .lean_right else .lean_left; // both: whip, right/left: lean
    if (!outside) {
        W16(MOUSE_CENTRE_X, mx);
        W16(MOUSE_CENTRE_Y, my);
    }
    const d = E.platDirs();
    if (d != E.Dirs{}) {
        if (d.up) {
            moved(4);
            if (lastCmdOf(PLAYER) == .none) cmd = if (d.right) .lean_right else if (d.left) .lean_left else .whip;
        } else {
            if (d.down) moved(8);
            if (d.left) {
                moved(2);
            } else if (d.right) moved(1);
        }
    }
    const m = U8(MOUSE_MOVED);
    if (m & 2 != 0) {
        setCmd(PLAYER, .left);
    } else if (m & 1 != 0) {
        setCmd(PLAYER, .right);
    } else if (m & 8 != 0) setCmd(PLAYER, .slow);
    if (cmd) |c| setCmd(PLAYER, c);
}

// ---- HUD (0xD3F2) ----

/// Fills a HUD bar: w pixels in colour col from x0, the rest up to x1 in grey.
fn bar(col: u16, x0: i32, y0: i32, w: i32, x1: i32, y1: i32) void {
    G.g_color = col;
    E.gfxFillRect(x0, y0, w + x0, y1);
    G.g_color = 7;
    E.gfxFillRect(w + x0, y0, x1, y1);
}

/// Draws the speed bar (S) of the HUD.
fn hudSpeed() void { // 0xD430 / 0xD483
    if (lastCmdOf(PLAYER) == .wrecked) return;
    bar(2, 0x0E, 0xB7, @max(@divTrunc(0x6E * U8(CH(PLAYER, CF_SPEED)), 0x82), 0), 0x7C, 0xBA);
    const l: i32 = @min(@as(i32, @intCast(@abs(S16(LAT(PLAYER))) >> 4)), 15);
    const x = @divTrunc(@as(i32, @as(u8, @truncate(@as(u32, @intCast((l + 15) * 4))))) * 0x6E, 0x82) + 0x0D; // the safe speed for this lane
    G.g_color = 4;
    E.gfxLine(x, 0xB7, x, 0xBA);
}

/// Draws the horses bar (H) of the HUD.
fn hudHorses() void { // 0xD4CA
    if (lastCmdOf(PLAYER) == .wrecked) return;
    bar(4, 0xC7, 0xB3, @max(@divTrunc(0x6E * S8(CH(PLAYER, CF_HORSES)), 0x3C), 0), 0x135, 0xB5);
}

/// Draws the chariot bar (C) of the HUD.
fn hudChariot() void { // 0xD51C
    if (lastCmdOf(PLAYER) == .wrecked) return;
    bar(1, 0xC7, 0xBC, @max(@divTrunc(0x6E * S8(CH(PLAYER, CF_STRENGTH)), 0x14), 0), 0x135, 0xBE);
}

/// Draws the lap counter of the HUD.
fn hudLaps() void { // 0xD3C2
    draw(&s_laps, @max(S8(LEADLAP), 0), 0x86, 0xB9);
}

/// Redraws the parts of the HUD that changed.
fn hud(clear: bool) void { // 0xD3F2
    hudSpeed();
    if (U16(HUD_HORSES) != 0) hudHorses();
    if (U16(HUD_CHARIOT) != 0) hudChariot();
    if (U16(HUD_LAPS) != 0) hudLaps();
    if (clear) {
        W16(HUD_CHARIOT, 0);
        W16(HUD_HORSES, 0);
        W16(HUD_SPEED, 0);
        W16(HUD_LAPS, 0);
    }
}

// ---- the player is thrown out (0xD768) ----

/// Clears the track view.
fn viewClear() void { // 0xDA5E
    G.g_color = BACK;
    E.gfxFillRect(0, VIEW_Y0, E.SCR_W - 1, VIEW_Y1);
    specks(false);
}

/// One frame of the crash scene; true if Esc was pressed.
fn crashFrame() bool {
    var esc = false;
    while (true) {
        const k = E.platPollKey();
        if (k == 0) break;
        if (k == E.KEY_ESC) esc = true;
        if (k < 0) {
            E.intro_vars.g_quit = true;
            esc = true;
        }
    }
    waitTicks(7);
    E.gfxTargetScreen();
    E.gfxCopyBg(0, VIEW_Y0, E.SCR_W - 1, VIEW_Y1);
    return esc or E.intro_vars.g_quit;
}

/// Plays the crash animation of the player's chariot.
fn crashScene() void {
    E.musicStop();
    var path: u32 = undefined;
    var frames: u32 = undefined;
    var n: i32 = undefined;
    var man0: i32 = undefined;
    var fall: bool = undefined;
    if (E.rng(2) != 0) {
        path = 0x8B3A;
        frames = 0x8B04;
        n = 0x1C;
        man0 = 0;
        fall = false;
    } else {
        path = 0x8B72;
        frames = 0x8B20;
        n = 0x1A;
        man0 = 0x19;
        fall = true;
    }
    const ox = S16(LAT(PLAYER));
    var oy = S16(SY(PLAYER));
    const x = ox + 9;
    const y = oy + 0x1D;
    E.gfxSetClip(0, VIEW_Y0, E.SCR_W - 1, VIEW_Y1);
    const step = @divTrunc(U8(CH(PLAYER, CF_SPEED)) << 3, 0x4B);
    const h = @divTrunc(0xAA - y, 2) + 0xF;
    var hx = x - 2 * h - 0x13;
    var hy = y + 2 * (h + 6);
    var stop = false;
    var s: i32 = 0;
    while (s < h and !stop) : (s += 1) { // the horses run away
        E.timerMark(0);
        E.gfxTargetBg();
        viewClear();
        if (oy >= -0x16) {
            oy -= step;
            objDraw(obj(3), ox, oy);
        }
        draw(&s_med, MED_WHEEL, x + 0x0E, y + 6);
        draw(&s_med, s & 1, hx, hy);
        hx += 2;
        hy -= 2;
        stop = crashFrame();
    }
    s = 0;
    while (!stop and s < n) : (s += 1) { // the driver tumbles
        const us: u32 = @intCast(s);
        E.timerMark(0);
        E.gfxTargetBg();
        viewClear();
        if (s <= 7) draw(&s_med, MED_WHEEL, x + 0x0E, y + 6);
        if (!fall and s > 0x13) draw(&s_med, MED_WHEEL, x - 9, y + 7);
        draw(&s_med, U8(frames + us), S8(path + 2 * us) + x, S8(path + 2 * us + 1) + y);
        stop = crashFrame();
    }
    hx += 0x1B;
    hy -= 0x12;
    if (fall) {
        hx += 9;
        hy -= 2;
    }
    s = 0;
    while (!stop and hx < 0x13F and hy > 0x15) { // and limps off
        s += 1;
        E.timerMark(0);
        E.gfxTargetBg();
        viewClear();
        if (!fall) draw(&s_med, MED_WHEEL, x - 9, y + 7);
        draw(&s_med, (s & 1) + man0, hx, hy);
        hx += 2;
        hy -= 2;
        stop = crashFrame();
    }
    E.gfxTargetScreen();
    viewClear();
    E.gfxSetClip(0, 0, E.SCR_W - 1, E.SCR_H - 1);
}

// ---- roster, menus, parade ----

/// Makes a new opponent: home province, chariot type, style and skill.
fn newOpponent(i: i32) void { // 0xDA8A
    const ui: u32 = @intCast(i);
    W8(CH(i, CF_HOME), E.rng(C.N_PROVINCES));
    W8(CH(i, CF_TYPE), E.rng(3));
    const st = E.rng(4);
    W8(AI_STYLE + ui, if (st == 3) 1 else st);
    W8(AI_SKILL_OF + ui, E.rng(0xB) + @as(i32, game.race_skill) - 5);
}

/// u16 string pointer number i of a table at DS:table.
fn tableStr(table: u32, i: i32) []const u8 {
    return E.dsStr(E.dsU16(table + 2 * @as(u32, @intCast(i))));
}

/// Draws one opponent's box in the roster: name, chariot type, colour, style.
fn roster(i: i32) void { // 0xCDFE
    const ui: u32 = @intCast(i);
    const x = S16(ROSTER_XY + 4 * ui);
    const y = S16(ROSTER_XY + 2 + 4 * ui);
    E.gfxBevelBox(C.PANEL_COLOR, x, y, x + 0x64, y + 0x50);
    const cx = x + 0x32;
    const lh = U8(ds.FONT_HEIGHT) + U8(ds.FONT_LEADING) + 6;
    G.g_text_color = @intCast(U16(PLACE_COLOURS + 2 * ui));
    E.textDrawCentered(C.LOCATION_NAMES[@intCast(U8(CH(i, CF_HOME)))], cx, y + 6);
    if (i != PLAYER) E.textDrawCentered(tableStr(STYLE_NAMES, U8(AI_STYLE + ui)), cx, y + lh);
    E.textDrawCentered(tableStr(TYPE_NAMES, U8(CH(i, CF_TYPE))), cx, y - lh + 0x50);
    draw(&s_race, U8(CHARIOT_PIC + @as(u32, @intCast(U8(CH(i, CF_TYPE))))), x + 0x21, y + 0x24);
}

/// Draws a chariot in the parade (car, horses, wheel animation).
fn chariotPic(t: i32, x: i32, anim: i32) void { // 0xC26D
    draw(&s_race2, t + 5, x + 0x32, 0x8E);
    draw(&s_race2, anim + 8, x, 0x82);
    draw(&s_race2, (anim & 1) + 14, x + 0x43, 0x9E);
}

/// Animates the crowd in the parade gallery.
fn crowd() void { // 0xC2C9
    draw(&s_race2, U16(CROWD_FRAME), 0x124, 0x23);
    W16(CROWD_FRAME, U16(CROWD_FRAME) + 1);
    if (S16(CROWD_FRAME) >= 5) W16(CROWD_FRAME, 0);
}

/// Draws one parade frame on the background.
fn paradeFrame() void {
    E.gfxTargetBg();
    blitEst();
    crowd();
}

/// Prepares the gallery picture for the parades.
fn gallerySetup() void {
    G.g_color = E.COL_BLACK;
    E.gfxTargetBg();
    E.gfxFillRect(0, 0, E.SCR_W - 1, E.SCR_H - 1);
    E.gfxDrawPic(&s_gallery.pic, 0, 0);
    blitEst();
    present();
    E.uiWaitRelease();
}

/// The parade before the race: our chariot drives past the crowd.
fn parade() void { // 0xBE40: one chariot enters
    if (!s_have_gallery) return;
    E.musicPlay(2);
    gallerySetup();
    var x: i32 = 0x14B;
    var a: i32 = 0;
    var stop = false;
    while (!stop and !E.intro_vars.g_quit) {
        E.timerMark(0);
        paradeFrame();
        x -= 6;
        chariotPic(0, x, a);
        if (x <= 0x38) break;
        a += 1;
        if (a >= 4) a = 0;
        waitTicks(7);
        present();
        if (keyOrClick()) stop = true;
    }
    var sx: i32 = 0x3E;
    a = 0;
    while (!stop and !E.intro_vars.g_quit) {
        E.timerMark(0);
        paradeFrame();
        chariotPic(0, sx - 8, a + 4);
        waitTicks(7);
        present();
        if (E.rng(0x19) == 0) {
            a = (a + 1) & 1;
            if (sx > 0x3E) {
                sx -= 1;
            } else sx += 1;
        }
        if (keyOrClick()) stop = true;
    }
    E.gfxTargetScreen();
    E.musicStop();
    E.uiWaitRelease();
}

/// The victory parade (kind 1 = after the end summary: the triumph).
fn victory(kind: i32) void { // 0xBF9A
    if (!s_have_gallery) return;
    var n: usize = 4;
    var hi: usize = 3;
    var ty: [10]i32 = undefined;
    var x: [10]i32 = undefined;
    var on: [10]bool = undefined;
    var an: [10]i32 = undefined;
    var stop = false;
    if (kind == 1) {
        n = 10;
        hi = 9;
        E.musicPlay(0);
        for (0..10) |i| ty[i] = E.rng(3);
    } else {
        E.musicPlay(2);
        for (0..N_CHARIOTS) |i| ty[i] = U8(CH(@intCast(i), CF_TYPE));
    }
    for (0..n) |i| {
        x[i] = 0x14B + 0x5A * @as(i32, @intCast(i));
        on[i] = true;
        an[i] = 0;
    }
    x[hi] += 0x2D;
    ty[hi] = 0;
    gallerySetup();
    while (!stop and !E.intro_vars.g_quit and x[hi] > 0x38) {
        E.timerMark(0);
        paradeFrame();
        for (0..n) |i| {
            if (!on[i]) continue;
            x[i] -= 6;
            chariotPic(ty[i], x[i], an[i]);
            if (kind == 1 and i == hi) draw(&s_race2, RACE2_LAUREL, x[i] + 0x32, 0x8E);
            if (x[i] <= -0x5A) on[i] = false;
            an[i] += 1;
            if (an[i] >= 4) an[i] = 0;
        }
        waitTicks(7);
        present();
        if (keyOrClick()) stop = true;
    }
    var ph: i32 = 0;
    var cnt: i32 = 0;
    an[hi] = 0;
    while (!stop and !E.intro_vars.g_quit) {
        E.timerMark(0);
        paradeFrame();
        if (ph < 4) {
            chariotPic(ph + 0x0B, x[hi], an[hi] + 4);
            if (kind == 1) draw(&s_race2, RACE2_CROWN + ph, x[hi] + 0x32, 0x8E);
        } else {
            chariotPic(0, x[hi], an[hi] + 4);
            if (kind == 1) draw(&s_race2, RACE2_LAUREL, x[hi] + 0x32, 0x8E);
        }
        waitTicks(7);
        present();
        cnt += 1;
        if (U8(PARADE_PHASES + @as(u32, @intCast(ph))) < cnt) ph += 1;
        if (ph <= 4 and E.rng(0xF) == 0) {
            an[hi] = (an[hi] + 1) & 1;
            if (x[hi] > 0x38) {
                x[hi] -= 1;
            } else x[hi] += 1;
        }
        if (keyOrClick() or cnt > 0x4B) stop = true;
    }
    if (kind != 1) E.musicStop();
    E.gfxTargetScreen();
    E.uiWaitRelease();
}

/// Builds the track's lateral offsets from the waypoint table.
fn buildTrack() void { // 0xCC16
    var n: usize = 0;
    var px = S16(WAYPOINTS) + 1;
    var py = S16(WAYPOINTS + 2);
    const put = struct {
        fn f(k: *usize, x: i32, y: i32) void {
            s_track[k.*] = .{ @truncate(x), @truncate(y) };
            k.* += 1;
        }
    }.f;
    var b: u32 = WAYPOINTS;
    while (b < ROSTER_XY) : (b += 4) {
        const bx = S16(b);
        const by = S16(b + 2);
        if (bx == -1) {
            var k: i32 = 0;
            while (k < 2 and n < TRACK_LEN) : (k += 1) put(&n, -1, -1);
            px = S16(b + 4);
            py = S16(b + 6);
            continue;
        }
        if (@abs(px - bx) > 1) {
            if (bx < px) {
                var v = px;
                while (v >= bx and n < TRACK_LEN) : (v -= 1) put(&n, v, by);
            } else {
                var v = px;
                while (v <= bx and n < TRACK_LEN) : (v += 1) put(&n, v, by);
            }
        } else if (@abs(py - by) > 1) {
            if (by < py) {
                var v = py;
                while (v >= by and n < TRACK_LEN) : (v -= 1) put(&n, bx, v);
            } else {
                var v = py;
                while (v <= by and n < TRACK_LEN) : (v += 1) put(&n, bx, v);
            }
        } else if (n < TRACK_LEN) put(&n, bx, by);
        px = bx;
        py = by;
    }
    while (n < TRACK_LEN) put(&n, -1, -1);
    for (0..N_CHARIOTS) |i| {
        W16(PREV(@intCast(i)), 0xDC);
        W16(POS(@intCast(i)), 0xDC);
    }
}

/// Frees the race sprite sets.
fn freeSprites() void { // 0xBD24
    E.spritesFree(&s_med);
    E.spritesFree(&s_laps);
    E.spritesFree(&s_race);
}

/// Frees the gallery picture and its sprites.
fn freeGallery() void { // 0xC2F2
    if (!s_have_gallery) return;
    E.picFree(&s_gallery);
    E.spritesFree(&s_race2);
    s_have_gallery = false;
}

/// Loads raceest.cbm (background slot 3) and the gallery for the parades.
fn loadGallery(a: *const E.Archive) void { // 0xBDD4
    s_have_gallery = false;
    s_est_h = 0;
    var est: E.PicFile = undefined;
    if (!E.picLoad(&est, a, "raceest.cbm")) return;
    E.gfxExpandPic(&est.pic, &s_tmp);
    const y0: usize = @intCast(@max(est.pic.y, 0)); // the slot keeps the picture's own rows
    s_est_h = @min(est.pic.h, E.SCR_H - EST_Y);
    if (y0 + s_est_h > E.SCR_H) s_est_h = E.SCR_H - y0;
    @memcpy(s_est[0 .. E.SCR_W * s_est_h], s_tmp[y0 * E.SCR_W ..][0 .. E.SCR_W * s_est_h]);
    E.picFree(&est);
    if (E.picLoad(&s_gallery, a, "gallery1.cbm")) {
        if (E.spritesLoad(&s_race2, a, "race2")) {
            s_have_gallery = true;
        } else E.picFree(&s_gallery);
    }
}

/// Loads the race pictures and sprites (archive MRACE); false on failure.
fn loadAll() bool { // 0xBC45 + 0xBDD4
    var a: E.Archive = undefined;
    if (!E.arcOpen(&a, "MRACE")) return false;
    const race_ok = E.spritesLoad(&s_race, &a, "race");
    const laps_ok = E.spritesLoad(&s_laps, &a, "laps");
    var ok = race_ok and laps_ok;
    _ = E.spritesLoad(&s_med, &a, "med");
    if (ok) {
        var i: i32 = 0;
        while (i < N_CHARIOTS) : (i += 1) {
            var k: u8 = 0;
            objInit(obj(i), @intCast(U16(TREE_NODES + 2 * @as(u32, @intCast(i)))), &k);
        }
    }
    loadGallery(&a);
    if (ok and !E.picLoad(&s_circus, &a, "circus.cbm")) ok = false;
    E.arcClose(&a);
    if (!ok) {
        freeSprites();
        freeGallery();
    }
    return ok;
}

/// Shows the talents in the Rome panel as if `shown` were the current amount.
fn showMoney(shown: i32) void { // 0x3510 + 0x6F30(0) + 0x44E3
    const t = @as(i32, game.talents);
    game.talents = t16(shown);
    E.provinceInfoRefresh(0);
    game.talents = t16(t);
}

/// The Skulduggery menu: bribe a driver, drug the horses, ask the Vestals.
fn skulduggery() void { // 0xC760
    const saved = @as(i32, game.talents);
    var spent: i32 = 0;
    var done = false;
    game.talents = t16(U16(TALENTS_LEFT));
    E.menuDraw(M_SKULDUGGERY, .panel);
    while (!done and !E.intro_vars.g_quit) {
        showMoney(@as(i32, game.talents));
        const r = E.menuSelect(Skulduggery, M_SKULDUGGERY);
        switch (r) {
            .bribe => blk: {
                if (@as(i32, game.talents) < BRIBE_COST) break :blk E.messageBox(tableStr(MSG_NO_TALENTS, 0));
                if (U8(BRIBES) >= 3) break :blk E.messageBox(text_import.get_fixed_string(.all_opponents_bribed));
                game.talents -|= BRIBE_COST;
                spent += BRIBE_COST;
                var buf: E.Text(128) = .{};
                _ = buf.append(tableStr(COLOUR_NAMES, U8(BRIBES))).append(tableStr(MSG_BRIBED, 0));
                const who = U8(BRIBES);
                W8(CH(who, CF_MAX_SPEED), U8(CH(who, CF_MAX_SPEED)) - E.rng(10));
                W8(BRIBES, U8(BRIBES) + 1);
                E.messageBox(buf.z());
            },
            .herbs => blk: {
                if (@as(i32, game.talents) < HERBS_COST) break :blk E.messageBox(tableStr(MSG_NO_TALENTS, 0));
                if (U16(HERBS_USED) != 0) break :blk E.messageBox(tableStr(MSG_ONLY_ONCE, 0));
                W16(HERBS_USED, C.FLAG_ON);
                game.talents -|= HERBS_COST;
                spent += HERBS_COST;
                E.messageBox(tableStr(MSG_HERBS, 0));
                W8(CH(PLAYER, CF_MAX_SPEED), U8(CH(PLAYER, CF_MAX_SPEED)) + E.rng(10));
            },
            .vestals => blk: {
                if (@as(i32, game.talents) < VESTALS_COST) break :blk E.messageBox(tableStr(MSG_NO_TALENTS, 0));
                if (U16(VESTALS_USED) != 0) break :blk E.messageBox(tableStr(MSG_ONLY_ONCE, 0));
                W16(VESTALS_USED, C.FLAG_ON);
                game.talents -|= VESTALS_COST;
                spent += VESTALS_COST;
                E.messageBox(tableStr(MSG_VESTALS, 0));
                W8(CH(PLAYER, CF_HORSES), U8(CH(PLAYER, CF_HORSES)) + E.rng(10) + 10);
            },
            _ => done = true, // Done / Esc
        }
        if (@intFromEnum(r) != E.MENU_CANCEL) E.menuHilite(M_SKULDUGGERY, @intFromEnum(r), 0);
    }
    W16(TALENTS_LEFT, @as(i32, game.talents));
    game.talents = t16(saved - spent);
}

/// The betting menu: bet in steps of 10 talents, up to 100.
fn betting() void { // 0xC8BE
    var done = false;
    E.menuDraw(M_BET, .panel);
    while (!done and !E.intro_vars.g_quit) {
        W16(TALENTS_LEFT, @as(i32, game.talents) - U16(BET));
        showMoney(U16(TALENTS_LEFT));
        var buf: E.Text(80) = .{};
        _ = buf.append(text_import.get_fixed_string(.your_bet)).d(U16(BET)).append(text_import.get_fixed_string(.talents_odds))
            .d(game.race_odds[@intCast(U8(CH(PLAYER, CF_TYPE)))]).append(text_import.get_fixed_string(.to_1));
        G.g_color = C.PANEL_COLOR;
        E.gfxFillRect(0x0A, 0x96, 0x91, 0xB4);
        E.textDrawCentered(buf.z(), 0x4E, 0x96);
        const lim = @min(@as(i32, game.talents), BET_MAX);
        const r = E.menuRun(M_BET);
        switch (r) {
            0 => W16(BET, addCap(U16(BET), BET_STEP, lim)),
            1 => W16(BET, subFloor(U16(BET), BET_STEP, 0)),
            2 => W16(BET, lim),
            else => done = true,
        }
        if (r != E.MENU_CANCEL) E.menuHilite(M_BET, r, 0);
    }
}

/// Draws the circus picture with an empty track view.
fn circus() void {
    E.gfxDrawPic(&s_circus.pic, 0, 0);
    G.g_color = BACK;
    E.gfxFillRect(0, VIEW_Y0, E.SCR_W - 1, E.SCR_H - 1);
}

/// The chariot choice and the preparations (skulduggery, bets); false if the race is
/// cancelled.
fn chooseAndPrepare() bool {
    while (true) { // which chariot
        var r = E.menuRun(M_CHARIOT);
        if (r != E.MENU_CANCEL) E.menuHilite(M_CHARIOT, r, 0);
        if (E.intro_vars.g_quit) r = E.MENU_CANCEL;
        if (r >= 0 and r <= 2) {
            const cost = U8(COST_BY_TYPE + @as(u32, @intCast(r)));
            if (cost > @as(i32, game.talents)) {
                E.messageBox(tableStr(MSG_NO_TALENTS, 0));
                continue;
            }
            W8(CH(PLAYER, CF_TYPE), r);
            game.talents = t16(@as(i32, game.talents) - cost);
            G.g_color = BACK;
            E.gfxFillRect(6, 0x59, 0x9D, 0xC7);
            roster(3);
            E.messageBox(text_import.get_fixed_string(.empty));
            break;
        }
        if (E.intro_vars.g_quit or E.yesNo(tableStr(MSG_SURE_NO_RACE, 0))) return false;
    }
    circus();
    const r4 = E.rng(4);
    var i: i32 = 0;
    while (i < N_CHARIOTS) : (i += 1) {
        const t: u32 = @intCast(U8(CH(i, CF_TYPE)));
        setType(i, t);
        W8(CH(i, CF_MAX_SPEED), if (i == PLAYER) PLAYER_MAX_SPEED else AI_MAX_SPEED);
        W8(CH(i, CF_HORSES), U8(HORSES_BY_TYPE + t));
        W8(CH(i, CF_SPEED), @divTrunc(U8(CH(i, CF_MAX_SPEED)), 3));
        W8(CH(i, CF_VELOCITY), @divTrunc(U8(CH(i, CF_MAX_SPEED)), 3));
        W8(CH(i, CF_SKID), 0);
        W8(CH(i, CF_STRENGTH), U8(STRENGTH_BY_TYPE + t));
        W8(CH(i, CF_LAPS), U8(LEADLAP));
        setLastCmd(i, .none);
        setCmd(i, .none);
        W16(CH(i, CF_DIST), START_DIST);
        W8(CH(i, CF_WRECK), 0);
        W16(FIN(i), C.FLAG_ON);
        W16(LAT(i), ((r4 + i) & 3) * 0x46);
        W16(SY(i), 0x64);
    }
    W16(TALENTS_LEFT, @as(i32, game.talents));
    W8(BRIBES, 0);
    W16(BET, 0);
    W16(VESTALS_USED, 0);
    W16(HERBS_USED, 0);
    var go = false;
    while (!go) { // preparations
        if (E.intro_vars.g_quit) return false;
        W16(TALENTS_LEFT, @as(i32, game.talents) - U16(BET));
        showMoney(U16(TALENTS_LEFT));
        E.menuDraw(M_PREPARE, .panel);
        switch (E.menuSelect(Prepare, M_PREPARE)) {
            .race => go = if (U16(BET) == 0 and U16(TALENTS_LEFT) != 0) E.yesNo(text_import.get_fixed_string(.you_have_not_bet_race_anyway)) else true,
            .skulduggery => skulduggery(),
            .bet => betting(),
            _ => if (E.yesNo(tableStr(MSG_SURE_NO_RACE, 0))) return false,
        }
    }
    return true;
}

/// Before the race: choose a chariot, prepare and bet; true = race, false = cancelled.
fn prepare() bool { // 0xC30E
    W16(FRAME, 0);
    if (!loadAll()) return false;
    E.gfxTargetScreen();
    circus();
    var i: i32 = 0;
    while (i < N_CHARIOTS) : (i += 1) {
        if (U16(ROSTER_TURN) != @as(i32, game.turns)) newOpponent(i);
        W16(CH(i, CF_ACTIVE), C.FLAG_ON);
        W16(WHIPT(i), U16(FRAME));
    }
    W16(ROSTER_TURN, @as(i32, game.turns));
    i = 0;
    while (i < PLAYER) : (i += 1) roster(i);
    W8(CH(PLAYER, CF_HOME), 0);
    E.menuDraw(M_CHARIOT, .bevel);
    if (!chooseAndPrepare()) { // cancel
        freeSprites();
        freeGallery();
        E.picFree(&s_circus);
        return false;
    }
    game.talents = t16(@as(i32, game.talents) - U16(BET));
    parade();
    E.gfxTargetScreen();
    circus();
    E.gfxBevelBox(0, 1, 0xAB, 0x13E, 0xC6); // colour 0 in MCGA
    E.gfxSunkenBox(C.PANEL_COLOR, 0x0B, 0xB4, 0x7F, 0xBD);
    E.gfxSunkenBox(C.PANEL_COLOR, 0xC4, 0xB0, 0x138, 0xB8);
    E.gfxSunkenBox(C.PANEL_COLOR, 0xC4, 0xB9, 0x138, 0xC1);
    E.fontSelect(FONT_HUD);
    G.g_text_color = E.COL_WHITE;
    E.textDraw(text_import.get_fixed_string(.key_s), 7, 0xB5); // S(peed)
    E.textDraw(text_import.get_fixed_string(.key_h), 0xBF, 0xB1); // H(orses)
    E.textDraw(text_import.get_fixed_string(.key_c), 0xBF, 0xBA); // C(hariot)
    E.fontSelect(ds.FONT_MAIN);
    hudSpeed();
    hudChariot();
    hudHorses();
    hudLaps();
    E.gfxSaveRect(0, 0, E.SCR_W - 1, E.SCR_H - 1);
    E.platMouseWarp(MOUSE_HOME_X, MOUSE_HOME_Y);
    W16(MOUSE_CENTRE_X, MOUSE_HOME_X);
    W16(MOUSE_CENTRE_Y, MOUSE_HOME_Y);
    E.picFree(&s_circus);
    buildTrack();
    E.gfxTargetBg();
    G.g_color = BACK;
    E.gfxFillRect(0, VIEW_Y0, E.SCR_W - 1, VIEW_Y1);
    E.gfxTargetScreen();
    game.races_entered +|= 1; // races entered
    game.games_held +|= 1; // games held
    return true;
}

// ---- result (0xC9E6) ----

/// Reads a u32 counter from DGROUP / adds to it.
fn U32(a: u32) u32 {
    return E.dsU16(a) | @as(u32, E.dsU16(a + 2)) << 16;
}
fn add32(a: u32, v: u32) void {
    const t = U32(a) +% v;
    W16(a, t & 0xFFFF);
    W16(a + 2, t >> 16);
}

/// The race result: places, messages, payout of the bet, prestige and popularity.
fn result() void {
    var ord = [4]i32{ 0, 1, 2, 3 };
    var k: usize = 1;
    while (k < 4) : (k += 1) { // finishing order
        var j: usize = 3;
        while (j >= k) : (j -= 1) {
            const a = ord[k - 1];
            const b = ord[j];
            var swap = false;
            if (U16(FIN(a)) > U16(FIN(b))) {
                swap = true;
            } else if (U16(FIN(a)) == U16(FIN(b))) {
                if (U16(CH(b, CF_DIST)) > U16(CH(a, CF_DIST))) {
                    swap = true;
                } else if (U16(CH(b, CF_DIST)) == U16(CH(a, CF_DIST)) and E.rng(1) == 0) swap = true;
            }
            if (swap) {
                ord[k - 1] = b;
                ord[j] = a;
            }
        }
    }
    var place: i32 = 0;
    for (ord, 0..) |o, n| {
        if (o == PLAYER) place = @intCast(n);
    }
    const odds = &game.race_odds[@intCast(U8(CH(PLAYER, CF_TYPE)))]; // the odds of our chariot type
    if (U16(FIN(PLAYER)) == NOT_FINISHED) {
        E.messageBox(tableStr(MSG_DID_NOT_FINISH, 0)); // "You Failed To Finish"
        if (odds.* < 5) odds.* += 1;
    } else {
        E.messageBox(tableStr(MSG_PLACE, place));
        switch (place) {
            0 => {
                E.prestige(10);
                game.popularity = t8(addCap(@as(i32, game.popularity), 1, 100));
                const win: u32 = @intCast((@as(i32, odds.*) + 1) * U16(BET));
                game.talents = std.math.lossyCast(u16, @as(u32, game.talents) + win);
                game.bet_winnings +|= win;
                if (odds.* > 1) odds.* -= 1;
                game.races_won +|= 1; // races won
                victory(0);
            },
            1 => E.prestige(5),
            else => {
                if (place == 2) E.prestige(1);
                if (odds.* < 5) odds.* += 1;
            },
        }
        var sk = @as(i32, game.race_skill) + S8(SKILL_BY_PLACE + @as(u32, @intCast(place)));
        switch (E.difficulty(.race)) {
            0 => sk -= 3,
            1 => sk += 3,
            2 => sk += 6,
            else => {},
        }
        sk = @as(i8, @bitCast(@as(u8, @truncate(@as(u32, @bitCast(sk))))));
        game.race_skill = t8(std.math.clamp(sk, 0x4B, 0x5F));
    }
    if (ord[0] != PLAYER) { // the winner's home province celebrates
        const home = data_import.get_province(U8(CH(ord[0], CF_HOME)));
        home.unrest = @intCast(@max(@as(i32, home.unrest) - 10, 1));
    }
}

/// The chariot race in Rome (overlay 4): roster, preparation, race, results, payout.
pub fn chariotRace() void { // ovl4 0xD0BA
    W8(LEADLAP, 0xFF);
    specksInit();
    if (!prepare()) {
        E.musicStop();
        return;
    }
    game.last_race_turn = game.turns;
    W16(HUD_SPEED, 0);
    W16(HUD_CHARIOT, 0);
    W16(HUD_HORSES, 0);
    W16(HUD_LAPS, 0);
    W16(OVER, 0);
    E.musicPlay(3);
    E.timerMark(0);
    waitTicks(0x12);
    while (U16(OVER) == 0 and !E.intro_vars.g_quit) {
        E.timerMark(0);
        ai();
        input();
        turns();
        moveAndDraw();
        var i: i32 = 0;
        while (i < N_CHARIOTS) : (i += 1) { // horses get their wind back
            if (U16(WHIPT(i)) + 0x96 <= U16(FRAME)) {
                W8(CH(i, CF_HORSES), addCap(S8(CH(i, CF_HORSES)), 1, U8(HORSES_BY_TYPE + @as(u32, @intCast(U8(CH(i, CF_TYPE)))))));
                W16(WHIPT(i), U16(FRAME));
                if (i == PLAYER) W16(HUD_HORSES, C.FLAG_ON);
            }
        }
        waitTicks(7);
        hud(true);
    }
    freeSprites();
    E.musicStop();
    if (!E.intro_vars.g_quit) result();
    freeGallery();
}

// ---- the end of the game (ovl4 0xDF88): summary, a triumph, the credits ----

/// Shows one box of the end summary and waits for a click.
fn summaryBox(s: []const u8) void { // 0xDFA4, one box
    const lh = U8(ds.FONT_HEIGHT) + U8(ds.FONT_LEADING);
    const r = E.textBox(s, 0, 1, 0x9F, 0x63);
    const x0 = @as(i32, r.x0) - 7;
    const y0 = @as(i32, r.y0) - 7;
    const x1 = @as(i32, r.x1) + 7;
    const y1 = @as(i32, r.y1) + 7;
    const cx = @divTrunc(x0 + x1, 2);
    E.gfxSaveRect(x0, y0, x1, y1);
    E.gfxBevelBox(C.PANEL_COLOR, x0, y0, x1, y1);
    G.g_text_color = E.COL_BLACK;
    E.textDrawCentered(s, cx, y0 + 7);
    G.g_text_color = E.COL_WHITE;
    E.textDrawCentered(text_import.get_fixed_string(.click_to_continue), cx, y1 - lh - 5);
    E.uiWaitClick();
    E.gfxCopyBg(x0, y0, x1, y1);
}

/// The end-of-game summary: the career's battles, races, tribute and plunder, box by box.
fn summary() void { // 0xDFA4
    var b: E.Text(1200) = .{};
    _ = b.append(text_import.get_fixed_string(.the_making_of_a_conqueror));
    if (@as(i32, game.allies) != 0) {
        _ = b.append(text_import.get_fixed_string(.successfully_negotiated)).d(@as(i32, game.allies)).append(text_import.get_fixed_string(.alliance));
        if (@as(i32, game.allies) != 1) _ = b.append(text_import.get_fixed_string(.plural_s));
        _ = b.append(text_import.get_fixed_string(.comma_newline));
    }
    const lost: u32 = @bitCast(@as(i32, game.battles) - game.victories);
    _ = b.append(text_import.get_fixed_string(.won)).d(@as(i32, game.victories)).append(text_import.get_fixed_string(.battles_and_lost)).d(lost)
        .append(text_import.get_fixed_string(.battles_in_which)).d(game.roman_losses).append(text_import.get_fixed_string(.legionnaires_were_killed_and)).d(game.enemy_losses)
        .append(text_import.get_fixed_string(.enemy_soldiers_were_slain));
    const fb = game.fleet_battles;
    const fv = game.fleet_victories;
    if (fb != 0) { // fleet battles
        _ = b.append(text_import.get_fixed_string(.you));
        if (fv != 0) _ = b.append(text_import.get_fixed_string(.won_2)).d(fv).append(text_import.get_fixed_string(.fleet_battles_and));
        _ = b.append(text_import.get_fixed_string(.lost));
        if (fv -% fb +% 1 == 0) {
            _ = b.append(text_import.get_fixed_string(.one_fleet_battle));
        } else {
            if (fb == fv) {
                _ = b.append(text_import.get_fixed_string(.no));
            } else _ = b.d(fb -% fv);
            _ = b.append(text_import.get_fixed_string(.fleet_battles));
        }
        _ = b.append(text_import.get_fixed_string(.in_which)).d(game.roman_ships_sunk).append(text_import.get_fixed_string(.of_your_ships_were_sunk_and)).d(game.enemy_ships_sunk)
            .append(text_import.get_fixed_string(.enemy_ships_were_sunk));
    }
    if (@as(i32, game.games_held) != 0) { // games
        _ = b.append(text_import.get_fixed_string(.you_sponsored)).d(@as(i32, game.games_held)).append(text_import.get_fixed_string(.games_entered));
        if (@as(i32, game.races_entered) != 0) {
            _ = b.d(@as(i32, game.races_entered));
        } else _ = b.append(text_import.get_fixed_string(.no_2));
        _ = b.append(text_import.get_fixed_string(.races_winning));
        if (@as(i32, game.races_won) != 0) {
            _ = b.d(@as(i32, game.races_won));
        } else _ = b.append(text_import.get_fixed_string(.none_lower));
        _ = b.append(text_import.get_fixed_string(.period_newlines));
    }
    _ = b.append(text_import.get_fixed_string(.you_collected)).d(game.tribute_total).append(text_import.get_fixed_string(.talents_in_tribute)).d(game.bet_winnings)
        .append(text_import.get_fixed_string(.talents_in_bets_and)).d(game.plunder_total).append(text_import.get_fixed_string(.talents_in_plunder));
    summaryBox(b.z());
    summaryBox(tableStr(EPILOGUE, 0)); // "The known world lies at your feet..."
}

/// The end of the game: summary, epilogue, triumph and the full credits.
pub fn endSummary() void {
    E.gfxTargetScreen();
    summary();
    var a: E.Archive = undefined;
    if (E.arcOpen(&a, "MRACE")) { // 0xBDD4: the triumph's pictures
        loadGallery(&a);
        E.arcClose(&a);
    }
    victory(1); // ten chariots and a laurel
    freeGallery();
    E.musicStop();
    E.endCredits();
}
