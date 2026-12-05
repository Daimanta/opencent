//! Naval battles: port of overlay 5 (entry ovl5 0xB15A). The two fleets' flag
//! ships fight a duel (steer with the keypad, Enter = grappling, Space = catapult, R =
//! retreat); ramming or grappling leads to a boarding fight. If a flag ship is lost, the fleets
//! fight it out. A close transliteration that keeps the battle state in DGROUP at the original
//! addresses (DS:0xC36E..0xC40B; ship 0 = the enemy, ship 1 = Rome).

const std = @import("std");
const E = @import("engine.zig");
const ds = @import("ds.zig");
const C = @import("constants.zig");
const sys = @import("sys.zig");
const text_import = @import("text.zig");
const sttx = @import("translations/static.zig");
const data_import = @import("data.zig");
const G = E.gfx_vars;

const SEA = 9;

/// Per-ship battle variables (i = 0 the enemy, 1 Rome).
fn at(base: u32, i: i32, size: u32) u32 {
    return base +% size *% @as(u32, @bitCast(i));
}
fn COUR(i: i32) u32 {
    return at(0xC36E, i, 1);
}
fn BEAR(i: i32) u32 { // direction to the other ship
    return at(0xC370, i, 1);
}
fn SX(i: i32) u32 {
    return at(0xC372, i, 4);
}
fn SY(i: i32) u32 {
    return at(0xC374, i, 4);
}
fn TYPE(i: i32) u32 {
    return at(0xC37A, i, 1);
}
fn CREW(i: i32) u32 {
    return at(0xC384, i, 2);
}
const DIST = 0xC388;
const FRONT = 0xC38A;
fn HEAD(i: i32) u32 {
    return at(0xC38E, i, 1);
}
fn SPD(i: i32) u32 {
    return at(0xC390, i, 1);
}
fn SET(i: i32) u32 {
    return at(0xC392, i, 1);
}
fn HULL(i: i32) u32 {
    return at(0xC394, i, 1);
}
fn OAR(i: i32) u32 {
    return at(0xC396, i, 1);
}
fn BOMB(i: i32) u32 {
    return at(0xC398, i, 1);
}
fn SREQ(i: i32) u32 {
    return at(0xC39A, i, 1);
}
fn TREQ(i: i32) u32 {
    return at(0xC39C, i, 1);
}
fn XF(i: i32) u32 {
    return at(0xC39E, i, 4);
}
fn YF(i: i32) u32 {
    return at(0xC3A0, i, 4);
}
fn SMOKE(i: i32) u32 {
    return at(0xC3A6, i, 1);
}
fn GRAP(i: i32) u32 {
    return at(0xC3B0, i, 1);
}
fn FIRE(i: i32) u32 {
    return at(0xC3C2, i, 1);
}
fn FRNG(i: i32) u32 {
    return at(0xC3C4, i, 2);
}
fn BRNG(i: i32) u32 {
    return at(0xC3C8, i, 2);
}
fn BHEAD(i: i32) u32 {
    return at(0xC3CC, i, 1);
}
fn FHEAD(i: i32) u32 {
    return at(0xC3CE, i, 1);
}
fn BX(i: i32) u32 {
    return at(0xC3D0, i, 4);
}
fn BY(i: i32) u32 {
    return at(0xC3D2, i, 4);
}
fn FX(i: i32) u32 {
    return at(0xC3D8, i, 4);
}
fn FY(i: i32) u32 {
    return at(0xC3DA, i, 4);
}
fn BXF(i: i32) u32 {
    return at(0xC3E0, i, 4);
}
fn BYF(i: i32) u32 {
    return at(0xC3E2, i, 4);
}
fn FXF(i: i32) u32 {
    return at(0xC3E8, i, 4);
}
fn FYF(i: i32) u32 {
    return at(0xC3EA, i, 4);
}
fn RECT(i: i32) u32 {
    return at(0xC3F0, i, 8);
}
fn BANIM(i: i32) u32 {
    return at(0x98BE, i, 1);
}
fn SMKF(i: i32) u32 {
    return at(0x98E0, i, 1);
}
const ENEMY_SHIP = 0; // ship 0 is the enemy flagship, 1 ours
const ROMAN_SHIP = 1;
// DGROUP tables and variables (ovl5)
const HULL_BY_TYPE = 0x8EE2; // u8 hull strength by ship type
const ENEMY_COURAGE_BONUS = 0x8EE6; // u8 by naval difficulty
const ROMAN_COURAGE_BONUS = 0x8EEA;
const RPT_OUR_FLEET = 0x9396; // string pointers filled in for the battle report
const RPT_THEIR_FLEET = 0x939A;
const RPT_SEA = 0x939E;
const RPT_DUEL = 0x93A2;
const RPT_OUTCOME = 0x93A4;
const BEARING_TURN = 0x93A6; // s8 tables of the enemy's steering by heading
const HEAD_DX_SIGN = 0x93B6;
const HEAD_DY_SIGN = 0x93C6;
const BEARING_TURN_ALT = 0x93D6;
const OAR_FRAME_BASE = 0x93E6; // s8 by heading
const SPEED_STEP = 0x93F6; // s8 pixels per step, by speed
const SPEED_TICKS = 0x93FE; // u8 ticks per step, by speed
const HIT_ZONE = 0x95D2; // u8 part of the ship hit
const GRAPPLE_FRAME_L = 0x95D4; // u8 grappling-hook frame by heading (left / right side)
const GRAPPLE_FRAME_R = 0x95E4;
const GRAPPLE_DX_L = 0x95F4; // s8 offsets
const GRAPPLE_DY_L = 0x9624;
const GRAPPLE_DX_R = 0x9654;
const GRAPPLE_DY_R = 0x9684;
const PROBE_DX = 0x96B4; // s8 x 8: hull test points
const PROBE_DY = 0x96BC;
const MSG_ROME_SINKS_IT = 0x96C4; // string pointers: the sinking message
const MSG_THEY_SINK_IT = 0x96C6;
const MSG_ENEMY_SUNK = 0x96C8;
const MSG_ROME_SUNK = 0x96CA;
const MSG_BOTH_SUNK = 0x96CC;
const SINK_MSG_1 = 0x96CE; // the three parts shown
const SINK_MSG_2 = 0x96D0;
const SINK_MSG_3 = 0x96D2;
const SONG_BY_SETTING = 0x9704; // u8 song by speed setting
const COLLIDE_SIZES = 0x9714; // u8 x 5: parts of collide.lzw
const START_X1 = 0x971A; // s16 start positions of ships 1 and 0
const START_Y1 = 0x971C;
const START_X0 = 0x971E;
const START_Y0 = 0x9720;
const FLAGSHIP_NAMES = 0x9722; // u16 string pointer by ship type
const FLAGSHIP_KEYS = 0x9728; // u8 hotkey by ship type
const FLAGSHIP_ITEMS = 0x972C; // M_FLAGSHIP items
const M_FLAGSHIP = 0x9750; // choose the flag ship
const SEA_DAC_A = 0x9762; // u16 x 6: DAC entries cycled for the sea
const SEA_DAC_B = 0x976E; // u16 x 5
const SEA_RGB_A = 0x9778; // {u16 r, g, b} x 6
const SEA_RGB_B = 0x979C; // {u16 r, g, b} x 5
const SHIP_SETS = 0x980C; // string pointers by ship type
const SEA_PHASE_A = 0x9816;
const SEA_PHASE_B = 0x9817;
const SPEED_BY_SETTING = 0x9818; // u8 [type][setting], 5 per type
const TURN_TICKS = 0x9828; // u8 by type
const ROW_TICKS = 0x982C; // u8 by type
const SETTING_NAMES = 0x9870; // string pointers by speed setting
const SINE = 0x987A; // s16 x 16 by direction
const COSINE = 0x989A;
const STONE_DAMAGE = 0x98C0; // s8 by difficulty: to the enemy (+0) / to us (+4)
const ARROW_CHANCE = 0x98C8; // u8 by difficulty: to the enemy (+0) / to us (+4)
const REL_RANGE = 0x98D0; // s8 by relative direction
const CIRCLE_BY_HEAD = 0x98E2; // u8 collision circle radius parts
const CIRCLE_BY_TYPE = 0x98F2;
const FRONT_DX = 0x98F6; // s8 bow position by heading
const FRONT_DY = 0x9906;
const FRONT_R = 0x9916; // u8
const SMOKE_LEN = 0x9926;
const EDGE_HEADINGS = 0x9928; // s8 {top/left, ...} headings leaving the sea
const HULL_BOXES = 0x9932; // s16 x 4 by type: hull rectangle
const SINK_FRAMES = 0x994A; // s16 by type
const SINK_SET_NAME = 0x9950; // string pointer
const SINK_SET_LETTER = 0x9952; // u8 by type
const SINK_DX = 0x9958; // s8 by heading
const SINK_DY = 0x9968;
const RAM_DAMAGE = 0x99BC; // u8 by hit zone
const WEAK_HULL = 0x99C2; // s8 by type
const ENEMY_SINK_PIC = 0x99C8;
const ROMAN_SINK_PIC = 0x99CE;
const VOLLEY_BY_DIFF = 0x99D4;
const SHARK_FRAME = 0xAAC6; // u8 x 2
const SHARK_X = 0xAAC8; // s16 x 2
const SHARK_Y = 0xAACC;
const SHOW_SHIPS = 0xC37C; // HUD shows ships instead of men
const CREW_REMAINDER = 0xC37E; // u16 x 3: rounding carried between volleys
const GRAPPLE_RANGE = 0xC38C;
const ENEMY_SHIPS_LOST = 0xC400;
const ROMAN_DEAD = 0xC402;
const ROMAN_SHIPS = 0xC404; // u16 ships at the start
const ENEMY_SHIPS = 0xC406;
const ROMAN_ARMY = 0xC408; // u16 men on board
const ENEMY_ARMY = 0xC40A;
const VOLLEY_END = 0xC40C;
const FONT_HUD = 0xA3B4;
const BOMB_FRAMES_ARROWS = 0x20; // `bombs` frames: arrows by heading ...
const BOMB_FRAMES_FIRE = 0x30; // ... fire ...
const BOMB_FRAMES_GRAPPLE = 0x3A; // ... grappling hooks
const ARROW_FRAME0 = 0x1C0 / 14; // the arrows' frame for hit tests (byte offset / 14)
const OARS2_FIRST = 0x310 / 14; // oars2 starts with heading 8
const SONG_NAVAL = 0x0D;
const SONG_BOARDING = 0x10;

