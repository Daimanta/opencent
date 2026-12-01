//! The engine interface: constants, shared types and every engine function, re-exported from
//! the module that defines it. The game modules call each other through this file.

const std = @import("std");
const T = @import("types.zig");
const data = @import("data.zig");
const gfx = @import("gfx.zig");
const music = @import("music.zig");
const ui = @import("ui.zig");
const screens = @import("screens.zig");
const map = @import("map.zig");
const intro = @import("intro.zig");
const games = @import("games.zig");
const fleets = @import("fleets.zig");
const legions = @import("legions.zig");
const nego = @import("nego.zig");
const turn = @import("turn.zig");
const gladiators = @import("gladiators.zig");
const race = @import("race.zig");
const naval = @import("naval.zig");
const battle = @import("battle.zig");
const plat = if (@import("build_options").headless) @import("plat_headless.zig") else @import("plat_sdl.zig");

pub const Pic = T.Pic;
pub const Archive = T.Archive;
pub const Rect = T.Rect;
pub const SpriteSet = T.SpriteSet;
pub const PicFile = T.PicFile;

pub const SCR_W = 320;
pub const SCR_H = 200;
pub const SCR_CX = 0x9F; // 159, 99: centre of boxes and messages
pub const SCR_CY = 0x63;
/// The original's timer rate: PIT reload 0x3FFF (root 0x0062), about 72.8 Hz.
pub const TICK_HZ: f64 = 1193182.0 / 16383.0;

// key codes as the game sees them (g_key, platPollKey)
pub const KEY_BACKSPACE = 8;
pub const KEY_ENTER = 13;
pub const KEY_FIRE_ALT = 0x10; // second fire key in the battles, as in the original
pub const KEY_ESC = 0x1B;
pub const MENU_CANCEL = 0xFF; // menuRun result for Esc
pub const MENU_NONE = 0x100; // menuHit / menuHotkey: no item

/// What uiGetInput waited for.
pub const Input = enum { key, left, right }; // a key (in g_key), a left or right click

// palette indices with a fixed role in the MCGA palette
pub const COL_BLACK = 0;
pub const COL_PROMPT = 4; // "Click to continue" in the audience window
pub const COL_DISABLED = 6; // greyed menu items and titles
pub const COL_ROMAN = 9; // Roman provinces on the map, our lines in audiences
pub const COL_WHITE = 0xF;
pub const COL_GREY = 8; // menu "buttons", separator lines

pub const BOX_MARGIN = 7; // message boxes: border around the text
pub const PANEL_W = 0x96; // panel(): the 4 border sprites
pub const PANEL_H = 0x74;
// legion and fleet lists: a bevel bar across the top of the map, or a box for the complete list
pub const SCENE_H = 0x41; // province scene height; title line of the screen below
pub const LIST_BAR_X0 = 2;
pub const LIST_BAR_X1 = 0x13D;
pub const LIST_TEXT_Y = 5; // title / header line

/// menuDraw styles: items only, sprite panel, bevel box.
pub const MenuStyle = enum { plain, panel, bevel };

/// The outcome of a naval battle.
pub const NavalResult = packed struct(u8) {
    rome_sunk: bool = false,
    enemy_gone: bool = false,
    retreat: bool = false, // both still have ships: ours retreats
    _: u5 = 0,
};

/// The direction keys held down (platDirs), bit for bit DS:0xA2.
pub const Dirs = packed struct(u8) {
    right: bool = false,
    left: bool = false,
    down: bool = false,
    up: bool = false,
    _: u4 = 0,
};

