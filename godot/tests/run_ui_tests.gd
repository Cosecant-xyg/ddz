extends SceneTree
## 界面层冒烟测试：把真实服务器产生的状态快照喂给牌桌界面，确认渲染不报错、按钮随阶段出现。

const GameServer = preload("res://scripts/server/game_server.gd")
const State = preload("res://scripts/room/state.gd")
const Actions = preload("res://scripts/room/actions.gd")
const TableScene = preload("res://scenes/table.tscn")
const Cards = preload("res://scripts/core/cards.gd")
const ArtAssetStore = preload("res://scripts/ui/art_asset_store.gd")
const UiTheme = preload("res://scripts/ui/ui_theme.gd")
const TableExportModel = preload("res://scripts/ui/table_export_model.gd")
const TableNumberFormat = preload("res://scripts/ui/table_number_format.gd")
const UpdateChecker = preload("res://scripts/ui/update_checker.gd")
const AudioSettingsStore = preload("res://scripts/ui/audio_settings_store.gd")
const OutOfMatchResourceStore = preload("res://scripts/ui/out_of_match_resource_store.gd")

var failures: Array = []
var _previous_hand_display_mode := ""


func _check(condition: bool, message: String) -> void:
	if condition:
		print("OK: " + message)
	else:
		failures.append(message)
		printerr("FAIL: " + message)


func _initialize() -> void:
	# 测试固定使用普通排列，避免本机设置里的按点数合并污染牌数与拖选断言。
	_previous_hand_display_mode = ArtAssetStore.hand_display_mode()
	ArtAssetStore.set_hand_display_mode("normal")
	# SceneTree 的 root 要等第一帧才真正进入场景树，节点只在树上才会触发 _ready。
	await process_frame
	_test_theme_fonts()
	_test_out_of_match_resources()
	_test_resource_label_contrast()
	_test_score_format()
	_test_update_checker()
	await _test_main_scene()
	await _test_replay_navigation()
	await _test_bidding_flow()
	await _test_marker_flow()
	await _test_open_hand_flow()
	await _test_room_management_ui()
	await _test_feature_panel()
	await _test_host_avatar_animation()
	await _test_host_avatar_switching()
	await _test_combo_effects_and_badge()
	await _test_hand_hover_animation()
	await _test_hand_drag_selection()
	await _test_grouped_hand_drag_selection()
	await _test_hand_centering()
	await _test_ready_actions()
	await _test_music_volume_settings()
	await _test_right_rail_kick_input()
	await _test_spectator_ui()
	await _test_spectator_hand_privacy_ui()
	await _test_background_petals()
	await _test_play_voice()
	await _test_advanced_job("advanced")
	await _test_advanced_job("third")
	await _test_advanced_job("fourth")
	ArtAssetStore.set_hand_display_mode(_previous_hand_display_mode)
	if failures.is_empty():
		print("ALL UI TESTS PASSED")
		quit(0)
	else:
		printerr("UI TESTS FAILED: %d" % failures.size())
		quit(1)


func _test_score_format() -> void:
	_check(TableNumberFormat.format_score(999_999) == "999999", "百万以下积分保持十进制")
	_check(TableNumberFormat.format_score(1_000_000) == "1E6", "百万起积分缩写并省略整数尾零")
	_check(TableNumberFormat.format_score(-3_400_000) == "-3.4E6", "大额负分保留符号")
	_check(TableNumberFormat.format_score(9_950_000) == "1E7", "尾数进位时提高指数")
	_check(TableNumberFormat.format_score(1.0e308) == "1E308", "极大有限浮点数也能缩写")
	_check(TableNumberFormat.format_score(12.25) == "12.2", "小额积分保留一位小数")
	_check(TableNumberFormat.format_score(INF) == "—", "非有限积分使用占位符")
	var export_text := TableExportModel.build_export_text({
		"settlement": {"poolScore": 3_400_000},
		"players": [{"roundDelta": -3_400_000, "score": 9_007_199_254_740_993}],
	}, [])
	_check(export_text.contains("本局总分 3400000") and export_text.contains("= 9007199254740993"),
		"对局导出使用完整十进制分数")


func _test_advanced_job(level: String) -> void:
	var server = GameServer.new()
	var room = server.get_or_create_room("SMART", "classic3")
	room.add_simulated_users(level)
	room.phase = "playing"
	room.turnSeat = 0
	room.set_landlord_seats([0])
	room.landlordEntitlements = [1, 0, 0]
	room.landlordWinNeed = 1
	room.farmerWinNeed = 1
	var deck := Cards.create_deck()
	room.hands = [[deck[0], deck[8], deck[52]], [deck[1], deck[3], deck[5]], [deck[9], deck[10]]]
	for card in deck:
		if not room.hands.any(func(hand): return hand.has(card)):
			room.playedCards.append(card)
	server.set_scheduling_measurement_now(1000)
	server.schedule_bot_turn(room)
	var runtime: Dictionary = server._runtime(room)
	var job = runtime.get("botJob")
	_check(job != null, level + " 出牌前提前计算")
	if job == null:
		return
	var actor: Dictionary = room.players[room.seats[0]]
	var until := Time.get_ticks_msec() + 5000
	while job.result(room, actor).is_empty() and Time.get_ticks_msec() < until:
		await process_frame
	var decision: Dictionary = job.result(room, actor)
	_check(decision.get("action") == "play" and room.playedCards.size() == 46, "后台任务只返回计划，不提前打牌")
	server.tick(2499)
	_check(room.turnSeat == 0, "未到 1.5 秒不行动")
	room.players[room.seats[1]].isBot = false
	server.tick(2500)
	_check(room.turnSeat == 1 and room.playedCards.size() > 46, "到时执行计算好的合法出牌")
	_check(job.result(room, actor).is_empty(), "旧回合的计划不会跨回合复用")


func _test_out_of_match_resources() -> void:
	print("=== 局外资源 ===")
	var temp_path := ProjectSettings.globalize_path("user://mfl_out_of_match_resources_test.cfg")
	if FileAccess.file_exists(temp_path):
		DirAccess.remove_absolute(temp_path)
	_check(OutOfMatchResourceStore.load_resources(temp_path) == {"beans": 10000, "charm": 1000},
		"局外资源默认提供欢乐豆和魅力初始值")
	_check(OutOfMatchResourceStore.save_resources({"beans": 12345, "charm": 7}, temp_path) == OK,
		"局外资源可以保存到本地存档")
	_check(OutOfMatchResourceStore.load_resources(temp_path) == {"beans": 12345, "charm": 7},
		"局外资源保存后可重新读取")
	var legacy := ConfigFile.new()
	legacy.set_value("resources", "beans", 321)
	legacy.set_value("resources", "charm", 0)
	_check(legacy.save(temp_path) == OK, "可写入旧版零魅力存档")
	_check(OutOfMatchResourceStore.load_resources(temp_path) == {"beans": 321, "charm": 1000},
		"旧版零魅力存档升级时补发初始魅力")
	legacy.set_value("meta", "schemaVersion", OutOfMatchResourceStore.SCHEMA_VERSION)
	legacy.set_value("resources", "charm", 0)
	legacy.save(temp_path)
	_check(OutOfMatchResourceStore.load_resources(temp_path) == {"beans": 321, "charm": 0},
		"新版明确保存的零魅力不会被迁移覆盖")
	_check(OutOfMatchResourceStore.save_resources({"beans": 12345, "charm": 7}, temp_path) == OK,
		"后续资源调整测试恢复固定基线")
	_check(OutOfMatchResourceStore.adjust_beans(-2345, temp_path)["beans"] == 10000,
		"欢乐豆支持安全扣减")
	_check(OutOfMatchResourceStore.adjust_charm(3, temp_path)["charm"] == 10,
		"魅力支持累计")
	_check(OutOfMatchResourceStore.adjust_beans(-999999, temp_path)["beans"] == 0,
		"欢乐豆不会扣成负数")
	_check(OutOfMatchResourceStore.resource_path("alice") != OutOfMatchResourceStore.resource_path("bob") \
		and OutOfMatchResourceStore.resource_path("alice").ends_with("alice.cfg"),
		"不同 --account 使用独立的局外资源存档")
	if FileAccess.file_exists(temp_path):
		DirAccess.remove_absolute(temp_path)

func _test_resource_label_contrast() -> void:
	var previous_pack := ArtAssetStore.current_pack_id()
	var resource_bar := preload("res://scenes/components/lobby_resource_bar.tscn").instantiate() as Control
	root.add_child(resource_bar)
	for pack_id in ["default", "winter-snowman"]:
		if not ArtAssetStore.select_pack(pack_id):
			_check(false, "无法加载资源标签测试主题 " + pack_id)
			continue
		resource_bar.theme = UiTheme.make_theme()
		for resource_name in ["Beans", "Charm"]:
			var label := resource_bar.get_node("%" + resource_name + "Name") as Label
			var value := resource_bar.get_node("%" + resource_name + "Value") as Label
			_check(label.get_theme_color("font_color") == Color.WHITE
				and value.get_theme_color("font_color") == label.get_theme_color("font_color"),
				"%s 的 %s 名称与数值均使用白色" % [pack_id, resource_name])
	resource_bar.queue_free()
	ArtAssetStore.select_pack(previous_pack)


func _test_theme_fonts() -> void:
	var previous := ArtAssetStore.font_mode()
	ArtAssetStore.set_font_mode(ArtAssetStore.FontMode.READABLE)
	var theme := UiTheme.make_theme()
	_check(theme.get_color("font_shadow_color", "Label").a == 0.0, "普通标签无全局文字阴影")
	_check(theme.get_color("font_unselected_color", "SettingsTabs") in [Color.BLACK, Color.WHITE]
		and theme.get_color("font_selected_color", "SettingsTabs") in [Color.BLACK, Color.WHITE],
		"设置页签文字按主题背景选用黑白对比色")
	var accent := theme.get_stylebox("normal", "TablePrimaryButton") as StyleBoxFlat
	for style in ["pressed", "hover_pressed"]:
		var selected := theme.get_stylebox(style, "TableToggleButton") as StyleBoxFlat
		_check(selected.bg_color == accent.bg_color, "选中按钮使用含透明度的控件强调色 " + style)
	var font := theme.default_font as FontVariation
	_check(font != null and font.base_font is SystemFont, "清晰模式使用系统字体")
	_check(font != null and font.fallbacks.has(UiTheme.CJK_FONT), "清晰模式保留中文回退字体")
	ArtAssetStore.set_font_mode(ArtAssetStore.FontMode.CLASSIC)
	font = UiTheme.make_theme().default_font as FontVariation
	_check(font != null and font.base_font == UiTheme.LATIN_FONT, "书法模式使用原版拉丁字体")
	_check(font != null and font.fallbacks[0] == UiTheme.CJK_FONT, "书法模式优先使用原版中文字体")
	ArtAssetStore.set_font_mode(previous)


func _test_update_checker() -> void:
	var release_json := JSON.stringify({
		"tag_name": "v1.2.3",
		"html_url": "https://github.com/Cosecant-xyg/ddz/releases/tag/v1.2.3",
		"assets": [
			{"name": "MFL-DDZ-linux-x86_64.AppImage", "browser_download_url": "https://example.invalid/linux", "size": 42, "digest": "sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"},
			{"name": "MFL-DDZ-windows-x86_64.zip", "browser_download_url": "https://example.invalid/windows", "size": 43},
			{"name": "SHA256SUMS.txt", "browser_download_url": "https://example.invalid/checksums", "size": 128},
		],
	})
	var release := UpdateChecker.parse_release(release_json.to_utf8_buffer(), "Linux")
	_check(str(release.get("version", "")) == "v1.2.3" and str(release.get("asset_name", "")) == UpdateChecker.LINUX_ASSET,
		"更新检查器能解析当前平台 Release 资产")
	_check(str(release.get("expected_hash", "")).length() == 64, "更新检查器支持 GitHub Release 资产自带 SHA-256")
	_check(UpdateChecker.is_newer("v1.2.3", "1.2.2") and not UpdateChecker.is_newer("v1.2.3", "1.2.3"),
		"更新检查器能比较 Release 版本")
	_check(not UpdateChecker.is_newer("v0.1.0-alpha", "0.2.0-dev"), "开发版本不会回退到旧的预发布版本")
	var checksum := UpdateChecker.expected_hash("0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef  MFL-DDZ-linux-x86_64.AppImage\n", UpdateChecker.LINUX_ASSET)
	_check(checksum.length() == 64, "更新检查器能读取 SHA256SUMS.txt")
	var probe := "user://mfl-update-hash-test.bin"
	var file := FileAccess.open(probe, FileAccess.WRITE)
	file.store_buffer("update test".to_utf8_buffer())
	file.close()
	var actual := FileAccess.get_sha256(ProjectSettings.globalize_path(probe))
	_check(UpdateChecker.verify_sha256(ProjectSettings.globalize_path(probe), actual), "更新包 SHA-256 校验可用")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(probe))


func _test_main_scene() -> void:
	_check(int(ProjectSettings.get_setting("display/window/size/mode", 0)) == DisplayServer.WINDOW_MODE_MAXIMIZED, "游戏默认以最大化窗口启动")
	_check(str(ProjectSettings.get_setting("display/window/stretch/aspect", "")) == "expand", "窗口缩放使用 expand 铺满可用区域")
	var scene: PackedScene = load("res://scenes/main.tscn")
	_check(scene != null, "主场景可加载")
	if scene == null:
		return
	var main = scene.instantiate()
	root.add_child(main)
	var lobby = main.get("lobby")
	var table_screen = main.get("table_screen")
	_check(lobby != null, "主场景创建了大厅")
	_check(table_screen != null, "主场景创建了牌桌")
	if lobby != null and table_screen != null:
		_check(lobby.visible, "主场景默认显示联机登录大厅")
		_check(not table_screen.visible, "主场景默认不直接进入牌桌")
		var resource_bar = lobby.get_node("%LobbyResourceBar")
		var expected_resources: Dictionary = OutOfMatchResourceStore.load_resources(
			OutOfMatchResourceStore.resource_path(str(main.get("_identity_account")))
		)
		_check(resource_bar != null and resource_bar.get_resources() == expected_resources,
			"大厅在设置左侧显示账号对应的欢乐豆与魅力资源")
		var top_bar := lobby.get_node("PageMargin/Page/Header/HeadingRow") as HBoxContainer
		_check(top_bar != null and resource_bar.get_parent() == top_bar \
			and resource_bar.get_index() < lobby.get_node("%SettingsButton").get_index(),
			"局外资源条位于设置按钮左侧")
		var home_scroll: ScrollContainer = lobby.get_node("%PageScroll")
		var title: Label = lobby.get_node("%Title")
		var advanced: Button = lobby.get_node("%AdvancedButton")
		_check(not home_scroll.is_ancestor_of(title) and not home_scroll.is_ancestor_of(lobby.get_node("%ReplayButton")),
			"大厅标题与牌谱入口位于固定页眉")
		_check(not lobby.get_node("%HostButton").is_visible_in_tree(), "首页默认折叠本机开服和连接参数")
		advanced.button_pressed = true
		_check(lobby.get_node("%HostButton").is_visible_in_tree(), "展开连接选项可开启本机服务器")
		advanced.button_pressed = false
		var experimental: Button = lobby.get_node("%ExperimentalAI")
		_check(not lobby.get_node("%ExperimentalOptions").visible and lobby._selected_experimental_ai().is_empty(), "默认关闭实验 AI")
		experimental.button_pressed = true
		_check(lobby.get_node("%ExperimentalOptions").visible and lobby._selected_experimental_ai() == ["third", "fourth"], "展开 V3 和 V4 fix-1")
		lobby.get_node("%V3").button_pressed = false
		_check(lobby._selected_experimental_ai() == ["fourth"], "可单独启用 V4")
		experimental.button_pressed = false
		_check(lobby._selected_experimental_ai().is_empty(), "收起后禁用实验 AI")
		var house_button := lobby.get_node("%HouseButton") as Button
		var house_panel := lobby.get_node("%HousePanel") as PanelContainer
		_check(house_button != null and house_panel != null, "大厅提供牌室管理入口")
		if house_button != null and house_panel != null:
			house_button.pressed.emit()
			_check(not lobby.get_node("%Form").visible and title.is_visible_in_tree(), "牌室占用独立内容区，保留大厅页眉")
			var account_name := house_panel.get_node("%HouseAccountNameInput") as LineEdit
			var house_password := house_panel.get_node("%HousePasswordInput") as LineEdit
			var create_house := house_panel.get_node("%HouseCreateButton") as Button
			_check(not account_name.visible and house_panel.get_node("%HouseConnectButton").visible,
				"牌室面板先显示服务器连接，未连接时隐藏账号输入")
			account_name.text = "主机昵称"
			house_password.text = "test-password-123"
			create_house.pressed.emit()
			_check(house_panel.is_using_house() == false and house_panel.current_house_id() == "",
				"牌室面板注册账号后不自动创建云端牌室")
			_check(str(house_panel.get_node("%HouseStatus").text) != "", "牌室名称与账号昵称可以分别填写")
			var use_house := house_panel.get_node("%HouseUseButton") as Button
			_check(not house_panel.is_using_house() and house_panel.current_house_id() == "", "未连接牌室时不进入牌室房间模式")
			house_panel.handle_server_result("info", {"ok": true, "houseId": "house-test", "name": "免费鸡蛋"})
			_check(account_name.visible, "连接服务器后才显示账号登录输入")
			_check(str(house_panel.get_node("%ConnectedHouseLabel").text) == "已连接牌室：免费鸡蛋",
				"连接后显示服务器返回的牌室名称")
			var register_button := house_panel.get_node("%HouseRegisterButton") as Button
			register_button.pressed.emit()
			_check(house_panel.get_node("%HousePasswordConfirmInput").visible and house_panel.get_node("%HouseInviteInput").visible,
				"注册账号时显示二次密码和服务器邀请码输入")
			house_button.pressed.emit()
	var settings_button := lobby.get_node("%SettingsButton") as Button
	settings_button.pressed.emit()
	await process_frame
	var modal = main.get_node("LobbySettings")
	var lobby_settings = modal.get_settings_component()
	_check(modal.is_open() and modal.get_title_label().text == "设置", "大厅设置按钮打开统一设置")
	_check(lobby_settings.get_tabs().get_tab_count() == 4 and not lobby_settings.get_test_panel().visible,
		"大厅设置包含系统、操作、美术资产和关于四个页签")
	await process_frame
	await process_frame
	var sliders: Array[HSlider] = [
		lobby_settings.get_volume_slider(), lobby_settings.get_effects_slider(), lobby_settings.get_music_slider(),
	]
	var system_scroll := lobby_settings.find_child("SystemScroll") as ScrollContainer
	var sliders_inside := true
	for index in sliders.size():
		var slider := sliders[index]
		var rect := slider.get_global_rect()
		sliders_inside = sliders_inside and system_scroll.get_global_rect().encloses(rect)
		sliders_inside = sliders_inside and slider.get_theme_icon("grabber").get_size() == Vector2(18, 18)
		if index > 0:
			sliders_inside = sliders_inside and rect.position.y >= sliders[index - 1].get_global_rect().end.y
	_check(not modal.get_node("%Scroll").visible and sliders_inside,
		"设置使用单层滚动，音量行尺寸独立且在页签范围内")
	var voice = table_screen.get_play_voice()
	var original_volume: int = voice.get_volume_percent()
	lobby_settings.get_volume_slider().value = (original_volume + 1) % 101
	_check(voice.get_volume_percent() == (original_volume + 1) % 101, "大厅音量调整立即作用于牌桌")
	lobby_settings.get_volume_slider().value = original_volume
	var auto_hint: Button = lobby_settings.get_auto_hint_check()
	auto_hint.button_pressed = true
	var settings := lobby_settings.get_node("%AppearanceSettings") as Control
	var global_button: Button = settings.get_node("%GlobalButton")
	var more: Button = settings.get_node("%MoreButton")
	more.pressed.emit()
	_check(settings.get_node("%AdvancedRows").visible and not settings.get_node("%PrimaryRows").visible,
		"美术资产更多入口显示高级配置")
	more.pressed.emit()
	global_button.pressed.emit()
	var editor: CodeEdit = settings.get_node("%ManifestEditor")
	var theme_before := ArtAssetStore.manifest_data()
	var highlighted := false
	if editor.syntax_highlighter != null:
		for line in range(editor.get_line_count()):
			if not editor.syntax_highlighter.get_line_syntax_highlighting(line).is_empty():
				highlighted = true
				break
	var loaded: Variant = JSON.parse_string(editor.text)
	_check(editor.visible and highlighted and loaded is Dictionary and loaded.get("id") == theme_before.id,
		"全局设置打开当前清单并高亮 JSON 属性")
	_check(settings.get_node("%ArtImportButton") is Button and settings.get_node("%RestoreThemeButton") is Button,
		"全局设置提供完整主题导入和默认主题恢复")
	editor.text = "{"
	settings.get_node("%ApplyManifestButton").pressed.emit()
	_check(settings.get_node("%ArtPackStatus").visible and ArtAssetStore.manifest_data() == theme_before and editor.text == "{",
		"语法错误留在编辑器供修正，当前主题保留")
	settings.get_node("%ReloadManifestButton").pressed.emit()
	global_button.pressed.emit()
	var theme_options := settings.get_node("%ArtPackOption") as OptionButton
	var has_winter_theme := false
	for index in range(theme_options.item_count):
		if theme_options.get_item_metadata(index) == "winter-snowman":
			has_winter_theme = theme_options.get_item_text(index) == "冬日雪人"
	_check(has_winter_theme, "美术资产页可选择内置冬日雪人主题")
	var picker := settings.get_child(-1) as FileDialog
	_check(picker != null and picker.use_native_dialog, "主题和字体共用原生文件对话框")
	var music_toggle := settings.get_node("%MusicToggle") as Button
	var previous_music := music_toggle.button_pressed
	var music_player := main.get_node("MusicPlayer") as AudioStreamPlayer
	music_toggle.button_pressed = false
	_check(music_toggle.text == "关闭" and not ArtAssetStore.music_enabled()
		and not music_player.playing and music_player.stream == null, "关闭音乐时停止播放器并显示明确状态")
	music_toggle.button_pressed = true
	_check(music_toggle.text == "开启" and ArtAssetStore.music_enabled()
		and music_player.stream != null, "开启音乐时大厅播放器加载曲目")
	music_toggle.button_pressed = previous_music
	var font_option := settings.get_node("%FontOption") as OptionButton
	var scale_option := settings.get_node("%ScaleOption") as OptionButton
	var menu := font_option.get_popup()
	_check(menu.get_theme_stylebox("panel", "PopupMenu") == main.theme.get_stylebox("panel", "PopupMenu"),
		"设置下拉菜单继承统一主题的背景")
	var previous_font := font_option.selected
	var previous_scale := scale_option.selected
	var classic := font_option.get_item_index(ArtAssetStore.FontMode.CLASSIC)
	font_option.item_selected.emit(classic)
	_check(main.theme.default_font.base_font == UiTheme.LATIN_FONT, "切换字体立即应用到大厅与牌桌")
	var larger := scale_option.get_item_index(120)
	scale_option.item_selected.emit(larger)
	_check(is_equal_approx(root.content_scale_factor, 1.2), "界面缩放立即应用")
	var config := ConfigFile.new()
	_check(config.load(ArtAssetStore.CONFIG_PATH) == OK
		and int(config.get_value("display", "uiScalePercent", 0)) == 120, "界面缩放保存到本地")
	font_option.item_selected.emit(previous_font)
	scale_option.item_selected.emit(previous_scale)
	modal.close()
	table_screen.call("_open_settings")
	var table_settings = table_screen.get_node("%ModalLayer").get_settings_component()
	_check(table_settings.get_script() == lobby_settings.get_script(),
		"牌桌和大厅复用完整的设置场景")
	_check(table_settings.get_auto_hint_check().button_pressed, "大厅操作设置带入牌桌")
	var operation_settings = table_settings.get_node("%SettingsTabs").get_tab_control(1)
	var experiment: Button = table_settings.get_node("%ExperimentalSeatLayoutCheck")
	var previous_layout := ArtAssetStore.experimental_seat_layout()
	_check(experiment.button_pressed == previous_layout, "操作设置读取本机座位布局偏好")
	experiment.button_pressed = not previous_layout
	_check(ArtAssetStore.experimental_seat_layout() == not previous_layout
		and config.load(ArtAssetStore.CONFIG_PATH) == OK
		and config.get_value("display", "experimentalSeatLayout") == not previous_layout,
		"实验性座位布局切换保存到本机")
	experiment.button_pressed = previous_layout
	var hand_option: OptionButton = table_settings.get_node("%HandDisplayOption")
	var previous_hand_mode := ArtAssetStore.hand_display_mode()
	var hand_modes := {}
	for hand_index in hand_option.item_count:
		hand_modes[str(hand_option.get_item_metadata(hand_index))] = hand_option.get_item_text(hand_index)
	_check(hand_modes.has("normal") and hand_modes.has("overlap") and hand_modes.has("fan") and hand_modes.has("grouped"),
		"操作设置提供普通、扇形和按点数合并三种手牌显示方式")
	var grouped_index := -1
	for hand_index in hand_option.item_count:
		if hand_option.get_item_metadata(hand_index) == "grouped":
			grouped_index = hand_index
			break
	hand_option.item_selected.emit(grouped_index)
	_check(ArtAssetStore.hand_display_mode() == "grouped", "切换手牌显示方式会保存按点数合并")
	ArtAssetStore.set_hand_display_mode(previous_hand_mode)
	main.queue_free()


