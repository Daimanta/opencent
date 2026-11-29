//! 320x200x8 graphics (the MCGA path of the original), pictures and text.

const std = @import("std");
const E = @import("engine.zig");
const T = @import("types.zig");
const ds = @import("ds.zig");
const data = @import("data.zig");

const W = E.SCR_W;
const H = E.SCR_H;

pub var g_fb: [W * H]u8 = @splat(0); // screen (MCGA mode 13h layout)
pub var g_bg: [W * H]u8 = @splat(0); // offscreen background buffer (DS:0xC1DA)
pub var g_dst: [*]u8 = &g_fb; // current drawing target (DS:0xC0D0 descriptor)
pub var g_pal: [256][3]u8 = @splat(@splat(0)); // VGA DAC, 6-bit components
pub var g_color: u16 = 0; // DS:0x9AFA fill colour
pub var g_text_color: u16 = 0; // DS:0x9B69: low nibble fg, bits 8..13 LUT

const LUT_BANK = 0x60C0; // DS:0x60C0, 33 x 16 bytes (root 0x88D3)
const FIRST_GLYPH = 0x20; // the font covers ' ' .. 0x7F
const END_GLYPH = 0x80;

var s_clip: T.Rect = .{ .x0 = 0, .y0 = 0, .x1 = W - 1, .y1 = H - 1 }; // DS:0xC0DA

/// Offset of pixel (x, y) in a 320x200 buffer.
inline fn at(x: i32, y: i32) usize {
    return @intCast(y * W + x);
}

/// The 16-colour LUT number `n` (DS:0x60C0 + 16 n).
fn lutOf(n: u32) [*]const u8 {
    return data.dsPtr(LUT_BANK + 16 * n);
}

/// Sets the clip rectangle (inclusive) for all drawing.
pub fn gfxSetClip(x0: i32, y0: i32, x1: i32, y1: i32) void {
    s_clip = .{ .x0 = @truncate(x0), .y0 = @truncate(y0), .x1 = @truncate(x1), .y1 = @truncate(y1) };
}

/// Clears the screen, the offscreen buffer and the palette.
pub fn gfxInit() void {
    @memset(&g_fb, 0);
    @memset(&g_bg, 0);
    g_pal = @splat(@splat(0));
}

/// Loads DAC entries of 6-bit RGB (3 bytes each) into the palette (the rest become black).
pub fn gfxLoadPalette(rgb6: []const u8) void {
    const n = rgb6.len / 3;
    for (&g_pal, 0..) |*e, i| {
        for (e, 0..) |*v, k| v.* = if (i < n) rgb6[3 * i + k] & 63 else 0;
    }
}

/// Sets one palette entry (6-bit RGB), like a VGA DAC write.
pub fn gfxSetDac(idx: i32, r: i32, g: i32, b: i32) void {
    const e = &g_pal[@as(u8, @truncate(@as(u32, @bitCast(idx))))];
    e[0] = @intCast(r & 63);
    e[1] = @intCast(g & 63);
    e[2] = @intCast(b & 63);
}

/// Fills a rectangle (inclusive, clipped) with g_color.
pub fn gfxFillRect(ax0: i32, ay0: i32, ax1: i32, ay1: i32) void {
    var x0 = @min(ax0, ax1);
    var x1 = @max(ax0, ax1);
    var y0 = @min(ay0, ay1);
    var y1 = @max(ay0, ay1);
    y0 = @max(y0, s_clip.y0);
    y1 = @min(y1, s_clip.y1);
    x0 = @max(x0, s_clip.x0);
    x1 = @min(x1, s_clip.x1);
    if (x1 < x0 or y1 < y0) return;
    var y = y0;
    while (y <= y1) : (y += 1) @memset(g_dst[at(x0, y)..at(x1 + 1, y)], @truncate(g_color));
}

/// One 4-bit pixel of a picture row (high nibble = left pixel).
inline fn nibble(row: [*]const u8, c: usize) u8 {
    const b = row[c >> 1];
    return if (c & 1 != 0) b & 15 else b >> 4;
}

