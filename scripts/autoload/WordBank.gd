# WordBank.gd — Loads, validates, and queries Akeanon word data.
extends Node

var words: Dictionary = {}  # Stable word ID -> normalized word record.
var _form_index: Dictionary = {}  # lowercase akeanon form -> first word ID with that form.
var _symbol_regex: RegEx = RegEx.create_from_string("[^\\p{L}\\s/-]")  # see clean_form()

## Minimum size dynamic quizzes / phrase banks are padded up to.
const MIN_POOL_SIZE: int = 6

func _ready() -> void:
	_load()

## Load word_bank.json defensively. Invalid records are skipped so one bad
## entry cannot prevent the rest of the vocabulary from loading.
func _load() -> void:
	words.clear()
	_form_index.clear()
	var path := "res://data/word_bank.json"
	if not FileAccess.file_exists(path):
		push_error("WordBank: missing file %s" % path)
		return

	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("WordBank: could not open %s" % path)
		return

	var json := JSON.new()
	var error := json.parse(file.get_as_text())
	file.close()
	if error != OK:
		push_error("WordBank: invalid JSON in %s: %s" % [path, json.get_error_message()])
		return

	var payload = json.get_data()
	if not payload is Dictionary or not payload.get("words", null) is Array:
		push_error("WordBank: expected root object with a 'words' array.")
		return

	for index in range(payload["words"].size()):
		var record = payload["words"][index]
		if not record is Dictionary:
			push_warning("WordBank: skipping non-object word at index %d." % index)
			continue

		var word_id := str(record.get("id", "")).strip_edges()
		var akeanon := str(record.get("akeanon", "")).strip_edges()
		if word_id.is_empty() or akeanon.is_empty():
			push_warning("WordBank: skipping word at index %d; id and akeanon are required." % index)
			continue
		if words.has(word_id):
			push_error("WordBank: duplicate word ID '%s'; keeping first record." % word_id)
			continue

		# A meaning of "?" is a note that nobody knows it yet. Left out so players
		# never see it; filling in the gloss brings the word back.
		if str(record.get("gloss", "")).replace("(", "").replace(")", "").strip_edges() == "?":
			push_warning("WordBank: skipping '%s' (%s) until it has a meaning." % [akeanon, word_id])
			continue

		var normalized: Dictionary = record.duplicate(true)
		normalized["id"] = word_id
		normalized["akeanon"] = akeanon
		normalized["category"] = _normalize_category(str(record.get("category", "")))
		normalized["area"] = str(record.get("area", "all")).strip_edges()
		normalized["gloss"] = str(record.get("gloss", "")).strip_edges()
		normalized["verified"] = bool(record.get("verified", false))
		normalized["source"] = str(record.get("source", "")).strip_edges()
		words[word_id] = normalized
		var form_key := akeanon.to_lower()
		if not _form_index.has(form_key):
			_form_index[form_key] = word_id

	if words.is_empty():
		push_error("WordBank: no valid word records loaded from %s." % path)
	_index_alternate_forms()

## Second pass, so exact spellings always win: lets a marked word in dialogue
## find its entry when the line spells it a little differently from the bank.
## Each spelling of "adto/agto", accent-free and hyphen-free versions
## ("sabát" -> sabat, "tan-awa" -> tanawa), and the single words of a phrase
## entry ("uwat", "kaso" -> "uwat kaso") are indexed when nothing else uses them.
func _index_alternate_forms() -> void:
	for word_id: String in words:
		var akeanon: String = words[word_id]["akeanon"].to_lower()
		var forms: Array = []
		for part: String in akeanon.split("/", false):
			part = part.strip_edges()
			forms.append(part)
			if part.contains(" "):
				for token: String in part.split(" ", false):
					if token.length() >= 2:
						forms.append(token)
		for form: String in forms:
			for key: String in [form, plain_form(form)]:
				if not key.is_empty() and not _form_index.has(key):
					_form_index[key] = word_id

## Lower case, accents and hyphens removed: the loose key alternate lookups use.
static func plain_form(form: String) -> String:
	var out := form.strip_edges().to_lower().replace("-", "")
	for pair: Array in [["á", "a"], ["à", "a"], ["â", "a"], ["é", "e"], ["è", "e"], ["ê", "e"],
			["í", "i"], ["ì", "i"], ["î", "i"], ["ó", "o"], ["ò", "o"], ["ô", "o"],
			["ú", "u"], ["ù", "u"], ["û", "u"]]:
		out = out.replace(pair[0], pair[1])
	return out

## A word with two classes ("Noun (n) / Verb (v)") keeps both: "noun / verb".
const CATEGORY_SEPARATOR := " / "

## Every class a word belongs to, e.g. ["noun", "verb"].
func categories_of(word_data: Dictionary) -> Array:
	return str(word_data.get("category", "uncategorized")).split(CATEGORY_SEPARATOR, false)

func _normalize_category(raw_category: String) -> String:
	var parts: Array = []
	for part: String in raw_category.split("/", false):
		var normalized := _normalize_one_category(part)
		if normalized not in parts:
			parts.append(normalized)
	return CATEGORY_SEPARATOR.join(parts) if not parts.is_empty() else "uncategorized"

