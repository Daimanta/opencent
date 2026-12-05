//! Foreign provinces: the map message (root 0x722F), and the audience with a foreign leader
//! when a legion enters a province that is not Roman (root 0x5FA6 with 0x6594 setup, 0x7B7A
//! scout report, 0x5B08 text window), including Cleopatra's special audience in Aegyptus.
//! Texts come from `nego`: textX.lzw (offset table + strings, variants
//! separated by '~'), scout.lzw, leaderX.cbm; tables in DGROUP.

const std = @import("std");
const E = @import("engine.zig");
const ds = @import("ds.zig");
const C = @import("constants.zig");
const sys = @import("sys.zig");
const text_import = @import("text.zig");
const data_import = @import("data.zig");
const sttx = @import("translations/static.zig");

const G = E.gfx_vars;

const M_TALK = 0x4080; // three answers, items at DS:0x405C, count DS:0x408E
const TALK_ITEMS = 0x405C;
const N_ANSWERS = 3;
const NO_ANSWER = 0x3D; // answer code: no third answer
// audience tables
const NEED_RANK = 0x4092; // u8 per province: rank and popularity for a friendly start
const NEED_POPULARITY = 0x40AE;
const TRIBUTE_ASKED = 0x40CA; // u8 per province: tribute they want
const ANSWER_TYPE = 0x40E6; // u8 per answer code: AT_x
const ANSWER_LABELS = 0x4028; // string pointer per answer type
const ANSWER_KEYS = 0x404A; // u8 hotkey per answer type
const ANSWER_STEP = 0x4124; // u8 per answer code: column in the reply table
const ANSWERS = 0x42EC; // u16 per province: answer codes, 3 per state
const REPLY_STRIDE = 0x4322; // u8 per province
const REPLIES = 0x455A; // u16 per province: next state table
const OUR_LINES = 0x4C92; // string pointer per answer code
const REVOLT_MSG_1 = 0x4ECE; // string pointers: " attacks the rebels of " ...
const REVOLT_MSG_2 = 0x4ED2;
const WEALTH_WORDS = 0x5F52; // "small", "unremarkable", "immense", "legendary"
const ARMY_WORDS = 0x5F5A; // "insignificant", "ordinary", "strong", "huge"
const COURAGE_WORDS = 0x5F62; // "tendency to panic", ...
const LOVE_X = 0x3C26; // u8 x positions of the love1 animation
const AT_WITHDRAW = 0; // answer types; 14-16 offer tribute
const AT_WAR = 1;
const AT_TRIBUTE_LOW = 14;
// dialogue states
const TALK_HOSTILE = 0;
const TALK_FRIENDLY = 1;
const TALK_ALLIANCE = 2;
const TALK_REFUSED = 3;
const TALK_CLEO_STORY = 0x0F; // Cleopatra's story continues
const TALK_CLEO_END = 0x11; // 0x11-0x13 dismissed, 0x14 continues, 0x15 the night, 0x16 leave
const TALK_CLEO_DISMISSED_END = 0x13;
const TALK_CLEO_GO_ON = 0x14;
const TALK_CLEO_NIGHT = 0x15;
const TALK_CLEO_LEAVE = 0x16;
// layout
const TEXT_X0 = 0x78; // text window (root 0x5B08)
const TEXT_Y0 = 0x56;
const TEXT_X1 = 0x131;
const TEXT_Y1 = 0xBE;
const TEXT_W = 0xBA; // word wrap width
const PROMPT_X = 0xD4; // "Click to continue" in the window
const PROMPT_Y = 0xB7;
const LEADER_X0 = 8; // portrait
const LEADER_Y0 = 0x4F;
const LEADER_X1 = 0x67;
const LEADER_Y1 = 0x90;
const ANSWER_X0 = 8; // answer box: `tab` frames 4-7
const ANSWER_Y0 = 0x97;
const ANSWER_X1 = 0x6B;
const ANSWER_Y1 = 0xC6;
const WINDOW_TABS = 4; // `tab` frames 0-3 frame the text window
const LOVE_BED = 1; // love1 frames: 0 the room, 1 the bed, 2 the candle, 3-15 ...
const LOVE_CANDLE = 2;
const LOVE_BED_X = 0xE0;
const LOVE_FRAMES = 13;
const LOVE_STEPS = 28;
const T_LOVE_FRAME = 14;
const SONG_CLEOPATRA = 8;
const T_PAUSE = 0x48; // ticks
const T_LONG_PAUSE = 0x90;