const NO_SET: E.SpriteSet = .{};
var s_ship: [2]E.SpriteSet = .{ NO_SET, NO_SET };
var s_oars1 = NO_SET;
var s_oars2 = NO_SET;
var s_smok = NO_SET;
var s_bombs = NO_SET;
var s_flag = NO_SET;
var s_sink: [2]E.SpriteSet = .{ NO_SET, NO_SET };
var s_shark = NO_SET;
var s_ship_shared = false;
var s_sink_shared = false;
var s_col: ?[]u8 = null; // collide.lzw
var s_colo: [5]u32 = @splat(0); // DS:0xC3B6..0xC3BE: circle x, y, r, bow x, bow y
var s_timer0: [16]u32 = @splat(0); // the overlay's own timers 0..15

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
fn W16(a: u32, v: i64) void {
    E.dsW16(a, @truncate(@as(u64, @bitCast(v))));
}
/// An address plus a (possibly negative) index, wrapping like the original's 16-bit offsets.
fn idx(base: u32, k: i32) u32 {
    return base +% @as(u32, @bitCast(k));
}
/// The naval difficulty.
fn diff() i32 {
    return E.difficulty(.naval);
}
/// An entry of part k of the collision table collide.lzw.
fn col(k: usize, i: i32) i32 {
    return @as(i8, @bitCast(s_col.?[s_colo[k] +% @as(u32, @bitCast(i))]));
}
/// max(v - d, lim).
fn subFloor(v: i32, d: i32, lim: i32) i32 {
    return @max(v - d, lim);
}
/// Sine / cosine of a direction (16 steps), fixed point.
fn sn(d: i32) i32 { // 0xC502
    return S16(SINE + 2 * @as(u32, @intCast(d & 15)));
}
fn cs(d: i32) i32 { // 0xC512
    return S16(COSINE + 2 * @as(u32, @intCast(d & 15)));
}

// timers: the overlay uses slots 0..15 of its own, like root 0x00D7/0x0183
fn tmark(k: i32) void {
    s_timer0[@intCast(k & 15)] = E.platTicks();
}
/// Ticks since naval timer k was started.
fn tel(k: i32) i64 {
    return E.platTicks() -% s_timer0[@intCast(k & 15)];
}

/// Draws a sprite frame if it exists.
fn draw(s: ?*const E.SpriteSet, f: i32, x: i32, y: i32) void {
    if (frame(s, f)) |p| E.gfxDrawPic(p, x, y);
}
/// Frame f of a sprite set, or null.
fn frame(s: ?*const E.SpriteSet, f: i32) ?*const E.Pic {
    const set = s orelse return null;
    return if (f >= 0 and f < set.count()) &set.frames[@intCast(f)] else null;
}

/// Shows the offscreen buffer on the screen (the original's double buffering).
fn present() void { // 0x68AB
    E.gfxTargetScreen();
    E.gfxCopyBg(0, 0, E.SCR_W - 1, E.SCR_H - 1);
    E.gfxTargetBg();
}
fn endBuffering() void { // 0x685B
    present();
    E.gfxTargetScreen();
}

fn clipBottom(y: i32) void { // DS:0xC0E0
    E.gfxSetClip(0, 0, 0x13F, y);
}

// ---- geometry ----

const Rect4 = [4]i32;
const Circle = [3]i32;

/// True if (x, y) lies in the rectangle stored at DS address r.
fn inRect(x: i32, y: i32, r: u32) bool { // root 0x8264
    return x >= S16(r) and x <= S16(r + 4) and y >= S16(r + 2) and y <= S16(r + 6);
}
/// True if two rectangles {x0, y0, x1, y1} overlap (inclusive).
fn overlap(a: *const Rect4, b: *const Rect4) bool { // root 0x81A8
    return @min(a[3], b[3]) >= @max(a[1], b[1]) and @min(a[2], b[2]) >= @max(a[0], b[0]);
}
/// Reads a rectangle {x0, y0, x1, y1} stored at DS address a.
fn dsRect(a: u32) Rect4 {
    return .{ S16(a), S16(a + 2), S16(a + 4), S16(a + 6) };
}
/// The low 16 bits.
fn w(v: i32) u16 {
    return @truncate(@as(u32, @bitCast(v)));
}
/// True if (x, y) lies in the circle {x, y, r} (the original's 16-bit squares).
fn pointCircle(x: i32, y: i32, cc: *const Circle) bool { // root 0x05B0
    const dx: i32 = w(@intCast(@abs(cc[0] - x)));
    const dy: i32 = w(@intCast(@abs(cc[1] - y)));
    return w(dx * dx + dy * dy) <= w(cc[2] * cc[2]);
}
/// True if two circles {x, y, r} overlap.
fn circles(a: *const Circle, b: *const Circle) bool { // root 0x05ED
    const dx: i32 = w(@intCast(@abs(a[0] - b[0])));
    const dy: i32 = w(@intCast(@abs(a[1] - b[1])));
    const r: i32 = w(a[2] + b[2]);
    return w(dx * dx + dy * dy) <= w(r * r);
}

/// Integer square root, rounded to the nearest (Newton's method, as the original).
fn isqrtNear(n: u32) i32 { // 0xC582
    var r: u32 = 0x8C;
    var k: i32 = 0;
    while (k < 20 and r != 0) : (k += 1) {
        const q = (n / r + r) >> 1;
        if (q == r) break;
        r = q;
    }
    var best: i64 = r;
    var cnd: i64 = @as(i64, r) - 1;
    while (cnd <= @as(i64, r) + 1) : (cnd += 1) {
        if (cnd >= 0 and @abs(cnd * cnd - n) < @abs(best * best - n)) best = cnd;
    }
    return @intCast(best);
}

/// Distance between the two ships.
fn distance() i32 { // 0xC522
    const dx: i64 = @intCast(@abs(@as(i64, S16(SX(1))) - S16(SX(0))));
    const dy: i64 = @intCast(@abs(@as(i64, S16(SY(1))) - S16(SY(0))));
    const s: u32 = @truncate(@as(u64, @bitCast(dx * dx + dy * dy)));
    return if (s != 0) isqrtNear(s) else 0;
}

/// x >> 8 rounded toward zero (the original's signed fixed point).
fn shr8(v: i32) i32 {
    return if (v < 0) -((-v) >> 8) else v >> 8;
}

/// Direction (0-15) from our ship to the enemy ship.
fn bearing() i32 { // 0xC66B(ship 1, ship 0)
    const r = if (U16(DIST) > 0x64) U16(DIST) >> 2 else U16(DIST);
    var best: i32 = 0;
    var bd: u32 = 0x249F0;
    var d: i32 = 0;
    while (d < 16) : (d += 1) {
        const vx = shr8(sn(d) * r);
        const vy = shr8(cs(d) * r);
        const ex: i64 = @intCast(@abs(@as(i64, S16(SX(0))) - S16(SX(1)) - vx));
        const ey: i64 = @intCast(@abs(@as(i64, S16(SY(0))) - S16(SY(1)) - vy));
        const e: u32 = @truncate(@as(u64, @bitCast(ex * ex + ey * ey)));
        if (e < bd) {
            bd = e;
            best = d;
        }
    }
    return best;
}

/// Moves one coordinate by v (fixed point 8.8), keeping the fraction in f.
fn stepAxis(p: u32, f: u32, v: i32) void {
    W16(f, v & 0xFF);
    if (v < 0) W16(f, -(v & 0xFF));
    W16(p, S16(p) + shr8(v));
}

/// Moves a position n steps in direction head, keeping the fractions in fx/fy.
fn stepXy(px: u32, py: u32, fx: u32, fy: u32, head: i32, n: i32) void {
    stepAxis(px, fx, sn(head) * n + S16(fx)); // the ships' and missiles' fixed point
    stepAxis(py, fy, cs(head) * n + S16(fy));
}

// ---- drawing ----

/// The oar sprite set and frame for a ship's heading and stroke.
fn oarFrame(i: i32, set: *?*const E.SpriteSet) i32 { // 0x93E6[heading] + oar stroke
    const h = S8(HEAD(i));
    const f = S8(idx(OAR_FRAME_BASE, h)) + S8(OAR(i));
    if (h < 8) {
        set.* = &s_oars1;
        return f;
    }
    set.* = &s_oars2;
    return f - OARS2_FIRST;
}

/// A burning ship: the fire smoulders and slowly damages the hull.
fn fireOn(i: i32) void { // 0xCD75
    W8(SMOKE(i), U8(SMOKE(i)) - 1);
    if (U8(SMOKE(i)) & 15 == 0) W8(HULL(i), U8(HULL(i)) - 1);
    W8(SMKF(i), U8(SMKF(i)) + 1);
    if (S8(SMKF(i)) >= 3) W8(SMKF(i), 0);
    draw(&s_bombs, S8(SMKF(i)) + BOMB_FRAMES_FIRE, S16(SX(i)), S16(SY(i)));
}

/// Draws a ship's oars.
fn drawOars(i: i32) void {
    var o: ?*const E.SpriteSet = null;
    const f = oarFrame(i, &o);
    draw(o, f, S16(SX(i)), S16(SY(i)));
}
/// Draws a ship's hull (and its fire).
fn drawHull(i: i32) void {
    draw(&s_ship[@intCast(i)], S8(HEAD(i)), S16(SX(i)), S16(SY(i)));
    if (U8(SMOKE(i)) != 0) fireOn(i);
}

/// Draws one ship with its oars at the current frame.
fn drawShip(i: i32) void { // 0xB977
    drawOars(i);
    drawHull(i);
}

/// Draws both ships, the one in front last.
fn drawShips() void { // 0xB9FE
    const f = U16(FRONT);
    const b = f ^ 1;
    drawOars(b);
    drawOars(f);
    drawHull(b);
    drawHull(f);
}

/// Draws a number (%u) with x as its left (right_x false) or right end.
fn num(v: i32, x: i32, y: i32, right: bool) void {
    var b: E.Text(12) = .{};
    const s = b.d(v).z();
    E.textDraw(s, if (right) x - E.textWidth(s) else x, y);
}

