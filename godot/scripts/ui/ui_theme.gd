extends RefCounted

const Manifest = preload("res://scripts/ui/art_manifest.gd")
const ArtAssetStore = preload("res://scripts/ui/art_asset_store.gd")

## 统一视觉语言：大厅保留深墨绿，牌桌使用粉白通透主题与玫瑰强调。

const BG := Color("#0b1512")
const BG_2 := Color("#10221c")
const PANEL := Color("#152b23")
const PANEL_2 := Color("#1b382d")
const PANEL_3 := Color("#224637")
const LINE := Color("#315849")
const LINE_SOFT := Color(0.42, 0.64, 0.53, 0.18)
const TEXT := Color("#f4ebdd")
const MUTED := Color("#a8baae")
const ACCENT := Color("#e9b95d")
const ACCENT_2 := Color("#5fc79a")
const LANDLORD := Color("#f28c28")
const DANGER := Color("#e66767")
const CARD := Color("#fbf8f1")
const CARD_LINE := Color("#d8ccba")

# 牌桌专用暖粉白配色：贴合桃花/樱桃背景，不用于大厅。
const TABLE_TEXT := Color("#593438")
const TABLE_MUTED := Color("#805b5e")
const TABLE_ACCENT := Color("#b95664")
const TABLE_LINE := Color("#d9a7ad")
const TABLE_DANGER := Color("#a63f4b")
const TABLE_SUCCESS := Color("#3f8061")


const LATIN_FONT: FontFile = preload("res://art/word/Romance-Frances-2.ttf")
const CJK_FONT: FontFile = preload("res://art/word/YeZiGongChangYouLongXingKai-2.ttf")


static func make_theme_font() -> Font:
	var system_font := SystemFont.new()
	system_font.font_names = ["Noto Sans CJK SC", "Microsoft YaHei UI", "PingFang SC", "sans-serif"]
	var font := FontVariation.new()
	font.base_font = system_font
	font.fallbacks = [CJK_FONT, ThemeDB.fallback_font]
	match ArtAssetStore.font_mode():
		ArtAssetStore.FontMode.PACK:
			var latin := ArtAssetStore.load_font("latin")
			var cjk := ArtAssetStore.load_font("cjk")
			font.base_font = latin if latin != null else (cjk if cjk != null else system_font)
			if latin != null and cjk != null:
				font.fallbacks = [cjk, system_font, CJK_FONT, ThemeDB.fallback_font]
			elif latin != null or cjk != null:
				font.fallbacks = [system_font, CJK_FONT, ThemeDB.fallback_font]
		ArtAssetStore.FontMode.CLASSIC:
			font.base_font = LATIN_FONT
			font.fallbacks = [CJK_FONT, system_font, ThemeDB.fallback_font]
		ArtAssetStore.FontMode.CUSTOM:
			var custom := ArtAssetStore.custom_font()
			if custom != null:
				font.base_font = custom
				font.fallbacks = [system_font, CJK_FONT, ThemeDB.fallback_font]
	return font


static func make_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font = make_theme_font()
	theme.default_font_size = 15

	theme.set_color("font_color", "Label", TEXT)
	theme.set_color("font_shadow_color", "Label", Color.TRANSPARENT)

	_install_button_variants(theme)
	_install_input_styles(theme)
	_install_panel_variants(theme)
	_install_tabs(theme)
	_install_misc(theme)
	_install_table_palette(theme, ArtAssetStore.current_pack())
	_install_appearance(theme)
	return theme


