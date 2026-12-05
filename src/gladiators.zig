//! The gladiator show: port of overlay 3 (entry ovl3 0xB110). Two
//! gladiators are picked from the school (DS:0x7E3E) and trained for talents; the player steers
//! his own with the direction keys against a computer-controlled opponent, then the crowd
//! decides the loser's fate.

const std = @import("std");
const E = @import("engine.zig");
const ds = @import("ds.zig");
const C = @import("constants.zig");
const text_import = @import("text.zig");
const sttx = @import("translations/static.zig");
const G = E.gfx_vars;

/// DGROUP address of field f of gladiator i (10-byte records).
fn GL(i: i32, f: u32) u32 {
    return 0x7E3E +% 10 *% @as(u32, @intCast(i)) +% f;
}
const GL_NAME = 0; // +0 name +2 number +3 won +4 lost +5 status +6 style +7 kind +8 level
const GL_NUMBER = 2;
const GL_WON = 3;
const GL_LOST = 4;
const GL_STATUS = 5; // nonzero while in a show
const GL_STYLE = 6; // 4 = shifted portrait
const GL_KIND = 7; // sprite set; frame in the selection screen
const GL_LEVEL = 8;
const N_GLADIATORS = 10;
const FIRST_CAT = 10; // offers 10-12 are big cats
const N_CATS = 3;
const NO_GLADIATOR = 0xFF;
const STYLE_CAT = 4;
const ST_CHOSEN = 1; // GL_STATUS: chosen for this show ...
const ST_OFFERED = 3; // ... or offered on the cards
const N_OFFERS = 6;
// DGROUP tables (ovl3)
const ARENA_LINES = 0x7BDA; // {colour, y} per line of the arena background
const ARENA_LINES_END = 0x7C1A;
const ARENA_PROPS = 0x7C1E; // {x, y, frame}
const ARENA_PROPS_END = 0x7C72;
const LEVEL_NAMES = 0x7C6E; // string pointers: "Trainee", ...
const CAT_NAMES = 0x7C76; // "Fat", ...
const PRICE_TAIL = 0x7C7E; // " (20 Talents)"
const TRAIN_ITEMS = 0x7C80; // M_TRAIN items
const PLAYER_SETS = 0x7BCC; // string pointers by kind: "rman", "rwimp"
const FOE_SETS = 0x7BD0; // "lman", "lwimp", "lcatN"
const THUMB_UP_RECT = 0x7EC0; // s16 x0, y0, x1, y1
const THUMB_DOWN_RECT = 0x7EC8;
const PLAYER_GROUND = 0x7ED0; // u8 by kind
const FOE_GROUND = 0x7ED2;
const PLAYER_MOVES = 0x7FE8; // u16 move table by kind: 4 bytes per move {dx, next, frame, flags}
const FOE_MOVES = 0x7FEC;
const CLOSE_MOVES = 0x7FF6; // u8 x 10: the foe's choice when close
const NEAR_MOVES = 0x8000;
const CROWD_SONGS = 0x800A; // u8 song by mood
const AI_ACC = 0x800D; // u8 the foe acts when this reaches AI_THRESHOLD
const AI_THRESHOLD = 30;
const MY_GLADIATOR = 0xAA51;
const FOE_GLADIATOR = 0xAA50;
const CROWD_MAX = 30;
const TRAIN_COST = 10; // talents per training level
const N_LEVELS = 4;
const MV_STAND = 0; // moves
const MV_ADVANCE = 1;
const MV_BACK = 2;
const MV_FALL = 9;
const MV_DONE = 0xFF;
const ARENA_Y = 0x7E; // arenabtm.cbm goes below this line
const T_FANFARE = 0x1B0;
const T_BORED = 0xD8; // the crowd gets bored
const X_MIN = 0x1E; // fighters stay between these
const X_MAX = 0x122;
const M_TRAIN = 0x7CB0;
const SCRATCH = 0xF800; // menu item texts (the original builds them on its stack)
const ITEM_TEXT_SIZE = 0x19;
const HEALTH_COLOR = 0x36;
const SONG_FANFARE = 4;
const SONG_SELECT = 7;
const SONG_FIGHT = 5;