/// Draws a picture with its hotspot at (x, y), skipping the colour key and remapping through
/// its LUT.
pub fn gfxDrawPic(p: ?*const T.Pic, x: i32, y: i32) void {
    const pic = p orelse return;
    const pix = pic.pix orelse return;
    const lut = lutOf(pic.lut);
    const ox = x - pic.x;
    const oy = y - pic.y;
    for (0..pic.h) |r| {
        const sy = oy + @as(i32, @intCast(r));
        if (sy < s_clip.y0 or sy > s_clip.y1) continue;
        const row = pix + r * pic.bpr;
        var c: i32 = 0;
        while (c < pic.w) : (c += 1) {
            const sx = ox + c;
            if (sx < s_clip.x0 or sx > s_clip.x1) continue;
            const v = nibble(row, @intCast(c));
            if (v != pic.key) g_dst[at(sx, sy)] = lut[v];
        }
    }
}

/// Clamps a rectangle to the screen.
fn clampScreen(x0: *i32, y0: *i32, x1: *i32, y1: *i32) void {
    x0.* = @max(x0.*, 0);
    y0.* = @max(y0.*, 0);
    x1.* = @min(x1.*, W - 1);
    y1.* = @min(y1.*, H - 1);
}

/// Copies a rectangle of `src` to the same place in `dst`, clamped to the screen.
fn copyRect(dst: []u8, src: []const u8, ax0: i32, ay0: i32, ax1: i32, ay1: i32) void {
    var x0 = ax0;
    var y0 = ay0;
    var x1 = ax1;
    var y1 = ay1;
    clampScreen(&x0, &y0, &x1, &y1);
    var y = y0;
    while (y <= y1) : (y += 1) @memcpy(dst[at(x0, y)..at(x1 + 1, y)], src[at(x0, y)..at(x1 + 1, y)]);
}

/// Copies a rectangle from the offscreen buffer to the screen (restores what was saved).
pub fn gfxCopyBg(x0: i32, y0: i32, x1: i32, y1: i32) void {
    copyRect(&g_fb, &g_bg, x0, y0, x1, y1);
}

/// Saves a rectangle of the screen into the offscreen buffer (save-under for boxes and menus).
pub fn gfxSaveRect(x0: i32, y0: i32, x1: i32, y1: i32) void { // root 0x693F
    copyRect(&g_bg, &g_fb, x0, y0, x1, y1);
}

/// Draw into the offscreen buffer.
pub fn gfxTargetBg() void {
    g_dst = &g_bg;
}
/// Draw into the screen.
pub fn gfxTargetScreen() void {
    g_dst = &g_fb;
}

/// Expands a full-screen picture into a buffer, opaque (background art).
pub fn gfxExpandPic(p: *const T.Pic, dst: [*]u8) void { // root 0x88D3
    const lut = lutOf(p.lut);
    const pix = p.pix.?;
    const rows: usize = @min(p.h, H);
    const cols: usize = @intCast(std.math.clamp(p.w, 0, W));
    for (0..rows) |r| {
        for (0..cols) |c| dst[r * W + c] = lut[nibble(pix + r * p.bpr, c)];
    }
}

/// Returns the pixel at (x, y) of the current target, or -1 outside the screen.
pub fn gfxGetPixel(x: i32, y: i32) i32 {
    if (x < 0 or y < 0 or x >= W or y >= H) return -1;
    return g_dst[at(x, y)];
}

/// Plots one pixel in g_color, clipped.
pub fn gfxPutPixel(x: i32, y: i32) void {
    if (x >= s_clip.x0 and x <= s_clip.x1 and y >= s_clip.y0 and y <= s_clip.y1)
        g_dst[at(x, y)] = @truncate(g_color);
}

/// Draws a horizontal line in g_color, clipped.
pub fn gfxHline(ax0: i32, y: i32, ax1: i32) void { // root 0x7EF6
    if (y < s_clip.y0 or y > s_clip.y1) return;
    const x0 = @max(@min(ax0, ax1), s_clip.x0);
    const x1 = @min(@max(ax0, ax1), s_clip.x1);
    var x = x0;
    while (x <= x1) : (x += 1) g_dst[at(x, y)] = @truncate(g_color);
}

