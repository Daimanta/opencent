//! User interface: mouse cursor, input, menus, message boxes, line editor, save/load/new game
//! and the "Game Control Menu". Menu structures live in DGROUP exactly as in the
//! original (some are filled in at runtime, like there).
//!
//! The texts of the menus are in menu_texts.zig (ids of translations/static.zig) or are set at
//! run time with menuSetText; the string pointers in the structs are not used.
//!
//! Menu struct (18 bytes): i16 x0,y0,x1,y1; u16 text colour; u16 items; u16 title;
//!                         u8 count; u8 group-marker flag; u16 mode (-1 markers+title)
//! Item (12 bytes):        u16 text; u8 hotkey; u8 disabled; i16 x0,y0,x1,y1 (relative)

const std = @import("std");
const E = @import("engine.zig");
const ds = @import("ds.zig");
const game = &@import("globals.zig").globals.game;
const C = @import("constants.zig");
const sys = @import("sys.zig");
const text_import = @import("text.zig");
const sttx = @import("translations/static.zig");
const menu_texts = @import("menu_texts.zig");
const G = E.gfx_vars;

const version = @import("build_options").version;
const about_message = "OpenCent\n\nCopyright © 2026 Léon van der Kaap.\nGPLv3 Licensed\n\nVersion ";

var s_init: E.SpriteSet = .{}; // `init` set: frame 0 cursor, 1 menu bullet, ...
var s_init2: E.SpriteSet = .{}; // `init2` set: morale faces (DS:0xC28A)
var s_menu: E.SpriteSet = .{}; // `xmenu` set: panel border (DS:0xC0F6)
var s_mx: i32 = E.SCR_W / 2;
var s_my: i32 = E.SCR_H / 2;
var s_maxx: i32 = E.SCR_W - 1;
var s_maxy: i32 = E.SCR_H - 1;
pub var g_key: i32 = 0; // DS:0xC07F

/// Frame k of a sprite set, or null.
fn frameOf(s: *const E.SpriteSet, k: i32) ?*const E.Pic {
    return if (k >= 0 and k < s.count()) &s.frames[@intCast(k)] else null;
}
/// Frame k of the `init` sprite set, or null.
pub fn uiSprite(k: i32) ?*const E.Pic {
    return frameOf(&s_init, k);
}
/// Frame k of the `init2` sprite set (morale faces), or null.
pub fn uiSprite2(k: i32) ?*const E.Pic {
    return frameOf(&s_init2, k);
}

/// Loads the `init` and `init2` sprite sets (cursor, markers, units, faces); false on failure.
pub fn uiInit() bool {
    var a: E.Archive = undefined;
    var ok = false;
    if (E.arcOpen(&a, "MINIT")) {
        ok = E.spritesLoad(&s_init, &a, "INIT");
        _ = E.spritesLoad(&s_init2, &a, "INIT2");
        E.arcClose(&a);
    }
    if (E.arcOpen(&a, "CENT")) { // ovl1 0xB27F
        _ = E.spritesLoad(&s_menu, &a, "MMENU");
        E.arcClose(&a);
    }
    return ok;
}

/// Draws the decorated panel (fill plus the four border sprites) at (x, y).
pub fn panel(x: i32, y: i32) void { // root 0x30E4
    G.g_color = C.PANEL_COLOR;
    E.gfxFillRect(x + 4, y + 3, x + E.PANEL_W - 4, y + E.PANEL_H - 3); // inside the border sprites
    var i: i32 = 0;
    while (i < 4 and i < s_menu.count()) : (i += 1) E.gfxDrawPic(&s_menu.frames[@intCast(i)], x, y);
}

/// Limits the mouse pointer to (0..maxx, 0..maxy).
pub fn uiMouseRange(maxx: i32, maxy: i32) void {
    s_maxx = maxx;
    s_maxy = maxy;
}
/// Current mouse position.
pub fn uiMousePos(x: *i32, y: *i32) void {
    x.* = s_mx;
    y.* = s_my;
}

// ---- software cursor with save-under (root 0x1CCC / 0x1D17) ----
const CURSOR_MAX = 32; // largest cursor saved under
var s_under: [CURSOR_MAX * CURSOR_MAX]u8 = @splat(0);
var s_ux: i32 = 0;
var s_uy: i32 = 0;
var s_uw: i32 = 0;
var s_uh: i32 = 0;