var s_show: E.SpriteSet = .{}; // DS:0xC2BA
var s_arena: E.SpriteSet = .{}; // DS:0xC2B4
var s_pset: E.SpriteSet = .{}; // DS:0xC2B6
var s_oset: E.SpriteSet = .{}; // DS:0xC2B8
var s_btm: [E.SCR_W * E.SCR_H]u8 = @splat(0); // arenabtm.cbm, background slot 4 (DS:0xC0BE)
var s_btm_h: usize = 0;

/// A fighter, DS:0xAA52 (player) / DS:0xAA6A (opponent).
const Fighter = struct {
    table: u32 = 0, // +0 move table: 4-byte entries {dx, next, frame, flags}
    x: i32 = 0, // +2
    y: i32 = 0, // +4
    move: u8 = 0, // +6
    last: u8 = 0, // +7
    level: u8 = 0, // +8
    ground: u8 = 0, // +9 lying-down move
    health: i8 = 0, // +0x0A

    fn entry(f: *const Fighter, k: u32) u8 {
        return E.dsU8(f.table +% 4 * @as(u32, f.move) +% k);
    }
    /// The current move: step, next move, sprite frame, flags.
    fn dx(f: *const Fighter) i32 {
        return @as(i8, @bitCast(f.entry(0)));
    }
    fn next(f: *const Fighter) u8 {
        return f.entry(1);
    }
    fn frame(f: *const Fighter) i32 {
        return f.entry(2);
    }
    fn flags(f: *const Fighter) i32 {
        return f.entry(3);
    }
};

var P: Fighter = .{};
var O: Fighter = .{};
var s_crowd: i32 = 0; // DS:0xAA62, 0..30
var s_up: i32 = 0; // DS:0xAA60
var s_down: i32 = 0; // DS:0xAA68
var s_mood: i32 = 0; // DS:0xAA66 (song DS:0x800A[mood])
var s_hits: i32 = 0; // DS:0xAA5E
var s_blocks: i32 = 0; // DS:0xAA64

/// Draws a sprite frame if it exists.
fn draw(s: *const E.SpriteSet, frame: i32, x: i32, y: i32) void {
    if (frame >= 0 and frame < s.count()) E.gfxDrawPic(&s.frames[@intCast(frame)], x, y);
}

/// True if (x, y) lies in the inclusive rectangle.
fn inRect(x: i32, y: i32, x0: i32, y0: i32, x1: i32, y1: i32) bool { // root 0x8264
    return x >= x0 and x <= x1 and y >= y0 and y <= y1;
}
/// True if (x, y) lies in the rectangle stored at DS:r.
fn inDsRect(x: i32, y: i32, r: u32) bool {
    return inRect(x, y, E.dsS16(r), E.dsS16(r + 2), E.dsS16(r + 4), E.dsS16(r + 6));
}

// ---- card screens ----

/// Draws the background of the card screens (the gladiators to choose from).
fn cardScreen() void { // 0xB6AC
    E.gfxTargetBg();
    G.g_color = 1;
    E.gfxFillRect(0, 0, E.SCR_W - 1, E.SCR_H - 1);
    var t: u32 = ARENA_LINES;
    while (t < ARENA_LINES_END) : (t += 4) { // {colour, y}
        G.g_color = E.dsU16(t);
        E.gfxHline(0, E.dsU8(t + 2), E.SCR_W - 1);
    }
    t = ARENA_PROPS;
    while (t < ARENA_PROPS_END) : (t += 6) // {x, y, frame}
        draw(&s_arena, E.dsU8(t), E.dsS16(t - 4), E.dsS16(t - 2));
    E.gfxTargetScreen();
    E.gfxCopyBg(0, 0, E.SCR_W - 1, E.SCR_H - 1);
}

/// Draws a gladiator's card (portrait, name, record, level) in the selection grid.
fn card(slot: i32, g: i32, mine: bool) void { // 0xB71C
    const y = @divTrunc(slot, 3) * 100 + 0x57;
    const x = @rem(slot, 3) * 0x6A + 0x38;
    var name: E.Text(48) = .{};
    _ = name.append(E.dsStr(E.dsU16(GL(g, GL_NAME))));
    if (E.dsU8(GL(g, GL_STYLE)) != STYLE_CAT and E.dsU8(GL(g, GL_NUMBER)) != 1) _ = name.append(E.roman(E.dsU8(GL(g, GL_NUMBER))));
    E.textDrawCentered(name.z(), x, y - 0x50);
    if (E.dsU8(GL(g, GL_WON)) != 0) {
        E.textDrawCentered(text_import.get_fixed_string(sttx.STR_BOUTS_WON), x, y - 0x46);
        E.textDrawCentered(E.roman(E.dsU8(GL(g, GL_WON))), x, y - 0x3C);
    }
    var frame: i32 = E.dsU8(GL(g, GL_KIND));
    var fx: i32 = undefined;
    if (mine) {
        fx = x - 10;
    } else {
        frame += 2;
        fx = x + 10;
        if (E.dsU8(GL(g, GL_STYLE)) == STYLE_CAT) fx += 15;
    }
    draw(&s_show, frame, fx, y);
}