/// Draws a line in g_color (Bresenham).
pub fn gfxLine(ax0: i32, ay0: i32, x1: i32, y1: i32) void { // root 0x9288
    var x0 = ax0;
    var y0 = ay0;
    const dx: i32 = if (x1 > x0) x1 - x0 else x0 - x1;
    const sx: i32 = if (x0 < x1) 1 else -1;
    const dy: i32 = if (y1 > y0) y0 - y1 else y1 - y0;
    const sy: i32 = if (y0 < y1) 1 else -1;
    var err = dx + dy;
    while (true) {
        gfxPutPixel(x0, y0);
        if (x0 == x1 and y0 == y1) break;
        const e2 = 2 * err;
        if (e2 >= dy) {
            err += dy;
            x0 += sx;
        }
        if (e2 <= dx) {
            err += dx;
            y0 += sy;
        }
    }
}

/// The outer frame shared by the bevelled and sunken boxes: optional fill, grey sides, black
/// bottom, white top.
fn boxFrame(color: i32, x0: i32, y0: i32, x1: i32, y1: i32, inner: bool) void {
    if (color != -1) {
        g_color = @truncate(@as(u32, @bitCast(color)));
        gfxFillRect(x0, y0, x1, y1);
    }
    g_color = E.COL_GREY;
    gfxLine(x0, y0, x0, y1);
    gfxLine(x0 + 1, y0 + 1, x0 + 1, y1 - 1);
    gfxLine(x1, y0, x1, y1);
    gfxLine(x1 - 1, y0 + 1, x1 - 1, y1 - 1);
    if (inner) { // the inner grey outline of the bevelled panel
        gfxLine(x0 + 3, y0 + 3, x0 + 3, y1 - 3);
        gfxHline(x0 + 3, y1 - 3, x1 - 3);
        gfxLine(x1 - 3, y1 - 3, x1 - 3, y0 + 3);
        gfxHline(x0 + 3, y0 + 3, x1 - 3);
    }
    g_color = E.COL_BLACK;
    gfxHline(x0, y1, x1);
    gfxHline(x0 + 1, y1 - 1, x1 - 1);
    g_color = E.COL_WHITE;
    gfxHline(x0, y0, x1);
    gfxHline(x0 + 1, y0 + 1, x1 - 1);
}

/// Bevelled panel, root 0x3132(color, x0, y0, x1, y1); color -1 = no fill.
pub fn gfxBevelBox(color: i32, x0: i32, y0: i32, x1: i32, y1: i32) void {
    boxFrame(color, x0, y0, x1, y1, true);
}

/// Sunken 3D box, root 0x3231, optionally filled with color (-1 = no fill).
pub fn gfxSunkenBox(color: i32, x0: i32, y0: i32, x1: i32, y1: i32) void {
    boxFrame(color, x0, y0, x1, y1, false);
}

const QN = 500;
var s_queue: [QN][2]i16 = @splat(@splat(0)); // DS:0xA69A

/// Scanline flood fill, root 0x22E8: replaces the area of the seed's exact colour.
/// 500-entry ring queue (DS:0xA69A); column 319 and row 199 are never filled.
pub fn gfxFloodFill(sx: i32, sy: i32, color: i32) void {
    g_color = @truncate(@as(u32, @bitCast(color)));
    const tgt = gfxGetPixel(sx, sy);
    if (tgt == color or tgt < 0) return;
    var head: usize = 0;
    var tail: usize = 1;
    s_queue[0] = .{ @truncate(sx), @truncate(sy) };
    while (head != tail) {
        var x: i32 = s_queue[head][0];
        const y: i32 = s_queue[head][1];
        head = (head + 1) % QN;
        if (x >= W - 1 or y >= H - 1) continue;
        while (gfxGetPixel(x, y) == tgt and x < W - 1 and x >= 0) x -= 1;
        var up = true;
        var down = true;
        var si = x + 1;
        while (gfxGetPixel(si, y) == tgt and si < W - 1) : (si += 1) {
            gfxPutPixel(si, y);
            if (gfxGetPixel(si, y - 1) == tgt) {
                if (up) {
                    up = false;
                    s_queue[tail] = .{ @truncate(si), @truncate(y - 1) };
                    tail = (tail + 1) % QN;
                }
            } else up = true;
            if (gfxGetPixel(si, y + 1) == tgt) {
                if (down) {
                    down = false;
                    s_queue[tail] = .{ @truncate(si), @truncate(y + 1) };
                    tail = (tail + 1) % QN;
                }
            } else down = true;
        }
    }
}

