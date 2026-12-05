//! Fleets: Build Fleet (root 0x2456) with the ship screen (0x2A30) and the buy box (0x26CE),
//! selecting (0x2C6D) and moving (0x2B3E) a fleet from the map, the fleet lists (0x2DB0,
//! 0x2FD4).
//! Fleet record (12 bytes at DS:0x110E; 0-2 Roman, 3-5 enemy): +0/+2/+4 triremes,
//! quinqueremes, galleons; +6 location (a sea, 27-36); +7 home province; +8 status (0 ready,
//! 1 moved, 2 forming, 0xFF none); +9 legion on board; +0x0A men per ship.

const std = @import("std");
const E = @import("engine.zig");
const ds = @import("ds.zig");
const text_import = @import("text.zig");
const data_import = @import("data.zig");
const sttx = @import("translations/static.zig");
const G = E.gfx_vars;

const M_SHIPS = 0x11DC; // "What type of ships?"
const M_BUY = 0x11CA; // OK / Cancel (+ the two arrows as items 2, 3)
const M_SELECT = 0x1B7E;
const SPR_TARGET = 7; // `init` frame 7 (DS:0xC0F2): where a fleet can sail
const SPR_SHIPS = 9; // `init` frames 9-11: trireme, quinquereme, galleon
const SPR_UP = 12; // frames 12, 13: the + / - arrows of the buy box
const SPR_DOWN = 13;
/// The items of M_BUY; the arrows are items too.
const BuyItem = enum(u8) { ok, cancel, more, less, esc = E.MENU_CANCEL, _ };
const BUY_DRAWN = 2; // items drawn as text
const BUY_ITEMS = 4;
const BUY_X0 = 0x54; // the buy box
const BUY_Y0 = 0x4B;
const BUY_X1 = 0xEA;
const BUY_Y1 = 0x83;
const BUY_TEXT_Y = 0x55;
const MONEY_X = 0xC2; // "Available talents:" value
const MONEY_Y = 0x74;
const MAX_SHIPS = 999;
const REPEAT_TICKS = 10; // the arrows repeat while held
const BUY_TIMER = 2;
const SHIPS_DONE = 3; // M_SHIPS: Continue
const SHIP_TEXT_SIZE = 12; // room for "N ships" after the ship type in M_SHIPS items
// list columns (root 0x2E94)
const COLUMN_NAME = 0x19;
const COLUMN_TRI = 0x68; // right-aligned ship counts
const COLUMN_QUIN = 0xA2;
const COLUMN_GAL = 0xD8;
const COLUMN_LEGION = 0x100; // centred
const COLUMN_STATUS = 0x127; // centred
const HEADER_X = 0x50;
const MAX_SHOWN = 3; // fleets shown in a sea's list

var s_local: [ds.N_ROMAN_FLEETS]u8 = @splat(0); // DS:0xA69E
var s_total: i32 = 0; // DS:0xA6A1
var s_ready: i32 = 0; // DS:0xA69C
var s_bought: [ds.N_SHIP_TYPES]u16 = @splat(0); // DS:0x12D4

/// Name of fleet f.
fn fleetName(f: i32) []const u8 {
    return E.dsStr(E.dsU16(ds.FLEET_NAMES + 2 * @as(u32, @intCast(f))));
}
/// Draws a number right-aligned at x.
fn numRight(v: u32, x: i32, y: i32) void {
    var b: E.Text(12) = .{};
    const s = b.d(v).z();
    E.textDraw(s, x - E.textWidth(s), y);
}
/// Draws a number starting at x.
fn numLeft(v: u32, x: i32, y: i32) void { // 0x8ACA
    var b: E.Text(12) = .{};
    E.textDraw(b.d(v).z(), x, y);
}
/// The port of a province: its first neighbour if that is a sea, else NONE.
fn seaOf(p: i32) i32 { // root 0x2A05
    const n: i32 = data_import.get_neighbours(p)[0];
    return if (n >= ds.FIRST_SEA and n != ds.NONE) n else ds.NONE;
}


/// DGROUP address of field `off` of ship type t.
fn shipType(t: i32, off: u32) u32 {
    return ds.SHIP_TYPES + off + ds.SHIP_TYPE_SIZE * @as(u32, @intCast(t));
}

