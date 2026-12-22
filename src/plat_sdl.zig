//! SDL2 platform: window (320x200 scaled, 4:3 by default), 72.83 Hz timing, audio callback,
//! keyboard. F11 or Alt+Enter: fullscreen; F12: 4:3 aspect / square pixels.

const std = @import("std");
const E = @import("engine.zig");
const sys = @import("sys.zig");
const S = @import("sdl.zig");
const G = E.gfx_vars;

var s_win: ?*S.Window = null;
var s_ren: ?*S.Renderer = null;
var s_tex: ?*S.Texture = null;
var s_audio: S.AudioDeviceID = 0;
var s_cb: ?E.AudioCallback = null;
var s_t0: u64 = 0;
var s_freq: u64 = 1;
var s_mx: i32 = 160;
var s_my: i32 = 100;
var s_mb: i32 = 0;
var s_mb_release: i32 = 0; // buttons to release at the next poll
var s_scale: i32 = 3; // --scale N
var s_full: bool = false; // --fullscreen
var s_aspect: bool = true; // not --no-aspect

/// Sets the window options before platInit (scale, fullscreen, 4:3 aspect).
pub fn platConfigure(scale: i32, fullscreen: i32, aspect: i32) void {
    if (scale >= 1 and scale <= 8) s_scale = scale;
    s_full = fullscreen != 0;
    s_aspect = aspect != 0;
}

/// Logical window height: 240 with 4:3 aspect correction (like a CRT), else 200.
fn logicalH() i32 {
    return if (s_aspect) E.SCR_H * 6 / 5 else E.SCR_H;
}
fn toGameY(y: i32) i32 {
    return if (s_aspect) @divTrunc(y * 5, 6) else y;
}

/// Applies the aspect setting to the renderer.
fn applyAspect() void {
    _ = S.SDL_RenderSetLogicalSize(s_ren, E.SCR_W, logicalH());
}

/// Switches between a window and desktop fullscreen.
fn toggleFullscreen() void {
    s_full = !s_full;
    _ = S.SDL_SetWindowFullscreen(s_win, if (s_full) S.WINDOW_FULLSCREEN_DESKTOP else 0);
}

/// SDL audio callback: forwards to the game's audio callback (16-bit mono).
fn audioThunk(ud: ?*anyopaque, stream: [*]u8, len: i32) callconv(.c) void {
    _ = ud;
    if (s_cb) |cb| {
        const samples: [*]i16 = @ptrCast(@alignCast(stream));
        cb(samples[0..@intCast(@divTrunc(len, 2))]);
    } else {
        @memset(stream[0..@intCast(len)], 0);
    }
}

/// Shows "what: <SDL error>".
fn sdlError(what: []const u8) void {
    var m: E.Text(300) = .{};
    E.platError(m.append(what).append(std.mem.span(S.SDL_GetError())).z());
}

/// Opens the window, renderer, streaming texture and audio device; false on failure (with a
/// message box).
pub fn platInit(title: []const u8, rate: i32, cb: ?E.AudioCallback) bool {
    if (S.SDL_Init(S.INIT_VIDEO | S.INIT_AUDIO | S.INIT_TIMER) != 0) {
        sdlError("SDL_Init failed: ");
        return false;
    }
    var t: E.Text(128) = .{};
    s_win = S.SDL_CreateWindow(t.append(title).z(), S.WINDOWPOS_CENTERED, S.WINDOWPOS_CENTERED, E.SCR_W * s_scale, logicalH() * s_scale, S.WINDOW_RESIZABLE | (if (s_full) S.WINDOW_FULLSCREEN_DESKTOP else 0));
    s_ren = S.SDL_CreateRenderer(s_win, -1, S.RENDERER_PRESENTVSYNC);
    if (s_win == null or s_ren == null) {
        sdlError("cannot open the window: ");
        return false;
    }
    applyAspect();
    s_tex = S.SDL_CreateTexture(s_ren, S.PIXELFORMAT_ARGB8888, S.TEXTUREACCESS_STREAMING, E.SCR_W, E.SCR_H);

    s_cb = cb;
    const want: S.AudioSpec = .{ .freq = rate, .format = S.AUDIO_S16SYS, .channels = 1, .samples = 1024, .callback = &audioThunk };
    var have: S.AudioSpec = .{};
    s_audio = S.SDL_OpenAudioDevice(null, 0, &want, &have, 0);
    if (s_audio != 0) S.SDL_PauseAudioDevice(s_audio, 0) else S.SDL_Log("no audio: %s", S.SDL_GetError());

    _ = S.SDL_ShowCursor(S.DISABLE); // the game draws its own cursor
    s_freq = S.SDL_GetPerformanceFrequency();
    s_t0 = S.SDL_GetPerformanceCounter();
    return true;
}