## Converts abbreviated and expanded part-of-speech labels to stable filter values.
func _normalize_one_category(raw_category: String) -> String:
	# "conj." and "Conjunction (conj.)" are one category: drop the dot first.
	var category := raw_category.strip_edges().to_lower().trim_suffix(".")
	if category.is_empty():
		return "uncategorized"
	if category.contains("proper noun"):
		return "proper noun"
	if category.contains("pronoun") or category == "pro":
		return "pronoun"
	if category.contains("noun") or category == "n":
		return "noun"
	# Before "verb": "adverb" contains it.
	if category.contains("adverb") or category == "adv":
		return "adverb"
	if category.contains("verb") or category == "v":
		return "verb"
	if category.contains("marker") or category in ["tm", "am", "mk"]:
		return "marker"
	# Word classes from de la Cruz & Zorc's Aklanon dictionary (dem, intj, Dp).
	if category.contains("demonstrative") or category == "dem":
		return "demonstrative"
	if category.contains("interjection") or category == "intj":
		return "interjection"
	if category.contains("particle") or category == "part":
		return "particle"
	if category.contains("preposition") or category == "prep":
		return "preposition"
	if category.contains("question") or category == "q":
		return "question word"
	if category.contains("adjective") or category == "adj":
		return "adjective"
	if category.contains("conjunction") or category == "conj":
		return "conjunction"
	if category.contains("negative") or category == "neg":
		return "negative"
	return category

func get_word(id: String) -> Dictionary:
	return words.get(id, {})

## False for words marked `"practice": false` in word_bank.json: expressions and
## fillers ("ho", "haron ahh", "abaw") the player meets in dialogue and the
## dictionary but that quizzes and minigames never ask about.
func is_practice_word(id: String) -> bool:
	return bool(words.get(id, {}).get("practice", true))

## `ids` without the words quizzes and minigames skip (see is_practice_word).
func practice_words(ids: Array) -> Array:
	return ids.filter(func(id): return is_practice_word(str(id)))

## Reverse lookup: akeanon surface form (case-insensitive) -> word ID, or "".
## Duplicate forms resolve to the first record loaded.
func find_id_by_form(form: String) -> String:
	var exact: String = _form_index.get(form.strip_edges().to_lower(), "")
	return exact if not exact.is_empty() else _form_index.get(plain_form(form), "")

## Every different meaning of a spelling, joined. A word like "akeanon" has
## separate entries for each sense, and a dialogue line doesn't say which it means.
func glosses_for_form(form: String) -> String:
	var key := form.strip_edges().to_lower()
	var glosses: PackedStringArray = []
	for word: Dictionary in words.values():
		if word["akeanon"].to_lower() == key and not glosses.has(word["gloss"]):
			glosses.append(word["gloss"])
	if glosses.is_empty():
		# An alternate spelling (see _index_alternate_forms): its entry's meaning.
		return str(get_word(find_id_by_form(form)).get("gloss", ""))
	return "; ".join(glosses)

## Pads `pool` (word IDs) up to `min_size` with words the player already knows
## (present in GameState.word_exposures), lowest mastery first. Returns a new
## array; the input is untouched. Padding skips words whose gloss duplicates one
## already in the pool (avoids two "correct" options). `require_gloss` also
## skips blank-gloss words -- use for gloss-displaying quizzes. If the player
## knows too few words the result stays under `min_size`.
func top_up_pool(pool: Array, min_size: int = MIN_POOL_SIZE, require_gloss: bool = false) -> Array:
	var result: Array = pool.duplicate()
	if result.size() >= min_size:
		return result

	var taken: Dictionary = {}  # gloss keys already represented
	for id in result:
		var key := _gloss_key(str(id))
		if not key.is_empty():
			taken[key] = true

	var candidates: Array = []
	for id in GameState.word_exposures.keys():
		var word_id := str(id)
		if not words.has(word_id) or result.has(word_id) or not is_practice_word(word_id):
			continue
		var key := _gloss_key(word_id)
		if key.is_empty():
			if require_gloss:
				continue
		elif taken.has(key):
			continue
		candidates.append(word_id)

	while result.size() < min_size and not candidates.is_empty():
		var pick := get_weighted_review_word(candidates)
		if pick.is_empty():
			break
		result.append(pick)
		candidates.erase(pick)
		var pick_key := _gloss_key(pick)
		if not pick_key.is_empty():
			candidates = candidates.filter(func(c): return _gloss_key(str(c)) != pick_key)
	return result

## Up to `count` known single-token akeanon forms (mastery-weighted) not in
## `exclude` (case-insensitive). Phrase-builder distractor source.
func pick_known_akeanon(exclude: Array, count: int) -> Array:
	var skip: Dictionary = {}
	for s in exclude:
		skip[str(s).strip_edges().to_lower()] = true

	var candidates: Array = []
	for id in GameState.word_exposures.keys():
		var record: Dictionary = get_word(str(id))
		if record.is_empty() or not is_practice_word(str(id)):
			continue
		var form: String = record["akeanon"]
		if form.contains(" ") or skip.has(form.to_lower()):
			continue
		candidates.append(str(id))

	var out: Array = []
	while out.size() < count and not candidates.is_empty():
		var pick := get_weighted_review_word(candidates)
		if pick.is_empty():
			break
		candidates.erase(pick)
		var pick_form: String = words[pick]["akeanon"]
		if skip.has(pick_form.to_lower()):
			continue   # same surface form as an earlier pick under another id
		skip[pick_form.to_lower()] = true
		out.append(pick_form)
	return out