// ---- data (data.zig) ----
pub const dataInit = data.dataInit;
pub const dataDir = data.dataDir;
pub const dsU8 = data.dsU8;
pub const dsU16 = data.dsU16;
pub const dsS16 = data.dsS16;
pub const dsStr = data.dsStr;
pub const dsPtr = data.dsPtr;
pub const dsMut = data.dsMut;
pub const dsW8 = data.dsW8;
pub const dsW16 = data.dsW16;
pub const provStatus = data.provStatus;
pub const setProvStatus = data.setProvStatus;
pub const provTribute = data.provTribute;
pub const setProvTribute = data.setProvTribute;
pub const legionType = data.legionType;
pub const setLegionType = data.setLegionType;
pub const legionStatus = data.legionStatus;
pub const setLegionStatus = data.setLegionStatus;
pub const fleetStatus = data.fleetStatus;
pub const setFleetStatus = data.setFleetStatus;
pub const enemyType = data.enemyType;
pub const setEnemyType = data.setEnemyType;
pub const difficulty = data.difficulty;
pub const setDifficulty = data.setDifficulty;
pub const gameLoadFile = data.gameLoadFile;
pub const gameLoadBuffer = data.gameLoadBuffer;
pub const gameSaveFile = data.gameSaveFile;
pub const arcOpen = data.arcOpen;
pub const arcClose = data.arcClose;
pub const arcFind = data.arcFind;
pub const arcLoad = data.arcLoad;
pub const lzssDecode = data.lzssDecode;
pub const picLoad = data.picLoad;
pub const picFree = data.picFree;
pub const spritesLoad = data.spritesLoad;
pub const spritesFree = data.spritesFree;
pub const join = data.join;

// ---- graphics (gfx.zig) ----
pub const gfx_vars = gfx; // g_fb, g_bg, g_dst, g_pal, g_color, g_text_color
pub const gfxInit = gfx.gfxInit;
pub const gfxLoadPalette = gfx.gfxLoadPalette;
pub const gfxSetDac = gfx.gfxSetDac;
pub const gfxFillRect = gfx.gfxFillRect;
pub const gfxDrawPic = gfx.gfxDrawPic;
pub const gfxCopyBg = gfx.gfxCopyBg;
pub const gfxSaveRect = gfx.gfxSaveRect;
pub const gfxTargetBg = gfx.gfxTargetBg;
pub const gfxTargetScreen = gfx.gfxTargetScreen;
pub const gfxExpandPic = gfx.gfxExpandPic;
pub const gfxGetPixel = gfx.gfxGetPixel;
pub const gfxPutPixel = gfx.gfxPutPixel;
pub const gfxHline = gfx.gfxHline;
pub const gfxLine = gfx.gfxLine;
pub const gfxSetClip = gfx.gfxSetClip;
pub const gfxSunkenBox = gfx.gfxSunkenBox;
pub const gfxBevelBox = gfx.gfxBevelBox;
pub const gfxFloodFill = gfx.gfxFloodFill;
pub const fontSelect = gfx.fontSelect;
pub const fontLineHeight = gfx.fontLineHeight;
pub const textWidth = gfx.textWidth;
pub const textDraw = gfx.textDraw;
pub const textDrawCentered = gfx.textDrawCentered;
pub const textBox = gfx.textBox;
/// Sets the fill colour (g_color).
pub inline fn setColor(col: i32) void {
    gfx.g_color = @truncate(@as(u32, @bitCast(col)));
}
/// Sets the text colour (g_text_color).
pub inline fn setTextColor(col: i32) void {
    gfx.g_text_color = @truncate(@as(u32, @bitCast(col)));
}

// ---- music (music.zig) ----
pub const musicInit = music.musicInit;
pub const musicPlay = music.musicPlay;
pub const musicStop = music.musicStop;
pub const musicRender = music.musicRender;

// ---- user interface (ui.zig) ----
pub const ui_vars = ui; // g_key
pub const uiInit = ui.uiInit;
pub const uiSprite = ui.uiSprite;
pub const uiSprite2 = ui.uiSprite2;
pub const panel = ui.panel;
pub const uiWaitClick = ui.uiWaitClick;
pub const uiMouseRange = ui.uiMouseRange;
pub const uiMousePos = ui.uiMousePos;
pub const uiGetInput = ui.uiGetInput;
pub const uiWaitRelease = ui.uiWaitRelease;
pub const uiPoll = ui.uiPoll;
pub const uiFrame = ui.uiFrame;
pub const menuHit = ui.menuHit;
pub const menuHotkey = ui.menuHotkey;
pub const menuDraw = ui.menuDraw;
pub const menuRun = ui.menuRun;
pub const menuSelect = ui.menuSelect;
pub const menuHilite = ui.menuHilite;
pub const menuActivate = ui.menuActivate;
pub const menuDim = ui.menuDim;
pub const messageBox = ui.messageBox;
pub const yesNo = ui.yesNo;
pub const optionsMenu = ui.optionsMenu;