func _test_bidding_flow() -> void:
	var server = GameServer.new()
	var first = server.join({ "roomCode": "", "name": "甲", "playerId": "u1", "mode": "classic3" })
	if not bool(first.get("ok", false)):
		_check(false, "三名玩家建房（%s）" % str(first.get("error", "")))
		return
	var code := str(first["roomCode"])
	server.join({ "roomCode": code, "name": "乙", "playerId": "u2" })
	server.join({ "roomCode": code, "name": "丙", "playerId": "u3" })

	var start = server.handle_action({ "roomCode": code, "playerId": "u1", "action": "start" })
	if not bool(start.get("ok", false)):
		_check(false, "开始对局（%s）" % str(start.get("error", "")))
		return

	var table = TableScene.instantiate()
	root.add_child(table)
	var room = server.rooms[code]
	_check(str(room.phase) == "bidding", "3 人局进入叫分阶段")

	# 叫分从随机座位开始：以该玩家的视角渲染，然后按顺序叫分。
	var bid_seat := int(room.bidTurnSeat)
	var bid_player := str(room.seats[bid_seat])
	var bid_state: Dictionary = State.build_state(room, bid_player)
	table.update_state(bid_state)
	await process_frame
	_check(_child_count(_ui_part(table, "_actions")) > 0, "叫分阶段有操作按钮")
	_check(_card_count(table) == 17, "手牌显示 17 张")
	_check(_array_size(_ui_part(table, "_status_lines")) == 1, "顶栏关键状态行已渲染")
	_check(_status_lines_are_single_line(table), "顶栏关键状态保持单行")
	_check(_status_line_is_clean(table), "顶栏状态不包含旧冗余信息")
	_check(_hand_ranks_descending(table), "手牌按点数从大到小排列")
	var hand_panel = table.get_hand_panel()
	var hand_view_layout = hand_panel.get_hand_view()
	var action_row = hand_panel.get_actions()
	var footer = hand_panel.get_footer()
	var tip_label = hand_panel.get_tip_label()
	_check(action_row.get_index() < hand_view_layout.get_index(), "操作按钮位于手牌上方")
	_check(action_row.alignment == FlowContainer.ALIGNMENT_CENTER, "操作按钮在手牌上方居中")
	_check(hand_view_layout.get_index() < footer.get_index(), "底部信息栏位于手牌下方")
	_check(footer.is_ancestor_of(hand_panel.get_preview_bar()), "托管预览位于最底部信息栏")
	_check(not tip_label.visible, "TipLabel 默认隐藏")
	hand_panel.set_tip("", false)
	_check(not tip_label.visible, "空提示文本保持隐藏")
	hand_panel.set_tip("测试提示", false)
	_check(tip_label.visible and tip_label.text == "测试提示", "有提示文本时显示 TipLabel")
	hand_panel.set_tip("", false)
	var petal_field = table.get_node_or_null("BackgroundPetals")
	var page_margin = table.get_node_or_null("PageMargin")
	_check(petal_field != null and page_margin != null and petal_field.get_index() < page_margin.get_index(), "花絮特效位于背景之上、界面之下")
	if petal_field != null:
		_check(petal_field.mouse_filter == Control.MOUSE_FILTER_IGNORE, "花絮特效不拦截鼠标操作")
	var background_node = table.get_node_or_null("Background")
	_check(background_node is TextureRect and background_node.texture != null, "牌桌使用全屏背景贴图")
	_check_counter_remaining_explicit(table, 1, room)
	var json_state: Dictionary = JSON.parse_string(JSON.stringify({
		"mode": { "deckCount": 1 },
		"playedCounts": { "13": 2 },
	}))
	table.update_state(json_state)
	await process_frame
	_check_counter_json_keys(table)
	table.update_state(bid_state)
	await process_frame


	# 回归：两侧栏默认收起，把横向空间留给牌桌；仍可分别展开、恢复。
	var left_toggle: Button = _ui_part(table, "_left_rail_collapse")
	var left_rail = _ui_part(table, "_left_rail")
	var left_rail_wrapper = _ui_part(table, "_left_rail_wrapper")
	var left_rail_body = _ui_part(table, "_left_rail_body")
	var left_rail_title = _ui_part(table, "_left_rail_title")
	var counter_panel = _ui_part(table, "_counter_panel")
	var rail_toggle: Button = _ui_part(table, "_rail_collapse")
	var right_rail = _ui_part(table, "_right_rail")
	var right_rail_wrapper = _ui_part(table, "_right_rail_wrapper")
	var info_tabs = _ui_part(table, "_info_tabs")
	var rail_title = _ui_part(table, "_rail_title")
	var rail_scrim = _ui_part(table, "_rail_scrim")
	var table_board = table.get_table_board()
	var initial_board_size: Vector2 = table_board.size
	_check(left_toggle != null and left_rail != null and left_rail_wrapper != null \
			and left_rail_body != null and left_rail_title != null, "左侧栏折叠控件已绑定")
	_check(counter_panel != null, "记牌器子场景已绑定")
	_check(rail_toggle != null and right_rail != null and right_rail_wrapper != null, "历史侧栏折叠控件已绑定")
	_check(info_tabs != null and rail_title != null, "历史侧栏标题和内容区已绑定")
	_check(rail_scrim != null and not rail_scrim.visible, "侧栏遮罩默认隐藏")
	if left_toggle != null and left_rail != null and left_rail_wrapper != null \
			and left_rail_body != null and left_rail_title != null:
		_check(not left_rail_body.visible and not left_rail_title.visible, "左侧工具栏默认收起")
		_check(left_toggle.text == ">", "左侧栏收起时箭头指向右侧")
		_check(left_rail_wrapper.custom_minimum_size.x <= 40.0, "左侧栏默认只保留窄按钮")
		left_toggle.pressed.emit()
		_check(left_rail_body.visible and left_rail_title.visible, "左侧工具栏可展开")
		_check(left_rail.visible and left_toggle.is_visible_in_tree(), "左侧栏展开后按钮仍然可见")
		_check(left_toggle.text == "<", "左侧栏展开后箭头指向左侧")
		_check(left_rail_wrapper.custom_minimum_size.x > 100.0, "左侧栏展开后恢复完整宽度")
		_check(table_board.size.is_equal_approx(initial_board_size), "左侧覆盖式抽屉展开不挤压牌桌")
		_check(rail_scrim != null and rail_scrim.visible, "展开左侧栏显示遮罩")
		left_toggle.pressed.emit()
		_check(not left_rail_body.visible and not left_rail_title.visible, "左侧工具栏可重新收起")
		_check(left_toggle.text == ">", "左侧栏重新收起后箭头再次指向右侧")
		_check(rail_scrim != null and not rail_scrim.visible, "左侧栏收起后遮罩隐藏")
	if counter_panel != null:
		var counter_toggle: Button = counter_panel.get_node("%CounterToggleButton")
		var counter_grid: GridContainer = counter_panel.get_node("%CounterGrid")
		var counter_sub: Label = counter_panel.get_node("%CounterSub")
		_check(counter_grid.visible and counter_sub.visible, "记牌器默认展开")
		counter_toggle.pressed.emit()
		_check(not counter_grid.visible and not counter_sub.visible, "记牌器内容可折叠")
		_check(counter_toggle.text == "▸", "记牌器折叠后显示向右箭头")
		counter_toggle.pressed.emit()
		_check(counter_grid.visible and counter_sub.visible, "记牌器可重新展开")
		_check(counter_toggle.text == "▾", "记牌器展开后显示向下箭头")

	# 聊天子场景：输入框回车/发送只提交干净文本，空输入不产生动作。
	var chat_panel = _ui_part(table, "_chat_panel")
	_check(chat_panel != null, "聊天子场景已绑定")
	if chat_panel != null:
		var chat_input: LineEdit = chat_panel.get_node("%ChatInput")
		var chat_send: Button = chat_panel.get_node("%ChatSendButton")
		var chat_scroll = chat_panel.get_node_or_null("%ChatScroll")
		var chat_log: VBoxContainer = chat_panel.get_node("%ChatLog")
		_check(chat_scroll is ScrollContainer, "聊天子场景使用滚动容器")
		var long_messages: Array = []
		for index in 8:
			long_messages.append({
				"id": "c%d" % index, "ts": index, "name": "玩家%d" % index,
				"text": "第%d条" % index,
			})
		chat_panel.render_messages(long_messages)
		await process_frame
		await process_frame
		_check(chat_log.get_child_count() == 8, "聊天面板渲染全部消息而非只显示 5 条")
		var chat_requests: Array = []
		table.action_requested.connect(func(body: Dictionary) -> void: chat_requests.append(body))
		chat_input.text = "  你好  "
		chat_send.pressed.emit()
		_check(chat_requests.size() == 1 and str(chat_requests[0].get("action", "")) == "chat"
				and str(chat_requests[0].get("text", "")) == "你好",
			"聊天子场景发送去首尾空格的聊天动作")
		_check(chat_input.text == "", "发送聊天后输入框清空")
		chat_input.text = "   "
		chat_send.pressed.emit()
		_check(chat_requests.size() == 1, "空白聊天不会发送动作")
		chat_input.text = "回车消息"
		chat_input.text_submitted.emit(chat_input.text)
		_check(chat_requests.size() == 2 and str(chat_requests[1].get("text", "")) == "回车消息",
			"聊天子场景支持回车提交")
	if rail_toggle != null and right_rail != null and right_rail_wrapper != null \
			and info_tabs != null and rail_title != null:
		_check(not info_tabs.visible and not rail_title.visible, "右侧信息栏默认收起")
		_check(rail_toggle.is_visible_in_tree(), "侧栏收起时折叠按钮可见")
		_check(rail_toggle.text == "<", "侧栏收起时箭头指向左侧")
		_check(right_rail_wrapper.custom_minimum_size.x <= 40.0, "侧栏默认只保留窄按钮")
		rail_toggle.pressed.emit()
		_check(info_tabs.visible and rail_title.visible, "右侧信息栏可展开")
		_check(right_rail.visible and rail_toggle.is_visible_in_tree(), "侧栏展开后按钮仍然可见")
		_check(rail_toggle.text == ">", "侧栏展开后箭头指向右侧")
		_check(right_rail_wrapper.custom_minimum_size.x > 100.0, "侧栏展开后恢复完整宽度")
		_check(table_board.size.is_equal_approx(initial_board_size), "右侧覆盖式抽屉展开不挤压牌桌")
		_check(rail_scrim != null and rail_scrim.visible, "展开右侧栏显示遮罩")
		left_toggle.pressed.emit()
		_check(left_rail_body.visible and not info_tabs.visible and not right_rail_wrapper.is_expanded(), "左右侧栏互斥展开")
		_check(rail_scrim != null and rail_scrim.visible, "切换左右抽屉时遮罩保持显示")
		_check(table_board.size.is_equal_approx(initial_board_size), "切换抽屉后牌桌尺寸保持不变")
		left_toggle.pressed.emit()
		_check(rail_scrim != null and not rail_scrim.visible, "两侧栏全部收起后遮罩隐藏")
		rail_toggle.pressed.emit()
		_check(bool(info_tabs.visible) and (rail_scrim == null or rail_scrim.visible), "右侧栏可重新展开并显示遮罩")
		rail_toggle.pressed.emit()
		_check(not info_tabs.visible and not rail_title.visible, "右侧信息栏可重新收起")
		_check(rail_toggle.text == "<", "侧栏重新收起后箭头再次指向左侧")
		_check(rail_scrim != null and not rail_scrim.visible, "右侧栏收起后遮罩隐藏")

	# 回归：地主底牌是紧凑入口，默认不铺开；牌局中可随时查看。
	var bottom_toggle: Button = _ui_part(table, "_bottom_toggle")
	var bottom_box = _ui_part(table, "_bottom_box")
	var bottom_panel = table.get_table_board().get_bottom_panel()
	var board_felt_panel = _ui_part(table, "_felt_panel")
	_check(bottom_toggle != null and bottom_box != null and bottom_panel != null,
		"地主牌查看控件和独立浮层已绑定")
	if bottom_toggle != null and bottom_box != null and bottom_panel != null:
		_check(not board_felt_panel.is_ancestor_of(bottom_panel),
			"地主牌浮层位于出牌区之外，不占用 FeltPanel")
		_check(bottom_toggle.get_theme_stylebox("normal") is StyleBoxFlat,
			"地主牌入口使用主题圆角底板")
		var bottom_toggle_color := bottom_toggle.get_theme_color("font_color")
		_check(bottom_toggle_color.a >= 0.9 and bottom_toggle_color.get_luminance() < 0.3,
			"地主牌文字在浅粉背景上清晰可读")
		_check(bottom_toggle.get_theme_font_size("font_size") == 12,
			"地主牌入口使用合适字号")
		table.update_state(State.build_state(room, bid_player))
		await process_frame
		if not room.bottomCards.is_empty():
			var felt_rect_before: Rect2 = board_felt_panel.get_global_rect()
			_check(bottom_toggle.visible, "有底牌时显示地主牌入口")
			_check(not bottom_box.visible, "地主牌默认收起")
			_check(not bottom_panel.visible, "地主牌独立浮层默认隐藏")
			_check(bottom_toggle.text.contains("▸"), "地主牌收起时显示展开箭头")
			bottom_toggle.pressed.emit()
			await process_frame
			_check(bottom_box.visible, "点击地主牌入口可展开底牌")
			_check(bottom_panel.visible, "收起的地主牌展开到独立浮层")
			_check(board_felt_panel.get_global_rect().is_equal_approx(felt_rect_before),
				"展开地主牌不改变出牌区尺寸")
			var felt_rect: Rect2 = board_felt_panel.get_global_rect()
			var bottom_rect: Rect2 = bottom_panel.get_global_rect()
			_check(bottom_rect.position.x >= felt_rect.end.x,
				"展开地主牌显示在出牌区右侧，不覆盖出牌区")
			_check(bottom_rect.end.x <= table.get_table_board().get_table_area().get_global_rect().end.x + 0.5,
				"展开地主牌保持在牌桌区域内")
			_check(bottom_toggle.text.contains("▴"), "地主牌展开时显示收起箭头")
			bottom_toggle.pressed.emit()
			await process_frame
			_check(not bottom_box.visible, "再次点击地主牌入口可收起底牌")
			_check(not bottom_panel.visible, "再次点击后地主牌独立浮层隐藏")

	# 回归：圆桌座位包含全部玩家，本家位于下方，席位必须显示积分。
	var seat_layer = _ui_part(table, "_seat_layer")
	_check(seat_layer != null and seat_layer.get_child_count() == 3, "三人圆桌渲染 3 个席位")
	var felt_panel = _ui_part(table, "_felt_panel")
	_check(felt_panel != null and felt_panel.size.x <= 420.0, "中央公共出牌区保持紧凑宽度")
	if seat_layer != null and seat_layer.get_child_count() == 3:
		var viewer_seat := int(bid_state.get("viewerSeat", -1))
		var viewer_panel: Control = null
		var score_found := false
		for panel in seat_layer.get_children():
			_check(_node_text_contains(panel, "积分"), "席位卡片显示积分")
			if int(panel.get_meta("seat", -1)) == viewer_seat:
				viewer_panel = panel
		_check(viewer_panel != null, "圆桌包含本家席位")
		if viewer_panel != null:
			_check(viewer_panel.position.y > seat_layer.size.y * 0.65, "本家席位位于圆桌下方")

	var guard := 0
	while str(room.phase) == "bidding" and guard < 10:
		guard += 1
		var seat := int(room.bidTurnSeat)
		var player_id := str(room.seats[seat])
		var score := 3 if guard == 1 else 0
		var bid_result: Dictionary = server.handle_action({
			"roomCode": code, "playerId": player_id, "action": "bid", "score": score,
		})
		if not bool(bid_result.get("ok", false)):
			_check(false, "叫分（%s）" % str(bid_result.get("error", "")))
			return
		table.update_state(bid_result["state"])
	_check(str(room.phase) == "postLandlordDecision", "叫分结束进入加倍/明牌询问")
	var post_snapshot: Dictionary = State.build_state(room, bid_player)
	_check(int(post_snapshot.get("phaseTimeoutMs", 0)) == 5000, "询问阶段快照给出 5 秒时限")
	table.update_state(post_snapshot)
	_check(_find_button(_ui_part(table, "_actions"), "加倍卡 ×2") != null, "询问阶段显示加倍卡按钮")
	_check(_find_button(_ui_part(table, "_actions"), "明牌 ×2") != null, "询问阶段显示明牌按钮")
	_finish_post_decision_for_test(server, room, code)
	_check(str(room.phase) == "playing", "询问结束进入出牌")
	var turn_id := str(room.seats[int(room.turnSeat)])
	table.update_state(State.build_state(room, turn_id))
	_check(_card_count(table) == 20, "地主手牌 20 张")
	_check(_landlord_seat_is_highlighted(table), "地主席位显示主题强调底板与徽章")
	var turn_prompt: Label = _ui_part(table, "_turn_prompt")
	var turn_seconds: Label = _ui_part(table, "_turn_seconds")
	var timer_panel: PanelContainer = _ui_part(table, "_turn_timer_panel")
	var timer_bar: ProgressBar = _ui_part(table, "_turn_timer_bar")
	_check(timer_panel != null and timer_panel.visible, "出牌阶段显示醒目的回合倒计时面板")
	_check(turn_seconds != null and turn_seconds.visible and str(turn_seconds.text).contains("剩余")
			and str(turn_seconds.text).contains("秒"),
		"倒计时明确写出剩余秒数")
	_check(timer_bar != null and timer_bar.visible and timer_bar.max_value > 0.0 \
			and timer_bar.value > 0.0, "倒计时进度条随剩余时间显示")
	_check(turn_prompt != null and turn_prompt.visible
			and (str(turn_prompt.text).contains("轮到你了") or str(turn_prompt.text).contains("等待")),
		"回合计时区分本家与其他玩家")
	var history_log: RichTextLabel = _ui_part(table, "_history_panel").get_node("%HistoryLog")
	_check(not str(history_log.text).is_empty(), "历史记录已渲染")

	# 回归：选牌后“出牌”按钮必须立即从禁用变为可用，并能发送当前选牌。
	var play_actions: Array = []
	table.action_requested.connect(func(body: Dictionary) -> void: play_actions.append(body))
	var hand_view = _ui_part(table, "_hand_view")
	var first_card = hand_view.get("_views")[0]
	var first_card_id: String = first_card.card_id()
	first_card.set_selected(true)
	first_card.clicked.emit(first_card_id)
	_check(_array_size(_ui_part(table, "_selected_ids")) == 1, "点击手牌后记录 1 张选牌")
	var play_button = _ui_part(table, "_play_button")
	_check(play_button != null, "轮到自己时显示出牌按钮")
	if play_button != null:
		_check(not play_button.disabled, "选牌后出牌按钮立即启用")
		play_button.pressed.emit()
		_check(play_actions.size() == 1, "点击出牌按钮会发送动作")
		if play_actions.size() == 1:
			var play_body: Dictionary = play_actions[0]
			_check(str(play_body.get("action", "")) == "play", "出牌动作名正确")
			var sent_ids: Array = play_body.get("cardIds", [])
			_check(sent_ids == [first_card_id], "出牌动作携带当前选中的牌")
		_check(_array_size(_ui_part(table, "_selected_ids")) == 0,
			"点击出牌后立即清空选牌状态")
		_check(_array_size(table.get_hand_panel().get_selected_ids()) == 0,
			"点击出牌后手牌视图不再有选中牌")
	# 回归：跟牌阶段点击“不要”后必须同样清空选牌，否则手牌会保持上浮无法继续操作。
	var pass_state := State.build_state(room, turn_id)
	pass_state["currentCombo"] = {
		"key": "single",
		"type": "single",
		"label": "单张",
		"mainRank": 3,
		"cardCount": 1,
	}
	table.update_state(pass_state)
	await process_frame
	hand_view = _ui_part(table, "_hand_view")
	hand_view.set_selection([first_card_id])
	_check(_array_size(_ui_part(table, "_selected_ids")) == 1, "跟牌测试前已选中一张牌")
	var pass_button := _find_button(_ui_part(table, "_actions"), "不要")
	_check(pass_button != null and not pass_button.disabled, "跟牌阶段不要按钮可用")
	if pass_button != null:
		pass_button.pressed.emit()
	_check(_array_size(_ui_part(table, "_selected_ids")) == 0, "点击不要后清空选牌状态")
	_check(_array_size(table.get_hand_panel().get_selected_ids()) == 0,
		"点击不要后手牌视图不再有选中牌")
	table.update_state(State.build_state(room, turn_id))
	# 回归：正常斗地主“提示”必须由服务端判断能否压制，并驱动选牌与状态文案。
	var hint_actions: Array = []
	table.action_requested.connect(func(body: Dictionary) -> void: hint_actions.append(body))
	var hint_button := _find_button(_ui_part(table, "_actions"), "提示")
	_check(hint_button != null, "轮到自己时显示提示按钮")
	_check(_find_button(_ui_part(table, "_actions"), "AI 建议") == null, "界面不再显示 AI 建议按钮")
	if hint_button != null:
		hint_button.pressed.emit()
		_check(hint_actions.size() == 1, "点击提示按钮会发送动作")
		if hint_actions.size() == 1:
			_check(str(hint_actions[0].get("action", "")) == "recommend", "提示沿用兼容动作 recommend")
			_check(int(hint_actions[0].get("hintIndex", -1)) == 0, "首次提示发送 hintIndex=0")

	var hint_hand: Array = room.hands[int(room.seat_of(turn_id))]
	if not hint_hand.is_empty():
		var first_hint := {
			"action": "play",
			"label": "单张",
			"hintIndex": 0,
			"hintCount": 2,
			"cards": [Cards.cards_to_dicts([hint_hand[0]])[0]],
		}
		table.call("_apply_hint", first_hint)
		_check(_array_size(_ui_part(table, "_selected_ids")) == 1, "出牌提示会自动选中牌")
		_check(str(_ui_part(table, "_tip_label").text).contains("1/2"), "提示文案显示候选序号")
		var hinted_play_button = _ui_part(table, "_play_button")
		_check(hinted_play_button != null and not hinted_play_button.disabled, "提示选牌后出牌按钮可用")
		if hint_hand.size() > 1:
			var second_hint := first_hint.duplicate(true)
			second_hint["label"] = "对子"
			second_hint["hintIndex"] = 1
			second_hint["cards"] = Cards.cards_to_dicts(hint_hand.slice(0, 2))
			table.call("_apply_hint", second_hint)
			_check(str(_ui_part(table, "_tip_label").text).contains("2/2"), "再次应用提示切换候选序号")
			_check(_array_size(_ui_part(table, "_selected_ids")) == 2, "切换提示会改成另一组牌")

	table.call("_apply_hint", { "action": "pass", "cards": [], "label": "要不起" })
	_check(_array_size(_ui_part(table, "_selected_ids")) == 0, "要不起提示会清空选牌")
	_check(str(_ui_part(table, "_tip_label").text) == "提示：要不起", "要不起提示文案正确")


	# 回归：叫分按钮必须把 action/score 送到服务器，并推进叫分状态。
	var bid_actions: Array = []
	table.action_requested.connect(func(body: Dictionary) -> void: bid_actions.append(body))
	room.make_round()
	var click_seat := int(room.bidTurnSeat)
	table.update_state(State.build_state(room, str(room.seats[click_seat])))
	var three_button := _find_button(_ui_part(table, "_actions"), "3 分")
	_check(three_button != null, "轮到叫分时显示 3 分按钮")
	if three_button != null:
		three_button.pressed.emit()
		_check(bid_actions.size() == 1, "点击叫分按钮会发送动作")
		if bid_actions.size() == 1:
			var click_body: Dictionary = bid_actions[0]
			_check(str(click_body.get("action", "")) == "bid", "叫分动作名正确")
			_check(int(click_body.get("score", -1)) == 3, "点击 3 分会发送 score=3")
			var click_result: Dictionary = server.handle_action({
				"roomCode": code,
				"playerId": str(room.seats[click_seat]),
				"action": click_body.get("action", ""),
				"score": click_body.get("score", -1),
			})
			_check(bool(click_result.get("ok", false)), "叫分动作被服务器接受")
			_check(room.bids[click_seat] == 3, "服务器记录 3 分")
			_check(int(room.bidTurnSeat) == (click_seat + 1) % room.seats.size(), "叫分后轮到下一位")
	# 回归：托管按钮必须发送目标状态，不能只发动作名。
	var emitted_actions: Array = []
	table.action_requested.connect(func(body: Dictionary) -> void: emitted_actions.append(body))
	room.phase = "playing"
	table.update_state(State.build_state(room, turn_id))
	var autoplay_button := _find_button(_ui_part(table, "_actions"), "AI 托管：关")
	_check(autoplay_button != null, "托管关闭时显示可开启按钮")
	if autoplay_button != null:
		autoplay_button.pressed.emit()
		_check(emitted_actions.size() == 1, "点击托管按钮会发送动作")
		if emitted_actions.size() == 1:
			var body: Dictionary = emitted_actions[0]
			_check(str(body.get("action", "")) == "toggleAutoPlay", "托管动作名正确")
			_check(body.get("enabled", false) == true, "开启托管会发送 enabled=true")

	var preview_state := State.build_state(room, turn_id)
	preview_state["autoPlayPreview"] = {
		"seat": 0,
		"action": "pass",
		"label": "不要",
		"cards": [],
		"deadline": 1,
		"remainingMs": 2500,
	}
	table.update_state(preview_state)
	_check(bool(_ui_part(table, "_preview_bar").visible), "托管预览条可见")
	table.queue_free()


