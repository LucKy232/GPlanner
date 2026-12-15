class_name ShortcutInfo extends PanelContainer

@export var shortcuts: Array[ShortcutData]		## For now - Pan always first, Cycle Zoom always 2nd - until full rebinding implemented
@export var category_vbox: Dictionary[Enums.ShortcutCategory, VBoxContainer]
@onready var scroll_container: ScrollContainer = %ScrollContainer
@onready var swap_pan_zoom: CheckBox = %SwapPanZoom
var rows: Array[ShortcutInfoRow]
var pan_events: Array[InputEvent]
var zoom_events: Array[InputEvent]


func _ready() -> void:
	scroll_container.get_v_scroll_bar().custom_minimum_size = Vector2(8.0, 0.0)
	build_all_keybinds()


func build_all_keybinds() -> void:
	pan_events = InputMap.action_get_events(shortcuts[0].action.action)
	zoom_events = InputMap.action_get_events(shortcuts[1].action.action)
	for s in shortcuts:
		var row: ShortcutInfoRow = load(GlobalScenes.shortcut_info_row).instantiate()
		category_vbox[s.category].add_child(row)
		row.set_description(s.description)
		rows.append(row)
		add_shortcut_labels_to_row(row, s.action)


func add_shortcut_labels_to_row(row: ShortcutInfoRow, action: InputEventAction) -> void:
	for event in InputMap.action_get_events(action.action):
		var key_panel: ShortcutLabel = load(GlobalScenes.shortcut_label_scene).instantiate()
		row.add_shortcut_label(key_panel)
		var event_text: String = event.as_text().split(" - ")[0]
		event_text = event_text.replace("Kp", "Num")
		event_text = event_text.replace("Subtract", "Minus")
		event_text = event_text.replace("Add", "Plus")
		event_text = event_text.replace("QuoteLeft", "`")
		key_panel.set_text(event_text)


func swap_pan_and_cycle_zoom_shortcuts(swapped: bool) -> void:
	InputMap.action_erase_events(shortcuts[0].action.action)
	InputMap.action_erase_events(shortcuts[1].action.action)
	for event in pan_events:
		InputMap.action_add_event(shortcuts[1].action.action if swapped else shortcuts[0].action.action, event)
	for event in zoom_events:
		InputMap.action_add_event(shortcuts[0].action.action if swapped else shortcuts[1].action.action, event)
	refresh_shortcut_labels_at_row(0)
	refresh_shortcut_labels_at_row(1)


func refresh_shortcut_labels_at_row(idx: int) -> void:
	if idx < 0 or idx >= rows.size():
		return
	rows[idx].erase_shortcut_labels()
	add_shortcut_labels_to_row(rows[idx], shortcuts[idx].action)


func set_swap_pan_zoom_checkbox_no_signal(toggled_on: bool) -> void:
	swap_pan_zoom.set_pressed_no_signal(toggled_on)


func get_swap_pan_zoom_value() -> bool:
	return swap_pan_zoom.button_pressed


func _on_close_button_pressed() -> void:
	visible = false


func _on_swap_pan_zoom_toggled(toggled_on: bool) -> void:
	swap_pan_and_cycle_zoom_shortcuts(toggled_on)