static func _install_button_variants(theme: Theme) -> void:
	theme.set_stylebox("normal", "Button", panel_style(PANEL_2, LINE, 9))
	theme.set_stylebox("hover", "Button", panel_style(PANEL_3, ACCENT.darkened(0.2), 9))
	theme.set_stylebox("pressed", "Button", panel_style(PANEL, ACCENT, 9))
	theme.set_stylebox("focus", "Button", panel_style(Color(0, 0, 0, 0), ACCENT, 9))
	theme.set_stylebox("disabled", "Button", panel_style(PANEL.darkened(0.08), LINE_SOFT, 9))
	theme.set_color("font_color", "Button", TEXT)
	theme.set_color("font_hover_color", "Button", TEXT)
	theme.set_color("font_pressed_color", "Button", ACCENT)
	theme.set_color("font_disabled_color", "Button", MUTED.darkened(0.35))
	theme.set_font_size("font_size", "Button", 15)
	theme.set_constant("outline_size", "Button", 0)
	theme.set_constant("h_separation", "Button", 8)

	theme.set_type_variation("PrimaryButton", "Button")
	theme.set_stylebox("normal", "PrimaryButton", panel_style(ACCENT, ACCENT.darkened(0.28), 9))
	theme.set_stylebox("hover", "PrimaryButton", panel_style(ACCENT.lightened(0.12), ACCENT.lightened(0.1), 9))
	theme.set_stylebox("pressed", "PrimaryButton", panel_style(ACCENT.darkened(0.1), ACCENT, 9))
	theme.set_stylebox("disabled", "PrimaryButton", panel_style(PANEL_2, LINE_SOFT, 9))
	theme.set_color("font_color", "PrimaryButton", Color("#241b0c"))
	theme.set_color("font_hover_color", "PrimaryButton", Color("#241b0c"))
	theme.set_color("font_pressed_color", "PrimaryButton", Color("#241b0c"))
	theme.set_color("font_disabled_color", "PrimaryButton", MUTED.darkened(0.35))
	theme.set_font_size("font_size", "PrimaryButton", 15)

	theme.set_type_variation("ModeLinkButton", "Button")
	theme.set_stylebox("normal", "ModeLinkButton", panel_style(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 0))
	theme.set_stylebox("hover", "ModeLinkButton", panel_style(Color(ACCENT, 0.06), Color(0, 0, 0, 0), 0, 0))
	theme.set_stylebox("pressed", "ModeLinkButton", panel_style(Color(ACCENT, 0.10), Color(0, 0, 0, 0), 0, 0))
	theme.set_stylebox("focus", "ModeLinkButton", panel_style(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 0))
	theme.set_color("font_color", "ModeLinkButton", MUTED)
	theme.set_color("font_hover_color", "ModeLinkButton", TEXT)
	theme.set_color("font_pressed_color", "ModeLinkButton", ACCENT)
	theme.set_font_size("font_size", "ModeLinkButton", 13)

	theme.set_type_variation("GhostButton", "Button")
	theme.set_stylebox("normal", "GhostButton", panel_style(Color(0, 0, 0, 0), LINE_SOFT, 9))
	theme.set_stylebox("hover", "GhostButton", panel_style(PANEL_2, ACCENT.darkened(0.25), 9))
	theme.set_stylebox("pressed", "GhostButton", panel_style(PANEL, ACCENT, 9))
	theme.set_stylebox("disabled", "GhostButton", panel_style(Color(0, 0, 0, 0), LINE_SOFT, 9))
	theme.set_color("font_color", "GhostButton", MUTED)
	theme.set_color("font_hover_color", "GhostButton", TEXT)
	theme.set_color("font_pressed_color", "GhostButton", ACCENT)
	theme.set_color("font_disabled_color", "GhostButton", MUTED.darkened(0.35))

	theme.set_type_variation("DangerButton", "Button")
	theme.set_stylebox("normal", "DangerButton", panel_style(Color(0, 0, 0, 0), DANGER.darkened(0.25), 9))
	theme.set_stylebox("hover", "DangerButton", panel_style(Color(DANGER, 0.16), DANGER, 9))
	theme.set_stylebox("pressed", "DangerButton", panel_style(Color(DANGER, 0.24), DANGER, 9))
	theme.set_color("font_color", "DangerButton", DANGER)
	theme.set_color("font_hover_color", "DangerButton", TEXT)
	theme.set_color("font_pressed_color", "DangerButton", TEXT)