/// Whether (x, y) is on the screen.
fn onScreen(x: i32, y: i32) bool {
    return x >= 0 and y >= 0 and x < E.SCR_W and y < E.SCR_H;
}

/// Draws the mouse cursor, saving what is underneath.
fn cursorShow() void {
    const cur = uiSprite(0) orelse return;
    s_ux = s_mx - cur.x;
    s_uy = s_my - cur.y;
    s_uw = @min(cur.w, CURSOR_MAX);
    s_uh = @min(cur.h, CURSOR_MAX);
    var r: i32 = 0;
    while (r < s_uh) : (r += 1) {
        var k: i32 = 0;
        while (k < s_uw) : (k += 1) {
            const x = s_ux + k;
            const y = s_uy + r;
            s_under[@intCast(r * CURSOR_MAX + k)] = if (onScreen(x, y)) G.g_fb[@intCast(y * E.SCR_W + x)] else 0;
        }
    }
    const d = G.g_dst;
    G.g_dst = &G.g_fb;
    E.gfxDrawPic(cur, s_mx, s_my);
    G.g_dst = d;
}

/// Removes the mouse cursor (restores the saved pixels).
fn cursorHide() void {
    var r: i32 = 0;
    while (r < s_uh) : (r += 1) {
        var k: i32 = 0;
        while (k < s_uw) : (k += 1) {
            const x = s_ux + k;
            const y = s_uy + r;
            if (onScreen(x, y)) G.g_fb[@intCast(y * E.SCR_W + x)] = s_under[@intCast(r * CURSOR_MAX + k)];
        }
    }
    s_uw = 0;
    s_uh = 0;
}

/// One frame with the cursor visible; returns key (0 none) and button bits.
fn frame(buttons: ?*i32) i32 {
    var mx: i32 = 0;
    var my: i32 = 0;
    const b = E.platMouse(&mx, &my);
    s_mx = @min(mx, s_maxx);
    s_my = @min(my, s_maxy);
    cursorShow();
    const k = E.sysFrame();
    cursorHide();
    if (buttons) |p| p.* = b;
    if (E.intro_vars.g_quit) return E.KEY_ESC;
    return k;
}

/// Waits until all mouse buttons are released.
pub fn uiWaitRelease() void { // root 0x35D9
    var b: i32 = 1;
    while (b != 0 and !E.intro_vars.g_quit) _ = frame(&b);
}

/// True if a key is pressed or a mouse button is down (non-blocking).
pub fn uiPoll() bool {
    var b: i32 = 0;
    const k = frame(&b);
    return b != 0 or k > 0;
}

/// Waits for a key (in g_key) or a left or right click (position in the mouse globals).
pub fn uiGetInput() E.Input { // root 0x3599: 0 key, 1 left, 2 right
    while (true) {
        var b: i32 = 0;
        const k = frame(&b);
        if (b != 0) {
            g_key = 0;
            return if (b & 1 != 0) .left else .right;
        }
        if (k > 0) {
            g_key = k & 0xFF;
            return .key;
        }
    }
}

/// Waits for a full click or key press.
pub fn uiWaitClick() void { // root 0x35F7
    uiWaitRelease();
    _ = uiGetInput();
    uiWaitRelease();
}

/// One input frame for other modules (cursor drawn); returns key, sets button bits.
pub fn uiFrame(buttons: ?*i32) i32 {
    return frame(buttons);
}

const M_YES_NO = 0x3E5A; // yes/no menu, rect filled in by yesNo
const YES_NO_ITEMS = 0x3E42; // "Yes" Y, "No" N
const YES_NO_MIN_W = 0x4A;

// ---- menus ----

/// Writes an int as a DGROUP u16 (two's complement, like the original's 16-bit stores).
fn w16(addr: u32, v: i32) void {
    E.dsW16(addr, @truncate(@as(u32, @bitCast(v))));
}

/// The item number of a menu's title for menuSetText.
pub const MENU_TITLE_TEXT = -1;
const MAX_TEXT = 64; // longest text set at run time
const MAX_TEXTS = 32; // texts set at run time at once

