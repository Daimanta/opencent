//! Headless platform for testing: virtual time, scripted input.
//! With $CENT_OUT set it writes every 2nd frame as raw RGB24 to $CENT_OUT.rgb (320x200) and the
//! audio as raw s16le mono to $CENT_OUT.pcm, e.g. for:
//!   ffmpeg -f rawvideo -pix_fmt rgb24 -s 320x200 -r 36.415 -i out.rgb \
//!          -f s16le -ar 44100 -ac 1 -i out.pcm out.mp4
//! $CENT_KEY_AT=<tick> simulates one key press at that tick; $CENT_EXIT_AT=<tick> quits;
//! $CENT_MOUSE=x,y sets the mouse position.
//! $CENT_EVENTS="t:kNN;t:cX,Y;..." scripts input: at tick t press key NN (decimal) or move the
//! mouse to X,Y and click (button held for 2 ticks); t:rX,Y right-clicks; t:hN holds the
//! direction bits N (DIR_x) from tick t on.
//! At exit it prints FNV-1a hashes of all frames and of the audio (the regression tests compare
//! these). $CENT_SHOT=t1,t2,... writes the frames at those ticks as shot_<t>.ppm into the
//! current folder (for writing test scripts).

const std = @import("std");
const E = @import("engine.zig");
const sys = @import("sys.zig");
const G = E.gfx_vars;

const FNV_BASIS: u64 = 1469598103934665603;

var s_rgb: ?sys.File = null;
var s_pcm: ?sys.File = null;
var s_hframe: u64 = FNV_BASIS;
var s_haudio: u64 = FNV_BASIS;
var s_shots: [64]i64 = undefined;
var s_nshots: usize = 0;
var s_tick: u32 = 0;
var s_rate: i32 = 0;
var s_acc: f64 = 0;
var s_cb: ?E.AudioCallback = null;
var s_key_at: i64 = -1;
var s_exit_at: i64 = -1;
var s_mx: i32 = 160;
var s_my: i32 = 100;
const Event = struct { t: i64, kind: u8, a: i32, b: i32 };
var s_ev: [256]Event = undefined;
var s_nev: usize = 0;
var s_trace: bool = false;

/// FNV-1a over a buffer, continuing hash h.
fn fnv(h0: u64, bytes: []const u8) u64 {
    var h = h0;
    for (bytes) |b| {
        h ^= b;
        h *%= 1099511628211;
    }
    return h;
}

/// A small cursor over an environment string with the number parsing of sscanf/strtol.
const Scan = struct {
    s: []const u8,
    i: usize = 0,

    fn peek(self: *const Scan) u8 {
        return if (self.i < self.s.len) self.s[self.i] else 0;
    }
    /// Like %ld / %d: optional whitespace and sign, then at least one digit; null if none.
    fn int(self: *Scan) ?i64 {
        var j = self.i;
        while (j < self.s.len and std.ascii.isWhitespace(self.s[j])) j += 1;
        var neg = false;
        if (j < self.s.len and (self.s[j] == '-' or self.s[j] == '+')) {
            neg = self.s[j] == '-';
            j += 1;
        }
        const start = j;
        var v: i64 = 0;
        while (j < self.s.len and std.ascii.isDigit(self.s[j])) : (j += 1) v = v *% 10 +% (self.s[j] - '0');
        if (j == start) return null;
        self.i = j;
        return if (neg) -%v else v;
    }
};

/// atol: the leading number of s, 0 if none.
fn atol(s: []const u8) i64 {
    var sc: Scan = .{ .s = s };
    return sc.int() orelse 0;
}

/// Headless start: reads CENT_OUT / CENT_KEY_AT / CENT_EXIT_AT / CENT_MOUSE / CENT_EVENTS /
/// CENT_SHOT and opens the output files when CENT_OUT is set.
pub fn platInit(title: []const u8, rate: i32, cb: ?E.AudioCallback) bool {
    _ = title;
    const o = sys.getenv("CENT_OUT");
    if (o) |out| {
        var p: E.Text(512) = .{};
        s_rgb = sys.create(p.append(out).append(".rgb").z());
        p = .{};
        s_pcm = sys.create(p.append(out).append(".pcm").z());
    }
    if (sys.getenv("CENT_KEY_AT")) |k| s_key_at = atol(k);
    if (sys.getenv("CENT_EXIT_AT")) |k| s_exit_at = atol(k);
    if (sys.getenv("CENT_MOUSE")) |k| { // "%d,%d"
        var sc: Scan = .{ .s = k };
        if (sc.int()) |x| {
            s_mx = @truncate(x);
            if (sc.peek() == ',') {
                sc.i += 1;
                if (sc.int()) |y| s_my = @truncate(y);
            }
        }
    }
    if (sys.getenv("CENT_EVENTS")) |k| { // t:<kind><a>[,<b>][;...]
        var sc: Scan = .{ .s = k };
        while (sc.peek() != 0 and s_nev < s_ev.len) {
            const t = sc.int() orelse break;
            if (sc.peek() != ':') break;
            sc.i += 1;
            const kind = sc.peek();
            if (kind == 0) break;
            sc.i += 1;
            const a = sc.int() orelse break;
            var b: i64 = 0;
            if (sc.peek() == ',') {
                sc.i += 1;
                b = sc.int() orelse 0;
            }
            s_ev[s_nev] = .{ .t = t, .kind = kind, .a = @truncate(a), .b = @truncate(b) };
            s_nev += 1;
            if (sc.peek() == ';') sc.i += 1;
        }
    }
    s_rate = rate;
    s_cb = cb;
    if (sys.getenv("CENT_SHOT")) |k| { // t1,t2,...
        var sc: Scan = .{ .s = k };
        while (sc.peek() != 0 and s_nshots < s_shots.len) {
            const t = sc.int() orelse break;
            s_shots[s_nshots] = t;
            s_nshots += 1;
            if (sc.peek() == ',') sc.i += 1;
        }
    }
    s_trace = sys.getenv("CENT_TRACE") != null;
    return if (o != null) s_rgb != null and s_pcm != null else true;
}