// ---- buying ships ----

/// The ship screen of Build Fleet: the three ship types with their counts.
fn shipScreen(f: i32) void { // root 0x2A30
    E.uiWaitRelease();
    var t: i32 = 0;
    const fleet = data_import.get_fleet(f);
    while (t < ds.N_SHIP_TYPES) : (t += 1) { // "Triremes:\n 12 ships"
        const item = E.dsU16(M_SHIPS + ds.MENU_ITEMS) + ds.MITEM_SIZE * @as(u32, @intCast(t)) + ds.MITEM_TEXT;
        const s = E.dsMut(E.dsU16(item));
        const len = E.dsStr(E.dsU16(item)).len;
        const sp = std.mem.indexOfScalar(u8, s[0..len], ' ') orelse continue;
        var b: E.Text(SHIP_TEXT_SIZE) = .{};
        _ = b.d(fleet.get_ship_number(@intCast(t))).append(text_import.get_fixed_string(sttx.STR_SHIPS_SUFFIX));
        _ = b.z();
        @memcpy(s[sp + 1 ..][0 .. b.len + 1], b.buf[0 .. b.len + 1]);
    }
    E.menuDraw(M_SHIPS, .panel);
    E.gfxDrawPic(E.uiSprite(SPR_SHIPS), 0x5A, 0x60);
    E.gfxDrawPic(E.uiSprite(SPR_SHIPS + 1), 0x52, 0x79);
    E.gfxDrawPic(E.uiSprite(SPR_SHIPS + 2), 0x41, 0x96);
    G.g_text_color = E.COL_BLACK;
    E.textDrawCentered(fleetName(f), 0x6D, 0xB7);
}

/// Draws the buy box for one ship type: count, cost, available talents and the +/- arrows.
fn buyBox(t: i32) void { // root 0x2850
    E.dsW8(M_BUY + ds.MENU_COUNT, BUY_DRAWN); // draw OK / Cancel only
    E.menuDraw(M_BUY, .bevel);
    E.dsW8(M_BUY + ds.MENU_COUNT, BUY_ITEMS); // ... but the arrows are items too
    E.gfxDrawPic(E.uiSprite(SPR_UP), 0x5A, 0x51);
    E.gfxDrawPic(E.uiSprite(SPR_DOWN), 0x5A, 0x5B);
    G.g_text_color = E.COL_BLACK;
    E.textDraw(E.dsStr(shipType(t, 0)), 0x7C, BUY_TEXT_Y);
    E.textDraw(text_import.get_fixed_string(sttx.STR_COST), 0xBE, BUY_TEXT_Y);
    numLeft(E.dsU8(shipType(t, ds.SHIP_COST_OFF)), 0xD6, BUY_TEXT_Y);
    E.textDraw(text_import.get_fixed_string(sttx.STR_AVAILABLE_TALENTS), 0x72, MONEY_Y);
}

var s_released = true; // DS:0x12D2

/// Reads the buy box: OK, Cancel, or the arrows (repeating while the button is held).
fn buyInput(m: u32) BuyItem { // root 0x28FE
    while (true) {
        var b: i32 = 0;
        const k = E.uiFrame(&b);
        if (E.intro_vars.g_quit) return .esc;
        if (b == 0) s_released = true;
        if (!s_released and E.timerElapsed(BUY_TIMER) < REPEAT_TICKS) continue;
        var mx: i32 = 0;
        var my: i32 = 0;
        E.uiMousePos(&mx, &my);
        var r: i32 = undefined;
        if (b != 0) {
            s_released = false;
            r = E.menuHit(m, mx, my);
        } else if (k > 0) {
            r = E.menuHotkey(m, k);
        } else continue;
        E.timerMark(BUY_TIMER);
        if (r != E.MENU_NONE) return @enumFromInt(r);
    }
}

