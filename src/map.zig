//! Strategic map screen: port of root 0x496A (draw) and the input part of the main loop root
//! 0x079E. Game state is read from DGROUP at the original addresses.

const std = @import("std");
const E = @import("engine.zig");
const ds = @import("ds.zig");
const game = &@import("globals.zig").globals.game;
const C = @import("constants.zig");
const text_import = @import("text.zig");
const data_import = @import("data.zig");
const sttx = @import("translations/static.zig");
const G = E.gfx_vars;

const YEAR_ZERO = 0x113; // 275: the year shown is 275 - TURNS BC, then AD
const REGION_ROWS = 0x3A96; // 200 row pointers to RLE (id, run) pairs, root 0x6C8B
const REGION_JOKE = 0xFE; // region id that shows the joke at GAUL_JOKE
const GAUL_JOKE = 0x57BC; // u16 pointer to the "Gaul was divided..." text
const SEEDS = 0x3C52; // 27 flood-fill seeds on the province outlines
const RECT_END = 0x3C42; // "End Turn" button {x0,y0,x1,y1}
const RECT_YEAR = 0x3C4A; // year box
const MOUSE_MAX_X = 311; // the pointer stays inside the map
const MOUSE_MAX_Y = 185;

// `init` sprite set frames -> globals (table DS:0x6350)
const SPR_LEGION = 2;
const SPR_LEGION_SEA = 4;
const SPR_ENEMY = 5;
const SPR_FLEET = 6;
const SPR_ENEMY_FLEET = 8;

var s_mapbg: [E.SCR_W * E.SCR_H]u8 = @splat(0);
var s_loaded = false;

/// Loads the map picture (archive MMAP); false if it is missing.
fn loadAssets() bool {
    var a: E.Archive = undefined;
    if (!E.arcOpen(&a, "MMAP")) return false; // archive #5
    defer E.arcClose(&a);
    var map: E.PicFile = undefined;
    if (!E.picLoad(&map, &a, "map.cbm")) return false; // background slot 0, root 0x13A6
    E.gfxExpandPic(&map.pic, &s_mapbg);
    E.picFree(&map);
    return true;
}

/// Draws a sprite of the `init` set at a location's map coordinates (LOC_XY).
fn drawAtLocation(frame: i32, loc: i32) void {
    E.gfxDrawPic(E.uiSprite(frame), C.LOCATION_XY[@intCast(loc)].x, C.LOCATION_XY[@intCast(loc)].y);
}

/// Draws the year box: "275 BC" counting down, then AD.
fn drawYear() void { // root 0x4A44
    const y = YEAR_ZERO - @as(i32, game.turns);
    var buf: E.Text(24) = .{};
    _ = buf.d(@abs(y)).append(if (y > 0) " BC" else " AD");
    const x0 = E.dsS16(RECT_YEAR);
    const y0 = E.dsS16(RECT_YEAR + 2);
    const x1 = E.dsS16(RECT_YEAR + 4);
    const y1 = E.dsS16(RECT_YEAR + 6);
    E.gfxBevelBox(C.PANEL_COLOR, x0, y0, x1, y1);
    G.g_text_color = E.COL_WHITE;
    E.textDrawCentered(buf.z(), @divTrunc(@as(i32, x0) + x1, 2), @as(i32, y0) + 4);
}

/// Draws the "End Turn" button.
fn drawEndTurn() void { // root 0x4AC6
    const x0: i32 = E.dsS16(RECT_END);
    const y0: i32 = E.dsS16(RECT_END + 2);
    E.gfxBevelBox(C.PANEL_COLOR, x0, y0, E.dsS16(RECT_END + 4), E.dsS16(RECT_END + 6));
    G.g_text_color = E.COL_WHITE;
    E.textDraw(text_import.get_fixed_string(.end_turn), x0 + 5, y0 + 4);
}

/// Draws the Roman and enemy fleets on their seas.
fn drawFleets() void { // root 0x2AF6
    var i: i32 = 0;
    while (i < C.N_FLEETS) : (i += 1) {
        const fleet = data_import.get_fleet(i);
        if (fleet.get_status() == .none) continue;
        drawAtLocation(if (i < C.N_ROMAN_FLEETS) SPR_FLEET else SPR_ENEMY_FLEET, fleet.sea);
    }
}

/// Draws the legions on the map (at sea: the legion-on-ship sprite).
fn drawLegions() void { // root 0x4238
    var i: i32 = 0;
    while (i < C.N_LEGIONS) : (i += 1) {
        const legion = data_import.get_legion(i);
        if (legion.get_type() == .none) continue;
        const loc: i32 = legion.location;
        drawAtLocation(if (loc < C.FIRST_SEA) SPR_LEGION else SPR_LEGION_SEA, loc);
    }
}

/// Draws the active enemy armies (on land or at sea).
fn drawEnemies() void { // root 0x53E1
    var i: i32 = 0;
    while (i < C.N_LAND_ENEMIES) : (i += 1) {
        const enemy = data_import.get_enemy(i);
        if (enemy.active == 0) continue;
        const loc: i32 = enemy.location;
        drawAtLocation(if (loc < C.FIRST_SEA) SPR_ENEMY else SPR_ENEMY_FLEET, loc);
    }
}