/// Closes audio and destroys the window.
pub fn platShutdown() void {
    if (s_audio != 0) S.SDL_CloseAudioDevice(s_audio);
    S.SDL_DestroyTexture(s_tex);
    S.SDL_DestroyRenderer(s_ren);
    S.SDL_DestroyWindow(s_win);
    S.SDL_Quit();
}

/// Converts the 8-bit screen through the palette and shows it.
pub fn platPresent() void {
    var pixels: ?*anyopaque = null;
    var pitch: i32 = 0;
    if (S.SDL_LockTexture(s_tex, null, &pixels, &pitch) == 0) {
        var lut: [256]u32 = undefined;
        for (&lut, G.g_pal) |*l, col| {
            const r: u32 = col[0];
            const g: u32 = col[1];
            const b: u32 = col[2];
            l.* = 0xFF000000 | (r << 2 | r >> 4) << 16 | (g << 2 | g >> 4) << 8 | (b << 2 | b >> 4);
        }
        const base: [*]u8 = @ptrCast(pixels.?);
        for (0..E.SCR_H) |y| {
            const row: [*]u32 = @ptrCast(@alignCast(base + y * @as(usize, @intCast(pitch))));
            for (0..E.SCR_W) |x| row[x] = lut[G.g_fb[y * E.SCR_W + x]];
        }
        S.SDL_UnlockTexture(s_tex);
    }
    _ = S.SDL_RenderClear(s_ren);
    _ = S.SDL_RenderCopy(s_ren, s_tex, null, null);
    S.SDL_RenderPresent(s_ren);
}

/// Mouse button bit: 2 for the right button, 1 for the others.
fn buttonBit(b: u8) i32 {
    return if (b == S.BUTTON_RIGHT) 2 else 1;
}

/// Handles window and input events; returns a key (or -1 to quit); also tracks the mouse.
/// The game reads the buttons once per frame, so a press and release within one poll (a tap on
/// a trackpad) would be lost: such a release waits until the next poll.
pub fn platPollKey() i32 {
    var e: S.Event = undefined;
    var key: i32 = 0;
    var pressed: i32 = 0; // buttons pressed during this poll
    s_mb &= ~s_mb_release;
    s_mb_release = 0;
    while (S.SDL_PollEvent(&e) != 0) {
        switch (e.type) {
            S.QUIT => return -1,
            S.KEYDOWN => if (e.key.repeat == 0) {
                var k = e.key.keysym.sym;
                const mod = e.key.keysym.mod;
                if (k == S.K_F11 or ((k == S.K_RETURN or k == S.K_KP_ENTER) and mod & S.KMOD_ALT != 0)) {
                    toggleFullscreen(); // F11 or Alt+Enter
                    continue;
                }
                if (k == S.K_F12) { // 4:3 / square pixels
                    s_aspect = !s_aspect;
                    applyAspect();
                    continue;
                }
                if (k == S.K_KP_ENTER) k = 13;
                if (k >= 'a' and k <= 'z' and mod & (S.KMOD_SHIFT | S.KMOD_CAPS) != 0) k -= 32;
                key = if (k > 0 and k < 128) k else 0;
            },
            S.MOUSEMOTION => { // logical coordinates: 320 x 240 or 200
                s_mx = e.motion.x;
                s_my = toGameY(e.motion.y);
            },
            S.MOUSEBUTTONDOWN => {
                s_mx = e.button.x;
                s_my = toGameY(e.button.y);
                const bit = buttonBit(e.button.button);
                s_mb |= bit;
                pressed |= bit;
                s_mb_release &= ~bit;
            },
            S.MOUSEBUTTONUP => {
                const bit = buttonBit(e.button.button);
                if (pressed & bit != 0) s_mb_release |= bit else s_mb &= ~bit;
            },
            else => {},
        }
    }
    return key;
}