/// Frees the offered gladiators that were not chosen.
fn releaseOffer(list: *const [N_OFFERS]u8) void { // 0xB4D3
    for (list) |g| {
        if (E.dsU8(GL(g, GL_STATUS)) == ST_OFFERED) E.dsW8(GL(g, GL_STATUS), 0);
    }
}

/// Click a card, then choose the training. Returns the gladiator or 0xFF (Esc).
fn pick(list: *[N_OFFERS]u8) i32 { // 0xB50A
    var clicked = false;
    var g: i32 = -1;
    while (g < 0) {
        if (!clicked) {
            if (E.uiGetInput() == .key and E.ui_vars.g_key == E.KEY_ESC) return NO_GLADIATOR;
            clicked = true;
        }
        var mx: i32 = 0;
        var my: i32 = 0;
        E.uiMousePos(&mx, &my);
        var s: i32 = 0;
        while (s < N_OFFERS and g < 0) : (s += 1) {
            const y0 = @divTrunc(s, 3) * 100 + 2;
            const x0 = @rem(s, 3) * 0x6A + 7;
            if (!inRect(mx, my, x0, y0, x0 + 0x5B, y0 + 0x5B)) continue;
            const us: usize = @intCast(s);
            g = list[us];
            E.dsW8(GL(g, GL_STATUS), ST_CHOSEN);
            list[us] = @intCast(FIRST_CAT + E.rng(N_CATS)); // a big cat takes the empty place
        }
        if (g < 0) { // as the original: once clicked, pointing at a card picks it
            _ = E.uiFrame(null);
            if (E.intro_vars.g_quit) return NO_GLADIATOR;
        }
    }
    E.uiWaitRelease();
    const cat = E.dsU8(GL(g, GL_STYLE)) == STYLE_CAT;
    var tail: E.Text(14) = .{};
    _ = tail.append(E.dsStr(E.dsU16(PRICE_TAIL))); // " (20 Talents)"
    const names: u32 = if (cat) CAT_NAMES else LEVEL_NAMES;
    var i: u32 = 0;
    while (i < N_LEVELS) : (i += 1) {
        tail.buf[2] = @intCast('1' + i);
        const buf = E.dsMut(SCRATCH + ITEM_TEXT_SIZE * i)[0..ITEM_TEXT_SIZE];
        _ = E.join(buf, &.{ E.dsStr(E.dsU16(names + 2 * i)), tail.buf[0..tail.len] });
        E.dsW16(TRAIN_ITEMS + ds.MITEM_SIZE * i, @intCast(SCRATCH + ITEM_TEXT_SIZE * i));
    }
    E.menuDraw(M_TRAIN, .panel);
    while (true) {
        const r = E.menuRun(M_TRAIN);
        if (r == E.MENU_CANCEL) return NO_GLADIATOR;
        const cost: u32 = @as(u32, @bitCast(r + 1)) *% TRAIN_COST;
        if (cost <= E.dsU16(ds.TALENTS)) {
            E.dsW8(GL(g, GL_LEVEL), @truncate(@as(u32, @bitCast(r))));
            E.dsW16(ds.TALENTS, @truncate(E.dsU16(ds.TALENTS) - cost));
            return g;
        }
        E.menuHilite(M_TRAIN, r, 0);
        E.messageBox(text_import.get_fixed_string(sttx.STR_YOU_CANNOT_AFFORD_SUCH_A));
    }
}