/// A text set at run time: item i (or the title) of the menu at DS:m.
const SetText = struct { m: u32, i: i32, len: usize, buf: [MAX_TEXT]u8 };
var s_texts: [MAX_TEXTS]SetText = undefined;
var s_n_texts: usize = 0;

/// Sets the text of item i (or MENU_TITLE_TEXT) of the menu at DS:m, replacing its text in
/// menu_texts.zig. The text is copied (and cut at MAX_TEXT bytes).
pub fn menuSetText(m: u32, i: i32, t: []const u8) void {
    const slot = for (s_texts[0..s_n_texts]) |*s| {
        if (s.m == m and s.i == i) break s;
    } else blk: {
        std.debug.assert(s_n_texts < MAX_TEXTS);
        s_n_texts += 1;
        break :blk &s_texts[s_n_texts - 1];
    };
    slot.m = m;
    slot.i = i;
    slot.len = @min(t.len, MAX_TEXT);
    @memcpy(slot.buf[0..slot.len], t[0..slot.len]);
}

/// The text of item i (or MENU_TITLE_TEXT) of the menu at DS:m.
pub fn menuText(m: u32, i: i32) []const u8 {
    for (s_texts[0..s_n_texts]) |*s| if (s.m == m and s.i == i) return s.buf[0..s.len];
    const t = menu_texts.find(m) orelse return "";
    const id = if (i == MENU_TITLE_TEXT) t.title else if (i >= 0 and i < t.items.len) t.items[@intCast(i)] else null;
    return if (id) |d| text_import.get_fixed_string(d) else "";
}

/// Accessors of a menu struct at DS:m and of its items.
const Menu = struct {
    m: u32,
    fn x0(s: Menu) i32 {
        return E.dsS16(s.m + ds.MENU_X0);
    }
    fn y0(s: Menu) i32 {
        return E.dsS16(s.m + ds.MENU_Y0);
    }
    fn x1(s: Menu) i32 {
        return E.dsS16(s.m + ds.MENU_X1);
    }
    fn y1(s: Menu) i32 {
        return E.dsS16(s.m + ds.MENU_Y1);
    }
    fn color(s: Menu) i32 {
        return E.dsU16(s.m + ds.MENU_COLOR);
    }
    fn title(s: Menu) []const u8 {
        return menuText(s.m, MENU_TITLE_TEXT);
    }
    fn n(s: Menu) i32 {
        return E.dsU8(s.m + ds.MENU_COUNT);
    }
    fn group(s: Menu) bool {
        return E.dsU8(s.m + ds.MENU_GROUP) != 0;
    }
    fn mode(s: Menu) u32 {
        return E.dsU16(s.m + ds.MENU_MODE);
    }
    /// Address of item i.
    fn item(s: Menu, i: i32) u32 {
        return @as(u32, E.dsU16(s.m + ds.MENU_ITEMS)) +% ds.MITEM_SIZE *% @as(u32, @bitCast(i));
    }
    fn ix0(s: Menu, i: i32) i32 {
        return E.dsS16(s.item(i) +% ds.MITEM_X0);
    }
    fn iy0(s: Menu, i: i32) i32 {
        return E.dsS16(s.item(i) +% ds.MITEM_Y0);
    }
    fn ix1(s: Menu, i: i32) i32 {
        return E.dsS16(s.item(i) +% ds.MITEM_X1);
    }
    fn iy1(s: Menu, i: i32) i32 {
        return E.dsS16(s.item(i) +% ds.MITEM_Y1);
    }
    fn itext(s: Menu, i: i32) []const u8 {
        return menuText(s.m, i);
    }
    /// Text colour of item i (grey when disabled).
    fn icolor(s: Menu, i: i32) i32 {
        return if (E.dsU8(s.item(i) +% ds.MITEM_DISABLED) != 0) E.COL_DISABLED else s.color();
    }
};

/// Draws the menu title centred over the menu.
fn drawTitle(mn: Menu) void {
    E.textDrawCentered(mn.title(), @divTrunc(mn.x0() + mn.x1(), 2), mn.y0() + C.MENU_TITLE_DY);
}

