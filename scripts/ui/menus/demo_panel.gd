# demo_panel.gd — "Demo shortcuts" (demo build only, scripts/util/demo.gd).
#
#   Vocabulary quiz       run sheet step 6: the Review quiz from known words
#   Habi-Habi round       run sheet step 7: the Chapter 3 story loom
#   Restore demo saves    put the three prepared saves back, then the title
#                         screen (tap twice: it replaces all three slots)
#
# Both games open right where the player stands and pay out exactly as they do
# in the story (mastery, pesos), so what the panel sees is the real game.
extends "res://scripts/ui/menus/menu_panel.gd"

const Demo := preload("res://scripts/util/demo.gd")
const PageDevScript := preload("res://scripts/ui/page_dev.gd")

## Same line the Dev menu's "Habi-Habi: story loom (Ch3 colours)" opens.
const HABI_HABI := {"kind": "minigame",
	"from": {"chapter": "chapter3", "scene": "scene_2_trying_the_loom", "minigame_type": "habi_habi"}, "line": {}}

var _restore_btn: Button

func _init() -> void:
	super("Demo shortcuts")
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	content.add_child(box)

	var quiz := MenuStyle.text_button("Vocabulary quiz", MenuStyle.ICON_DICTIONARY)
	quiz.pressed.connect(_open_quiz)
	box.add_child(quiz)
	var loom := MenuStyle.text_button("Habi-Habi round", MenuStyle.ICON_ACHIEVEMENTS)
	loom.pressed.connect(_open_habi_habi)
	box.add_child(loom)
	_restore_btn = MenuStyle.text_button("Restore demo saves", MenuStyle.ICON_EXIT, "danger")
	_restore_btn.pressed.connect(_on_restore)
	box.add_child(_restore_btn)
	visibility_changed.connect(func(): _restore_btn.text = "Restore demo saves")

func _open_quiz() -> void:
	await _leave_menu()
	DialogueUI.show_review_quiz()

func _open_habi_habi() -> void:
	var line: Dictionary = PageDevScript.dev_minigame_line(HABI_HABI)
	if line.is_empty():
		return
	await _leave_menu()
	DialogueUI.show_standalone_minigame(line, func(_passed: bool): DialogueUI.hide())

func _leave_menu() -> void:
	AudioManager.play_sfx("menu_click")
	BookUI.close()
	CutsceneManager.abort()
	DialogueUI.hide()
	await get_tree().process_frame

## First tap asks, second tap restores. No save_game() on the way out: that
## would write the game in progress over the slot just restored.
func _on_restore() -> void:
	AudioManager.play_sfx("menu_click")
	if _restore_btn.text == "Restore demo saves":
		_restore_btn.text = "Tap again: replaces all 3 slots"
		return
	CutsceneManager.abort()
	TutorialManager.abort()
	BookUI.close()
	MapManager.is_transitioning = false
	Engine.time_scale = 1.0
	get_tree().paused = false
	Demo.install_saves()
	get_tree().change_scene_to_file("res://scenes/ui/MainMenu.tscn")