/// Name of province p.
fn provName(p: i32) []const u8 {
    return tableStr(ds.PROVINCE_NAMES, @intCast(p));
}
/// u16 string pointer number i of a table at DS:table.
fn tableStr(table: u32, i: u32) []const u8 {
    return E.dsStr(E.dsU16(table + 2 * i));
}
/// The fleets of the enemy that came from province q disappear (root 0x541D).
fn removeHomeFleets(q: i32) void {
    var f: i32 = C.FIRST_ENEMY_FLEET;
    while (f < C.N_FLEETS) : (f += 1) {
        var fleet = data_import.get_fleet(f);
        if (fleet.home == q) {
            fleet.set_status(.none);
            data_import.write_fleet(f, fleet);
        }
    }
}

// ---- the foreign province on the map (root 0x722F) ----

/// Clicking a non-Roman province or sea: names the enemy army or fleet there.
pub fn foreignProvince(p: i32) void {
    var b: E.Text(160) = .{};
    var e: i32 = 0;
    while (e < C.N_LAND_ENEMIES) : (e += 1) {
        const enemy = data_import.get_enemy(e);
        if (enemy.active != 0 and enemy.location == p) break;
    }
    if (e < C.N_LAND_ENEMIES) {
        const enemy = data_import.get_enemy(e);
        _ = b.append(text_import.get_fixed_string(sttx.STR_MARAUDING_ARMY_OF)).append(provName(enemy.home)).append(text_import.get_fixed_string(sttx.STR_IN));
    } else if (p >= C.FIRST_SEA) {
        var f: i32 = C.FIRST_ENEMY_FLEET;
        while (f < C.N_FLEETS) : (f += 1) {
            const fleet = data_import.get_fleet(f);
            if (fleet.get_status() != .none and fleet.sea == p) {
                _ = b.append(tableStr(ds.FLEET_NAMES, @intCast(f))).append(text_import.get_fixed_string(sttx.STR_IN_2));
                break;
            }
        }
    }
    E.messageBox(b.append(provName(p)).z());
}

// ---- small helpers ----

/// Waits a number of ticks; a click or key ends it early.
fn delay(ticks: i32) void { // root 0x0143
    E.timerMark(1);
    while (E.timerElapsed(1) < ticks and !E.intro_vars.g_quit) {
        if (E.uiPoll()) break;
    }
}

/// Shows "Click to continue" in the audience window, waits, and erases it.
fn prompt() void { // root 0x7CDD
    G.g_text_color = E.COL_PROMPT;
    E.textDrawCentered(E.dsStr(E.dsU16(ds.CONTINUE_PROMPT)), PROMPT_X, PROMPT_Y);
    E.uiWaitClick();
    G.g_text_color = C.ERASE_COLOR;
    E.textDrawCentered(E.dsStr(E.dsU16(ds.CONTINUE_PROMPT)), PROMPT_X, PROMPT_Y);
}

/// Copies a rectangle within a buffer (used to scroll the text window).
fn copyRect(buf: [*]u8, x0: i32, y0: i32, x1: i32, y1: i32, dx: i32, dy: i32) void { // root 0x953A
    const w: usize = @intCast(x1 - x0 + 1);
    var y = y0;
    while (y <= y1) : (y += 1) {
        const dst: usize = @intCast((dy + y - y0) * E.SCR_W + dx);
        const src: usize = @intCast(y * E.SCR_W + x0);
        if (dst < src) {
            std.mem.copyForwards(u8, buf[dst..][0..w], buf[src..][0..w]);
        } else std.mem.copyBackwards(u8, buf[dst..][0..w], buf[src..][0..w]);
    }
}

/// Draws a two-pixel drop shadow along the bottom and right of a rectangle.
fn shadow(x0: i32, y0: i32, x1: i32, y1: i32) void { // root 0x32E0
    G.g_color = E.COL_BLACK;
    E.gfxHline(x0 + 1, y1 + 1, x1 + 1);
    E.gfxLine(x1 + 1, y0 + 1, x1 + 1, y1 + 1);
    G.g_color = E.COL_GREY;
    E.gfxHline(x0 + 2, y1 + 2, x1 + 2);
    E.gfxLine(x1 + 2, y0 + 2, x1 + 2, y1 + 2);
}

