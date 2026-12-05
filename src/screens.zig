//! Province list (root 0x69F0), province screen (0x6CDC), Rome screen (0x738A), province scenes
//! (0x70AE/0x70DE), info panels (0x3510, 0x6F30), Plunder, RNG (0x076B).

const std = @import("std");
const E = @import("engine.zig");
const ds = @import("ds.zig");
const C = @import("constants.zig");
const sys = @import("sys.zig");
const text_import = @import("text.zig");
const data_import = @import("data.zig");
const sttx = @import("translations/static.zig");
const G = E.gfx_vars;

const SKY_COLOR = 0x17; // sky fill in MCGA

// province scene: sky, background letter DS:0x588A, foreground; the screen's lower part from SCENE_H
const SKY_H = 0x1F;
const SKY_CHANCE = 0x58A6; // u8 per province: a sky picture when <= rng(100)
const SCENE_LETTER = 0x588A; // u8 per province: negbg letter 'A' + n
const N_SKIES = 4;
// province list (root 0x69F0)
const LIST_HEADERS = 0x57A2; // {u16 text, s16 x} x 4
const LIST_X0 = 0x18;
const LIST_X1 = 0x127;
const LIST_CY = 0x5A; // the box is centred on this line
const LIST_ROWS = 14; // rows per page
const COLUMN_NAME = 0x1E;
const COLUMN_STATUS = 0x60;
const COLUMN_MORALE = 0x8E;
const COLUMN_MANPOWER = 0xE2; // right-aligned
const COLUMN_TAX = 0x119; // right-aligned
// info panels (root 0x3510, 0x6F30)
const RANK_PANEL_X = 0xA4;
const RANK_PANEL_Y = 0x4F;
const INFO_X = 0xAB;
const INFO_CX = 0xEF;
const RANK_TEXT_Y = 0x9C;
const PEOPLE_Y = 0x56; // "The people are ..."
const INFO_Y = 0x6A; // status, tribute, manpower, courage
const LEVEL_Y = 0xB4; // difficulty level
const FACE_X = 0x118; // morale face, `init2` set
const FACE_Y = 0x83;
// menus: province DS:0x5790, Rome DS:0x5A30 (title DS:0x5A42)
const M_PROVINCE = 0x5790;
const M_ROME = 0x5A30;
/// The items of M_PROVINCE and of M_ROME (Province List and Exit are at the same place).
const ProvinceItem = enum(u8) { legions, plunder, tribute, games, build_fleet, province_list, exit, cancel = E.MENU_CANCEL, _ };
const RomeItem = enum(u8) { legions, tribute, games, build_fleet, tribute_policy, province_list, exit, cancel = E.MENU_CANCEL, _ };
const M_TRIBUTE = 0x6054; // "What level of tribute?"
const M_TRIBUTE_POLICY = 0x60AE; // "What tribute policy?"
const N_TRIBUTE = 5;
// provincial games (root 0x3340): Bestiarii, Gladiators, Chariots, Extravaganza
const M_PROV_GAMES = 0x15B0;
const GAMES_COSTS = 0x15D4; // u8 talents per kind
const NO_GAMES_MONEY = 0x15D8; // u16 pointer: "You don't have enough Talents..."
const GAMES_STAGED = 0x15DA; // u16 pointer: "The Roman governor stages a spectacle..."
/// The items of M_PROV_GAMES (then Continue), also the index into GAMES_COSTS.
const ProvincialGames = enum(u8) { bestiarii, gladiators, chariots, extravaganza, _ };

const RNG_A = 0x7ABD; // root 0x076B: two 16-bit LCGs, these constants swapped
const RNG_B = 0x1B0F;

// ---- RNG, root 0x075A (seed from BIOS ticks) / 0x076B ----
var s_r1: u16 = 0;
var s_r2: u16 = 0;