/// Draws the status bar: men or ships of both sides, speed setting, hull.
fn hud() void { // 0xC745
    clipBottom(0xC7);
    if (S8(HULL(0)) <= 0) {
        W8(HULL(0), 0);
        W16(CREW(0), 0);
    }
    var wd = @divTrunc(0x73 * S8(HULL(0)), 0x3C);
    G.g_color = 4;
    E.gfxFillRect(0, 0xBE, wd, 0xC4);
    G.g_color = C.PANEL_COLOR;
    E.gfxFillRect(wd, 0xBE, 0x73, 0xC4);
    if (S8(HULL(1)) <= 0) {
        W8(HULL(1), 0);
        W16(CREW(1), 0);
    }
    wd = @divTrunc(0x73 * S8(HULL(1)), 0x3C);
    G.g_color = 4;
    E.gfxFillRect(0x13F - wd, 0xBE, 0x13F, 0xC4);
    G.g_color = C.PANEL_COLOR;
    E.gfxFillRect(0xCC, 0xBE, 0x13F - wd, 0xC4);
    E.gfxFillRect(0x77, 0xC1, 0xC7, 0xC7);
    G.g_text_color = E.COL_BLACK;
    if (U8(SHOW_SHIPS) == 0) {
        E.textDrawCentered(text_import.get_fixed_string(sttx.STR_MEN), E.SCR_CX, 0xC1);
        num(U16(CREW(1)), 0xAE, 0xC1, false);
        num(U16(CREW(0)), 0x90, 0xC1, true);
    } else {
        W8(SHOW_SHIPS, U8(SHOW_SHIPS) - 1);
        E.textDrawCentered(E.dsStr(E.dsU16(idx(SETTING_NAMES, 2 * S8(SET(1))))), E.SCR_CX, 0xC1);
    }
    clipBottom(0xB9);
}


/// Counts the ships of both fleets for the status bar.
fn shipCounts(r: i32, e: i32) void { // 0xDCB8
    const rs: i32 = @intCast(data_import.get_fleet(r).get_number_of_ships());
    const es: i32 = @intCast(data_import.get_fleet(e).get_number_of_ships());
    W16(ROMAN_SHIPS, rs);
    W16(ENEMY_SHIPS, es);
    clipBottom(0xC7);
    G.g_color = C.PANEL_COLOR;
    G.g_text_color = E.COL_BLACK;
    const y0 = 0xBB + U8(@intCast(U16(ds.FONT_DESC + 2)));
    const y1 = y0 + U8(ds.FONT_HEIGHT);
    E.gfxFillRect(0xAE, y0, 0xAE + 0x19, y1);
    num(rs, 0xAE, 0xBB, false);
    E.gfxFillRect(0x90 - 0x19, y0, 0x90, y1);
    num(es, 0x90, 0xBB, true);
    clipBottom(0xB9);
}

/// Draws the battle screen: sea, both ships and the status bar.
fn screen(r: i32, e: i32) void { // 0xBED7
    var k: i32 = 0;
    while (k < 16) : (k += 1) tmark(k);
    E.gfxTargetScreen();
    G.g_color = SEA;
    E.gfxFillRect(0, 0, 0x13F, 0xB9);
    G.g_color = E.COL_BLACK;
    E.gfxHline(0, 0xBA, 0x13F);
    G.g_color = C.PANEL_COLOR;
    E.gfxFillRect(0, 0xBB, 0x13F, 0xC7);
    G.g_text_color = E.COL_BLACK;
    E.fontSelect(FONT_HUD);
    E.textDrawCentered(text_import.get_fixed_string(sttx.STR_SHIPS_ARCHIVE), E.SCR_CX, 0xBB);
    hud();
    shipCounts(r, e);
    drawShip(1);
    drawShip(0);
    E.gfxSaveRect(0, 0, E.SCR_W - 1, E.SCR_H - 1);
    present();
}

// ---- ship rectangles and circles ----

/// Updates a ship's screen rectangle from its position and sprite.
fn shipRect(i: i32) void { // 0xCFA9
    const p = frame(&s_ship[@intCast(i)], S8(HEAD(i)));
    const x0 = S16(SX(i)) - (if (p) |q| q.x else 0);
    const y0 = S16(SY(i)) - (if (p) |q| q.y else 0);
    W16(RECT(i), x0);
    W16(RECT(i) + 4, x0 + (if (p) |q| q.w else 0));
    W16(RECT(i) + 2, y0);
    W16(RECT(i) + 6, y0 + (if (p) |q| @as(i32, q.h) else 0));
}

/// First collision circle of a ship for its heading and type.
fn circBase(i: i32) i32 {
    return U8(idx(CIRCLE_BY_HEAD, S8(HEAD(i)))) + U8(CIRCLE_BY_TYPE + @as(u32, @intCast(U8(TYPE(i)))));
}
/// Collision circle k of ship i.
fn circle(i: i32, k: i32) Circle {
    return .{ col(0, k) + S16(SX(i)), col(1, k) + S16(SY(i)), col(2, k) };
}

/// True if (x, y) hits ship i's hull (its collision circles).
fn pointInShip(i: i32, x: i32, y: i32) bool { // 0xD09A
    if (!inRect(x, y, RECT(i))) return false;
    const k = circBase(i);
    var n: i32 = 0;
    while (n < 5) : (n += 1) {
        const cc = circle(i, k + n);
        if (pointCircle(x, y, &cc)) return true;
    }
    return false;
}

/// True if the two ships touch.
fn shipsTouch() bool { // 0xCEA8
    const a = dsRect(RECT(1));
    const b = dsRect(RECT(0));
    if (!overlap(&b, &a)) return false;
    const k1 = circBase(1);
    const k0 = circBase(0);
    var m: i32 = 0;
    while (m < 5) : (m += 1) {
        const c1 = circle(1, k1 + m);
        var n: i32 = 0;
        while (n < 5) : (n += 1) {
            const c0 = circle(0, k0 + n);
            if (circles(&c1, &c0)) return true;
        }
    }
    return false;
}

/// Decides which ship is in front (whose bow is inside the other).
fn frontShip() void { // 0xD007
    const f = U16(FRONT);
    const o = f ^ 1;
    var k = U8(TYPE(f)) * 16 + S8(HEAD(f));
    if (pointInShip(o, col(3, k) + S16(SX(f)), col(4, k) + S16(SY(f)))) return;
    k = U8(TYPE(o)) * 16 + S8(HEAD(o));
    if (pointInShip(f, col(3, k) + S16(SX(o)), col(4, k) + S16(SY(o)))) W16(FRONT, o);
}

/// Ramming: the front ship's bow damages the other ship's hull or oars; nonzero on a hit.
fn ram() i32 { // 0xCDC0
    if (!shipsTouch()) return 0;
    const f = U16(FRONT);
    const o = f ^ 1;
    const rel: i32 = @intCast(@abs(@as(i8, @bitCast(@as(u8, @truncate(@as(u32, @bitCast(U8(HEAD(f)) - U8(HEAD(o))))))))));
    const ix: u8 = @truncate(@as(u32, @bitCast(U8(TYPE(f)) + (if (f == 1) 3 * diff() else 6))));
    var dmg: u8 = @truncate(@as(u32, @bitCast(E.rng(16) + U8(RAM_DAMAGE + @as(u32, ix)) * U8(SET(f)) - 8)));
    if (rel <= 2 or rel >= 14) dmg >>= 1; // a glancing blow
    W8(HULL(o), U8(HULL(o)) - dmg);
    W16(CREW(o), subFloor(U16(CREW(o)), E.rng(dmg), 0));
    var r = U8(idx(HIT_ZONE, f));
    if (rel >= 6 and rel <= 10) { // head on: both suffer
        W8(HULL(f), U8(HULL(f)) - dmg);
        W16(CREW(f), subFloor(U16(CREW(f)), E.rng(dmg), 0));
        r |= U8(idx(HIT_ZONE, o));
    }
    return r;
}

// ---- missiles ----

/// Fires the catapult when it has reloaded.
fn bombLaunch(i: i32) void { // 0xC870: catapult
    if (U8(BOMB(i)) != 0 or U8(FIRE(i)) != 0 or tel(i * 8 + 5) <= 0x90) return;
    tmark(i * 8 + 5);
    W8(BOMB(i), 0xFF);
    W8(BHEAD(i), U8(HEAD(i)));
    W16(BX(i), S16(SX(i)));
    W16(BY(i), S16(SY(i)));
    W16(BXF(i), 0);
    W16(BYF(i), 0);
    W8(BANIM(i), 0);
    const rel: i32 = @intCast(@abs(S8(HEAD(i)) - S8(HEAD(i ^ 1))));
    const k = S8(idx(REL_RANGE, rel));
    var r = if (k != 0) @divTrunc(S16(DIST), k) else 0;
    if (S8(SPD(i ^ 1)) < 4) r = @divTrunc(r, 2);
    W16(BRNG(i), subFloor(U16(DIST), r, 0x5A));
}

/// Moves a catapult stone; it splashes or hits the other ship.
fn bombFly(i: i32) void { // 0xCB3B
    if (U8(BOMB(i)) == 0 or tel(i * 8 + 1) <= 6) return;
    if (U8(BOMB(i)) == 1) { // splash
        W8(BANIM(i), U8(BANIM(i)) + 1);
        if (S8(BANIM(i)) > 0x39) W8(BOMB(i), 0);
    } else {
        W8(BANIM(i), U8(BANIM(i)) ^ 0x10);
        W16(BRNG(i), S16(BRNG(i)) - 0xF);
        const r = S16(BRNG(i));
        if (r > 0) {
            stepXy(BX(i), BY(i), BXF(i), BYF(i), S8(BHEAD(i)), 0xF);
            if (S16(BX(i)) <= 0 or S16(BX(i)) >= 0x13F or S16(BY(i)) <= 0 or S16(BY(i)) >= 0xB9) W8(BOMB(i), 0);
        } else {
            const o = i ^ 1;
            var hit = false;
            var s: i32 = 0;
            while (s < r + 0xF) : (s += 1) {
                stepXy(BX(i), BY(i), BXF(i), BYF(i), S8(BHEAD(i)), 1);
                if (pointInShip(o, S16(BX(i)), S16(BY(i)))) {
                    hit = true;
                    break;
                }
            }
            if (hit) {
                const d = S8(idx(STONE_DAMAGE + @as(u32, if (o == 0) 0 else 4), diff()));
                W8(HULL(o), U8(HULL(o)) - d);
                W16(CREW(o), subFloor(U16(CREW(o)), E.rng(d * 2), 0));
                W8(SMOKE(o), E.rng(0x32) + 10);
                W8(BOMB(i), 0);
            } else {
                W8(BOMB(i), 1);
                W8(BANIM(i), 0x33);
            }
        }
    }
    tmark(i * 8 + 1);
}

