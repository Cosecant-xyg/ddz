extends VBoxContainer
## 设置弹窗内容组件：系统、操作、美术资产和关于页。

signal volume_changed(percent: int)
signal effects_changed(percent: int)
signal music_volume_changed(percent: int)
signal auto_hint_changed(enabled: bool)
signal show_hand_to_spectators_changed(enabled: bool)
signal test_config_submitted(config: Dictionary)
signal appearance_changed(refresh_assets: bool)
signal avatar_mode_changed(mode: String)
signal replay_limit_changed(limit: int)
signal seat_layout_changed

const AvatarPreference = preload("res://scripts/core/avatar_preference.gd")
const Store = preload("res://scripts/ui/art_asset_store.gd")
const TableTestConfigView = preload("res://scripts/ui/table_test_config_view.gd")
const ReplayArchiveStore = preload("res://scripts/ui/replay_archive_store.gd")

@onready var _avatar_mode_option: OptionButton = %AvatarModeOption
@onready var _tabs: TabContainer = %SettingsTabs
@onready var _volume_slider: HSlider = %VolumeSlider
@onready var _volume_value_label: Label = %VolumeValueLabel
@onready var _effects_slider: HSlider = %EffectsSlider
@onready var _effects_value_label: Label = %EffectsValueLabel
@onready var _music_slider: HSlider = %MusicVolumeSlider
@onready var _music_value_label: Label = %MusicVolumeValueLabel
@onready var _latency_label: Label = %LatencyValueLabel
@onready var _auto_hint_check: Button = %AutoHintCheck
@onready var _show_hand_to_spectators_check: Button = %ShowHandToSpectatorsCheck
@onready var _test_panel: PanelContainer = %TestPanel
@onready var _test_box: VBoxContainer = %TestBox
@onready var _replay_limit_option: OptionButton = %ReplayLimitOption


var _rendering := false
var _test_controls: Dictionary = {}
var _last_room_state: Dictionary = {}


func _ready() -> void:
	_tabs.set_tab_title(0, "系统设置")
	_tabs.set_tab_title(1, "操作设置")
	_tabs.set_tab_title(2, "美术资产")
	_tabs.set_tab_title(3, "关于")
	_volume_slider.value_changed.connect(_on_volume_slider_changed)
	_effects_slider.value_changed.connect(_on_effects_slider_changed)
	_music_slider.value_changed.connect(_on_music_slider_changed)
	_auto_hint_check.set_pressed_no_signal(false)
	_auto_hint_check.toggled.connect(_on_auto_hint_toggled)
	_show_hand_to_spectators_check.set_pressed_no_signal(false)
	_show_hand_to_spectators_check.toggled.connect(_on_show_hand_to_spectators_toggled)
	%ExperimentalSeatLayoutCheck.set_pressed_no_signal(Store.experimental_seat_layout())
	%ExperimentalSeatLayoutCheck.toggled.connect(_on_experimental_seat_layout_toggled)
	for limit in [10, 25, 50, 100, 200, 500]:
		_replay_limit_option.add_item("%d 局" % limit)
		_replay_limit_option.set_item_metadata(_replay_limit_option.item_count - 1, limit)
	_replay_limit_option.item_selected.connect(_on_replay_limit_selected)
	_refresh_replay_limit_option()
	%InvertNameEmphasis.set_pressed_no_signal(Store.invert_name_emphasis())
	%InvertNameEmphasis.toggled.connect(_on_invert_name_emphasis_toggled)
	%AppearanceSettings.changed.connect(appearance_changed.emit)
	_avatar_mode_option.item_selected.connect(_on_avatar_mode_selected)
	_sync_avatar_mode()
	var hand_option: OptionButton = %HandDisplayOption
	hand_option.clear()
	hand_option.add_item("普通排列")
	hand_option.set_item_metadata(0, "normal")
	hand_option.add_item("重叠排列")
	hand_option.set_item_metadata(1, "overlap")
	hand_option.add_item("扇形排列")
	hand_option.set_item_metadata(2, "fan")
	hand_option.add_item("按点数合并（xN）")
	hand_option.set_item_metadata(3, "grouped")
	hand_option.item_selected.connect(_on_hand_display_selected)
	_refresh_hand_display_option()


func _on_experimental_seat_layout_toggled(enabled: bool) -> void:
	Store.set_experimental_seat_layout(enabled)
	seat_layout_changed.emit()


func _sync_avatar_mode() -> void:
	_avatar_mode_option.select(AvatarPreference.MODES.find(Store.avatar_mode()))


func _on_avatar_mode_selected(index: int) -> void:
	var mode: String = AvatarPreference.MODES[index]
	Store.set_avatar_mode(mode)
	avatar_mode_changed.emit(mode)


func _refresh_hand_display_option() -> void:
	var option: OptionButton = %HandDisplayOption
	var mode := Store.hand_display_mode()
	for index in option.item_count:
		if option.get_item_metadata(index) == mode:
			option.select(index)
			return


func _on_hand_display_selected(index: int) -> void:
	Store.set_hand_display_mode(str(%HandDisplayOption.get_item_metadata(index)))
	appearance_changed.emit(true)