/// Chooses both gladiators (and pays for training); true when both are chosen.
fn selectPair() bool { // 0xB3BB
    if (E.dsU16(ds.TALENTS) < 2 * TRAIN_COST) {
        E.messageBox(text_import.get_fixed_string(sttx.STR_YOU_CANNOT_AFFORD_TWO_GLADIATORS));
        return false;
    }
    const saved = E.dsU16(ds.TALENTS);
    var list: [N_OFFERS]u8 = undefined;
    cardScreen();
    for (0..N_OFFERS) |s| {
        const first = E.rng(N_GLADIATORS);
        var i = first;
        list[s] = @intCast(i);
        while (true) {
            if (E.dsU8(GL(i, GL_STATUS)) == 0) {
                list[s] = @intCast(i);
                E.dsW8(GL(i, GL_STATUS), ST_OFFERED);
                break;
            }
            i = @rem(i + 1, N_GLADIATORS);
            if (i == first) break; // nobody free
        }
        card(@intCast(s), i, true);
    }
    E.messageBox(text_import.get_fixed_string(sttx.STR_SELECT_A_GLADIATOR_FOR_YOU));
    const me = pick(&list);
    E.dsW8(MY_GLADIATOR, @intCast(me));
    if (me == NO_GLADIATOR) {
        releaseOffer(&list);
        return false;
    }
    cardScreen();
    for (0..N_OFFERS) |s| card(@intCast(s), list[s], false);
    if (E.dsU16(ds.TALENTS) < TRAIN_COST) {
        E.messageBox(text_import.get_fixed_string(sttx.STR_YOU_CANNOT_AFFORD_A_SECOND));
        E.dsW16(ds.TALENTS, saved);
        E.dsW8(GL(me, GL_STATUS), 0);
        releaseOffer(&list);
        return false;
    }
    E.messageBox(text_import.get_fixed_string(sttx.STR_SELECT_A_GLADIATOR_TO_FIGHT));
    const foe = pick(&list);
    E.dsW8(FOE_GLADIATOR, @intCast(foe));
    if (foe == NO_GLADIATOR) {
        E.dsW8(GL(me, GL_STATUS), 0);
        releaseOffer(&list);
        return false;
    }
    releaseOffer(&list);
    return true;
}

// ---- the fight ----

/// Draws the crowd meter (how excited the crowd is).
fn crowdMeter(v: i32) void { // 0xC179
    const w = std.math.clamp(@divTrunc(0x91 * v, 30), 0, 0x91);
    G.g_color = E.COL_WHITE;
    E.gfxFillRect(0x52, 0x0D, w + 0x52, 0x11);
    G.g_color = C.PANEL_COLOR;
    E.gfxFillRect(w + 0x52, 0x0D, 0xDD, 0x11);
}

/// Changes the crowd's excitement (0..CROWD_MAX) and picks its song.
fn crowd(d: i32) void { // 0xBB6B
    s_crowd = std.math.clamp(s_crowd + d, 0, CROWD_MAX);
    crowdMeter(s_crowd);
    if (d > 0) {
        s_down = 0;
        s_up += 1;
        if (s_up <= 3) return;
        s_up = 0;
        s_mood = @min(s_mood + 1, 2);
    } else {
        s_up = 0;
        s_down += 1;
        if (s_down <= 3) return;
        s_down = 0;
        s_mood = @max(s_mood - 1, 0);
    }
    E.musicPlay(E.dsU8(CROWD_SONGS + @as(u32, @intCast(s_mood))));
}

/// Draws a fighter's health bar.
fn healthBar(mine: bool) void { // 0xC28F / 0xC332
    const h: i32 = @max(if (mine) P.health else O.health, 0);
    const w = @divTrunc(h * 128, 50);
    if (!mine) { // opponent: left
        G.g_color = E.COL_PROMPT;
        E.gfxFillRect(0, 0xBC, w, 0xC1);
        G.g_color = HEALTH_COLOR;
        E.gfxFillRect(w, 0xBC, 0x80, 0xC1);
    } else {
        G.g_color = E.COL_PROMPT;
        E.gfxFillRect(E.SCR_W - 1, 0xBC, E.SCR_W - 1 - w, 0xC1);
        G.g_color = HEALTH_COLOR;
        E.gfxFillRect(E.SCR_W - 1 - w, 0xBC, 0xBF, 0xC1);
    }
}

/// Copies the arena floor (arenabtm.cbm) into the offscreen buffer.
fn floorToBg() void {
    @memcpy(G.g_bg[ARENA_Y * E.SCR_W ..][0 .. E.SCR_W * s_btm_h], s_btm[0 .. E.SCR_W * s_btm_h]);
}

