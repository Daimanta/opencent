//! Zig build for OpenCent, a native reimplementation of Centurion: Defender of Rome
//! (src/main.zig is the root of both executables).
//! Written for Zig 0.17 (the build system changed between 0.15, 0.16 and 0.17; older versions
//! will not accept this file).
//!
//!   zig build                         opencent (SDL2) in zig-out/bin
//!   zig build headless                opencent-headless (no SDL; test build)
//!   zig build check                   type-check all code (also what the game does not call)
//!   zig build run -- GAME_DIR [--skip-intro] [--load N] ...
//!   zig build -Doptimize=ReleaseFast  optimised build (default: Debug)
//!   zig build release                 stripped ReleaseFast builds for every release target in
//!                                     zig-out/release, named after the target:
//!                                     opencent-x86_64-windows.exe, ...-x86_64-linux, ...
//!                                     (and opencent-headless-<arch>-<os>)
//!   zig build release -Drelease-targets=x86_64-windows,x86_64-linux   only these targets
//!
//! Version: .version in build.zig.zon (semantic versioning), passed to the program as
//! build_options.version; -Dversion=X.Y.Z overrides it for one build.
//!
//! SDL2:
//!   Linux / macOS: found through pkg-config (install libsdl2-dev or the like).
//!   Windows: -Dsdl2=DIR, where DIR holds include/SDL2 and lib/libSDL2.a: the x86_64-w64-mingw32
//!     folder of SDL2-devel-2.x.x-mingw.zip, or an MSYS2 prefix such as C:/msys64/ucrt64.
//!     SDL2 is linked into opencent.exe, so no DLL is needed. -Dsdl2-shared=true links
//!     SDL2.dll instead (lib/libSDL2.dll.a) and copies bin/SDL2.dll next to the exe.
//!   -Dconsole=true keeps a console window on Windows (for log messages).
//!   Release builds use the same rules: x86_64 Windows links the -Dsdl2 folder, the target of
//!   this machine uses pkg-config; any other target has no SDL2 yet and its release fails with
//!   a message (the headless release builds need no SDL2 and always work).
const std = @import("std");
const zon = @import("build.zig.zon");

/// The version passed to the program (set at the start of build()).
var program_version: []const u8 = zon.version;

/// The targets `zig build release` builds, as `arch-os` (the suffix of the file names).
const release_targets = [_][]const u8{
    "x86_64-windows",
    "aarch64-windows",
    "x86_64-linux",
    "aarch64-linux",
    "x86_64-macos",
    "aarch64-macos",
};

const sdl2_windows_libs = [_][]const u8{
    "kernel32", "user32", "gdi32", "winmm", "imm32", "ole32", "oleaut32",
    "version", "uuid", "advapi32", "setupapi", "shell32", "dinput8",
};

/// How the game links SDL2 (from the command line options).
const SdlConfig = struct {
    dir: ?[]const u8, // -Dsdl2
    shared: bool, // -Dsdl2-shared
    console: bool, // -Dconsole
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const sdl: SdlConfig = .{
        .dir = b.option([]const u8, "sdl2", "SDL2 development folder (Windows): include/SDL2, lib, bin"),
        .shared = b.option(bool, "sdl2-shared", "Windows: use SDL2.dll instead of linking SDL2 into the exe") orelse false,
        .console = b.option(bool, "console", "Windows: keep a console window") orelse false,
    };
    const version = b.option([]const u8, "version", "Program version (default: .version in build.zig.zon)") orelse zon.version;
    _ = std.SemanticVersion.parse(version) catch std.process.fatal("-Dversion={s} is not a semantic version (X.Y.Z)", .{version});
    program_version = version;
    const release_only = b.option([]const u8, "release-targets", "zig build release: comma-separated arch-os list (default: all)");

    // ---- the game ------------------------------------------------------------------
    const game = addGame(b, target, optimize, sdl, "opencent", null);
    b.installArtifact(game);
    if (target.result.os.tag == .windows and sdl.shared) {
        if (sdl.dir) |dir| {
            b.getInstallStep().dependOn(&b.addInstallBinFile(
                .{ .cwd_relative = b.pathJoin(&.{ dir, "bin", "SDL2.dll" }) },
                "SDL2.dll",
            ).step);
        }
    }

    const run = b.addRunArtifact(game);
    run.step.dependOn(b.getInstallStep());
    run.addPassthruArgs(); // the arguments after `--` (0.17: b.args is gone)
    b.step("run", "Run the game (zig build run -- GAME_DIR)").dependOn(&run.step);

    // ---- the headless test build ---------------------------------------------------------
    const headless = addHeadless(b, target, optimize, "opencent-headless", null);
    b.step("headless", "Build the headless test build").dependOn(&b.addInstallArtifact(headless, .{}).step);

    // ---- zig build check: analyse every declaration (both platform layers) -----------
    const check = b.step("check", "Type-check all code, also functions the game does not call");
    for ([_]bool{ true, false }) |h| {
        const mod = gameModule(b, target, optimize, h);
        mod.root_source_file = b.path("src/check.zig");
        check.dependOn(&b.addObject(.{ .name = "check", .root_module = mod }).step);
    }

    // ---- zig build release: every release target, named after it ----------------------
    const release = b.step("release", "ReleaseFast builds for all release targets in zig-out/release");
    const release_dir: std.Build.InstallDir = .{ .custom = "release" };
    for (release_targets) |name| {
        if (release_only) |list| {
            if (!inList(list, name)) continue;
        }
        // This machine's own target is built as a native one for the baseline CPU, so that the
        // system's SDL2 (pkg-config, system library paths, its libc) can be linked; Zig treats any
        // other target as a cross-compilation and does not search the system for libraries.
        const query: std.Target.Query = if (std.mem.eql(u8, name, hostName(b)))
            .{ .cpu_model = .baseline }
        else
            std.Target.Query.parse(.{ .arch_os_abi = name }) catch @panic("bad release target");
        const rt = b.resolveTargetQuery(query);
        const install_opts: std.Build.Step.InstallArtifact.Options = .{ .dest_dir = .{ .override = release_dir }, .pdb_dir = .disabled };

        const h = addHeadless(b, rt, .ReleaseFast, b.fmt("opencent-headless-{s}", .{name}), true);
        release.dependOn(&b.addInstallArtifact(h, install_opts).step);

        if (!sdlAvailable(b, rt, sdl)) {
            release.dependOn(&b.addFail(b.fmt(
                "no SDL2 for the release target {s}: only x86_64-windows (with -Dsdl2) and this machine's target ({s}) can link SDL2 so far; leave it out with -Drelease-targets",
                .{ name, hostName(b) },
            )).step);
            continue;
        }
        const g = addGame(b, rt, .ReleaseFast, sdl, b.fmt("opencent-{s}", .{name}), true);
        release.dependOn(&b.addInstallArtifact(g, install_opts).step);
    }
}