// ---- screens (screens.zig) ----
pub const rngSeed = screens.rngSeed;
pub const rng = screens.rng;
pub const provMorale = screens.provMorale;
pub const provinceList = screens.provinceList;
pub const provinceScreen = screens.provinceScreen;
pub const provinceInfoRefresh = screens.provinceInfoRefresh;
pub const provinceScene = screens.provinceScene;

// ---- map (map.zig) ----
pub const mapRun = map.mapRun;
pub const mapDraw = map.mapDraw;
pub const mapDrawAt = map.mapDrawAt;
pub const provinceAt = map.provinceAt;

// ---- the year (turn.zig) ----
pub const endTurn = turn.endTurn;
pub const gameOverCheck = turn.gameOverCheck;
pub const prestige = turn.prestige;
pub const roman = turn.roman;
pub const legionDestroy = turn.legionDestroy;
pub const assignCommander = turn.assignCommander;
pub const fleetLoad = turn.fleetLoad;
pub const battleLand = turn.battleLand;
pub const battleMessage = turn.battleMessage;
pub const battleNaval = turn.battleNaval;
pub const fleetRetreat = turn.fleetRetreat;

// ---- games, races, gladiators (games.zig, race.zig, gladiators.zig) ----
pub const romeGames = games.romeGames;
pub const chariotRace = race.chariotRace;
pub const endSummary = race.endSummary;
pub const gladiatorShow = gladiators.gladiatorShow;

// ---- battles (battle.zig, naval.zig) ----
pub const navalBattle = naval.navalBattle;
pub const armyFleet = naval.armyFleet;
pub const landBattle = battle.landBattle;

// ---- fleets (fleets.zig) ----
pub const buildFleet = fleets.buildFleet;
pub const fleetListAll = fleets.fleetListAll;
pub const fleetSelectMove = fleets.fleetSelectMove;

// ---- legions (legions.zig) ----
pub const legionsMenu = legions.legionsMenu;
pub const legionListAll = legions.legionListAll;
pub const legionSelectMove = legions.legionSelectMove;
pub const listClose = legions.listClose;
pub const listShown = legions.listShown;
pub const listOpened = legions.listOpened;

// ---- foreign provinces (nego.zig) ----
pub const foreignProvince = nego.foreignProvince;
pub const provinceEnter = nego.provinceEnter;

// ---- platform (plat_sdl.zig, or plat_headless.zig in the test build) ----
pub const AudioCallback = *const fn (out: []i16) void; // fills out with samples
pub const platConfigure = plat.platConfigure;
pub const platInit = plat.platInit;
pub const platShutdown = plat.platShutdown;
pub const platError = plat.platError;
pub const platBasePath = plat.platBasePath;
pub const platPresent = plat.platPresent;
pub const platPollKey = plat.platPollKey;
pub const platDirs = plat.platDirs;
pub const platMouse = plat.platMouse;
pub const platMouseWarp = plat.platMouseWarp;
pub const platTicks = plat.platTicks;
pub const platWait = plat.platWait;
pub const platLockAudio = plat.platLockAudio;

// ---- timer, frame pump and intro (intro.zig) ----
pub const timerMark = intro.timerMark;
pub const timerElapsed = intro.timerElapsed;
pub const sysFrame = intro.sysFrame;
pub const introRun = intro.introRun;
pub const endCredits = intro.endCredits;
pub const intro_vars = intro; // g_quit

// ---- building strings ----

/// A zero-terminated string built in a fixed buffer of N bytes; like snprintf, text that does
/// not fit is cut off.
pub fn Text(comptime N: usize) type {
    return struct {
        buf: [N]u8 = undefined,
        len: usize = 0,

        const Self = @This();

        /// Appends a string.
        pub fn append(self: *Self, str: []const u8) *Self {
            for (str) |b| self.ch(b);
            return self;
        }
        /// Appends one character.
        pub fn ch(self: *Self, c: u8) void {
            if (self.len + 1 < N) {
                self.buf[self.len] = c;
                self.len += 1;
            }
        }
        /// Appends a number in decimal (%d, %u, %ld).
        pub fn d(self: *Self, v: i64) *Self {
            var tmp: [24]u8 = undefined;
            return self.append(std.fmt.bufPrint(&tmp, "{d}", .{v}) catch unreachable);
        }
        /// The string (valid while the Text lives).
        pub fn z(self: *Self) [:0]const u8 {
            self.buf[self.len] = 0;
            return self.buf[0..self.len :0];
        }
    };
}