// ---- font: descriptor {u16 widths, u16 yoffs, u16 bitmap, u8 h, leading, spacing, shift} ----

const Font = struct { widths: u16 = 0, yoffs: u16 = 0, bitmap: u16 = 0, h: u8 = 0, leading: u8 = 0, spacing: u8 = 0, shift: u8 = 0 };
var F: Font = .{};

/// Makes a font current: copies its descriptor to FONT_DESC and caches the metrics.
pub fn fontSelect(off: u32) void { // e.g. FONT_MAIN, copied to FONT_DESC by ovl1
    var desc: [ds.FONT_DESC_SIZE]u8 = undefined;
    @memcpy(&desc, data.dsPtr(off)[0..ds.FONT_DESC_SIZE]);
    @memcpy(data.dsMut(ds.FONT_DESC)[0..ds.FONT_DESC_SIZE], &desc);
    F = .{
        .widths = data.dsU16(off),
        .yoffs = data.dsU16(off + 2),
        .bitmap = data.dsU16(off + 4),
        .h = data.dsU8(off + 6),
        .leading = data.dsU8(off + 7),
        .spacing = data.dsU8(off + 8),
        .shift = data.dsU8(off + 9),
    };
}

/// Line height of the current font (height + leading).
pub fn fontLineHeight() i32 {
    return @as(i32, F.h) + F.leading;
}

/// Whether a byte is one of the font's glyphs (the font covers 0x20..0x7F).
inline fn printable(ch: u8) bool {
    return ch >= FIRST_GLYPH and ch < END_GLYPH;
}

/// Width of one glyph of the current font (0 outside the font).
fn glyphW(ch: u8) i32 {
    return if (printable(ch)) data.dsU8(F.widths + @as(u32, ch) - FIRST_GLYPH) else 0;
}

// ---- characters beyond the original font ----
// Text is UTF-8. The original font only has ASCII, so OpenCent adds a few characters of its
// own: Latin letters with accents are drawn as the font's own base letter plus a small accent,
// and © has its own bitmap. Any other character is drawn as '?'. Bytes that are not valid
// UTF-8 are skipped, like the original skipped bytes outside its font.

const Accent = enum { acute, grave, circumflex, diaeresis, tilde, cedilla };
const Composed = struct { base: u8, accent: Accent };

const COPYRIGHT: u21 = 0xA9; // ©
const COPYRIGHT_BITMAP = [7]u8{ // 7 x 7, drawn standing on the baseline of the capitals
    0b0011100,
    0b0100010,
    0b1011101,
    0b1010001,
    0b1011101,
    0b0100010,
    0b0011100,
};
const COPYRIGHT_W = 7;