func render(
	volume_percent: int,
	effects_percent: int,
	latency_ms: int = -1,
	room_state: Dictionary = {},
	auto_hint_enabled: bool = false,
	music_percent: int = -1
) -> void:
	_rendering = true
	_volume_slider.set_value_no_signal(float(clampi(volume_percent, 0, 100)))
	_volume_value_label.text = "%d%%" % int(_volume_slider.value)
	_effects_slider.set_value_no_signal(float(clampi(effects_percent, 0, 100)))
	_effects_value_label.text = "%d%%" % int(_effects_slider.value)
	if music_percent >= 0:
		_music_slider.set_value_no_signal(float(clampi(music_percent, 0, 100)))
	_music_value_label.text = "%d%%" % int(_music_slider.value)
	_auto_hint_check.set_pressed_no_signal(auto_hint_enabled)
	_refresh_replay_limit_option()
	_sync_avatar_mode()
	%InvertNameEmphasis.set_pressed_no_signal(Store.invert_name_emphasis())
	_rendering = false
	set_latency(latency_ms)
	render_test_config(room_state)


func set_latency(ms: int) -> void:
	_latency_label.text = "延迟 %d ms" % ms if ms >= 0 else "延迟 --"


func render_test_config(state: Dictionary) -> void:
	_last_room_state = state.duplicate(true)
	_sync_show_hand_to_spectators(state)
	var editable := bool(state.get("canEditTestConfig", false))
	_test_panel.visible = editable
	_test_controls = {}
	for child in _test_box.get_children():
		_test_box.remove_child(child)
		child.queue_free()
	if not editable:
		return
	TableTestConfigView.render(
		_test_panel,
		_test_box,
		state,
		_test_controls,
		_on_test_config_apply
	)


func invalidate_test_panel() -> void:
	if not _last_room_state.is_empty():
		render_test_config(_last_room_state)


func _on_test_config_apply() -> void:
	test_config_submitted.emit(TableTestConfigView.payload(_test_controls))


func _on_volume_slider_changed(value: float) -> void:
	var percent := clampi(int(value), 0, 100)
	_volume_value_label.text = "%d%%" % percent
	if not _rendering:
		volume_changed.emit(percent)


func _on_effects_slider_changed(value: float) -> void:
	var percent := clampi(int(value), 0, 100)
	_effects_value_label.text = "%d%%" % percent
	if not _rendering:
		effects_changed.emit(percent)


func _on_music_slider_changed(value: float) -> void:
	var percent := clampi(int(value), 0, 100)
	_music_value_label.text = "%d%%" % percent
	if not _rendering:
		music_volume_changed.emit(percent)


func _on_invert_name_emphasis_toggled(enabled: bool) -> void:
	Store.set_invert_name_emphasis(enabled)
	appearance_changed.emit(true)


func _on_auto_hint_toggled(enabled: bool) -> void:
	if not _rendering:
		auto_hint_changed.emit(enabled)


func _on_show_hand_to_spectators_toggled(enabled: bool) -> void:
	if not _rendering:
		show_hand_to_spectators_changed.emit(enabled)


func _sync_show_hand_to_spectators(state: Dictionary) -> void:
	if _show_hand_to_spectators_check == null:
		return
	var can_set := bool(state.get("canSetShowHandToSpectators", false))
	_show_hand_to_spectators_check.disabled = not can_set
	_show_hand_to_spectators_check.set_pressed_no_signal(
		can_set and bool(state.get("yourShowHandToSpectators", false))
	)
	_show_hand_to_spectators_check.tooltip_text = (
		"开启后，观战者悬停你的头像或切换到你的视角时可以看到牌面"
		if can_set else "只有房间内的真人玩家可以修改；观战、回放和大厅中不可用"
	)


func _refresh_replay_limit_option() -> void:
	if _replay_limit_option == null:
		return
	var limit := ReplayArchiveStore.get_limit()
	for index in _replay_limit_option.item_count:
		if int(_replay_limit_option.get_item_metadata(index)) == limit:
			_replay_limit_option.select(index)
			return


func _on_replay_limit_selected(index: int) -> void:
	var limit := ReplayArchiveStore.set_limit(int(_replay_limit_option.get_item_metadata(index)))
	replay_limit_changed.emit(limit)


func is_auto_hint_enabled() -> bool:
	return _auto_hint_check != null and _auto_hint_check.button_pressed


func get_latency_value_label() -> Label:
	return _latency_label


func get_volume_slider() -> HSlider:
	return _volume_slider


func get_volume_value_label() -> Label:
	return _volume_value_label


func get_effects_slider() -> HSlider:
	return _effects_slider


func get_effects_value_label() -> Label:
	return _effects_value_label


func get_music_slider() -> HSlider:
	return _music_slider


func get_music_value_label() -> Label:
	return _music_value_label


func get_auto_hint_check() -> Button:
	return _auto_hint_check


func get_show_hand_to_spectators_check() -> Button:
	return _show_hand_to_spectators_check


func get_tabs() -> TabContainer:
	return _tabs


func get_test_panel() -> PanelContainer:
	return _test_panel


func get_test_box() -> VBoxContainer:
	return _test_box
