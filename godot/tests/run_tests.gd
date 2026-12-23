extends SceneTree
## 无头测试入口：godot --headless --path godot --script res://tests/run_tests.gd

const Helper = preload("res://tests/test_helper.gd")

const MODULES: Array = [
	preload("res://tests/test_combo_engine.gd"),
	preload("res://tests/test_bomb_cross.gd"),
	preload("res://tests/test_scoring.gd"),
	preload("res://tests/test_finish_trick.gd"),
	preload("res://tests/test_seats.gd"),
	preload("res://tests/test_mode_config.gd"),
	preload("res://tests/test_launch_args.gd"),
	preload("res://tests/test_protocol.gd"),
	preload("res://tests/test_play_voice_model.gd"),
	preload("res://tests/test_avatar_animation.gd"),
	preload("res://tests/test_combo_effect_model.gd"),
	preload("res://tests/test_house_system.gd"),
	preload("res://tests/test_house_server_services.gd"),
	preload("res://tests/test_round_table_layout.gd"),
	preload("res://tests/test_table_counter_view.gd"),
	preload("res://tests/test_table_history_view.gd"),
	preload("res://tests/test_twelve_mode.gd"),
	preload("res://tests/test_multiplayer_modes.gd"),
	preload("res://tests/test_room_flow.gd"),
	preload("res://tests/test_landlord_group_planner.gd"),
	preload("res://tests/test_round_setup.gd"),
	preload("res://tests/test_first_player_planner.gd"),
	preload("res://tests/test_turn_flow_planner.gd"),
	preload("res://tests/test_automation_planner.gd"),
	preload("res://tests/test_turn_timer_planner.gd"),
	preload("res://tests/test_server_tick_scheduler.gd"),
	preload("res://tests/test_room_session_controller.gd"),
	preload("res://tests/test_server_action_controller.gd"),
	preload("res://tests/test_server_tick_controller.gd"),
	preload("res://tests/test_turn_timeout_controller.gd"),
	preload("res://tests/test_room_membership.gd"),
	preload("res://tests/test_room_admin.gd"),
	preload("res://tests/test_room_social.gd"),
	preload("res://tests/test_landlord_phase_actions.gd"),
	preload("res://tests/test_playing_phase_actions.gd"),
	preload("res://tests/test_auto_play_planner.gd"),
	preload("res://tests/test_auto_play_executor.gd"),
	preload("res://tests/test_auto_play_controller.gd"),
	preload("res://tests/test_action_entry.gd"),
	preload("res://tests/test_hint_planner.gd"),
	preload("res://tests/test_bot_turn_planner.gd"),
	preload("res://tests/test_bot_action_planner.gd"),
	preload("res://tests/test_bot_action_executor.gd"),
	preload("res://tests/test_bot_turn_controller.gd"),
	preload("res://tests/test_round_settlement.gd"),
	preload("res://tests/test_round_archive.gd"),
	preload("res://tests/test_table_hint_controller.gd"),
	preload("res://tests/test_state_abilities.gd"),
	preload("res://tests/test_open_hand.gd"),
	preload("res://tests/test_post_landlord_decision.gd"),
	preload("res://tests/test_actions.gd"),
	preload("res://tests/test_movegen.gd"),
	preload("res://tests/test_ai.gd"),
	preload("res://tests/test_advanced_policy.gd"),
	preload("res://tests/test_finished_trick_policy.gd"),
	preload("res://tests/test_server.gd"),
	preload("res://tests/test_replay_regression.gd"),
]


func _init() -> void:
	var helper := Helper.new()
	for module in MODULES:
		if module == null or not module.can_instantiate():
			printerr("模块加载失败：", module)
			helper.failures += 1
			continue
		print("\n=== %s ===" % module.title())
		if module.run(helper) != true:
			printerr("模块未执行完（运行时错误会中断函数并返回 null）：", module.title())
			helper.failures += 1
	if helper.failures > 0:
		printerr("\n%d 项断言失败" % helper.failures)
		quit(1)
		return
	print("\nALL TESTS PASSED")
	quit(0)