/// Draws the grey button markers in front of the menu items (or one bracket for a group).
fn menuMarkers(m: u32) void { // root 0x56DA (mouse present)
    const mn = Menu{ .m = m };
    G.g_color = E.COL_GREY;
    var i: i32 = 0;
    while (i < mn.n()) : (i += 1) {
        if (mn.group()) continue;
        const x = mn.ix0(i) + mn.x0();
        const y0 = mn.iy0(i) + mn.y0();
        const y1 = mn.iy1(i) + mn.y0() - 1;
        var k: i32 = 1;
        while (k < 4) : (k += 1) E.gfxLine(x + 2 * k, y0, x + 2 * k, y1);
        E.gfxLine(x + 1, y0, x + 7, y0);
        E.gfxLine(x + 1, y1, x + 7, y1);
    }
    if (mn.group() and mn.n() != 0) {
        var x = mn.ix0(0) + mn.x0();
        const y0 = mn.iy0(0) + mn.y0();
        const y1 = mn.iy1(mn.n() - 1) + mn.y0() - 1;
        for (0..3) |_| {
            x += 2;
            E.gfxLine(x, y0, x, y1);
        }
        E.gfxLine(x - 5, y0, x + 1, y0);
        E.gfxLine(x - 5, y1, x + 1, y1);
    }
    E.setTextColor(mn.color() ^ E.COL_WHITE);
    drawTitle(mn);
}

/// Draws a menu: box (bevel or panel), items (disabled ones grey) and the title.
pub fn menuDraw(m: u32, style: E.MenuStyle) void { // root 0x5638
    const mn = Menu{ .m = m };
    switch (style) {
        .plain => {},
        .panel => panel(mn.x0(), mn.y0()),
        .bevel => E.gfxBevelBox(C.PANEL_COLOR, mn.x0(), mn.y0(), mn.x1(), mn.y1()),
    }
    var i: i32 = 0;
    while (i < mn.n()) : (i += 1) {
        E.setTextColor(mn.icolor(i));
        E.textDraw(mn.itext(i), mn.ix0(i) + mn.x0() + C.MITEM_TEXT_DX, mn.iy0(i) + mn.y0());
    }
    if (mn.mode() != 0) menuMarkers(m);
}

/// Turns on the menu's markers, showing it can be used.
pub fn menuActivate(m: u32) void { // root 0x560E
    E.dsW16(m + ds.MENU_MODE, C.MENU_MARKERS_ON);
    menuMarkers(m);
}

/// Turns the menu's markers off and greys its title.
pub fn menuDim(m: u32) void { // root 0x5623 -> 0x581B
    const mn = Menu{ .m = m };
    E.dsW16(m + ds.MENU_MODE, 0);
    G.g_color = C.PANEL_COLOR;
    if (mn.group() and mn.n() != 0) {
        const x = mn.ix0(0) + mn.x0();
        const y = mn.iy0(0) + mn.y0();
        E.gfxFillRect(x, y, x + 8, mn.iy1(mn.n() - 1) + mn.y0() - 1);
    }
    G.g_text_color = E.COL_DISABLED;
    drawTitle(mn);
}

/// Redraws one menu item, white when on.
pub fn menuHilite(m: u32, idx: i32, on: i32) void { // root 0x587F
    const mn = Menu{ .m = m };
    if (idx == E.MENU_CANCEL or idx < 0 or idx >= mn.n()) return;
    E.setTextColor(mn.icolor(idx));
    if (on != 0) G.g_text_color = E.COL_WHITE;
    E.textDraw(mn.itext(idx), mn.ix0(idx) + mn.x0() + C.MITEM_TEXT_DX, mn.iy0(idx) + mn.y0());
}

/// True if (x, y) lies in the inclusive rectangle.
fn pointIn(x: i32, y: i32, x0: i32, y0: i32, x1: i32, y1: i32) bool { // root 0x8264
    return x >= x0 and x <= x1 and y >= y0 and y <= y1;
}

/// The menu item at (x, y), or MENU_NONE.
pub fn menuHit(m: u32, x: i32, y: i32) i32 { // root 0x554F
    const mn = Menu{ .m = m };
    if (!pointIn(x, y, mn.x0(), mn.y0(), mn.x1(), mn.y1())) return E.MENU_NONE;
    const rx = x - mn.x0();
    const ry = y - mn.y0();
    var i: i32 = 0;
    while (i < mn.n()) : (i += 1) {
        if (pointIn(rx, ry, mn.ix0(i), mn.iy0(i), mn.ix1(i), mn.iy1(i))) return i;
    }
    return E.MENU_NONE;
}

