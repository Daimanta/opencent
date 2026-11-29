//! The part of the SDL2 C API the port uses, declared by hand (no SDL headers are needed to
//! build). Values and struct layouts are those of SDL 2.x (SDL.h, SDL_events.h, SDL_keycode.h,
//! SDL_scancode.h, SDL_audio.h, SDL_video.h, SDL_render.h); SDL2 keeps them stable across 2.x.

const builtin = @import("builtin");

pub const Window = opaque {};
pub const Renderer = opaque {};
pub const Texture = opaque {};
pub const AudioDeviceID = u32;

pub const INIT_TIMER: u32 = 0x0001;
pub const INIT_AUDIO: u32 = 0x0010;
pub const INIT_VIDEO: u32 = 0x0020;

pub const WINDOWPOS_CENTERED: c_int = 0x2FFF0000;
pub const WINDOW_RESIZABLE: u32 = 0x00000020;
pub const WINDOW_FULLSCREEN_DESKTOP: u32 = 0x00001001;
pub const RENDERER_PRESENTVSYNC: u32 = 0x00000004;
pub const PIXELFORMAT_ARGB8888: u32 = 0x16362004;
pub const TEXTUREACCESS_STREAMING: c_int = 1;
pub const AUDIO_S16SYS: u16 = if (builtin.cpu.arch.endian() == .little) 0x8010 else 0x9010;
pub const DISABLE: c_int = 0;
pub const MESSAGEBOX_ERROR: u32 = 0x00000010;

// event types
pub const QUIT: u32 = 0x100;
pub const KEYDOWN: u32 = 0x300;
pub const MOUSEMOTION: u32 = 0x400;
pub const MOUSEBUTTONDOWN: u32 = 0x401;
pub const MOUSEBUTTONUP: u32 = 0x402;
pub const BUTTON_RIGHT: u8 = 3;

// keycodes (SDLK_*): scancode | 1 << 30 for keys without a character
pub const K_RETURN: i32 = 13;
pub const K_F11: i32 = 0x40000044;
pub const K_F12: i32 = 0x40000045;
pub const K_KP_ENTER: i32 = 0x40000058;
pub const KMOD_SHIFT: u16 = 0x0003;
pub const KMOD_ALT: u16 = 0x0300;
pub const KMOD_CAPS: u16 = 0x2000;

// scancodes (SDL_SCANCODE_*)
pub const SC_A = 4;
pub const SC_D = 7;
pub const SC_S = 22;
pub const SC_W = 26;
pub const SC_RIGHT = 79;
pub const SC_LEFT = 80;
pub const SC_DOWN = 81;
pub const SC_UP = 82;
pub const SC_KP_1 = 89;
pub const SC_KP_2 = 90;
pub const SC_KP_3 = 91;
pub const SC_KP_4 = 92;
pub const SC_KP_6 = 94;
pub const SC_KP_7 = 95;
pub const SC_KP_8 = 96;
pub const SC_KP_9 = 97;

pub const Keysym = extern struct { scancode: i32, sym: i32, mod: u16, unused: u32 };
pub const KeyboardEvent = extern struct {
    type: u32,
    timestamp: u32,
    windowID: u32,
    state: u8,
    repeat: u8,
    padding2: u8,
    padding3: u8,
    keysym: Keysym,
};
pub const MouseMotionEvent = extern struct {
    type: u32,
    timestamp: u32,
    windowID: u32,
    which: u32,
    state: u32,
    x: i32,
    y: i32,
    xrel: i32,
    yrel: i32,
};
pub const MouseButtonEvent = extern struct {
    type: u32,
    timestamp: u32,
    windowID: u32,
    which: u32,
    button: u8,
    state: u8,
    clicks: u8,
    padding1: u8,
    x: i32,
    y: i32,
};
/// SDL_Event: 56 bytes (SDL2 pads the union to that size).
pub const Event = extern union {
    type: u32,
    key: KeyboardEvent,
    motion: MouseMotionEvent,
    button: MouseButtonEvent,
    padding: [56]u8 align(8),
};