/// The base letter and accent of a Latin-1 accented letter (À..ÿ), or null.
fn composedOf(cp: u21) ?Composed {
    if (cp < 0xC0 or cp > 0xFF) return null;
    const table = [64]?Composed{
        // 0xC0 À Á Â Ã Ä Å Æ Ç
        .{ .base = 'A', .accent = .grave },     .{ .base = 'A', .accent = .acute },
        .{ .base = 'A', .accent = .circumflex }, .{ .base = 'A', .accent = .tilde },
        .{ .base = 'A', .accent = .diaeresis }, null,
        null,                                   .{ .base = 'C', .accent = .cedilla },
        // 0xC8 È É Ê Ë Ì Í Î Ï
        .{ .base = 'E', .accent = .grave },     .{ .base = 'E', .accent = .acute },
        .{ .base = 'E', .accent = .circumflex }, .{ .base = 'E', .accent = .diaeresis },
        .{ .base = 'I', .accent = .grave },     .{ .base = 'I', .accent = .acute },
        .{ .base = 'I', .accent = .circumflex }, .{ .base = 'I', .accent = .diaeresis },
        // 0xD0 Ð Ñ Ò Ó Ô Õ Ö ×
        null,                                   .{ .base = 'N', .accent = .tilde },
        .{ .base = 'O', .accent = .grave },     .{ .base = 'O', .accent = .acute },
        .{ .base = 'O', .accent = .circumflex }, .{ .base = 'O', .accent = .tilde },
        .{ .base = 'O', .accent = .diaeresis }, null,
        // 0xD8 Ø Ù Ú Û Ü Ý Þ ß
        null,                                   .{ .base = 'U', .accent = .grave },
        .{ .base = 'U', .accent = .acute },     .{ .base = 'U', .accent = .circumflex },
        .{ .base = 'U', .accent = .diaeresis }, .{ .base = 'Y', .accent = .acute },
        null,                                   null,
        // 0xE0 à á â ã ä å æ ç
        .{ .base = 'a', .accent = .grave },     .{ .base = 'a', .accent = .acute },
        .{ .base = 'a', .accent = .circumflex }, .{ .base = 'a', .accent = .tilde },
        .{ .base = 'a', .accent = .diaeresis }, null,
        null,                                   .{ .base = 'c', .accent = .cedilla },
        // 0xE8 è é ê ë ì í î ï
        .{ .base = 'e', .accent = .grave },     .{ .base = 'e', .accent = .acute },
        .{ .base = 'e', .accent = .circumflex }, .{ .base = 'e', .accent = .diaeresis },
        .{ .base = 'i', .accent = .grave },     .{ .base = 'i', .accent = .acute },
        .{ .base = 'i', .accent = .circumflex }, .{ .base = 'i', .accent = .diaeresis },
        // 0xF0 ð ñ ò ó ô õ ö ÷
        null,                                   .{ .base = 'n', .accent = .tilde },
        .{ .base = 'o', .accent = .grave },     .{ .base = 'o', .accent = .acute },
        .{ .base = 'o', .accent = .circumflex }, .{ .base = 'o', .accent = .tilde },
        .{ .base = 'o', .accent = .diaeresis }, null,
        // 0xF8 ø ù ú û ü ý þ ÿ
        null,                                   .{ .base = 'u', .accent = .grave },
        .{ .base = 'u', .accent = .acute },     .{ .base = 'u', .accent = .circumflex },
        .{ .base = 'u', .accent = .diaeresis }, .{ .base = 'y', .accent = .acute },
        null,                                   .{ .base = 'y', .accent = .diaeresis },
    };
    return table[cp - 0xC0];
}

/// Reads the next character of UTF-8 text at s[i.*]; null at the end of s or at a 0 byte.
/// Bytes that are not valid UTF-8 are skipped.
fn nextChar(s: []const u8, i: *usize) ?u21 {
    while (i.* < s.len) {
        const b = s[i.*];
        if (b == 0) return null;
        if (b < 0x80) {
            i.* += 1;
            return b;
        }
        const n = std.unicode.utf8ByteSequenceLength(b) catch {
            i.* += 1; // not a lead byte: skip
            continue;
        };
        if (i.* + n <= s.len) {
            if (std.unicode.utf8Decode(s[i.* .. i.* + n])) |cp| {
                i.* += n;
                return cp;
            } else |_| {}
        }
        i.* += 1; // broken sequence: skip its first byte
    }
    return null;
}

/// Width of a character in the current font, without the spacing (0 for control characters).
fn charW(cp: u21) i32 {
    if (cp < 0x80) return glyphW(@intCast(cp));
    if (cp == COPYRIGHT) return COPYRIGHT_W;
    if (composedOf(cp)) |c| return glyphW(c.base);
    return glyphW('?');
}

/// The rows and columns a glyph of the current font actually covers, relative to the text
/// position (y including the glyph's own y offset).
const Ink = struct { top: i32, bottom: i32, left: i32, right: i32 };