/// Shoots a volley of arrows when the ships are close enough.
fn arrowsLaunch(i: i32) void { // 0xC955
    if (U8(FIRE(i)) != 0 or U8(BOMB(i)) != 0 or U16(DIST) >= 0x5A or U16(CREW(i)) == 0) return;
    W8(FIRE(i), 0xFF);
    W8(FHEAD(i), U8(BEAR(i)));
    W16(FX(i), S16(SX(i)));
    W16(FY(i), S16(SY(i)));
    W16(FXF(i), 0);
    W16(FYF(i), 0);
    W16(FRNG(i), subFloor(U16(DIST), 10, 7));
}

/// True if ship (o ^ 1)'s arrows hit ship o.
fn arrowsHit(o: i32) bool { // 0xD145
    const i = o ^ 1;
    const h = S8(FHEAD(i));
    const p = frame(&s_bombs, h + ARROW_FRAME0);
    var r: Rect4 = undefined;
    r[0] = S16(FX(i)) - (if (p) |q| q.x else 0);
    r[2] = r[0] + (if (p) |q| q.w else 0);
    r[1] = S16(FY(i)) - (if (p) |q| q.y else 0);
    r[3] = r[1] + (if (p) |q| @as(i32, q.h) else 0);
    const s = dsRect(RECT(o));
    if (!overlap(&s, &r)) return false;
    const a = Circle{ S8(idx(FRONT_DX, h)) + S16(FX(i)), S8(idx(FRONT_DY, h)) + S16(FY(i)), U8(idx(FRONT_R, h)) };
    const k = circBase(o);
    var n: i32 = 0;
    while (n < 5) : (n += 1) {
        const cc = circle(o, k + n);
        if (circles(&a, &cc)) return true;
    }
    return false;
}

/// Moves a volley of arrows; on a hit the other crew loses men.
fn arrowsFly(i: i32) void { // 0xC9CD
    if (U8(FIRE(i)) == 0 or tel(i * 8 + 1) <= 8) return;
    if (S16(FRNG(i)) <= 0) {
        W8(FIRE(i), 0);
        tmark(i * 8 + 1);
        return;
    }
    W16(FRNG(i), S16(FRNG(i)) - 6);
    stepXy(FX(i), FY(i), FXF(i), FYF(i), S8(FHEAD(i)), 6);
    if (S16(FRNG(i)) <= 0) {
        const o = i ^ 1;
        if (arrowsHit(o)) {
            const p = U8(idx(ARROW_CHANCE + @as(u32, if (o == 0) 0 else 4), diff()));
            var n: i32 = 0;
            for (0..10) |_| {
                if (E.rng(100) < p) n += 1;
            }
            W16(CREW(o), if (U16(CREW(o)) > n) U16(CREW(o)) - n else 0);
        }
    }
    if (S16(FX(i)) <= 0 or S16(FX(i)) >= 0x13F or S16(FY(i)) <= 0 or S16(FY(i)) >= 0xB9) W8(FIRE(i), 0);
    tmark(i * 8 + 1);
}

/// Draws a ship's stone and arrows in flight.
fn drawMissiles(i: i32) void { // 0xCD08
    if (U8(BOMB(i)) != 0) {
        var f = S8(BANIM(i));
        if (U8(BOMB(i)) != 1) f += S8(BHEAD(i));
        draw(&s_bombs, f, S16(BX(i)), S16(BY(i)));
    }
    if (U8(FIRE(i)) != 0) draw(&s_bombs, S8(FHEAD(i)) + BOMB_FRAMES_ARROWS, S16(FX(i)), S16(FY(i)));
}

/// Throws the grappling hooks; nonzero when they catch and the ships are bound for boarding.
fn grapple(i: i32) i32 { // 0xBB0E
    var f: i32 = -1;
    var x: i32 = 0;
    var y: i32 = 0;
    if (U8(GRAP(i)) == 0) return 0;
    W8(GRAP(i), U8(GRAP(i)) - 1);
    const h = S8(HEAD(i));
    const ix = U8(TYPE(i)) * 16 + h;
    const d = (h - U8(BEAR(i))) & 15;
    if (d > 0 and d < 8) {
        f = U8(idx(GRAPPLE_FRAME_L, h)) + BOMB_FRAMES_GRAPPLE;
        x = S8(idx(GRAPPLE_DX_L, ix));
        y = S8(idx(GRAPPLE_DY_L, ix));
    }
    if (d > 8) {
        f = U8(idx(GRAPPLE_FRAME_R, h)) + BOMB_FRAMES_GRAPPLE;
        x = S8(idx(GRAPPLE_DX_R, ix));
        y = S8(idx(GRAPPLE_DY_R, ix));
    }
    if (f == -1) {
        W8(GRAP(i), 0);
        return 0;
    }
    x += S16(SX(i));
    y += S16(SY(i));
    draw(&s_bombs, f & 0xFF, x, y);
    const k = (f - BOMB_FRAMES_GRAPPLE) & 0xFF;
    if (pointInShip(i ^ 1, S8(idx(PROBE_DX, k)) + x, S8(idx(PROBE_DY, k)) + y)) return U8(idx(HIT_ZONE, i));
    return 0;
}

// ---- ships: steering, speed, movement ----

/// Turns a ship one step towards the requested heading.
fn turn(i: i32) void { // 0xC3FD
    if (tel(i * 8 + 3) <= U8(TURN_TICKS + @as(u32, @intCast(U8(TYPE(i)))))) return;
    if (U8(SPD(i)) != 0 and U8(TREQ(i)) != 0) {
        W8(HEAD(i), (U8(HEAD(i)) + U8(TREQ(i))) & 15);
        tmark(i * 8 + 3);
    }
    W8(TREQ(i), 0);
}

/// Changes a ship's speed towards the requested setting, one step at a time.
fn speed(i: i32) void { // 0xC44C
    if (tel(i * 8 + 4) <= U8(ROW_TICKS + @as(u32, @intCast(U8(TYPE(i)))))) return;
    if (U8(SREQ(i)) != 0) {
        W8(SET(i), U8(SET(i)) + U8(SREQ(i)));
        if (S8(SET(i)) > 4) {
            W8(SET(i), 4);
            W8(SREQ(i), 0);
        } else if (S8(SET(i)) <= 0) {
            if (U8(OAR(i)) != 6) { // the oars must come to rest
                W8(SET(i), U8(SET(i)) + 1);
            } else {
                W8(SET(i), 0);
                W8(SREQ(i), 0);
            }
        } else {
            if (i == 1) W8(SHOW_SHIPS, 10);
            tmark(i * 8 + 4);
            W8(SREQ(i), 0);
        }
    }
    W8(SPD(i), U8(idx(SPEED_BY_SETTING + 5 * @as(u32, @intCast(U8(TYPE(i)))), S8(SET(i)))));
    if (i == 1) {
        if (U8(SPD(1)) != 0) {
            E.musicPlay(U8(idx(SONG_BY_SETTING, S8(SET(1)))));
        } else E.musicStop();
    }
}

/// Advances a ship along its heading and animates its oars.
fn row(i: i32) void { // 0xB88E
    if (U8(idx(SPEED_TICKS, S8(SPD(i)))) >= tel(i * 8 + 2)) return;
    if (U8(SPD(i)) != 0) {
        W8(OAR(i), U8(OAR(i)) + 1);
        if (S8(OAR(i)) > 6) W8(OAR(i), 0);
    }
    stepXy(SX(i), SY(i), XF(i), YF(i), S8(HEAD(i)), S8(idx(SPEED_STEP, S8(SPD(i)))));
    tmark(i * 8 + 2);
}

/// How far a ship is beyond the top or bottom edge (0 if inside).
fn borderV(i: i32) i32 { // 0xD3B7
    const y = S16(SY(i));
    return if (y < 0xF) 0xF - y else if (y > 0xAA) 0xAA - y else 0;
}
/// How far a ship is beyond the left or right edge (0 if inside).
fn borderH(i: i32) i32 { // 0xD3E9
    const x = S16(SX(i));
    return if (x < 0xF) 0xF - x else if (x > 0x130) 0x130 - x else 0;
}
/// Nonzero if a ship is heading out of the sea area on this axis.
fn headingOut(i: i32, axis: u32, d: i32) i32 { // 0xD367
    const t = S8(EDGE_HEADINGS + @as(u32, if (d < 0) 0 else 2) + axis);
    const r: i32 = @intCast(@abs(t - S8(HEAD(i))));
    if (r >= 4 and r <= 12) return 0;
    return U8(idx(SMOKE_LEN, i));
}

/// Adds to a DGROUP s16.
fn add16(a: u32, d: i32) void {
    W16(a, S16(a) + d);
}

/// Edges of the sea: 4 = we sail away (retreat), 8 = the enemy flees.
fn borders() i32 { // 0xD26C
    var f: i32 = 0;
    var di = borderV(1);
    var si = borderV(0);
    if (di != 0 and si != 0) {
        if ((di ^ si) & 0x8000 == 0) {
            if (si >= di) {
                di = 0;
            } else si = 0;
        } else f = headingOut(1, 1, di) | headingOut(0, 1, si);
    }
    add16(SY(1), di);
    add16(YF(0), di << 8);
    add16(SY(0), si);
    add16(YF(1), si << 8);
    var sum = (si << 8) + (di << 8);
    add16(BYF(1), sum);
    add16(BYF(0), sum);
    add16(FYF(1), sum);
    add16(FYF(0), sum);
    di = borderH(1);
    si = borderH(0);
    if (di != 0 and si != 0) {
        if ((di ^ si) & 0x8000 == 0) {
            if (si >= di) {
                di = 0;
            } else si = 0;
        } else {
            f |= headingOut(1, 0, di);
            f |= headingOut(0, 0, si);
        }
    }
    const dh: i32 = @as(i16, @bitCast(w((di & 0xFF) << 8)));
    const sh: i32 = @as(i16, @bitCast(w((si & 0xFF) << 8)));
    add16(SX(1), di);
    add16(XF(0), dh);
    add16(SX(0), si);
    add16(XF(1), sh);
    sum = dh + sh;
    add16(BXF(1), sum);
    add16(BXF(0), sum);
    add16(FXF(1), sum);
    add16(FXF(0), sum);
    return f;
}