/// Draws one fight frame: arena, both fighters, bars.
fn render() void { // 0xC1D4
    E.gfxTargetBg();
    floorToBg();
    if (O.move != O.ground) { // the one lying down at the back
        draw(&s_oset, O.frame(), O.x, O.y);
        draw(&s_pset, P.frame(), P.x, P.y);
    } else {
        draw(&s_pset, P.frame(), P.x, P.y);
        draw(&s_oset, O.frame(), O.x, O.y);
    }
    E.gfxTargetScreen();
    E.gfxCopyBg(0, ARENA_Y, E.SCR_W - 1, 0xB9);
}

/// Sets up both fighters from the gladiator records.
fn fightersInit(me: i32, foe: i32) void { // 0xC2B8
    P.level = E.dsU8(GL(me, GL_LEVEL));
    O.level = E.dsU8(GL(foe, GL_LEVEL));
    P.move = 0;
    O.move = 0;
    const pk: u32 = E.dsU8(GL(me, GL_KIND));
    const ok: u32 = E.dsU8(GL(foe, GL_KIND));
    P.table = E.dsU16(PLAYER_MOVES + 2 * pk);
    O.table = E.dsU16(FOE_MOVES + 2 * ok);
    P.ground = E.dsU8(PLAYER_GROUND + pk);
    O.ground = E.dsU8(FOE_GROUND + ok);
    P.x = 0xC0;
    O.x = 0x7F;
    P.y = 0xAF;
    O.y = 0xAF;
}

/// Resolves an attack: blocked, or a hit that costs the defender health.
fn hit(att: *const Fighter, def: *Fighter) void { // 0xBBF8
    const a = att.flags() & 6;
    if (a == 0) return;
    if (@abs(def.x - att.x) >= 20) return;
    if (((def.flags() & 0x18) >> 2) != a) {
        s_hits += 1;
        def.health = @truncate(@as(i32, def.health) - (@as(i32, att.level) + 1));
    } else s_blocks += 1;
    crowd(1);
    E.timerMark(1);
}

/// The opponent's next move, by distance and fighting style.
fn foeAi(foe: i32) void { // 0xBC7C
    const style = E.dsU8(GL(foe, GL_STYLE));
    if (O.health <= 0) {
        O.move = if (style == STYLE_CAT) 4 else 9;
        return;
    }
    const acc: u8 = E.dsU8(AI_ACC) +% O.level +% E.difficulty(.gladiators) +% 5;
    E.dsW8(AI_ACC, acc);
    if (acc < AI_THRESHOLD) return;
    E.dsW8(AI_ACC, 0);
    const close = O.x + 20 >= P.x;
    const near = O.x + 0x24 >= P.x and !close;
    switch (style) {
        0 => O.move = if (close) (if (E.rng(2) == 0) 4 else 3) else 1,
        1 => {
            if (near) {
                O.move = 1;
            } else if (close) {
                O.move = E.dsU8(CLOSE_MOVES + @as(u32, @intCast(E.rng(10))));
            } else O.move = 2;
        },
        2, 3 => {
            if (close) {
                O.move = E.dsU8(NEAR_MOVES + @as(u32, @intCast(E.rng(10))));
            } else if (near) {
                O.move = 1;
            } else {
                const r = E.rng(4);
                O.move = if (r < 2) 5 else if (r == 3) 7 else 6;
            }
        },
        STYLE_CAT => { // a big cat
            if (O.health > 5) {
                O.move = if (near) 1 else if (close) 3 else 1;
            } else if (O.x < X_MIN) {
                O.move = 3;
            } else O.move = if (close) 3 else 2;
        },
        else => {},
    }
    if (style != STYLE_CAT) {
        if (O.move == 1 and O.x > X_MAX) O.move = 4;
        if (O.move == 2 and O.x < X_MIN) O.move = if (E.rng(2) == 0) 5 else 6;
    } else if ((O.move == 1 and O.x > X_MAX) or (O.move == 2 and O.x < X_MIN)) O.move = 3;
}

/// The player's next move from the held direction keys.
fn playerInput() void { // 0xB932: direction bits DS:0xA2
    if (P.health <= 0) {
        P.move = MV_FALL;
        return;
    }
    switch (E.platDirs()) {
        E.Dirs{ .right = true } => if (P.x < X_MAX) {
            P.move = 2; // right: back off
        },
        E.Dirs{ .left = true } => if (P.x > X_MIN) {
            P.move = 1; // left: advance
        },
        E.Dirs{ .down = true } => P.move = 5,
        E.Dirs{ .down = true, .left = true } => P.move = 4,
        E.Dirs{ .up = true } => if (P.move == MV_STAND) {
            P.move = 7;
            if (E.rng(2) != 0) P.move = 6;
        },
        E.Dirs{ .up = true, .left = true } => P.move = 3,
        else => P.move = 0,
    }
}

