//! Data access: the DGROUP image from OVL0.OVL, the .DIR/.DAT archives, LZSS, pictures and
//! save games.
const std = @import("std");
const sys = @import("sys.zig");
const ds = @import("ds.zig");
const T = @import("types.zig");
const globals = @import("globals.zig");

const DGROUP_FILE_OFF = 0xB400; // DS:0 in OVL0.OVL (see ANALYSIS.md 1)
const DGROUP_MIN_SIZE = 0x1000; // sanity check on OVL0.OVL

// archives: NAME.DIR = 20-byte entries {u32 offset, u16 size, char name[12] at +6, flags at +19}
const DIR_ENTRY_SIZE = 20;
const DIR_NAME = 6;
const DIR_NAME_LEN = 12;
const DIR_FLAGS = 19;
const ARC_LZSS = 0x80; // member flag: packed (.LZW and packed .CBM)
const ARC_MAGIC = "\xCA\xCA\xD0\xD0"; // first bytes of every .DAT (DS:0x294)
const PIC_HDR_SIZE = 14; // picture / sprite header: w, x, y, bpr, h, key, lut, u32 offset
const SPR_DATA_OFF = 10; // sprite header: u32 offset into xxxDAT.LZW
const SPR_OFF_BIAS = 2; // sprite offsets are biased by +2 (ANALYSIS.md 5)

// LZSS (root 0x01DC): 4 KB ring filled with spaces, 12-bit position, 4-bit length + 3
const RING_SIZE = 4096;
const RING_MASK = RING_SIZE - 1;
const RING_START = 0xFEE; // SI at the start
const RING_CLEARED = 4078; // bytes filled with spaces; the tail keeps old contents
const MIN_MATCH = 3;

/// Appends the zero-terminated parts to buf as one zero-terminated string (truncating like
/// snprintf); returns it.
pub fn join(buf: []u8, parts: []const []const u8) [:0]u8 {
    var n: usize = 0;
    for (parts) |p| {
        for (p) |ch| {
            if (n + 1 >= buf.len) break;
            buf[n] = ch;
            n += 1;
        }
    }
    buf[n] = 0;
    return buf[0..n :0];
}

/// Opens a file in the game folder, trying the name as given, in upper case and in lower case.
fn openGameFile(name: []const u8) ?sys.File {
    const n = name.len;
    var tmp: [256]u8 = undefined;
    if (n >= tmp.len) return null;
    var path: [1400]u8 = undefined;
    for (0..3) |pass| {
        for (name[0..n], 0..) |ch, i|
            tmp[i] = if (pass == 1) std.ascii.toUpper(ch) else if (pass == 2) std.ascii.toLower(ch) else ch;
        const p = join(&path, &.{ dataDir(), "/", tmp[0..n] });
        if (sys.openRead(p)) |f| return f;
    }
    return null;
}

/// Reads a whole file from the game folder into a new buffer (null if missing; free with
/// sys.free).
fn readFile(name: []const u8) ?[]u8 {
    const file = openGameFile(name);
    if (file == null) {
        return null;
    } else {
        defer sys.close(file.?);
        return sys.readWhole(file.?);
    }
}

/// Loads DGROUP (the original's data segment) from OVL0.OVL in game_dir; false if it is missing.
pub fn dataInit(game_dir: []const u8) bool {
    _ = join(&globals.globals.s_dir, &.{game_dir});
    const ovl = readFile("OVL0.OVL") orelse return false;
    defer sys.free(ovl);
    if (ovl.len < DGROUP_FILE_OFF + DGROUP_MIN_SIZE) return false; // main() reports it
    const image = ovl[DGROUP_FILE_OFF..];
    const copy = @min(image.len, ds.DGROUP_SIZE);
    @memset(&globals.globals.s_dg, 0); // BSS zeroed
    @memcpy(globals.globals.s_dg[0..copy], image[0..copy]);
    return true;
}

/// The game folder given to dataInit.
pub fn dataDir() []const u8 {
    return std.mem.sliceTo(&globals.globals.s_dir, 0);
}

