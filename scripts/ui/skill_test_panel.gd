# skill_test_panel.gd -- the Akeanon pre-test / post-test and the results screen
# (v1.2, G2). Logic and saved state: scripts/util/study.gd.
#
# Modes (open(tree, mode)):
#   "pre"     new game, before Chapter 1: Start test / Skip
#   "post"    Chapter 4 just ended: Start test / Later
#   "results" from Settings: scores, play time, the post-test if it's due, and
#             Send results (prefilled Google Form, after a consent screen)
#
# No right/wrong is shown during a test: it would teach the answers before the
# post-test. Built in code and added to the root (like instructions_panel.gd), so
# it sits over the Book and the name entry screen. Pauses the game while open.
extends CanvasLayer

const Study := preload("res://scripts/util/study.gd")

## Emitted once, when the panel closes.
signal closed

## Above BookUI (100), ChapterCard (102) and the instructions (103).
const PANEL_LAYER: int = 104
const DIM := Color(0.0, 0.0, 0.0, 0.6)
const PANEL_WIDTH: float = 460.0
## Pause after a choice before the next question, so the press is seen.
const NEXT_DELAY: float = 0.25

var _mode: String = "results"
var _box: VBoxContainer
var _was_paused: bool = false
## The test in progress: items in this run's order, and item_id -> right?
var _run: Array = []
var _answers: Dictionary = {}
var _index: int = 0
var _test_kind: String = ""
var _busy: bool = false


## Opens the panel; await .closed on the result to wait for it.
static func open(tree: SceneTree, mode: String):
	var panel := new()
	panel._mode = mode
	tree.root.add_child(panel)
	return panel


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = PANEL_LAYER
	_was_paused = get_tree().paused
	get_tree().paused = true
	var dim := ColorRect.new()
	dim.color = DIM
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UIThemeApplier.make_panel_style(14))
	panel.custom_minimum_size = Vector2(PANEL_WIDTH, 0)
	center.add_child(panel)
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 8)
	panel.add_child(_box)
	match _mode:
		"pre", "post":
			_show_intro(_mode)
		_:
			_show_results()
	UIFx.pop_in(panel)


## Back / Esc: leaves a test (nothing is saved), otherwise closes like Skip/Later.
## Other keys stop here, so nothing behind reacts.
func _input(event: InputEvent) -> void:
	if not event is InputEventKey:
		return
	get_viewport().set_input_as_handled()
	if not event.is_action_pressed("ui_cancel") or _busy:
		return
	if not _test_kind.is_empty():
		_test_kind = ""
		if _mode == "results":
			_show_results()
		else:
			_show_intro(_mode)
	elif _mode == "pre":
		_on_skip_pre()
	else:
		_close()


func _close() -> void:
	AudioManager.play_sfx("menu_click")
	# Unpause before anyone waiting on closed changes scene.
	get_tree().paused = _was_paused
	closed.emit()
	queue_free()


# --- building blocks -------------------------------------------------------------

func _clear() -> void:
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()


func _label(text: String, size: int = UIThemeApplier.FONT_SIZE_M, color: Color = UIThemeApplier.TEXT_DEFAULT) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _title(text: String) -> Label:
	var l := _label(text, UIThemeApplier.FONT_SIZE_XXL, UIThemeApplier.TEXT_EMPHASIS)
	UIThemeApplier.apply_display_font(l)
	return l


func _button(text: String, variant: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, 32)
	UIThemeApplier.apply_button_theme(b, variant)
	b.pressed.connect(func():
		if _busy:
			return
		AudioManager.play_sfx("menu_click")
		on_press.call())
	return b


func _row(buttons: Array) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	for b: Button in buttons:
		row.add_child(b)
	return row


