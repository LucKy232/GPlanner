class_name ShortcutInfoRow extends VBoxContainer

@onready var shortcut_description: Label = $ShortcutDescription
@onready var key_labels: HBoxContainer = $KeyLabels


func set_description(text: String) -> void:
	shortcut_description.text = text


func add_shortcut_label(sl: ShortcutLabel) -> void:
	key_labels.add_child(sl)


func erase_shortcut_labels() -> void:
	for label in key_labels.get_children():
		label.queue_free()