/// The menu item with this hotkey, MENU_CANCEL for Esc, or MENU_NONE.
pub fn menuHotkey(m: u32, key: i32) i32 { // root 0x55B7
    const mn = Menu{ .m = m };
    const k: i32 = if (key >= 0 and key <= 255) std.ascii.toUpper(@intCast(key)) else key;
    var i: i32 = 0;
    while (i < mn.n()) : (i += 1) {
        if (E.dsU8(mn.item(i) +% ds.MITEM_KEY) == k) return i;
    }
    return if (k == E.KEY_ESC) E.MENU_CANCEL else E.MENU_NONE;
}

/// Runs a menu until an item is clicked or chosen by key; returns its index or MENU_CANCEL.
pub fn menuRun(m: u32) i32 { // root 0x54EC, mouse path
    var r: i32 = E.MENU_NONE;
    uiWaitRelease();
    while (r == E.MENU_NONE and !E.intro_vars.g_quit)
        r = if (uiGetInput() == .left) menuHit(m, s_mx, s_my) else menuHotkey(m, g_key);
    if (E.intro_vars.g_quit) r = E.MENU_CANCEL;
    menuHilite(m, r, 1);
    uiWaitRelease();
    return r;
}

/// menuRun for a menu whose items are, in order, the tags of the enum(u8) T; Esc gives the
/// tag for MENU_CANCEL (or an unnamed value).
pub fn menuSelect(comptime T: type, m: u32) T {
    return @enumFromInt(menuRun(m));
}

// ---- message box (root 0x59F8) and yes/no (root 0x5C44) ----

/// The "Click to continue" prompt text.
fn prompt() []const u8 {
    return text_import.get_fixed_string(.click_to_continue);
}

/// Shows a message in a box with "Click to continue" and waits.
pub fn messageBox(s: []const u8) void {
    const str = s;
    const r = E.textBox(str, E.textWidth(prompt()), 1, E.SCR_CX, E.SCR_CY);
    // the Rect fields are 16-bit, like the original's
    const x0: i32 = @as(i16, r.x0 -% E.BOX_MARGIN);
    const y0: i32 = @as(i16, r.y0 -% E.BOX_MARGIN);
    const x1: i32 = @as(i16, r.x1 +% E.BOX_MARGIN);
    const y1: i32 = @as(i16, r.y1 +% E.BOX_MARGIN);
    E.gfxSaveRect(x0, y0, x1, y1);
    E.gfxBevelBox(C.PANEL_COLOR, x0, y0, x1, y1);
    G.g_text_color = E.COL_BLACK;
    E.textDrawCentered(str, @divTrunc(x0 + x1, 2), y0 + E.BOX_MARGIN);
    G.g_text_color = E.COL_WHITE;
    E.textDrawCentered(prompt(), E.SCR_CX, y1 - 15);
    uiWaitClick();
    E.gfxCopyBg(x0, y0, x1, y1);
}

/// Asks a yes/no question in a box; true for Yes.
pub fn yesNo(s: []const u8) bool {
    const m = M_YES_NO; // menu + 2 items, filled in at runtime
    const r = E.textBox(s, YES_NO_MIN_W, 1, E.SCR_CX, E.SCR_CY);
    const x0 = @as(i32, r.x0) - E.BOX_MARGIN;
    const y0 = @as(i32, r.y0) - E.BOX_MARGIN;
    const x1 = @as(i32, r.x1) + E.BOX_MARGIN;
    const y1 = @as(i32, r.y1) + E.BOX_MARGIN;
    w16(m + ds.MENU_X0, x0);
    w16(m + ds.MENU_Y0, y0);
    w16(m + ds.MENU_X1, x1);
    w16(m + ds.MENU_Y1, y1);
    const mid = @divTrunc(x1 - x0, 2);
    const h = y1 - y0;
    const yes = YES_NO_ITEMS;
    const no = YES_NO_ITEMS + ds.MITEM_SIZE;
    w16(yes + ds.MITEM_X0, mid - 30);
    w16(yes + ds.MITEM_X1, mid - 2);
    w16(no + ds.MITEM_X0, mid + 6);
    w16(no + ds.MITEM_X1, mid + 30);
    w16(yes + ds.MITEM_Y0, h - 16);
    w16(no + ds.MITEM_Y0, h - 16);
    w16(yes + ds.MITEM_Y1, h - 6);
    w16(no + ds.MITEM_Y1, h - 6);
    E.gfxSaveRect(x0, y0, x1, y1);
    menuDraw(m, .bevel);
    G.g_text_color = E.COL_WHITE;
    E.textDrawCentered(s, @divTrunc(x0 + x1, 2), y0 + E.BOX_MARGIN);
    const res = menuRun(m);
    E.gfxCopyBg(x0, y0, x1, y1);
    return res < 1;
}