## "Label ........ value" line for the results.
func _stat(caption: String, value: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	var left := _label(caption, UIThemeApplier.FONT_SIZE_S)
	left.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var right := _label(value, UIThemeApplier.FONT_SIZE_S, UIThemeApplier.TEXT_EMPHASIS)
	right.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.autowrap_mode = TextServer.AUTOWRAP_OFF  # wrapping with no set width stacks one letter per line
	row.add_child(left)
	row.add_child(right)
	return row


# --- pages -----------------------------------------------------------------------

func _show_intro(kind: String) -> void:
	_clear()
	var count: int = Study.items().size()
	if kind == "pre":
		_box.add_child(_title("A quick Akeanon check"))
		_box.add_child(_label("Before the story starts, try %d short questions about Akeanon words. It's fine not to know them yet: just pick your best guess. After Chapter 4 you can take the same test again and see how much you learned." % count))
		_box.add_child(_label("Your answers stay on this phone unless you choose to send them.", UIThemeApplier.FONT_SIZE_XS, UIThemeApplier.TEXT_DISABLED))
		var start := _button("Start test", "primary", _start_test.bind("pre"))
		_box.add_child(_row([start, _button("Skip", "secondary", _on_skip_pre)]))
		start.grab_focus()
	else:
		_box.add_child(_title("You finished the story!"))
		var before := Study.score_text("pre")
		var text := "Take the same %d questions again to see how much Akeanon you learned." % count
		if not before.is_empty():
			text += " Before the story you got %s." % before
		_box.add_child(_label(text))
		_box.add_child(_label("You can also take it later from Settings.", UIThemeApplier.FONT_SIZE_XS, UIThemeApplier.TEXT_DISABLED))
		var start := _button("Start test", "primary", _start_test.bind("post"))
		_box.add_child(_row([start, _button("Later", "secondary", _close)]))
		start.grab_focus()


func _on_skip_pre() -> void:
	Study.skip_pre()
	_close()


func _start_test(kind: String) -> void:
	_test_kind = kind
	_run = Study.items().duplicate()
	_run.shuffle()
	_answers = {}
	_index = 0
	if _run.is_empty():
		_close()
		return
	_show_question()


func _show_question() -> void:
	_clear()
	var item: Dictionary = _run[_index]
	_box.add_child(_label("Question %d of %d" % [_index + 1, _run.size()], UIThemeApplier.FONT_SIZE_XS, UIThemeApplier.TEXT_DISABLED))
	var progress := ProgressBar.new()
	progress.show_percentage = false
	progress.custom_minimum_size = Vector2(0, 6)
	progress.max_value = _run.size()
	progress.value = _index
	_box.add_child(progress)
	_box.add_child(_label(str(item.get("prompt", "")), UIThemeApplier.FONT_SIZE_XL, UIThemeApplier.TEXT_EMPHASIS))
	var choices: Array = item.get("choices", []).duplicate()
	var answer: String = str(choices[0]) if not choices.is_empty() else ""
	choices.shuffle()
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	var first: Button = null
	for choice in choices:
		var b := _button(str(choice), "secondary", _on_choice.bind(str(item.get("id", "")), str(choice) == answer))
		b.custom_minimum_size = Vector2(0, 36)
		grid.add_child(b)
		if first == null:
			first = b
	_box.add_child(grid)
	first.grab_focus()


func _on_choice(item_id: String, right: bool) -> void:
	_answers[item_id] = right
	_busy = true
	UIFx.bump(get_viewport().gui_get_focus_owner() if get_viewport().gui_get_focus_owner() else _box, 1.05)
	await get_tree().create_timer(NEXT_DELAY, true, false, true).timeout
	_busy = false
	if _test_kind.is_empty():
		return  # left the test meanwhile
	_index += 1
	if _index < _run.size():
		_show_question()
		return
	var kind := _test_kind
	_test_kind = ""
	var result := Study.record(kind, _answers)
	_show_done(kind, result)


func _show_done(kind: String, result: Dictionary) -> void:
	_clear()
	var got := "%d of %d" % [int(result["score"]), int(result["total"])]
	if kind == "pre":
		_box.add_child(_title("Salamat!"))
		_box.add_child(_label("You got %s. You'll meet these words in the story. See how many you know after Chapter 4!" % got))
		var go := _button("Start the story", "primary", _close)
		_box.add_child(go)
		go.grab_focus()
		return
	_box.add_child(_title("Well done!"))
	var before := Study.score_text("pre")
	if before.is_empty():
		_box.add_child(_label("You got %s." % got))
	else:
		_box.add_child(_label("Before the story: %s.   Now: %s." % [before, Study.score_text("post")]))
	UIFx.confetti(get_viewport().get_visible_rect().size / 2.0)
	_add_stats()
	_add_send_buttons()


## Scores and play time, from Settings.
func _show_results() -> void:
	_clear()
	_box.add_child(_title("Akeanon test & results"))
	_add_stats()
	if Study.can_take_post():
		_box.add_child(_button("Take the after-story test", "primary", _start_test.bind("post")))
	elif not GameState.get_flag(Study.STORY_FLAG):
		_box.add_child(_label("Finish Chapter 4 to take the after-story test.", UIThemeApplier.FONT_SIZE_XS, UIThemeApplier.TEXT_DISABLED))
	_add_send_buttons()


func _add_stats() -> void:
	var r := Study.results()
	_box.add_child(UIThemeApplier.make_divider())
	_box.add_child(_stat("Player code", r["code"]))
	var pre: String = r["pre_score"]
	_box.add_child(_stat("Before the story", pre if not pre.is_empty() else "not taken"))
	_box.add_child(_stat("After the story", r["post_score"] if not str(r["post_score"]).is_empty() else "not yet"))
	var story := Study.story_minutes()
	if story >= 0:
		_box.add_child(_stat("Time to finish the story", Study.duration_text(story)))
	_box.add_child(_stat("Time played", Study.duration_text(Study.play_minutes())))
	_box.add_child(_stat("Words found", r["words"]))
	_box.add_child(UIThemeApplier.make_divider())


func _add_send_buttons() -> void:
	var send := _button("Send results & feedback", "primary", _show_consent)
	_box.add_child(_row([send, _button("Done", "secondary", _close)]))
	send.grab_focus()


func _show_consent() -> void:
	_clear()
	_box.add_child(_title("Send your results?"))
	if Study.form_url().is_empty():
		_box.add_child(_label("The results form isn't set up in this version of the game. If the study team asks, show them your player code and the results on the last screen."))
		var back := _button("Back", "secondary", _back_from_consent)
		_box.add_child(back)
		back.grab_focus()
		return
	_box.add_child(_label("This opens a Google Form in your browser with your player code (%s), your test scores and answers, your play time and how many words you found. Your name is not sent." % Study.code()))
	_box.add_child(_label("You'll see everything before you tap Submit, and you can write your own feedback there too. You need to be online.", UIThemeApplier.FONT_SIZE_S))
	var open := _button("Open the form", "primary", _on_open_form)
	_box.add_child(_row([open, _button("Back", "secondary", _back_from_consent)]))
	open.grab_focus()


func _back_from_consent() -> void:
	if _mode == "results":
		_show_results()
	else:
		_clear()
		_box.add_child(_title("Your results"))
		_add_stats()
		_add_send_buttons()


func _on_open_form() -> void:
	Study.open_form()
	_clear()
	_box.add_child(_title("Salamat!"))
	_box.add_child(_label("The form opened in your browser. Tap Submit there to send it."))
	var done := _button("Done", "primary", _close)
	_box.add_child(done)
	done.grab_focus()