/// Lets the player buy ships of type t for fleet f (never below the count it started with).
fn buyShips(f: i32, t: i32, start: u32) void { // root 0x26CE
    const ti: usize = @intCast(t);
    E.gfxSaveRect(BUY_X0, BUY_Y0, BUY_X1, BUY_Y1);
    buyBox(t);
    const cost: u32 = E.dsU8(shipType(t, ds.SHIP_COST_OFF));
    var fleet = data_import.get_fleet(f);
    var cnt: u32 = fleet.get_ship_number(@intCast(t));
    var money: u32 = E.dsU16(ds.TALENTS);
    var d: i32 = 0;
    var done = false;
    while (!done) {
        G.g_color = E.COL_WHITE;
        E.gfxFillRect(0x65, 0x54, 0x77, 0x5F);
        G.g_text_color = E.COL_BLACK;
        numRight(s_bought[ti] +% @as(u16, @truncate(@as(u32, @bitCast(d)))), 0x77, BUY_TEXT_Y);
        G.g_color = ds.PANEL_COLOR;
        E.gfxFillRect(MONEY_X, MONEY_Y, 0xE5, 0x7E);
        numLeft(money, MONEY_X, MONEY_Y);
        const du: u16 = @truncate(@as(u32, @bitCast(d)));
        switch (buyInput(M_BUY)) {
            .ok => {
                s_bought[ti] +%= du;
                fleet.set_ship_number(@intCast(t), fleet.get_ship_number(@intCast(t)) +% du);
                data_import.write_fleet(f, fleet);
                E.dsW16(ds.TALENTS, @truncate(money));
                done = true;
            },
            .more => if (cnt < MAX_SHIPS and cost <= money) {
                cnt += 1;
                d += 1;
                money -= cost;
            },
            .less => if (cnt > start) { // not below what the fleet had
                cnt -= 1;
                d -= 1;
                money += cost;
            },
            .cancel, .esc => done = true,
            _ => {},
        }
    }
    E.gfxCopyBg(BUY_X0, BUY_Y0, BUY_X1, BUY_Y1);
    E.provinceInfoRefresh(E.dsU8(ds.CUR_PROVINCE)); // 0x44E3 talents
    shipScreen(f);
}

/// Build Fleet in province p: finds or makes a Roman fleet in its port and opens the ship
/// screen.
pub fn buildFleet(p: i32) void { // root 0x2456
    E.uiWaitRelease();
    var count: i32 = 0;
    var here: i32 = ds.NONE;
    const sea = seaOf(p);
    const port: u8 = data_import.get_neighbours(p)[0];
    var f: i32 = 0;
    while (f < ds.N_ROMAN_FLEETS) : (f += 1) {
        if (data_import.get_fleet(f).exists()) count += 1;
    }
    var slot: i32 = 0;
    while (slot < ds.N_ROMAN_FLEETS) : (slot += 1) { // a fleet already in our sea gets the ships
        const slot_fleet = data_import.get_fleet(slot);
        if (port == slot_fleet.sea and slot_fleet.exists()) {
            here = slot;
            break;
        }
    }
    if (here == ds.NONE) {
        slot = 0;
        while (slot < ds.N_ROMAN_FLEETS and data_import.get_fleet(slot).exists()) slot += 1;
    }
    var enemy = false;
    f = ds.FIRST_ENEMY_FLEET;
    while (f < ds.N_FLEETS) : (f += 1) {
        const fleet = data_import.get_fleet(f);
        if (port == fleet.sea and fleet.exists()) enemy = true;
    }
    const allowed: i32 = E.dsU8(ds.FLEET_LIMIT + @as(u32, E.dsU8(ds.RANK)));
    if (sea == ds.NONE) return E.messageBox(text_import.get_fixed_string(sttx.STR_THERE_IS_NO_OCEAN_HERE));
    if (allowed == 0) return E.messageBox(text_import.get_fixed_string(sttx.STR_NO_FLEETS_AT_RANK)); // no fleets at this rank
    if (enemy) return E.messageBox(text_import.get_fixed_string(sttx.STR_THE_ENEMY_FLEET_PREVENTS_ANY)); // enemy fleet blocks the port
    if (count == ds.N_ROMAN_FLEETS and here == ds.NONE) return E.messageBox(text_import.get_fixed_string(sttx.STR_ALL_FLEETS_HAVE_BEEN_BUILT));
    if (allowed <= count and here == ds.NONE) return E.messageBox(text_import.get_fixed_string(sttx.STR_NO_MORE_FLEETS_AT_RANK));
    shipScreen(slot);
    var slot_fleet = data_import.get_fleet(slot);
    const old = slot_fleet.get_number_of_ships();
    var was: [ds.N_SHIP_TYPES]u32 = undefined;
    for (0..ds.N_SHIP_TYPES) |t| {
        was[t] = data_import.get_fleet(slot).get_ship_number(@intCast(t));
        s_bought[t] = 0;
    }
    while (true) {
        const r = E.menuRun(M_SHIPS);
        E.menuDim(M_SHIPS);
        if (r == E.MENU_CANCEL or r == SHIPS_DONE or E.intro_vars.g_quit) break;
        if (r < ds.N_SHIP_TYPES) buyShips(slot, r, was[@intCast(r)]);
        E.menuHilite(M_SHIPS, r, 0);
        E.menuActivate(M_SHIPS);
    }
    slot_fleet = data_import.get_fleet(slot);
    const total = slot_fleet.get_number_of_ships();
    if (here == ds.NONE) {
        if (total != 0) { // a new fleet is launched
            slot_fleet.set_status(.forming);
            slot_fleet.remove_legion();
            slot_fleet.home = @intCast(p);
            slot_fleet.sea = @intCast(sea);
            data_import.write_fleet(slot, slot_fleet);
        }
    } else if (old < total) {
        slot_fleet.set_status(.forming);  // forming again
        data_import.write_fleet(slot, slot_fleet);
    }
}