// ---- line editor (root 0x36EB) ----

/// Edits a zero-terminated line of text in place (save descriptions; buf holds maxlen + 1
/// bytes); true on Enter, false on Esc.
fn editLine(buf: []u8, x: i32, y: i32, maxlen: i32, maxx: i32) bool {
    const h = E.fontLineHeight() - E.dsU8(ds.FONT_LEADING) + 1; // font height + 1
    const cw = E.textWidth("M") - E.dsU8(ds.FONT_SPACING); // width of 'M' (widths[0x2D])
    const bg = G.g_color;
    E.textDraw(std.mem.sliceTo(buf, 0), x, y);
    var end = E.textWidth(std.mem.sliceTo(buf, 0)) + x;
    var len: i32 = @intCast(std.mem.sliceTo(buf, 0).len);
    G.g_color = E.COL_WHITE;
    E.gfxFillRect(end, y, end + cw, y + h - 1);
    while (true) {
        _ = uiGetInput();
        if (E.intro_vars.g_quit) return false;
        const k = g_key;
        if (k == E.KEY_ESC) return false;
        if (k == E.KEY_ENTER) return true;
        G.g_color = bg;
        E.gfxFillRect(end, y, end + cw, y + h - 1);
        if (k == E.KEY_BACKSPACE) {
            len -= 1;
            if (len < 0) len = 0;
            buf[@intCast(len)] = 0;
            const e2 = E.textWidth(std.mem.sliceTo(buf, 0)) + x;
            E.gfxFillRect(e2, y, end + cw, y + h - 1);
        } else if (k >= ' ' and k < 0x80 and len < maxlen and maxx - cw + x - 1 > end) {
            buf[@intCast(len)] = @intCast(k);
            len += 1;
            buf[@intCast(len)] = 0;
        }
        E.textDraw(std.mem.sliceTo(buf, 0), x, y);
        end = E.textWidth(std.mem.sliceTo(buf, 0)) + x;
        G.g_color = E.COL_WHITE;
        E.gfxFillRect(end, y, end + cw, y + h - 1);
    }
}

// ---- save slots (root 0x79BA scan, 0x77A8 save picker, 0x7914 load picker) ----
const N_SLOTS = 9; // save slots 0.CSV .. 8.CSV
const SLOT_NAME_SIZE = 49;
const SLOT_MENU = 0x5BCC;
const SLOT_X = 0x41; // names in the slot menu
const SLOT_Y = 0x3F;
const SLOT_DY = 10;
const SLOT_MAX_X = 0xD5; // the line editor stops here
const SLOT_TITLE_Y = 0x2E;

/// The file name of a save slot, "N.CSV".
fn slotFile(buf: *[8]u8, slot: i32) [:0]u8 {
    const digit = [1]u8{'0' + @as(u8, @intCast(slot))};
    return E.join(buf, &.{ &digit, ".CSV" });
}

/// The labels of the slot menu's items.
const SLOT_LABELS = [N_SLOTS][]const u8{ "1 -", "2 -", "3 -", "4 -", "5 -", "6 -", "7 -", "8 -", "9 -" };

/// The names of the save slots, read by scanSlots (DS:0xA6C0 in the original).
var s_slot_names: [N_SLOTS][SLOT_NAME_SIZE]u8 = @splat(@splat(0));

/// The name of save slot i ("" if the slot is empty).
fn slotName(i: i32) []const u8 {
    return std.mem.sliceTo(&s_slot_names[@intCast(i)], 0);
}