func _test_marker_flow() -> void:
	var server = GameServer.new()
	var first = server.join({ "roomCode": "", "name": "甲", "playerId": "m1", "mode": "six3" })
	if not bool(first.get("ok", false)):
		_check(false, "六人局建房（%s）" % str(first.get("error", "")))
		return
	var code := str(first["roomCode"])
	for index in range(2, 7):
		server.join({ "roomCode": code, "name": "玩家%d" % index, "playerId": "m%d" % index })

	var start = server.handle_action({ "roomCode": code, "playerId": "m1", "action": "start" })
	if not bool(start.get("ok", false)):
		_check(false, "六人局开始（%s）" % str(start.get("error", "")))
		return
	var room = server.rooms[code]
	_check(str(room.phase) == "landlordAssignment" or str(room.phase) == "landlordCardSelection",
		"标记流程开局阶段正确（实际 %s）" % str(room.phase))

	# 两名地主标记可能落在同一人（先指定）或两人身上（直接选牌）。
	var pending_id := ""
	if str(room.phase) == "landlordAssignment":
		var pending_seat := int(room.pendingAssignmentSeat)
		pending_id = str(room.seats[pending_seat])
	else:
		pending_id = str(room.seats[int(room.landlordSeats[0])])
	var table = TableScene.instantiate()
	root.add_child(table)
	table.update_state(State.build_state(room, pending_id))
	_check(_child_count(_ui_part(table, "_actions")) > 0, "地主阶段有操作按钮")

	if str(room.phase) == "landlordAssignment":
		var assign = server.handle_action({ "roomCode": code, "playerId": pending_id, "action": "assignLandlord" })
		if not bool(assign.get("ok", false)):
			_check(false, "主机保留全部名额（%s）" % str(assign.get("error", "")))
			return
		table.update_state(State.build_state(room, pending_id))
	_check(str(room.phase) == "landlordCardSelection", "进入挑选地主牌阶段（实际 %s）" % str(room.phase))
	_check(bool(_ui_part(table, "_group_box").visible), "地主牌组面板可见")

	var guard := 0
	while str(room.phase) == "landlordCardSelection" and guard < 20:
		guard += 1
		var progressed := false
		for seat in room.landlordSeats:
			if room.pending_group_picks(int(seat)) <= 0:
				continue
			var group_id := ""
			for group in room.landlordGroups:
				if group["claimedBy"] == null:
					group_id = str(group["id"])
					break
			if group_id == "":
				break
			var result: Dictionary = Actions.handle(room, room.seats[int(seat)], {
				"action": "claimLandlordGroup", "groupId": group_id,
			})
			if not bool(result.get("ok", false)):
				_check(false, "认领地主牌组（%s）" % str(result.get("error", "")))
				return
			progressed = true
		if not progressed:
			break
	var landlord_id := str(room.seats[int(room.landlordSeats[0])])
	_check(str(room.phase) == "postLandlordDecision",
		"标记流程选牌结束进入加倍/明牌询问（实际 %s）" % str(room.phase))
	_finish_post_decision_for_test(server, room, code)
	table.update_state(State.build_state(room, landlord_id))
	_check(str(room.phase) == "playing", "标记流程进入出牌阶段（实际 %s）" % str(room.phase))
	var viewer_seat: int = room.seat_of(landlord_id)
	_check(_card_count(table) == room.hands[viewer_seat].size(),
		"地主手牌全部渲染（%d 张）" % room.hands[viewer_seat].size())
	_check_counter_remaining_explicit(table, 3, room)
	table.queue_free()


func _test_open_hand_flow() -> void:
	var server = GameServer.new()
	var first = server.join({ "roomCode": "", "name": "甲", "playerId": "o1", "mode": "classic3" })
	if not bool(first.get("ok", false)):
		_check(false, "明牌 UI 建房（%s）" % str(first.get("error", "")))
		return
	var code := str(first["roomCode"])
	server.join({ "roomCode": code, "name": "乙", "playerId": "o2" })
	server.join({ "roomCode": code, "name": "丙", "playerId": "o3" })
	var start = server.handle_action({ "roomCode": code, "playerId": "o1", "action": "start" })
	if not bool(start.get("ok", false)):
		_check(false, "明牌 UI 开局（%s）" % str(start.get("error", "")))
		return
	var room = server.rooms[code]
	var guard := 0
	while str(room.phase) == "bidding" and guard < 10:
		guard += 1
		var bid_seat := int(room.bidTurnSeat)
		var result: Dictionary = server.handle_action({
			"roomCode": code,
			"playerId": str(room.seats[bid_seat]),
			"action": "bid",
			"score": 3 if guard == 1 else 0,
		})
		if not bool(result.get("ok", false)):
			_check(false, "明牌 UI 叫分（%s）" % str(result.get("error", "")))
			return
	var landlord_id := str(room.seats[int(room.landlordSeats[0])])
	_check(str(room.phase) == "postLandlordDecision", "叫分结束进入加倍/明牌询问")
	var table = TableScene.instantiate()
	root.add_child(table)
	table.update_state(State.build_state(room, landlord_id))
	await process_frame

	var post_prompt: Label = _ui_part(table, "_turn_prompt")
	var post_seconds: Label = _ui_part(table, "_turn_seconds")
	_check(post_prompt != null and str(post_prompt.text).contains("加倍"),
		"询问阶段倒计时提示加倍/明牌")
	_check(post_seconds != null and post_seconds.visible and str(post_seconds.text).contains("剩余")
			and str(post_seconds.text).contains("秒"),
		"询问阶段明确显示剩余秒数")
	var double_button := _find_button(_ui_part(table, "_actions"), "加倍卡 ×2")
	var open_button := _find_button(_ui_part(table, "_actions"), "明牌 ×2")
	_check(double_button != null, "询问阶段显示“加倍卡 ×2”按钮")
	_check(open_button != null, "询问阶段显示“明牌 ×2”按钮")

	var emitted: Array = []
	table.action_requested.connect(func(body: Dictionary) -> void: emitted.append(body))
	if double_button != null:
		double_button.pressed.emit()
		_check(emitted.size() == 1, "点击加倍卡会发送动作")
		if emitted.size() == 1:
			_check(emitted[0] == { "action": "useDoubleCard" }, "加倍卡动作体只包含 useDoubleCard")
	var double_result: Dictionary = server.handle_action({
		"roomCode": code,
		"playerId": landlord_id,
		"action": "useDoubleCard",
	})
	_check(bool(double_result.get("ok", false)), "服务器接受加倍卡请求")
	_check(int(room.multiplier) == 2 and room.roundScore == 20, "加倍卡后倍率与总分各翻倍")
	table.update_state(State.build_state(room, landlord_id))
	await process_frame
	var doubled_button := _find_button(_ui_part(table, "_actions"), "已加倍 ×2")
	_check(doubled_button != null and doubled_button.disabled, "已加倍后按钮显示已加倍并禁用")

	var open_after_double := _find_button(_ui_part(table, "_actions"), "明牌 ×2")
	if open_after_double != null:
		open_after_double.pressed.emit()
		_check(emitted.size() == 2, "点击明牌会发送动作")
		if emitted.size() == 2:
			_check(emitted[1] == { "action": "declareOpenHand" }, "明牌动作体只包含 declareOpenHand")
	var declare_result: Dictionary = server.handle_action({
		"roomCode": code,
		"playerId": landlord_id,
		"action": "declareOpenHand",
	})
	_check(bool(declare_result.get("ok", false)), "服务器接受明牌请求")
	_check(int(room.multiplier) == 4 and room.roundScore == 40, "加倍后明牌继续叠加为 x4")
	table.update_state(State.build_state(room, landlord_id))
	await process_frame
	var open_after := _find_button(_ui_part(table, "_actions"), "已明牌 ×2")
	_check(open_after != null and open_after.disabled, "已明牌后按钮显示已明牌并禁用")

	var observer_id := ""
	for player_id in room.players:
		if str(player_id) != landlord_id and not bool(room.players[player_id].get("isBot", false)):
			observer_id = str(player_id)
			break
	table.update_state(State.build_state(room, observer_id))
	await process_frame
	var open_panel: Control = null
	for panel in _ui_part(table, "_seat_layer").get_children():
		if int(panel.get_meta("seat", -1)) == int(room.seat_of(landlord_id)):
			open_panel = panel
			break
	_check(open_panel != null, "观察者能看到明牌者席位")
	if open_panel != null:
		_check(_node_text_contains(open_panel, "明"), "明牌者席位显示明牌标记")
		_check(_node_text_contains(open_panel, "积分"), "明牌者席位仍显示积分")
		table.call("_show_open_hand", int(room.seat_of(landlord_id)), open_panel)
		var popup: PanelContainer = _ui_part(table, "_open_hand_popup")
		var cards_box: HBoxContainer = _ui_part(table, "_open_hand_cards")
		_check(popup.visible, "悬停明牌席位时浮层可见")
		_check(cards_box.get_child_count() == room.hands[int(room.seat_of(landlord_id))].size(),
			"浮层渲染明牌者全部手牌")
		_check(popup.mouse_filter == Control.MOUSE_FILTER_IGNORE, "浮层不截获鼠标事件")
		_check(cards_box.mouse_filter == Control.MOUSE_FILTER_IGNORE, "浮层牌区不截获鼠标事件")
		for card_view in cards_box.get_children():
			_check(card_view.mouse_filter == Control.MOUSE_FILTER_IGNORE, "浮层卡牌不截获鼠标事件")
		table.call("_hide_open_hand")
		_check(not popup.visible, "离开席位后浮层隐藏")

	# 地主底色/边框必须保持地主橙色，不被明牌状态覆盖。
	var landlord_panel: Control = null
	for panel in _ui_part(table, "_seat_layer").get_children():
		if int(panel.get_meta("seat", -1)) == int(room.seat_of(landlord_id)):
			landlord_panel = panel
			break
	if landlord_panel != null:
		var style = landlord_panel.get_theme_stylebox("panel")
		_check(style is StyleBoxFlat and landlord_panel.theme_type_variation == &"TableSeatPanel"
			and landlord_panel.has_meta("landlord_badge"),
			"地主明牌后保留普通底板和地主徽章")
	table.queue_free()

	# 询问结束后进入出牌，第一手打出后，加倍/明牌按钮彻底消失。
	_finish_post_decision_for_test(server, room, code)
	_check(str(room.phase) == "playing" and room.turnSeat != null, "询问结束后进入出牌")
	if str(room.phase) != "playing" or room.turnSeat == null:
		return
	var actor_id := str(room.seats[int(room.turnSeat)])
	var hand: Array = room.hands[int(room.turnSeat)]
	if not hand.is_empty():
		var play_result: Dictionary = server.handle_action({
			"roomCode": code,
			"playerId": actor_id,
			"action": "play",
			"cardIds": [hand[hand.size() - 1].id],
		})
		if bool(play_result.get("ok", false)):
			var second_table = TableScene.instantiate()
			root.add_child(second_table)
			second_table.update_state(State.build_state(room, actor_id))
			await process_frame
			_check(_find_button(_ui_part(second_table, "_actions"), "明牌 ×2") == null
					and _find_button(_ui_part(second_table, "_actions"), "已明牌 ×2") == null
					and _find_button(_ui_part(second_table, "_actions"), "加倍卡 ×2") == null
					and _find_button(_ui_part(second_table, "_actions"), "已加倍 ×2") == null,
				"本局首手打出后不再显示加倍/明牌按钮")
			second_table.queue_free()

func _finish_post_decision_for_test(server, room, code: String) -> void:
	if str(room.phase) == "postLandlordDecision":
		room.finish_post_landlord_decision()
	if str(room.phase) == "firstPlayerSelection":
		var landlord_id := str(room.seats[int(room.landlordSeats[0])])
		var first_seat := int(room.firstPlayerCandidates[0]) \
			if not room.firstPlayerCandidates.is_empty() \
			else int(room.landlordSeats[0])
		var result: Dictionary = server.handle_action({
			"roomCode": code,
			"playerId": landlord_id,
			"action": "selectFirstPlayer",
			"firstSeat": first_seat,
		})
		if not bool(result.get("ok", false)):
			_check(false, "测试结束询问并选择先手（%s）" % str(result.get("error", "")))
	if server != null and room != null:
		server._sync_turn_timer(room)


func _child_count(node) -> int:
	if node == null:
		return 0
	return node.get_child_count()


## 房间管理：席位卡片上的换位/踢人按钮、权限与空位限制。
func _test_room_management_ui() -> void:
	print("=== 房间管理 UI ===")
	var server = GameServer.new()
	var first = server.join({ "roomCode": "", "name": "房主", "playerId": "m1", "mode": "classic3", "charm": 1000, "beans": 10000 })
	if not bool(first.get("ok", false)):
		_check(false, "房间管理 UI 建房（%s）" % str(first.get("error", "")))
		return
	var code := str(first["roomCode"])
	server.join({ "roomCode": code, "name": "客人", "playerId": "m2", "charm": 1000, "beans": 10000 })
	server.handle_action({ "roomCode": code, "playerId": "m1", "action": "addBots" })
	var room = server.rooms[code]
	var table = TableScene.instantiate()
	root.add_child(table)
	table.update_state(State.build_state(room, "m1"))
	await process_frame

	var requests: Array = []
	table.action_requested.connect(func(body: Dictionary) -> void: requests.append(body))
	var seat_layer = _ui_part(table, "_seat_layer")
	_check(seat_layer != null and seat_layer.get_child_count() == 3, "房间管理 UI 渲染三个席位")
	_check(_find_button(seat_layer, "换到空位") == null, "界面不再显示换到空位按钮")

	var panels := {}
	for panel in seat_layer.get_children():
		panels[int(panel.get_meta("seat", -1))] = panel
	var host_self: Control = panels.get(0)
	var guest_seat: Control = panels.get(1)
	var bot_seat: Control = panels.get(2)
	_check(host_self != null and _find_button(host_self, "换") == null, "自己的席位不显示换位按钮")
	_check(host_self != null and _find_button(host_self, "踢") == null, "自己的席位不显示踢出按钮")
	var guest_swap := _find_button(guest_seat, "换")
	var guest_kick := _find_button(guest_seat, "踢")
	var bot_kick := _find_button(bot_seat, "踢")
	_check(guest_swap != null, "房主可在其他真人席位看到换位按钮")
	_check(guest_kick != null, "房主可在其他真人席位看到踢出按钮")
	_check(bot_kick != null, "房主可在机器人席位看到踢出按钮")
	_check(bot_seat != null and _find_button(bot_seat, "换") != null, "房主可在机器人席位看到换位按钮")

	if guest_swap != null:
		guest_swap.pressed.emit()
		_check(requests.size() == 1 and str(requests[0].get("action", "")) == "moveSeat" \
				and int(requests[0].get("targetSeat", -1)) == 1, "点击换位会发送目标座位交换动作")
	if guest_kick != null:
		guest_kick.pressed.emit()
		_check(requests.size() == 2 and str(requests[1].get("action", "")) == "adminKick" \
				and int(requests[1].get("seat", -1)) == 1, "点击踢出会发送目标座位踢人动作")

	# 空位卡片同时提供“去此座”和主机“添加经典AI”入口。
	var empty_room = server.rooms[code]
	var bot_id = str(empty_room.seats[2])
	var bot_player: Dictionary = empty_room.players[bot_id].duplicate(true)
	empty_room.seats[2] = null
	empty_room.players.erase(bot_id)
	table.update_state(State.build_state(empty_room, "m1"))
	await process_frame
	seat_layer = _ui_part(table, "_seat_layer")
	_check(_find_button(seat_layer, "换到空位") == null, "底部不再显示旧的换到空位按钮")
	var empty_panel: Control = null
	for panel in seat_layer.get_children():
		if int(panel.get_meta("seat", -1)) == 2:
			empty_panel = panel
	_check(empty_panel != null and _find_button(empty_panel, "去此座") != null, "空位卡片显示去此座按钮")
	var advanced := _find_button(_ui_part(table, "_actions"), "添加战术AI")
	_check(advanced != null and _find_button(_ui_part(table, "_actions"), "添加经典AI") != null,
		"房主可分别添加经典AI和战术AI")
	if advanced != null:
		advanced.pressed.emit()
		_check(requests.back() == { "action": "addBots", "aiLevel": "advanced" }, "战术AI 按钮提交正确等级")
	_check(_find_button(_ui_part(table, "_actions"), "添加 V3 AI") == null, "默认隐藏实验 AI")
	table.experimental_ai = ["third", "fourth"]
	table.update_state(State.build_state(empty_room, "m1"))
	await process_frame
	var third := _find_button(_ui_part(table, "_actions"), "添加 V3 AI")
	_check(third != null, "房主可添加 V3 AI")
	if third != null:
		third.pressed.emit()
		_check(requests.back() == { "action": "addBots", "aiLevel": "third" }, "第三版AI 按钮提交正确等级")
	var fourth := _find_button(_ui_part(table, "_actions"), "添加 V4 fix-1 AI")
	_check(fourth != null, "房主可添加 V4 fix-1 AI")
	if fourth != null:
		fourth.pressed.emit()
		_check(requests.back() == { "action": "addBots", "aiLevel": "fourth" }, "第四版AI 按钮提交正确等级")
	var before_requests := requests.size()
	var empty_switch := _find_button(empty_panel, "去此座")
	if empty_switch != null:
		empty_switch.pressed.emit()
		_check(requests.size() == before_requests + 1 \
				and str(requests[before_requests].get("action", "")) == "moveSeat" \
				and int(requests[before_requests].get("targetSeat", -1)) == 2, "点击去此座会发送空位目标动作")
	# 恢复机器人，继续验证非房主视角。
	empty_room.seats[2] = bot_id
	empty_room.players[bot_id] = bot_player

	# AI 名字改由系统随机生成，界面不再提供改名按钮或弹窗入口。
	table.update_state(State.build_state(room, "m1"))
	await process_frame
	var bot_card: Control = table.get_table_board().get_seat_panel(2)
	var left := InputEventMouseButton.new()
	left.button_index = MOUSE_BUTTON_LEFT
	left.pressed = true
	_check(bot_card != null and _find_button(bot_card, "改名") == null,
		"AI 席位不再显示改名按钮")
	if bot_card != null:
		bot_card.gui_input.emit(left)
	var rename_layer = table.get("_modal_component")
	_check(rename_layer != null and rename_layer.get_mode() != "renameBot",
		"房主左键 AI 卡片不会打开改名弹窗")
	_check(_count_action(requests, "renameBot") == 0, "房主界面不会发送 renameBot 请求")

	# 非房主看不到踢人按钮和改名入口，但可以去空位或与已入座玩家交换。
	table.update_state(State.build_state(room, "m2"))
	await process_frame
	seat_layer = _ui_part(table, "_seat_layer")
	var guest_bot_card: Control = table.get_table_board().get_seat_panel(2)
	_check(guest_bot_card != null and _find_button(guest_bot_card, "改名") == null,
		"非房主视角同样没有 AI 改名入口")
	if guest_bot_card != null:
		guest_bot_card.gui_input.emit(left)
	_check(rename_layer != null and rename_layer.get_mode() != "renameBot",
		"非房主点击 AI 卡片不会打开改名弹窗")
	_check(_count_action(requests, "renameBot") == 0, "非房主界面不会发送 renameBot 请求")
	_check(_find_button(seat_layer, "踢") == null, "非房主看不到踢出按钮")
	for panel in seat_layer.get_children():
		var seat := int(panel.get_meta("seat", -1))
		if seat == 1:
			_check(_find_button(panel, "换") == null, "客人自己的席位不显示换位按钮")
		else:
			_check(_find_button(panel, "换") != null, "客人可看到其他已入座席位的换位按钮")
	var empty_room_for_guest = server.rooms[code]
	var bot_id_for_guest = str(empty_room_for_guest.seats[2])
	var bot_for_guest: Dictionary = empty_room_for_guest.players[bot_id_for_guest].duplicate(true)
	empty_room_for_guest.seats[2] = null
	empty_room_for_guest.players.erase(bot_id_for_guest)
	table.update_state(State.build_state(empty_room_for_guest, "m2"))
	await process_frame
	var guest_empty_panel: Control = null
	for panel in _ui_part(table, "_seat_layer").get_children():
		if int(panel.get_meta("seat", -1)) == 2:
			guest_empty_panel = panel
	_check(guest_empty_panel != null and _find_button(guest_empty_panel, "去此座") != null, "普通玩家可在空位卡片看到去此座入口")
	var guest_empty_button := _find_button(guest_empty_panel, "去此座")
	var before_guest_requests := requests.size()
	if guest_empty_button != null:
		guest_empty_button.pressed.emit()
		_check(requests.size() == before_guest_requests + 1 \
				and str(requests[before_guest_requests].get("action", "")) == "moveSeat" \
				and int(requests[before_guest_requests].get("targetSeat", -1)) == 2, "普通玩家点击去此座发送空位目标动作")
	empty_room_for_guest.seats[2] = bot_id_for_guest
	empty_room_for_guest.players[bot_id_for_guest] = bot_for_guest
	table.queue_free()