// DGROUP access by address (offsets wrap at 64 KB like the original's segment):
// read u8, u16, s16, a string or a pointer; write u8, u16.
pub fn dsU8(off: u32) u8 {
    return globals.globals.s_dg[off & 0xFFFF];
}
pub fn dsU16(off: u32) u16 {
    return @as(u16, globals.globals.s_dg[off & 0xFFFF]) | @as(u16, globals.globals.s_dg[(off +% 1) & 0xFFFF]) << 8;
}
pub fn dsStr(off: u32) []const u8 { // up to the terminating 0 (or the end of DGROUP)
    return std.mem.sliceTo(globals.globals.s_dg[off & 0xFFFF ..], 0);
}
pub fn dsPtr(off: u32) [*]const u8 {
    return @as([*]u8, &globals.globals.s_dg) + (off & 0xFFFF);
}
pub fn dsMut(off: u32) [*]u8 {
    return @as([*]u8, &globals.globals.s_dg) + (off & 0xFFFF);
}
pub fn dsW8(off: u32, v: u8) void {
    globals.globals.s_dg[off & 0xFFFF] = v;
}
pub fn dsW16(off: u32, v: u16) void {
    globals.globals.s_dg[off & 0xFFFF] = @truncate(v);
    globals.globals.s_dg[(off +% 1) & 0xFFFF] = @truncate(v >> 8);
}
pub fn dsS16(off: u32) i16 {
    return @bitCast(dsU16(off));
}

// ---- typed fields of the game's records ----

pub fn get_province(p: i32) ds.province_struct {
    const start = ds.PROVINCES +% 32 *% @as(u32, @intCast(p));
    return @bitCast(globals.globals.s_dg[start..start+32][0..32].*);
}

pub fn write_province(p: i32, province: ds.province_struct) void {
    const start = ds.PROVINCES +% 32 *% @as(u32, @intCast(p));
    const bytes: [32]u8 = @bitCast(province);
    @memcpy(globals.globals.s_dg[start..start+32], &bytes);
}

pub fn get_commander(c: i32) ds.commander_struct {
    const start = ds.COMMANDERS +% 6 *% @as(u32, @intCast(c));
    return @bitCast(globals.globals.s_dg[start..start+6][0..6].*);
}

pub fn write_commander(c: i32, commander: ds.commander_struct) void {
    const start = ds.COMMANDERS +% 6 *% @as(u32, @intCast(c));
    const bytes: [6]u8 = @bitCast(commander);
    @memcpy(globals.globals.s_dg[start..start+6], &bytes);
}

pub fn get_neighbours(loc: i32) [8]u8 {
    const start = ds.NEIGHBOURS +% 8 *% @as(u32, @intCast(loc));
    return globals.globals.s_dg[start..start+8][0..8].*;
}

pub fn get_legion(l: i32) ds.legion_struct {
    const start = ds.LEGIONS +% 20 *% @as(u32, @intCast(l));
    return @bitCast(globals.globals.s_dg[start..start+20][0..20].*);
}

pub fn write_legion(l: i32, legion: ds.legion_struct) void {
    const start = ds.LEGIONS +% 20 *% @as(u32, @intCast(l));
    const bytes: [20]u8 = @bitCast(legion);
    @memcpy(globals.globals.s_dg[start..start+20], &bytes);
}

pub fn get_fleet(f: i32) ds.fleet_struct {
    const start = ds.FLEETS +% 12 *% @as(u32, @intCast(f));
    return @bitCast(globals.globals.s_dg[start..start+12][0..12].*);
}

pub fn write_fleet(f: i32, fleet: ds.fleet_struct) void {
    const start = ds.FLEETS +% 12 *% @as(u32, @intCast(f));
    const bytes: [12]u8 = @bitCast(fleet);
    @memcpy(globals.globals.s_dg[start..start+12], &bytes);
}

pub fn get_enemy(e: i32) ds.enemy_struct {
    const start = ds.ENEMIES +% 14 *% @as(u32, @intCast(e));
    return @bitCast(globals.globals.s_dg[start..start+14][0..14].*);
}