static func _install_input_styles(theme: Theme) -> void:
	for type_name in ["LineEdit", "OptionButton", "SpinBox"]:
		theme.set_stylebox("normal", type_name, panel_style(BG_2, LINE, 8))
		theme.set_stylebox("focus", type_name, panel_style(BG_2, ACCENT, 8))
		theme.set_stylebox("hover", type_name, panel_style(PANEL, ACCENT.darkened(0.3), 8))
		theme.set_color("font_color", type_name, TEXT)
		theme.set_color("font_placeholder_color", type_name, MUTED.darkened(0.2))
		theme.set_font_size("font_size", type_name, 15)
	theme.set_stylebox("read_only", "LineEdit", panel_style(BG_2.darkened(0.12), LINE_SOFT, 8))
	theme.set_constant("minimum_character_width", "LineEdit", 8)



static func _install_panel_variants(theme: Theme) -> void:
	theme.set_stylebox("panel", "PanelContainer", panel_style(PANEL, LINE, 12))
	theme.set_type_variation("HeroPanel", "PanelContainer")
	theme.set_stylebox("panel", "HeroPanel", panel_style(Color("#10271f"), LINE, 20))
	theme.set_type_variation("CardPanel", "PanelContainer")
	theme.set_stylebox("panel", "CardPanel", panel_style(PANEL, LINE_SOFT, 12))
	theme.set_type_variation("ElevatedPanel", "PanelContainer")
	theme.set_stylebox("panel", "ElevatedPanel", panel_style(PANEL_2, LINE, 14))
	theme.set_type_variation("PillPanel", "PanelContainer")
	var pill := panel_style(Color(ACCENT, 0.08), Color(ACCENT, 0.22), 99)
	pill.content_margin_left = 12.0
	pill.content_margin_right = 12.0
	pill.content_margin_top = 5.0
	pill.content_margin_bottom = 5.0
	theme.set_stylebox("panel", "PillPanel", pill)
	theme.set_type_variation("StatusPanel", "PanelContainer")
	var status := panel_style(Color(0.02, 0.05, 0.04, 0.26), LINE_SOFT, 10)
	status.content_margin_left = 14.0
	status.content_margin_right = 14.0
	status.content_margin_top = 9.0
	status.content_margin_bottom = 9.0
	theme.set_stylebox("panel", "StatusPanel", status)



static func _install_tabs(theme: Theme) -> void:
	theme.set_stylebox("panel", "TabContainer", panel_style(PANEL, LINE, 12))
	theme.set_stylebox("tabbar_background", "TabContainer", panel_style(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 0))
	theme.set_stylebox("tab_selected", "TabContainer", panel_style(PANEL_2, ACCENT, 8))
	theme.set_stylebox("tab_unselected", "TabContainer", panel_style(Color(0, 0, 0, 0), LINE_SOFT, 8))
	theme.set_stylebox("tab_hovered", "TabContainer", panel_style(PANEL_2, ACCENT.darkened(0.35), 8))
	theme.set_color("font_selected_color", "TabContainer", ACCENT)
	theme.set_color("font_unselected_color", "TabContainer", MUTED)
	theme.set_color("font_hovered_color", "TabContainer", TEXT)
	theme.set_font_size("font_size", "TabContainer", 14)
	theme.set_constant("side_margin", "TabContainer", 0)
	theme.set_constant("tab_separation", "TabContainer", 4)



static func _install_misc(theme: Theme) -> void:
	theme.set_stylebox("separator", "HSeparator", panel_style(Color(0, 0, 0, 0), LINE_SOFT, 0, 0))
	theme.set_constant("separation", "HSeparator", 1)
	theme.set_color("default_color", "RichTextLabel", MUTED)
	theme.set_font_size("normal_font_size", "RichTextLabel", 13)
	theme.set_font_size("bold_font_size", "RichTextLabel", 13)
	theme.set_font_size("italics_font_size", "RichTextLabel", 13)


