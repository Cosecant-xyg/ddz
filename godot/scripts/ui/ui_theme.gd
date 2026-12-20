extends RefCounted
## 统一视觉语言：大厅保留深墨绿，牌桌使用粉白通透主题与玫瑰强调。

const BG := Color("#0b1512")
const BG_2 := Color("#10221c")
const PANEL := Color("#152b23")
const PANEL_2 := Color("#1b382d")
const PANEL_3 := Color("#224637")
const FELT := Color("#173b2c")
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
const TABLE_PANEL := Color(1.0, 0.965, 0.95, 0.92)
const TABLE_PANEL_SOFT := Color(1.0, 0.97, 0.96, 0.74)
const TABLE_PANEL_ACTIVE := Color(1.0, 0.945, 0.94, 0.94)
const TABLE_DANGER := Color("#a63f4b")
const TABLE_SUCCESS := Color("#3f8061")


const LATIN_FONT: FontFile = preload("res://art/word/Romance-Frances-2.ttf")
const CJK_FONT: FontFile = preload("res://art/word/YeZiGongChangYouLongXingKai-2.ttf")


static func make_theme_font() -> Font:
	var font := FontVariation.new()
	font.base_font = LATIN_FONT
	font.fallbacks = [CJK_FONT]
	return font


static func make_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font = make_theme_font()
	theme.default_font_size = 15

	theme.set_color("font_color", "Label", TEXT)
	theme.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.25))
	theme.set_constant("shadow_offset_x", "Label", 1)
	theme.set_constant("shadow_offset_y", "Label", 1)

	_install_button_variants(theme)
	_install_input_styles(theme)
	_install_panel_variants(theme)
	_install_tabs(theme)
	_install_misc(theme)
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

	# 牌桌按钮模块：纯文字、细边、柔底、主操作和危险操作。
	theme.set_type_variation("TableTextButton", "Button")
	theme.set_stylebox("normal", "TableTextButton", panel_style(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 9, 0))
	theme.set_stylebox("hover", "TableTextButton", panel_style(Color(TABLE_ACCENT, 0.10), Color(0, 0, 0, 0), 9, 0))
	theme.set_stylebox("pressed", "TableTextButton", panel_style(Color(TABLE_ACCENT, 0.18), Color(0, 0, 0, 0), 9, 0))
	theme.set_stylebox("focus", "TableTextButton", panel_style(Color(0, 0, 0, 0), Color(TABLE_LINE, 0.72), 9, 1))
	theme.set_stylebox("disabled", "TableTextButton", panel_style(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 9, 0))
	theme.set_color("font_color", "TableTextButton", TABLE_TEXT)
	theme.set_color("font_hover_color", "TableTextButton", TABLE_ACCENT)
	theme.set_color("font_pressed_color", "TableTextButton", TABLE_ACCENT.darkened(0.12))
	theme.set_color("font_disabled_color", "TableTextButton", Color(TABLE_MUTED, 0.48))
	theme.set_font_size("font_size", "TableTextButton", 14)

	theme.set_type_variation("TableOutlineButton", "Button")
	theme.set_stylebox("normal", "TableOutlineButton", panel_style(Color(1.0, 0.98, 0.97, 0.56), TABLE_LINE, 10))
	theme.set_stylebox("hover", "TableOutlineButton", panel_style(Color(1.0, 0.98, 0.97, 0.86), TABLE_ACCENT, 10))
	theme.set_stylebox("pressed", "TableOutlineButton", panel_style(Color(1.0, 0.91, 0.92, 0.92), TABLE_ACCENT, 10))
	theme.set_stylebox("focus", "TableOutlineButton", panel_style(Color(1.0, 0.98, 0.97, 0.64), TABLE_ACCENT, 10))
	theme.set_stylebox("disabled", "TableOutlineButton", panel_style(Color(1.0, 0.98, 0.97, 0.26), Color(TABLE_LINE, 0.42), 10))
	theme.set_color("font_color", "TableOutlineButton", TABLE_TEXT)
	theme.set_color("font_hover_color", "TableOutlineButton", TABLE_ACCENT)
	theme.set_color("font_pressed_color", "TableOutlineButton", TABLE_ACCENT.darkened(0.12))
	theme.set_color("font_disabled_color", "TableOutlineButton", Color(TABLE_MUTED, 0.5))
	theme.set_font_size("font_size", "TableOutlineButton", 14)

	theme.set_type_variation("TableSoftButton", "Button")
	theme.set_stylebox("normal", "TableSoftButton", panel_style(Color(1.0, 0.92, 0.93, 0.78), Color(TABLE_LINE, 0.86), 10))
	theme.set_stylebox("hover", "TableSoftButton", panel_style(Color(1.0, 0.95, 0.95, 0.94), TABLE_ACCENT, 10))
	theme.set_stylebox("pressed", "TableSoftButton", panel_style(Color(1.0, 0.86, 0.89, 0.96), TABLE_ACCENT, 10))
	theme.set_stylebox("focus", "TableSoftButton", panel_style(Color(1.0, 0.94, 0.94, 0.88), TABLE_ACCENT, 10))
	theme.set_stylebox("disabled", "TableSoftButton", panel_style(Color(1.0, 0.97, 0.96, 0.32), Color(TABLE_LINE, 0.42), 10))
	theme.set_color("font_color", "TableSoftButton", TABLE_TEXT)
	theme.set_color("font_hover_color", "TableSoftButton", TABLE_ACCENT)
	theme.set_color("font_pressed_color", "TableSoftButton", TABLE_ACCENT.darkened(0.12))
	theme.set_color("font_disabled_color", "TableSoftButton", Color(TABLE_MUTED, 0.5))
	theme.set_font_size("font_size", "TableSoftButton", 14)

	theme.set_type_variation("TablePrimaryButton", "Button")
	theme.set_stylebox("normal", "TablePrimaryButton", panel_style(TABLE_ACCENT, TABLE_ACCENT.darkened(0.16), 10))
	theme.set_stylebox("hover", "TablePrimaryButton", panel_style(TABLE_ACCENT.lightened(0.1), TABLE_ACCENT.lightened(0.08), 10))
	theme.set_stylebox("pressed", "TablePrimaryButton", panel_style(TABLE_ACCENT.darkened(0.12), TABLE_ACCENT.darkened(0.2), 10))
	theme.set_stylebox("focus", "TablePrimaryButton", panel_style(TABLE_ACCENT, Color("#fff2f3"), 10))
	theme.set_stylebox("disabled", "TablePrimaryButton", panel_style(Color(0.83, 0.69, 0.71, 0.58), Color(TABLE_LINE, 0.56), 10))
	theme.set_color("font_color", "TablePrimaryButton", Color("#fffaf8"))
	theme.set_color("font_hover_color", "TablePrimaryButton", Color.WHITE)
	theme.set_color("font_pressed_color", "TablePrimaryButton", Color("#fff4f3"))
	theme.set_color("font_disabled_color", "TablePrimaryButton", Color("#f3dfe0"))
	theme.set_font_size("font_size", "TablePrimaryButton", 14)

	theme.set_type_variation("TableDangerButton", "Button")
	theme.set_stylebox("normal", "TableDangerButton", panel_style(Color(1.0, 0.97, 0.97, 0.42), Color(TABLE_DANGER, 0.72), 10))
	theme.set_stylebox("hover", "TableDangerButton", panel_style(Color(TABLE_DANGER, 0.16), TABLE_DANGER, 10))
	theme.set_stylebox("pressed", "TableDangerButton", panel_style(Color(TABLE_DANGER, 0.25), TABLE_DANGER, 10))
	theme.set_stylebox("focus", "TableDangerButton", panel_style(Color(1.0, 0.96, 0.96, 0.56), TABLE_DANGER, 10))
	theme.set_stylebox("disabled", "TableDangerButton", panel_style(Color(1.0, 0.98, 0.97, 0.22), Color(TABLE_DANGER, 0.34), 10))
	theme.set_color("font_color", "TableDangerButton", TABLE_DANGER)
	theme.set_color("font_hover_color", "TableDangerButton", TABLE_DANGER.darkened(0.12))
	theme.set_color("font_pressed_color", "TableDangerButton", TABLE_DANGER.darkened(0.2))
	theme.set_color("font_disabled_color", "TableDangerButton", Color(TABLE_DANGER, 0.42))
	theme.set_font_size("font_size", "TableDangerButton", 14)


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
	theme.set_stylebox("normal", "CheckBox", panel_style(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 6, 0))
	theme.set_stylebox("hover", "CheckBox", panel_style(Color(1, 1, 1, 0.035), LINE_SOFT, 6))
	theme.set_stylebox("pressed", "CheckBox", panel_style(Color(1, 1, 1, 0.05), LINE_SOFT, 6))
	theme.set_color("font_color", "CheckBox", MUTED)
	theme.set_color("font_hover_color", "CheckBox", TEXT)
	theme.set_color("font_pressed_color", "CheckBox", TEXT)
	theme.set_font_size("font_size", "CheckBox", 14)

	theme.set_type_variation("TableLineEdit", "LineEdit")
	theme.set_stylebox("normal", "TableLineEdit", panel_style(Color(1.0, 0.98, 0.97, 0.74), TABLE_LINE, 9))
	theme.set_stylebox("focus", "TableLineEdit", panel_style(Color(1.0, 0.99, 0.985, 0.94), TABLE_ACCENT, 9))
	theme.set_stylebox("hover", "TableLineEdit", panel_style(Color(1.0, 0.99, 0.985, 0.86), TABLE_ACCENT.lightened(0.16), 9))
	theme.set_stylebox("read_only", "TableLineEdit", panel_style(Color(1.0, 0.97, 0.96, 0.44), Color(TABLE_LINE, 0.54), 9))
	theme.set_color("font_color", "TableLineEdit", TABLE_TEXT)
	theme.set_color("font_placeholder_color", "TableLineEdit", Color(TABLE_MUTED, 0.78))
	theme.set_color("caret_color", "TableLineEdit", TABLE_ACCENT)
	theme.set_color("selection_color", "TableLineEdit", Color(TABLE_ACCENT, 0.28))
	theme.set_font_size("font_size", "TableLineEdit", 14)

	theme.set_type_variation("TableOptionButton", "OptionButton")
	theme.set_stylebox("normal", "TableOptionButton", panel_style(Color(1.0, 0.98, 0.97, 0.74), TABLE_LINE, 9))
	theme.set_stylebox("hover", "TableOptionButton", panel_style(Color(1.0, 0.99, 0.985, 0.9), TABLE_ACCENT, 9))
	theme.set_stylebox("pressed", "TableOptionButton", panel_style(Color(1.0, 0.92, 0.93, 0.94), TABLE_ACCENT, 9))
	theme.set_stylebox("focus", "TableOptionButton", panel_style(Color(1.0, 0.99, 0.985, 0.92), TABLE_ACCENT, 9))
	theme.set_stylebox("disabled", "TableOptionButton", panel_style(Color(1.0, 0.98, 0.97, 0.28), Color(TABLE_LINE, 0.44), 9))
	theme.set_color("font_color", "TableOptionButton", TABLE_TEXT)
	theme.set_color("font_hover_color", "TableOptionButton", TABLE_ACCENT)
	theme.set_color("font_pressed_color", "TableOptionButton", TABLE_ACCENT)
	theme.set_color("font_disabled_color", "TableOptionButton", Color(TABLE_MUTED, 0.48))
	theme.set_font_size("font_size", "TableOptionButton", 14)

	theme.set_type_variation("TableCheckBox", "CheckBox")
	theme.set_stylebox("normal", "TableCheckBox", panel_style(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 7, 0))
	theme.set_stylebox("hover", "TableCheckBox", panel_style(Color(TABLE_ACCENT, 0.08), Color(TABLE_LINE, 0.58), 7, 1))
	theme.set_stylebox("pressed", "TableCheckBox", panel_style(Color(TABLE_ACCENT, 0.14), Color(TABLE_LINE, 0.74), 7, 1))
	theme.set_stylebox("focus", "TableCheckBox", panel_style(Color(0, 0, 0, 0), Color(TABLE_ACCENT, 0.64), 7, 1))
	theme.set_color("font_color", "TableCheckBox", TABLE_TEXT)
	theme.set_color("font_hover_color", "TableCheckBox", TABLE_ACCENT)
	theme.set_color("font_pressed_color", "TableCheckBox", TABLE_ACCENT.darkened(0.1))
	theme.set_color("font_disabled_color", "TableCheckBox", Color(TABLE_MUTED, 0.48))
	theme.set_font_size("font_size", "TableCheckBox", 14)