/// The enemy captain: closes in to ram or board when strong, keeps away when weak.
fn enemyAi() void { // 0xB734
    const weak = S8(WEAK_HULL + @as(u32, @intCast(U8(TYPE(0))))) * 4 >= S8(HULL(1));
    const strong = S8(COUR(1)) * U16(CREW(1)) > S8(COUR(0)) * U16(CREW(0));
    const h = S8(HEAD(0));
    if (U8(TREQ(0)) == 0) {
        var d = (h - U8(BEAR(0))) & 15;
        if (d == 8) d = E.rng(16);
        var dec = S8(idx(BEARING_TURN, d));
        if (d == 0) bombLaunch(0);
        if (dec == 0) {
            var si = S8(idx(HEAD_DY_SIGN, h)) * (S16(SY(0)) - S16(SY(1)));
            var di = S8(idx(HEAD_DX_SIGN, h)) * (S16(SX(0)) - S16(SX(1)));
            if (di != 0) si = @intCast(@abs(si));
            if (si != 0) di = @intCast(@abs(di));
            if (si < di) {
                dec = S8(idx(BEARING_TURN_ALT, h));
            } else if (si > di) dec = -S8(idx(BEARING_TURN_ALT, h));
        }
        if (weak or strong or U16(DIST) > 0x5F) W8(TREQ(0), dec);
        if (U8(BOMB(1)) != 0) W8(TREQ(0), E.rng(3) - 1);
    }
    const lim: i32 = if (weak) 3 else 2;
    if (lim < S8(SET(0))) {
        W8(SREQ(0), E.rng(3) - 1);
    } else W8(SREQ(0), E.rng(2));
    if (strong and U16(DIST) < 0x55) _ = grapple(0);
}

/// Our ship from the keyboard: arrows steer and set speed, Enter grapple, Space catapult, R
/// retreat. Returns 4 to retreat.
fn playerKeys() i32 { // 0xC390
    const d = E.platDirs();
    var r: i32 = 0;
    if (d != E.Dirs{}) {
        if (d.up) W8(SREQ(1), 1);
        if (d.down) W8(SREQ(1), 0xFF);
        if (d.left) W8(TREQ(1), 0xFF);
        if (d.right) W8(TREQ(1), 1);
    }
    const k = E.platPollKey();
    if (k < 0) {
        E.intro_vars.g_quit = true;
        return 4;
    }
    if (k == 'r' or k == 'R') {
        r = 4;
    } else if (k == E.KEY_ENTER or k == '+') {
        W8(GRAP(1), 0x14);
    } else if (k == ' ' or k == E.KEY_FIRE_ALT) bombLaunch(1);
    return r;
}

// ---- boarding (0xBC12) ----

/// How many of a crew fall in a round of boarding (by courage).
fn kills(side: i32, cour: i32) i32 { // 0xBDD5
    var n: i32 = 0;
    var k: i32 = 0;
    while (k < U16(CREW(side))) : (k += 1) {
        if (E.rng(100) < cour and E.rng(100) < 0x19) n += 1;
    }
    return n;
}

/// Waits until `ticks` ticks have passed since timerMark(0).
fn wait0(ticks: u32) void {
    while (E.timerElapsed(0) < ticks and !E.intro_vars.g_quit) _ = E.sysFrame();
}

/// The sinking message: three string pointers joined.
fn sinkMessage() void {
    var b: E.Text(400) = .{};
    _ = b.append(E.dsStr(E.dsU16(SINK_MSG_1))).append(E.dsStr(E.dsU16(SINK_MSG_2))).append(E.dsStr(E.dsU16(SINK_MSG_3)));
    E.messageBox(b.z());
}

/// Boarding: the crews fight until one side is beaten.
fn boarding(who: i32) void {
    var rounds: i32 = 0x14;
    W8(SHOW_SHIPS, 0);
    E.timerMark(0);
    wait0(0x24);
    if (who & 2 != 0) W8(COUR(0), U8(COUR(0)) + 10);
    if (who & 1 != 0) W8(COUR(1), U8(COUR(1)) + 10);
    W8(OAR(0), 6);
    W8(OAR(1), 6);
    W16(GRAPPLE_RANGE, 0x48);
    const cx = @divTrunc(S16(SX(1)) + S16(SX(0)), 2);
    const cy = @divTrunc(S16(SY(1)) + S16(SY(0)), 2);
    while (((U16(CREW(0)) != 0 and U16(CREW(1)) != 0) or rounds != 0) and !E.intro_vars.g_quit) {
        while (tel(2) <= 8 and !E.intro_vars.g_quit) _ = E.sysFrame();
        tmark(2);
        if (rounds != 0) rounds -= 1;
        if (tel(8) > U16(GRAPPLE_RANGE)) {
            tmark(8);
            W16(GRAPPLE_RANGE, E.rng(0x6C));
            const a = kills(0, U8(COUR(0)));
            const b = kills(1, U8(COUR(1)));
            W16(CREW(1), subFloor(U16(CREW(1)), a, 0));
            W16(CREW(0), subFloor(U16(CREW(0)), b, 0));
        }
        G.g_color = SEA;
        E.gfxFillRect(0, 0, 0x13F, 0xB9);
        drawShip(1);
        drawShip(0);
        draw(&s_smok, E.rng(3), cx, cy);
        hud();
        present();
    }
    if (U16(CREW(0)) == 0) {
        W8(HULL(0), 0);
        W16(SINK_MSG_3, U16(MSG_ROME_SUNK));
    }
    if (U16(CREW(1)) == 0) {
        W8(HULL(1), 0);
        W16(SINK_MSG_3, U16(if (U8(HULL(0)) != 0) MSG_ENEMY_SUNK else MSG_BOTH_SUNK));
    }
    E.gfxSaveRect(0, 0, E.SCR_W - 1, E.SCR_H - 1);
    endBuffering();
    E.fontSelect(ds.FONT_MAIN);
    W16(SINK_MSG_1, U16(if (who & 2 != 0) MSG_ROME_SINKS_IT else MSG_THEY_SINK_IT));
    sinkMessage();
    E.fontSelect(FONT_HUD);
}

// ---- fleets exchange missiles (0xDA7A) and take losses (0xDD58 / 0xDE7B) ----

/// Adds to a DGROUP u32 counter.
fn add32(a: u32, v: u32) void {
    const t = (E.dsU16(a) | @as(u32, E.dsU16(a + 2)) << 16) +% v;
    W16(a, t & 0xFFFF);
    W16(a + 2, t >> 16);
}

/// Applies Rome's losses to its fleet and to the legion on board.
fn romeLosses(r: i32) void { // 0xDD58
    if (U16(ROMAN_SHIPS) == 0) return;
    const rships: u32 = @intCast(U16(ROMAN_SHIPS));
    var lost: u32 = 0;
    var t: u32 = 0;
    var fleet = data_import.get_fleet(r);
    while (t < C.N_SHIP_TYPES) : (t += 1) {
        var n: u32 = fleet.get_ship_number(@intCast(t));
        const v: u32 = @as(u16, @truncate(n *% @as(u32, @intCast(U16(ROMAN_DEAD))) +% @as(u32, @intCast(U16(CREW_REMAINDER + 2 * t)))));
        var q = v / rships;
        W16(CREW_REMAINDER + 2 * t, v % rships);
        if (n >= q) {
            n -= q;
        } else {
            q = n;
            n = 0;
        }
        fleet.set_ship_number(@intCast(t), @intCast(n));
        lost += q;
    }
    data_import.write_fleet(r, fleet);
    if (lost == 0) return;
    add32(ds.ROMAN_SHIPS_SUNK, lost);
    if (U16(ROMAN_ARMY) == 0) return;
    const l = fleet.legion;
    var legion = data_import.get_legion(l);
    var inf: u32 = legion.infantry;
    var cav: u32 = legion.cavalry;
    var men: u32 = @as(u32, @intCast(fleet.men_per_ship)) *% lost;
    var dc: u32 = (men *% cav) / @as(u32, @intCast(U16(ROMAN_ARMY))) >> 2;
    if (dc <= cav) {
        cav -= dc;
    } else {
        dc = cav;
        cav = 0;
    }
    legion.cavalry = @intCast(cav);
    men -%= dc;
    if (men <= inf) {
        inf -= men;
    } else {
        men = inf;
        inf = 0;
    }
    legion.infantry = @intCast(inf);
    data_import.write_legion(l, legion);
    add32(ds.ROMAN_LOSSES, men +% dc);
}

/// Applies the enemy's losses to its fleet and to the army it carries.
fn enemyLosses(e: i32) void { // 0xDE7B
    var fleet = data_import.get_fleet(e);
    const t: u8 = @intCast(U8(TYPE(0))); // the enemy has ships of one type only
    var n: u32 = fleet.get_ship_number(t);
    var h: u32 = @intCast(U16(ENEMY_SHIPS_LOST));
    if (n >= h) {
        n -= h;
    } else {
        h = n;
        n = 0;
    }
    fleet.set_ship_number(t, @intCast(n));
    data_import.write_fleet(e, fleet);
    if (h == 0) return;
    add32(ds.ENEMY_SHIPS_SUNK, h);
    if (U16(ENEMY_ARMY) == 0) return;
    const army: u32 = @intCast(U16(ENEMY_ARMY));
    const x = fleet.legion;
    var enemy = data_import.get_enemy(x);
    var cav: u16 = enemy.cavalry;
    var inf: u16 = enemy.infantry;
    var el: u8 = enemy.elephants;
    var men: u32 = @as(u32, @intCast(fleet.men_per_ship)) *% h;
    var de: u32 = (el *% men) / army >> 3;
    if (de <= el) {
        el -= @intCast(de);
    } else {
        de = el;
        el = 0;
    }
    enemy.elephants = @intCast(el);
    men -%= de;
    var dc: u32 = (men *% cav) / army >> 2;
    if (dc <= cav) {
        cav -= @intCast(dc);
    } else {
        dc = cav;
        cav = 0;
    }
    enemy.cavalry = cav;
    men -%= dc;
    if (men <= inf) {
        inf -= @intCast(men);
    } else {
        men = inf;
        inf = 0;
    }
    enemy.infantry = inf;
    data_import.write_enemy(x, enemy);
    add32(ds.ENEMY_LOSSES, men +% de +% dc);
}

/// Adds one to a DGROUP u16 counter.
fn inc16(a: u32) void {
    W16(a, U16(a) + 1);
}

