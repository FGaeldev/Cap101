extends SceneTree
# Turns the auto-player's end-of-segment saves into the demo build's three
# prepared saves (res://demo/saves/save_N.dat). Run with --path <project>.
#   -- --src=<dir with seg_2a/ seg_3/ seg_4/> --name=<player name>

const OUT_DIR := "res://demo/saves/"
const TRIP_FLAGS := [
	"chapter2_with_rose", "chapter2_left_house", "chapter2_left_home", "chapter2_at_park",
	"chapter2_at_market", "chapter2_from_market", "chapter2_leaving_market",
	"chapter2_walking_home", "chapter2_mass_trip", "chapter2_mass_cathedral",
	"chapter2_at_bakhawan", "chapter2_going_bakhawan", "chapter3_going_haboean", "chapter3_at_haboean",
	"chapter4_going_bakhawan", "chapter4_at_bakhawan", "lessons_missed",
]
const HIDDEN_WORDS := ["w169"]

var src := ""
var player_name := "Juan"

func _initialize() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--src="):
			src = a.substr(6)
		elif a.begins_with("--name="):
			player_name = a.substr(7)
	var areas := _word_areas()
	var s2a: Dictionary = _read(src.path_join("seg_2a/save_1.dat"))
	var s3: Dictionary = _read(src.path_join("seg_3/save_1.dat"))
	var s4: Dictionary = _read(src.path_join("seg_4/save_1.dat"))
	if s2a.is_empty() and not s3.is_empty():
		s2a = _chapter2_from(s3)
	if s2a.is_empty() or s3.is_empty() or s4.is_empty():
		push_error("missing a segment save")
		quit(1)
		return
	var ch1: Array = []
	for id: String in areas:
		if areas[id] == "chapter1":
			ch1.append(id)

	# Slot 1: Chapter 2, after Rose's town tour, at home in the morning.
	var d1 := s2a.duplicate(true)
	_words(d1, [ch1, s2a["word_exposures"].keys()], areas, 3)
	_place(d1, "res://scenes/world/chapter2/pastrana_outdoors.tscn", 10.0)
	# Slot 2: Chapter 3 done, at the Haboean gallery (Manang Loleng's loom).
	var d2 := s3.duplicate(true)
	_words(d2, [ch1, s2a["word_exposures"].keys(), s3["word_exposures"].keys()], areas, 5)
	_place(d2, "res://scenes/world/haboean/haboean_gallery.tscn", 10.0)
	# Slot 3 (the one played): all four chapters done, Kalibo Public Market, 9 AM.
	var d3 := s4.duplicate(true)
	_words(d3, [ch1, s2a["word_exposures"].keys(), s3["word_exposures"].keys(), s4["word_exposures"].keys()], areas, 7)
	_place(d3, "res://scenes/world/market/market_outdoors.tscn", 9.0)
	d3["pesos"] = maxi(int(d3["pesos"]), 120)
	# One side errand in progress, so the quest list shows all three sections.
	d3["flags"]["side_qs012_accepted"] = true
	# Earlier chapters' progress the Chapter 4 segment forced instead of playing.
	for k in ["ch3_loom_passed", "ch3_bookmark_to_jonabel", "area_banner_haboean_seen", "area_banner_haboean_cafe_seen"]:
		d3["flags"][k] = true
	for q in s3["completed_quests"]:
		if not q in d3["completed_quests"]:
			d3["completed_quests"].append(q)
		d3["flags"]["quest_%s_done" % q.substr(1)] = true

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var i := 1
	for d: Dictionary in [d1, d2, d3]:
		var f := FileAccess.open(OUT_DIR.path_join("save_%d.dat" % i), FileAccess.WRITE)
		f.store_var(d)
		f.close()
		print("slot %d: %s  words=%d  mastery=%d  quests=%d" % [i, d["current_level_path"].get_file(),
				d["word_exposures"].size(), d["word_mastery"].values().reduce(func(a, b): return a + b, 0),
				d["completed_quests"].size()])
		i += 1
	quit()

## Chapter 2 finished, Chapter 3 not started: the Chapter 3 save minus its
## Chapter 3 flags, quests (q024 on) and words.
func _chapter2_from(s3: Dictionary) -> Dictionary:
	var d := s3.duplicate(true)
	for k: String in d["flags"].keys():
		if k.contains("chapter3") or k.contains("haboean") or k.contains("habuean") or k.contains("ch3_") \
				or k in ["wove_first_row", "got_pina_bookmark", "story_done_ch3_loleng", "chapter_card_chapter3_seen"] \
				or k.begins_with("quest_014") or k.begins_with("quest_024") or k.begins_with("quest_006") \
				or k.begins_with("quest_007") or k.begins_with("quest_008") or k.begins_with("quest_026") \
				or k.begins_with("kalibo_goal_l"):
			d["flags"].erase(k)
	d["completed_quests"] = d["completed_quests"].filter(func(q): return not q in ["q014", "q024", "q006", "q007", "q008", "q026"])
	# Level 1 goals not met yet (the auto-player's setup forced these counts).
	d["reviews_done"] = 1
	d["reviews_passed"] = 1
	d["activity_wins"] = 0
	var areas := _word_areas()
	for id: String in d["word_exposures"].keys():
		if areas.get(id, "") == "chapter3":
			d["word_exposures"].erase(id)
	return d

func _read(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_var() if f else {}

func _word_areas() -> Dictionary:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/word_bank.json"))
	var out := {}
	for w: Dictionary in data["words"]:
		out[w["id"]] = str(w.get("area", ""))
	return out

## Every word from these lists (Chapters 1-4 only) is in the dictionary, with a
## steady mastery of 1..top (fixed per word, so rebuilding gives the same save).
func _words(d: Dictionary, lists: Array, areas: Dictionary, top: int) -> void:
	for list: Array in lists:
		for id: String in list:
			if id in HIDDEN_WORDS or not areas.has(id) or not areas[id] in ["chapter1", "chapter2", "chapter3", "chapter4", ""]:
				continue
			d["word_exposures"][id] = maxi(int(d["word_exposures"].get(id, 0)), 1 + absi(id.hash()) % 3)
			d["word_mastery"][id] = maxi(int(d["word_mastery"].get(id, 0)), 1 + absi(id.hash()) % top)

## Standing in a level at an hour, no trip with Rose, goal or missed lesson
## left over from the auto-player.
func _place(d: Dictionary, level: String, hour: float) -> void:
	d["player_name"] = player_name
	d["current_level_path"] = level
	d["exit_spot"] = {}
	d["time_of_day"] = hour
	d["objective"] = {}
	d["missed_lessons"] = {}
	for k in TRIP_FLAGS:
		d["flags"].erase(k)