/// Reads the names of the nine save slots from N.CSV.
fn scanSlots() void {
    var i: i32 = 0;
    while (i < N_SLOTS) : (i += 1) {
        var fname: [8]u8 = undefined;
        var path: [1400]u8 = undefined;
        var hdr: [C.SAVE_VERSION.len + C.SAVE_NAME_LEN]u8 = undefined;
        const dst = &s_slot_names[@intCast(i)];
        @memset(dst, 0);
        const p = E.join(&path, &.{ E.dataDir(), "/", slotFile(&fname, i) });
        const f = sys.openRead(p) orelse continue;
        if (sys.readStart(f, &hdr) == hdr.len and
            std.mem.eql(u8, hdr[0..C.SAVE_VERSION.len], C.SAVE_VERSION))
            @memcpy(dst[0..C.SAVE_NAME_LEN], hdr[C.SAVE_VERSION.len..]);
        sys.close(f);
    }
}

/// Shows the save-slot menu with the given title; returns the slot or MENU_CANCEL.
fn pickSlot(title: sttx.Id) i32 {
    scanSlots();
    E.gfxSaveRect(0, 0, E.SCR_W - 1, E.SCR_H - 1);
    E.gfxTargetBg();
    menuSetText(SLOT_MENU, MENU_TITLE_TEXT, text_import.get_fixed_string(title));
    for (SLOT_LABELS, 0..) |l, k| menuSetText(SLOT_MENU, @intCast(k), l);
    menuDraw(SLOT_MENU, .bevel);
    G.g_text_color = E.COL_BLACK;
    var i: i32 = 0;
    while (i < N_SLOTS) : (i += 1) E.textDraw(slotName(i), SLOT_X, SLOT_Y + SLOT_DY * i);
    E.gfxTargetScreen();
    E.gfxCopyBg(0, 0, E.SCR_W - 1, E.SCR_H - 1);
    return menuRun(SLOT_MENU);
}

/// Save Game: pick a slot, edit its description, write N.CSV.
fn saveGame() void { // root 0x7651
    const slot = pickSlot(.select_a_save_position);
    if (slot == E.MENU_CANCEL) return;
    var name: [C.SAVE_NAME_LEN + 1]u8 = @splat(0); // the line editor's buffer (0x7876)
    const old = slotName(slot);
    const keep = @min(old.len, C.SAVE_NAME_LEN - 1);
    @memcpy(name[0..keep], old[0..keep]);
    G.g_text_color = C.ERASE_COLOR;
    E.textDrawCentered(text_import.get_fixed_string(.select_a_save_position), E.SCR_W / 2, SLOT_TITLE_Y);
    G.g_text_color = E.COL_WHITE;
    E.textDrawCentered(text_import.get_fixed_string(.enter_a_game_description), E.SCR_W / 2, SLOT_TITLE_Y);
    G.g_color = C.PANEL_COLOR;
    G.g_text_color = E.COL_BLACK;
    const ok = editLine(name[0 .. C.SAVE_NAME_LEN + 1], SLOT_X, SLOT_Y + SLOT_DY * slot, C.SAVE_NAME_LEN, SLOT_MAX_X);
    if (ok and name[0] == 0) {
        const u = text_import.get_fixed_string(.untitled);
        @memcpy(name[0..u.len], u);
        name[u.len] = 0;
    }
    @memcpy(&game.save_name, name[0..C.SAVE_NAME_LEN]); // the original edits it in place, also on Esc
    if (!ok) return;
    var fname: [8]u8 = undefined;
    if (!E.gameSaveFile(slotFile(&fname, slot)))
        messageBox(text_import.get_fixed_string(.save_failed_could_not_create)); // "Save Failed\nCould not create file"
}

/// Load Game: pick a slot and load it.
fn loadGame() void { // root 0x76E6
    const slot = pickSlot(.select_a_game_to_load);
    if (slot == E.MENU_CANCEL) return;
    if (slotName(slot).len == 0) {
        messageBox(text_import.get_fixed_string(.no_saved_game_at_that));
        return;
    }
    var fname: [8]u8 = undefined;
    if (!E.gameLoadFile(slotFile(&fname, slot)))
        messageBox(text_import.get_fixed_string(.load_failed_could_not_open)); // "Load Failed\nCould not open file"
}