## 牌桌界面只用两种底色。字号、边距和操作状态独立于颜色。
static func _install_table_palette(theme: Theme, pack: Dictionary) -> void:
	var surface := Manifest.palette_color(pack, "surface")
	var accent := Manifest.palette_color(pack, "accent")
	var ink := _table_ink(surface)
	var accent_ink := _table_ink(accent)
	_install_range_styles(theme, surface, accent, ink)
	var normal := panel_style(surface, Color(ink, 0.16), 10)
	var strong := panel_style(accent, Color(accent_ink, 0.35), 10)
	var felt := normal.duplicate() as StyleBoxFlat
	felt.bg_color = Color(surface, 1.0)
	theme.set_type_variation("FeltPanel", "PanelContainer")
	theme.set_stylebox("panel", "FeltPanel", felt)
	for variant in ["TableInfoPanel", "TableHeaderPanel"]:
		theme.set_type_variation(variant, "PanelContainer")
		theme.set_stylebox("panel", variant, normal)
	var readout := normal.duplicate() as StyleBoxFlat
	readout.bg_color = Color(surface, 1.0)
	readout.content_margin_top = 6.0
	readout.content_margin_bottom = 6.0
	theme.set_type_variation("TableReadoutPanel", "PanelContainer")
	theme.set_stylebox("panel", "TableReadoutPanel", readout)
	var lobby_panel := normal.duplicate() as StyleBoxFlat
	lobby_panel.content_margin_left = 30
	lobby_panel.content_margin_right = 30
	lobby_panel.content_margin_top = 24
	lobby_panel.content_margin_bottom = 24
	lobby_panel.set_corner_radius_all(14)
	theme.set_type_variation("LobbyFormPanel", "PanelContainer")
	theme.set_stylebox("panel", "LobbyFormPanel", lobby_panel)
	var dialog := normal.duplicate() as StyleBoxFlat
	dialog.bg_color = Color(surface, 1.0)
	theme.set_type_variation("TableModalPanel", "PanelContainer")
	theme.set_stylebox("panel", "TableModalPanel", dialog)

	var tooltip := strong.duplicate() as StyleBoxFlat
	tooltip.bg_color = Color(accent, 1.0)
	theme.set_stylebox("panel", "TooltipPanel", tooltip)
	theme.set_color("font_color", "TooltipLabel", accent_ink)
	theme.set_stylebox("panel", "PopupMenu", dialog)
	theme.set_stylebox("hover", "PopupMenu", tooltip)
	theme.set_color("font_color", "PopupMenu", ink)
	theme.set_color("font_hover_color", "PopupMenu", accent_ink)
	theme.set_color("font_disabled_color", "PopupMenu", Color(ink, 0.55))
	theme.set_color("font_separator_color", "PopupMenu", ink)
	theme.set_color("font_accelerator_color", "PopupMenu", Color(ink, 0.75))
	theme.set_constant("v_separation", "PopupMenu", 8)
	theme.set_constant("modulate_arrow", "TableOptionButton", 1)
	var name_ink := Color(accent, 1.0) if _contrast_ratio(accent, surface) >= 4.5 else ink
	for variant in ["TableSeatPanel", "TableSeatActivePanel", "TableSeatLandlordPanel", "TablePillPanel"]:
		var compact := (strong if variant == "TablePillPanel" else normal).duplicate() as StyleBoxFlat
		if variant in ["TableSeatPanel", "TableSeatLandlordPanel", "TableSeatActivePanel"]:
			compact.bg_color = Color(surface, 1.0)
			compact.border_color = Color(ink, 0.12)
		if variant == "TableSeatActivePanel":
			compact.bg_color = Color(surface, 1.0)
			compact.border_color = Color(accent, 1.0)
			compact.set_border_width_all(2)
			compact.border_width_left = 7
			compact.border_color = name_ink
		compact.content_margin_left = 7
		compact.content_margin_right = 7
		compact.content_margin_top = 4
		compact.content_margin_bottom = 4
		theme.set_type_variation(variant, "PanelContainer")
		theme.set_stylebox("panel", variant, compact)
	var chrome := StyleBoxEmpty.new()
	theme.set_type_variation("TableChromePanel", "PanelContainer")
	theme.set_stylebox("panel", "TableChromePanel", chrome)
	theme.set_type_variation("TableTeamLabel", "TableLabel")
	theme.set_color("font_color", "TableTeamLabel", name_ink)
	var team_font := FontVariation.new()
	team_font.base_font = theme.default_font
	team_font.variation_embolden = 0.32
	theme.set_font("font", "TableTeamLabel", team_font)
	for variant in ["TableLabel", "TableMutedLabel", "TableAccentLabel", "TableTag", "TableAccentTag", "TableAccentSeatLabel"]:
		var highlighted: bool = variant.begins_with("TableAccent")
		theme.set_type_variation(variant, "Label")
		var text_color := accent_ink if highlighted else ink
		if variant == "TableMutedLabel":
			text_color = text_color.lerp(surface, 0.24)
		theme.set_color("font_color", variant, text_color)
		if variant == "TableAccentSeatLabel":
			var badge := panel_style(Color(accent, 1.0), Color.TRANSPARENT, 4, 0)
			badge.content_margin_left = 4
			badge.content_margin_right = 4
			badge.content_margin_top = 0
			badge.content_margin_bottom = 0
			theme.set_stylebox("normal", variant, badge)
		elif variant.ends_with("Tag"):
			var tag := (strong if highlighted else normal).duplicate() as StyleBoxFlat
			tag.bg_color = Color(tag.bg_color, 1.0)
			tag.content_margin_top = 5
			tag.content_margin_bottom = 5
			theme.set_stylebox("normal", variant, tag)

	for variant in ["TableTextButton", "TableOutlineButton", "TableSoftButton", "TablePrimaryButton",
			"TableDangerButton", "TableSeatButton", "TableSeatPrimaryButton",
			"TableLineEdit", "TableOptionButton", "TableToggleButton"]:
		var base := "Button"
		match variant:
			"TableLineEdit": base = "LineEdit"
			"TableOptionButton": base = "OptionButton"
		var primary: bool = variant.ends_with("PrimaryButton") or variant == "TableDangerButton"
		var idle := (strong if primary else normal).duplicate() as StyleBoxFlat
		var idle_ink := accent_ink if primary else ink
		if variant in ["TableOutlineButton", "TableSoftButton"]:
			idle.bg_color = Color(surface, 1.0)
		if variant == "TableSoftButton":
			idle.border_color = Color.TRANSPARENT
		if variant == "TableTextButton":
			idle.bg_color = Color.TRANSPARENT
			idle.border_color = Color.TRANSPARENT
		if variant.begins_with("TableSeat"):
			idle.content_margin_left = 4
			idle.content_margin_right = 4
			idle.content_margin_top = 1
			idle.content_margin_bottom = 1
		else:
			idle.content_margin_top = 5
			idle.content_margin_bottom = 5
		var hover := idle.duplicate() as StyleBoxFlat
		if variant == "TableTextButton":
			hover.bg_color = Color(accent, 0.10)
		hover.border_color = Color(idle_ink, 0.8)
		var pressed := idle.duplicate() as StyleBoxFlat
		if variant == "TableTextButton":
			pressed.bg_color = Color(accent, 0.18)
		pressed.set_border_width_all(2)
		pressed.border_color = idle_ink
		if variant == "TableToggleButton":
			pressed.bg_color = strong.bg_color
			pressed.border_color = strong.border_color
			pressed.set_border_width_all(strong.border_width_left)
		var disabled := idle.duplicate() as StyleBoxFlat
		disabled.border_color = Color(idle_ink, 0.15)
		var focus := panel_style(Color.TRANSPARENT, idle_ink, 10, 2)
		var styles := {"normal": idle, "hover": hover, "pressed": pressed, "hover_pressed": pressed,
			"disabled": disabled, "focus": focus, "read_only": disabled}
		for entry in styles:
			theme.set_stylebox(entry, variant, styles[entry])
		for entry in ["font_color", "font_hover_color", "font_pressed_color",
				"font_hover_pressed_color", "font_focus_color", "font_uneditable_color",
				"caret_color", "font_selected_color"]:
			var selected: bool = variant == "TableToggleButton" and entry in ["font_pressed_color", "font_hover_pressed_color"]
			theme.set_color(entry, variant, accent_ink if selected else idle_ink)
		theme.set_color("font_disabled_color", variant, Color(idle_ink, 0.60))
		theme.set_color("font_placeholder_color", variant, Color(idle_ink, 0.72))
		theme.set_color("selection_color", variant, Color(idle_ink.inverted(), 0.45))
		theme.set_font_size("font_size", variant, 14)
		theme.set_type_variation(variant, base)

	# SpinBox 的内部输入框也使用这套配色。
	for entry in ["normal", "focus", "read_only"]:
		theme.set_stylebox(entry, "LineEdit", theme.get_stylebox(entry, "TableLineEdit"))
	for entry in ["font_color", "font_placeholder_color", "font_selected_color", "font_uneditable_color",
			"caret_color", "selection_color"]:
		theme.set_color(entry, "LineEdit", theme.get_color(entry, "TableLineEdit"))

	theme.set_type_variation("TableTabs", "TabContainer")
	theme.set_stylebox("panel", "TableTabs", normal)
	theme.set_stylebox("tabbar_background", "TableTabs", chrome)
	theme.set_stylebox("tab_selected", "TableTabs", strong)
	theme.set_stylebox("tab_unselected", "TableTabs", normal)
	theme.set_stylebox("tab_hovered", "TableTabs", normal)
	theme.set_color("font_selected_color", "TableTabs", accent_ink)
	theme.set_color("font_unselected_color", "TableTabs", ink)
	theme.set_color("font_hovered_color", "TableTabs", ink)
	var settings_tabs := normal.duplicate() as StyleBoxFlat
	settings_tabs.bg_color = Color(0, 0, 0, 0)
	settings_tabs.border_color = Color(0, 0, 0, 0)
	settings_tabs.set_border_width_all(0)
	settings_tabs.content_margin_left = 16.0
	settings_tabs.content_margin_right = 24.0
	settings_tabs.content_margin_top = 20.0
	settings_tabs.content_margin_bottom = 16.0
	var settings_tab_selected := strong.duplicate() as StyleBoxFlat
	var settings_tab_idle := panel_style(Color.TRANSPARENT, Color.TRANSPARENT, 8)
	var settings_tab_hover := panel_style(Color(accent, 0.12), Color.TRANSPARENT, 8)
	for state in ["panel", "tab_selected", "tab_unselected", "tab_hovered"]:
		var style := settings_tabs if state == "panel" else theme.get_stylebox(state, "TableTabs")
		match state:
			"tab_selected": style = settings_tab_selected
			"tab_unselected": style = settings_tab_idle
			"tab_hovered": style = settings_tab_hover
		theme.set_stylebox(state, "SettingsTabs", style)
	theme.set_type_variation("SettingsTabs", "TabContainer")
	theme.set_color("font_selected_color", "SettingsTabs", accent_ink)
	theme.set_color("font_unselected_color", "SettingsTabs", ink)
	theme.set_color("font_hovered_color", "SettingsTabs", ink)
	theme.set_constant("side_margin", "SettingsTabs", 8)
	theme.set_constant("tab_separation", "SettingsTabs", 8)
	theme.set_type_variation("TableScoreLabel", "TableLabel")
	var numeric_font := FontVariation.new()
	numeric_font.base_font = theme.default_font
	numeric_font.opentype_features = {"tnum": 1}
	theme.set_font("font", "TableScoreLabel", numeric_font)

	theme.set_type_variation("TableProgress", "ProgressBar")
	var track := normal.duplicate() as StyleBoxFlat
	var fill := strong.duplicate() as StyleBoxFlat
	for style in [track, fill]:
		style.content_margin_top = 0
		style.content_margin_bottom = 0
	theme.set_stylebox("background", "TableProgress", track)
	theme.set_stylebox("fill", "TableProgress", fill)
	theme.set_type_variation("TableHistory", "RichTextLabel")
	theme.set_color("default_color", "TableHistory", ink)


