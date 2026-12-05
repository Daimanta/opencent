//! Intro: port of ovl1 0xB6C4 (intro_title) and 0xB9A0/0xBA03 (credits), MCGA path; also the
//! timer slots and the frame pump.

const std = @import("std");
const E = @import("engine.zig");
const ds = @import("ds.zig");
const C = @import("constants.zig");
const sys = @import("sys.zig");
const G = E.gfx_vars;

// ---- timer (root 0x00D7 / 0x0183) and frame pump ----
var s_marks: [16]u32 = @splat(0);
pub var g_quit = false; // the window was closed (or Q confirmed): leave everything

/// Starts timer slot (0-15) now; timerElapsed reads it.
pub fn timerMark(slot: i32) void {
    s_marks[@intCast(slot & 15)] = E.platTicks();
}

/// Ticks (72.8 Hz) since timerMark(slot), capped at 0xFFFF.
pub fn timerElapsed(slot: i32) u16 {
    const d = E.platTicks() -% s_marks[@intCast(slot & 15)];
    return @intCast(@min(d, 0xFFFF));
}

/// Presents the frame and polls input once; returns a key or click (nonzero) so waits can be
/// skipped.
pub fn sysFrame() i32 {
    E.platPresent();
    var k = E.platPollKey();
    if (k < 0) {
        g_quit = true;
        k = 1;
    }
    E.platWait();
    return k;
}

// ---- palette cycling, ovl1 0xB92E / restore 0xB8FF ----
const CYC_RGB = 0x6ABA; // 5 x {u16 r,g,b}
const CYC_DAC = 0x6AD8; // 5 x u16 DAC index (162..166)
const CYC_N = 5;
const CYC_TICKS = 4; // ticks between colour steps

const CREDITS = 0x6A6E; // {u16 role, u16 names} string pointers per page
const CREDITS_INTRO = 0x6A9A; // end of the pages shown after the intro
const CREDITS_LAST = 0x6AB6; // "Beware the ides of March": shown last, after the end summary
const STORY_LINES = 0x6A5C; // 8 string pointers: "THE LEGENDS SAY..."
const STORY_END = 0x6A6C;
const CAPTION = 0x6A6C; // string pointer: "It is 400 years after the Founding..."
const PANEL_X = 0x54; // credits / caption panel
const PANEL_Y = 0x28;
const ROLE_Y = 0x2F;
const TITLE_Y = 0x40;
const STORY_X = 5;
const ROLE_COLOR = 1;
// timings in ticks (72.8 Hz), from the start of the intro unless noted
const T_ROMULUS = 0x1F8; // Romulus and Remus picture alone
const T_STORY_LINE = 0x90; // per story line
const T_STORY_END = 0xA68;
const T_TITLE_END = 0xBD0;
const T_CREDIT = 0x120; // per credits page after the intro
const T_END_CREDIT = 0xD8; // per page after the end summary
const T_LAST_CREDIT = 0x168;
const T_CAPTION = 0x2D0;
var s_cyc_last: u32 = 0; // DS:0x6AE2
var s_cyc_phase: u8 = 0; // DS:0x6AE6

/// Sets DAC entry idx to colour i of the cycle table.
fn setCycleColour(idx: i32, i: u32) void {
    E.gfxSetDac(idx, E.dsU16(CYC_RGB + 6 * i), E.dsU16(CYC_RGB + 6 * i + 2), E.dsU16(CYC_RGB + 6 * i + 4));
}

/// Steps the colour cycle of the intro's sea (5 DAC entries, every few ticks).
fn cyclePalette() void {
    const now = E.platTicks();
    if (!(s_cyc_last +% CYC_TICKS < now)) return;
    s_cyc_phase +%= 1;
    if (s_cyc_phase > CYC_N - 1) s_cyc_phase = 0;
    var i: u32 = 0;
    while (i < CYC_N) : (i += 1) // (the original takes the index modulo 4)
        setCycleColour(E.dsU16(CYC_DAC + 2 * ((s_cyc_phase + i) % 4)), i);
    s_cyc_last = now;
}

/// Puts the cycled DAC entries back to their original colours.
fn restorePalette() void {
    var i: u32 = 0;
    while (i < CYC_N) : (i += 1) setCycleColour(E.dsU16(CYC_DAC + 2 * i), i);
}

/// One intro frame with palette cycling; returns nonzero on a key or click.
fn checkKeyCycle() i32 { // ovl1 0xB8E7
    cyclePalette();
    return sysFrame();
}

// ---- credits page (ovl1 0xBA03) ----

