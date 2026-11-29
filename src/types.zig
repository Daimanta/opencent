//! Types shared by the engine modules.

const std = @import("std");

/// One member of an archive (.DIR entry).
pub const ArcEntry = struct {
    name: [13]u8,
    off: u32,
    size: u16,
    flags: u8,
};

/// An open archive: the whole .DAT file and its directory (owned; arcClose frees them).
pub const Archive = struct {
    dat: []u8 = &.{},
    ent: []ArcEntry = &.{},
};

/// A 4-bit picture: size and hotspot, bytes per row, height, transparent colour, LUT index.
pub const Pic = struct {
    w: i16,
    x: i16,
    y: i16,
    bpr: u8,
    h: u8,
    key: u8,
    lut: u8,
    pix: ?[*]const u8,
};

/// A picture that owns its pixels (picFree frees them).
pub const PicFile = struct {
    pic: Pic = std.mem.zeroes(Pic),
    mem: []u8 = &.{},
};

/// A sprite set: the frame headers and all pixels of xxxHDR.LZW / xxxDAT.LZW (owned;
/// spritesFree frees them). The frames point into dat.
pub const SpriteSet = struct {
    frames: []Pic = &.{},
    hdr: []u8 = &.{},
    dat: []u8 = &.{},

    /// The number of frames.
    pub fn count(self: *const SpriteSet) i32 {
        return @intCast(self.frames.len);
    }
};

/// An inclusive rectangle.
pub const Rect = struct {
    x0: i16,
    y0: i16,
    x1: i16,
    y1: i16,
};