func _gloss_key(word_id: String) -> String:
	return str(words.get(word_id, {}).get("gloss", "")).strip_edges().to_lower()

## Akeanon form without stray symbols ("ginhabi (?)" -> "ginhabi"). Keeps letters,
## spaces, hyphens and the / between alternate spellings.
func clean_form(form: String) -> String:
	return _symbol_regex.sub(form, "", true).strip_edges()

## The spelling a letter-grid minigame uses. "adto/agto" means either: one is
## picked per word per in-game day, so it stays the same across a whole puzzle.
func puzzle_word(word_id: String) -> String:
	var forms: PackedStringArray = clean_form(str(get_word(word_id).get("akeanon", ""))).split("/", false)
	if forms.is_empty():
		return ""
	return forms[hash(word_id + str(GameState.date_unix)) % forms.size()].strip_edges()

## Letters puzzle_word() contributes to a grid: A-Z only, hyphens and spaces
## dropped, Ñ -> N. "" when it can't be played: other letters or no gloss to use
## as a clue.
func puzzle_letters(word_id: String) -> String:
	if _gloss_key(word_id).is_empty():
		return ""
	var letters: String = puzzle_word(word_id).to_upper().replace("-", "").replace(" ", "").replace("Ñ", "N")
	for i in range(letters.length()):
		var code: int = letters.unicode_at(i)
		if code < 65 or code > 90:
			return ""
	return letters

## Known words (GameState.word_exposures) playable in a letter-grid minigame,
## lowest mastery first and shuffled within each mastery score, so callers that
## take from the front prioritize the words with the fewest points. Words
## spelling the same letters as an earlier one are dropped.
func get_known_puzzle_words(min_length: int, max_length: int) -> Array:
	var ids: Array = GameState.word_exposures.keys()
	ids.shuffle()
	# Mastery has no cap, so sort rather than loop over every score. Each word
	# carries its shuffle position so ties keep the random order.
	var order: Array = []
	for i in ids.size():
		order.append([GameState.get_mastery(str(ids[i])), i, str(ids[i])])
	order.sort()
	var result: Array = []
	var seen: Dictionary = {}
	for entry: Array in order:
		var id: String = entry[2]
		if not is_practice_word(id):
			continue
		var letters := puzzle_letters(id)
		if letters.length() < min_length or letters.length() > max_length or seen.has(letters):
			continue
		seen[letters] = true
		result.append(id)
	return result

## This in-game day's word: a random word the player hasn't met, kept for the
## whole day (GameState.wotd_date/wotd_id) even after reading it makes it known.
## Once every word is known, falls back to a weak known word.
func get_word_of_the_day() -> String:
	if GameState.wotd_date == GameState.daily_date() and words.has(GameState.wotd_id):
		return GameState.wotd_id
	var unknown: Array = get_unknown_word_ids()
	GameState.wotd_date = GameState.daily_date()
	GameState.wotd_id = unknown.pick_random() if not unknown.is_empty() \
			else get_weighted_review_word(words.keys())
	return GameState.wotd_id

## Words with a meaning to show that the player has not met yet.
func get_unknown_word_ids() -> Array:
	return words.keys().filter(func(id):
		return not GameState.is_in_dictionary(id) and not _gloss_key(id).is_empty())

func get_words_for_area(area: String) -> Array:
	return words.values().filter(
		func(w): return w.get("area", "all") == area or w.get("area", "all") == "all"
	)

## Select a valid candidate; weight rises as the player's mastery score falls
## (GameState.word_mastery). Unseen/unpracticed words (mastery 0) weigh most.
func get_weighted_review_word(candidate_ids: Array) -> String:
	var weights: Dictionary = {}
	# Expressions are never the word a minigame asks about, unless a caller
	# passed nothing else (then the round still runs).
	var practice: Array = practice_words(candidate_ids)
	if not practice.is_empty():
		candidate_ids = practice
	for candidate in candidate_ids:
		var word_id := str(candidate)
		if word_id.is_empty() or not words.has(word_id) or weights.has(word_id):
			continue
		weights[word_id] = maxi(1, GameState.MASTERY_MAX - GameState.get_mastery(word_id))
	if weights.is_empty():
		return ""
	return _weighted_pick(weights)

func _weighted_pick(weights: Dictionary) -> String:
	var total := 0
	for weight in weights.values():
		total += int(weight)
	if total <= 0:
		return ""
	var roll := randi() % total
	var cursor := 0
	for word_id in weights.keys():
		cursor += int(weights[word_id])
		if roll < cursor:
			return str(word_id)
	return str(weights.keys()[0])
