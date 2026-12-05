//! Root of `zig build check`: makes the compiler analyse every public declaration of every
//! module, including functions the game does not call (Zig only compiles what is reachable).

const modules = .{
    @import("main.zig"),       @import("engine.zig"),     @import("sys.zig"),
    @import("types.zig"),      @import("ds.zig"),         @import("data.zig"),
    @import("gfx.zig"),        @import("music.zig"),      @import("ui.zig"),
    @import("screens.zig"),    @import("map.zig"),        @import("intro.zig"),
    @import("games.zig"),      @import("fleets.zig"),     @import("legions.zig"),
    @import("nego.zig"),       @import("turn.zig"),       @import("gladiators.zig"),
    @import("race.zig"),       @import("naval.zig"),      @import("battle.zig"),
    @import("plat_headless.zig"), @import("plat_sdl.zig"), @import("sdl.zig"),
    @import("constants.zig"),  @import("globals.zig"),    @import("save.zig"),
    @import("text.zig"),
};

comptime {
    for (modules) |M| {
        for (@import("std").meta.declarations(M)) |name| _ = &@field(M, name);
    }
}