// The text window (0x78..0x131, 0x56..0xBE), word wrapped, scrolling (root 0x5B08).
var s_ty: i32 = 0; // DS:0xC1D8

const LINE_SIZE = 80;

/// Writes text into the audience window with word wrap and scrolling, optionally in quotes.
fn say(text: []const u8, color: i32, quote: u8) void {
    var all: E.Text(330) = .{};
    const t = text;
    if (quote != 0) {
        all.ch(quote);
        _ = all.append(t[0..@min(t.len, 254)]);
        all.ch(quote);
    } else _ = all.append(t[0..@min(t.len, 255)]);
    var line: [LINE_SIZE:0]u8 = @splat(0);
    var len: usize = 0;
    const lh = @as(i32, E.dsU8(ds.FONT_HEIGHT)) + E.dsU8(ds.FONT_LEADING) - 1;
    var w: i32 = 0;
    G.g_text_color = @truncate(@as(u32, @bitCast(color)));
    var words = std.mem.tokenizeScalar(u8, all.buf[0..all.len], ' ');
    while (true) {
        const word = words.next();
        var tok: [330:0]u8 = undefined;
        if (word) |wd| {
            @memcpy(tok[0..wd.len], wd);
            tok[wd.len] = 0;
        }
        if (word == null or E.textWidth(&tok) + w > TEXT_W) {
            if (s_ty + lh > TEXT_Y1) { // scroll up one line
                copyRect(G.g_dst, TEXT_X0, TEXT_Y0 + lh, TEXT_X1, TEXT_Y1, TEXT_X0, TEXT_Y0);
                s_ty -= lh;
                G.g_color = C.PANEL_COLOR;
                E.gfxFillRect(TEXT_X0, s_ty, TEXT_X1, s_ty + lh);
            }
            E.textDraw(&line, TEXT_X0, s_ty);
            s_ty += lh;
            len = 0;
            line[0] = 0;
            if (word == null) break;
        }
        const wd = word.?;
        const n = @min(wd.len, LINE_SIZE - len - 2); // strncat(line, tok, sizeof line - strlen - 2)
        @memcpy(line[len..][0..n], wd[0..n]);
        len += n;
        line[len] = ' ';
        len += 1;
        line[len] = 0;
        w = E.textWidth(&line);
    }
}

/// Writes n blank lines into the audience window.
fn blank(n: i32) void { // root 0x5AE6
    var k: i32 = 0;
    while (k < n) : (k += 1) say(text_import.get_fixed_string(sttx.STR_EMPTY), E.COL_BLACK, 0);
}

/// A dialogue file: u16 offsets, string n runs to offset n+1 (root 0x04B8).
const Texts = struct { b: ?[]u8 = null };

/// Gets string n of a dialogue file (text<letter>.lzw) into out.
fn textGet(t: *const Texts, n: i32, out: []u8) void {
    out[0] = 0;
    const b = t.b orelse return;
    const k: usize = @intCast(n);
    if (2 * k + 4 > b.len) return;
    const a: usize = @as(usize, b[2 * k]) | @as(usize, b[2 * k + 1]) << 8;
    const e: usize = @as(usize, b[2 * k + 2]) | @as(usize, b[2 * k + 3]) << 8;
    if (a > b.len or e > b.len or e < a) return;
    const len = @min(e - a, out.len - 1);
    @memcpy(out[0..len], b[a..][0..len]);
    out[len] = 0;
}

/// Picks one of the '~'-separated versions of a dialogue line at random.
fn variant(str: []const u8) []const u8 { // root 0x6525: one of up to 3 versions
    const r = E.rng(3) + 1;
    var s = str;
    var cur = s;
    var i: i32 = 0;
    while (i < r) : (i += 1) {
        cur = s;
        if (std.mem.indexOfScalar(u8, s, '~')) |t| {
            cur = s[0..t];
            s = s[t + 1 ..];
        }
    }
    return cur;
}

// ---- the scout's report (root 0x7B7A) ----