// ---- fleet lists ----

/// Collects the Roman fleets in a sea into s_local; counts all fleets and the ready local ones.
fn localFleets(sea: i32) i32 { // root 0x2D5E
    var n: usize = 0;
    s_total = 0;
    s_ready = 0;
    var f: i32 = 0;
    while (f < ds.N_ROMAN_FLEETS) : (f += 1) {
        const fleet = data_import.get_fleet(f);
        if (!fleet.exists()) continue;
        s_total += 1;
        if (fleet.sea != sea) continue;
        s_local[n] = @intCast(f);
        n += 1;
        if (fleet.get_status() == .ready) s_ready += 1;
    }
    return @intCast(n);
}

/// Draws one fleet row: name, ship counts, legion on board, status.
fn fleetRow(f: i32, y: i32) void { // root 0x2E94
    G.g_text_color = E.COL_BLACK;
    E.textDraw(fleetName(f), COLUMN_NAME, y);
    const fleet = data_import.get_fleet(f);
    numRight(fleet.triremes, COLUMN_TRI, y);
    numRight(fleet.quinqueremes, COLUMN_QUIN, y);
    numRight(fleet.galleons, COLUMN_GAL, y);
    const i = fleet.legion;
    E.textDrawCentered(if (!fleet.has_legion()) text_import.get_fixed_string(sttx.STR_NONE) else E.roman(data_import.get_legion(i).number), COLUMN_LEGION, y);
    E.textDrawCentered(E.dsStr(E.dsU16(ds.UNIT_STATUS_NAMES + 2 * @as(u32, @intFromEnum(fleet.get_status())))), COLUMN_STATUS, y);
}

/// Shows the list of Roman fleets in a sea at the top of the map.
fn localList(sea: i32, title: u32) void { // root 0x2DB0
    var n = localFleets(sea);
    if (n == 0) return;
    if (!E.listShown()) {
        const lh: i32 = @as(i32, E.dsU8(ds.FONT_HEIGHT)) + 2;
        var y: i32 = if (title != 0) lh + 5 else 5;
        n = @min(n, MAX_SHOWN);
        E.dsW8(M_SELECT + ds.MENU_COUNT, @intCast(n));
        const y1 = (n + 1) * lh + y + 7;
        E.dsW16(M_SELECT + ds.MENU_Y1, @intCast(y1));
        E.gfxSaveRect(E.LIST_BAR_X0, 0, E.LIST_BAR_X1, y1);
        E.menuDraw(M_SELECT, .bevel);
        G.g_text_color = E.COL_BLACK;
        E.textDraw(text_import.get_fixed_string(sttx.STR_TRIREMES_QUINQUEREMES), HEADER_X, y);
        for (0..@intCast(n)) |k| {
            y += lh;
            fleetRow(s_local[k], y);
        }
    }
    G.g_text_color = E.COL_WHITE;
    if (title != 0) E.textDrawCentered(E.dsStr(title), E.SCR_W / 2, E.LIST_TEXT_Y);
    E.listOpened(E.dsS16(M_SELECT + ds.MENU_Y1));
}