/// C's strtoul(s, NULL, 0): leading blanks, an optional sign, then a hexadecimal (0x...), octal
/// (0...) or decimal number up to the first other character; 0 if there is none.
fn strtoul(s: []const u8) u64 {
    var i: usize = 0;
    while (i < s.len and std.ascii.isWhitespace(s[i])) i += 1;
    var neg = false;
    if (i < s.len and (s[i] == '+' or s[i] == '-')) {
        neg = s[i] == '-';
        i += 1;
    }
    var base: u8 = 10;
    if (i + 1 < s.len and s[i] == '0' and (s[i + 1] | 0x20) == 'x' and
        i + 2 < s.len and std.ascii.isHex(s[i + 2]))
    {
        base = 16;
        i += 2;
    } else if (i < s.len and s[i] == '0') {
        base = 8;
    }
    var v: u64 = 0;
    while (i < s.len) : (i += 1) {
        const d = std.fmt.charToDigit(s[i], base) catch break;
        v = v *% base +% d;
    }
    return if (neg) 0 -% v else v;
}

/// Seeds the random number generator from the clock (or CENT_SEED, for reproducible tests).
pub fn rngSeed() void {
    const t: u32 = if (sys.getenv("CENT_SEED")) |seed|
        @truncate(strtoul(seed))
    else
        @truncate(@as(u64, @bitCast(sys.unixTime())));
    s_r1 = @truncate(t);
    s_r2 = @truncate(t >> 16);
}

/// The original's random number generator: 0 .. n-1.
pub fn rng(n: i32) i32 {
    s_r1 = s_r1 *% RNG_A +% RNG_B;
    s_r2 = s_r2 *% RNG_B +% RNG_A;
    const nn: u16 = @truncate(@as(u32, @bitCast(n)));
    return @intCast((@as(u32, s_r1 ^ s_r2) * nn) >> 16);
}

/// u16 string pointer number i of a table at DS:table.
fn tableStr(table: u32, i: u32) []const u8 {
    return E.dsStr(E.dsU16(table + 2 * i));
}

/// Name of province p.
fn provName(p: i32) []const u8 {
    return tableStr(ds.PROVINCE_NAMES, @intCast(p));
}

/// Morale level of a province: 0 Rebellious, 1 Angry, 2 Restless, 3 Content.
pub fn provMorale(p: i32) i32 { // root 0x6C4A
    const province = data_import.get_province(p);
    const v = @divTrunc(@as(i32, province.morale_base) + province.loyalty - province.unrest, C.LEVEL_STEP);
    return std.math.clamp(v, 0, C.MORALE_CONTENT);
}

/// Draws a number right-aligned so it ends at x.
fn numRight(v: i64, x: i32, y: i32) void { // root 0x8AF4: itoa + right-align
    var b: E.Text(16) = .{};
    const s = b.d(v).z();
    E.textDraw(s, x - E.textWidth(s), y);
}

// ---- province list ----

/// Draws one province row of the Province List.
fn listRow(p: i32, y: i32) void { // root 0x6BC6
    const province = data_import.get_province(p);
    E.textDraw(provName(p), COLUMN_NAME, y);
    E.textDraw(tableStr(ds.STATUS_NAMES, province.status), COLUMN_STATUS, y);
    E.textDraw(tableStr(ds.MORALE_NAMES, @intCast(provMorale(p))), COLUMN_MORALE, y);
    numRight(province.manpower, COLUMN_MANPOWER, y);
    numRight(province.last_tax, COLUMN_TAX, y);
}

/// Whether province p belongs to Rome (occupied or better).
fn roman(p: i32) bool {
    return data_import.get_province(p).get_province_status() != .free;
}