/// New Game: reloads the start state from CENT/NEWGAME.LZW.
fn newGame() void { // root 0x7552
    var a: E.Archive = undefined;
    if (!E.arcOpen(&a, "CENT")) return;
    const b = E.arcLoad(&a, "newgame.lzw");
    E.arcClose(&a);
    if (b) |buf| {
        _ = E.gameLoadBuffer(buf);
        sys.free(buf);
    }
}

// ---- difficulty (root 0x1B30, fine tuning 0x19BA) ----
const M_GAME_CONTROL = 0x5A6; // Save, Load, New Game, About, Difficulty, Quit, Continue
const M_DIFFICULTY = 0x5B8; // the four levels + Fine Tuning
const M_FINE_TUNING = 0x5CA; // the four games + Exit
const M_LEVEL = 0x5DC; // level for one game
const ABOUT_TEXT = 0x5EE; // "CENTURION Defender of Rome ..."
const LEVEL_TITLE_SIZE = 64;
const LEVELS_X = 0xC3; // current levels beside the Fine Tuning menu
const LEVELS_Y = 0x66;
const LEVELS_DY = 10;
/// The items of M_GAME_CONTROL.
const GameControl = enum(u8) { save, load, new, about, difficulty, quit, @"continue", cancel = E.MENU_CANCEL, _ };

/// Fine Tuning: sets the difficulty of each game separately.
fn fineTuning() void {
    while (true) {
        menuDraw(M_FINE_TUNING, .bevel);
        G.g_text_color = E.COL_WHITE; // 0x1A5C: current levels
        for (std.enums.values(C.Game), 0..) |g, i| {
            const lvl: u32 = E.difficulty(g);
            E.textDraw(C.DIFFICULTY_NAMES[lvl], LEVELS_X, LEVELS_Y + LEVELS_DY * @as(i32, @intCast(i)));
        }
        const gm = menuRun(M_FINE_TUNING); // the games, then Exit
        if (gm >= C.N_DIFF or E.intro_vars.g_quit) return; // Exit / Esc
        const g: C.Game = @enumFromInt(gm);
        var t: [LEVEL_TITLE_SIZE]u8 = undefined;
        menuSetText(M_LEVEL, MENU_TITLE_TEXT, E.join(&t, &.{ menuText(M_FINE_TUNING, gm), text_import.get_fixed_string(.difficulty_menu) }));
        menuDraw(M_LEVEL, .bevel);
        menuHilite(M_LEVEL, E.difficulty(g), 1);
        const l = menuRun(M_LEVEL);
        if (l < C.N_DIFF) E.setDifficulty(g, @intCast(l));
    }
}

/// The Difficulty menu: one level for all four games, or Fine Tuning.
fn difficulty() void {
    while (true) {
        menuDraw(M_DIFFICULTY, .bevel);
        var cur: i32 = game.difficulty[0];
        for (game.difficulty[1..]) |d| {
            if (d != game.difficulty[0]) cur = C.DIFF_MIXED;
        }
        menuHilite(M_DIFFICULTY, cur, 1);
        const r = menuRun(M_DIFFICULTY);
        if (r < C.N_DIFF) {
            game.difficulty = @splat(@intCast(r));
            return;
        }
        if (r != C.DIFF_MIXED) return; // Fine Tuning
        fineTuning();
    }
}

// ---- Game Control Menu (root 0x1A89) ----

/// The Game Control menu (Esc / year box): save, load, new, about, difficulty, quit. 1 = quit.
pub fn optionsMenu() bool {
    var quit = false;
    E.gfxSaveRect(0, 0, E.SCR_W - 1, E.SCR_H - 1);
    menuDraw(M_GAME_CONTROL, .bevel);
    switch (menuSelect(GameControl, M_GAME_CONTROL)) {
        .save => saveGame(),
        .load => loadGame(),
        .new => newGame(),
        .about => {
            const mn = Menu{ .m = M_GAME_CONTROL };
            E.gfxCopyBg(mn.x0(), mn.y0(), mn.x1(), mn.y1());
            var about: [400]u8 = undefined;
            messageBox(E.join(&about, &.{ about_message, version }));
        },
        .difficulty => difficulty(),
        .quit => quit = yesNo(text_import.get_fixed_string(.really_quit)),
        .@"continue", .cancel, _ => {},
    }
    return quit or E.intro_vars.g_quit;
}
