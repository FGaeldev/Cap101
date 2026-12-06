# study.gd -- the Akeanon pre-test / post-test and the results form (v1.2, G2;
# panel recommendation 5: a way to get feedback from players).
#
# * Pre-test: offered once on a new game, before Chapter 1 (name_entry.gd).
#   Skippable.
# * Post-test: the same items, offered when Chapter 4 ends (Game.gd), and from
#   Settings afterwards if the player chose "Later".
# * Play time: GameState.play_seconds counts while the game runs unpaused
#   (Game.gd). Its value when Chapter 4 ends is the time taken to finish the story.
# * Sending: a prefilled Google Form opens in the browser and the player taps
#   Submit there (no internet code in the game). The form's address and field ids
#   are in data/study_form.json. No name is sent, only a random player code.
#
# State lives in GameState.study (saved with the game):
#   code             random player code, e.g. "AQ-7K3P9X"
#   pre / post       {"score": int, "total": int, "answers": {item_id: 1 or 0}, "at": unix}
#   pre_skipped      true if the player skipped the pre-test
#   timed_from_start true for games started on a build with the play timer
#   story_seconds    play_seconds when Chapter 4 ended
#   sent_at          unix time the form was last opened
extends RefCounted

const ITEMS_PATH := "res://data/skill_test.json"
const FORM_PATH := "res://data/study_form.json"
## No 0/O, 1/I/L: the code is read off a screen and typed by people.
const CODE_CHARS := "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
const CODE_LENGTH := 6
const STORY_FLAG := "chapter4_complete"


## The test items, as written in skill_test.json (first choice = the answer).
static func items() -> Array:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(ITEMS_PATH))
	if parsed is Dictionary and parsed.get("items") is Array:
		return parsed["items"]
	push_error("study: %s is missing or malformed" % ITEMS_PATH)
	return []


static func form() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(FORM_PATH))
	return parsed if parsed is Dictionary else {}


## Test offers pop up by themselves only for players: automated test runs
## (--save-dir) play through Chapter 4 and would stop at the offer.
static func offers_enabled() -> bool:
	return GameState.save_dir == "user://"


## The player's code, made on first use.
static func code() -> String:
	if str(GameState.study.get("code", "")).is_empty():
		var c := "AQ-"
		for i in CODE_LENGTH:
			c += CODE_CHARS[randi() % CODE_CHARS.length()]
		GameState.study["code"] = c
	return str(GameState.study["code"])


## Called on a new game (GameState.reset_game_state): the play timer starts at 0
## here, so the story time is complete.
static func start_new_game() -> void:
	GameState.study = {"timed_from_start": true}
	GameState.play_seconds = 0.0
	code()


static func has_result(kind: String) -> bool:
	return GameState.study.get(kind) is Dictionary


## Saves a finished test. answers: item_id -> true if right.
static func record(kind: String, answers: Dictionary) -> Dictionary:
	var marks := {}
	var score := 0
	for id: String in answers:
		marks[id] = 1 if answers[id] else 0
		score += marks[id]
	var result := {"score": score, "total": answers.size(), "answers": marks,
		"at": int(Time.get_unix_time_from_system())}
	GameState.study[kind] = result
	if kind == "pre":
		GameState.study.erase("pre_skipped")
	code()
	GameState.save_game()
	return result


static func skip_pre() -> void:
	GameState.study["pre_skipped"] = true
	code()
	GameState.save_game()


## The post-test can be taken once the story is finished, once.
static func can_take_post() -> bool:
	return GameState.get_flag(STORY_FLAG) and not has_result("post")


## Chapter 4 just ended: keep the time it took (once).
static func mark_story_finished() -> void:
	if not GameState.study.has("story_seconds"):
		GameState.study["story_seconds"] = GameState.play_seconds


## "9/15", or "" when not taken.
static func score_text(kind: String) -> String:
	var r: Variant = GameState.study.get(kind)
	return "%d/%d" % [int(r["score"]), int(r["total"])] if r is Dictionary else ""


## "t01:1 t02:0 ...", item order, for item analysis in the form's sheet.
static func answers_text(kind: String) -> String:
	var r: Variant = GameState.study.get(kind)
	if not r is Dictionary:
		return ""
	var parts: PackedStringArray = []
	var marks: Dictionary = r.get("answers", {})
	var ids: Array = marks.keys()
	ids.sort()
	for id: String in ids:
		parts.append("%s:%d" % [id, int(marks[id])])
	return " ".join(parts)


## Minutes to finish the story, or -1 if not finished / not timed from the start.
static func story_minutes() -> int:
	if not GameState.study.get("timed_from_start", false) or not GameState.study.has("story_seconds"):
		return -1
	return int(round(float(GameState.study["story_seconds"]) / 60.0))


static func play_minutes() -> int:
	return int(round(GameState.play_seconds / 60.0))


## "1 h 23 min" / "45 min".
static func duration_text(minutes: int) -> String:
	if minutes < 0:
		return "—"
	return "%d h %d min" % [minutes / 60, minutes % 60] if minutes >= 60 else "%d min" % minutes


static func words_learned() -> int:
	return GameState.word_exposures.size()


## What gets sent, field key -> value (also shown on screen before sending).
static func results() -> Dictionary:
	var story := story_minutes()
	return {
		"code": code(),
		"version": GameState.game_version(),
		"pre_score": score_text("pre") if has_result("pre") else ("skipped" if GameState.study.get("pre_skipped", false) else ""),
		"post_score": score_text("post"),
		"pre_answers": answers_text("pre"),
		"post_answers": answers_text("post"),
		"story_minutes": str(story) if story >= 0 else "",
		"play_minutes": str(play_minutes()),
		"words": str(words_learned()),
	}


## The prefilled form address, or "" if data/study_form.json isn't filled in yet.
static func form_url() -> String:
	var f := form()
	var base: String = str(f.get("url", ""))
	var fields: Dictionary = f.get("fields", {})
	if base.is_empty():
		return ""
	var query: PackedStringArray = ["usp=pp_url"]
	var values := results()
	for key: String in values:
		var entry: String = str(fields.get(key, ""))
		if entry.is_empty() or str(values[key]).is_empty():
			continue
		query.append("%s=%s" % [entry, str(values[key]).uri_encode()])
	return "%s%s%s" % [base, "&" if base.contains("?") else "?", "&".join(query)]


## Opens the form in the browser. False if it isn't set up.
static func open_form() -> bool:
	var url := form_url()
	if url.is_empty():
		return false
	OS.shell_open(url)
	GameState.study["sent_at"] = int(Time.get_unix_time_from_system())
	GameState.save_game()
	return true