## 功能补齐：规则 / 计分榜 / 导出 / 手牌一览 / 自动提示 / 炸弹签名。
func _test_feature_panel() -> void:
	print("=== 功能补齐 ===")
	var server = GameServer.new()
	var first = server.join({ "roomCode": "", "name": "甲", "playerId": "f1", "mode": "classic3", "charm": 1000, "beans": 10000 })
	if not bool(first.get("ok", false)):
		_check(false, "功能测试建房（%s）" % str(first.get("error", "")))
		return
	var code := str(first["roomCode"])
	server.join({ "roomCode": code, "name": "乙", "playerId": "f2", "charm": 1000, "beans": 10000 })
	server.join({ "roomCode": code, "name": "丙", "playerId": "f3", "charm": 1000, "beans": 10000 })
	var start = server.handle_action({ "roomCode": code, "playerId": "f1", "action": "start" })
	if not bool(start.get("ok", false)):
		_check(false, "功能测试开局（%s）" % str(start.get("error", "")))
		return
	var room = server.rooms[code]
	var guard := 0
	while str(room.phase) == "bidding" and guard < 10:
		guard += 1
		var seat := int(room.bidTurnSeat)
		var bid_result: Dictionary = server.handle_action({
			"roomCode": code, "playerId": str(room.seats[seat]),
			"action": "bid", "score": 3 if guard == 1 else 0,
		})
		if not bool(bid_result.get("ok", false)):
			_check(false, "功能测试叫分（%s）" % str(bid_result.get("error", "")))
			return
	_check(str(room.phase) == "postLandlordDecision", "功能测试进入加倍/明牌询问")
	_finish_post_decision_for_test(server, room, code)
	_check(str(room.phase) == "playing", "功能测试进入出牌阶段")
	if str(room.phase) != "playing":
		return

	var turn_id := str(room.seats[int(room.turnSeat)])
	var table = TableScene.instantiate()
	root.add_child(table)
	table.update_state(State.build_state(room, turn_id))
	await process_frame

	var rules_button: Button = _ui_part(table, "_rules_button")
	var export_button: Button = _ui_part(table, "_export_button")
	var settings_button: Button = _ui_part(table, "_settings_button")
	_check(rules_button != null and export_button != null and settings_button != null,
		"顶栏绑定模式规则/设置按钮，导出按钮位于右侧栏")
	var info_tabs = _ui_part(table, "_info_tabs")
	_check(info_tabs != null and int(info_tabs.get_tab_count()) == 3, "信息栏包含三个页签")
	if info_tabs != null and int(info_tabs.get_tab_count()) == 3:
		_check(str(info_tabs.get_tab_title(0)) == "历史记录", "第一个页签名为历史记录")
		_check(str(info_tabs.get_tab_title(1)) == "聊天", "第二个页签名为聊天")
		_check(str(info_tabs.get_tab_title(2)) == "计分榜", "第三个页签名为计分榜")
	if export_button != null:
		_check(export_button.disabled, "对局进行中右侧栏导出按钮禁用")

	# 设置入口：顶栏齿轮打开设置弹窗，立即显示当前连接延迟并持续同步。
	if settings_button != null:
		var initial_volume := int(table.get_play_voice().get_volume_percent())
		table.set_latency(37)
		settings_button.pressed.emit()
		await process_frame
		_check(bool(_ui_part(table, "_modal_layer").visible), "点击齿轮打开设置弹窗")
		var modal_component = table.get("_modal_component")
		_check(modal_component != null and str(modal_component.get_mode()) == "settings",
			"弹窗模式切换为设置")
		var settings_body = _ui_part(table, "_modal_body")
		var settings_tabs: TabContainer = null
		var test_panel: PanelContainer = null
		var auto_check: Button = null
		var latency_label: Label = null
		var volume_slider: HSlider = null
		var volume_label: Label = null
		if settings_body != null:
			settings_tabs = settings_body.find_child("SettingsTabs", true, false) as TabContainer
			test_panel = settings_body.find_child("TestPanel", true, false) as PanelContainer
			auto_check = settings_body.find_child("AutoHintCheck", true, false) as Button
			latency_label = settings_body.find_child("LatencyValueLabel", true, false) as Label
			volume_slider = settings_body.find_child("VolumeSlider", true, false) as HSlider
			volume_label = settings_body.find_child("VolumeValueLabel", true, false) as Label
		_check(settings_tabs != null and int(settings_tabs.get_tab_count()) == 4, "设置弹窗包含系统、操作、美术资产和关于页签")
		if settings_tabs != null and int(settings_tabs.get_tab_count()) == 4:
			_check(str(settings_tabs.get_tab_title(0)) == "系统设置", "设置第一页签为系统设置")
			_check(str(settings_tabs.get_tab_title(1)) == "操作设置", "设置第二页签为操作设置")
			_check(str(settings_tabs.get_tab_title(2)) == "美术资产", "设置第三页签为美术资产")
			_check(str(settings_tabs.get_tab_title(3)) == "关于", "设置第四页签为关于")
			_check(latency_label != null and settings_tabs.get_tab_control(0).is_ancestor_of(latency_label), "网络延迟位于系统设置")
			_check(volume_slider != null and settings_tabs.get_tab_control(0).is_ancestor_of(volume_slider), "语音音量位于系统设置")
			_check(auto_check != null and settings_tabs.get_tab_control(1).is_ancestor_of(auto_check), "自动提示位于操作设置")
		_check(test_panel != null and not test_panel.visible, "普通房间设置中隐藏测试配置")
		_check(latency_label != null and str(latency_label.text) == "延迟 37 ms",
			"设置弹窗打开后立即显示当前网络延迟")
		if latency_label != null:
			table.set_latency(52)
			_check(str(latency_label.text) == "延迟 52 ms", "设置弹窗打开时延迟变化会即时刷新")
		_check(volume_slider != null and volume_label != null, "设置弹窗包含音量滑块和百分比标签")
		if volume_slider != null and volume_label != null:
			_check(absf(volume_slider.value - float(initial_volume)) < 0.5,
				"设置弹窗按当前提示音音量初始化滑块")
			volume_slider.value = 25.0
			_check(int(table.get_play_voice().get_volume_percent()) == 25,
				"拖动滑块立即更新出牌提示音音量")
			_check(str(volume_label.text) == "25%", "音量百分比标签随滑块更新")
			_check(absf(float(table.get_play_voice().get_volume_db()) - linear_to_db(0.25)) < 0.01,
				"滑块音量立即应用到语音播放器")
			volume_slider.value = 0.0
			_check(absf(float(table.get_play_voice().get_volume_db()) + 80.0) < 0.01,
				"音量拖到 0% 时播放器进入静音")
		var effects_slider := settings_body.find_child("EffectsSlider", true, false) as HSlider
		var effects = table.get_play_voice().effects
		var old_effects: int = effects.volume_percent
		_check(effects_slider != null and effects_slider.value == old_effects, "音效滑块独立初始化")
		if effects_slider != null:
			effects_slider.value = 42
			_check(effects.volume_percent == 42 and table.get_play_voice().get_volume_percent() == 0, "调节音效不覆盖语音静音")
			effects_slider.value = 0
			effects.reset()
			effects.play_effect("egg")
			_check(effects._channels[1].stream == null and effects._channels[1].volume_db == -80, "音效静音不启动播放器")
			effects_slider.value = old_effects
		# 自动提示由操作设置控制：打开后只请求一次，同一回合刷新不会重复请求。
		var auto_hint_actions: Array = []
		table.action_requested.connect(func(body: Dictionary) -> void: auto_hint_actions.append(body))
		if auto_check != null:
			auto_check.button_pressed = true
			_check(_count_action(auto_hint_actions, "recommend") == 1, "勾选操作设置中的自动提示会发送一次提示请求")
		table.call("_close_modal")
		_check(not bool(_ui_part(table, "_modal_layer").visible), "关闭设置弹窗后遮罩收起")
		table.update_state(State.build_state(room, turn_id))
		await process_frame
		_check(_count_action(auto_hint_actions, "recommend") == 1, "自动提示在同一回合刷新时不重复请求")
		table.get_play_voice().set_volume_percent(initial_volume)

		# 测试配置已迁入系统设置，仅房主在测试模式等待/结算阶段显示。
		var test_state := State.build_state(room, turn_id).duplicate(true)
		test_state["canEditTestConfig"] = true
		test_state["testConfig"] = {
			"farmerHandCount": 26,
			"landlordWinNeed": 2,
			"farmerWinNeed": 3,
			"landlordCardsVisible": false,
		}
		table.update_state(test_state)
		await process_frame
		settings_button.pressed.emit()
		await process_frame
		settings_body = _ui_part(table, "_modal_body")
		test_panel = settings_body.find_child("TestPanel", true, false) as PanelContainer
		var test_box = settings_body.find_child("TestBox", true, false) as VBoxContainer
		_check(test_panel != null and test_panel.visible, "可编辑测试配置时系统设置显示测试面板")
		var test_config_actions: Array = []
		table.action_requested.connect(func(body: Dictionary) -> void: test_config_actions.append(body))
		var apply_test_button := _find_button(test_box, "应用测试配置")
		_check(apply_test_button != null, "测试配置面板包含应用按钮")
		if apply_test_button != null:
			apply_test_button.pressed.emit()
			var submit_count := _count_action(test_config_actions, "setTestConfig")
			_check(submit_count == 1, "应用测试配置发送 setTestConfig 动作")
			if submit_count == 1:
				var sent_config: Dictionary = test_config_actions[0].get("config", {})
				_check(int(sent_config.get("farmerHandCount", 0)) == 26
						and int(sent_config.get("landlordWinNeed", 0)) == 2
						and int(sent_config.get("farmerWinNeed", 0)) == 3
						and not bool(sent_config.get("landlordCardsVisible", true)),
					"测试配置动作载荷与设置面板一致")
		table.call("_close_modal")
		table.update_state(State.build_state(room, turn_id))
		await process_frame

	# 席位头像与信息：每个占用席位显示 44px 方形头像，积分位于头像下方。
	var occupied_panels: Array = []
	var hero_avatar_count := 0
	for panel in _ui_part(table, "_seat_layer").get_children():
		var seat_value := int(panel.get_meta("seat", -1))
		if seat_value < 0 or not panel.has_meta("avatar"):
			continue
		occupied_panels.append(panel)
		var avatar: Control = panel.get_meta("avatar")
		var score_label: Label = panel.get_meta("score_label")
		_check(avatar != null and avatar.size.x == avatar.size.y,
			"占用席位 %d 显示方形头像" % seat_value)
		_check(avatar != null and avatar.size.x >= 48.0 and avatar.size.x <= 56.0,
			"占用席位 %d 头像放大且不挤占席位卡" % seat_value)
		_check(avatar != null and avatar.mouse_filter == Control.MOUSE_FILTER_STOP,
			"占用席位 %d 头像可接收悬停和右键事件" % seat_value)
		var is_host_seat := str(room.seats[seat_value]) == str(room.hostId)
		var is_hero := avatar != null and avatar.has_method("is_hero_avatar") \
				and bool(avatar.call("is_hero_avatar"))
		_check(is_hero == is_host_seat,
			"占用席位 %d 仅房主使用 Demon Princess 头像" % seat_value)
		if is_hero:
			hero_avatar_count += 1
		_check(score_label != null and score_label.get_global_rect().position.x \
				>= avatar.get_global_rect().end.x - 1.0 and score_label.clip_text,
			"占用席位 %d 积分使用头像右侧的单行数值区" % seat_value)
	_check(occupied_panels.size() == (room.seats as Array).size(), "所有占用席位都生成了头像和积分列")
	_check(hero_avatar_count == 1, "房间里只有一个房主头像使用 Demon Princess")

	# 送礼与个人信息入口：右键其他玩家头像打开紧凑浮层，非头像区域不触发。
	_check(_find_button(_ui_part(table, "_actions"), "🎁 送 ") == null, "底部操作区不再显示送礼按钮")
	var gift_requests: Array = []
	table.action_requested.connect(func(body: Dictionary) -> void: gift_requests.append(body))
	var target_panel: Control = null
	var target_seat := -1
	var target_name := ""
	for panel in _ui_part(table, "_seat_layer").get_children():
		var seat_value := int(panel.get_meta("seat", -1))
		if seat_value < 0 or not panel.has_meta("avatar") or seat_value == int(room.turnSeat):
			continue
		target_panel = panel
		target_seat = seat_value
		target_name = str(room.players[str(room.seats[seat_value])].name)
		break
	_check(target_panel != null, "存在可右键查看信息与送礼的其他席位")
	var gift_popup = _ui_part(table, "_gift_popup")
	_check(gift_popup != null, "牌桌场景实例化 GiftPopup 子场景")
	if gift_popup != null:
		_check(gift_popup.mouse_filter == Control.MOUSE_FILTER_IGNORE,
			"送礼浮层根节点不拦截全屏鼠标")
		_check(gift_popup.get_panel().mouse_filter == Control.MOUSE_FILTER_STOP,
			"送礼浮层内部面板接收鼠标")
		_check(not (table.get("state").get("socialGiftItems", []) as Array).is_empty(),
			"初始状态包含礼物列表")
	if target_panel != null and gift_popup != null:
		var target_avatar: Control = target_panel.get_meta("avatar")
		var right_click := InputEventMouseButton.new()
		right_click.button_index = MOUSE_BUTTON_RIGHT
		right_click.pressed = true
		right_click.position = target_avatar.get_global_rect().get_center()
		table.call("_input", right_click)
		await process_frame
		_check(bool(gift_popup.visible), "右键玩家头像打开信息与送礼浮层")
		_check(gift_popup.get_target_seat() == target_seat, "浮层绑定被右键的玩家")
		# 左键点在浮层内不关闭；点在浮层外关闭，并且不依赖底层控件是否消费事件。
		var popup_panel: PanelContainer = gift_popup.get_panel()
		var inside_click := InputEventMouseButton.new()
		inside_click.button_index = MOUSE_BUTTON_LEFT
		inside_click.pressed = true
		inside_click.position = popup_panel.get_global_rect().get_center()
		gift_popup.call("_input", inside_click)
		_check(bool(gift_popup.visible), "左键点击信息浮层内部不会关闭浮层")
		var outside_click := InputEventMouseButton.new()
		outside_click.button_index = MOUSE_BUTTON_LEFT
		outside_click.pressed = true
		outside_click.position = Vector2(2, 2)
		gift_popup.call("_input", outside_click)
		_check(not bool(gift_popup.visible), "左键点击信息浮层外部会关闭浮层")
		right_click.position = target_avatar.get_global_rect().get_center()
		table.call("_input", right_click)
		await process_frame
		_check(bool(gift_popup.visible), "浮层由外部左键关闭后仍可再次打开")
		_check(str(gift_popup.get_title_label().text).contains(target_name), "浮层标题包含玩家名")
		var profile_panel: PanelContainer = gift_popup.get_profile_panel()
		var profile_texts := ["魅力值", "欢乐豆", "当前积分", "段位", "胜率"]
		for profile_text in profile_texts:
			_check(_node_text_contains(profile_panel, profile_text),
				"个人信息区预留%s位置" % profile_text)
		var target_score: float = float(room.players[str(room.seats[target_seat])].score)
		var score_text := TableNumberFormat.format_score(target_score)
		_check(str(gift_popup.get_score_label().text) == score_text, "个人信息显示当前真实积分")
		_dismiss_gift_popup(gift_popup)
		# 右键席位其他区域不会误触发送礼浮层。
		right_click.position = target_avatar.get_global_rect().position \
			+ Vector2(target_avatar.size.x + 5.0, target_avatar.size.y * 0.5)
		table.call("_input", right_click)
		await process_frame
		_check(not bool(gift_popup.visible), "右键头像以外的席位区域不会打开浮层")
		# 再从头像打开，验证状态广播不会误关正在使用的浮层。
		right_click.position = target_avatar.get_global_rect().get_center()
		table.call("_input", right_click)
		await process_frame
		_check(bool(gift_popup.visible), "再次右键头像可重新打开浮层")
		table.update_state(State.build_state(room, turn_id))
		await process_frame
		_check(bool(gift_popup.visible), "状态刷新不会误关送礼浮层")
		_check(gift_popup.get_target_seat() == target_seat, "状态刷新后送礼目标不变")
		# update_state 会重建席位卡片，后续点击前必须重新获取当前节点。
		target_panel = table.get_table_board().get_seat_panel(target_seat)
		target_avatar = target_panel.get_meta("avatar")
		var gift_panel: PanelContainer = gift_popup.get_panel()
		var compact_size := gift_panel.get_combined_minimum_size()
		_check(compact_size.x <= 260.0, "信息与送礼浮层保持紧凑宽度")
		var gift_scroll: ScrollContainer = gift_popup.get_gift_scroll()
		var items_row = gift_popup.get_items_grid()
		_check(gift_scroll != null and items_row is HBoxContainer, "礼物栏使用横向滚动容器和横向按钮行")
		_check(gift_popup.get_gift_bar().size.x <= compact_size.x + 0.5,
			"横向礼物栏不超出浮层宽度")
		if gift_scroll != null:
			gift_scroll.scroll_horizontal = 2
			await process_frame
			_check(int(gift_scroll.scroll_horizontal) == 2, "礼物栏支持横向滑动")
		_check(items_row.get_child_count() == 6, "送礼浮层渲染全部礼物")
		var item_button: Button = _find_button(items_row, "臭鸡蛋")
		_check(item_button != null, "送礼浮层渲染礼物按钮")
		if item_button != null:
			_check(item_button.custom_minimum_size.x <= 72.0, "礼物按钮保持紧凑尺寸")
			_check(item_button.text.contains("魅力") and item_button.tooltip_text.contains("魅力"),
				"礼物按钮明确标注消耗魅力")
			item_button.pressed.emit()
			var gift_body: Dictionary = {}
			for body in gift_requests:
				if str(body.get("action", "")) == "gift":
					gift_body = body
			_check(gift_body.get("action", "") == "gift"
					and int(gift_body.get("targetSeat", -1)) == target_seat
					and str(gift_body.get("itemId", "")) == "egg",
				"点击礼物按钮发送正确 gift 动作")
			_check(not bool(gift_popup.visible), "选择礼物后关闭浮层")
			_check(not (table.get("state").get("socialGiftItems", []) as Array).is_empty(),
				"选择礼物不会清空状态中的礼物列表")
		target_panel = table.get_table_board().get_seat_panel(target_seat)
		target_avatar = target_panel.get_meta("avatar")
		right_click.position = target_avatar.get_global_rect().get_center()
		table.call("_input", right_click)
		await process_frame
		_check(bool(gift_popup.visible), "选择礼物后仍可再次右键头像打开浮层")
		_check(gift_popup.get_target_seat() == target_seat, "再次打开仍绑定目标席位")
		# 浮层已打开时右键另一名玩家头像应直接切换目标。
		var other_panel: Control = null
		var other_seat := -1
		for panel in _ui_part(table, "_seat_layer").get_children():
			var seat_value := int(panel.get_meta("seat", -1))
			if seat_value < 0 or not panel.has_meta("avatar") \
					or seat_value == int(room.turnSeat) or seat_value == target_seat:
				continue
			other_panel = panel
			other_seat = seat_value
			break
		if other_panel != null:
			var other_avatar: Control = other_panel.get_meta("avatar")
			right_click.position = other_avatar.get_global_rect().get_center()
			table.call("_input", right_click)
			await process_frame
			_check(bool(gift_popup.visible) and gift_popup.get_target_seat() == other_seat,
				"浮层打开时可右键另一玩家头像切换目标")
		var close_button: Button = gift_popup.get_close_button()
		if close_button != null:
			close_button.pressed.emit()
		_check(not bool(gift_popup.visible), "关闭按钮收起浮层")
		_check(not (table.get("state").get("socialGiftItems", []) as Array).is_empty(),
			"收起浮层不会清空状态中的礼物列表")
		target_panel = table.get_table_board().get_seat_panel(target_seat)
		target_avatar = target_panel.get_meta("avatar")
		right_click.position = target_avatar.get_global_rect().get_center()
		table.call("_input", right_click)
		await process_frame
		_check(bool(gift_popup.visible), "关闭后再次右键头像可重新打开浮层")
		# 右键自己的头像仍可查看个人信息，但礼物按钮全部禁用。
		var viewer_panel: Control = table.get_table_board().get_seat_panel(int(room.turnSeat))
		if viewer_panel != null and viewer_panel.has_meta("avatar"):
			var viewer_avatar: Control = viewer_panel.get_meta("avatar")
			right_click.position = viewer_avatar.get_global_rect().get_center()
			table.call("_input", right_click)
			await process_frame
			_check(bool(gift_popup.visible) and gift_popup.get_target_seat() == int(room.turnSeat),
				"右键自己的头像打开个人信息")
			var self_items = gift_popup.get_items_grid()
			var all_disabled: bool = self_items != null and self_items.get_child_count() > 0
			if self_items != null:
				for child in self_items.get_children():
					if child is Button and not child.disabled:
						all_disabled = false
			_check(all_disabled, "自己的信息浮层中礼物按钮全部禁用")
			var exchange_panel: PanelContainer = gift_popup.get_exchange_panel()
			var exchange_spin: SpinBox = gift_popup.get_exchange_amount_spin()
			var score_to_beans: Button = gift_popup.get_score_to_beans_button()
			var beans_to_score: Button = gift_popup.get_beans_to_score_button()
			_check(exchange_panel != null and exchange_panel.visible,
				"自己的信息浮层显示积分与欢乐豆兑换区")
			_check(score_to_beans != null and beans_to_score != null and exchange_spin != null,
				"兑换区提供输入框和双向兑换按钮")
			if exchange_spin != null and score_to_beans != null and beans_to_score != null:
				var viewer_id := str(room.seats[int(room.turnSeat)])
				var viewer_player: Dictionary = room.players[viewer_id]
				viewer_player["score"] = 100
				viewer_player["beans"] = 10000
				viewer_player["charm"] = 1000
				var exchange_state := State.build_state(room, viewer_id)
				table.update_state(exchange_state)
				gift_popup.show_for(
					int(room.turnSeat), str(viewer_player.name), exchange_state.get("socialGiftItems", []),
					gift_popup.get_panel().get_global_rect().end, viewer_player, false, true, "", {}, true
				)
				exchange_spin.value = 25
				gift_requests.clear()
				score_to_beans.pressed.emit()
				beans_to_score.pressed.emit()
				_check(_count_action(gift_requests, "exchangeResources") == 2,
					"点击双向兑换按钮发送 exchangeResources 动作")
				var exchange_actions: Array = gift_requests.filter(
					func(body: Dictionary) -> bool: return str(body.get("action", "")) == "exchangeResources")
				_check(exchange_actions.size() == 2
						and str(exchange_actions[0].get("direction", "")) == "scoreToBeans"
						and int(exchange_actions[0].get("amount", 0)) == 25
						and str(exchange_actions[1].get("direction", "")) == "beansToScore"
						and int(exchange_actions[1].get("amount", 0)) == 25,
					"兑换动作方向与整数数量正确")
				exchange_spin.value = 101
				gift_popup.update_profile(viewer_player, {"score": 100, "beans": 10000, "charm": 1000})
				_check(score_to_beans.disabled, "积分不足时积分兑换欢乐豆按钮禁用")
				exchange_spin.value = 10001
				gift_popup.update_profile(viewer_player, {"score": 100, "beans": 10000, "charm": 1000})
				_check(beans_to_score.disabled, "欢乐豆不足时欢乐豆兑换积分按钮禁用")
			if close_button != null:
				close_button.pressed.emit()
		_check(not bool(_ui_part(table, "_modal_layer").visible), "信息与送礼浮层不使用中央大弹窗")
	_test_gift_fx(table, room, turn_id, target_seat)
	# 规则弹窗：顶栏模式入口同时承担规则入口。
	if rules_button != null:
		rules_button.pressed.emit()
		_check(bool(_ui_part(table, "_modal_layer").visible), "点击模式入口打开规则弹窗")
		var body = _ui_part(table, "_modal_body")
		_check(_node_text_contains(body, "当前配置"), "规则弹窗包含当前配置")
		_check(_node_text_contains(body, "每组地主牌：3 张"), "规则弹窗显示地主牌组大小")
		_check(_node_text_contains(body, "出牌 · 压牌"), "规则弹窗包含出牌规则")
		_check(_node_text_contains(body, "胜利规则"), "规则弹窗包含胜利规则")
		var modal_layer: Control = _ui_part(table, "_modal_layer")
		var hand = _ui_part(table, "_hand_view")
		if hand.get_child_count() > 0:
			var highest_hand_z := 0
			for card in hand.get_children():
				highest_hand_z = maxi(highest_hand_z, card.z_index)
			_check(modal_layer.z_index > highest_hand_z, "规则弹窗绘制在手牌上方")
			_check(not hand.is_drag_active(), "打开规则时结束滑过选牌")
		table.call("_close_modal")
		_check(not bool(_ui_part(table, "_modal_layer").visible), "关闭按钮收起规则弹窗")

	# 计分榜：右侧栏第三页签先请求归档，再喂回真实结构的归档。
	var archives_requests: Array = []
	table.action_requested.connect(func(body: Dictionary) -> void: archives_requests.append(body))
	var right_rail_component = table.get_right_rail()
	right_rail_component.select_scoreboard_tab()
	var asked := false
	for body in archives_requests:
		if str(body.get("action", "")) == "archives":
			asked = true
	_check(asked, "打开计分榜页签会请求归档数据")
	_check(right_rail_component.is_expanded(), "计分榜页签会展开右侧栏")
	_check(int(right_rail_component.get_info_tabs().current_tab) == 2, "右侧栏切换到计分榜页签")
	_check(not bool(_ui_part(table, "_modal_layer").visible), "计分榜不再弹出中央大弹窗")
	var turn_seat := int(room.turnSeat)
	var archive := {
		"round": 1,
		"winnerCamp": "landlord",
		"settlement": {
			"poolScore": 20, "unitScore": 10, "multiplier": 1,
			"playerIds": [room.seats[turn_seat], room.seats[(turn_seat + 1) % 3], room.seats[(turn_seat + 2) % 3]],
			"deltas": [10.0, -5.0, -5.0],
		},
		"players": [
			{ "id": room.seats[turn_seat], "seat": turn_seat, "name": "甲", "role": "地主", "isBot": false, "score": 110.0, "roundDelta": 10.0 },
			{ "id": room.seats[(turn_seat + 1) % 3], "seat": (turn_seat + 1) % 3, "name": "乙", "role": "农民", "isBot": false, "score": 95.0, "roundDelta": -5.0 },
			{ "id": room.seats[(turn_seat + 2) % 3], "seat": (turn_seat + 2) % 3, "name": "丙", "role": "农民", "isBot": false, "score": 95.0, "roundDelta": -5.0 },
		],
	}
	table.call("handle_result", "archives", { "archives": [archive] })
	await process_frame
	var scoreboard_panel = right_rail_component.get_scoreboard_panel()
	_check(_node_text_contains(scoreboard_panel, "第 1 局"), "右侧栏计分榜渲染局号行")
	_check(_node_text_contains(scoreboard_panel, "+10"), "右侧栏计分榜渲染正分变化")
	_check(_node_text_contains(scoreboard_panel, "-5"), "右侧栏计分榜渲染负分变化")
	_check(_node_text_contains(scoreboard_panel, "胜率"), "右侧栏计分榜渲染胜率卡片")
	right_rail_component.set_expanded(false)

	# 纯逻辑：计分榜汇总与炸弹签名
	var TableScript = load("res://scripts/ui/table.gd")
	var summary_players: Array = TableScript.scoreboard_players([archive], [])
	_check(summary_players.size() == 3, "计分榜静态汇总覆盖全部归档玩家")
	if summary_players.size() == 3:
		var landlord_row: Dictionary = {}
		var farmer_row: Dictionary = {}
		for row in summary_players:
			if str(row["key"]) == str(room.seats[turn_seat]):
				landlord_row = row
			elif farmer_row.is_empty():
				farmer_row = row
		_check(not landlord_row.is_empty(), "计分榜汇总包含地主")
		if not landlord_row.is_empty():
			_check(int(landlord_row["wins"]) == 1 and int(landlord_row["rounds"]) == 1, "地主胜局统计正确")
			_check(float(landlord_row["total"]) == 110.0, "总分取最后归档分数")
		if not farmer_row.is_empty():
			_check(int(farmer_row["wins"]) == 0 and int(farmer_row["rounds"]) == 1, "农民胜局统计正确")
	var bomb_state := {
		"round": 2, "lastPlaySeat": 1,
		"currentCombo": {
			"type": "bomb", "key": "bomb-4-10", "bombKind": "star",
			"n": 4, "m": 0, "mainRank": 10, "cardCount": 4, "bigCount": 0,
		},
	}
	_check(TableScript.bomb_signature_of(bomb_state) != "", "炸弹签名识别炸弹")
	_check(TableScript.bomb_signature_of(bomb_state).contains("bomb-4-10"), "炸弹签名包含牌型 key")
	_check(TableScript.bomb_signature_of({ "currentCombo": { "type": "single" } }) == "",
		"普通牌型不触发炸弹签名")

	# 手牌检查模型：默认只包含自己的手牌，调试视角可看到 AI 手牌（不再使用右侧栏页面）。
	var inspect_entries: Array = TableScript.hand_inspect_entries(table.get("state"))
	_check(inspect_entries.size() == 3, "手牌一览包含全部玩家")
	var visible_count := 0
	for entry in inspect_entries:
		if entry["cards"] != null:
			visible_count += 1
	_check(visible_count == 1, "非调试视角只显示自己的手牌")
	var debug_state := State.build_state(room, turn_id)
	var neighbor_seat := (turn_seat + 1) % 3
	debug_state["debugHands"] = [{
		"seat": neighbor_seat,
		"name": str(room.players[room.seats[neighbor_seat]]["name"]),
		"role": "农民",
		"cards": Cards.cards_to_dicts(room.hands[neighbor_seat]),
	}]
	var debug_entries: Array = TableScript.hand_inspect_entries(debug_state)
	var debug_visible := false
	for entry in debug_entries:
		if int(entry["seat"]) == neighbor_seat and entry["cards"] != null and str(entry["cards_text"]) != "":
			debug_visible = true
	_check(debug_visible, "调试身份可在手牌检查模型看到 AI 手牌")

	# 导出：出完牌进入 ended 后启用，并输出完整的对局记录结构
	var landlord_seat := int(room.landlordSeat)
	room.hands[landlord_seat] = [room.hands[landlord_seat][0]]
	room.turnSeat = landlord_seat
	var Combo = load("res://scripts/core/combo.gd")
	var last_card = room.hands[landlord_seat][0]
	room.commit_play(room.players[room.seats[landlord_seat]], [last_card], Combo.list_combos([last_card])[0])
	_check(str(room.phase) == "ended", "强制结束本局用于导出测试")
	table.update_state(State.build_state(room, turn_id))
	await process_frame
	if export_button != null:
		_check(not export_button.disabled, "结束后右侧栏计分榜导出按钮启用")
	var export_text: String = table.call("build_export_text")
	_check(export_text.contains("斗地主对局记录"), "导出文本包含标题")
	_check(export_text.contains("房间：%s" % code), "导出文本包含房间号")
	_check(export_text.contains("模式：3 人 · 1 副 · 1 地主"), "导出文本包含模式描述")
	_check(export_text.contains("阵营胜利"), "导出文本包含胜利事件")
	_check(export_text.contains("结算：本局总分"), "导出文本包含结算行")
	_check(export_text.contains("终局剩余手牌："), "导出文本包含终局剩余手牌")
	_check(export_text.contains("\r\n"), "导出文本使用 CRLF 换行")
	var filename: String = table.call("export_filename")
	_check(filename.begins_with("斗地主-%s-第1局-" % code), "导出文件名含房间与局号")
	_check(filename.ends_with(".txt"), "导出文件名以 .txt 结尾")
	var probe_path := ProjectSettings.globalize_path("user://export_probe.txt")
	table.call("_save_export", probe_path)
	var saved := FileAccess.open(probe_path, FileAccess.READ)
	_check(saved != null, "导出文件写入成功")
	if saved != null:
		var saved_lines := saved.get_as_text().split("\r\n")
		var expected_lines := export_text.split("\r\n")
		_check(saved_lines.size() > 4 and saved_lines[4].begins_with("导出时间："),
			"导出文件记录保存时的时间")
		if saved_lines.size() > 4 and expected_lines.size() > 4:
			# 构建文本和保存文件可能跨过一秒，单独核对时间行。
			saved_lines.remove_at(4)
			expected_lines.remove_at(4)
		_check(saved_lines == expected_lines, "导出文件其余内容与文本构建一致")
		saved.close()
	DirAccess.remove_absolute(probe_path)

	# 结束后手牌检查模型应使用 remainingHands 显示所有未出完的玩家
	var ended_entries: Array = TableScript.hand_inspect_entries(table.get("state"))
	var ended_visible := 0
	for entry in ended_entries:
		if entry["cards"] != null:
			ended_visible += 1
	_check(ended_visible >= 2, "结束后剩余手牌对所有人可见")

	# 本局结算：居中的紧凑面板，支持关闭；同一局状态刷新不重弹，下一局重新显示。
	await process_frame
	await process_frame
	var board = table.get_table_board()
	_check(board.is_settlement_visible(), "本局结束后自动显示居中结算面板")
	var settlement_panel: PanelContainer = board.get_settlement_panel()
	var settlement_close: Button = board.get_settlement_close_button()
	_check(settlement_panel != null and settlement_close != null, "结算面板包含关闭按钮")
	if settlement_panel != null:
		var panel_center: Vector2 = settlement_panel.get_global_rect().get_center()
		var board_center: Vector2 = board.get_table_area().get_global_rect().get_center()
		_check(panel_center.distance_to(board_center) <= 8.0, "结算面板在牌桌区域内居中")
		_check(settlement_panel.size.x <= 620.0, "结算面板保持紧凑宽度，不遮挡整张牌桌")
	if settlement_close != null:
		_check(settlement_close.text == "关闭", "结算关闭按钮显示关闭文字")
		_check(settlement_close.get_theme_stylebox("normal") is StyleBoxFlat,
			"结算关闭按钮使用主题圆角底板")
		var close_color := settlement_close.get_theme_color("font_color")
		_check(close_color.a >= 0.9 and close_color.get_luminance() < 0.4,
			"结算关闭按钮文字在浅色按钮上清晰可读")
		_check(settlement_close.get_theme_font_size("font_size") >= 12,
			"结算关闭按钮字号可读")
		var initial_close_remaining: float = board.get_settlement_auto_close_remaining()
		_check(initial_close_remaining > 9.0 and initial_close_remaining <= 10.0,
			"结算面板出现时启动 10 秒自动关闭计时")
		board.update_countdowns(4.0)
		var after_four_seconds: float = board.get_settlement_auto_close_remaining()
		_check(board.is_settlement_visible()
				and absf(after_four_seconds - (initial_close_remaining - 4.0)) <= 0.05,
			"结算自动关闭倒计时随时间推进")
		table.update_state(State.build_state(room, turn_id))
		await process_frame
		var after_refresh: float = board.get_settlement_auto_close_remaining()
		_check(board.is_settlement_visible() and after_refresh > 0.0
				and after_refresh <= after_four_seconds + 0.01,
			"同一结算状态刷新不会重置自动关闭倒计时")
		board.update_countdowns(after_refresh + 0.1)
		_check(not board.is_settlement_visible(), "结算面板 10 秒后自动关闭")
		table.update_state(State.build_state(room, turn_id))
		await process_frame
		_check(not board.is_settlement_visible(), "自动关闭后同一局刷新不会重新弹出")
		var next_round_state: Dictionary = State.build_state(room, turn_id).duplicate(true)
		next_round_state["round"] = int(next_round_state.get("round", 0)) + 1
		table.update_state(next_round_state)
		await process_frame
		_check(board.is_settlement_visible(), "下一局结算会重新显示")
		_check(board.get_settlement_auto_close_remaining() > 9.5
				and board.get_settlement_auto_close_remaining() <= 10.0,
			"下一局结算重新启动 10 秒自动关闭计时")
		settlement_close.pressed.emit()
		_check(not board.is_settlement_visible(), "点击关闭后结算面板立即隐藏")
	table.queue_free()