/// The scout's report on a province: wealth, army and courage, then the leader's greeting.
fn scoutReport(p: i32, a: *const E.Archive) void {
    s_ty = TEXT_Y0;
    var t: Texts = .{};
    t.b = E.arcLoad(a, "scout.lzw");
    if (t.b == null) return;
    defer sys.free(t.b);
    var s: [300]u8 = undefined;
    textGet(&t, p, &s);
    say(@ptrCast(&s), 0, 0);
    blank(1);
    const province = data_import.get_province(p);
    const army = (3 * @as(u32, province.native_cavalry) + province.native_infantry) / 2500;
    var b: E.Text(400) = .{};
    _ = b.append(text_import.get_fixed_string(sttx.STR_THE_WEALTH_OF)).append(provName(p)).append(text_import.get_fixed_string(sttx.STR_IS))
        .append(tableStr(WEALTH_WORDS, @min(province.treasure / 40, 3)))
        .append(text_import.get_fixed_string(sttx.STR_THE_ARMY_IS)).append(tableStr(ARMY_WORDS, @min(army, 3))).append(text_import.get_fixed_string(sttx.STR_AND_THE_SOLDIERS_ARE_KNOWN))
        .append(tableStr(COURAGE_WORDS, province.courage / C.LEVEL_STEP));
    say(b.z(), 0, 0); // "The wealth of X is ..., the army is ..."
    prompt();
    blank(2);
    var g: E.Text(400) = .{};
    _ = g.append(tableStr(ds.LEADER_NAMES, @intCast(p))).append(text_import.get_fixed_string(sttx.STR_THE_LEADER_OF)).append(provName(p)).append(text_import.get_fixed_string(sttx.STR_OFFERS_A_GREETING));
    say(g.z(), 0, 0); // "Hannibal, the leader of Carthago, offers a greeting:"
}

// ---- the audience screen (root 0x6594) ----
var s_tab: E.SpriteSet = .{};
var s_love1: E.SpriteSet = .{};
var s_love2: E.SpriteSet = .{};

/// Draws the separator line between the scene and the screen below.
fn separator() void { // root 0x71DF
    G.g_color = E.COL_BLACK;
    E.gfxHline(1, E.SCENE_H - 2, E.SCR_W - 1);
    G.g_color = E.COL_GREY;
    E.gfxHline(2, E.SCENE_H - 1, E.SCR_W - 1);
    G.g_color = C.SCREEN_FILL;
    E.gfxPutPixel(0, E.SCENE_H - 2);
    E.gfxPutPixel(0, E.SCENE_H - 1);
    E.gfxPutPixel(1, E.SCENE_H - 1);
}

/// A file name of the nego archive with the province letter ('@' + p): "leaderB.cbm".
fn provFile(buf: *E.Text(16), base: []const u8, p: i32, ext: []const u8) []const u8 {
    _ = buf.append(base);
    buf.ch('@' +% @as(u8, @truncate(@as(u32, @bitCast(p)))));
    return buf.append(ext).z();
}

/// Prepares an audience with province p's leader: scenery, portrait, frames; loads the
/// dialogue texts.
fn audienceOpen(p: i32, t: *Texts) bool {
    var a: E.Archive = undefined;
    if (!E.arcOpen(&a, "MNEGO")) return false;
    E.gfxTargetBg();
    G.g_color = C.SCREEN_FILL;
    E.gfxFillRect(0, E.SCENE_H, E.SCR_W - 1, E.SCR_H - 1);
    E.provinceScene(p); // 0x70DE, draws offscreen
    copyRect(&G.g_bg, 0x9F, 0, 0xFE, E.SCENE_H, LEADER_X0 + 1, LEADER_Y0 + 1); // scenery behind the leader
    var leader: E.Text(16) = .{};
    var pf: E.PicFile = undefined;
    if (E.picLoad(&pf, &a, provFile(&leader, "leader", p, ".cbm"))) {
        E.gfxDrawPic(&pf.pic, LEADER_X0, LEADER_Y0);
        E.picFree(&pf);
    }
    var text: E.Text(16) = .{};
    t.b = E.arcLoad(&a, provFile(&text, "text", p, ".lzw"));
    if (p == C.AEGYPTUS) {
        _ = E.spritesLoad(&s_love1, &a, "love1");
        _ = E.spritesLoad(&s_love2, &a, "love2");
    }
    _ = E.spritesLoad(&s_tab, &a, "tab");
    E.gfxTargetScreen();
    E.gfxCopyBg(0, 0, E.SCR_W - 1, E.SCENE_H - 1);
    G.g_color = C.SCREEN_FILL;
    E.gfxFillRect(0, E.SCENE_H, E.SCR_W - 1, E.SCR_H - 1);
    separator();
    G.g_text_color = E.COL_BLACK;
    E.textDrawCentered(provName(p), E.SCR_W / 2, E.SCENE_H);
    G.g_color = C.PANEL_COLOR;
    E.gfxFillRect(0x75, 0x52, 0x133, 0xC0); // text window
    var k: i32 = 0;
    while (k < WINDOW_TABS and k < s_tab.count()) : (k += 1) E.gfxDrawPic(&s_tab.frames[@intCast(k)], 0x71, 0x4F);
    scoutReport(p, &a);
    E.gfxCopyBg(LEADER_X0, LEADER_Y0, LEADER_X1, LEADER_Y1);
    shadow(LEADER_X0, LEADER_Y0, LEADER_X1, LEADER_Y1);
    E.arcClose(&a);
    return true;
}

