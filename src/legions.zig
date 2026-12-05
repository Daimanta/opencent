//! Legions: the province screen's legion menu (root 0x4063) with Raise (0x4390), Strengthen
//! (0x4539), Move (0x3828), Upgrade (0x3F95) and the legion lists (0x3CAE local, 0x427E
//! complete), plus moving a legion from the map with the right mouse button (main loop 0x08EF).
//! Legion record (20 bytes at DS:0x1918): +0 name, +6 infantry, +8 cavalry, +0x0A number,
//! +0x0B courage, +0x0C location, +0x0D type (0 infantry, 1 cavalry, 2 consular army, 0xFF
//! none), +0x0E status (0 ready, 1 moved, 2 forming), +0x10 commander, +0x11 fleet, +0x12 home
//! province.

const std = @import("std");
const E = @import("engine.zig");
const ds = @import("ds.zig");
const text_import = @import("text.zig");
const sttx = @import("translations/static.zig");
const G = E.gfx_vars;
const data_import = @import("data.zig");

const M_LEGION = 0x1C0A; // Raise / Strengthen / Move / Upgrade / Legion List / Continue
const M_TYPE = 0x1C1C; // "What type of Legion?"
/// The items of M_LEGION.
const LegionItem = enum(u8) { raise, strengthen, move, upgrade, list, @"continue", cancel = E.MENU_CANCEL, _ };
const M_SELECT = 0x1B7E; // the local list as a menu (rows 1-3)
const TITLE_LOCAL = sttx.STR_LOCAL_LEGION_LIST;
const SPR_TARGET = 3; // `init` frame 3 (DS:0xC10C): where a legion can move
const MAX_LOCAL_ROWS = 3; // rows of the local list
// list columns (root 0x3DB5)
const COLUMN_NUMBER_ALL = 0x19; // right-aligned Roman number: complete list ...
const COLUMN_NUMBER = 0x23; // ... local list
const COLUMN_TYPE = 0x4D;
const COLUMN_INF = 0x90; // right-aligned
const COLUMN_CAV = 0xBC; // right-aligned
const COLUMN_WHERE = 0xEC; // centred: courage or location
const COLUMN_STATUS = 0x124; // centred
const HEADER_X = 0x73;
const ANY_STATUS = -1; // selectLegion mode: legions that already acted may be chosen too
const SHOW_COURAGE = -1; // legionRow mode: courage instead of the location

var s_local: [ds.N_LEGIONS]u8 = @splat(0); // DS:0xA6A2: legions in the province
var s_total: i32 = 0; // DS:0xA6AE all legions
var s_ready: i32 = 0; // DS:0xA6AF ready ones here
var s_shown = false; // DS:0x1B90 list on screen
var s_y1: i32 = 0; // DS:0x1B52 its bottom

/// True while a list is shown at the top of the map.
pub fn listShown() bool {
    return s_shown;
}
/// Records that a list is shown at the top of the map, down to y1 (so listClose can remove it).
pub fn listOpened(y1: i32) void {
    s_shown = true;
    s_y1 = y1;
}

/// Name of province p.
fn provName(p: i32) []const u8 {
    return E.dsStr(E.dsU16(ds.PROVINCE_NAMES + 2 * @as(u32, @intCast(p))));
}
/// Height of the current font.
fn fh() i32 {
    return E.dsU8(ds.FONT_HEIGHT);
}
/// Leading of the current font.
fn lead() i32 {
    return E.dsU8(ds.FONT_LEADING);
}
/// u16 string pointer number i of a table at DS:table.
fn tableStr(table: u32, i: u32) []const u8 {
    return E.dsStr(E.dsU16(table + 2 * i));
}

/// Draws a string right-aligned so it ends at x.
fn textRight(s: []const u8, x: i32, y: i32) void { // 0x8C66
    E.textDraw(s, x - E.textWidth(s), y);
}
/// Draws an unsigned number right-aligned so it ends at x.
fn numRight(v: u32, x: i32, y: i32) void { // 0x8AF4
    var b: E.Text(12) = .{};
    textRight(b.d(v).z(), x, y);
}