/// Picks one Roman fleet in a sea (directly if there is one); NONE if none can act.
fn selectFleet(sea: i32) i32 { // root 0x2C6D
    const UNDECIDED = 3;
    var n = localFleets(sea);
    var r: i32 = UNDECIDED;
    if (n == 0) return ds.NONE;
    n = @min(n, MAX_SHOWN);
    E.dsW8(M_SELECT + ds.MENU_COUNT, @intCast(n));
    if (n > 1 or data_import.get_fleet(s_local[0]).get_status() != .ready)
        localList(sea, if (s_ready != 0) sttx.STR_SELECT_FLEET else 0);
    if (n > 1 and s_ready != 0) {
        E.menuActivate(M_SELECT);
        while (r == UNDECIDED and !E.intro_vars.g_quit) {
            const k = E.menuRun(M_SELECT);
            if (k == E.MENU_CANCEL) {
                r = ds.NONE;
            } else if (data_import.get_fleet(s_local[@intCast(k)]).get_status() == .ready) {
                r = s_local[@intCast(k)];
            } else E.messageBox(text_import.get_fixed_string(sttx.STR_FLEET_HAS_ALREADY_ACTED_THIS)); // already acted
        }
        E.menuDim(M_SELECT);
    } else {
        r = s_local[0];
        if (data_import.get_fleet(r).get_status() != .ready) {
            E.messageBox(E.dsStr(if (n > 1) sttx.STR_ALL_FLEETS_HERE_HAVE_ACTED else sttx.STR_FLEET_HAS_ALREADY_ACTED_THIS));
            r = ds.NONE;
        }
    }
    return if (E.intro_vars.g_quit) ds.NONE else r;
}

/// Shows a single fleet's row as a bar at the top of the map.
fn fleetBar(f: i32) void { // root 0x2F58
    const y1 = (@as(i32, E.dsU8(ds.FONT_HEIGHT)) + 6) * 2 + E.dsU8(ds.FONT_LEADING);
    E.gfxSaveRect(E.LIST_BAR_X0, 0, E.LIST_BAR_X1, y1);
    E.gfxBevelBox(ds.PANEL_COLOR, E.LIST_BAR_X0, 0, E.LIST_BAR_X1, y1);
    G.g_text_color = E.COL_BLACK;
    E.textDraw(text_import.get_fixed_string(sttx.STR_TRIREMES_QUINQUEREMES), HEADER_X, E.LIST_TEXT_Y);
    fleetRow(f, @as(i32, E.dsU8(ds.FONT_HEIGHT)) + E.dsU8(ds.FONT_LEADING) + 5);
}

/// The complete fleet list (map key F).
pub fn fleetListAll() void { // root 0x2FD4
    _ = localFleets(E.dsU8(ds.CUR_PROVINCE));
    if (s_total == 0) return;
    const h: i32 = E.dsU8(ds.FONT_HEIGHT);
    const lead: i32 = E.dsU8(ds.FONT_LEADING);
    const height: i32 = @as(u8, @truncate(@as(u32, @bitCast((s_total + 3) * h + lead + 12))));
    const top = @divTrunc(E.SCR_H - height, 2);
    const bottom = height + top;
    var y = lead + top + 5;
    E.gfxSaveRect(E.LIST_BAR_X0, top, E.LIST_BAR_X1, bottom);
    E.gfxBevelBox(ds.PANEL_COLOR, E.LIST_BAR_X0, top, E.LIST_BAR_X1, bottom);
    var b: E.Text(96) = .{};
    _ = b.append(text_import.get_fixed_string(sttx.STR_COMPLETE_FLEET_LIST)).append(E.dsStr(E.dsU16(ds.CONTINUE_PROMPT)));
    G.g_text_color = E.COL_WHITE;
    E.textDrawCentered(b.z(), E.SCR_W / 2, top + E.LIST_TEXT_Y);
    G.g_text_color = E.COL_BLACK;
    E.textDraw(text_import.get_fixed_string(sttx.STR_TRIREMES_QUINQUEREMES), HEADER_X, (h + 3) * 2 + top);
    y += 2 * h;
    var f: i32 = 0;
    while (f < ds.N_ROMAN_FLEETS) : (f += 1) {
        if (!data_import.get_fleet(f).exists()) continue;
        y += h;
        fleetRow(f, y);
    }
    E.uiWaitClick();
    E.gfxCopyBg(E.LIST_BAR_X0, top, E.LIST_BAR_X1, bottom);
}