/// Frees the audience sprites.
fn audienceClose() void {
    E.spritesFree(&s_tab);
    E.spritesFree(&s_love1);
    E.spritesFree(&s_love2);
}

/// Draws frame k of a love-scene sprite set at (x, y) (nothing if it is missing).
fn drawLove(s: *const E.SpriteSet, k: i32, x: i32, y: i32) void {
    if (k < s.count()) E.gfxDrawPic(&s.frames[@intCast(k)], x, y);
}

// ---- Cleopatra ----

/// One step of Cleopatra's love scene animation.
fn loveStep(k: u32) void { // root 0x490F
    const x: i32 = E.dsU8(LOVE_X + k);
    if (x != 0) {
        E.gfxTargetBg();
        drawLove(&s_love1, LOVE_BED, LOVE_BED_X, 0);
        drawLove(&s_love1, LOVE_CANDLE, x, 0);
        E.gfxTargetScreen();
        E.gfxCopyBg(LOVE_BED_X, 0, E.SCR_W - 1, E.SCENE_H - 2);
    }
    while (E.timerElapsed(0) < T_LOVE_FRAME and !E.intro_vars.g_quit) _ = E.sysFrame();
}

/// Cleopatra's love scene animation.
fn loveScene() void { // root 0x4872
    if (s_love1.count() == 0) return;
    E.gfxTargetBg();
    drawLove(&s_love1, 0, 0, 0);
    drawLove(&s_love1, LOVE_BED, LOVE_BED_X, 0);
    drawLove(&s_love1, LOVE_CANDLE, E.dsU8(LOVE_X), 0);
    E.gfxTargetScreen();
    E.gfxCopyBg(0, 0, E.SCR_W - 1, E.SCENE_H - 2);
    delay(T_PAUSE);
    var k: u32 = 0;
    while (k < LOVE_FRAMES) : (k += 1) {
        E.timerMark(0);
        drawLove(&s_love1, @intCast(3 + k), 0x55, 3);
        loveStep(k);
    }
    while (k < LOVE_STEPS) : (k += 1) {
        E.timerMark(0);
        loveStep(k);
    }
}

/// Cleopatra's story after the alliance (song, her portrait, the text pages).
fn cleopatraIntro() void { // 0x62E6
    blank(1);
    prompt();
    E.musicPlay(SONG_CLEOPATRA);
    drawLove(&s_love2, 2, 0, 0);
    G.g_color = C.SCREEN_FILL;
    E.gfxFillRect(ANSWER_X0, ANSWER_Y0, ANSWER_X1, ANSWER_Y1);
    say(text_import.get_fixed_string(sttx.STR_CLEOPATRA_ENTERTAINS_THE), E.COL_BLACK, 0);
    blank(1);
    say(text_import.get_fixed_string(sttx.STR_INFATUATED_WITH_THE), E.COL_BLACK, 0);
    blank(1);
    prompt();
    drawLove(&s_love2, 1, 0, 0);
    drawLove(&s_love2, 0, LEADER_X0, LEADER_Y0);
}