/// Collects the legions in province p into s_local; counts all legions and the ready local
/// ones.
fn localLegions(p: i32) i32 { // root 0x3F42
    var n: usize = 0;
    s_total = 0;
    s_ready = 0;
    var i: i32 = 0;
    while (i < ds.N_LEGIONS) : (i += 1) {
        const legion = data_import.get_legion(i);
        if (legion.get_type() == .none) continue;
        s_total += 1;
        if (legion.location != p) continue;
        s_local[n] = @intCast(i);
        n += 1;
        if (legion.get_status() == .ready) s_ready += 1;
    }
    return @intCast(n);
}

/// Draws one legion row (number, name, type, men, courage or location, status).
fn legionRow(i: i32, y: i32, mode: i32) void { // root 0x3DB5: mode 0 location, else courage
    const x: i32 = if (mode == 0) COLUMN_NUMBER_ALL else COLUMN_NUMBER;
    G.g_text_color = E.COL_BLACK;
    const legion = data_import.get_legion(i);
    textRight(E.roman(legion.number), x, y);
    E.textDraw(legion.get_name(), x + 2, y);
    E.textDraw(tableStr(ds.LEGION_TYPE_NAMES, legion.type), COLUMN_TYPE, y);
    numRight(legion.infantry, COLUMN_INF, y);
    numRight(legion.cavalry, COLUMN_CAV, y);
    const where = if (mode != 0)
        tableStr(ds.COURAGE_NAMES, (legion.courage / ds.LEVEL_STEP))
    else if (legion.fleet != ds.NONE)
        tableStr(ds.FLEET_NAMES, legion.fleet)
    else
        provName(legion.location);
    E.textDrawCentered(where, COLUMN_WHERE, y);
    E.textDrawCentered(tableStr(ds.UNIT_STATUS_NAMES, legion.status), COLUMN_STATUS, y);
}

/// Shows the legions in province p as a list at the top of the map.
fn localList(p: i32, title: u32) void { // root 0x3CAE
    var n = localLegions(p);
    if (n == 0) return;
    if (!s_shown) {
        const lh = fh() + 2;
        var y: i32 = if (title != 0) lh + E.LIST_TEXT_Y else E.LIST_TEXT_Y;
        n = @min(n, MAX_LOCAL_ROWS);
        E.dsW8(M_SELECT + ds.MENU_COUNT, @intCast(n));
        s_y1 = (n + 1) * lh + y + 7;
        E.dsW16(M_SELECT + ds.MENU_Y1, @intCast(s_y1));
        E.gfxSaveRect(E.LIST_BAR_X0, 0, E.LIST_BAR_X1, s_y1);
        E.menuDraw(M_SELECT, .bevel);
        G.g_text_color = E.COL_BLACK;
        E.textDraw(text_import.get_fixed_string(sttx.STR_INFANTRY_CAVALRY_COURAGE), HEADER_X, y);
        for (0..@intCast(n)) |k| {
            y += lh;
            legionRow(s_local[k], y, SHOW_COURAGE);
        }
    }
    if (title != 0) {
        G.g_color = ds.PANEL_COLOR;
        E.gfxFillRect(E.LIST_BAR_X0 + 5, E.LIST_TEXT_Y, E.LIST_BAR_X1 - 5, 0xF);
        G.g_text_color = E.COL_WHITE;
        E.textDrawCentered(E.dsStr(title), E.SCR_W / 2, E.LIST_TEXT_Y);
    }
    s_shown = true;
}

/// Removes the legion/fleet list from the top of the map.
pub fn listClose() void { // root 0x3F21
    if (s_shown) E.gfxCopyBg(E.LIST_BAR_X0, 0, E.LIST_BAR_X1, s_y1);
    s_shown = false;
}

