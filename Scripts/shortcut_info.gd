class_name ShortcutInfo extends PanelContainer

@export var shortcuts: Array[ShortcutData]
@export var category_vbox: Dictionary[Enums.ShortcutCategory, VBoxContainer]
@onready var scroll_container: ScrollContainer = %ScrollContainer


func _ready() -> void:
	scroll_container.get_v_scroll_bar().custom_minimum_size = Vector2(8.0, 0.0)
	build_all_keybinds()


func build_all_keybinds() -> void:
	for s in shortcuts:
		var row: ShortcutInfoRow = load(GlobalScenes.shortcut_info_row).instantiate()
		category_vbox[s.category].add_child(row)
		row.set_description(s.description)
		for event in InputMap.action_get_events(s.action.action):
			var key_panel: ShortcutLabel = load(GlobalScenes.shortcut_label_scene).instantiate()
			row.add_shortcut_label(key_panel)
			var event_text: String = event.as_text().split(" - ")[0]
			event_text = event_text.replace("Kp", "Num")
			event_text = event_text.replace("Subtract", "Minus")
			event_text = event_text.replace("Add", "Plus")
			event_text = event_text.replace("QuoteLeft", "`")
			key_panel.set_text(event_text)


func _on_close_button_pressed() -> void:
	visible = false
