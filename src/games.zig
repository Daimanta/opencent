//! Games in Rome (root 0x3455): the chariot race (overlay 4, entry 0xD0BA) and the gladiator
//! show (overlay 3, entry 0xB110).

const E = @import("engine.zig");
const ds = @import("ds.zig");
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
    const turn = E.dsU16(ds.TURNS);
    if (r == .race) {
        if (E.dsU16(ds.LAST_RACE_TURN) == turn) {
            E.messageBox(text_import.get_fixed_string(sttx.STR_ONLY_ONE_RACE_PER_TURN));
        } else if (E.dsU16(ds.TALENTS) < RACE_MIN_TALENTS) {
            E.messageBox(text_import.get_fixed_string(sttx.STR_YOU_CANNOT_AFFORD_TO_ENTER_A));
        } else {
            E.chariotRace();
            held = true;
        }
    } else if (r == .gladiators) {
        if (E.dsU16(ds.AMPHITHEATRE) == 0) {
            if (E.dsU16(ds.TALENTS) < AMPHITHEATRE_COST) {
                E.messageBox(text_import.get_fixed_string(sttx.STR_YOU_NEED_AN_AMPHITHEATRE_AND));
                r = .cancel;
            } else {
                E.menuDim(M_GAMES);
                if (E.yesNo(text_import.get_fixed_string(sttx.STR_YOU_NEED_AN_AMPHITHEATRE))) {
                    E.dsW16(ds.TALENTS, E.dsU16(ds.TALENTS) - AMPHITHEATRE_COST);
                    E.dsW16(M_GAMES + ds.MENU_MODE, C.MENU_MARKERS_ON);
                    E.dsW16(ds.AMPHITHEATRE, C.FLAG_ON);
                    E.gladiatorShow();
                    held = true;
                } else {
                    E.menuActivate(M_GAMES);
                    r = .cancel;
                }
            }
        } else if (E.dsU16(ds.LAST_SHOW_TURN) == turn) {
            E.messageBox(text_import.get_fixed_string(sttx.STR_ONLY_ONE_SHOW_PER_TURN));
        } else {
            E.gladiatorShow();
            held = true;
        }
    }
    if (!held and r != .cancel) E.menuHilite(M_GAMES, @intFromEnum(r), 0);
    return held;
}