/// Shows a single legion's row as a bar at the top of the map.
fn singleBar(i: i32) void { // root 0x3EA1: one legion above the map
    const y1 = (fh() + 6) * 2 + lead();
    E.gfxSaveRect(E.LIST_BAR_X0, 0, E.LIST_BAR_X1, y1);
    E.gfxBevelBox(ds.PANEL_COLOR, E.LIST_BAR_X0, 0, E.LIST_BAR_X1, y1);
    G.g_text_color = E.COL_BLACK;
    E.textDraw(text_import.get_fixed_string(sttx.STR_INFANTRY_CAVALRY_COURAGE), HEADER_X, E.LIST_TEXT_Y);
    legionRow(i, fh() + lead() + E.LIST_TEXT_Y, SHOW_COURAGE);
}

/// Choose one of the legions in province p (root 0x3BAD); mode 0 needs a ready legion.
fn selectLegion(p: i32, mode: i32) i32 {
    var n = localLegions(p);
    var r: i32 = ds.N_LEGIONS; // N_LEGIONS = none chosen yet
    if (n == 0) return ds.NONE;
    n = @min(n, MAX_LOCAL_ROWS);
    E.dsW8(M_SELECT + ds.MENU_COUNT, @intCast(n));
    if (n > 1 or data_import.get_legion(s_local[0]).get_status() != .ready)
        localList(p, if (s_ready != 0) sttx.STR_SELECT_LEGION else 0);
    if (n > 1 and (s_ready != 0 or mode != 0)) {
        E.menuActivate(M_SELECT);
        while (r == ds.N_LEGIONS and !E.intro_vars.g_quit) {
            const k = E.menuRun(M_SELECT);
            if (k == E.MENU_CANCEL) {
                r = ds.NONE;
            } else if (data_import.get_legion(s_local[@intCast(k)]).get_status() != .ready and mode == 0) {
                E.messageBox(text_import.get_fixed_string(sttx.STR_LEGION_HAS_ALREADY_ACTED)); // already acted
            } else r = s_local[@intCast(k)];
        }
        E.menuDim(M_SELECT);
    } else {
        r = s_local[0];
        if (data_import.get_legion(r).get_status() != .ready and mode == 0) {
            E.messageBox(E.dsStr(if (n > 1) sttx.STR_ALL_LEGIONS_HERE_HAVE_ACTED else sttx.STR_LEGION_HAS_ALREADY_ACTED));
            r = ds.NONE;
        }
    }
    return if (E.intro_vars.g_quit) ds.NONE else r;
}

// ---- Raise, Strengthen, Upgrade ----

/// Raise a legion of a type in province p (manpower, talents and the rank's limit permitting).
fn raiseLegion(t: ds.LegionType, p: i32) bool { // root 0x4390
    const ut: u32 = @intFromEnum(t);
    var province = data_import.get_province(p);
    const mp: i32 = province.manpower;
    var ok = false;
    if (mp < ds.MIN_RECRUITS) {
        E.messageBox(text_import.get_fixed_string(sttx.STR_THERE_ARE_NOT_ENOUGH));
        return false;
    }
    const cost = E.dsU8(ds.RAISE_COST + ut);
    if (cost > E.dsU16(ds.TALENTS)) {
        E.messageBox(text_import.get_fixed_string(sttx.STR_YOU_DO_NOT_HAVE_ENOUGH)); // not enough talents
    } else {
        var inf: i32 = E.dsS16(ds.LEGION_MAX_INF + 2 * ut);
        var cav: i32 = E.dsS16(ds.LEGION_MAX_CAV + 2 * ut);
        if (inf + cav > mp) {
            if (cav > mp) {
                cav = mp;
                inf = 0;
            } else inf = mp - cav;
        }
        var i: i32 = 0;
        while (i < ds.N_LEGIONS and data_import.get_legion(i).get_type() != .none) i += 1;
        if (i < ds.N_LEGIONS) {
            var legion = data_import.get_legion(i);
            legion.set_type(t);
            legion.infantry = @truncate(@as(u32, @bitCast(inf)));
            legion.cavalry = @truncate(@as(u32, @bitCast(cav)));
            legion.courage = province.courage;
            legion.location = @intCast(p);
            legion.set_status(.forming);
            legion.met_elephants = 0;
            legion.home = @intCast(p);
            legion.fleet = ds.NONE;
            const name = tableStr(ds.LEGION_NAMES, @intCast(p));
            legion.set_name(name);
            const no = province.legion_no +% 1; // next legion number
            province.legion_no = if (no > ds.LEGION_NO_MAX) 1 else no;
            legion.number = province.legion_no;
            data_import.write_legion(i, legion);
            province.manpower = province.manpower -% @as(u16, @truncate(@as(u32, @bitCast(inf + cav))));
            E.assignCommander(i);
        }
        data_import.write_province(p, province);
        E.dsW16(ds.TALENTS, E.dsU16(ds.TALENTS) -% cost);
        ok = true;
    }
    E.provinceInfoRefresh(p); // 0x44E3 talents, 0x450E manpower
    return ok;
}