pub fn write_enemy(e: i32, enemy: ds.enemy_struct) void {
    const start = ds.ENEMIES +% 14 *% @as(u32, @intCast(e));
    const bytes: [14]u8 = @bitCast(enemy);
    @memcpy(globals.globals.s_dg[start..start+14], &bytes);
}

pub fn legionType(i: i32) ds.LegionType {
    return @enumFromInt(dsU8(ds.LEG(i, ds.LG_TYPE)));
}
pub fn setLegionType(i: i32, v: ds.LegionType) void {
    dsW8(ds.LEG(i, ds.LG_TYPE), @intFromEnum(v));
}
pub fn legionStatus(i: i32) ds.UnitStatus {
    return @enumFromInt(dsU8(ds.LEG(i, ds.LG_STATUS)));
}
pub fn setLegionStatus(i: i32, v: ds.UnitStatus) void {
    dsW8(ds.LEG(i, ds.LG_STATUS), @intFromEnum(v));
}
pub fn fleetStatus(f: i32) ds.UnitStatus {
    return @enumFromInt(dsU8(ds.FLT(f, ds.FL_STATUS)));
}
pub fn setFleetStatus(f: i32, v: ds.UnitStatus) void {
    dsW8(ds.FLT(f, ds.FL_STATUS), @intFromEnum(v));
}

/// The difficulty level chosen for one of the games.
pub fn difficulty(g: ds.Game) u8 {
    return dsU8(ds.DIFFICULTY + @as(u32, @intFromEnum(g)));
}
pub fn setDifficulty(g: ds.Game, level: u8) void {
    dsW8(ds.DIFFICULTY + @as(u32, @intFromEnum(g)), level);
}

// ---- save games: serialisation table SAVE_TABLE {u16 address, u16 size}, size 0 ends ----

/// Size of a save game: the sum of the save block sizes.
fn saveSize() usize {
    var n: usize = 0;
    var p: u32 = ds.SAVE_TABLE;
    while (dsU16(p + 2) != 0) : (p += 4) n += dsU16(p + 2);
    return n;
}

/// Restores the game state from a save image in memory (size and version checked first).
pub fn gameLoadBuffer(b: []const u8) bool { // scatter, root 0x760C; version check 0x7A78
    if (b.len != saveSize() or !std.mem.eql(u8, b[0..ds.SAVE_VERSION_LEN], dsPtr(ds.SAVE_VERSION)[0..ds.SAVE_VERSION_LEN]))
        return false;
    var pos: usize = 0;
    var p: u32 = ds.SAVE_TABLE;
    while (dsU16(p + 2) != 0) : (p += 4) {
        const len = dsU16(p + 2);
        @memcpy(dsMut(dsU16(p))[0..len], b[pos..][0..len]);
        pos += len;
    }
    return true;
}

/// Loads a save game: checks size and version, then copies each save block back into DGROUP.
pub fn gameLoadFile(name: []const u8) bool {
    const b = readFile(name) orelse return false;
    defer sys.free(b);
    return gameLoadBuffer(b);
}

/// Writes a save game: the save blocks listed in SAVE_TABLE, back to back, to name in the game
/// folder.
pub fn gameSaveFile(name: []const u8) bool { // gather, root 0x75C7
    var path: [1400]u8 = undefined;
    const p = join(&path, &.{ dataDir(), "/", name });
    const f = sys.create(p) orelse return false;
    defer sys.close(f);
    var t: u32 = ds.SAVE_TABLE;
    var ok = true;
    while (dsU16(t + 2) != 0) : (t += 4) ok = sys.write(f, dsPtr(dsU16(t))[0..dsU16(t + 2)]) and ok;
    return ok;
}

// ---- LZSS: exact behaviour of root 0x01DC ----

var s_ring: [RING_SIZE]u8 = @splat(0); // DS:0xB060; the tail survives between calls