## 房主动作：首次不补播、悬停随机、出牌/不要/出完分别触发对应动作并只播一次。
func _test_host_avatar_animation() -> void:
	print("=== 房主头像动作 ===")
	var server = GameServer.new()
	var first = server.join({ "roomCode": "", "name": "房主", "playerId": "a1", "mode": "classic3" })
	if not bool(first.get("ok", false)):
		_check(false, "房主动画测试建房（%s）" % str(first.get("error", "")))
		return
	var code := str(first["roomCode"])
	server.join({ "roomCode": code, "name": "客人甲", "playerId": "a2" })
	server.join({ "roomCode": code, "name": "客人乙", "playerId": "a3" })
	var room = server.rooms[code]
	var table = TableScene.instantiate()
	root.add_child(table)
	var host_id := str(room.hostId)
	var host_seat := int(room.seat_of(host_id))
	var guest_seat := (host_seat + 1) % 3
	var guest_id := str(room.seats[guest_seat])
	var host_base := State.build_state(room, host_id)
	var guest_base := State.build_state(room, guest_id)

	# 第一次状态只建立动作序号基线，不补播历史动作。
	table.update_state(_make_avatar_test_state(host_base, 7, "play", host_seat))
	await process_frame
	var board = table.get_table_board()
	var animation = board.get_avatar_animation()
	var host_avatar: Control = board.get_host_avatar()
	var guest_panel: Control = board.get_seat_panel(guest_seat)
	_check(host_avatar != null and host_avatar.has_method("is_hero_avatar") \
			and bool(host_avatar.call("is_hero_avatar")), "房主席位加载 Demon Princess 头像")
	_check(guest_panel != null and guest_panel.has_meta("avatar") \
			and not bool(guest_panel.get_meta("avatar").call("is_hero_avatar")),
		"其他玩家继续使用普通头像")
	_check(animation.is_idle(), "首次快照不补播历史房主动作")

	# 非房主悬停房主头像随机播放 act1/act2；播放中不重复覆盖。
	table.update_state(_make_avatar_test_state(guest_base, 7, "play", host_seat))
	await process_frame
	host_avatar = board.get_host_avatar()
	_check(host_avatar != null, "非房主视角缓存房主头像节点")
	if host_avatar != null:
		host_avatar.mouse_entered.emit()
	var hover_clip := str(animation.get_clip())
	_check(hover_clip == "act1" or hover_clip == "act2", "鼠标悬停随机播放 act1 或 act2")
	_check(host_avatar != null and str(host_avatar.call("get_animation_clip")) == hover_clip,
		"悬停动作同步到房主头像绘制层")
	if host_avatar != null:
		host_avatar.mouse_entered.emit()
	_check(str(animation.get_clip()) == hover_clip, "播放入场动作时悬停不覆盖当前动作")
	board.update_countdowns(3.0)
	_check(animation.is_idle(), "悬停动作播放一次后自动回到 idle")
	_check(host_avatar != null and str(host_avatar.call("get_animation_clip")) == "idle",
		"动作结束后房主头像回到 idle 画面")

	# 房主自己悬停不会触发动作。
	table.update_state(_make_avatar_test_state(host_base, 7, "play", host_seat))
	await process_frame
	host_avatar = board.get_host_avatar()
	if host_avatar != null:
		host_avatar.mouse_entered.emit()
	_check(animation.is_idle(), "房主自己悬停头像不播放动作")

	# 普通出牌播放 come。
	var come_state := _make_avatar_test_state(guest_base, 8, "play", host_seat)
	table.update_state(come_state)
	await process_frame
	_check(str(animation.get_clip()) == "come" and animation.is_playing(), "房主普通出牌播放 come")
	host_avatar = board.get_host_avatar()
	_check(host_avatar != null and str(host_avatar.call("get_animation_clip")) == "come",
		"come 动作同步到房主头像")
	board.update_countdowns(0.20)
	var frame_before_refresh: int = int(animation.get_frame())
	table.update_state(come_state)
	await process_frame
	_check(animation.is_playing() and animation.get_frame() >= frame_before_refresh,
		"相同动作序号刷新不会重播 come")
	host_avatar = board.get_host_avatar()
	if host_avatar != null:
		host_avatar.mouse_entered.emit()
	_check(str(animation.get_clip()) == "come", "come 播放中悬停不会抢占动作")
	board.update_countdowns(3.0)
	_check(animation.is_idle(), "come 播放一次后回到 idle")

	# 其他座位动作不驱动房主头像；房主不要时播放 no。
	table.update_state(_make_avatar_test_state(guest_base, 9, "pass", guest_seat))
	await process_frame
	_check(animation.is_idle(), "其他座位动作不驱动房主动画")
	table.update_state(_make_avatar_test_state(guest_base, 10, "pass", host_seat))
	await process_frame
	_check(str(animation.get_clip()) == "no", "房主不要牌播放 no")
	host_avatar = board.get_host_avatar()
	_check(host_avatar != null and str(host_avatar.call("get_animation_clip")) == "no",
		"no 动作同步到房主头像")
	board.update_countdowns(3.0)
	_check(animation.is_idle(), "no 播放一次后回到 idle")

	# 房主出完牌播放 over，超时后回 idle。
	var over_state := _make_avatar_test_state(
		guest_base, 11, "play", host_seat, 0, 1, [host_seat]
	)
	table.update_state(over_state)
	await process_frame
	_check(str(animation.get_clip()) == "over", "房主出完牌播放 over")
	host_avatar = board.get_host_avatar()
	_check(host_avatar != null and str(host_avatar.call("get_animation_clip")) == "over",
		"over 动作同步到房主头像")
	board.update_countdowns(3.0)
	_check(animation.is_idle(), "over 播放一次后自动回到 idle")

	# 切换局数或房间时重置动画，且不会把旧动作补播到新一局。
	table.update_state(_make_avatar_test_state(guest_base, 12, "pass", host_seat))
	await process_frame
	_check(str(animation.get_clip()) == "no", "新动作序号可再次触发房主动作")
	var next_round_state := _make_avatar_test_state(guest_base, 12, "pass", host_seat)
	next_round_state["round"] = int(guest_base.get("round", 0)) + 1
	var next_round_action: Dictionary = next_round_state["lastAction"]
	next_round_action["round"] = next_round_state["round"]
	next_round_state["lastAction"] = next_round_action
	table.update_state(next_round_state)
	await process_frame
	_check(animation.is_idle(), "切换局数时重置房主动画且不补播")
	var room_reset_source := _make_avatar_test_state(next_round_state, 13, "pass", host_seat)
	table.update_state(room_reset_source)
	await process_frame
	_check(str(animation.get_clip()) == "no", "新一局中的房主动作可正常播放")
	var other_room_state := room_reset_source.duplicate(true)
	other_room_state["roomCode"] = str(other_room_state.get("roomCode", "")) + "-other"
	table.update_state(other_room_state)
	await process_frame
	_check(animation.is_idle(), "切换房间时重置房主动画且不补播")
	table.queue_free()


func _make_avatar_test_state(
	base: Dictionary,
	seq: int,
	action_type: String,
	actor_seat: int,
	host_card_count: int = 5,
	host_finished_position = null,
	finished_seats: Array = []
) -> Dictionary:
	var next_state: Dictionary = base.duplicate(true)
	var host_seat := -1
	var players: Array = next_state.get("players", [])
	for index in players.size():
		var player: Dictionary = players[index]
		if bool(player.get("isHost", false)):
			host_seat = int(player.get("seat", -1))
			player["cardCount"] = host_card_count
			player["finishedPosition"] = host_finished_position
			players[index] = player
	next_state["players"] = players
	next_state["finishedSeats"] = finished_seats.duplicate()
	next_state["lastActionSeq"] = seq
	next_state["lastAction"] = {
		"seq": seq,
		"type": action_type,
		"seat": actor_seat,
		"round": int(next_state.get("round", 0)),
	}
	return next_state