/// Strengthen: recruits up to full strength, limited by manpower and talents.
fn strengthen(i: i32, p: i32) void { // root 0x4539
    var legion = data_import.get_legion(i);
    const t: u32 = @intFromEnum(legion.get_type());
    const maxi: u32 = E.dsU16(ds.LEGION_MAX_INF + 2 * t);
    const maxc: u32 = E.dsU16(ds.LEGION_MAX_CAV + 2 * t);
    const full = maxi + maxc;
    const inf: u32 = legion.infantry;
    const cav: u32 = legion.cavalry;
    if (inf == maxi and cav == maxc) return E.messageBox(text_import.get_fixed_string(sttx.STR_LEGION_IS_ALREADY_AT_FULL));
    const cur: u32 = @as(u16, @truncate(inf + cav));
    const cost: u32 = E.dsU8(ds.RAISE_COST + t);
    var province = data_import.get_province(p);
    const mp: u32 = province.manpower;
    const talents: u32 = E.dsU16(ds.TALENTS);
    const afford: u32 = if (cost > talents) talents * full / cost else mp;
    var avail = @min(mp, afford);
    var add_c: u32 = 0;
    var add_i: u32 = 0;
    if (cav < maxc) { // cavalry first, at most a quarter of the recruits
        const lim = @min(mp >> 2, avail);
        add_c = @min(maxc - cav, lim);
    }
    avail -= add_c;
    if (inf < maxi) add_i = @min(maxi - inf, avail);

    legion.cavalry = @truncate(cav + add_c);
    legion.infantry = @truncate(inf + add_i);
    const added: u32 = @as(u16, @truncate(add_i + add_c));
    province.manpower = @truncate(mp -% added);
    data_import.write_province(p, province);
    const div = added + cur; // courage: weighted with the recruits'
    if (div != 0) {
        legion.courage = @truncate((added * province.courage + @as(u32, legion.courage) * cur) / div);
    }

    E.dsW16(ds.TALENTS, @truncate(talents -% cost * added / full));
    if (added != 0) {
        legion.set_status(.forming);
    }
    data_import.write_legion(i, legion);
    E.provinceInfoRefresh(p);
}

/// Upgrade: infantry to cavalry (Tribune) or cavalry to a consular army (Consul).
fn upgrade(i: i32, p: i32) void { // root 0x3F95
    var b: E.Text(96) = .{};
    var legion = data_import.get_legion(i);
    _ = b.append(legion.get_name());
    const t = legion.get_type();
    const rank = E.dsU8(ds.RANK);
    if (t == .army) {
        E.messageBox(text_import.get_fixed_string(sttx.STR_CONSULAR_ARMIES_MAY_NOT_BE));
    } else if (t == .infantry and rank < ds.RANK_TRIBUNE) {
        E.messageBox(text_import.get_fixed_string(sttx.STR_YOU_CANNOT_COMMAND_A_CAVALRY));
    } else if (t == .cavalry and rank < ds.RANK_CONSUL) {
        E.messageBox(text_import.get_fixed_string(sttx.STR_YOU_CANNOT_COMMAND_A_CONSULAR));
    } else if (t == .infantry or t == .cavalry) {
        const ut: u32 = @intFromEnum(t);
        const diff: u32 = @bitCast(@as(i32, E.dsU8(ds.RAISE_COST + 1 + ut)) - E.dsU8(ds.RAISE_COST + ut));
        if (diff > E.dsU16(ds.TALENTS)) {
            E.messageBox(text_import.get_fixed_string(sttx.STR_YOU_DO_NOT_HAVE_ENOUGH));
        } else {
            E.dsW16(ds.TALENTS, @truncate(E.dsU16(ds.TALENTS) -% diff));
            legion.set_type(if (t == .infantry) .cavalry else .army);
            E.messageBox(b.append(E.dsStr(if (t == .infantry) sttx.STR_HAS_BEEN_UPGRADED_TO_A else sttx.STR_HAS_BEEN_UPGRADED_TO_A_CONSULAR)).z());
        }
    }
    data_import.write_legion(i, legion);

    E.provinceInfoRefresh(p);
}