/// Unpacks LZSS data (4 KB ring, 12-bit positions) exactly like the original; returns the bytes
/// written (also those beyond dst.len, which are dropped).
pub fn lzssDecode(src: []const u8, dst: []u8) usize {
    const n = src.len;
    const cap = dst.len;
    @memset(s_ring[0..RING_CLEARED], ' ');
    var r: usize = RING_START;
    var flags: u32 = 0;
    var i: usize = 0;
    var o: usize = 0;
    while (true) {
        flags >>= 1;
        if (flags & 0x100 == 0) {
            if (i >= n) break;
            flags = @as(u32, src[i]) | 0xFF00;
            i += 1;
        }
        if (flags & 1 != 0) { // a literal byte
            if (i >= n) break;
            const ch = src[i];
            i += 1;
            if (o < cap) dst[o] = ch;
            o += 1;
            s_ring[r] = ch;
            r = (r + 1) & RING_MASK;
        } else { // a copy from the ring: 12-bit position, 4-bit length
            if (i + 1 >= n) break;
            var p: usize = @as(usize, src[i]) | @as(usize, src[i + 1] & 0xF0) << 4;
            var len: usize = (src[i + 1] & 0x0F) + MIN_MATCH;
            i += 2;
            while (len > 0) : (len -= 1) {
                const ch = s_ring[p & RING_MASK];
                p += 1;
                if (o < cap) dst[o] = ch;
                o += 1;
                s_ring[r] = ch;
                r = (r + 1) & RING_MASK;
            }
        }
    }
    return o;
}

// ---- archives ----

/// Reads a little-endian u32.
fn le32(b: [*]const u8) u32 {
    return @as(u32, b[0]) | @as(u32, b[1]) << 8 | @as(u32, b[2]) << 16 | @as(u32, b[3]) << 24;
}

/// Opens an archive (NAME.DIR + NAME.DAT) from the game folder; false if it is missing or damaged.
pub fn arcOpen(a: *T.Archive, base: []const u8) bool {
    var name: [64]u8 = undefined;
    a.* = .{};
    const dir = readFile(join(&name, &.{ base, ".DIR" }));
    defer sys.free(dir);
    const dat = readFile(join(&name, &.{ base, ".DAT" }));
    if (dir == null or dat == null or dir.?.len % DIR_ENTRY_SIZE != 0 or dat.?.len < 4 or
        !std.mem.eql(u8, dat.?[0..4], ARC_MAGIC))
    {
        sys.free(dat);
        return false;
    }
    const ent = sys.allocZeroed(T.ArcEntry, dir.?.len / DIR_ENTRY_SIZE) orelse {
        sys.free(dat);
        return false;
    };
    for (ent, 0..) |*entry, k| {
        const e = dir.?[DIR_ENTRY_SIZE * k ..][0..DIR_ENTRY_SIZE];
        entry.off = le32(e);
        entry.size = @as(u16, e[4]) | @as(u16, e[5]) << 8;
        @memcpy(entry.name[0..DIR_NAME_LEN], e[DIR_NAME..][0..DIR_NAME_LEN]);
        entry.name[DIR_NAME_LEN] = 0;
        entry.flags = e[DIR_FLAGS];
    }
    a.* = .{ .dat = dat.?, .ent = ent };
    return true;
}

/// Frees an archive.
pub fn arcClose(a: *T.Archive) void {
    sys.free(a.dat);
    sys.free(a.ent);
    a.* = .{};
}

/// Finds a member of an archive by name (case-insensitive); null if absent.
pub fn arcFind(a: *const T.Archive, member: []const u8) ?*const T.ArcEntry {
    const want = member;
    for (a.ent) |*e| {
        if (std.ascii.eqlIgnoreCase(std.mem.sliceTo(&e.name, 0), want)) return e;
    }
    return null;
}

/// The packed bytes of an archive member (null if they lie outside the .DAT file).
fn memberBytes(a: *const T.Archive, e: *const T.ArcEntry) ?[]const u8 {
    if (@as(usize, e.off) + e.size > a.dat.len) return null;
    return a.dat[e.off..][0..e.size];
}