/// Redraws the whole map screen: map, Roman provinces in blue, year, buttons and units.
pub fn mapDraw() void { // root 0x496A
    if (!s_loaded) s_loaded = loadAssets();
    E.gfxTargetBg(); // 0x6808
    G.g_bg = s_mapbg;
    var i: u32 = 0;
    while (i < C.N_PROVINCES) : (i += 1) {
        if (data_import.get_province(@intCast(i)).get_province_status() != .free)
            E.gfxFloodFill(E.dsS16(SEEDS + 4 * i), E.dsS16(SEEDS + 4 * i + 2), E.COL_ROMAN);
    }
    drawYear();
    drawEndTurn();
    drawFleets();
    drawLegions();
    drawEnemies();
    E.gfxTargetScreen(); // 0x6833
    E.gfxCopyBg(0, 0, E.SCR_W - 1, E.SCR_H - 1);
    E.musicPlay(1); // cn2
}

/// Redraws the map (the original also centres the mouse on province p).
pub fn mapDrawAt(p: i32) void { // 0x496A(p)
    _ = p;
    mapDraw();
}

// ---- province under the mouse (root 0x6C8B): RLE rows, DS:0x3A96 = 200 row pointers ----

/// The province or sea under (x, y) from the map's region table (NONE outside).
pub fn provinceAt(x: i32, y: i32) i32 {
    if (y < 0 or y >= E.SCR_H) return C.NONE;
    const row: u32 = E.dsU16(REGION_ROWS + 2 * @as(u32, @intCast(y)));
    var i: u32 = 0;
    var pos: i32 = 0;
    var id: i32 = C.NONE;
    while (pos < E.SCR_W - 1) {
        id = E.dsU8(row + i);
        pos += E.dsU8(row + i + 1);
        i += 2;
        if (x < pos) break;
    }
    if (id == REGION_JOKE) {
        E.messageBox(E.dsStr(E.dsU16(GAUL_JOKE)));
        id = C.NONE;
    }
    return id;
}

/// True if (x, y) lies inside the rectangle stored at DS address r.
fn inRect(r: u32, x: i32, y: i32) bool {
    return x >= E.dsS16(r) and x <= E.dsS16(r + 4) and y >= E.dsS16(r + 2) and y <= E.dsS16(r + 6);
}

/// A left or right click on the map at (mx, my): a province or sea screen, or a move.
fn click(in: E.Input, mx: i32, my: i32) void {
    const p = provinceAt(mx, my);
    if (p < C.FIRST_SEA) {
        if (data_import.get_province(p).get_province_status() != .free) {
            E.dsW8(ds.CUR_PROVINCE, @intCast(p));
            if (in == .left) {
                E.musicStop();
                E.provinceScreen(p);
            } else E.legionSelectMove(p); // right button: move a legion
        } else E.foreignProvince(p); // 0x722F
    } else if (p != C.NONE) { // a sea (0x0892)
        var f: i32 = C.NONE;
        var i: i32 = 0;
        while (i < C.N_FLEETS) : (i += 1) {
            const fleet = data_import.get_fleet(i);
            if (fleet.sea == p and fleet.get_status() != .none) f = i;
        }
        if (f != C.NONE and in == .right) {
            E.legionSelectMove(p); // legions on board
        } else if (f < C.N_ROMAN_FLEETS and in == .left) {
            E.fleetSelectMove(p); // 0x2C6D, 0x2F58, 0x2B3E
        } else E.foreignProvince(p);
    }
}

/// Main loop, root 0x07EF..0x09AB (map part).
pub fn mapRun() i32 {
    E.uiMouseRange(MOUSE_MAX_X, MOUSE_MAX_Y); // set by 0x496A
    mapDraw();
    while (!E.intro_vars.g_quit) {
        const in = E.uiGetInput();
        var mx: i32 = 0;
        var my: i32 = 0;
        var redraw = false;
        E.uiMousePos(&mx, &my);
        var key: i32 = if (in != .key) 0 else std.ascii.toUpper(@intCast(E.ui_vars.g_key));
        if (in != .key) {
            E.uiWaitRelease();
            if (inRect(RECT_END, mx, my)) {
                key = 'E';
            } else if (inRect(RECT_YEAR, mx, my)) {
                key = E.KEY_ESC;
            } else click(in, mx, my);
        }
        switch (key) {
            E.KEY_ESC => { // 0x0828: options menu
                E.musicStop();
                if (E.optionsMenu()) return 0;
                redraw = true;
            },
            'Q' => if (E.yesNo(text_import.get_fixed_string(.really_quit_2))) return 0,
            'M' => redraw = true,
            'E' => E.endTurn(), // 0x09BA
            'P' => E.provinceList(), // 0x69F0
            'F' => E.fleetListAll(), // 0x2FD4
            'L' => E.legionListAll(), // 0x427E
            else => {},
        }
        if (redraw) mapDraw();
        if (E.gameOverCheck()) break;
        E.uiWaitRelease(); // 0x0994
    }
    E.musicStop();
    return 0;
}