/// Waits until 4 ticks have passed since timerMark(0).
fn waitFrame() void {
    while (E.timerElapsed(0) < 4 and !E.intro_vars.g_quit) _ = E.sysFrame();
}

/// Runs the fight until one gladiator falls.
fn fight(foe: i32) void { // 0xB82E
    var pstep: i32 = 6;
    var ostep: i32 = 6;
    var done = false;
    var pmoved = false;
    var omoved = false;
    var pin: i32 = 0;
    var oin: i32 = 0;
    s_down = 0;
    s_up = 0;
    s_hits = 0;
    s_blocks = 0;
    s_mood = 1;
    P.health = 10;
    O.health = 10;
    for (0..P.level) |_| P.health = @truncate(@as(i32, P.health) + E.rng(10));
    for (0..O.level) |_| O.health = @truncate(@as(i32, O.health) + E.rng(10));
    healthBar(true);
    healthBar(false);
    E.timerMark(1);
    s_crowd = @as(i32, O.level) + P.level + 2;
    E.gfxSunkenBox(C.PANEL_COLOR, 0x4F, 0x0A, 0xEA, 0x14);
    crowdMeter(s_crowd);
    while (!done and !E.intro_vars.g_quit) {
        if (P.move == MV_DONE or O.move == MV_DONE) done = true;
        if (pin <= 0) {
            pin = (4 - @as(i32, P.level)) * 4;
            if (P.flags() & 1 != 0) {
                playerInput();
                P.last = P.move;
                pmoved = true;
            }
        }
        pin -= 1;
        pstep -= 1;
        if (oin <= 0) {
            oin = (4 - @as(i32, O.level)) * 2;
            if (O.flags() & 1 != 0) {
                foeAi(foe);
                omoved = true;
            }
        }
        oin -= 1;
        ostep -= 1;
        if (done) break;
        E.timerMark(0);
        var px = P.x;
        var ox = O.x;
        if (pmoved) {
            px += P.dx();
            pmoved = false;
        }
        if (omoved) {
            ox += O.dx();
            omoved = false;
        }
        if (ox < px) { // they cannot pass each other
            P.x = px;
            O.x = ox;
        } else if (E.rng(2) == 0) {
            if (O.x < px) P.x = px;
        } else if (P.x > ox) O.x = ox;
        render();
        if (pstep == 0) {
            hit(&P, &O);
            healthBar(false);
            P.move = P.next();
            pmoved = true;
            pstep = 6;
        }
        if (ostep == 0) {
            hit(&O, &P);
            healthBar(true);
            O.move = O.next();
            omoved = true;
            ostep = 6;
        }
        waitFrame();
        if (E.timerElapsed(1) > T_BORED) { // the crowd gets bored
            crowd(-1);
            E.timerMark(1);
        }
        if ((P.move == MV_DONE or O.move == MV_DONE) and (P.move == MV_STAND or P.move == MV_DONE) and
            (O.move == MV_STAND or O.move == MV_DONE)) done = true;
    }
    E.musicStop();
}

/// A dead gladiator is replaced: same name, new number, record reset.
fn replace(g: i32) void { // 0xC129
    E.dsW8(GL(g, GL_LOST), 0);
    E.dsW8(GL(g, GL_WON), 0);
    E.dsW8(GL(g, GL_NUMBER), E.dsU8(GL(g, GL_NUMBER)) +% 1);
    if (E.dsU8(GL(g, GL_STYLE)) != STYLE_CAT) {
        E.dsW8(GL(g, GL_KIND), @intCast(E.rng(2)));
        E.dsW8(GL(g, GL_STYLE), @intCast(E.rng(4)));
    }
    E.dsW8(GL(g, GL_STATUS), 0);
}

/// Adds one to a gladiator's record field.
fn count(g: i32, f: u32) void {
    E.dsW8(GL(g, f), E.dsU8(GL(g, f)) +% 1);
}