/// Keypad directions held down, like DS:0xA2 (1 right, 2 left, 4 down, 8 up): arrows, numeric
/// keypad (7 9 1 3 diagonals) or W A S D.
pub fn platDirs() E.Dirs {
    const k = S.SDL_GetKeyboardState(null);
    const held = struct {
        fn any(ks: [*]const u8, codes: []const usize) bool {
            for (codes) |c| if (ks[c] != 0) return true;
            return false;
        }
    }.any;
    return .{
        .right = held(k, &.{ S.SC_RIGHT, S.SC_KP_6, S.SC_D, S.SC_KP_9, S.SC_KP_3 }),
        .left = held(k, &.{ S.SC_LEFT, S.SC_KP_4, S.SC_A, S.SC_KP_7, S.SC_KP_1 }),
        .down = held(k, &.{ S.SC_DOWN, S.SC_KP_2, S.SC_S, S.SC_KP_1, S.SC_KP_3 }),
        .up = held(k, &.{ S.SC_UP, S.SC_KP_8, S.SC_W, S.SC_KP_7, S.SC_KP_9 }),
    };
}

/// Moves the mouse pointer to game coordinates (x, y) (root 0x066A: INT 33h fn 4).
pub fn platMouseWarp(x: i32, y: i32) void {
    var wx: i32 = 0;
    var wy: i32 = 0;
    const ly = if (s_aspect) @divTrunc(y * 6, 5) else y;
    S.SDL_RenderLogicalToWindow(s_ren, @floatFromInt(x), @floatFromInt(ly), &wx, &wy);
    S.SDL_WarpMouseInWindow(s_win, wx, wy);
    s_mx = x;
    s_my = y;
}

/// Current mouse position in game coordinates and the button state.
pub fn platMouse(x: *i32, y: *i32) i32 {
    x.* = std.math.clamp(s_mx, 0, E.SCR_W - 1);
    y.* = std.math.clamp(s_my, 0, E.SCR_H - 1);
    return s_mb;
}

/// Ticks of the original's 72.8 Hz timer since start.
pub fn platTicks() u32 {
    const dt: f64 = @floatFromInt(S.SDL_GetPerformanceCounter() -% s_t0);
    const t: u64 = @intFromFloat(dt * E.TICK_HZ / @as(f64, @floatFromInt(s_freq)));
    return @truncate(t);
}

/// Waits until the next timer tick.
pub fn platWait() void {
    const t = platTicks();
    while (platTicks() == t) S.SDL_Delay(1);
}

/// Locks or unlocks the audio thread (around changes to the music state).
pub fn platLockAudio(lock: i32) void {
    if (s_audio == 0) return;
    if (lock != 0) S.SDL_LockAudioDevice(s_audio) else S.SDL_UnlockAudioDevice(s_audio);
}

/// Errors must be visible: the windowed Windows build has no console.
pub fn platError(msg: []const u8) void {
    sys.err(msg);
    sys.err("\n");
    var m: E.Text(1500) = .{};
    _ = S.SDL_ShowSimpleMessageBox(S.MESSAGEBOX_ERROR, "Centurion", m.append(msg).z(), s_win);
}

/// The folder of the executable (from SDL; ends with a path separator, works before SDL_Init),
/// or null.
pub fn platBasePath() ?[]const u8 {
    const B = struct {
        var base: ?[*:0]u8 = null;
    };
    if (B.base == null) B.base = S.SDL_GetBasePath();
    return if (B.base) |b| std.mem.span(b) else null;
}