## 房主头像切换：左键自己的头像打开信息，按钮发送切换，默认头像禁用所有魔女特效。
func _test_host_avatar_switching() -> void:
	print("=== 房主更换头像 ===")
	var server = GameServer.new()
	var first = server.join({ "roomCode": "", "name": "房主", "playerId": "av1", "mode": "classic3" })
	if not bool(first.get("ok", false)):
		_check(false, "头像切换测试建房（%s）" % str(first.get("error", "")))
		return
	var code := str(first["roomCode"])
	server.join({ "roomCode": code, "name": "客人甲", "playerId": "av2" })
	server.join({ "roomCode": code, "name": "客人乙", "playerId": "av3" })
	var room = server.rooms[code]
	var host_id := str(room.hostId)
	var guest_id := str(room.seats[1])
	var host_seat := int(room.seat_of(host_id))
	var guest_seat := int(room.seat_of(guest_id))
	_check(bool(room.players[host_id].get("isDemonPrincess", false)),
		"新建房间的房主默认使用魔女头像")
	_check(not bool(room.players[guest_id].get("isDemonPrincess", true)),
		"新加入的非房主默认不使用魔女头像")

	var table = TableScene.instantiate()
	root.add_child(table)
	var avatar_requests: Array = []
	table.action_requested.connect(func(body: Dictionary) -> void: avatar_requests.append(body))
	table.update_state(State.build_state(room, host_id))
	await process_frame
	await process_frame
	var board = table.get_table_board()
	var host_avatar: Control = board.get_seat_panel(host_seat).get_meta("avatar")
	_check(host_avatar != null and bool(host_avatar.call("is_hero_avatar")),
		"房主默认头像渲染为 Demon Princess")
	var left_click := InputEventMouseButton.new()
	left_click.button_index = MOUSE_BUTTON_LEFT
	left_click.pressed = true
	left_click.position = host_avatar.get_global_rect().get_center()
	table.call("_input", left_click)
	await process_frame
	var gift_popup = _ui_part(table, "_gift_popup")
	_check(bool(gift_popup.visible) and gift_popup.get_target_seat() == host_seat,
		"房主左键自己的头像打开个人信息")
	var change_button: Button = gift_popup.get_change_avatar_button()
	_check(change_button != null and change_button.visible and change_button.text == "更换头像",
		"房主个人信息内显示更换头像按钮")
	if change_button != null:
		change_button.pressed.emit()
	_check(not bool(gift_popup.visible), "点击更换头像后关闭信息浮层")
	var avatar_request: Dictionary = {}
	for body in avatar_requests:
		if str(body.get("action", "")) == "setAvatar":
			avatar_request = body
	_check(avatar_request.get("action", "") == "setAvatar"
			and avatar_request.get("isDemonPrincess", true) == false,
		"更换头像按钮发送切换为默认头像的 setAvatar 请求")

	# 右键自己的房主头像仍可打开个人信息。
	await process_frame
	host_avatar = board.get_seat_panel(host_seat).get_meta("avatar")
	var right_click := InputEventMouseButton.new()
	right_click.button_index = MOUSE_BUTTON_RIGHT
	right_click.pressed = true
	right_click.position = host_avatar.get_global_rect().get_center()
	table.call("_input", right_click)
	await process_frame
	_check(bool(gift_popup.visible) and gift_popup.get_target_seat() == host_seat,
		"房主右键自己的头像仍可打开信息")
	_dismiss_gift_popup(gift_popup)

	# 客人查看房主信息时不显示更换头像按钮。
	table.update_state(State.build_state(room, guest_id))
	await process_frame
	await process_frame
	host_avatar = board.get_seat_panel(host_seat).get_meta("avatar")
	right_click.position = host_avatar.get_global_rect().get_center()
	table.call("_input", right_click)
	await process_frame
	_check(bool(gift_popup.visible) and gift_popup.get_target_seat() == host_seat,
		"客人右键房主头像打开其信息")
	_check(not gift_popup.get_change_avatar_button().visible,
		"非房主查看他人信息时不显示更换头像按钮")
	_dismiss_gift_popup(gift_popup)

	# 服务端动作切换为默认头像，状态投影保留显式 false。
	var switched := Actions.handle(room, host_id, { "action": "setAvatar", "isDemonPrincess": false })
	_check(bool(switched.get("ok", false)) and room.players[host_id]["isDemonPrincess"] == false,
		"setAvatar 动作可将房主切换为默认头像")
	table.update_state(State.build_state(room, host_id))
	await process_frame
	await process_frame
	board = table.get_table_board()
	var animation = board.get_avatar_animation()
	var default_avatar: Control = board.get_seat_panel(host_seat).get_meta("avatar")
	_check(default_avatar != null and not bool(default_avatar.call("is_hero_avatar")),
		"房主切换默认头像后渲染普通线条头像")
	_check(board.get_host_avatar() == null, "默认头像不再缓存为魔女头像节点")
	_check(animation == null, "默认头像没有魔女动画实例")
	default_avatar.mouse_entered.emit()
	_check(default_avatar.call("get_animation_clip") == "idle", "默认头像悬停不播放魔女动作")

	var fx = board.get_combo_fx()
	_check(fx != null and int(fx.trigger_count) == 0, "默认头像状态建立牌型特效基线")
	if fx != null:
		var plane_state := _make_combo_test_state(
			State.build_state(room, host_id),
			1,
			"play",
			host_seat,
			{ "type": "plane", "key": "plane:2:none:4", "label": "飞机" }
		)
		table.update_state(plane_state)
		await process_frame
		var rocket_state := _make_combo_test_state(
			State.build_state(room, host_id),
			2,
			"play",
			host_seat,
			{ "type": "bomb", "bombKind": "king", "key": "king:3:2", "label": "王炸" }
		)
		table.update_state(rocket_state)
		await process_frame
		_check(int(fx.trigger_count) == 0, "默认头像打出飞机和王炸都不触发魔女特效")

	table.update_state(State.build_state(room, guest_id))
	await process_frame
	table.call("_open_settings")
	await process_frame
	var settings = table.get_node("%ModalLayer").get_settings_component()
	var avatar_option: OptionButton = settings.get_node("%AvatarModeOption")
	var previous_mode := ArtAssetStore.avatar_mode()
	avatar_requests.clear()
	avatar_option.select(2)
	avatar_option.item_selected.emit(2)
	_check(ArtAssetStore.avatar_mode() == "witch" and avatar_requests.back() == {"action": "setAvatar", "avatarMode": "witch"},
		"非房主可从操作设置选择魔女动效并保存偏好")
	ArtAssetStore.set_avatar_mode(previous_mode)
	table.close_modal()
	var guest_switch := Actions.handle(room, guest_id, avatar_requests.back())
	_check(bool(guest_switch.get("ok", false)), "服务器接受非房主的魔女偏好")
	Actions.handle(room, host_id, {"action": "setAvatar", "avatarMode": "witch"})
	var guest_state := State.build_state(room, guest_id)
	table.update_state(_make_avatar_test_state(guest_state, 3, "pass", guest_seat))
	await process_frame
	var guest_avatar: Control = board.get_seat_panel(guest_seat).get_meta("avatar")
	_check(guest_avatar.call("is_hero_avatar") and guest_avatar.call("get_animation_clip") == "no",
		"非房主魔女头像独立播放不要动作")
	_check(board.get_host_avatar().call("get_animation_clip") == "idle", "两位魔女同时入座时只播放行动者的动效")
	table.queue_free()


## 地主徽章与魔女牌型特效：头像左侧徽章、首次不补播、动作去重、切局/切房间重置。
func _test_combo_effects_and_badge() -> void:
	print("=== 地主徽章与魔女牌型特效 ===")
	var server = GameServer.new()
	var first = server.join({ "roomCode": "", "name": "房主", "playerId": "fx1", "mode": "classic3" })
	if not bool(first.get("ok", false)):
		_check(false, "牌型特效测试建房（%s）" % str(first.get("error", "")))
		return
	var code := str(first["roomCode"])
	server.join({ "roomCode": code, "name": "玩家甲", "playerId": "fx2" })
	server.join({ "roomCode": code, "name": "玩家乙", "playerId": "fx3" })
	var room = server.rooms[code]
	room.phase = "playing"
	room.round = 1
	var host_id := str(room.hostId)
	var host_seat := int(room.seat_of(host_id))
	var guest_seat := (host_seat + 1) % 3
	room.set_landlord_seats([host_seat])
	room.turnSeat = host_seat
	var base_state := State.build_state(room, host_id)
	var table = TableScene.instantiate()
	root.add_child(table)
	table.update_state(base_state)
	await process_frame
	await process_frame

	var board = table.get_table_board()
	var host_panel: Control = board.get_seat_panel(host_seat)
	var guest_panel: Control = board.get_seat_panel(guest_seat)
	_check(host_panel != null and host_panel.has_meta("landlord_badge"),
		"地主席位在头像区创建地主徽章")
	_check(guest_panel != null and not guest_panel.has_meta("landlord_badge"),
		"非地主席位不显示地主徽章")
	if host_panel != null and host_panel.has_meta("landlord_badge"):
		var badge = host_panel.get_meta("landlord_badge")
		var avatar = host_panel.get_meta("avatar", null)
		_check(badge is TextureRect and badge.texture != null,
			"地主徽章保留原始贴图")
		if badge is Control and avatar is Control:
			var badge_rect: Rect2 = badge.get_global_rect()
			var avatar_rect: Rect2 = avatar.get_global_rect()
			_check(badge_rect.end.x <= avatar_rect.position.x + 0.5,
				"地主徽章位于头像左侧")
			_check(absf(badge_rect.get_center().y - avatar_rect.get_center().y) <= 2.5,
				"地主徽章与头像垂直对齐")
			_check(badge_rect.size.x >= 14.0 and badge_rect.size.x <= 30.0
					and badge_rect.size.y >= 14.0 and badge_rect.size.y <= 30.0,
				"地主徽章大小适合席位头像")
		var host_style = host_panel.get_theme_stylebox("panel")
		_check(host_style is StyleBoxFlat and host_panel.theme_type_variation in [&"TableSeatPanel", &"TableSeatActivePanel"],
			"地主徽章与独立的当前行动样式可同时显示")

	var fx = board.get_combo_fx()
	_check(fx != null, "牌桌装配魔女牌型特效层")
	if fx == null:
		table.queue_free()
		return
	_check(int(fx.trigger_count) == 0 and fx.trigger_log.is_empty(),
		"首次快照只建立基线，不补播历史牌型动画")

	var plane_combo := {
		"type": "plane", "key": "plane:2:none:4", "label": "飞机",
		"a": 2, "b": 4, "attachType": "none",
	}
	var plane_state := _make_combo_test_state(base_state, 1, "play", host_seat, plane_combo)
	table.update_state(plane_state)
	await process_frame
	_check(int(fx.trigger_count) == 1 and fx.trigger_log.size() == 1
			and fx.trigger_log[0] == "fly",
		"魔女打出飞机触发从左向右的飞行动画")
	table.update_state(plane_state)
	await process_frame
	_check(int(fx.trigger_count) == 1,
		"相同飞机状态刷新不会重复触发动画")

	var rocket_combo := {
		"type": "bomb", "bombKind": "king", "key": "king:3:2", "label": "王炸",
		"m": 2, "bigCount": 1, "smallCount": 1,
	}
	var rocket_state := _make_combo_test_state(base_state, 2, "play", host_seat, rocket_combo)
	table.update_state(rocket_state)
	await process_frame
	_check(int(fx.trigger_count) == 2 and fx.trigger_log.size() == 2
			and fx.trigger_log[1] == "rocket",
		"魔女打出王炸在出牌区左侧播放火箭动画")

	var star_state := _make_combo_test_state(base_state, 3, "play", host_seat,
		{ "type": "bomb", "bombKind": "star", "key": "star:4:3", "label": "4星炸" })
	table.update_state(star_state)
	await process_frame
	_check(int(fx.trigger_count) == 2, "星炸不误播火箭动画")
	var pair_state := _make_combo_test_state(base_state, 4, "play", host_seat,
		{ "type": "pair", "key": "pair:3", "label": "对3" })
	table.update_state(pair_state)
	await process_frame
	_check(int(fx.trigger_count) == 2, "普通牌型不误播牌型动画")
	var guest_plane_state := _make_combo_test_state(base_state, 5, "play", guest_seat, plane_combo)
	table.update_state(guest_plane_state)
	await process_frame
	_check(int(fx.trigger_count) == 2, "非魔女打出飞机不触发飞行动画")
	var pass_state := _make_combo_test_state(base_state, 6, "pass", host_seat, null)
	table.update_state(pass_state)
	await process_frame
	_check(int(fx.trigger_count) == 2, "不要牌不触发牌型动画")

	# 切换局数时重置基线，旧动作不补播；新一局的新动作仍可正常触发。
	var next_round_state := _make_combo_test_state(base_state, 7, "play", host_seat, plane_combo)
	next_round_state["round"] = int(base_state.get("round", 0)) + 1
	table.update_state(next_round_state)
	await process_frame
	_check(int(fx.trigger_count) == 2, "切换局数时重置牌型动画且不补播旧动作")
	var next_round_action := _make_combo_test_state(next_round_state, 8, "play", host_seat, plane_combo)
	table.update_state(next_round_action)
	await process_frame
	_check(int(fx.trigger_count) == 3 and fx.trigger_log[2] == "fly",
		"新一局中的新飞机动作可再次触发飞行动画")

	# 切换房间同样只重置基线，不把旧房间动作补播到新房间。
	var other_room_state := _make_combo_test_state(next_round_action, 9, "play", host_seat, plane_combo)
	other_room_state["roomCode"] = str(other_room_state.get("roomCode", "")) + "-other"
	table.update_state(other_room_state)
	await process_frame
	_check(int(fx.trigger_count) == 3, "切换房间时重置牌型动画且不补播旧动作")
	var other_room_action := _make_combo_test_state(other_room_state, 10, "play", host_seat, rocket_combo)
	table.update_state(other_room_action)
	await process_frame
	_check(int(fx.trigger_count) == 4 and fx.trigger_log[3] == "rocket",
		"切换房间后的新王炸动作仍可正常触发")
	table.queue_free()


func _make_combo_test_state(
	base: Dictionary,
	seq: int,
	action_type: String,
	actor_seat: int,
	combo
) -> Dictionary:
	var next_state: Dictionary = base.duplicate(true)
	next_state["lastActionSeq"] = seq
	next_state["lastAction"] = {
		"seq": seq,
		"type": action_type,
		"seat": actor_seat,
		"round": int(next_state.get("round", 0)),
	}
	next_state["currentCombo"] = combo.duplicate(true) if typeof(combo) == TYPE_DICTIONARY else null
	return next_state

func _test_hand_centering() -> void:
	print("=== 手牌居中 ===")
	var HandView = load("res://scripts/ui/hand_view.gd")
	var hand = HandView.new()
	hand.size = Vector2(640, 110)
	root.add_child(hand)
	await process_frame
	hand.set_cards([
		{ "id": "center-a", "rank": 10, "label": "10", "suit": "S" },
	], false)
	await process_frame
	hand.call("_layout")
	var one_view = hand.get("_views")[0]
	var card_w: float = one_view.size.x
	var one_center: float = float(one_view.position.x) + card_w * 0.5
	_check(absf(one_center - hand.size.x * 0.5) < 1.0, "单张手牌水平居中")
	hand.set_cards([
		{ "id": "center-a", "rank": 10, "label": "10", "suit": "S" },
		{ "id": "center-b", "rank": 9, "label": "9", "suit": "H" },
		{ "id": "center-c", "rank": 8, "label": "8", "suit": "C" },
		{ "id": "center-d", "rank": 7, "label": "7", "suit": "D" },
		{ "id": "center-e", "rank": 6, "label": "6", "suit": "S" },
	], false)
	await process_frame
	hand.call("_layout")
	var views: Array = hand.get("_views")
	var left := float(views[0].position.x)
	var right := float(views[views.size() - 1].position.x) + card_w
	_check(absf(left - (hand.size.x - right)) < 1.0, "多张手牌整体左右留白对称")
	hand.queue_free()


func _test_ready_actions() -> void:
	print("=== 联机准备按钮 ===")
	var ActionsView = load("res://scripts/ui/table_actions_view.gd")
	var noop_seat := func(_seat: int) -> String: return ""
	var noop_hint := func() -> void: pass
	var noop_play := func() -> void: pass
	var noop_clear := func() -> void: pass
	var noop_toggle := func(label: String, enabled: bool, action: String) -> Button:
		var button := Button.new()
		button.text = label
		button.pressed.connect(func() -> void: pass)
		return button
	var auto_box := HFlowContainer.new()
	root.add_child(auto_box)
	var auto_state := {"phase": "playing", "canAutoPlay": true, "canKeepAutoPlay": true}
	var noop_send := func(_body: Dictionary) -> void: pass
	ActionsView.build(auto_box, auto_state, [], noop_seat, noop_send, noop_hint, noop_play, noop_clear, noop_toggle)
	_check(_find_button(auto_box, "AI 托管") != null and _find_button(auto_box, "跨局托管") == null,
		"默认仅显示本局托管")
	auto_state["yourAutoPlay"] = true
	ActionsView.build(auto_box, auto_state, [], noop_seat, noop_send, noop_hint, noop_play, noop_clear, noop_toggle)
	_check(_find_button(auto_box, "跨局托管") != null, "开启本局托管后展开跨局托管")
	auto_box.queue_free()

	var host_box := HFlowContainer.new()
	root.add_child(host_box)
	ActionsView.build(host_box, {
		"phase": "waiting", "canManageRoom": true, "canStart": true,
		"canToggleReady": false, "yourReady": true, "readyCount": 2, "readyRequired": 2,
		"mode": { "playerCount": 3 },
		"players": [{ "empty": false }, { "empty": false }, { "empty": false }],
	}, [], noop_seat, func(_body: Dictionary) -> void: pass, noop_hint, noop_play, noop_clear, noop_toggle)
	_check(_find_button(host_box, "开始游戏") != null, "全员准备时房主看到开始游戏")
	host_box.queue_free()

	var guest_sent: Array = []
	var guest_box := HFlowContainer.new()
	root.add_child(guest_box)
	ActionsView.build(guest_box, {
		"phase": "waiting", "canManageRoom": false, "canStart": false,
		"canToggleReady": true, "yourReady": false, "readyCount": 1, "readyRequired": 2,
		"mode": { "playerCount": 3 },
		"players": [{ "empty": false }, { "empty": false }, { "empty": false }],
	}, [], noop_seat, func(body: Dictionary) -> void: guest_sent.append(body), noop_hint, noop_play, noop_clear, noop_toggle)
	var ready_button := _find_button(guest_box, "准备")
	_check(ready_button != null, "未准备的非房主看到准备按钮")
	if ready_button != null:
		ready_button.emit_signal("pressed")
	_check(guest_sent.size() == 1 and str(guest_sent[0].get("action", "")) == "setReady" \
		and bool(guest_sent[0].get("ready", false)), "点击准备发送 setReady=true")
	guest_box.queue_free()

	var cancel_box := HFlowContainer.new()
	root.add_child(cancel_box)
	ActionsView.build(cancel_box, {
		"phase": "ended", "canManageRoom": false, "canStart": false, "canRestart": false,
		"canToggleReady": true, "yourReady": true, "readyCount": 2, "readyRequired": 2,
		"mode": { "playerCount": 3 },
		"players": [{ "empty": false }, { "empty": false }, { "empty": false }],
	}, [], noop_seat, func(body: Dictionary) -> void: guest_sent.append(body), noop_hint, noop_play, noop_clear, noop_toggle)
	var cancel_button := _find_button(cancel_box, "取消准备")
	_check(cancel_button != null, "已准备的非房主看到取消准备按钮")
	if cancel_button != null:
		cancel_button.emit_signal("pressed")
	_check(guest_sent.size() == 2 and str(guest_sent[1].get("action", "")) == "setReady" \
		and not bool(guest_sent[1].get("ready", true)), "点击取消准备发送 setReady=false")
	cancel_box.queue_free()

func _test_hand_drag_selection() -> void:
	print("=== 滑过选牌 ===")
	var HandView = load("res://scripts/ui/hand_view.gd")
	var hand = HandView.new()
	hand.size = Vector2(200, 110)
	root.add_child(hand)
	await process_frame
	var cards: Array = []
	for index in 5:
		cards.append({ "id": "drag-%d" % index, "rank": index + 3, "label": str(index + 3), "suit": "S" })
	hand.set_cards(cards, true)
	await process_frame
	hand.call("_layout")
	var views: Array = hand.get("_views")
	if views.size() != 5:
		_check(false, "滑过选牌测试生成 5 张手牌")
		hand.queue_free()
		return
	# 手牌按点数从大到小排列，因此视图顺序为 drag-4、drag-3……drag-0。
	var ids: Array = []
	for view in views:
		ids.append(str(view.card_id()))
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = hand.get_global_transform() * hand.call("_card_hit_rect", views[0]).get_center()
	views[0].call("_gui_input", press)
	_check(hand.is_drag_active() and hand.selected_ids() == [ids[0]], "按下首张手牌即选中并开启拖动选择")
	var motion := InputEventMouseMotion.new()
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion.position = hand.get_global_transform() * hand.call("_card_hit_rect", views[2]).get_center()
	hand.call("_input", motion)
	_check(hand.selected_ids() == [ids[0], ids[1], ids[2]], "按住左键从首张滑到第三张会连续选中")
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = motion.position
	hand.call("_input", release)
	_check(not hand.is_drag_active(), "松开左键后结束滑过选牌")

	# 从已选中的牌开始滑：经过的牌全部取消选择。
	press.position = hand.get_global_transform() * hand.call("_card_hit_rect", views[0]).get_center()
	views[0].call("_gui_input", press)
	_check(hand.selected_ids() == [ids[1], ids[2]], "从已选牌按下会取消该牌")
	motion.position = hand.get_global_transform() * hand.call("_card_hit_rect", views[2]).get_center()
	hand.call("_input", motion)
	_check(hand.selected_ids().is_empty(), "从已选牌开始向右滑动会连续取消选择")
	hand.call("_input", release)

	# 快速拖动：直接跳到远端也要补齐中间经过的牌。
	hand.set_selection([])
	press.position = hand.get_global_transform() * hand.call("_card_hit_rect", views[0]).get_center()
	views[0].call("_gui_input", press)
	motion.position = hand.get_global_transform() * hand.call("_card_hit_rect", views[4]).get_center()
	hand.call("_input", motion)
	_check(hand.selected_ids() == ids, "快速拖到远端会补齐中间所有手牌")
	hand.call("_input", release)

	# 非本家回合不可选牌，也不能开启拖动。
	hand.set_cards(cards, false)
	press.position = hand.get_global_transform() * hand.call("_card_hit_rect", views[0]).get_center()
	views[0].call("_gui_input", press)
	_check(hand.selected_ids().is_empty() and not hand.is_drag_active(), "不可选牌阶段不会触发滑过选牌")
	hand.queue_free()

func _test_grouped_hand_drag_selection() -> void:
	print("=== 按点数合并拖动选牌 ===")
	var HandView = load("res://scripts/ui/hand_view.gd")
	var previous_mode := ArtAssetStore.hand_display_mode()
	ArtAssetStore.set_hand_display_mode("grouped")
	var hand = HandView.new()
	hand.size = Vector2(320, 110)
	root.add_child(hand)
	await process_frame
	hand.set_cards([
		{ "id": "group-a1", "rank": 10, "label": "10", "suit": "S" },
		{ "id": "group-a2", "rank": 10, "label": "10", "suit": "H" },
		{ "id": "group-a3", "rank": 10, "label": "10", "suit": "C" },
		{ "id": "group-a4", "rank": 10, "label": "10", "suit": "D" },
		{ "id": "group-b1", "rank": 9, "label": "9", "suit": "S" },
		{ "id": "group-b2", "rank": 9, "label": "9", "suit": "H" },
		{ "id": "group-b3", "rank": 9, "label": "9", "suit": "C" },
	], true)
	await process_frame
	hand.call("_layout")
	var views: Array = hand.get("_views")
	if views.size() != 2:
		_check(false, "按点数合并测试生成两个牌组")
		hand.queue_free()
		ArtAssetStore.set_hand_display_mode(previous_mode)
		return
	var first = views[0]
	var second = views[1]
	var shift_press := InputEventMouseButton.new()
	shift_press.button_index = MOUSE_BUTTON_LEFT
	shift_press.pressed = true
	shift_press.shift_pressed = true
	first.call("_gui_input", shift_press)
	_check(hand.selected_ids().size() == 4, "Shift+左键单击整组选择四张")
	_check(int(first.selection_count) == 4, "合并牌显示整组选中数量")
	var motion := InputEventMouseMotion.new()
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	second.call("_gui_input", shift_press)
	_check(hand.selected_ids().size() == 7, "Shift+左键拖动整组选择经过的牌")
	# 同一手势在原牌组停留或回到原牌组，只能再次命中一次。
	hand.call("_drag_to_index", 0)
	hand.call("_drag_to_index", 1)
	_check(hand.selected_ids().size() == 7, "Shift+左键拖动同一牌组不会重复选择")
	hand.call("end_drag_selection")
	# 右键拖动从每个经过的牌组减少一张，停留不重复扣减。
	var right_press := InputEventMouseButton.new()
	right_press.button_index = MOUSE_BUTTON_RIGHT
	right_press.pressed = true
	first.call("_gui_input", right_press)
	_check(hand.selected_ids().size() == 6, "右键单击合并牌减少一张")
	hand.call("_drag_to_index", 1)
	_check(hand.selected_ids().size() == 5, "右键拖动经过牌组各减少一张")
	hand.call("_drag_to_index", 1)
	_check(hand.selected_ids().size() == 5, "右键拖动停留不会重复减少")
	hand.call("end_drag_selection")
	# Shift+右键清空当前牌组。
	var shift_right := InputEventMouseButton.new()
	shift_right.button_index = MOUSE_BUTTON_RIGHT
	shift_right.pressed = true
	shift_right.shift_pressed = true
	first.call("_gui_input", shift_right)
	_check(hand.selected_ids().size() == 2, "Shift+右键单击清空当前牌组")
	hand.queue_free()
	ArtAssetStore.set_hand_display_mode(previous_mode)

