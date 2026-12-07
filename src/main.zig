//! OpenCent, a native reimplementation of Centurion: Defender of Rome: entry point.
//! usage: opencent GAME_DIR [--skip-intro] [--load N] [--scale N] [--fullscreen] [--no-aspect]
//!        opencent --version
//!   GAME_DIR: folder with CENTURIO.EXE, OVL0.OVL and the .DIR/.DAT files
//!   --load N: start from save slot N (N.CSV in GAME_DIR)
//!   --scale N: window size N x 320 (default 3); --fullscreen; --no-aspect: square pixels
//!   (F11 / Alt+Enter toggles fullscreen and F12 the aspect correction while playing)
//!
//! This is the root file of both executables; build_options.headless picks the platform layer
//! (plat_headless.zig or plat_sdl.zig, see engine.zig).

const std = @import("std");
const E = @import("engine.zig");
const ds = @import("ds.zig");
const sys = @import("sys.zig");
const globals = @import("globals.zig");
const text_import = @import("text.zig");
const sttx = @import("translations/static.zig");

const SAMPLE_RATE = 44100;

/// No signal stack in the SDL build. The std's default is a 256 KB thread-local array, so every
/// thread needs more than 256 KB of stack for its TLS; SDL2's PulseAudio driver starts a thread
/// with exactly 256 KB, pthread_create fails, and SDL_Init then waits for that thread forever
/// (no window appears). The only loss: no stack trace when a stack overflow faults.
pub const std_options: std.Options = .{
    .signal_stack_size = if (@import("build_options").headless) (std.Options{}).signal_stack_size else null,
};

/// Program name and version (the window title, --version).
pub const TITLE = "OpenCent " ++ @import("build_options").version;

/// True if dir contains the game data (OVL0.OVL).
fn hasGame(dir: []const u8) bool {
    var path: E.Text(1200) = .{};
    return sys.exists(path.append(dir).append("/OVL0.OVL").z());
}

/// No folder given: the current folder, else the executable's folder and up to three folders
/// above it (zig-out/bin inside port/ inside the game folder).
fn findGameDir(buf: *E.Text(1100)) ?[]const u8 {
    if (hasGame(".")) return ".";
    const base = E.platBasePath() orelse return null;
    _ = buf.append(base);
    for (0..4) |_| {
        if (hasGame(buf.buf[0..buf.len])) return buf.z();
        if (buf.len + 4 >= buf.buf.len) break;
        if (buf.len != 0 and buf.buf[buf.len - 1] != '/' and buf.buf[buf.len - 1] != '\\') buf.ch('/');
        _ = buf.append("..");
    }
    return null;
}

/// atoi: the leading decimal number of s (0 if none).
fn atoi(s: []const u8) i32 {
    var i: usize = 0;
    while (i < s.len and std.ascii.isWhitespace(s[i])) i += 1;
    var neg = false;
    if (i < s.len and (s[i] == '-' or s[i] == '+')) {
        neg = s[i] == '-';
        i += 1;
    }
    var v: i32 = 0;
    while (i < s.len and std.ascii.isDigit(s[i])) : (i += 1) v = v *% 10 +% (s[i] - '0');
    return if (neg) -%v else v;
}

/// Entry point: finds the game data, sets up graphics, music and the window, then runs the intro
/// and the map.
pub fn main(init: std.process.Init) u8 {
    globals.globals.init = init;
    return run(globals.globals.init) catch {
        E.platError("out of memory");
        return 1;
    };
}

fn run(init: std.process.Init) !u8 {
    var dir: ?[]const u8 = null;
    var skip_intro = false;
    var load_slot: i32 = -1;
    var scale: i32 = 3;
    var full: i32 = 0;
    var aspect: i32 = 1;
    var it = try init.minimal.args.iterateAllocator(init.arena.allocator()); // lives until exit
    _ = it.next(); // program name
    while (it.next()) |arg| {
        if (std.mem.eql(u8, arg, "--version")) {
            sys.out(TITLE ++ "\n");
            return 0;
        } else if (std.mem.eql(u8, arg, "--skip-intro")) {
            skip_intro = true;
        } else if (std.mem.eql(u8, arg, "--load")) {
            if (it.next()) |v| load_slot = atoi(v) else dir = arg;
        } else if (std.mem.eql(u8, arg, "--scale")) {
            if (it.next()) |v| scale = atoi(v) else dir = arg;
        } else if (std.mem.eql(u8, arg, "--fullscreen")) {
            full = 1;
        } else if (std.mem.eql(u8, arg, "--no-aspect")) {
            aspect = 0;
        } else {
            dir = arg;
        }
    }
    var dir_buf: E.Text(1100) = .{};
    if (dir == null) dir = findGameDir(&dir_buf);
    if (dir == null or !E.dataInit(dir.?)) {
        var m: E.Text(1400) = .{};
        _ = m.append("Cannot find the game data (OVL0.OVL) in ")
            .append(dir orelse "this folder or the folders above the program")
            .append(".\n\nusage: opencent GAME_DIR [--skip-intro] [--load N] [--scale N] [--fullscreen] [--no-aspect]");
        E.platError(m.z());
        return 1;
    }
    E.gfxInit();
    var cent: E.Archive = undefined;
    if (!E.arcOpen(&cent, "CENT")) {
        var m: E.Text(1200) = .{};
        E.platError(m.append("cannot open CENT.DIR/DAT in ").append(dir.?).z());
        return 1;
    }
    const cmap = E.arcLoad(&cent, "cmap.bin"); // VGA DAC values, ovl1 0xB23A
    E.arcClose(&cent);
    if (cmap) |p| {
        E.gfxLoadPalette(p);
        sys.free(p);
    }

    E.fontSelect(ds.FONT_MAIN);
    if (!E.musicInit(SAMPLE_RATE)) {
        sys.err("warning: no AdLib driver, music disabled\n");
    } else {
        E.dsW8(ds.MUSIC_ON, 0xFF); // root 0x5EC6; Ctrl+S toggles in DOS
    }
    E.platConfigure(scale, full, aspect);
    if (!E.platInit(TITLE, SAMPLE_RATE, &E.musicRender)) return 1;

    if (load_slot >= 0) {
        var name: E.Text(16) = .{};
        if (!E.gameLoadFile(name.d(load_slot).append(".CSV").z())) {
            var m: E.Text(48) = .{};
            sys.err(m.append("could not load ").append(name.z()).append("\n").z());
        }
    }
    _ = E.uiInit();
    E.rngSeed();
    const run_part = sys.getenv("CENT_RUN"); // tests: start a part directly
    if (run_part != null and std.mem.eql(u8, run_part.?, "end_summary")) {
        E.endSummary();
    } else {
        if (!skip_intro) _ = E.introRun();
        if (!E.intro_vars.g_quit) _ = E.mapRun();
    }
    if (sys.getenv("CENT_DUMP")) |dump| { // debugging: write DGROUP on exit
        if (sys.create(dump)) |f| {
            _ = sys.write(f, E.dsPtr(0)[0..ds.DGROUP_SIZE]);
            sys.close(f);
        }
    }

    E.platShutdown();
    return 0;
}