/// The fleets' exchange after the flagship duel; true if a fleet is destroyed.
fn volley(r: i32, e: i32) bool { // 0xDA7A
    const rome_fleet = data_import.get_fleet(r);
    const enemy_fleet = data_import.get_fleet(e);

    var a: u32 = ENEMY_SHIPS_LOST;
    while (a < VOLLEY_END) : (a += 2) W16(a, 0);
    const l = rome_fleet.legion;
    if (l != C.NONE) {
        const legion = data_import.get_legion(l);
        W16(ROMAN_ARMY, legion.infantry +% legion.cavalry);
        var m: i32 = 0;
        while (m < U16(ROMAN_ARMY)) : (m += 0x1F4) {
            if (E.rng(100) <= 5) inc16(ENEMY_SHIPS_LOST);
        }
    }
    var t: i32 = 0;
    while (t < C.N_SHIP_TYPES) : (t += 1) {
        const rfleet = data_import.get_fleet(r);
        const n = rfleet.get_ship_number(@intCast(t));
        W16(ROMAN_SHIPS, U16(ROMAN_SHIPS) + n);
        const k: u32 = @intCast(diff() * 3 + t);
        var p = U8(RAM_DAMAGE + k);
        if (U8(HULL(1)) == 0) p = U8(ENEMY_SINK_PIC + k);
        var m: i32 = 0;
        while (m < n) : (m += 1) {
            if (E.rng(100) <= p) inc16(ENEMY_SHIPS_LOST);
        }
    }
    if (U16(ROMAN_SHIPS) != 0) {
        const n = U8(VOLLEY_BY_DIFF + @as(u32, @intCast(diff())));
        var m: i32 = 0;
        while (m < n) : (m += 1) {
            if (E.rng(100) <= @divTrunc(S8(HULL(1)), 4)) inc16(ENEMY_SHIPS_LOST);
        }
    }
    const x = enemy_fleet.legion;
    if (enemy_fleet.has_legion()) {
        const enemy = data_import.get_enemy(x);
        W16(ENEMY_ARMY, enemy.cavalry +% enemy.infantry);
        var m: i32 = 0;
        while (m < U16(ENEMY_ARMY)) : (m += 0x1F4) {
            if (E.rng(100) <= 5) inc16(ROMAN_DEAD);
        }
    }
    const t0: u32 = @intCast(U8(TYPE(0)));
    W16(ENEMY_SHIPS, enemy_fleet.get_ship_number(@intCast(t0)));
    var p = U8(WEAK_HULL + t0);
    if (U8(HULL(0)) == 0) p = U8(ROMAN_SINK_PIC + t0);
    var m: i32 = 0;
    while (m < U16(ENEMY_SHIPS)) : (m += 1) {
        if (E.rng(100) <= p) inc16(ROMAN_DEAD);
    }
    if (U16(ENEMY_SHIPS) != 0) {
        for (0..4) |_| {
            if (E.rng(100) <= @divTrunc(S8(HULL(0)), 4)) inc16(ROMAN_DEAD);
        }
    }
    if (U16(ROMAN_SHIPS) != 0) romeLosses(r);
    if (U16(ENEMY_SHIPS) != 0) enemyLosses(e);
    const rs = data_import.get_fleet(r).get_number_of_ships(); // after the losses
    const es = data_import.get_fleet(e).get_number_of_ships();
    W16(ROMAN_SHIPS, rs);
    W16(ENEMY_SHIPS, es);
    return rs == 0 or es == 0;
}

// ---- sinking (0xD41C, 0xD636) ----

/// Hull rectangle of a ship for the sinking scene.
fn bbox(i: i32) Rect4 { // 0xD943
    const t = HULL_BOXES + 8 * @as(u32, @intCast(U8(TYPE(i))));
    return .{ S16(t) + S16(SX(i)), S16(t + 2) + S16(SY(i)), S16(t + 4) + S16(SX(i)), @min(S16(t + 6) + S16(SY(i)), 0xB9) };
}

/// The rectangle a picture covers at (x, y), or all zeros.
fn picRect(p: ?*const E.Pic, x: i32, y: i32) Rect4 {
    const q = p orelse return .{ 0, 0, 0, 0 };
    const x0 = x - q.x;
    const y0 = y - q.y;
    return .{ x0, y0, x0 + q.w, y0 + q.h };
}

/// Bounding rectangle of a ship's hull and oars.
fn hullOarsRect(i: i32) Rect4 { // 0xD9A6
    const a = picRect(frame(&s_ship[@intCast(i)], S8(HEAD(i))), S16(SX(i)), S16(SY(i)));
    const h = S8(HEAD(i));
    const f = S8(idx(OAR_FRAME_BASE, h));
    const o = if (h < 8) frame(&s_oars1, f + 6) else frame(&s_oars2, f - 50);
    const b = picRect(o, S16(SX(i)), S16(SY(i)));
    return .{ @min(a[0], b[0]), @min(a[1], b[1]), @max(a[2], b[2]), @max(a[3], b[3]) };
}

/// After boarding, the winning ship backs away from the other.
fn part(di: i32) void { // 0xD41C: the winner backs off
    if (di == 0) return;
    G.g_color = SEA;
    if (di == 3) {
        E.gfxTargetBg();
        E.gfxFillRect(0, 0, 0x13F, 0xB9);
        return;
    }
    const lose: i32 = if (di & 1 != 0) 1 else 0;
    const win = lose ^ 1;
    const lr = bbox(lose);
    var done = false;
    W8(OAR(win), 6);
    W8(OAR(lose), 3);
    var wr = hullOarsRect(win);
    const dir: i32 = if (S8(HEAD(lose)) > 4 and S8(HEAD(lose)) < 0x0C) -1 else 1;
    var cx = S16(SX(lose));
    var cy = S16(SY(lose));
    if (overlap(&wr, &lr)) {
        cx = @divTrunc(cx + S16(SX(win)), 2);
        cy = @divTrunc(cy + S16(SY(win)), 2);
    }
    while (!done and !E.intro_vars.g_quit) {
        E.timerMark(0);
        E.gfxFillRect(0, 0, 0x13F, 0xB9);
        const ov = overlap(&wr, &lr);
        if (ov) {
            const h = S8(HEAD(win));
            add16(SX(win), S8(idx(SINK_DX, h)));
            add16(SY(win), S8(idx(SINK_DY, h)));
            W8(OAR(win), U8(OAR(win)) - 1);
            if (S8(OAR(win)) < 0) W8(OAR(win), 6);
            if (U8(OAR(win)) == 5) W8(OAR(win), 3);
            wr = hullOarsRect(win);
        }
        if (S8(HEAD(lose)) == 4) {
            if (!ov) done = true;
        } else W8(HEAD(lose), (U8(HEAD(lose)) + dir) & 15);
        drawShip(win);
        drawShip(lose);
        draw(&s_smok, E.rng(3), cx, cy);
        present();
        wait0(0x0E);
    }
    W8(OAR(lose), 6);
    E.gfxSaveRect(0, 0, E.SCR_W - 1, E.SCR_H - 1);
    endBuffering();
    E.gfxTargetBg();
    G.g_color = SEA;
    E.gfxFillRect(0, 0, 0x13F, 0xB9);
    drawShip(win);
}

/// Moves and draws one shark around the sinking ship.
fn shark(k: u32) void { // 0xD8C5
    if (s_shark.count() == 0) return;
    const x = S16(SHARK_X + 2 * k);
    const y = S16(SHARK_Y + 2 * k);
    G.g_color = SEA;
    E.gfxFillRect(x - 5, y - 3, x + 4, y + 2);
    W16(SHARK_X + 2 * k, x + 1);
    draw(&s_shark, S8(SHARK_FRAME + k), x + 1, y);
    W8(SHARK_FRAME + k, U8(SHARK_FRAME + k) + 1);
    if (S8(SHARK_FRAME + k) == 5) {
        if (E.rng(10) != 0) W8(SHARK_FRAME + k, 2);
    } else if (S8(SHARK_FRAME + k) == 8) W8(SHARK_FRAME + k, 0);
}

/// Places shark k by a sinking ship's rectangle.
fn sharkStart(k: u32, r: *const Rect4, f: i32) void {
    W16(SHARK_X + 2 * k, r[0]);
    W16(SHARK_Y + 2 * k, r[3] + 4);
    if (r[3] + 4 >= 0xB9) W16(SHARK_Y + 2 * k, r[1] - 2);
    W8(SHARK_FRAME + k, f);
}

/// True if shark k is inside rectangle r.
fn sharkIn(k: u32, r: *const Rect4) bool {
    const x = S16(SHARK_X + 2 * k);
    const y = S16(SHARK_Y + 2 * k);
    return x >= r[0] and x <= r[2] and y >= r[1] and y <= r[3];
}

/// Shows a ship sinking (with the sharks).
fn sinking(di: i32) void { // 0xD636
    if (di == 0) return;
    var a: E.Archive = undefined;
    if (!E.arcOpen(&a, "MNAVAL")) return;
    const rr = bbox(1);
    const er = bbox(0);
    var have = [2]bool{ false, false };
    var done = [2]bool{ false, false };
    var name: E.Text(8) = .{};
    _ = name.append(E.dsStr(E.dsU16(SINK_SET_NAME)));
    s_sink = .{ NO_SET, NO_SET };
    s_sink_shared = false;
    if (di & 1 != 0) {
        name.buf[0] = E.dsU8(SINK_SET_LETTER + @as(u32, @intCast(U8(TYPE(1)))));
        if (!E.spritesLoad(&s_sink[1], &a, name.z())) {
            E.arcClose(&a);
            return E.messageBox(text_import.get_fixed_string(sttx.STR_FAILED_TO_LOAD_HUMAN_SINKING));
        }
        have[1] = true;
        sharkStart(0, &rr, 0);
    }
    if (di & 2 != 0) {
        if (have[1] and U8(TYPE(0)) == U8(TYPE(1))) {
            s_sink[0] = s_sink[1];
            s_sink_shared = true;
        } else {
            name.buf[0] = E.dsU8(SINK_SET_LETTER + @as(u32, @intCast(U8(TYPE(0)))));
            if (!E.spritesLoad(&s_sink[0], &a, name.z())) {
                E.arcClose(&a);
                E.messageBox(text_import.get_fixed_string(sttx.STR_FAILED_TO_LOAD_COMPUTER));
                if (have[1]) E.spritesFree(&s_sink[1]);
                return;
            }
        }
        have[0] = true;
        sharkStart(1, &er, 1);
    }
    s_shark = NO_SET;
    _ = E.spritesLoad(&s_shark, &a, text_import.get_fixed_string(sttx.STR_SHARK));
    E.arcClose(&a);
    E.gfxTargetBg();
    if (have[1]) draw(&s_sink[1], 0, S16(SX(1)), S16(SY(1)));
    if (have[0]) draw(&s_sink[0], 0, S16(SX(0)), S16(SY(0)));
    E.gfxTargetScreen();
    E.gfxCopyBg(0, 0, E.SCR_W - 1, E.SCR_H - 1);
    E.gfxTargetBg();
    G.g_color = SEA;
    var f: i32 = 0;
    while (!(done[0] or !have[0]) or !(done[1] or !have[1])) : (f += 1) {
        if (E.intro_vars.g_quit) break;
        E.timerMark(0);
        if (have[1] and !done[1]) {
            if (!sharkIn(0, &er)) shark(0);
            if (S16(SINK_FRAMES + 2 * @as(u32, @intCast(U8(TYPE(1))))) > f) {
                G.g_color = SEA;
                E.gfxFillRect(rr[0], rr[1], rr[2], rr[3]);
                draw(&s_sink[1], f, S16(SX(1)), S16(SY(1)));
            } else done[1] = true;
        }
        if (have[0] and !done[0]) {
            if (!sharkIn(1, &rr)) shark(1);
            if (S16(SINK_FRAMES + 2 * @as(u32, @intCast(U8(TYPE(0))))) > f) {
                G.g_color = SEA;
                E.gfxFillRect(er[0], er[1], er[2], er[3]);
                draw(&s_sink[0], f, S16(SX(0)), S16(SY(0)));
            } else done[0] = true;
        }
        present();
        wait0(0x0E);
    }
    if (have[1]) E.spritesFree(&s_sink[1]);
    if (have[0] and !s_sink_shared) E.spritesFree(&s_sink[0]);
    E.spritesFree(&s_shark);
}

