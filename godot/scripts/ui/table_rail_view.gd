extends RefCounted
## 侧栏折叠视图：集中管理左右栏和记牌器的可见状态与紧凑宽度。


static func set_left_expanded(
	wrapper: HBoxContainer,
	body: VBoxContainer,
	title: Label,
	toggle: Button,
	expanded: bool
) -> void:
	body.visible = expanded
	title.visible = expanded
	wrapper.custom_minimum_size.x = 230.0 if expanded else 34.0
	toggle.text = "<" if expanded else ">"
	toggle.tooltip_text = "收起左侧工具栏" if expanded else "展开左侧工具栏"


static func set_info_expanded(
	wrapper: HBoxContainer,
	info_tabs: TabContainer,
	title: Label,
	toggle: Button,
	expanded: bool
) -> void:
	info_tabs.visible = expanded
	title.visible = expanded
	wrapper.custom_minimum_size.x = 332.0 if expanded else 34.0
	toggle.text = ">" if expanded else "<"
	toggle.tooltip_text = "收起历史记录和聊天" if expanded else "展开历史记录和聊天"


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