pub const AudioCallback = *const fn (userdata: ?*anyopaque, stream: [*]u8, len: c_int) callconv(.c) void;
pub const AudioSpec = extern struct {
    freq: c_int = 0,
    format: u16 = 0,
    channels: u8 = 0,
    silence: u8 = 0,
    samples: u16 = 0,
    padding: u16 = 0,
    size: u32 = 0,
    callback: ?AudioCallback = null,
    userdata: ?*anyopaque = null,
};

pub extern fn SDL_Init(flags: u32) c_int;
pub extern fn SDL_Quit() void;
pub extern fn SDL_GetError() [*:0]const u8;
pub extern fn SDL_Log(fmt: [*:0]const u8, ...) void;
pub extern fn SDL_CreateWindow(title: ?[*:0]const u8, x: c_int, y: c_int, w: c_int, h: c_int, flags: u32) ?*Window;
pub extern fn SDL_DestroyWindow(w: ?*Window) void;
pub extern fn SDL_SetWindowFullscreen(w: ?*Window, flags: u32) c_int;
pub extern fn SDL_WarpMouseInWindow(w: ?*Window, x: c_int, y: c_int) void;
pub extern fn SDL_CreateRenderer(w: ?*Window, index: c_int, flags: u32) ?*Renderer;
pub extern fn SDL_DestroyRenderer(r: ?*Renderer) void;
pub extern fn SDL_RenderSetLogicalSize(r: ?*Renderer, w: c_int, h: c_int) c_int;
pub extern fn SDL_RenderLogicalToWindow(r: ?*Renderer, lx: f32, ly: f32, wx: *c_int, wy: *c_int) void;
pub extern fn SDL_RenderClear(r: ?*Renderer) c_int;
pub extern fn SDL_RenderCopy(r: ?*Renderer, t: ?*Texture, src: ?*const anyopaque, dst: ?*const anyopaque) c_int;
pub extern fn SDL_RenderPresent(r: ?*Renderer) void;
pub extern fn SDL_CreateTexture(r: ?*Renderer, format: u32, access: c_int, w: c_int, h: c_int) ?*Texture;
pub extern fn SDL_DestroyTexture(t: ?*Texture) void;
pub extern fn SDL_LockTexture(t: ?*Texture, rect: ?*const anyopaque, pixels: *?*anyopaque, pitch: *c_int) c_int;
pub extern fn SDL_UnlockTexture(t: ?*Texture) void;
pub extern fn SDL_OpenAudioDevice(device: ?[*:0]const u8, iscapture: c_int, desired: *const AudioSpec, obtained: *AudioSpec, allowed_changes: c_int) AudioDeviceID;
pub extern fn SDL_PauseAudioDevice(dev: AudioDeviceID, pause_on: c_int) void;
pub extern fn SDL_CloseAudioDevice(dev: AudioDeviceID) void;
pub extern fn SDL_LockAudioDevice(dev: AudioDeviceID) void;
pub extern fn SDL_UnlockAudioDevice(dev: AudioDeviceID) void;
pub extern fn SDL_ShowCursor(toggle: c_int) c_int;
pub extern fn SDL_PollEvent(e: *Event) c_int;
pub extern fn SDL_GetKeyboardState(numkeys: ?*c_int) [*]const u8;
pub extern fn SDL_GetPerformanceCounter() u64;
pub extern fn SDL_GetPerformanceFrequency() u64;
pub extern fn SDL_Delay(ms: u32) void;
pub extern fn SDL_ShowSimpleMessageBox(flags: u32, title: [*:0]const u8, msg: [*:0]const u8, w: ?*Window) c_int;
pub extern fn SDL_GetBasePath() ?[*:0]u8;

comptime {
    // the layouts SDL2's own headers check (SDL_COMPILE_TIME_ASSERT)
    if (@sizeOf(Event) != 56) @compileError("SDL_Event must be 56 bytes");
    if (@offsetOf(KeyboardEvent, "keysym") != 16 or @sizeOf(Keysym) != 16) @compileError("SDL_KeyboardEvent layout");
    if (@offsetOf(MouseButtonEvent, "x") != 20 or @offsetOf(MouseMotionEvent, "x") != 20) @compileError("SDL mouse event layout");
}
