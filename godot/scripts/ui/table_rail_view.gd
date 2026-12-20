extends RefCounted
## 侧栏折叠视图：集中管理左右抽屉的覆盖宽度、外观与折叠按钮。

const UiTheme = preload("res://scripts/ui/ui_theme.gd")

const LEFT_WIDTH := 230.0
const RIGHT_WIDTH := 332.0
const COLLAPSED_WIDTH := 34.0


static func set_left_expanded(
	panel: PanelContainer,
	body: VBoxContainer,
	title: Label,
	toggle: Button,
	expanded: bool
) -> void:
	body.visible = expanded
	title.visible = expanded
	var width := LEFT_WIDTH if expanded else COLLAPSED_WIDTH
	panel.custom_minimum_size.x = width
	panel.offset_right = width
	panel.offset_left = 0.0
	panel.add_theme_stylebox_override("panel", _rail_style(expanded, false))
	toggle.text = "<" if expanded else ">"
	toggle.tooltip_text = "收起左侧工具栏" if expanded else "展开左侧工具栏"


static func set_info_expanded(
	panel: PanelContainer,
	info_tabs: TabContainer,
	title: Label,
	toggle: Button,
	expanded: bool
) -> void:
	info_tabs.visible = expanded
	title.visible = expanded
	var width := RIGHT_WIDTH if expanded else COLLAPSED_WIDTH
	panel.custom_minimum_size.x = width
	panel.offset_left = -width
	panel.offset_right = 0.0
	panel.add_theme_stylebox_override("panel", _rail_style(expanded, true))
	toggle.text = ">" if expanded else "<"
	toggle.tooltip_text = "收起牌局信息" if expanded else "展开历史、聊天与计分榜"


static func _rail_style(expanded: bool, align_right: bool) -> StyleBoxFlat:
	if not expanded:
		var empty := StyleBoxFlat.new()
		empty.bg_color = Color(0, 0, 0, 0)
		empty.set_border_width_all(0)
		empty.content_margin_left = 0.0
		empty.content_margin_right = 0.0
		empty.content_margin_top = 0.0
		empty.content_margin_bottom = 0.0
		return empty
	var style := UiTheme.panel_style(Color(1.0, 0.965, 0.95, 0.9), UiTheme.TABLE_LINE, 0)
	var corner := 14
	if align_right:
		style.corner_radius_top_left = corner
		style.corner_radius_bottom_left = corner
	else:
		style.corner_radius_top_right = corner
		style.corner_radius_bottom_right = corner
	style.shadow_color = Color(0.34, 0.16, 0.16, 0.18)
	style.shadow_size = 16
	style.shadow_offset = Vector2(-4 if align_right else 4, 4)
	return style


static func set_counter_expanded(
	grid: GridContainer,
	subtitle: Label,
	toggle: Button,
	expanded: bool
) -> void:
	grid.visible = expanded
	subtitle.visible = expanded
	toggle.text = "▾" if expanded else "▸"
	toggle.tooltip_text = "收起记牌器" if expanded else "展开记牌器"