/// The Province List (key P): Roman provinces with status, morale, manpower and last tax, paged.
pub fn provinceList() void { // root 0x69F0
    var n: i32 = 0;
    const h: i32 = E.dsU8(ds.FONT_HEIGHT);
    const lh = E.fontLineHeight();
    var p: i32 = 0;
    while (p < C.N_PROVINCES) : (p += 1) {
        if (roman(p)) n += 1;
    }
    if (n == 0) return;
    const rows = @min(n, LIST_ROWS);
    const more = n > LIST_ROWS;
    const height = rows * h + 3 * (lh + 4);
    const top = LIST_CY - @divTrunc(height, 2);
    const bottom = top + height;
    E.gfxSaveRect(LIST_X0, top, LIST_X1, bottom);
    E.gfxBevelBox(C.PANEL_COLOR, LIST_X0, top, LIST_X1, bottom);
    G.g_text_color = E.COL_WHITE;
    E.textDrawCentered(text_import.get_fixed_string(sttx.STR_PROVINCE_LIST), E.SCR_W / 2, top + 6);
    E.textDrawCentered(text_import.get_fixed_string(E.dsU16(ds.CONTINUE_PROMPT)), E.SCR_W / 2, bottom - (lh + 2));
    G.g_text_color = E.COL_BLACK;
    var col: u32 = LIST_HEADERS;
    while (col < ds.STATUS_NAMES) : (col += 4) // column headers
        E.textDraw(E.dsStr(E.dsU16(col)), E.dsS16(col + 2), lh + top + 6);
    const y0 = 2 * (lh + 3) + top;
    var y = y0;
    var drawn: i32 = 0;
    var i: u32 = 0;
    while (i < C.N_PROVINCES) : (i += 1) {
        const q: i32 = E.dsU8(ds.PROVINCE_ORDER + i);
        if (!roman(q)) continue;
        listRow(q, y);
        y += h;
        drawn += 1;
        if (drawn >= rows) break;
    }
    E.uiWaitClick();
    if (more) {
        G.g_color = C.PANEL_COLOR;
        E.gfxFillRect(COLUMN_NAME, y0, LIST_X1 - 6, bottom - (lh + 2));
        y = y0;
        i += 1;
        while (i < C.N_PROVINCES) : (i += 1) {
            const q: i32 = E.dsU8(ds.PROVINCE_ORDER + i);
            if (!roman(q)) continue;
            listRow(q, y);
            y += h;
        }
        E.uiWaitClick();
    }
    E.gfxCopyBg(LIST_X0, top, LIST_X1, bottom);
}

// ---- province scene (root 0x70AE / 0x70DE), drawn into the offscreen buffer ----

/// Loads a picture from an archive and draws it at (x, y).
fn drawCbm(a: *const E.Archive, name: []const u8, x: i32, y: i32) void {
    var pf: E.PicFile = undefined;
    if (E.picLoad(&pf, a, name)) {
        E.gfxDrawPic(&pf.pic, x, y);
        E.picFree(&pf);
    }
}

/// Draws a province's scene (sky, background, foreground; Rome has its own picture) offscreen.
pub fn provinceScene(p: i32) void { // root 0x70DE (+0x71DF)
    var a: E.Archive = undefined;
    if (!E.arcOpen(&a, "MNEGO")) return; // archive #7
    E.gfxTargetBg();
    if (p == C.ITALIA) {
        drawCbm(&a, "rome.cbm", 0, 0);
    } else {
        const r = rng(100);
        G.g_color = SKY_COLOR;
        E.gfxFillRect(0, 0, E.SCR_W - 1, SKY_H);
        const up: u32 = @intCast(p);
        if (E.dsU8(SKY_CHANCE + up) <= r) {
            var sky: E.Text(16) = .{};
            drawCbm(&a, sky.append("sky").d(rng(N_SKIES)).append(".cbm").z(), 0, 0);
        }
        var bg: E.Text(16) = .{};
        _ = bg.append("negbg");
        bg.ch('A' +% E.dsU8(SCENE_LETTER + up));
        drawCbm(&a, bg.append(".cbm").z(), 0, 0);
        var fg: E.Text(16) = .{};
        _ = fg.append("negfg");
        fg.ch('@' +% @as(u8, @truncate(up)));
        drawCbm(&a, fg.append(".cbm").z(), 0, SKY_H);
    }
    E.arcClose(&a);
    G.g_color = E.COL_BLACK; // 0x71DF: separator
    E.gfxHline(1, E.SCENE_H - 2, E.SCR_W - 1);
    G.g_color = E.COL_GREY;
    E.gfxHline(2, E.SCENE_H - 1, E.SCR_W - 1);
    G.g_color = C.SCREEN_FILL;
    E.gfxPutPixel(0, E.SCENE_H - 2);
    E.gfxPutPixel(0, E.SCENE_H - 1);
    E.gfxPutPixel(1, E.SCENE_H - 1);
}

// ---- info panels ----

