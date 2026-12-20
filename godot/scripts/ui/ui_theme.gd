extends RefCounted
## 统一视觉语言：深墨绿牌桌、暖金色强调、清晰的桌面信息层级。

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


static func make_panel(style: StyleBoxFlat = null) -> PanelContainer:
	var node := PanelContainer.new()
	if style != null:
		node.add_theme_stylebox_override("panel", style)
	return node