static func _install_range_styles(theme: Theme, surface: Color, accent: Color, ink: Color) -> void:
	# Same theme entries are applied to explicit bars and the bars owned by ScrollContainer.
	var scrollbar_track := _range_bar(Color(ink, 0.12), 8)
	var scrollbar_thumb := _range_bar(Color(accent, 0.58), 8)
	var scrollbar_active := _range_bar(Color(accent, 1.0), 8)
	var arrow_space := ImageTexture.create_from_image(Image.create_empty(1, 1, false, Image.FORMAT_RGBA8))
	var scrollbar_focus := _range_bar(Color(ink, 0.20), 8)
	for type_name in ["HScrollBar", "VScrollBar"]:
		theme.set_stylebox("scroll", type_name, scrollbar_track)
		theme.set_stylebox("scroll_focus", type_name, scrollbar_focus)
		theme.set_stylebox("grabber", type_name, scrollbar_thumb)
		theme.set_stylebox("grabber_highlight", type_name, scrollbar_active)
		theme.set_stylebox("grabber_pressed", type_name, scrollbar_active)
		for arrow in ["increment", "decrement"]:
			for suffix in ["", "_highlight", "_pressed"]:
				theme.set_icon(arrow + suffix, type_name, arrow_space)
	var slider_track := _range_bar(Color(ink, 0.16), 6)
	var slider_fill := _range_bar(Color(accent, 0.85), 6)
	var slider_active := _range_bar(Color(accent, 1.0), 6)
	var knob := _range_knob(accent, surface)
	var knob_active := _range_knob(accent, _table_ink(accent))
	var knob_disabled := _range_knob(Color(ink, 0.36), surface)
	for type_name in ["HSlider", "VSlider"]:
		theme.set_stylebox("slider", type_name, slider_track)
		theme.set_stylebox("grabber_area", type_name, slider_fill)
		theme.set_stylebox("grabber_area_highlight", type_name, slider_active)
		theme.set_icon("grabber", type_name, knob)
		theme.set_icon("grabber_highlight", type_name, knob_active)
		theme.set_icon("grabber_disabled", type_name, knob_disabled)