/// Shows one credits page (role and names) for `ticks`; -1 if skipped.
fn creditsPage(entry: u32, ticks: i32) i32 {
    const role = E.dsStr(E.dsU16(entry));
    const names = E.dsStr(E.dsU16(entry + 2));
    var ret: i32 = 0;
    const r = E.textBox(names, E.textWidth(role), 0, E.SCR_CX, E.SCR_CY);
    G.g_text_color = ROLE_COLOR;
    E.textDrawCentered(role, E.SCR_CX, ROLE_Y);
    G.g_text_color = E.COL_BLACK;
    E.textDrawCentered(names, E.SCR_CX, r.y0);
    G.g_color = C.PANEL_COLOR;
    timerMark(1);
    while (timerElapsed(1) < ticks) {
        if (checkKeyCycle() != 0) {
            ret = -1;
            break;
        }
    }
    E.gfxFillRect(r.x0, ROLE_Y, r.x1, r.y1);
    return ret;
}

/// Shows the credits pages after the intro; -1 if the player skipped them.
fn credits() i32 { // ovl1 0xB9A0
    var r: i32 = 0;
    E.panel(PANEL_X, PANEL_Y);
    var e: u32 = CREDITS;
    while (e < CREDITS_INTRO) : (e += 4) {
        r = creditsPage(e, T_CREDIT);
        if (r == -1) break;
    }
    return r;
}

/// The full credits after the end summary, ending with "Beware the ides of March".
pub fn endCredits() void { // ovl1 0xB9D1: after the end summary
    E.panel(PANEL_X, PANEL_Y);
    var e: u32 = CREDITS;
    while (e < CREDITS_LAST) : (e += 4) {
        if (creditsPage(e, T_END_CREDIT) == -1) break;
    }
    _ = creditsPage(CREDITS_LAST, T_LAST_CREDIT);
    restorePalette();
}

// ---- intro (ovl1 0xB6C4) ----

/// Waits until a key or click, or until timer slot 0 reaches `until` ticks.
fn wait0(key: *i32, until: i32) void {
    while (key.* == 0 and timerElapsed(0) < until) key.* = sysFrame();
}

/// The intro: Romulus and Remus, the story, the title and the credits. 0 if the data is missing.
pub fn introRun() bool {
    var init: E.Archive = undefined;
    var romulus: E.PicFile = .{};
    var title: E.PicFile = .{};
    var key: i32 = 0;

    if (!E.arcOpen(&init, "MINIT")) return false;
    _ = E.picLoad(&romulus, &init, "romulus.cbm");
    _ = E.picLoad(&title, &init, "title.cbm");
    if (E.arcLoad(&init, "world.lzw")) |world| { // raw 320x200 8bpp, into the bg buffer
        const m = @min(world.len, G.g_bg.len);
        @memcpy(G.g_bg[0..m], world[0..m]);
        sys.free(world);
    }
    E.arcClose(&init);

    E.musicStop();
    G.g_color = E.COL_BLACK;
    E.gfxFillRect(0, 0, E.SCR_W - 1, E.SCR_H - 1);
    E.gfxDrawPic(&romulus.pic, 0, 0);
    E.picFree(&romulus);
    timerMark(0);
    E.musicPlay(0); // cn1

    wait0(&key, T_ROMULUS);

    if (key == 0) { // story text, 0xB7F0
        var y: i32 = 5;
        G.g_text_color = E.COL_DISABLED;
        var p: u32 = STORY_LINES;
        while (p < STORY_END and !g_quit) : (p += 2) {
            timerMark(1);
            E.textDraw(E.dsStr(E.dsU16(p)), STORY_X, y);
            y += E.fontLineHeight();
            while (key == 0 and timerElapsed(1) < T_STORY_LINE) key = sysFrame();
        }
        wait0(&key, T_STORY_END);
    }
    if (key == 0) { // world + title, 0xB7B8
        E.gfxCopyBg(0, 0, E.SCR_W - 1, E.SCR_H - 1);
        E.gfxDrawPic(&title.pic, 0, TITLE_Y);
        while (key == 0 and timerElapsed(0) < T_TITLE_END) key = checkKeyCycle();
    }
    E.picFree(&title);
    if (key == 0 and !g_quit) { // 0xB876
        E.gfxCopyBg(0, 0, E.SCR_W - 1, E.SCR_H - 1);
        key = credits();
    }
    if (!g_quit) { // caption, 0xB888
        E.panel(PANEL_X, PANEL_Y);
        const s = E.dsStr(E.dsU16(CAPTION));
        const r = E.textBox(s, 0, 0, E.SCR_CX, E.SCR_CY);
        G.g_text_color = E.COL_WHITE;
        E.textDrawCentered(s, E.SCR_CX, r.y0);
        timerMark(0);
        while (timerElapsed(0) < T_CAPTION) {
            if (checkKeyCycle() != 0) break;
        }
    }
    restorePalette();
    E.musicStop();
    return !g_quit;
}