func _test_background_petals() -> void:
	print("=== 背景花絮 ===")
	var PetalModel = load("res://scripts/ui/background_petal_model.gd")
	var PetalField = load("res://scripts/ui/background_petal_field.gd")
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261220
	var field_size := Vector2(1280, 800)
	var petals: Array = []
	for index in 180:
		petals.append(PetalModel.make_petal(rng, field_size, index))
	_check(petals.size() == 180, "花絮模型可批量生成随机花絮")
	var kinds: Dictionary = {}
	var params_by_kind: Dictionary = {}
	var colors: Dictionary = {}
	var all_shapes_valid := true
	var all_fall_and_fade := true
	var palette: Array = PetalModel.COLOR_PALETTE
	for petal in petals:
		var kind := str(petal.get("shapeKind", ""))
		var length := float(petal.get("length", 0.0))
		var width := float(petal.get("width", 0.0))
		var ratio := length / maxf(width, 0.001)
		var params: Dictionary = petal.get("shapeParams", {})
		kinds[kind] = true
		if not params_by_kind.has(kind):
			params_by_kind[kind] = {}
		params_by_kind[kind][str(params)] = true
		var geometry: Dictionary = PetalModel.shape_geometry(petal, 12)
		var has_shape: bool = not (geometry.get("polygons", []) as Array).is_empty() or not (geometry.get("lines", []) as Array).is_empty()
		if kind == "fluff":
			if ratio < 5.2:
				all_shapes_valid = false
		elif ratio < 1.8:
			all_shapes_valid = false
		if kind not in PetalModel.SHAPE_KINDS or not has_shape or params.is_empty():
			all_shapes_valid = false
		var color: Color = petal.get("color", Color.BLACK)
		var color_allowed := false
		for palette_color in palette:
			if color.is_equal_approx(palette_color):
				color_allowed = true
		if not color_allowed:
			all_shapes_valid = false
		colors[str(color)] = true
		var pose_start: Dictionary = PetalModel.pose_at(petal, field_size, 0.0)
		var duration := float(petal.get("duration", 1.0))
		var pose_fade: Dictionary = PetalModel.pose_at(petal, field_size, duration * 0.86)
		var pose_end: Dictionary = PetalModel.pose_at(petal, field_size, duration)
		var start_pos: Vector2 = pose_start.get("position", Vector2.ZERO)
		var end_pos: Vector2 = pose_end.get("position", Vector2.ZERO)
		if end_pos.y <= start_pos.y + field_size.y * 0.15 \
				or float(pose_start.get("alpha", 0.0)) <= 0.5 \
				or float(pose_fade.get("alpha", 1.0)) >= float(pose_start.get("alpha", 0.0)) \
				or float(pose_end.get("alpha", 1.0)) > 0.02:
			all_fall_and_fade = false
	_check(kinds.size() == 5, "五种花絮形状都会随机出现")
	_check("snowflake" not in PetalModel.SHAPE_KINDS, "花絮已移除雪花形状")
	for kind in PetalModel.SHAPE_KINDS:
		_check(int(params_by_kind.get(kind, {}).size()) >= 3, "形状 %s 的参数随机变化" % kind)
	_check(all_shapes_valid, "所有形状几何非空、保持长条比例且颜色只使用淡粉或白色")
	_check(colors.size() >= 2, "花絮随机使用淡粉色和白色")
	_check(all_fall_and_fade, "花絮会飘落到一定高度后逐渐变淡消失")
	var alpha_start := float(PetalModel.pose_at(petals[0], field_size, 0.0).get("alpha", 0.0))
	var alpha_mid := float(PetalModel.pose_at(petals[0], field_size, float(petals[0]["duration"]) * 0.4).get("alpha", 0.0))
	_check(absf(alpha_start - alpha_mid) < 0.001, "花絮下落前半程保持稳定可见，之后才开始淡出")

	var field = PetalField.new()
	field.size = Vector2(640, 360)
	field.random_seed = 17
	root.add_child(field)
	await process_frame
	_check(field.mouse_filter == Control.MOUSE_FILTER_IGNORE, "花絮绘制层不拦截鼠标")
	field.set_process(false)
	field.call("reset_field")
	field.call("spawn_petal")
	_check(int(field.call("get_petal_count")) == 1, "花絮场可生成单个花絮")
	field.call("_process", 0.1)
	var count_before_expire := int(field.call("get_petal_count"))
	field.call("_process", 100.0)
	_check(count_before_expire == 1 and int(field.call("get_petal_count")) == 0, "花絮超过寿命后自动清理")
	field.queue_free()

func _test_hand_hover_animation() -> void:
	print("=== 手牌悬停动画 ===")
	var HandView = load("res://scripts/ui/hand_view.gd")
	var hand = HandView.new()
	hand.size = Vector2(600, 110)
	root.add_child(hand)
	await process_frame
	hand.set_cards([
		{ "id": "hover-a", "rank": 10, "label": "10", "suit": "S" },
		{ "id": "hover-b", "rank": 9, "label": "9", "suit": "H" },
	], false)
	await process_frame
	var views: Array = hand.get("_views")
	if views.is_empty():
		_check(false, "手牌悬停测试场景有卡牌")
		hand.queue_free()
		return
	var view = views[0]
	var card_id := str(view.card_id())
	hand.call("_on_card_mouse_entered", view)
	var target := float(hand.call("_target_lift", view))
	_check(target > 0.0, "非可选牌悬停时也有上浮目标高度")
	hand.call("_process", 0.02)
	var lifts: Dictionary = hand.get("_lift_values")
	var after_enter := float(lifts.get(card_id, 0.0))
	_check(after_enter > 0.0 and after_enter < target, "鼠标悬停后牌平滑上升而非瞬移")
	hand.set("_hovered_id", "")
	hand.call("_process", 0.05)
	var after_leave := float(lifts.get(card_id, 0.0))
	_check(after_leave > 0.0 and after_leave < after_enter, "鼠标移开后牌平滑下降而非瞬移")
	hand.call("_process", 1.0)
	_check(absf(float(lifts.get(card_id, 0.0))) < 0.1, "移开后牌回到原始高度")
	view.set_selected(true)
	hand.call("_layout")
	hand.call("_process", 1.0)
	_check(absf(float(lifts.get(card_id, 0.0)) - 12.0) < 0.1, "选中牌保持原有上浮高度")
	hand.queue_free()


func _test_play_voice() -> void:
	print("=== 出牌语音 ===")
	var voice = load("res://scenes/components/table/play_voice.tscn").instantiate()
	root.add_child(voice)
	await process_frame
	var base := {
		"roomCode": "VOICE1", "round": 1, "lastPlaySeat": 0,
		"currentCombo": {
			"type": "attachment", "key": "attach:3:pair:3", "label": "三带二",
			"n": 3, "m": 1, "attachType": "pair", "mainRank": 3, "cardCount": 5,
		},
		"currentCards": [
			{ "id": "v-1" }, { "id": "v-2" }, { "id": "v-3" }, { "id": "v-4" }, { "id": "v-5" },
		],
	}
	voice.effects._apply(55)
	voice.sync_state(base)
	_check(voice.effects._channels[0].stream == null, "首次同步不补落牌声")
	_check(voice.get_announcement_count() == 0, "首次同步快照不补播已有出牌")
	var bomb_state := base.duplicate(true)
	bomb_state["round"] = 2
	bomb_state["lastPlaySeat"] = 1
	bomb_state["lastActionSeq"] = 1
	bomb_state["lastAction"] = { "seq": 1, "type": "play", "seat": 1, "round": 2 }
	bomb_state["currentCombo"] = {
		"type": "bomb", "bombKind": "star", "key": "star:4:3", "label": "四星炸",
		"n": 4, "m": 0, "mainRank": 3, "cardCount": 4,
	}
	bomb_state["currentCards"] = [
		{ "id": "b-1" }, { "id": "b-2" }, { "id": "b-3" }, { "id": "b-4" },
	]
	voice.sync_state(bomb_state)
	_check(voice.get_announcement_count() == 1, "出现新出牌时触发一次语音")
	_check(voice.get_last_plan() == ["number_4", "rank_3", "bomb_cry"],
		"四星炸按“四个三，炸弹！”顺序播放")
	_check(voice.effects._channels[0].stream == voice.effects._load_default_clip("card"), "出牌播落牌声")
	voice.effects.reset()
	voice.sync_state(bomb_state.duplicate(true))
	_check(voice.get_announcement_count() == 1, "相同出牌状态刷新不会重复播报")
	var pass_state := bomb_state.duplicate(true)
	pass_state["lastActionSeq"] = 2
	pass_state["lastAction"] = { "seq": 2, "type": "pass", "seat": 2, "round": 2 }
	pass_state["currentCombo"] = null
	pass_state["currentCards"] = []
	pass_state["lastPlaySeat"] = null
	voice.sync_state(pass_state)
	_check(voice.effects._channels[0].stream == null, "重复状态和不要不播落牌声")
	_check(voice.get_announcement_count() == 2, "不要动作触发一次语音")
	_check(voice.get_last_plan() == ["pass"], "不要动作播放“不要”")
	voice.sync_state(pass_state.duplicate(true))
	_check(voice.get_announcement_count() == 2, "相同不要状态刷新不会重复播报")
	var king_bomb := pass_state.duplicate(true)
	king_bomb["lastPlaySeat"] = 2
	king_bomb["lastActionSeq"] = 3
	king_bomb["lastAction"] = { "seq": 3, "type": "play", "seat": 2, "round": 2 }
	king_bomb["currentCombo"] = {
		"type": "bomb", "bombKind": "king", "key": "king:3:2", "label": "三王炸",
		"m": 3, "n": 0, "mainRank": 17, "bigCount": 2, "smallCount": 1, "cardCount": 3,
	}
	king_bomb["currentCards"] = [{ "id": "k-1" }, { "id": "k-2" }, { "id": "k-3" }]
	voice.sync_state(king_bomb)
	_check(voice.get_announcement_count() == 3, "不要之后的新出牌可以再次播报")
	_check(voice.get_last_plan() == ["king_bomb_3"], "两大王一小王播放“三王炸”")

	var single_k := king_bomb.duplicate(true)
	single_k["lastActionSeq"] = 4
	single_k["lastAction"] = { "seq": 4, "type": "play", "seat": 0, "round": 2 }
	single_k["lastPlaySeat"] = 0
	single_k["currentCombo"] = {
		"type": "single", "key": "single:13", "mainRank": 13, "cardCount": 1,
	}
	single_k["currentCards"] = [{ "id": "sk-1" }]
	voice.sync_state(single_k)
	_check(voice.get_announcement_count() == 4, "单张 K 出牌触发语音")
	_check(voice.get_last_plan() == ["single_rank_13"], "单张 K 只播放点数“K”")

	var pass_after_single := single_k.duplicate(true)
	pass_after_single["lastActionSeq"] = 5
	pass_after_single["lastAction"] = { "seq": 5, "type": "pass", "seat": 1, "round": 2 }
	pass_after_single["currentCombo"] = null
	pass_after_single["currentCards"] = []
	pass_after_single["lastPlaySeat"] = null
	voice.sync_state(pass_after_single)
	_check(voice.get_announcement_count() == 5, "跟牌不要会再次播报“不要”")
	_check(voice.get_last_plan() == ["pass"], "连续不要动作仍播放“不要”")

	var plane_state := pass_after_single.duplicate(true)
	plane_state["lastActionSeq"] = 6
	plane_state["lastAction"] = { "seq": 6, "type": "play", "seat": 1, "round": 2 }
	plane_state["lastPlaySeat"] = 1
	plane_state["currentCombo"] = {
		"type": "plane", "key": "plane:2:pair:3", "label": "飞机带对",
		"a": 2, "mainRank": 3, "attachType": "pair", "cardCount": 10,
	}
	plane_state["currentCards"] = [{ "id": "pl-1" }, { "id": "pl-2" }]
	voice.sync_state(plane_state)
	_check(voice.get_announcement_count() == 6, "飞机出牌触发语音")
	_check(voice.get_last_plan() == ["plane"], "所有飞机类型统一播放“飞机”")

	var pair_three := plane_state.duplicate(true)
	pair_three["lastActionSeq"] = 7
	pair_three["lastAction"] = { "seq": 7, "type": "play", "seat": 1, "round": 2 }
	pair_three["lastPlaySeat"] = 1
	pair_three["currentCombo"] = {
		"type": "pair", "key": "pair:3", "mainRank": 3, "cardCount": 2,
	}
	pair_three["currentCards"] = [{ "id": "p3-1" }, { "id": "p3-2" }]
	voice.sync_state(pair_three)
	_check(voice.get_announcement_count() == 7, "对三出牌触发语音")
	_check(voice.get_last_plan() == ["pair_rank_3"], "对三播放“对三”")

	var bid_pass_state := {
		"roomCode": "VOICE1", "round": 2, "lastActionSeq": 8,
		"lastAction": { "seq": 8, "type": "bid", "seat": 0, "round": 2, "score": 0 },
		"currentCombo": null, "currentCards": [], "lastPlaySeat": null,
	}
	voice.sync_state(bid_pass_state)
	_check(voice.get_announcement_count() == 8, "不叫动作触发语音")
	_check(voice.get_last_plan() == ["bid_pass"], "不叫播放“不叫”")
	voice.sync_state(bid_pass_state.duplicate(true))
	_check(voice.get_announcement_count() == 8, "相同不叫状态刷新不会重复播报")

	var bid_three_state := bid_pass_state.duplicate(true)
	bid_three_state["lastActionSeq"] = 9
	bid_three_state["lastAction"] = { "seq": 9, "type": "bid", "seat": 1, "round": 2, "score": 3 }
	voice.sync_state(bid_three_state)
	_check(voice.get_announcement_count() == 9, "三分动作触发语音")
	_check(voice.get_last_plan() == ["bid_3"], "三分播放“三分”")

	var double_state := bid_three_state.duplicate(true)
	double_state["lastActionSeq"] = 10
	double_state["lastAction"] = { "seq": 10, "type": "doubleCard", "seat": 2, "round": 2 }
	voice.sync_state(double_state)
	_check(voice.get_announcement_count() == 10, "加倍动作触发语音")
	_check(voice.get_last_plan() == ["double_card"], "加倍播放“加倍”")

	var open_state := double_state.duplicate(true)
	open_state["lastActionSeq"] = 11
	open_state["lastAction"] = { "seq": 11, "type": "openHand", "seat": 0, "round": 2 }
	voice.sync_state(open_state)
	_check(voice.get_announcement_count() == 11, "明牌动作触发语音")
	_check(voice.get_last_plan() == ["open_hand"], "明牌播放“明牌”")
	voice.sync_state(open_state.duplicate(true))
	_check(voice.get_announcement_count() == 11, "相同明牌状态刷新不会重复播报")
	voice.queue_free()


func _test_music_volume_settings() -> void:
	print("=== 背景音乐音量设置 ===")
	var temp_path := ProjectSettings.globalize_path("user://mfl_audio_settings_test.cfg")
	if FileAccess.file_exists(temp_path):
		DirAccess.remove_absolute(temp_path)
	_check(AudioSettingsStore.load_music_percent(temp_path) == 20, "背景音乐默认音量为 20%")
	AudioSettingsStore.save_music_percent(63, temp_path)
	_check(AudioSettingsStore.load_music_percent(temp_path) == 63, "背景音乐音量保存后可读取")
	AudioSettingsStore.save_music_percent(140, temp_path)
	_check(AudioSettingsStore.load_music_percent(temp_path) == 100, "背景音乐音量上限钳制为 100%")
	AudioSettingsStore.save_music_percent(-4, temp_path)
	_check(AudioSettingsStore.load_music_percent(temp_path) == 0, "背景音乐音量下限钳制为 0%")
	if FileAccess.file_exists(temp_path):
		DirAccess.remove_absolute(temp_path)
	_check(is_equal_approx(AudioSettingsStore.volume_db_from_percent(0), -80.0), "0% 背景音乐使用静音分贝")
	_check(is_equal_approx(AudioSettingsStore.volume_db_from_percent(100), 0.0), "100% 背景音乐使用原始音量")

	var config_path := ProjectSettings.globalize_path(AudioSettingsStore.CONFIG_PATH)
	var had_config := FileAccess.file_exists(config_path)
	var original_bytes := FileAccess.get_file_as_bytes(config_path) if had_config else PackedByteArray()
	if FileAccess.file_exists(config_path):
		DirAccess.remove_absolute(config_path)
	var scene: PackedScene = load("res://scenes/main.tscn")
	var main = scene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var music_player := main.get_node("MusicPlayer") as AudioStreamPlayer
	_check(is_equal_approx(music_player.volume_db, AudioSettingsStore.volume_db_from_percent(20)),
		"主场景启动时按默认 20% 应用背景音乐音量")
	var lobby = main.get("lobby")
	var settings_button := lobby.get_node("%SettingsButton") as Button
	settings_button.pressed.emit()
	await process_frame
	var modal = main.get_node("LobbySettings")
	var settings = modal.get_settings_component()
	var tabs: TabContainer = settings.get_tabs()
	_check(tabs.get_tab_count() == 4 and tabs.get_tab_title(0) == "系统设置" \
			and tabs.get_tab_title(1) == "操作设置",
		"设置保持系统设置、操作设置、美术资产和关于四个页签")
	settings.get_music_slider().value = 63
	await process_frame
	_check(is_equal_approx(music_player.volume_db, AudioSettingsStore.volume_db_from_percent(63)),
		"音乐滑块立即改变播放器音量")
	_check(settings.get_music_value_label().text == "63%" and AudioSettingsStore.load_music_percent() == 63,
		"音乐滑块同步百分比标签并持久化")
	modal.close()
	settings_button.pressed.emit()
	await process_frame
	settings = modal.get_settings_component()
	_check(settings.get_music_slider().value == 63, "重新打开设置后保留背景音乐音量")
	main.queue_free()
	await process_frame

	main = scene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	music_player = main.get_node("MusicPlayer") as AudioStreamPlayer
	_check(is_equal_approx(music_player.volume_db, AudioSettingsStore.volume_db_from_percent(63)),
		"重启主场景后读取已保存的背景音乐音量")
	main.queue_free()
	await process_frame

	if FileAccess.file_exists(config_path):
		DirAccess.remove_absolute(config_path)
	if had_config:
		var restore := FileAccess.open(config_path, FileAccess.WRITE)
		restore.store_buffer(original_bytes)
		restore.close()


func _test_right_rail_kick_input() -> void:
	print("=== 右侧栏覆盖与踢人输入 ===")
	var server = GameServer.new()
	var first = server.join({ "roomCode": "", "name": "房主", "playerId": "kick-host", "mode": "classic3" })
	if not bool(first.get("ok", false)):
		_check(false, "右侧栏踢人测试建房（%s）" % str(first.get("error", "")))
		return
	var code := str(first["roomCode"])
	server.join({ "roomCode": code, "name": "客人一", "playerId": "kick-guest-1" })
	server.join({ "roomCode": code, "name": "客人二", "playerId": "kick-guest-2" })
	var room = server.rooms[code]
	var table = TableScene.instantiate()
	root.add_child(table)
	table.update_state(State.build_state(room, "kick-host"))
	await process_frame
	await process_frame

	var board = table.get_table_board()
	var board_size: Vector2 = board.size
	var felt_size: Vector2 = board.get_felt_panel().size
	var seat_before: Vector2 = board.get_seat_panel(1).position
	table.get_right_rail().set_expanded(true)
	await process_frame
	await process_frame
	_check(is_equal_approx(board.size.x, board_size.x) and is_equal_approx(board.size.y, board_size.y),
		"展开右侧栏不改变牌桌节点尺寸")
	_check(is_equal_approx(board.get_felt_panel().size.x, felt_size.x) \
			and is_equal_approx(board.get_felt_panel().size.y, felt_size.y),
		"展开右侧栏不挤压桌布尺寸")
	_check(board.get_rail_insets() == Vector2(42.0, 42.0)
			and board.get_seat_panel(1).position == seat_before,
		"侧栏展开保持席位布局不变，不再内收挤压头像")
	_check(table.get_right_rail().z_index > board.z_index
			and table.get_right_rail().z_index >= 20,
		"展开侧栏绘制在牌桌和席位上方")
	_check(table.get_rail_scrim().mouse_filter == Control.MOUSE_FILTER_IGNORE, "侧栏遮罩不拦截鼠标输入")

	var requests: Array = []
	table.action_requested.connect(func(body: Dictionary) -> void: requests.append(body))
	var kick := _find_button(board.get_seat_panel(1), "踢")
	_check(kick != null, "房主等待阶段可看到其他席位踢人按钮")
	if kick == null:
		table.queue_free()
		return
	# 侧栏改为纯覆盖层后，展开时会覆盖右侧头像；收起侧栏后用真实鼠标验证踢人输入。
	table.get_right_rail().set_expanded(false)
	await process_frame
	var center := kick.get_global_rect().get_center()
	_check(table.get_viewport().get_visible_rect().has_point(center), "踢人按钮位于可见视口内")
	var motion := InputEventMouseMotion.new()
	motion.position = center
	motion.global_position = center
	table.get_viewport().push_input(motion, true)
	await process_frame
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.button_mask = MOUSE_BUTTON_MASK_LEFT
	press.position = center
	press.global_position = center
	table.get_viewport().push_input(press, true)
	await process_frame
	_check(_count_action(requests, "adminKick") == 0 and not table.get_right_rail().is_expanded(),
		"按下踢人按钮时不发送动作且保持侧栏收起")
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.button_mask = 0
	release.position = center
	release.global_position = center
	table.get_viewport().push_input(release, true)
	await process_frame
	await process_frame
	_check(_count_action(requests, "adminKick") == 1, "真实鼠标按下并松开后发送一次踢人动作")
	var kick_body: Dictionary = {}
	for body in requests:
		if str(body.get("action", "")) == "adminKick":
			kick_body = body
			break
	_check(int(kick_body.get("seat", -1)) == 1, "踢人动作指向被点击的右侧座位")
	_check(not table.get_right_rail().is_expanded(), "踢人后右侧栏自动收起")
	_check(not table.get_rail_scrim().visible, "侧栏收起后遮罩隐藏")
	_check(board.get_rail_insets() == Vector2(42.0, 42.0), "侧栏收起后仍保持固定布局边距")
	table.queue_free()