// ---- set-up ----

/// Lets the player choose the flag ship from the ship types the fleet has.
fn chooseShip(r: i32) i32 { // 0xC29D
    var list: [3]i32 = undefined;
    var n: u32 = 0;
    var t: i32 = 0;
    const rfleet = data_import.get_fleet(r);
    while (t < C.N_SHIP_TYPES) : (t += 1) {
        if (rfleet.get_ship_number(@intCast(t)) == 0) continue;
        list[n] = t;
        const ut: u32 = @intCast(t);
        W16(FLAGSHIP_ITEMS + ds.MITEM_SIZE * n, U16(FLAGSHIP_NAMES + 2 * ut));
        W8(FLAGSHIP_ITEMS + ds.MITEM_KEY + ds.MITEM_SIZE * n, U8(FLAGSHIP_KEYS + ut));
        n += 1;
    }
    W8(M_FLAGSHIP + ds.MENU_COUNT, n);
    if (n == 0) return 0xFF;
    var k: i32 = 0;
    if (n > 1) {
        W16(M_FLAGSHIP + ds.MENU_Y1, if (n == 2) 0x76 else 0x82);
        E.menuDraw(M_FLAGSHIP, .bevel);
        k = E.menuRun(M_FLAGSHIP);
        if (k == 0xFF or k >= @as(i32, @intCast(n))) return 0xFF;
    }
    return list[@intCast(k)];
}

/// Puts both ships at their start positions, headings and speeds.
fn reset() void { // 0xBE38
    W8(HEAD(1), 0x0C);
    W8(HEAD(0), 4);
    W8(OAR(0), 6);
    W8(OAR(1), 6);
    W16(SX(1), S16(START_X1));
    W16(SY(1), S16(START_Y1));
    W16(SX(0), S16(START_X0));
    W16(SY(0), S16(START_Y0));
    W16(XF(0), 0);
    W16(YF(0), 0);
    W16(XF(1), 0);
    W16(YF(1), 0);
    W8(SET(0), 1);
    W8(SET(1), 1);
    W8(SPD(1), U8(SPEED_BY_SETTING + 1 + 5 * @as(u32, @intCast(U8(TYPE(1))))));
    W8(SPD(0), U8(SPEED_BY_SETTING + 1 + 5 * @as(u32, @intCast(U8(TYPE(0))))));
    W8(SMOKE(0), 0);
    W8(SMOKE(1), 0);
    W8(GRAP(0), 0);
    W8(GRAP(1), 0);
    W8(SHOW_SHIPS, 0);
    var a: u32 = SREQ(0);
    while (a < XF(0)) : (a += 1) W8(a, 0); // speed and turn requests
    W8(BOMB(0), 0);
    W8(BOMB(1), 0);
    W8(FIRE(0), 0);
    W8(FIRE(1), 0);
    W16(FRONT, 1);
    W16(GRAPPLE_RANGE, 0xD8);
}

/// Frees the naval battle's sprites.
fn freeAll() void { // 0xC33B
    if (!s_ship_shared) E.spritesFree(&s_ship[1]);
    E.spritesFree(&s_ship[0]);
    E.spritesFree(&s_oars1);
    E.spritesFree(&s_oars2);
    E.spritesFree(&s_bombs);
    E.spritesFree(&s_smok);
    E.spritesFree(&s_flag);
    sys.free(s_col);
    s_col = null;
    s_ship = .{ NO_SET, NO_SET };
}

/// Loads the naval battle's pictures and sprites; false on failure.
fn loadAll() bool { // 0xBF79
    var a: E.Archive = undefined;
    var ok = false;
    s_ship = .{ NO_SET, NO_SET };
    s_oars1 = NO_SET;
    s_oars2 = NO_SET;
    s_bombs = NO_SET;
    s_smok = NO_SET;
    s_flag = NO_SET;
    s_ship_shared = false;
    if (E.arcOpen(&a, "NAVL")) {
        if (E.arcLoad(&a, text_import.get_fixed_string(sttx.STR_GALLEYS_LZW))) |img| { // galleys.lzw: a raw MCGA picture
            const m = @min(img.len, G.g_bg.len);
            @memcpy(G.g_bg[0..m], img[0..m]);
            sys.free(img);
        }
        const oars1 = E.spritesLoad(&s_oars1, &a, text_import.get_fixed_string(sttx.STR_OARS1));
        const oars2 = E.spritesLoad(&s_oars2, &a, text_import.get_fixed_string(sttx.STR_OARS2));
        ok = oars1 and oars2;
        E.arcClose(&a);
    }
    if (!E.arcOpen(&a, "MNAVAL")) return false;
    E.gfxTargetScreen();
    E.gfxCopyBg(0, 0, E.SCR_W - 1, E.SCR_H - 1);
    ok = E.spritesLoad(&s_bombs, &a, text_import.get_fixed_string(sttx.STR_BOMBS)) and ok;
    ok = E.spritesLoad(&s_smok, &a, text_import.get_fixed_string(sttx.STR_SMOK)) and ok;
    ok = E.spritesLoad(&s_ship[0], &a, E.dsStr(E.dsU16(SHIP_SETS + 2 * @as(u32, @intCast(U8(TYPE(0))))))) and ok;
    if (U8(TYPE(1)) != U8(TYPE(0))) {
        ok = E.spritesLoad(&s_ship[1], &a, E.dsStr(E.dsU16(SHIP_SETS + 2 * @as(u32, @intCast(U8(TYPE(1))))))) and ok;
    } else {
        s_ship[1] = s_ship[0];
        s_ship_shared = true;
    }
    s_col = E.arcLoad(&a, text_import.get_fixed_string(sttx.STR_COLLIDE_LZW));
    if (s_col != null) {
        var off: u32 = 0;
        for (&s_colo, 0..) |*o, k| {
            o.* = off;
            off += E.dsU8(COLLIDE_SIZES + @as(u32, @intCast(k)));
        }
        if (off > s_col.?.len) {
            sys.free(s_col);
            s_col = null;
        }
    }
    if (s_col == null) ok = false;
    _ = E.spritesLoad(&s_flag, &a, text_import.get_fixed_string(sttx.STR_FLAG));
    E.arcClose(&a);
    E.musicPlay(SONG_NAVAL);
    if (!ok) freeAll();
    return ok;
}

var s_sea_last: u32 = 0;

/// Cycles the sea colours on the title screen.
fn seaCycle() void { // 0xC1E4 (MCGA): waves on the title
    if (E.platTicks() -% s_sea_last < 4) return;
    s_sea_last = E.platTicks();
    W8(SEA_PHASE_A, U8(SEA_PHASE_A) + 1);
    if (U8(SEA_PHASE_A) > 5) W8(SEA_PHASE_A, 0);
    W8(SEA_PHASE_B, U8(SEA_PHASE_B) + 1);
    if (U8(SEA_PHASE_B) > 4) W8(SEA_PHASE_B, 0);
    var k: u32 = 0;
    while (k < 6) : (k += 1) {
        const s = SEA_RGB_A + 6 * k;
        E.gfxSetDac(U16(SEA_DAC_A + 2 * ((@as(u32, @intCast(U8(SEA_PHASE_A))) + k) % 6)), U16(s), U16(s + 2), U16(s + 4));
    }
    k = 0;
    while (k < 5) : (k += 1) {
        const s = SEA_RGB_B + 6 * k;
        E.gfxSetDac(U16(SEA_DAC_B + 2 * ((@as(u32, @intCast(U8(SEA_PHASE_B))) + k) % 5)), U16(s), U16(s + 2), U16(s + 4));
    }
}

/// The naval battle title screen, until a key or click.
fn title() void { // 0xC12E
    var f: i32 = 0;
    var mx: i32 = 0;
    var my: i32 = 0;
    E.gfxTargetBg();
    while (!E.intro_vars.g_quit) {
        seaCycle();
        if (tel(0) > 3) {
            tmark(0);
            G.g_color = 0x80;
            E.gfxFillRect(0x26, 2, 0x44, 0xF);
            f += 1;
            if (f > 3) f = 0;
            draw(&s_flag, f, 0x26, 5);
            present();
        }
        const k = E.sysFrame();
        if (k < 0 or k > 0 or E.platMouse(&mx, &my) != 0) break;
    }
    E.gfxSaveRect(0, 0, E.SCR_W - 1, E.SCR_H - 1);
    endBuffering();
    E.spritesFree(&s_flag);
    E.uiWaitRelease();
}

