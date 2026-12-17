class_name SettingsDrawer extends Control

@onready var show_shortcut_info_button: Button = %ShowShortcutInfoButton
@onready var show_priorities: CheckBox = %ShowPriorities
@onready var show_priority_tool: CheckBox = %ShowPriorityTool
@onready var show_performance_info: CheckBox = %ShowPerformanceInfo
@onready var performance_info_label: Label = %PerformanceInfoLabel
@onready var priority_filter_container: PanelContainer = %PriorityFilterContainer
@onready var priority_filter_label: Label = %PriorityFilterLabel
@onready var priority_filter: HScrollBar = %PriorityFilter
@onready var open_user_folder_button: Button = %OpenUserFolderButton
@onready var open_file_location_button: Button = %OpenFileLocationButton
@onready var toggle_drawer: Button = %ToggleDrawer
@onready var background: Panel = %Background
@onready var tween_show_hide: TweenShowHide = %TweenShowHide
@onready var scroll: ScrollContainer = %Scroll

@export var priority_filter_text: Array[String]
@export var icon_hidden: CompressedTexture2D
@export var icon_shown: CompressedTexture2D

var checkboxes: Array[CheckBox] = []


func _ready() -> void:
	toggle_drawer.set_pressed_no_signal(true)
	_on_toggle_drawer_toggled(true)
	scroll.get_v_scroll_bar().custom_minimum_size = Vector2(8.0, 0.0)
	scroll.get_v_scroll_bar().mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	checkboxes = [show_priorities, show_priority_tool]


func set_performance_info_text(text: String) -> void:
	performance_info_label.text = text


func set_accent_color(c: Color) -> void:
	background.theme.get_stylebox("panel", "Panel").border_color = c
	toggle_drawer.theme.get_stylebox("disabled", "Button").border_color = c
	toggle_drawer.theme.get_stylebox("hover", "Button").border_color = c
	toggle_drawer.theme.get_stylebox("normal", "Button").border_color = c
	toggle_drawer.theme.get_stylebox("pressed", "Button").border_color = c


# If the values are the same, the signal doesn't get sent
# Set the visual value and emit signal manually
func update_data(settings: SettingsStates) -> void:
	show_priorities.set_pressed_no_signal(settings.checkbox_data[Enums.Checkbox.SHOW_PRIORITIES])
	show_priorities.toggled.emit.call_deferred(settings.checkbox_data[Enums.Checkbox.SHOW_PRIORITIES])
	show_priority_tool.set_pressed_no_signal(settings.checkbox_data[Enums.Checkbox.SHOW_PRIORITY_TOOL])
	show_priority_tool.toggled.emit.call_deferred(settings.checkbox_data[Enums.Checkbox.SHOW_PRIORITY_TOOL])
	priority_filter.set_value_no_signal(settings.priority_filter_value)
	priority_filter.value_changed.emit.call_deferred(settings.priority_filter_value)


func toggle_open_file_location_button(toggled_on: bool) -> void:
	open_file_location_button.disabled = !toggled_on


func _on_toggle_drawer_toggled(toggled_on: bool) -> void:
	tween_show_hide.toggle(toggled_on)
	if toggled_on:
		toggle_drawer.icon = icon_hidden
	else:
		toggle_drawer.icon = icon_shown


func _on_show_priorities_toggled(toggled_on: bool) -> void:
	show_priority_tool.visible = toggled_on
	priority_filter_container.visible = toggled_on


func _on_priority_filter_value_changed(value: float) -> void:
	priority_filter_label.text = ("Priority: %s" % priority_filter_text[int(value)])


func _on_show_performance_info_toggled(toggled_on: bool) -> void:
	performance_info_label.visible = toggled_on