fn inkOf(ch: u8) Ink {
    var ink: Ink = .{ .top = std.math.maxInt(i32), .bottom = std.math.minInt(i32), .left = std.math.maxInt(i32), .right = std.math.minInt(i32) };
    const w = glyphW(ch);
    if (w == 0) return .{ .top = 0, .bottom = 0, .left = 0, .right = 0 };
    const g: u32 = ch - FIRST_GLYPH;
    const bytes: i32 = @as(i32, 1) << @intCast(F.shift);
    const bm = data.dsPtr(F.bitmap + (g << @intCast(F.shift)) * F.h);
    const y0: i32 = data.dsU8(F.yoffs + g);
    var r: i32 = 0;
    while (r < F.h) : (r += 1) {
        var k: i32 = 0;
        while (k < w and k < 8 * bytes) : (k += 1) {
            const bit = @as(u8, 0x80) >> @intCast(k & 7);
            if (bm[@intCast(r * bytes + (k >> 3))] & bit == 0) continue;
            ink.top = @min(ink.top, y0 + r);
            ink.bottom = @max(ink.bottom, y0 + r);
            ink.left = @min(ink.left, k);
            ink.right = @max(ink.right, k);
        }
    }
    if (ink.top > ink.bottom) return .{ .top = 0, .bottom = 0, .left = 0, .right = w - 1 };
    return ink;
}

/// Sets one pixel in the text colour (clipped).
fn textPixel(x: i32, y: i32) void {
    if (x < s_clip.x0 or x > s_clip.x1 or y < s_clip.y0 or y > s_clip.y1) return;
    const lut = lutOf((g_text_color >> 8) & 0x3F);
    g_dst[at(x, y)] = lut[g_text_color & 15];
}

/// Draws an accented letter: the font's base letter, then the accent above it (cedilla below).
/// The dot of i is left out under an accent.
fn drawComposed(c: Composed, x: i32, ay: i32) void {
    const lower = std.ascii.isLower(c.base);
    const ink = inkOf(c.base);
    // the top of the letter body: x-height for lower case, cap height for capitals
    const body_top = if (lower) inkOf('x').top else inkOf('H').top;
    drawGlyph(c.base, x, ay, if (c.base == 'i' and c.accent != .cedilla) ay + body_top else null);
    const cx = x + @divTrunc(ink.left + ink.right, 2); // centre column of the letter
    const b = ay + body_top - 2; // lower accent row (one free row above the letter)
    const t = b - 1; // upper accent row
    switch (c.accent) {
        .acute => {
            textPixel(cx + 1, t);
            textPixel(cx, b);
        },
        .grave => {
            textPixel(cx - 1, t);
            textPixel(cx, b);
        },
        .circumflex => {
            textPixel(cx, t);
            textPixel(cx - 1, b);
            textPixel(cx + 1, b);
        },
        .diaeresis => {
            textPixel(cx - 1, b);
            textPixel(cx + 1, b);
        },
        .tilde => {
            textPixel(cx - 2, b);
            textPixel(cx - 1, t);
            textPixel(cx, b);
            textPixel(cx + 1, t);
        },
        .cedilla => {
            textPixel(cx, ay + ink.bottom + 1);
            textPixel(cx - 1, ay + ink.bottom + 2);
        },
    }
}

/// Draws © standing on the baseline of the capitals.
fn drawCopyright(x: i32, ay: i32) void {
    const bottom = ay + inkOf('H').bottom;
    for (COPYRIGHT_BITMAP, 0..) |row, r| {
        for (0..COPYRIGHT_W) |k| {
            if (row & (@as(u8, 1) << @intCast(COPYRIGHT_W - 1 - k)) != 0)
                textPixel(x + @as(i32, @intCast(k)), bottom - 6 + @as(i32, @intCast(r)));
        }
    }
}

/// Draws one character at (x, y).
fn drawCharacter(cp: u21, x: i32, y: i32) void {
    if (cp < 0x80) {
        if (printable(@intCast(cp))) drawChar(@intCast(cp), x, y);
    } else if (cp == COPYRIGHT) {
        drawCopyright(x, y);
    } else if (composedOf(cp)) |c| {
        drawComposed(c, x, y);
    } else {
        drawChar('?', x, y);
    }
}