func _test_spectator_ui() -> void:
	print("=== 观战界面与权限 ===")
	var server = GameServer.new()
	var first = server.join({ "roomCode": "", "name": "房主", "playerId": "spec-host", "mode": "classic3" })
	if not bool(first.get("ok", false)):
		_check(false, "观战 UI 测试建房（%s）" % str(first.get("error", "")))
		return
	var code := str(first["roomCode"])
	server.join({ "roomCode": code, "name": "客人一", "playerId": "spec-guest-1" })
	server.join({ "roomCode": code, "name": "客人二", "playerId": "spec-guest-2" })
	var room = server.rooms[code]
	room.spectatorIds["watch1"] = true
	room.spectatorViews["watch1"] = 1
	room.spectatorConnections["watch1"] = 1
	room.spectatorProfiles["watch1"] = {"name": "正在测试的观众", "avatar": ""}
	room.spectatorIds["watch2"] = true
	room.spectatorConnections["watch2"] = 2
	room.spectatorViews["watch2"] = 2
	room.spectatorProfiles["watch2"] = {"name": "另一位观众", "avatar": ""}
	for index in range(3, 6):
		var id := "watch%d" % index
		room.spectatorIds[id] = true
		room.spectatorConnections[id] = index
		room.spectatorViews[id] = 2
		room.spectatorProfiles[id] = {"name": "观众%d" % index, "avatar": ""}
	var table = TableScene.instantiate()
	root.add_child(table)
	var actions: Array = []
	var leave_count := [0]
	var replay_seats: Array = []
	table.action_requested.connect(func(body: Dictionary) -> void: actions.append(body))
	table.leave_requested.connect(func() -> void: leave_count[0] += 1)
	table.replay_view_requested.connect(func(seat: int) -> void: replay_seats.append(seat))

	var spectator_state := State.build_state(room, "watch1")
	table.update_state(spectator_state)
	await process_frame
	await process_frame
	var spectator_bar = table.get_spectator_bar()
	_check(spectator_bar.is_shown(), "已批准观众显示实时观战栏")
	var top_bar = table.get_node("%TopBar")
	var count_label: Label = top_bar.get_node("%SpectatorCount")
	_check(count_label.visible and count_label.text == "观战 5 人", "牌桌顶栏显示在线观战总人数")
	var spectator_board = table.get_table_board()
	var tags: Control = spectator_board.get_node("%SeatSpectatorLayer")
	var watched = spectator_board.get_seat_panel(2)
	_check(tags.get_child_count() == 2, "观众按各自观看的席位分组")
	if tags.get_child_count() == 2:
		var tag: Control = tags.get_child(1)
		var row: HBoxContainer = tag.get_node("Spectators")
		_check(int(tag.get_meta("seat")) == 2 and not tag.get_global_rect().intersects(watched.get_global_rect()), "观战标签贴在被观看席位旁")
		_check(row.get_child_count() == 3 and row.get_node("MoreSpectators").text == "+2", "席位仅显示两位观众，剩余人数折叠")
		_check(row.get_child(0).get_child(0) is Control and row.get_child(0).get_child(1).text == "另一位观众", "标签显示观众头像和名字")
		_check(tag.tooltip_text.contains("观众5"), "标签提示包含折叠的观众昵称")
	var bar_rect: Rect2 = spectator_bar.get_global_rect()
	var hand_view_rect: Rect2 = table.get_hand_panel().get_hand_view().get_global_rect()
	var felt_rect: Rect2 = table.get_table_board().get_felt_panel().get_global_rect()
	_check(bar_rect.end.y <= hand_view_rect.position.y + 1.0, "实时观战栏位于手牌上方而非遮挡出牌区")
	_check(not bar_rect.intersects(felt_rect), "实时观战栏不覆盖中央出牌区")
	var seat_buttons: Dictionary = spectator_bar.get_seat_buttons()
	_check(seat_buttons.has(0) and seat_buttons.has(1) and seat_buttons.has(2), "观战栏列出各占用席位")
	if seat_buttons.has(0):
		seat_buttons[0].pressed.emit()
		_check(actions.back() == { "action": "setSpectatorView", "seat": 0 }, "点击席位发送观战视角切换")
	spectator_bar.get_leave_button().pressed.emit()
	_check(leave_count[0] == 1, "点击退出观战发送离开请求")

	var chat_panel = table.get_right_rail().get_chat_panel()
	var chat_input: LineEdit = chat_panel.get_node("%ChatInput")
	var chat_send: Button = chat_panel.get_node("%ChatSendButton")
	_check(not chat_input.editable and chat_send.disabled \
			and chat_input.placeholder_text == "观战模式下不能聊天",
		"观众聊天输入和发送均被禁用并显示原因")
	_check(table.get_hand_panel().get_hand_view().get("_selectable") == false \
			and table.get_hand_panel().get_actions().visible == false,
		"观众手牌不可选且不显示牌局操作按钮")

	var board = table.get_table_board()
	var avatar: Control = board.get_seat_panel(0).get_meta("avatar")
	var right_click := InputEventMouseButton.new()
	right_click.button_index = MOUSE_BUTTON_RIGHT
	right_click.pressed = true
	right_click.position = avatar.get_global_rect().get_center()
	table.call("_input", right_click)
	await process_frame
	var gift_popup = _ui_part(table, "_gift_popup")
	_check(gift_popup.is_open(), "观众仍可右键头像查看个人信息")
	var gift_buttons: Array = gift_popup.get_items_grid().get_children()
	_check(not gift_buttons.is_empty(), "观战资料浮层保留礼物列表位置")
	if not gift_buttons.is_empty():
		var gift_button := gift_buttons[0] as Button
		_check(gift_button != null and gift_button.disabled \
				and gift_button.tooltip_text.contains("观战模式下不能送礼"),
			"观众礼物按钮禁用并提示观战限制")
	_check(not gift_popup.get_change_avatar_button().visible, "观众不能更换头像且隐藏入口")
	_dismiss_gift_popup(gift_popup)

	var host_actions_before := actions.size()
	table.update_state(State.build_state(room, "spec-host"))
	await process_frame
	_check(count_label.visible and tags.get_child_count() == 0, "牌手只看到观战总人数")
	var policy = table.get_spectator_policy_controls()
	_check(policy.is_shown(), "房主等待阶段显示观战策略控制")
	var policy_buttons: Dictionary = policy.get_policy_buttons()
	_check(policy_buttons.has("open") and policy_buttons.has("host_only") and policy_buttons.has("disabled"),
		"房主可切换三种观战策略")
	_check(not policy.get_leave_button().visible, "房主不显示离座观战按钮")
	if policy_buttons.has("open"):
		policy_buttons["open"].pressed.emit()
		_check(actions.size() == host_actions_before + 1 \
				and actions.back() == { "action": "setSpectatorPolicy", "policy": "open" },
			"点击观战策略发送 setSpectatorPolicy")

	table.update_state(State.build_state(room, "spec-guest-1"))
	await process_frame
	policy = table.get_spectator_policy_controls()
	_check(policy.is_shown() and policy.get_policy_buttons().is_empty(), "非房主等待阶段不显示策略按钮")
	_check(policy.get_leave_button().visible, "非房主等待阶段显示离座观战入口")
	var guest_actions_before := actions.size()
	policy.get_leave_button().pressed.emit()
	_check(actions.size() == guest_actions_before + 1 \
			and actions.back() == { "action": "leaveSeatToSpectate" },
		"非房主点击离座观战发送对应动作")

	room.phase = "playing"
	var playing_state := State.build_state(room, "spec-guest-1")
	room.phase = "waiting"
	table.update_state(playing_state)
	await process_frame
	_check(not table.get_spectator_policy_controls().is_shown(), "普通玩家对局进行中不显示观战策略或离座入口")

	var replay_state := spectator_state.duplicate(true)
	replay_state["isReplay"] = true
	table.update_state(replay_state)
	await process_frame
	await process_frame
	_check(not table.get_spectator_bar().is_shown(), "牌谱回放不显示实时观战栏")
	var action_count_before_replay := actions.size()
	board = table.get_table_board()
	avatar = board.get_seat_panel(0).get_meta("avatar")
	right_click.position = avatar.get_global_rect().get_center()
	table.call("_input", right_click)
	await process_frame
	_check(replay_seats == [0], "回放中右键席位头像切换回放视角")
	_check(actions.size() == action_count_before_replay and not gift_popup.is_open(),
		"回放右键不发送牌局动作也不打开送礼浮层")
	table.queue_free()

func _test_spectator_hand_privacy_ui() -> void:
	print("=== 观战手牌隐私与设置 ===")
	var server = GameServer.new()
	var first = server.join({ "roomCode": "", "name": "房主", "playerId": "priv-host", "mode": "classic3" })
	if not bool(first.get("ok", false)):
		_check(false, "观战隐私 UI 测试建房（%s）" % str(first.get("error", "")))
		return
	var code := str(first["roomCode"])
	server.join({ "roomCode": code, "name": "真人", "playerId": "priv-human" })
	server.join({ "roomCode": code, "name": "AI", "playerId": "priv-ai" })
	var room = server.rooms[code]
	room.players[room.seats[2]]["isBot"] = true
	room.phase = "playing"
	room.landlordSeat = 0
	room.landlordSeats = [0]
	room.landlordEntitlements = [1, 0, 0]
	room.turnSeat = 0
	var deck := Cards.create_deck()
	room.hands = [
		[deck[0], deck[1], deck[2]],
		[deck[3], deck[4], deck[5]],
		[deck[6], deck[7], deck[8]],
	]
	room.spectatorIds["watch"] = true
	room.spectatorViews["watch"] = 1

	var table = TableScene.instantiate()
	root.add_child(table)
	var actions: Array = []
	table.action_requested.connect(func(body: Dictionary) -> void: actions.append(body))
	table.update_state(State.build_state(room, "watch"))
	await process_frame
	await process_frame
	var board = table.get_table_board()
	var popup: PanelContainer = board.get_open_hand_popup()
	var title: Label = board.get_open_hand_title()
	var cards: HBoxContainer = board.get_open_hand_cards()

	var human_avatar: Control = board.get_seat_panel(1).get_meta("avatar")
	human_avatar.mouse_entered.emit()
	await process_frame
	var human_cards: Array = cards.get_children()
	_check(popup.visible and title.text.contains("牌背"), "观战悬停真人头像显示牌背浮层")
	_check(human_cards.size() == 3 and human_cards.all(func(card): return bool(card.call("is_hidden"))),
		"真人观战默认只显示牌背数量且不泄露牌面")
	human_avatar.mouse_exited.emit()
	_check(not popup.visible, "鼠标离开真人头像后关闭观战手牌浮层")

	var bot_avatar: Control = board.get_seat_panel(2).get_meta("avatar")
	bot_avatar.mouse_entered.emit()
	await process_frame
	var bot_cards: Array = cards.get_children()
	_check(popup.visible and not title.text.contains("牌背"), "观战悬停 AI 头像直接显示明牌")
	_check(bot_cards.size() == 3 and bot_cards.all(func(card): return not bool(card.call("is_hidden"))),
		"AI 观战手牌保留真实牌面")
	bot_avatar.mouse_exited.emit()

	room.players["priv-human"]["showHandToSpectators"] = true
	table.update_state(State.build_state(room, "watch"))
	await process_frame
	human_avatar = board.get_seat_panel(1).get_meta("avatar")
	human_avatar.mouse_entered.emit()
	await process_frame
	var shared_cards: Array = cards.get_children()
	_check(popup.visible and not title.text.contains("牌背") and shared_cards.size() == 3
			and shared_cards.all(func(card): return not bool(card.call("is_hidden"))),
		"真人开启观战展示后悬停可见真实手牌")
	human_avatar.mouse_exited.emit()

	table.update_state(State.build_state(room, "priv-human"))
	await process_frame
	table.call("_open_settings")
	await process_frame
	var settings = table.get_node("%ModalLayer").get_settings_component()
	_check(settings != null and settings.get_tabs().get_tab_count() == 4,
		"设置仍保留系统、操作、美术资产和关于四个页签")
	if settings != null:
		var toggle: Button = settings.get_show_hand_to_spectators_check()
		var operation_tab: Control = settings.get_tabs().get_tab_control(1)
		_check(operation_tab.is_ancestor_of(toggle) and not toggle.disabled,
			"手牌展示开关位于操作设置且房间真人可修改")
		_check(toggle.button_pressed, "设置回显当前已开启的观战展示状态")
		actions.clear()
		toggle.button_pressed = false
		_check(actions.back() == { "action": "setShowHandToSpectators", "enabled": false },
			"关闭手牌展示开关会发送对应房间动作")
		table.close_modal()
	await process_frame

	table.update_state(State.build_state(room, "watch"))
	await process_frame
	table.call("_open_settings")
	await process_frame
	settings = table.get_node("%ModalLayer").get_settings_component()
	_check(settings != null and settings.get_show_hand_to_spectators_check().disabled,
		"观战状态下不能修改真人手牌展示开关")
	table.close_modal()

	var replay_state := State.build_state(room, "watch")
	replay_state["isReplay"] = true
	table.update_state(replay_state)
	await process_frame
	await process_frame
	board = table.get_table_board()
	human_avatar = board.get_seat_panel(1).get_meta("avatar")
	human_avatar.mouse_entered.emit()
	await process_frame
	_check(not board.get_open_hand_popup().visible, "牌谱回放不会额外触发实时观战悬停手牌")
	table.queue_free()


func _count_action(actions: Array, action_name: String) -> int:
	var count := 0
	for body in actions:
		if typeof(body) == TYPE_DICTIONARY and str(body.get("action", "")) == action_name:
			count += 1
	return count


func _card_count(table) -> int:
	var hand = _ui_part(table, "_hand_view")
	if hand == null:
		return 0
	return _array_size(hand.get("_views"))


func _landlord_seat_is_highlighted(table) -> bool:
	var seat_layer = _ui_part(table, "_seat_layer")
	if seat_layer == null:
		return false
	var saw_landlord := false
	for panel in seat_layer.get_children():
		if panel.has_meta("landlord_badge"):
			saw_landlord = true
	return saw_landlord


func _hand_ranks_descending(table) -> bool:
	var hand = _ui_part(table, "_hand_view")
	if hand == null:
		return false
	var views: Array = hand.get("_views")
	for index in range(1, views.size()):
		if int(views[index - 1].card.get("rank", 0)) < int(views[index].card.get("rank", 0)):
			return false
	return true


func _array_size(value) -> int:
	if typeof(value) != TYPE_ARRAY:
		return 0
	return value.size()

func _node_text_contains(node, needle: String) -> bool:
	if node is Label and str(node.text).contains(needle):
		return true
	for child in node.get_children():
		if _node_text_contains(child, needle):
			return true
	return false


func _status_lines_are_single_line(table) -> bool:
	var lines = _ui_part(table, "_status_lines")
	if typeof(lines) != TYPE_ARRAY or lines.size() != 1:
		return false
	for line in lines:
		if line is Label and str(line.text).contains("\n"):
			return false
	return true


func _status_line_is_clean(table) -> bool:
	var lines = _ui_part(table, "_status_lines")
	if typeof(lines) != TYPE_ARRAY or lines.size() != 1:
		return false
	var line = lines[0]
	if not (line is Label) or str(line.text).strip_edges() == "":
		return false
	var text := str(line.text)
	return not text.contains("地主：未确定") and not text.contains("炸弹 0") \
		and not text.contains("—") and not text.contains("名额")


func _dismiss_gift_popup(gift_popup) -> void:
	var close_button: Button = gift_popup.get_close_button()
	if close_button != null:
		close_button.pressed.emit()


func _find_button(node, prefix: String) -> Button:
	if node == null:
		return null
	for child in node.get_children():
		if child is Button and str(child.text).begins_with(prefix):
			return child
		var nested := _find_button(child, prefix)
		if nested != null:
			return nested
	return null


func _test_gift_fx(table, room, turn_id: String, target: int) -> void:
	var board = table.get_table_board()
	var layer = board.get_table_area().get_node("FxLayer/GiftFx")
	var source := int(room.turnSeat)
	var before: Control = board.get_seat_panel(target)
	var first_id = room.hands[source][0].id
	table.get_hand_panel().set_selection([first_id])
	var deadline: int = room.turnDeadline
	var sender_charm_before := int(room.players[str(room.seats[source])].get("charm", 0))
	var sender_score_before: float = float(room.players[str(room.seats[source])].score)
	var target_score_before: float = float(room.players[str(room.seats[target])].score)
	var sent := Actions.handle(room, turn_id, { "action": "gift", "itemId": "egg", "targetSeat": target })
	var sent_gift: Dictionary = sent.get("gift", {})
	table.update_state(State.build_state(room, turn_id))
	_check(bool(sent.get("ok", false)) and room.turnDeadline == deadline and room.turnSeat == source,
		"出牌中送礼不改变计时和行动权")
	_check(int(room.players[str(room.seats[source])].charm) == sender_charm_before - 1,
		"送礼只扣除发送者对应魅力")
	_check(float(room.players[str(room.seats[source])].score) == sender_score_before
			and float(room.players[str(room.seats[target])].score) == target_score_before,
		"送礼不改变任何玩家积分")
	_check(board.get_seat_panel(target) == before
			and before.tooltip_text.contains("积分 %s" % TableNumberFormat.format_score(target_score_before)),
		"送礼原地刷新信息且目标积分悬停文字保持不变")
	_check(table.get_hand_panel().get_node_or_null("%HandHint") == null, "本家手牌区不再显示重复摘要")
	_check(table.get_hand_panel().get_selected_ids().has(first_id), "送礼保留已选手牌")
	_check(layer._active.is_empty(), "快照及历史不补播礼物")
	table.handle_event("gift", sent_gift)
	table.handle_event("gift", sent_gift)
	_check(layer._active.size() == 1 and layer.is_processing(), "鸡蛋只飞一次")
	var sound = table.get_play_voice().effects
	var original_percent: int = sound.volume_percent
	sound._apply(55)
	sound.reset()
	var impacts := []
	layer.impact.connect(func(item: String) -> void: impacts.append(item))
	layer._process(0.40)
	_check(impacts.is_empty(), "礼物飞行时尚未命中")
	layer._process(0.10)
	_check(impacts == ["egg"] and sound._channels[1].stream == sound._load_default_clip("egg"), "命中时触发一次鸡蛋碎裂声")
	var flower := { "id": "flower-1", "fromSeat": target, "toSeat": source, "itemId": "flower" }
	table.handle_event("gift", flower)
	_check(layer._active.size() == 2 and layer._active.back().item == "flower", "鲜花和鸡蛋可同时播放")
	layer._process(0.49)
	_check(impacts == ["egg", "flower"] and sound._channels[2].stream == sound._load_default_clip("flower"), "鲜花命中时播放和弦")
	sound._apply(original_percent)
	for item in ["tomato", "silver", "gold", "diamond"]:
		var event := { "id": "test-" + item, "fromSeat": source, "toSeat": target, "itemId": item }
		table.handle_event("gift", event)
		table.handle_event("gift", event)
		_check(layer._active.back().item == item, "正确匹配礼物特效 " + item)
	table.handle_event("gift", { "id": "unknown", "fromSeat": source, "toSeat": target, "itemId": "other" })
	_check(layer._active.size() == 6, "六种礼物各播放一次，重复和未知事件忽略")
	_check(layer.mouse_filter == Control.MOUSE_FILTER_IGNORE, "动画不遮挡鼠标操作")
	for index in 40:
		flower.id = "spam-%d" % index
		table.handle_event("gift", flower)
	_check(layer._active.size() == layer.MAX_ACTIVE, "突发送礼有并发上限")
	layer._process(1.1)
	_check(layer._active.is_empty() and not layer.is_processing(), "动画结束停止更新")
	table.get_hand_panel().clear_selection()


func _check_counter_remaining_explicit(table, deck_count: int, room) -> void:
	var counter_panel = _ui_part(table, "_counter_panel")
	if counter_panel == null:
		_check(false, "记牌器子场景已绑定")
		return
	var counter_grid: GridContainer = counter_panel.get_node("%CounterGrid")
	if counter_grid == null or counter_grid.get_child_count() != 15:
		_check(false, "记牌器包含 15 个点数")
		return
	var seat := int(table.state["viewerSeat"])
	for index in 15:
		var rank := 17 - index
		var expected := deck_count if rank >= 16 else deck_count * 4
		for card in room.hands[seat]:
			if card.rank == rank:
				expected -= 1
		for card in room.playedCards:
			if card.rank == rank:
				expected -= 1
		var number := counter_grid.get_child(index).get_child(1) as Label
		_check(number.text == str(expected), "记牌器只显示 %s 外部剩余 %d 张" % [
			Cards.rank_label(rank), expected])


func _check_counter_json_keys(table) -> void:
	var counter_panel = _ui_part(table, "_counter_panel")
	if counter_panel == null:
		_check(false, "JSON 记牌器回归：记牌器子场景已绑定")
		return
	var counter_grid: GridContainer = counter_panel.get_node("%CounterGrid")
	if counter_grid == null or counter_grid.get_child_count() != 15:
		_check(false, "JSON 记牌器回归：记牌器包含 15 个点数")
		return
	var number := counter_grid.get_child(4).get_child(1) as Label
	_check(number.text == "2", "JSON 字符串键能正确显示 K 剩余 2 张")


func _join_label_text(node) -> String:
	var parts: Array = []
	for child in node.get_children():
		if child is Label:
			parts.append(str(child.text))
	return " ".join(parts)

## 第二阶段后，牌桌节点归属于独立子场景，测试通过组合根 getter 访问。
func _ui_part(table, name: String):
	match name:
		"_actions":
			return table.get_hand_panel().get_actions()
		"_hand_view":
			return table.get_hand_panel().get_hand_view()
		"_play_button":
			return table.get_hand_panel().get_play_button()
		"_preview_bar":
			return table.get_hand_panel().get_preview_bar()
		"_tip_label":
			return table.get_hand_panel().get_tip_label()
		"_status_lines":
			return table.get_top_bar().get_status_lines()
		"_rules_button":
			return table.get_top_bar().get_rules_button()
		"_export_button":
			return table.get_right_rail().get_scoreboard_export_button()
		"_settings_button":
			return table.get_top_bar().get_settings_button()
		"_rail_scrim":
			return table.get_rail_scrim()
		"_seat_layer":
			return table.get_table_board().get_seat_layer()
		"_felt_panel":
			return table.get_table_board().get_felt_panel()
		"_bottom_box":
			return table.get_table_board().get_bottom_box()
		"_bottom_toggle":
			return table.get_table_board().get_bottom_toggle()
		"_group_box":
			return table.get_table_board().get_group_box()
		"_turn_prompt":
			return table.get_table_board().get_turn_prompt()
		"_turn_seconds":
			return table.get_table_board().get_turn_seconds()
		"_turn_timer_panel":
			return table.get_table_board().get_turn_timer_panel()
		"_turn_timer_bar":
			return table.get_table_board().get_turn_timer_bar()
		"_open_hand_popup":
			return table.get_table_board().get_open_hand_popup()
		"_open_hand_cards":
			return table.get_table_board().get_open_hand_cards()
		"_counter_panel":
			return table.get_left_rail().get_counter_panel()
		"_left_rail":
			return table.get_left_rail().get_left_rail()
		"_left_rail_body":
			return table.get_left_rail().get_left_rail_body()
		"_left_rail_title":
			return table.get_left_rail().get_left_rail_title()
		"_left_rail_collapse":
			return table.get_left_rail().get_collapse_button()
		"_left_rail_wrapper":
			return table.get_left_rail().get_left_rail_wrapper()
		"_history_panel":
			return table.get_right_rail().get_history_panel()
		"_chat_panel":
			return table.get_right_rail().get_chat_panel()
		"_scoreboard_panel":
			return table.get_right_rail().get_scoreboard_panel()
		"_scoreboard_export_button":
			return table.get_right_rail().get_scoreboard_export_button()
		"_info_tabs":
			return table.get_right_rail().get_info_tabs()
		"_gift_popup":
			return table.get_gift_popup()
		"_rail_title":
			return table.get_right_rail().get_rail_title()
		"_rail_collapse":
			return table.get_right_rail().get_collapse_button()
		"_right_rail":
			return table.get_right_rail().get_right_rail()
		"_right_rail_wrapper":
			return table.get_right_rail().get_right_rail_wrapper()
	return table.get(name)


func _test_replay_navigation() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var lobby = main.lobby
	var table = main.table_screen
	lobby.get_node("%ReplayButton").pressed.emit()
	var popup = lobby.get_node("ReplayBrowserPopup")
	_check(popup.visible, "牌谱浏览器可打开")
	var archive := {
		"players": [{"seat": 0, "name": "甲"}, {"seat": 1, "name": "乙"}, {"seat": 2, "name": "丙"}],
		"remainingHands": [{"seat": 1, "cards": [Cards.create_deck()[0].to_dict()]}],
		"events": [{"event": null}, {"event": {"type": "play", "seat": 0, "cardText": "10♦ 10♦"}},
			{"event": {"type": "play", "seat": 1, "cardText": "大王"}}],
	}
	lobby._show_archive_replay(archive, popup)
	var controls = main._replay_overlay
	var hand: Array = table.state.yourHand
	_check(hand.size() == 2 and hand[0].id != hand[1].id, "旧牌谱同牌面分配独立 ID")
	controls._next_step()
	controls._next_step()
	_check(table.state.yourHand.is_empty() and table.state.players[0].cardCount == 0, "出完后手牌和余牌同步归零")
	controls._previous_step()
	_check(table.state.yourHand.size() == 2, "回退恢复出牌前手牌")
	controls.viewer_changed.emit(1)
	_check(table.state.yourHand.size() == 2 and table.state.yourHand.back().rank == 17, "切换视角保留当前步数")
	table._top_bar.get_leave_button().pressed.emit()
	_check(lobby.visible and not table.visible and main._leave_timer.is_stopped(), "退出牌谱返回大厅，不发送退房")
	await process_frame
	lobby.hide()
	table.show()
	table.state = {"roomCode": "LIVE"}
	table._modal_controller._replay_archive(archive)
	main._on_state({"roomCode": "LIVE", "phase": "waiting", "round": 2})
	_check(table.state.get("isReplay", false), "联网状态不覆盖牌谱")
	main._replay_overlay.close_requested.emit()
	_check(table.visible and table.state.round == 2, "从计分榜退出回到最新房间状态")
	main.queue_free()
	await process_frame