/// Loads an archive member into a new buffer (free with sys.free): raw for flags 0, u32 size +
/// LZSS for 0x80 (.LZW); CBM pictures go through picLoad.
pub fn arcLoad(a: *const T.Archive, member: []const u8) ?[]u8 {
    const e = arcFind(a, member) orelse return null;
    const b = memberBytes(a, e) orelse return null;
    if (e.flags & ARC_LZSS != 0) {
        const out = sys.alloc(u8, le32(b.ptr)) orelse return null;
        _ = lzssDecode(b[@min(b.len, 4)..], out);
        return out;
    }
    const out = sys.alloc(u8, b.len) orelse return null;
    @memcpy(out, b);
    return out;
}

/// Fills a Pic from a 14-byte picture/sprite header (size, hotspot, colour key, LUT).
fn picFromHeader(p: *T.Pic, h: [*]const u8) void {
    p.w = @bitCast(@as(u16, h[0]) | @as(u16, h[1]) << 8);
    p.x = @bitCast(@as(u16, h[2]) | @as(u16, h[3]) << 8);
    p.y = @bitCast(@as(u16, h[4]) | @as(u16, h[5]) << 8);
    p.bpr = h[6];
    p.h = h[7];
    p.key = h[8];
    p.lut = h[9];
}

/// Loads one CBM picture from an archive, unpacking it if needed; false on failure.
pub fn picLoad(pf: *T.PicFile, a: *const T.Archive, member: []const u8) bool {
    pf.* = .{};
    const e = arcFind(a, member) orelse return false;
    const b = memberBytes(a, e) orelse return false;
    if (b.len < PIC_HDR_SIZE) return false;
    picFromHeader(&pf.pic, b.ptr);
    const mem = sys.allocZeroed(u8, @as(usize, pf.pic.bpr) * pf.pic.h) orelse return false;
    const packed_bytes = b[PIC_HDR_SIZE..];
    if (e.flags & ARC_LZSS != 0) {
        _ = lzssDecode(packed_bytes, mem);
    } else {
        const k = @min(mem.len, packed_bytes.len);
        @memcpy(mem[0..k], packed_bytes[0..k]);
    }
    pf.mem = mem;
    pf.pic.pix = mem.ptr;
    return true;
}

/// Frees a loaded picture.
pub fn picFree(p: *T.PicFile) void {
    sys.free(p.mem);
    p.* = .{};
}

/// Loads a sprite set (xxxHDR.LZW headers + xxxDAT.LZW pixels) from an archive.
pub fn spritesLoad(s: *T.SpriteSet, a: *const T.Archive, base: []const u8) bool {
    var hn: [32]u8 = undefined;
    var dn: [32]u8 = undefined;
    s.* = .{};
    const hdr = arcLoad(a, join(&hn, &.{ base, "HDR.LZW" }));
    const dat = arcLoad(a, join(&dn, &.{ base, "DAT.LZW" }));
    const frames = if (hdr != null and dat != null) sys.allocZeroed(T.Pic, hdr.?.len / PIC_HDR_SIZE) else null;
    if (frames == null) {
        sys.free(hdr);
        sys.free(dat);
        return false;
    }
    s.* = .{ .frames = frames.?, .hdr = hdr.?, .dat = dat.? };
    for (s.frames, 0..) |*f, k| {
        const h = s.hdr.ptr + PIC_HDR_SIZE * k;
        picFromHeader(f, h);
        const off: usize = le32(h + SPR_DATA_OFF);
        const need = @as(usize, f.bpr) * f.h;
        f.pix = if (off >= SPR_OFF_BIAS and off - SPR_OFF_BIAS + need <= s.dat.len) s.dat.ptr + off - SPR_OFF_BIAS else null;
    }
    return true;
}

/// Frees a sprite set.
pub fn spritesFree(s: *T.SpriteSet) void {
    sys.free(s.frames);
    sys.free(s.hdr);
    sys.free(s.dat);
    s.* = .{};
}