// ---- the complete list (root 0x427E) ----

/// The complete legion list (map key L).
pub fn legionListAll() void {
    _ = localLegions(E.dsU8(ds.CUR_PROVINCE));
    if (s_total == 0) return;
    const h = fh();
    const height: i32 = @as(u8, @truncate(@as(u32, @bitCast((s_total + 3) * h + lead() + 12))));
    const top = @divTrunc(E.SCR_H - height, 2);
    const bottom = height + top;
    var y = lead() + top + E.LIST_TEXT_Y;
    E.gfxSaveRect(E.LIST_BAR_X0, top, E.LIST_BAR_X1, bottom);
    E.gfxBevelBox(ds.PANEL_COLOR, E.LIST_BAR_X0, top, E.LIST_BAR_X1, bottom);
    var b: E.Text(96) = .{};
    _ = b.append(text_import.get_fixed_string(sttx.STR_COMPLETE_LEGION_LIST)).append(E.dsStr(E.dsU16(ds.CONTINUE_PROMPT)));
    G.g_text_color = E.COL_WHITE;
    E.textDrawCentered(b.z(), E.SCR_W / 2, top + E.LIST_TEXT_Y);
    G.g_text_color = E.COL_BLACK;
    E.textDraw(text_import.get_fixed_string(sttx.STR_INFANTRY_CAVALRY_LOCATION), HEADER_X, (h + 3) * 2 + top);
    y += 2 * h;
    var i: i32 = 0;
    while (i < ds.N_LEGIONS) : (i += 1) {
        if (data_import.get_legion(i).get_type() == .none) continue;
        y += h;
        legionRow(i, y, 0);
    }
    E.uiWaitClick();
    E.gfxCopyBg(E.LIST_BAR_X0, top, E.LIST_BAR_X1, bottom);
}

// ---- moving ----

/// Fights the enemy armies in province q with legion i; true if the way is clear.
fn enemiesAt(i: i32, q: i32) bool { // root 0x4B5F
    var clear = true;
    var e: i32 = 0;
    while (e < ds.N_LAND_ENEMIES) : (e += 1) {
        var enemy = data_import.get_enemy(e);
        if (enemy.active == 0 or enemy.location != q) continue;
        const legion = data_import.get_legion(i);
        E.battleMessage(e, q, legion.number, legion.get_name());
        if (E.battleLand(q, i, e) != 0) {
            enemy = data_import.get_enemy(e);
            enemy.active = 0;
            data_import.write_enemy(e, enemy);
        } else clear = false;
    }
    return clear;
}

/// Puts legion i on fleet f; men that do not fit go back to the manpower of loc.
fn board(loc: i32, i: i32, f: i32) bool { // root 0x3AE2
    var cav: u32 = 0;
    var inf: u32 = 0;
    const left = E.fleetLoad(f, i, &cav, &inf);
    var fleet = data_import.get_fleet(f);
    var legion = data_import.get_legion(i);
    if (left != 0) {
        var b: E.Text(160) = .{};
        if (!E.yesNo(b.d(left).append(text_import.get_fixed_string(sttx.STR_LEGIONNAIRES_MUST_BE_LEFT)).z())) return false;
    }
    legion.cavalry = @truncate(cav);
    legion.infantry = @truncate(inf);
    data_import.write_legion(i, legion);
    const n_ships: u32 = fleet.get_number_of_ships();
    if (n_ships != 0) {
        fleet.men_per_ship = @truncate(@as(u32, @as(u16, @truncate(cav *% 4 +% inf))) / n_ships);
        data_import.write_fleet(f, fleet);
    }
    var province = data_import.get_province(loc);
    const mp = @as(i32, province.manpower) + left; // the rest go home
    const pop: i32 = province.population;
    province.manpower = @intCast(@min(mp, pop));
    data_import.write_province(loc, province);
    return true;
}

