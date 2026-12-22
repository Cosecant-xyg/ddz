extends RefCounted
## 侧栏折叠视图：集中管理左右抽屉的覆盖宽度、外观与折叠按钮。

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
	panel.theme_type_variation = &"TableInfoPanel" if expanded else &"TableChromePanel"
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
	panel.theme_type_variation = &"TableInfoPanel" if expanded else &"TableChromePanel"
	toggle.text = ">" if expanded else "<"
	toggle.tooltip_text = "收起牌局信息" if expanded else "展开历史、聊天与计分榜"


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