/// Fills in and shows the battle report (outcome, duel, both fleets).
fn report(result: E.NavalResult, flag: i32, duel: i32) void { // 0xB633
    const duel_msg = [4]u32{ sttx.STR_EMPTY, sttx.STR_THE_GODS_FROWN, sttx.STR_NEPTUNE_AND_MARS_SMILE, sttx.STR_SUCH_COMMANDERS };
    W16(RPT_DUEL, if (duel >= 0 and duel < 4) duel_msg[@intCast(duel)] else sttx.STR_EMPTY);
    if (flag == 8) W16(RPT_DUEL, sttx.STR_THE_ENEMY_ADMIRAL_FLEES);
    switch (result) {
        E.NavalResult{ .rome_sunk = true } => {
            W16(RPT_OUTCOME, if (duel & 1 != 0) sttx.STR_WITH_THE_SINKING_OF_THE_FLAGSHIP else sttx.STR_ALAS_YOUR_SHIP_DUEL);
            if (flag == 8) W16(RPT_OUTCOME, sttx.STR_IN_SPITE_OF_COWARDLY_FLIGHT);
        },
        E.NavalResult{ .enemy_gone = true } => {
            inc16(ds.FLEET_VICTORIES); // naval victories
            W16(RPT_OUTCOME, if (duel & 1 != 0) sttx.STR_IN_SPITE_OF_ADMIRALS_BATH else sttx.STR_THE_ENEMY_FORCE_IS_DISHEARTENED);
            if (flag == 8) W16(RPT_OUTCOME, sttx.STR_THEIR_LEADERS_FLIGHT);
        },
        E.NavalResult{ .rome_sunk = true, .enemy_gone = true } => W16(RPT_OUTCOME, sttx.STR_THE_FLEETS_FIGHT_UNTIL_SUNSET),
        E.NavalResult{ .retreat = true } => W16(RPT_OUTCOME, sttx.STR_YOU_RETREAT_TO_SAFETY),
        else => {},
    }
    clipBottom(0xC7);
    E.fontSelect(ds.FONT_MAIN);
    var b: E.Text(1024) = .{};
    var p: u32 = RPT_OUR_FLEET;
    while (p < BEARING_TURN) : (p += 2) _ = b.append(E.dsStr(E.dsU16(p)));
    E.messageBox(b.z());
}

// ---- entry: ovl5 0xB15A(Roman fleet, enemy fleet) ----

/// The fleets' courage: the legion's / army's on board, or the home province's.
fn provinceCourage(f: i32) i32 {
    const fleet_home = data_import.get_fleet(f).home;
    return data_import.get_province(fleet_home).courage;
}

/// A naval battle (overlay 5) between Roman fleet r and enemy fleet e; returns the outcome
/// (1 Rome lost the fleet, 2 the enemy's is gone, 4 both still have ships: Rome retreats).
/// Adds d ships of type t to fleet f (the flag ships leave the fleet for the duel).
fn addShips(f: i32, t: u8, d: i32) void {
    var fleet = data_import.get_fleet(f);
    fleet.set_ship_number(t, @truncate(@as(u32, @bitCast(@as(i32, fleet.get_ship_number(t)) + d))));
    data_import.write_fleet(f, fleet);
}

pub fn navalBattle(r: i32, e: i32) E.NavalResult {
    var rome_fleet = data_import.get_fleet(r);
    var enemy_fleet = data_import.get_fleet(e);

    var result: E.NavalResult = .{};
    var flag: i32 = 0;
    var duel: i32 = 0;
    const pal = G.g_pal;
    W16(CREW_REMAINDER, 0);
    W16(CREW_REMAINDER + 2, 0);
    W16(CREW_REMAINDER + 4, 0);
    const me = chooseShip(r);
    W8(TYPE(1), me);
    if (me == 0xFF) return .{ .retreat = true };
    var t: i32 = 0;
    while (t < C.N_SHIP_TYPES) : (t += 1) {
        if (enemy_fleet.get_ship_number(@intCast(t)) != 0) W8(TYPE(0), t);
    }
    W8(HULL(1), U8(HULL_BY_TYPE + @as(u32, @intCast(U8(TYPE(1))))));
    W8(HULL(0), U8(HULL_BY_TYPE + @as(u32, @intCast(U8(TYPE(0))))));
    E.musicStop();
    if (!loadAll()) return .{};
    title();
    reset();
    inc16(ds.FLEET_BATTLES); // naval battles
    const flag0: u8 = @intCast(U8(TYPE(0))); // the flag ships' types
    const flag1: u8 = @intCast(U8(TYPE(1)));
    addShips(e, flag0, -1); // the flag ships
    W16(CREW(0), U8(ds.SHIP_CAPACITY + @as(u32, @intCast(U8(TYPE(0))))));
    const x = enemy_fleet.legion;
    W8(COUR(0), if (enemy_fleet.has_legion()) data_import.get_enemy(x).courage else provinceCourage(e));
    W8(COUR(0), U8(COUR(0)) + U8(ENEMY_COURAGE_BONUS + @as(u32, @intCast(diff()))));
    addShips(r, flag1, -1);
    W16(CREW(1), U8(ds.SHIP_CAPACITY + @as(u32, @intCast(U8(TYPE(1))))));
    const l = rome_fleet.legion;
    if (rome_fleet.has_legion()) {
        W8(COUR(1), data_import.get_legion(l).courage);
    } else {
        W16(CREW(1), U16(CREW(1)) >> 1);
        W8(COUR(1), provinceCourage(r));
    }
    W8(COUR(1), U8(COUR(1)) + U8(ROMAN_COURAGE_BONUS + @as(u32, @intCast(diff()))));
    screen(r, e);
    clipBottom(0xB9);
    E.gfxTargetBg();
    while (!E.intro_vars.g_quit) {
        W16(DIST, distance());
        W8(BEAR(1), bearing());
        W8(BEAR(0), (U8(BEAR(1)) - 8) & 15);
        const retreat = playerKeys();
        enemyAi();
        turn(1);
        turn(0);
        speed(1);
        speed(0);
        row(1);
        row(0);
        if (flag == 0) flag = borders();
        shipRect(1);
        shipRect(0);
        frontShip();
        var si = ram();
        bombFly(1);
        bombFly(0);
        arrowsLaunch(1);
        arrowsLaunch(0);
        arrowsFly(1);
        arrowsFly(0);
        if (tel(8) > U16(GRAPPLE_RANGE)) { // the rest of the fleets
            tmark(8);
            _ = volley(r, e);
            W16(GRAPPLE_RANGE, (E.rng(9) + 2) * 0x48);
        }
        if (tel(0) > 2) {
            tmark(0);
            G.g_color = SEA;
            E.gfxFillRect(0, 0, 0x13F, 0xB9);
            drawShips();
            si |= grapple(1);
            si |= grapple(0);
            drawMissiles(1);
            drawMissiles(0);
            hud();
            shipCounts(r, e);
            present();
        }
        _ = E.sysFrame();
        if (U8(HULL(1)) == 0 or U8(HULL(0)) == 0) break;
        if (si != 0) { // boarding
            E.musicPlay(SONG_BOARDING);
            boarding(si);
            break;
        }
        if (retreat != 0) {
            flag = retreat;
            break;
        }
        if (flag & 4 != 0) { // the ships drift apart
            E.musicPlay(SONG_NAVAL);
            E.gfxSaveRect(0, 0, E.SCR_W - 1, E.SCR_H - 1);
            endBuffering();
            G.g_color = SEA;
            E.gfxFillRect(0, 0, 0x13F, 0xB9);
            E.fontSelect(ds.FONT_MAIN);
            if (!E.yesNo(text_import.get_fixed_string(sttx.STR_TIDES_OF_BATTLE_REENGAGE))) break;
            flag = 0;
            reset();
            screen(r, e);
            E.gfxTargetBg();
        } else if (flag & 8 != 0) break;
    }
    E.musicPlay(SONG_NAVAL);
    if (U8(HULL(1)) == 0) {
        duel = 1;
        add32(ds.ROMAN_SHIPS_SUNK, 1);
    }
    if (U8(HULL(0)) == 0) {
        duel |= 2;
        add32(ds.ENEMY_SHIPS_SUNK, 1);
    }
    if (duel & 1 == 0) addShips(r, flag1, 1);
    if (duel & 2 == 0) addShips(e, flag0, 1);
    W8(SHOW_SHIPS, 0);
    hud();
    E.gfxSaveRect(0, 0, E.SCR_W - 1, E.SCR_H - 1);
    part(duel);
    freeAll();
    sinking(duel);
    E.gfxTargetBg();
    E.gfxSaveRect(0, 0, E.SCR_W - 1, E.SCR_H - 1);
    endBuffering();
    if (flag == 8) W8(HULL(0), 0);
    if (U8(HULL(1)) == 0 or U8(HULL(0)) == 0) { // fight it out
        while (!volley(r, e) and !E.intro_vars.g_quit) {}
        shipCounts(r, e);
    }
    rome_fleet = data_import.get_fleet(r); // after the battle's losses
    enemy_fleet = data_import.get_fleet(e);
    const rs = rome_fleet.get_number_of_ships();
    const es = enemy_fleet.get_number_of_ships();
    if (rs != 0 and es != 0) result = .{ .retreat = true };
    if (rs == 0) {
        rome_fleet.set_status(.none);
        data_import.write_fleet(r, rome_fleet);
        if (rome_fleet.has_legion()) E.legionDestroy(rome_fleet.legion); // also takes it off the fleet
        result = .{ .rome_sunk = true };
    }
    if (es == 0) {
        enemy_fleet = data_import.get_fleet(e);
        enemy_fleet.set_status(.none);
        data_import.write_fleet(e, enemy_fleet);
        if (enemy_fleet.has_legion()) {
            var enemy = data_import.get_enemy(enemy_fleet.legion);
            enemy.active = 0;
            data_import.write_enemy(enemy_fleet.legion, enemy);
        }
        result.enemy_gone = true;
    }
    W16(RPT_OUR_FLEET, U16(ds.FLEET_NAMES + 2 * @as(u32, @intCast(r))));
    W16(RPT_THEIR_FLEET, U16(ds.FLEET_NAMES + 2 * @as(u32, @intCast(e))));
    W16(RPT_SEA, U16(ds.PROVINCE_NAMES + 2 * @as(u32, @intCast(enemy_fleet.sea))));
    E.gfxTargetScreen();
    report(result, flag, duel);
    E.musicStop();
    G.g_pal = pal;
    clipBottom(0xC7);
    return result;
}

/// root 0x5344: an enemy army crossing the sea becomes fleet record 6.
pub fn armyFleet(e: i32) void {
    const t = E.rng(3);
    const enemy = data_import.get_enemy(e);
    const men: u32 = (@as(u32, enemy.elephants) * 2 + enemy.cavalry) * 4 + enemy.infantry;
    var n: u32 = men / @as(u32, @intCast(U8(ds.SHIP_CAPACITY + @as(u32, @intCast(t)))));
    n += n >> 3;
    if (n == 0) n = 1; // (the original divides by zero here)
    var k: i32 = 0;
    var fleet = data_import.get_fleet(C.ARMY_AT_SEA);
    while (k < C.N_SHIP_TYPES) : (k += 1) {
        fleet.set_ship_number(@intCast(k), if (k == t) @intCast(n) else 0);
    }
    fleet.sea = data_import.get_enemy(e).location;
    fleet.set_status(.ready);
    fleet.legion = @intCast(e);
    fleet.men_per_ship = @truncate(men / n);
    data_import.write_fleet(C.ARMY_AT_SEA, fleet);
}
