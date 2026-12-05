//! The texts of the game's menus. The menu structs in DGROUP keep the layout, the hotkeys and
//! the flags; their string pointers are not used. Items that are null here, and the texts of a
//! few menus, are set at run time with ui.menuSetText.

const Id = @import("translations/static.zig").Id;

/// The title and item texts of the menu struct at DS:m.
pub const MenuTexts = struct { m: u32, title: ?Id = null, items: []const ?Id = &.{} };

pub const MENUS = [_]MenuTexts{
    .{ .m = 0x73B6, .title = .choose_formation, .items = &.{ .balanced_army, .wedge, .strong_right, .strong_left } }, // M_FORMATION
    .{ .m = 0x73C8, .title = .choose_tactic, .items = &.{ null, null, null, null, .stand_fast } }, // M_TACTIC
    .{ .m = 0x11DC, .title = .what_type_of_ships, .items = &.{ null, null, null, .continue_text } }, // M_SHIPS
    .{ .m = 0x11CA, .items = &.{ .ok, .cancel } }, // M_BUY
    .{ .m = 0x15C2, .title = .what_kind_of_games, .items = &.{ .racing_chariots, .gladiator_show, .continue_text } }, // M_GAMES
    .{ .m = 0x7CB0, .title = .how_much_training, .items = &.{ null, null, null, null } }, // M_TRAIN
    .{ .m = 0x1C0A, .title = .what_is_your_command, .items = &.{ .raise_legion, .strengthen_legion, .move_legion, .upgrade_legion, .legion_list, .continue_text } }, // M_LEGION
    .{ .m = 0x1C1C, .title = .what_type_of_legion, .items = &.{ .infantry_legion_20, .cavalry_legion_30, .consular_army_60, .none } }, // M_TYPE
    .{ .m = 0x9750, .title = .choose_a_flag_ship, .items = &.{ null, null, null } }, // M_FLAGSHIP
    .{ .m = 0x88E6, .title = .race_what_type_of_chariot, .items = &.{ .light_chariot_5, .medium_chariot_10, .heavy_chariot_20, .exit } }, // M_CHARIOT
    .{ .m = 0x88F8, .title = .how_shall_we_prepare, .items = &.{ .race_now, .skulduggery, .bet, .exit } }, // M_PREPARE
    .{ .m = 0x890A, .title = .what_will_you_bet, .items = &.{ .bet_10_more, .bet_10_less, .bet_the_limit, .done } }, // M_BET
    .{ .m = 0x891C, .title = .what_skulduggery, .items = &.{ .bribe_opponent_10, .hire_physician_30, .invoke_gods_50, .done } }, // M_SKULDUGGERY
    .{ .m = 0x5790, .title = .what_is_your_command, .items = &.{ .legions, .plunder, .tribute_item, .hold_games, .build_fleet, .see_province_list, .continue_text } }, // M_PROVINCE
    .{ .m = 0x5A30, .title = .what_is_your_command, .items = &.{ .legions, .tribute_item, .hold_games, .build_fleet, .tribute_policy, .see_province_list, .continue_text } }, // M_ROME
    .{ .m = 0x6054, .title = .what_level_of_tribute, .items = &.{ .exempt_this_province, .tolerable_tribute, .irritating_tribute, .oppressive_tribute, .bleed_them_dry, .continue_text } }, // M_TRIBUTE
    .{ .m = 0x60AE, .title = .what_tribute_policy, .items = &.{ .exempt_all_provinces, .tolerable_tribute, .irritating_tribute, .oppressive_tribute, .bleed_them_dry, .continue_text } }, // M_TRIBUTE_POLICY
    .{ .m = 0x15B0, .title = .provincal_games, .items = &.{ .bestiarii_15_talents, .gladiator_show_30_talents, .racing_chariots_40_talents, .extravaganza_50_talents, .continue_text } }, // M_PROV_GAMES
    .{ .m = 0x3E5A, .items = &.{ .yes, .no_button } }, // M_YES_NO
    .{ .m = 0x05A6, .title = .game_control_menu, .items = &.{ .save_game, .load_game, .new_game, .about_centurion, .difficulty_levels, .quit_to_dos, .continue_playing } }, // M_GAME_CONTROL
    .{ .m = 0x05B8, .title = .difficulty_level_menu, .items = &.{ .galley_slave, .legionnaire, .senator, .emperor, .fine_tuning, .continue_text } }, // M_DIFFICULTY
    .{ .m = 0x05CA, .title = .fine_tuning_menu, .items = &.{ .land_battle, .racing_chariots, .gladiatorial_combat, .naval_battle, .continue_text } }, // M_FINE_TUNING
    .{ .m = 0x05DC, .items = &.{ .galley_slave, .legionnaire, .senator, .emperor, .continue_text } }, // M_LEVEL
};

/// The texts of the menu at DS:m, if it has any.
pub fn find(m: u32) ?*const MenuTexts {
    for (&MENUS) |*t| if (t.m == m) return t;
    return null;
}