/// The crowd's thumbs: whether the loser lives; updates records, popularity and prestige.
fn verdict(me: i32, foe: i32) void { // 0xBE1A
    var pwin = false;
    var owin = false;
    var kill_me = false;
    var kill_foe = false;
    var bonus = false;
    const good = (@as(i32, O.level) + P.level + 2) * 2 < s_crowd;
    if (P.health > 0) {
        count(me, GL_WON);
        pwin = true;
        if (O.level > P.level) {
            E.prestige(@as(i32, O.level) - P.level);
            bonus = true;
        }
        E.prestige(3);
    } else count(me, GL_LOST);
    if (O.health > 0) {
        count(foe, GL_WON);
        owin = true;
        if (O.level < P.level) {
            E.prestige(@as(i32, P.level) - O.level);
            bonus = true;
        }
        if (E.dsU8(GL(foe, GL_STYLE)) == STYLE_CAT) kill_me = true; // the cat does not spare him
    } else {
        count(foe, GL_LOST);
        if (E.dsU8(GL(foe, GL_STYLE)) == STYLE_CAT) kill_foe = true;
    }
    if (bonus) E.prestige(3);
    if (!pwin and !owin) {
        E.prestige(3);
        kill_me = true;
        kill_foe = true;
    } else if (!kill_foe and !kill_me) {
        var past = false;
        while (!past and !E.intro_vars.g_quit) { // the winner walks over to the loser
            E.timerMark(0);
            if (pwin) {
                O.move = O.ground;
                if (P.flags() & 1 != 0) P.move = MV_ADVANCE;
                P.x += P.dx();
            } else {
                P.move = P.ground;
                if (O.flags() & 1 != 0) O.move = MV_ADVANCE;
                O.x += O.dx();
            }
            render();
            waitFrame();
            if (O.x > P.x) past = true;
            P.move = P.next();
            O.move = O.next();
        }
        draw(&s_arena, 3, 0x4F, 0x14); // the thumbs (0xC2B4 + 3 * 14)
        crowdMeter(s_crowd);
        E.messageBox(text_import.get_fixed_string(sttx.STR_THUMBS_UP_OR_DOWN));
        var up = false;
        var down = false;
        while (!up and !down and !E.intro_vars.g_quit) {
            var b: i32 = 0;
            var mx: i32 = 0;
            var my: i32 = 0;
            _ = E.uiFrame(&b);
            E.uiMousePos(&mx, &my);
            if (b & 1 != 0) {
                if (inDsRect(mx, my, THUMB_UP_RECT)) up = true;
                if (inDsRect(mx, my, THUMB_DOWN_RECT)) down = true;
            }
            const d = E.platDirs();
            if (d == E.Dirs{ .up = true }) {
                up = true;
            } else if (d == E.Dirs{ .down = true }) down = true;
        }
        E.uiWaitRelease();
        var pleased: bool = undefined;
        if (down) {
            if (pwin) {
                kill_foe = true;
                P.move = 8;
                O.move = O.ground;
            } else if (owin) {
                kill_me = true;
                O.move = 8;
                P.move = P.ground;
            }
            render();
            pleased = !good; // a dull show wants blood
        } else pleased = good; // a good one, mercy
        crowd(if (pleased) 5 else -5);
        E.prestige(if (pleased) 5 else -5);
    }
    if (kill_foe) replace(foe);
    if (kill_me) replace(me);
}

// ---- entry ----

/// Frees the gladiator show's sprites.
fn freeAll() void {
    E.spritesFree(&s_show);
    E.spritesFree(&s_arena);
    E.spritesFree(&s_pset);
    E.spritesFree(&s_oset);
}

var s_tmp: [E.SCR_W * E.SCR_H]u8 = @splat(0);