static func _range_bar(color: Color, thickness: float) -> StyleBoxFlat:
	var bar := panel_style(color, Color.TRANSPARENT, 4, 0)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		bar.set_content_margin(side, thickness / 2.0)
	return bar


static func _range_knob(color: Color, ring: Color) -> ImageTexture:
	var pixels := Image.create_empty(18, 18, false, Image.FORMAT_RGBA8)
	for y in range(18):
		for x in range(18):
			var distance := Vector2(x - 8.5, y - 8.5).length()
			var pixel := ring if distance > 6.5 else color
			pixel.a *= clampf(9.0 - distance, 0.0, 1.0)
			pixels.set_pixel(x, y, pixel)
	return ImageTexture.create_from_image(pixels)


static func table_surface_color() -> Color:
	return Manifest.palette_color(ArtAssetStore.current_pack(), "surface")


static func table_accent_color() -> Color:
	var color := Manifest.palette_color(ArtAssetStore.current_pack(), "accent")
	return Color(color, 1.0)


static func _contrast_ratio(first: Color, second: Color) -> float:
	var a := first.srgb_to_linear().get_luminance()
	var b := second.srgb_to_linear().get_luminance()
	return (maxf(a, b) + 0.05) / (minf(a, b) + 0.05)


static func _table_ink(background: Color) -> Color:
	return Color.BLACK if background.srgb_to_linear().get_luminance() >= 0.179 else Color.WHITE