static func _install_panel_variants(theme: Theme) -> void:
	theme.set_stylebox("panel", "PanelContainer", panel_style(PANEL, LINE, 12))
	theme.set_type_variation("HeroPanel", "PanelContainer")
	theme.set_stylebox("panel", "HeroPanel", panel_style(Color("#10271f"), LINE, 20))
	theme.set_type_variation("CardPanel", "PanelContainer")
	theme.set_stylebox("panel", "CardPanel", panel_style(PANEL, LINE_SOFT, 12))
	theme.set_type_variation("ElevatedPanel", "PanelContainer")
	theme.set_stylebox("panel", "ElevatedPanel", panel_style(PANEL_2, LINE, 14))
	theme.set_type_variation("FeltPanel", "PanelContainer")
	var felt := panel_style(Color(1.0, 0.945, 0.915, 0.86), Color("#d39a96"), 22)
	felt.shadow_color = Color(0.34, 0.16, 0.16, 0.22)
	felt.shadow_size = 14
	felt.shadow_offset = Vector2(0, 6)
	theme.set_stylebox("panel", "FeltPanel", felt)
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

	# 牌桌面板变体：透明栏、暖白信息卡、胶囊与弹窗。
	theme.set_type_variation("TableChromePanel", "PanelContainer")
	var chrome := panel_style(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 0)
	chrome.content_margin_left = 0.0
	chrome.content_margin_right = 0.0
	chrome.content_margin_top = 0.0
	chrome.content_margin_bottom = 0.0
	theme.set_stylebox("panel", "TableChromePanel", chrome)

	theme.set_type_variation("TableInfoPanel", "PanelContainer")
	var info := panel_style(TABLE_PANEL, TABLE_LINE, 13)
	info.content_margin_left = 14.0
	info.content_margin_right = 14.0
	info.content_margin_top = 11.0
	info.content_margin_bottom = 11.0
	info.shadow_color = Color(0.34, 0.16, 0.16, 0.12)
	info.shadow_size = 8
	info.shadow_offset = Vector2(0, 3)
	theme.set_stylebox("panel", "TableInfoPanel", info)

	theme.set_type_variation("TablePillPanel", "PanelContainer")
	var table_pill := panel_style(Color(1.0, 0.95, 0.95, 0.84), Color(TABLE_LINE, 0.86), 99)
	table_pill.content_margin_left = 12.0
	table_pill.content_margin_right = 12.0
	table_pill.content_margin_top = 5.0
	table_pill.content_margin_bottom = 5.0
	theme.set_stylebox("panel", "TablePillPanel", table_pill)

	theme.set_type_variation("TableModalPanel", "PanelContainer")
	var modal := panel_style(Color(1.0, 0.975, 0.96, 0.97), Color("#d59ca3"), 17)
	modal.content_margin_left = 18.0
	modal.content_margin_right = 18.0
	modal.content_margin_top = 16.0
	modal.content_margin_bottom = 18.0
	modal.shadow_color = Color(0.32, 0.13, 0.15, 0.28)
	modal.shadow_size = 20
	modal.shadow_offset = Vector2(0, 8)
	theme.set_stylebox("panel", "TableModalPanel", modal)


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

	theme.set_type_variation("TableTabs", "TabContainer")
	theme.set_stylebox("panel", "TableTabs", panel_style(Color(1.0, 0.97, 0.96, 0.38), Color(TABLE_LINE, 0.44), 12))
	theme.set_stylebox("tabbar_background", "TableTabs", panel_style(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 0))
	theme.set_stylebox("tab_selected", "TableTabs", panel_style(Color(1.0, 0.94, 0.94, 0.9), TABLE_LINE, 9))
	theme.set_stylebox("tab_unselected", "TableTabs", panel_style(Color(1.0, 0.98, 0.97, 0.24), Color(TABLE_LINE, 0.36), 9))
	theme.set_stylebox("tab_hovered", "TableTabs", panel_style(Color(1.0, 0.96, 0.95, 0.68), Color(TABLE_ACCENT, 0.68), 9))
	theme.set_color("font_selected_color", "TableTabs", TABLE_ACCENT)
	theme.set_color("font_unselected_color", "TableTabs", TABLE_MUTED)
	theme.set_color("font_hovered_color", "TableTabs", TABLE_TEXT)
	theme.set_font_size("font_size", "TableTabs", 14)
	theme.set_constant("side_margin", "TableTabs", 0)
	theme.set_constant("tab_separation", "TableTabs", 4)


static func _install_misc(theme: Theme) -> void:
	theme.set_stylebox("separator", "HSeparator", panel_style(Color(0, 0, 0, 0), LINE_SOFT, 0, 0))
	theme.set_constant("separation", "HSeparator", 1)
	theme.set_color("default_color", "RichTextLabel", MUTED)
	theme.set_font_size("normal_font_size", "RichTextLabel", 13)
	theme.set_font_size("bold_font_size", "RichTextLabel", 13)
	theme.set_font_size("italics_font_size", "RichTextLabel", 13)
	theme.set_color("font_color", "TooltipLabel", TEXT)
	theme.set_stylebox("panel", "TooltipPanel", panel_style(PANEL_2, LINE, 8))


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


static func make_panel(style: StyleBoxFlat = null) -> PanelContainer:
	var node := PanelContainer.new()
	if style != null:
		node.add_theme_stylebox_override("panel", style)
	return node