/// Draws the rank panel: rank and talents.
fn rankPanel() void { // root 0x3510
    var b: E.Text(96) = .{};
    E.panel(RANK_PANEL_X, RANK_PANEL_Y);
    G.g_text_color = E.COL_BLACK;
    _ = b.append(text_import.get_fixed_string(sttx.STR_RANK)).append(tableStr(ds.RANK_NAMES, E.dsU8(ds.RANK)))
        .append(text_import.get_fixed_string(sttx.STR_TALENTS)).d(E.dsU16(ds.TALENTS));
    E.textDraw(b.z(), INFO_X, RANK_TEXT_Y);
}

/// The name of the difficulty level ("Mixed" when the games differ).
fn levelName() []const u8 {
    var lvl = tableStr(ds.DIFFICULTY_NAMES, E.dsU8(ds.DIFFICULTY));
    var i: u32 = 1;
    while (i < C.N_DIFF) : (i += 1) {
        if (E.dsU8(ds.DIFFICULTY + i) != E.dsU8(ds.DIFFICULTY)) lvl = tableStr(ds.DIFFICULTY_NAMES, C.DIFF_MIXED);
    }
    return lvl;
}

/// Draws the province's info panel (people, status, tribute, manpower, courage).
fn provInfo(p: i32) void { // root 0x6F30
    const m = provMorale(p);
    var b: E.Text(200) = .{};
    _ = b.append(text_import.get_fixed_string(sttx.STR_THE_PEOPLE_ARE)).append(tableStr(ds.MORALE_NAMES, @intCast(m)));
    G.g_text_color = E.COL_BLACK;
    E.textDrawCentered(b.z(), INFO_CX, PEOPLE_Y);
    var i: E.Text(200) = .{};

    const province = data_import.get_province(p);
    _ = i.append(text_import.get_fixed_string(sttx.STR_STATUS)).append(tableStr(ds.STATUS_NAMES, province.status))
      .append(text_import.get_fixed_string(sttx.STR_TRIBUTE)).d(province.last_tax)
      .append(text_import.get_fixed_string(sttx.STR_MANPOWER)).d(province.manpower)
      .append(text_import.get_fixed_string(sttx.STR_COURAGE)).append(tableStr(ds.COURAGE_NAMES, province.courage / C.LEVEL_STEP));

    E.textDraw(i.z(), INFO_X, INFO_Y);
    E.gfxDrawPic(E.uiSprite2(m), FACE_X, FACE_Y);
    var l: E.Text(200) = .{};
    E.textDrawCentered(l.append(levelName()).append(text_import.get_fixed_string(sttx.STR_LEVEL)).z(), INFO_CX, LEVEL_Y);
}

/// Redraws a province screen's panels (after talents or status changed).
pub fn provinceInfoRefresh(p: i32) void {
    rankPanel();
    provInfo(p);
}

/// Draws a whole province screen: scene, title and panels.
fn drawScreen(p: i32, title: []const u8) void {
    provinceScene(p); // leaves target = offscreen
    G.g_color = C.SCREEN_FILL;
    E.gfxFillRect(0, E.SCENE_H, E.SCR_W - 1, E.SCR_H - 1);
    G.g_text_color = E.COL_BLACK;
    E.textDrawCentered(title, E.SCR_W / 2, E.SCENE_H);
    rankPanel();
    provInfo(p);
    E.gfxTargetScreen();
    E.gfxCopyBg(0, 0, E.SCR_W - 1, E.SCR_H - 1);
}

/// Placeholder message for features that are not ported yet.
fn notPorted(what: []const u8) bool {
    var b: E.Text(160) = .{};
    E.messageBox(b.append(what).append("\nis not part of the port yet.").z());
    return false;
}

// ---- Plunder (root 0x6DD6) ----

/// True if a legion stands in province p.
fn legionIn(p: i32) bool {
    var i: i32 = 0;
    while (i < C.N_LEGIONS) : (i += 1) {
        const legion = data_import.get_legion(i);
        if (legion.get_type() != .none and legion.location == p) return true;
    }
    return false;
}