static func _install_appearance(theme: Theme) -> void:
	var text := theme.get_color("font_color", "TableLabel")
	for variation in ["AppearanceHeading", "AppearanceLabel", "AppearanceHint"]:
		theme.set_type_variation(variation, "TableLabel")
	theme.set_font_size("font_size", "AppearanceHeading", 17)
	theme.set_font_size("font_size", "AppearanceHint", 12)
	theme.set_type_variation("AppearanceAction", "TableSoftButton")
	theme.set_type_variation("AppearanceOption", "TableOptionButton")
	theme.set_type_variation("AppearanceColor", "ColorPickerButton")
	for state in ["normal", "hover", "pressed", "focus"]:
		var frame := theme.get_stylebox(state, "TableSoftButton").duplicate() as StyleBoxFlat
		frame.content_margin_left = 7
		frame.content_margin_right = 7
		theme.set_stylebox(state, "AppearanceColor", frame)
	theme.set_type_variation("AppearancePreviewPanel", "TableInfoPanel")
	theme.set_type_variation("AppearanceToggle", "TablePrimaryButton")
	for state in ["normal", "hover", "focus"]:
		theme.set_stylebox(state, "AppearanceToggle", theme.get_stylebox(state, "TableOutlineButton"))
	for state in ["font_color", "font_hover_color", "font_focus_color"]:
		theme.set_color(state, "AppearanceToggle", text)