/// Moves a legion to a neighbouring province or onto a fleet, fighting or negotiating on
/// arrival.
fn moveLegion(i: i32) void { // root 0x3828
    var legion = data_import.get_legion(i);
    const loc: i32 = legion.location;
    var nb: [ds.N_NEIGHBOURS]i32 = undefined;
    var fleet: [ds.N_NEIGHBOURS]i32 = undefined;
    const neighbours = data_import.get_neighbours(loc);
    for (0..ds.N_NEIGHBOURS) |k| {
        fleet[k] = ds.NONE;
        nb[k] = neighbours[k];
        if (nb[k] < ds.FIRST_SEA) E.gfxDrawPic(E.uiSprite(SPR_TARGET), E.dsS16(ds.LOC_X(nb[k])), E.dsS16(ds.LOC_Y(nb[k])));
        if (loc >= ds.FIRST_SEA) continue;
        var f: i32 = 0;
        while (f < ds.N_ROMAN_FLEETS) : (f += 1) { // an empty Roman fleet on a neighbouring sea
            const rfleet = data_import.get_fleet(f);
            if (rfleet.sea != nb[k] or rfleet.get_status() == .none or rfleet.has_legion()) continue;
            fleet[k] = f;
            E.gfxDrawPic(E.uiSprite(SPR_TARGET), @as(i32, E.dsS16(ds.LOC_X(nb[k]))) - 3, @as(i32, E.dsS16(ds.LOC_Y(nb[k]))) - 4);
            break;
        }
    }
    var done = false;
    while (!done and !E.intro_vars.g_quit) {
        E.uiWaitRelease();
        if (E.uiGetInput() == .key) {
            if (E.ui_vars.g_key == E.KEY_ESC) break;
            continue;
        }
        var mx: i32 = 0;
        var my: i32 = 0;
        E.uiMousePos(&mx, &my);
        const q = E.provinceAt(mx, my);
        if (q == loc) done = true;
        for (0..ds.N_NEIGHBOURS) |k| {
            if (nb[k] != q) continue;
            if (fleet[k] != ds.NONE and board(loc, i, fleet[k])) {
                var lfleet = data_import.get_fleet(fleet[k]);
                lfleet.legion = @intCast(i);
                data_import.write_fleet(fleet[k], lfleet);
                legion = data_import.get_legion(i); // board() changed it
                legion.fleet = @intCast(fleet[k]);
                legion.set_status(.moved);
                legion.location = @intCast(q);
                data_import.write_legion(i, legion);
                done = true;
            }
            if (q >= ds.FIRST_SEA) continue;
            legion.set_status(.moved);
            data_import.write_legion(i, legion);
            E.musicStop();
            if (enemiesAt(i, q)) {
                var ok = true;
                if (data_import.get_province(q).get_province_status() == .free) {
                    ok = E.provinceEnter(i, q);
                    if (ok) E.prestige(if (q > 5) 5 else if (q == ds.AEGYPTUS) 30 else 15);
                }
                if (ok) {
                    legion = data_import.get_legion(i); // the battles changed it
                    legion.location = @intCast(q);
                    if (loc >= ds.FIRST_SEA) { // disembark
                        var local_fleet = data_import.get_fleet(legion.fleet);
                        local_fleet.remove_legion();
                        data_import.write_fleet(legion.fleet, local_fleet);
                        legion.remove_fleet();
                    }
                    data_import.write_legion(i, legion);
                }
            }
            done = true;
        }
    }
    E.mapDraw(); // (0x496A(destination) also centres the mouse there)
}