// ---- sailing ----

/// Fights the enemy armies crossing sea q with fleet f; false if Rome lost.
fn armiesAtSea(f: i32, q: i32) bool { // root 0x4AFA
    var e: i32 = 0;
    while (e < ds.N_LAND_ENEMIES) : (e += 1) {
        const enemy = data_import.get_enemy(e);
        if (enemy.active == 0 or enemy.location != q) continue;
        E.battleMessage(e, q, 0, fleetName(f));
        if (!E.battleNaval(f, ds.ARMY_AT_SEA, e).enemy_gone) return false;
    }
    return true;
}

/// Fights every enemy fleet in sea q with fleet f; false if Rome lost one of the battles.
fn fleetsAtSea(f: i32, q: i32) bool { // ovl5 0xB110
    var e: i32 = ds.FIRST_ENEMY_FLEET;
    while (e < ds.N_FLEETS) : (e += 1) {
        const fleet = data_import.get_fleet(e);
        if (fleet.sea != q or !fleet.exists()) continue;
        if (!E.battleNaval(f, e, -1).enemy_gone) return false;
    }
    return true;
}

/// Moves a fleet to a neighbouring sea chosen on the map, fighting what is there.
fn moveFleet(f: i32) void { // root 0x2B3E
    var fleet = data_import.get_fleet(f);
    const loc: i32 = fleet.sea;
    var nb: [ds.N_NEIGHBOURS]i32 = undefined;
    const neighbours = data_import.get_neighbours(loc);
    for (&nb, 0..) |*n, k| {
        n.* = neighbours[k];
        if (n.* >= ds.FIRST_SEA and n.* != ds.NONE)
            E.gfxDrawPic(E.uiSprite(SPR_TARGET), E.dsS16(ds.LOC_X(n.*)), E.dsS16(ds.LOC_Y(n.*)));
    }
    var done = false;
    while (!done and !E.intro_vars.g_quit) {
        E.uiWaitRelease();
        if (E.uiGetInput() == .key) {
            if (E.ui_vars.g_key == E.KEY_ESC) done = true;
            continue;
        }
        var mx: i32 = 0;
        var my: i32 = 0;
        E.uiMousePos(&mx, &my);
        const q = E.provinceAt(mx, my);
        if (q == loc) done = true;
        if (q < ds.FIRST_SEA or q == ds.NONE) continue;
        for (nb) |n| {
            if (n != q) continue;
            fleet.set_status(.moved);
            data_import.write_fleet(f, fleet);
            if (armiesAtSea(f, q) and fleetsAtSea(f, q)) {
                fleet = data_import.get_fleet(f);
                fleet.sea = @intCast(q);
                data_import.write_fleet(f, fleet);
                const i = fleet.legion;
                if (fleet.has_legion()) {
                    var legion = data_import.get_legion(i);
                    legion.location = @intCast(q);
                    data_import.write_legion(i, legion);
                }
            }
            done = true;
            break;
        }
    }
    E.mapDraw();
}

/// Map click on a sea: select a Roman fleet there and move it.
pub fn fleetSelectMove(sea: i32) void { // main loop 0x08C9
    const f = selectFleet(sea);
    E.listClose();
    if (f >= ds.N_ROMAN_FLEETS) return;
    fleetBar(f);
    moveFleet(f);
}