static func panel_style(
	bg: Color = PANEL,
	border: Color = LINE,
	radius: int = 8,
	border_width: int = 1
) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(radius)
	style.content_margin_left = 12.0
	style.content_margin_right = 12.0
	style.content_margin_top = 9.0
	style.content_margin_bottom = 9.0
	style.anti_aliasing = true
	return style


static func make_label(text: String, size: int = 16, color: Color = TEXT) -> Label:
	var node := Label.new()
	node.text = text
	node.add_theme_font_size_override("font_size", size)
	if color in [TABLE_TEXT, TABLE_MUTED, TABLE_ACCENT, TABLE_DANGER, TABLE_SUCCESS, LANDLORD]:
		node.theme_type_variation = &"TableLabel"
	else:
		node.add_theme_color_override("font_color", color)
	return node


static func make_button(text: String, primary: bool = false) -> Button:
	var node := Button.new()
	node.text = text
	node.theme_type_variation = &"PrimaryButton" if primary else &""
	return node


static func make_table_button(text: String, kind: String = "outline") -> Button:
	var node := Button.new()
	node.text = text
	match kind:
		"text":
			node.theme_type_variation = &"TableTextButton"
		"soft":
			node.theme_type_variation = &"TableSoftButton"
		"primary":
			node.theme_type_variation = &"TablePrimaryButton"
		"danger":
			node.theme_type_variation = &"TableDangerButton"
		_:
			node.theme_type_variation = &"TableOutlineButton"
	return node


static func set_action_icon(button: Button, points: PackedStringArray) -> void:
	var pixels := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	for y in points.size():
		for x in points[y].length():
			if points[y][x] == "#":
				pixels.set_pixel(x + 1, y + 1, Color.WHITE)
	button.icon = ImageTexture.create_from_image(pixels)
	button.ready.connect(func() -> void:
		for state in ["normal", "hover", "pressed", "disabled", "focus"]:
			var font_key := "font_color" if state == "normal" else "font_%s_color" % state
			button.add_theme_color_override("icon_%s_color" % state, button.get_theme_color(font_key))
	)


static func make_panel(style: StyleBoxFlat = null) -> PanelContainer:
	var node := PanelContainer.new()
	if style != null:
		node.add_theme_stylebox_override("panel", style)
	return node