/// The gladiator show in Rome (overlay 3): choose, train, fight, verdict.
pub fn gladiatorShow() void { // ovl3 0xB110
    var a: E.Archive = undefined;
    var pic: E.PicFile = undefined;
    s_show = .{};
    s_arena = .{};
    s_pset = .{};
    s_oset = .{};
    if (!E.arcOpen(&a, "MGLAD")) return E.messageBox(text_import.get_fixed_string(sttx.STR_CANT_LOAD_GLADIATOR_GRAPHICS));
    s_btm_h = 0;
    if (E.picLoad(&pic, &a, "arenabtm.cbm")) { // background slot 4, root 0x13A6
        E.gfxExpandPic(&pic.pic, &s_tmp);
        s_btm_h = @min(pic.pic.h, E.SCR_H - ARENA_Y);
        @memcpy(s_btm[0 .. E.SCR_W * s_btm_h], s_tmp[0 .. E.SCR_W * s_btm_h]);
        E.picFree(&pic);
    }
    if (E.picLoad(&pic, &a, text_import.get_fixed_string(sttx.STR_COLOSEUM_CBM))) { // coloseum.cbm
        E.gfxTargetBg();
        G.g_color = E.COL_BLACK;
        E.gfxFillRect(0, 0, E.SCR_W - 1, E.SCR_H - 1);
        E.gfxDrawPic(&pic.pic, 0, 0);
        E.gfxTargetScreen();
        E.picFree(&pic);
        E.gfxCopyBg(0, 0, E.SCR_W - 1, E.SCR_H - 1);
    }
    if (s_btm_h == 0 or !E.spritesLoad(&s_show, &a, text_import.get_fixed_string(sttx.STR_SHOW)) or
        !E.spritesLoad(&s_arena, &a, text_import.get_fixed_string(sttx.STR_ARENA)))
    {
        freeAll();
        E.arcClose(&a);
        return E.messageBox(text_import.get_fixed_string(sttx.STR_CANT_LOAD_GLADIATOR_GRAPHICS));
    }
    G.g_text_color = E.COL_WHITE;
    E.musicPlay(SONG_FANFARE);
    E.timerMark(0);
    while (E.timerElapsed(0) < T_FANFARE and !E.intro_vars.g_quit) { // fanfare, a key or click skips
        var mx: i32 = 0;
        var my: i32 = 0;
        const k = E.sysFrame();
        if (k > 0 or E.platMouse(&mx, &my) != 0) break;
    }
    E.musicPlay(SONG_SELECT);
    if (!selectPair()) {
        freeAll();
        E.arcClose(&a);
        E.musicStop();
        return;
    }
    const me: i32 = E.dsU8(MY_GLADIATOR);
    const foe: i32 = E.dsU8(FOE_GLADIATOR);
    E.musicPlay(SONG_FIGHT);
    cardScreen();
    E.textDrawCentered(text_import.get_fixed_string(sttx.STR_VERSUS), E.SCR_W / 2, 0x7D);
    card(5, me, true);
    card(3, foe, false);
    E.spritesFree(&s_show);
    const p_ok = E.spritesLoad(&s_pset, &a, E.dsStr(E.dsU16(PLAYER_SETS + 2 * @as(u32, E.dsU8(GL(me, GL_KIND)))))); // rman/rwimp
    const o_ok = E.spritesLoad(&s_oset, &a, E.dsStr(E.dsU16(FOE_SETS + 2 * @as(u32, E.dsU8(GL(foe, GL_KIND)))))); // lman/lwimp/lcatN
    E.arcClose(&a);
    E.musicPlay(SONG_FANFARE);
    E.messageBox(text_import.get_fixed_string(sttx.STR_BLANK_BEFORE_FIGHT));
    if (p_ok and o_ok) {
        E.gfxTargetBg();
        G.g_color = E.COL_BLACK;
        E.gfxFillRect(0, 0, E.SCR_W - 1, E.SCR_H - 1);
        draw(&s_arena, 0, 0, 0);
        floorToBg();
        E.gfxTargetScreen();
        E.gfxCopyBg(0, 0, E.SCR_W - 1, E.SCR_H - 1);
        fightersInit(me, foe);
        render();
        E.musicPlay(SONG_FIGHT);
        E.dsW16(ds.GAMES_HELD, E.dsU16(ds.GAMES_HELD) +% 1); // games held
        if (@as(i8, @bitCast(E.dsU8(ds.GAMES_CHANCE_ROME))) > C.GAMES_CHANCE_MIN) E.dsW8(ds.GAMES_CHANCE_ROME, C.GAMES_CHANCE_MIN);
        E.dsW16(ds.GAMES_WANTED_ROME, 0); // Rome's demand is met
        fight(foe);
        E.gfxTargetScreen();
        E.dsW16(ds.LAST_SHOW_TURN, E.dsU16(ds.TURNS));
        verdict(me, foe);
        E.gfxTargetScreen();
    }
    E.musicStop();
    E.messageBox(text_import.get_fixed_string(sttx.STR_BLANK_AFTER_FIGHT));
    E.dsW8(GL(me, GL_STATUS), 0);
    E.dsW8(GL(foe, GL_STATUS), 0);
    freeAll();
}