/// Closes the dump files and prints the tick count and the hashes.
pub fn platShutdown() void {
    if (s_rgb) |f| sys.close(f);
    if (s_pcm) |f| sys.close(f);
    s_rgb = null;
    s_pcm = null;
    var buf: [128]u8 = undefined;
    const secs = @as(f64, @floatFromInt(s_tick)) / E.TICK_HZ;
    sys.err(std.fmt.bufPrint(&buf, "opencent-headless {s}: {d} ticks ({d:.1} s)\n", .{ @import("build_options").version, s_tick, secs }) catch unreachable);
    sys.out(std.fmt.bufPrint(&buf, "frames {x:0>16} audio {x:0>16} ticks {d}\n", .{ s_hframe, s_haudio, s_tick }) catch unreachable);
}

/// Hashes every other frame as RGB24 and writes it to the dump file and the requested shots.
pub fn platPresent() void {
    if (s_tick & 1 != 0) return;
    const S = struct {
        var rgb: [E.SCR_W * E.SCR_H * 3]u8 = undefined;
    };
    const rgb = &S.rgb;
    for (G.g_fb, 0..) |px, i| {
        const col = G.g_pal[px];
        for (0..3) |k| rgb[3 * i + k] = col[k] << 2 | col[k] >> 4;
    }
    s_hframe = fnv(s_hframe, rgb);
    if (s_trace) {
        var buf: [80]u8 = undefined;
        sys.err(std.fmt.bufPrint(&buf, "{d} {x:0>16} {x:0>16}\n", .{ s_tick, fnv(FNV_BASIS, rgb), s_haudio }) catch unreachable);
    }
    if (s_rgb) |f| _ = sys.write(f, rgb);
    for (s_shots[0..s_nshots]) |*shot| {
        if (shot.* != s_tick and shot.* != @as(i64, s_tick) + 1) continue;
        var name: E.Text(32) = .{};
        if (sys.create(name.append("shot_").d(shot.*).append(".ppm").z())) |f| {
            const hdr = std.fmt.comptimePrint("P6\n{d} {d}\n255\n", .{ E.SCR_W, E.SCR_H });
            _ = sys.write(f, hdr);
            _ = sys.write(f, rgb);
            sys.close(f);
        }
        shot.* = -1;
    }
}

/// Scripted keys from CENT_EVENTS (and CENT_KEY_AT); -1 at CENT_EXIT_AT to quit.
pub fn platPollKey() i32 {
    if (s_exit_at >= 0 and s_tick >= s_exit_at) return -1;
    if (s_key_at >= 0 and s_tick == s_key_at) return ' ';
    for (s_ev[0..s_nev]) |ev|
        if (ev.kind == 'k' and ev.t == s_tick) return ev.a;
    return 0;
}

/// Scripted mouse position and buttons from CENT_EVENTS.
pub fn platMouse(x: *i32, y: *i32) i32 {
    var b: i32 = 0;
    for (s_ev[0..s_nev]) |ev| {
        if ((ev.kind == 'c' or ev.kind == 'r') and s_tick >= ev.t) {
            s_mx = ev.a;
            s_my = ev.b;
            if (s_tick < ev.t + 2) b = if (ev.kind == 'r') 2 else 1;
        }
    }
    x.* = s_mx;
    y.* = s_my;
    return b;
}

/// No window options in the headless build.
pub fn platConfigure(scale: i32, fullscreen: i32, aspect: i32) void {
    _ = .{ scale, fullscreen, aspect };
}

/// Moves the scripted mouse.
pub fn platMouseWarp(x: i32, y: i32) void {
    s_mx = x;
    s_my = y;
}

/// Scripted held direction keys: t:hN holds the direction bits N from tick t.
pub fn platDirs() E.Dirs {
    var d: u8 = 0;
    for (s_ev[0..s_nev]) |ev|
        if (ev.kind == 'h' and s_tick >= ev.t) {
            d = @truncate(@as(u32, @bitCast(ev.a)));
        };
    return @bitCast(d);
}

/// Headless time: one tick per platWait.
pub fn platTicks() u32 {
    return s_tick;
}

/// Advances one tick and renders that tick's audio (hashed and written to the dump file).
pub fn platWait() void {
    const S = struct {
        var buf: [4096]i16 = @splat(0);
    };
    s_acc += @as(f64, @floatFromInt(s_rate)) / E.TICK_HZ;
    var n: usize = @intFromFloat(s_acc);
    s_acc -= @floatFromInt(n);
    if (n > S.buf.len) n = S.buf.len;
    if (s_cb) |cb| cb(S.buf[0..n]);
    const bytes = std.mem.sliceAsBytes(S.buf[0..n]);
    s_haudio = fnv(s_haudio, bytes);
    if (s_pcm) |f| _ = sys.write(f, bytes);
    s_tick +%= 1;
}

/// No audio thread in the headless build.
pub fn platLockAudio(lock: i32) void {
    _ = lock;
}

/// Errors go to stderr.
pub fn platError(msg: []const u8) void {
    sys.err(msg);
    sys.err("\n");
}

/// No executable folder in the headless build.
pub fn platBasePath() ?[]const u8 {
    return null;
}