/// Plunder: needs a legion there; the province pays its treasure but its unrest and loyalty
/// suffer.
fn plunder(p: i32, menu: u32) void {
    if (!legionIn(p)) {
        E.messageBox(text_import.get_fixed_string(sttx.STR_YOU_MUST_HAVE_A_LEGION_THERE));
        return;
    }
    E.dsW16(menu + ds.MENU_MODE, 0); // 0x5623: title mode
    if (E.yesNo(text_import.get_fixed_string(sttx.STR_ARE_YOU_SURE))) {
        var province = data_import.get_province(p);

        if (province.get_province_status() == .occupied) {
            E.dsW8(ds.POPULARITY, E.dsU8(ds.POPULARITY) >> 1);
            province.unrest = @truncate(@min(@as(i32, province.unrest), 50) * 2);
        } else {
            E.dsW8(ds.POPULARITY, E.dsU8(ds.POPULARITY) >> 2);
            province.unrest = @truncate(@min(@as(i32, province.unrest), 25) * 4);
        }
        data_import.write_province(p, province);

        const w = province.treasure;
        E.dsW16(ds.TALENTS, E.dsU16(ds.TALENTS) +% w);
        var tot: u32 = E.dsU16(ds.PLUNDER_TOTAL) | @as(u32, E.dsU16(ds.PLUNDER_TOTAL + 2)) << 16;
        tot +%= w;
        E.dsW16(ds.PLUNDER_TOTAL, @truncate(tot));
        E.dsW16(ds.PLUNDER_TOTAL + 2, @truncate(tot >> 16));
        if (w == 0) {
            E.messageBox(text_import.get_fixed_string(sttx.STR_THERES_NOTHING_TO_PLUNDER));
        } else {
            province.prosperity = province.prosperity >> 1;
            province.treasure = 0;
            data_import.write_province(p, province);
            var b: E.Text(160) = .{};
            E.messageBox(b.append(text_import.get_fixed_string(sttx.STR_YOU_PLUNDER_THE_PROVINCE_FOR)).d(w).append(text_import.get_fixed_string(sttx.STR_TALENTS_THE_NATIVES_ARE)).z());
        }
        rankPanel();
        provInfo(p);
    }
    E.dsW16(menu + ds.MENU_MODE, C.MENU_MARKERS_ON); // 0x560E
}

// ---- tribute (root 0x7D0C) and Rome's tribute policy for all provinces (root 0x7D6E) ----

/// Shows a tribute menu (the items are the levels) with the current level highlighted;
/// returns the choice, null for Esc.
fn tributeChoice(menu: u32, cur: C.Tribute) ?C.Tribute {
    E.uiWaitRelease();
    E.menuDraw(menu, .panel);
    E.menuHilite(menu, @intFromEnum(cur), 1); // current level in white
    const r = E.menuRun(menu);
    return if (r >= 0 and r < N_TRIBUTE) @enumFromInt(r) else null;
}

/// Sets the tribute level of one province.
fn tribute(p: i32) void {
    var province = data_import.get_province(p);
    const tribute_choice = tributeChoice(M_TRIBUTE, province.get_tribute());
    if (tribute_choice != null) {
        province.set_tribute(tribute_choice.?);
        data_import.write_province(p, province);
    }
}

/// Sets the tribute policy for newly won provinces.
fn tributePolicy() void {
    const t = tributeChoice(M_TRIBUTE_POLICY, @enumFromInt(E.dsU8(ds.TRIBUTE_POLICY))) orelse return;
    E.dsW8(ds.TRIBUTE_POLICY, @intFromEnum(t));
    var p: i32 = 0;
    while (p < C.N_PROVINCES) : (p += 1) {
        var province = data_import.get_province(p);
        if (province.get_province_status() != .free) {
            province.set_tribute(t);
        }
        data_import.write_province(p, province);
    }
}

// ---- Hold Games in a province (root 0x3340) ----

