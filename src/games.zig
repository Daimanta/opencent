//! Games in Rome (root 0x3455): the chariot race (overlay 4, entry 0xD0BA) and the gladiator
//! show (overlay 3, entry 0xB110).

const E = @import("engine.zig");
const ds = @import("ds.zig");
const game = &@import("globals.zig").globals.game;
const C = @import("constants.zig");
const text_import = @import("text.zig");
const sttx = @import("translations/static.zig");

const M_GAMES = 0x15C2; // "What Kind of Games?"
const RACE_MIN_TALENTS = 5; // the cheapest bet
const AMPHITHEATRE_COST = 50;
/// The items of M_GAMES.
const GamesItem = enum(u8) { race, gladiators, cancel = E.MENU_CANCEL, _ };

/// Rome's "What Kind of Games?" menu: chariot race or gladiator show (builds the amphitheatre
/// first). 1 = a show was held (redraw Rome).
pub fn romeGames() bool {
    E.menuDraw(M_GAMES, .panel);
    var r = E.menuSelect(GamesItem, M_GAMES);
    var held = false;
    const turn = game.turns;
    if (r == .race) {
        if (game.last_race_turn == turn) {
            E.messageBox(text_import.get_fixed_string(.only_one_race_per_turn));
        } else if (game.talents < RACE_MIN_TALENTS) {
            E.messageBox(text_import.get_fixed_string(.you_cannot_afford_to_enter_a));
        } else {
            E.chariotRace();
            held = true;
        }
    } else if (r == .gladiators) {
        if (game.amphitheatre == 0) {
            if (game.talents < AMPHITHEATRE_COST) {
                E.messageBox(text_import.get_fixed_string(.you_need_an_amphitheatre_and));
                r = .cancel;
            } else {
                E.menuDim(M_GAMES);
                if (E.yesNo(text_import.get_fixed_string(.you_need_an_amphitheatre))) {
                    game.talents = game.talents - AMPHITHEATRE_COST;
                    E.dsW16(M_GAMES + ds.MENU_MODE, C.MENU_MARKERS_ON);
                    game.amphitheatre = C.FLAG_ON;
                    E.gladiatorShow();
                    held = true;
                } else {
                    E.menuActivate(M_GAMES);
                    r = .cancel;
                }
            }
        } else if (game.last_show_turn == turn) {
            E.messageBox(text_import.get_fixed_string(.only_one_show_per_turn));
        } else {
            E.gladiatorShow();
            held = true;
        }
    }
    if (!held and r != .cancel) E.menuHilite(M_GAMES, @intFromEnum(r), 0);
    return held;
}