/// The night with Cleopatra; she blinks now and then until a click.
fn cleopatraNight() void { // 0x63D4
    blank(2);
    G.g_color = C.SCREEN_FILL;
    E.gfxFillRect(ANSWER_X0, ANSWER_Y0, ANSWER_X1, ANSWER_Y1);
    loveScene();
    delay(T_LONG_PAUSE);
    G.g_color = C.SCREEN_FILL;
    E.gfxFillRect(LEADER_X0, LEADER_Y0, LEADER_X1 + 2, LEADER_Y1 + 2); // portrait and its shadow
    drawLove(&s_love2, 2, 0, 0);
    G.g_text_color = E.COL_PROMPT;
    E.textDrawCentered(E.dsStr(E.dsU16(ds.CONTINUE_PROMPT)), PROMPT_X, PROMPT_Y + 1);
    E.gfxSaveRect(0, 0, E.SCR_W - 1, E.SCR_H - 1);
    E.uiWaitRelease();
    E.timerMark(0);
    while (!E.intro_vars.g_quit and !E.uiPoll()) { // she blinks now and then
        if (E.timerElapsed(0) <= T_PAUSE) continue;
        E.timerMark(0);
        if (E.rng(12) < 2) { // root 0x656F
            drawLove(&s_love2, 3, 0, 0);
            delay(9);
            E.gfxCopyBg(0, 0, E.SCR_W - 1, E.SCENE_H - 2);
        }
    }
}

// ---- entering a foreign province (root 0x5FA6): 1 = the legion may enter ----

/// A province has been won (r != 0): it becomes Occupied, with the general tribute policy.
fn conquered(q: i32, r: i32) bool {
    if (r != 0) {
        var province = data_import.get_province(q);
        province.status = @intFromEnum(C.ProvinceStatus.occupied);
        province.years = 0;
        province.tribute = E.dsU8(ds.TRIBUTE_POLICY);
        data_import.write_province(q, province);
    }
    return r != 0;
}

/// Says dialogue line `st` of the leader (one of its variants), in quotes.
fn leaderSays(t: *const Texts, st: i32) void {
    var s: [400:0]u8 = undefined;
    textGet(t, st, &s);
    say(variant(std.mem.sliceTo(&s, 0)), E.COL_WHITE, '"');
}

/// Sets up the answer menu for dialogue state st; returns the answer codes.
fn answersMenu(answers: u32, st: i32) [N_ANSWERS]u8 {
    var code: [N_ANSWERS]u8 = undefined;
    E.dsW8(M_TALK + ds.MENU_COUNT, N_ANSWERS);
    for (&code, 0..) |*cd, k| {
        cd.* = E.dsU8(answers + N_ANSWERS * @as(u32, @intCast(st)) + @as(u32, @intCast(k)));
        if (cd.* == NO_ANSWER) E.dsW8(M_TALK + ds.MENU_COUNT, N_ANSWERS - 1);
        const ty: u32 = E.dsU8(ANSWER_TYPE + @as(u32, cd.*));
        const item = TALK_ITEMS + ds.MITEM_SIZE * @as(u32, @intCast(k));
        E.dsW16(item + ds.MITEM_TEXT, E.dsU16(ANSWER_LABELS + 2 * ty));
        E.dsW8(item + ds.MITEM_KEY, E.dsU8(ANSWER_KEYS + ty));
    }
    E.gfxTargetBg(); // the answer tabs
    G.g_color = C.PANEL_COLOR;
    E.gfxFillRect(0x0A, 0x97, 0x67, 0xC5);
    var k: i32 = WINDOW_TABS;
    while (k < 2 * WINDOW_TABS and k < s_tab.count()) : (k += 1)
        E.gfxDrawPic(&s_tab.frames[@intCast(k)], E.dsS16(M_TALK + ds.MENU_X0), E.dsS16(M_TALK + ds.MENU_Y0));
    E.menuDraw(M_TALK, .plain);
    E.gfxTargetScreen();
    E.gfxCopyBg(8, 0x97, 0x6E, 0xC6);
    return code;
}