/// Hold Games in a province: four kinds that lower unrest, at a price.
fn provincialGames(p: i32) void {
    const M = M_PROV_GAMES; // "Provincal Games"
    if (E.dsU8(GAMES_COSTS) > E.dsU16(ds.TALENTS)) {
        E.messageBox(E.dsStr(E.dsU16(NO_GAMES_MONEY)));
        return;
    }
    var province = data_import.get_province(p);

    var unrest: i32 = province.unrest;
    E.menuDraw(M, .panel);
    const r = E.menuSelect(ProvincialGames, M);
    if (@intFromEnum(r) > @intFromEnum(ProvincialGames.extravaganza)) return; // Continue / Esc
    E.menuHilite(M, @intFromEnum(r), 0);
    const cost = E.dsU8(GAMES_COSTS + @as(u32, @intFromEnum(r)));
    if (cost > E.dsU16(ds.TALENTS)) {
        E.messageBox(E.dsStr(E.dsU16(NO_GAMES_MONEY)));
        return;
    }
    unrest = switch (r) {
        .bestiarii => unrest - 10,
        .gladiators => @divTrunc(unrest * 3, 4),
        .chariots => @divTrunc(unrest, 2),
        else => @divTrunc(unrest, 4), // extravaganza
    };
    E.dsW16(ds.TALENTS, E.dsU16(ds.TALENTS) -% cost);
    E.messageBox(E.dsStr(E.dsU16(GAMES_STAGED)));

    province.unrest = @intCast(@max(unrest, 1));
    data_import.write_province(p, province);
    E.dsW16(ds.GAMES_HELD, E.dsU16(ds.GAMES_HELD) +% 1);
    if (@as(i8, @bitCast(E.dsU8(ds.GAMES_CHANCE_GOV))) > C.GAMES_CHANCE_MIN)
        E.dsW8(ds.GAMES_CHANCE_GOV, C.GAMES_CHANCE_MIN); // governors ask again later
    if (E.dsU8(ds.GAMES_GOVERNOR) == p) { // this governor's request is met
        E.dsW16(ds.GAMES_WANTED_GOV, 0);
        E.dsW8(ds.GAMES_GOVERNOR, 0);
    }
    rankPanel();
    provInfo(p);
}

// ---- province screen (root 0x6CDC) and Rome (0x738A) ----

/// Build Fleet in province p.
fn buildFleet(p: i32) void {
    E.dsW8(ds.CUR_PROVINCE, @intCast(p));
    E.buildFleet(p);
}

/// A province screen (or Rome's) with its menu, until Exit.
pub fn provinceScreen(p: i32) void {
    const M: u32 = if (p != 0) M_PROVINCE else M_ROME;
    const items: u32 = E.dsU16(M + ds.MENU_ITEMS);
    var redraw = true;
    E.uiWaitRelease();
    drawScreen(p, if (p != 0) provName(p) else text_import.get_fixed_string(sttx.STR_ROME));
    while (!E.intro_vars.g_quit) {
        if (redraw) {
            if (p != 0) { // Build Fleet only on the coast (0x2A05)
                const sea = data_import.get_neighbours(p)[0];
                const coast = sea >= C.FIRST_SEA and sea != C.NONE;
                E.dsW8(items + ds.MITEM_SIZE * @intFromEnum(ProvinceItem.build_fleet) + ds.MITEM_DISABLED, if (coast) 0 else 0xFF);
            }
            E.menuDraw(M, .panel);
            redraw = false;
        }
        const r = E.menuRun(M);
        const item = E.dsStr(E.dsU16(items +% ds.MITEM_SIZE *% @as(u32, @bitCast(r))));
        if (p != 0) {
            switch (@as(ProvinceItem, @enumFromInt(r))) {
                .exit, .cancel => break,
                .province_list => {
                    provinceList();
                    E.menuHilite(M, r, 0);
                    continue;
                },
                .plunder => {
                    plunder(p, M);
                    E.menuHilite(M, r, 0);
                    continue;
                },
                .legions => if (E.legionsMenu(p) != 0) break,
                .tribute => tribute(p),
                .games => provincialGames(p),
                .build_fleet => buildFleet(p),
                _ => _ = notPorted(item),
            }
        } else {
            switch (@as(RomeItem, @enumFromInt(r))) {
                .exit, .cancel => break,
                .province_list => {
                    provinceList();
                    E.menuHilite(M, r, 0);
                    continue;
                },
                .legions => if (E.legionsMenu(p) != 0) break,
                .tribute => tribute(p),
                .games => if (E.romeGames()) drawScreen(0, text_import.get_fixed_string(sttx.STR_ROME)), // 0x3455: race or gladiators
                .build_fleet => buildFleet(p),
                .tribute_policy => tributePolicy(),
                _ => _ = notPorted(item),
            }
        }
        redraw = true;
    }
    E.mapDrawAt(p);
}