/// Width in pixels of a string in the current font (up to the first newline; a 0 byte also
/// ends the string, as in the original).
pub fn textWidth(s: []const u8) i32 { // root 0x8C84
    var w: i32 = 0;
    var i: usize = 0;
    while (nextChar(s, &i)) |cp| {
        if (cp == '\n') break;
        const cw = charW(cp);
        if (cw != 0 or (cp < 0x80 and printable(@intCast(cp)))) w += cw + F.spacing;
    }
    return w;
}

/// Draws one glyph of the current font at (x, y) in g_text_color.
fn drawChar(ch: u8, x: i32, ay: i32) void { // root 0x8D82
    drawGlyph(ch, x, ay, null);
}

/// drawChar, leaving out the rows above min_y (if given).
fn drawGlyph(ch: u8, x: i32, ay: i32, min_y: ?i32) void {
    const w = glyphW(ch);
    if (w == 0) return;
    const g: u32 = ch - FIRST_GLYPH;
    const bytes: i32 = @as(i32, 1) << @intCast(F.shift);
    const lut = lutOf((g_text_color >> 8) & 0x3F); // high byte: LUT, low: colour
    const col = lut[g_text_color & 15];
    const bm = data.dsPtr(F.bitmap + (g << @intCast(F.shift)) * F.h);
    const y = ay + data.dsU8(F.yoffs + g);
    var r: i32 = 0;
    while (r < F.h) : (r += 1) {
        const sy = y + r;
        if (sy < s_clip.y0 or sy > s_clip.y1) continue;
        if (min_y) |m| if (sy < m) continue;
        var k: i32 = 0;
        while (k < w and k < 8 * bytes) : (k += 1) {
            const sx = x + k;
            if (sx < s_clip.x0 or sx > s_clip.x1) continue;
            const bit = @as(u8, 0x80) >> @intCast(k & 7);
            if (bm[@intCast(r * bytes + (k >> 3))] & bit != 0) g_dst[at(sx, sy)] = col;
        }
    }
}

/// Draws a string at (x, y); '\n' starts a new line.
pub fn textDraw(s: []const u8, x: i32, ay: i32) void { // root 0x89C8
    var cx = x;
    var y = ay;
    var i: usize = 0;
    while (nextChar(s, &i)) |cp| {
        if (cp == '\n') {
            cx = x;
            y += fontLineHeight();
            continue;
        }
        const cw = charW(cp);
        if (cw == 0 and !(cp < 0x80 and printable(@intCast(cp)))) continue;
        drawCharacter(cp, cx, y);
        cx += cw + F.spacing;
    }
}

/// Draws a string with each line centred on cx.
pub fn textDrawCentered(s: []const u8, cx: i32, ay: i32) void { // root 0x8C10
    var rest = std.mem.sliceTo(s, 0);
    var y = ay;
    while (true) {
        const nl = std.mem.indexOfScalar(u8, rest, '\n');
        const line = rest[0..@min(nl orelse rest.len, 255)];
        textDraw(line, cx - (textWidth(line) >> 1), y);
        y += fontLineHeight();
        rest = rest[(nl orelse break) + 1 ..];
    }
}

/// Computes the box for a centred text block (at least minw wide, plus lines0 extra lines).
pub fn textBox(s: []const u8, minw: i32, lines0: i32, cx: i32, cy: i32) T.Rect { // root 0x8CCB
    var w = minw;
    var lines = lines0;
    var p = std.mem.sliceTo(s, 0);
    if (p.len != 0) {
        while (true) {
            if (p.len != 0 and p[0] == '\n') p = p[1..];
            w = @max(w, textWidth(p));
            lines += 1;
            const nl = std.mem.indexOfScalar(u8, p, '\n') orelse break;
            p = p[nl..];
        }
    }
    const hw = @divTrunc(w, 2); // cwd/sub/sar: truncation toward 0
    const hh = @divTrunc(lines * fontLineHeight(), 2);
    return .{ .x0 = @truncate(cx - hw), .y0 = @truncate(cy - hh), .x1 = @truncate(cx + hw), .y1 = @truncate(cy + hh) };
}