/// A legion enters non-Roman province q: battle if in revolt, else an audience. 1 = province
/// won.
pub fn provinceEnter(i: i32, q: i32) bool {
    E.uiWaitRelease();
    var province = data_import.get_province(q);
    const legion = data_import.get_legion(i);
    if (province.revolt != 0) { // in revolt: straight to battle
        var b: E.Text(256) = .{};
        _ = b.append(E.roman(legion.number)).append(legion.get_name())
            .append(E.dsStr(E.dsU16(REVOLT_MSG_1))).append(provName(q)).append(E.dsStr(E.dsU16(REVOLT_MSG_2)));
        E.messageBox(b.z());
        const r = conquered(q, E.battleLand(q, i, C.REBELS));
        if (r) removeHomeFleets(q);
        return r;
    }
    var t: Texts = .{};
    if (!audienceOpen(q, &t)) return false;
    const uq: u32 = @intCast(q);
    var st: i32 = TALK_HOSTILE;
    var result = false;
    var done = false;
    var level: i32 = E.dsU8(ds.POPULARITY) / 34;
    const stride: i32 = E.dsU8(REPLY_STRIDE + uq);
    var weak: i32 = 0;
    const answers: u32 = E.dsU16(ANSWERS + 2 * uq);
    const replies: u32 = E.dsU16(REPLIES + 2 * uq);
    if (province.unrest > 75 and level != 0) level -= 1; // restless people trust Rome less
    const ours = @as(u32, legion.infantry) + legion.cavalry;
    const theirs = @as(u32, province.native_infantry) + province.native_cavalry;
    if (ours < theirs) weak = stride; // our legion is the weaker army
    if (E.dsU8(NEED_RANK + uq) <= E.dsU8(ds.RANK) and E.dsU8(NEED_POPULARITY + uq) <= E.dsU8(ds.POPULARITY)) st = TALK_FRIENDLY;
    while (!done and !E.intro_vars.g_quit) {
        leaderSays(&t, st); // the leader speaks
        const code = answersMenu(answers, st);
        var r: i32 = E.menuRun(M_TALK);
        while (r == E.MENU_CANCEL and !E.intro_vars.g_quit) r = E.menuRun(M_TALK);
        if (E.intro_vars.g_quit) break;
        const cd: u32 = code[@intCast(r)];
        const ty: i32 = E.dsU8(ANSWER_TYPE + cd);
        say(tableStr(OUR_LINES, cd), E.COL_ROMAN, '"'); // what we answer
        if (ty <= AT_WAR) {
            if (ty == AT_WITHDRAW) {
                delay(T_PAUSE);
            } else result = conquered(q, E.battleLand(q, i, C.REBELS));
            break;
        }
        delay(T_PAUSE);
        if (ty >= AT_TRIBUTE_LOW) { // Low / Medium / High
            st = if (E.dsU8(TRIBUTE_ASKED + uq) > ty - AT_TRIBUTE_LOW) TALK_ALLIANCE else TALK_REFUSED;
        } else {
            const step: u8 = @truncate(@as(u32, E.dsU8(ANSWER_STEP + cd)) +% @as(u32, @bitCast(weak)));
            st = E.dsU8(replies +% @as(u32, @bitCast(stride * level * 2)) +% step);
        }
        if (st == TALK_ALLIANCE) {
            const offered: C.Tribute = @enumFromInt(r + 1);
            province.tribute = @intFromEnum(offered);
            province.tribute_max = @intFromEnum(offered);
            province.status = @intFromEnum(C.ProvinceStatus.ally);
            E.dsW16(ds.ALLIES, E.dsU16(ds.ALLIES) +% 1);
            province.years = 0;
            const mp = @as(u32, province.manpower) + province.native_cavalry + province.native_infantry; // their army joins
            const pop: u32 = province.population;
            province.manpower = @truncate(@min(mp, pop));
            data_import.write_province(q, province);
            leaderSays(&t, TALK_ALLIANCE);
            if (q != C.AEGYPTUS) {
                blank(1);
                prompt();
                result = true;
                break;
            }
            cleopatraIntro();
            st = TALK_CLEO_STORY;
        }
        if (q == C.AEGYPTUS and st >= TALK_CLEO_END and st != TALK_CLEO_GO_ON) { // the end of Cleopatra's audience
            if (st <= TALK_CLEO_DISMISSED_END) {
                leaderSays(&t, st);
                blank(1);
                delay(T_LONG_PAUSE);
                say(text_import.get_fixed_string(sttx.STR_CLEOPATRA_CALLS_THE_GUARDS), E.COL_BLACK, 0);
                prompt();
            } else if (st == TALK_CLEO_NIGHT) cleopatraNight();
            if (st <= TALK_CLEO_LEAVE) {
                result = true;
                E.musicStop();
                done = true;
            }
        }
    }
    sys.free(t.b);
    audienceClose();
    if (result) removeHomeFleets(q);
    return result;
}