/// The game executable (SDL2 platform layer) for a target.
fn addGame(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, sdl: SdlConfig, name: []const u8, strip: ?bool) *std.Build.Step.Compile {
    const mod = gameModuleStrip(b, target, optimize, false, strip);
    linkSdl(b, mod, target, sdl);
    const exe = b.addExecutable(.{ .name = name, .root_module = mod });
    if (target.result.os.tag == .windows) exe.subsystem = if (sdl.console) .console else .windows;
    return exe;
}

/// The headless test executable for a target.
fn addHeadless(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, name: []const u8, strip: ?bool) *std.Build.Step.Compile {
    return b.addExecutable(.{ .name = name, .root_module = gameModuleStrip(b, target, optimize, true, strip) });
}

/// Links SDL2: from -Dsdl2 (statically on Windows unless -Dsdl2-shared), else via pkg-config.
fn linkSdl(b: *std.Build, mod: *std.Build.Module, target: std.Build.ResolvedTarget, sdl: SdlConfig) void {
    const is_windows = target.result.os.tag == .windows;
    if (sdl.dir) |dir| {
        if (is_windows and !sdl.shared) {
            // Static SDL2: one self-contained exe. SDL2main is not needed (sdl.zig declares the
            // SDL functions itself and main.zig has its own main). These are SDL2's own
            // dependencies (Libs.private in sdl2.pc).
            mod.addObjectFile(.{ .cwd_relative = b.pathJoin(&.{ dir, "lib", "libSDL2.a" }) });
            for (sdl2_windows_libs) |lib| mod.linkSystemLibrary(lib, .{});
        } else if (is_windows) {
            // MinGW import library for SDL2.dll.
            mod.addObjectFile(.{ .cwd_relative = b.pathJoin(&.{ dir, "lib", "libSDL2.dll.a" }) });
        } else {
            mod.addLibraryPath(.{ .cwd_relative = b.pathJoin(&.{ dir, "lib" }) });
            mod.linkSystemLibrary("SDL2", .{});
        }
    } else {
        mod.linkSystemLibrary("SDL2", .{}); // pkg-config sdl2
    }
}

/// Whether a release target can link SDL2 with the current options: x86_64 Windows with -Dsdl2,
/// and the target of this machine (pkg-config, or -Dsdl2 for a non-Windows host).
fn sdlAvailable(b: *std.Build, target: std.Build.ResolvedTarget, sdl: SdlConfig) bool {
    const t = target.result;
    const host = b.graph.host.result;
    // The SDL2 MinGW development package has x86_64 (and i686) libraries only.
    if (t.os.tag == .windows) return sdl.dir != null and t.cpu.arch == .x86_64;
    return t.os.tag == host.os.tag and t.cpu.arch == host.cpu.arch;
}

/// This machine's target as arch-os.
fn hostName(b: *std.Build) []const u8 {
    const host = b.graph.host.result;
    return b.fmt("{t}-{t}", .{ host.cpu.arch, host.os.tag });
}

/// Whether name is one of the comma-separated items of list.
fn inList(list: []const u8, name: []const u8) bool {
    var it = std.mem.tokenizeScalar(u8, list, ',');
    while (it.next()) |item| {
        if (std.mem.eql(u8, std.mem.trim(u8, item, " "), name)) return true;
    }
    return false;
}

/// The root module of an executable: src/main.zig, with build_options.headless choosing
/// the platform layer (plat_headless.zig or plat_sdl.zig). The headless build does not link
/// the C library at all.
fn gameModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, headless: bool) *std.Build.Module {
    return gameModuleStrip(b, target, optimize, headless, null);
}

/// gameModule with an explicit choice about debug information (null: the default for optimize).
fn gameModuleStrip(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, headless: bool, strip: ?bool) *std.Build.Module {
    const options = b.addOptions();
    options.addOption(bool, "headless", headless);
    options.addOption([]const u8, "version", program_version);
    const mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        // The game itself uses only the Zig standard library; SDL2 needs the C library.
        .link_libc = !headless,
        .strip = strip,
    });
    mod.addOptions("build_options", options);
    return mod;
}