/// Map right-click on a province: select a legion there and move it.
pub fn legionSelectMove(p: i32) void { // main loop 0x08F5, right button
    const i = selectLegion(p, 0);
    listClose();
    if (i >= ds.N_LEGIONS) return;
    singleBar(i);
    moveLegion(i);
}

// ---- the legion menu (root 0x4063) ----

/// Draws the Legion menu and the local legion list.
fn menuAndList(p: i32) void { // root 0x470E
    E.uiWaitRelease();
    E.menuDraw(M_LEGION, .panel);
    localList(p, TITLE_LOCAL);
}

/// Raise: asks for the type and raises a legion (if the rank allows one more).
fn raiseMenu(p: i32) void {
    E.uiWaitRelease();
    _ = localLegions(p);
    if (s_total == ds.N_LEGIONS) return E.messageBox(text_import.get_fixed_string(sttx.STR_ALL_LEGIONS_HAVE_BEEN_RAISED));
    if (E.dsU8(ds.LEGION_LIMIT + @as(u32, E.dsU8(ds.RANK))) <= s_total)
        return E.messageBox(text_import.get_fixed_string(sttx.STR_NO_MORE_LEGIONS_AT_RANK));
    E.menuDraw(M_TYPE, .panel);
    var done = false;
    while (!done and !E.intro_vars.g_quit) {
        const k = E.menuRun(M_TYPE); // the items are the legion types, then None
        const t: ds.LegionType = if (k >= 0 and k <= @intFromEnum(ds.LegionType.army)) @enumFromInt(k) else .none;
        const rank = E.dsU8(ds.RANK);
        switch (t) {
            .cavalry => if (rank < ds.RANK_TRIBUNE) E.messageBox(text_import.get_fixed_string(sttx.STR_YOU_CANNOT_COMMAND_A_CAVALRY)) else {
                done = raiseLegion(t, p);
            },
            .army => if (rank < ds.RANK_CONSUL) E.messageBox(text_import.get_fixed_string(sttx.STR_YOU_CANNOT_COMMAND_A_CONSULAR)) else {
                done = raiseLegion(t, p);
            },
            .infantry => done = raiseLegion(t, p),
            else => done = true, // None / Esc
        }
        E.menuHilite(M_TYPE, k, 0);
    }
    listClose();
    menuAndList(p);
}

/// The province's Legions menu (Raise, Strengthen, Move, Upgrade, List); 1 = back to the map.
pub fn legionsMenu(p: i32) i32 {
    E.dsW8(ds.CUR_PROVINCE, @intCast(p));
    menuAndList(p);
    while (true) {
        const r = E.menuSelect(LegionItem, M_LEGION);
        switch (r) {
            .raise => raiseMenu(p),
            .strengthen => {
                E.menuDim(M_LEGION);
                const i = selectLegion(p, 0);
                if (i < ds.N_LEGIONS) {
                    strengthen(i, p);
                    listClose();
                }
                localList(p, TITLE_LOCAL);
                E.menuActivate(M_LEGION);
            },
            .move => { // back to the map
                E.menuDim(M_LEGION);
                const i = selectLegion(p, 0);
                E.menuActivate(M_LEGION);
                if (i < ds.N_LEGIONS) {
                    listClose();
                    E.mapDrawAt(p);
                    singleBar(i);
                    moveLegion(i);
                    return 1;
                }
                localList(p, TITLE_LOCAL);
            },
            .upgrade => {
                E.menuDim(M_LEGION);
                const i = selectLegion(p, ANY_STATUS);
                if (i < ds.N_LEGIONS) {
                    upgrade(i, p);
                    listClose();
                }
                localList(p, TITLE_LOCAL);
                E.menuActivate(M_LEGION);
            },
            .list => {
                listClose();
                legionListAll();
                localList(p, TITLE_LOCAL);
            },
            .@"continue", .cancel, _ => {
                listClose();
                return 0;
            },
        }
        E.menuHilite(M_LEGION, @intFromEnum(r), 0);
    }
}
