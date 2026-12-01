# demo.gd — the final-defense demo build (export preset "AkeanQuest Demo",
# feature tag "demo"; "--demo" after "--" does the same on desktop).
#
# The demo build is the normal game plus what the live demo run sheet needs
# (per-member defense reviewers, slide 8):
#   - three prepared saves, one per chapter (2, 3, 4); slot 3 stands in the
#     Kalibo Public Market with quests in all three lists. They are copied into
#     the slots on the first launch and again from the pause menu's
#     "Demo shortcuts" (Restore demo saves), so every rehearsal starts the same.
#   - "Demo shortcuts" also opens a vocabulary quiz and a Habi-Habi round
#     wherever the player stands (run sheet steps 6 and 7).
# Everything else is the full game, unchanged (an NPC's Review still rolls a
# quiz or a mini-game). Dev mode works as in the full game (off on install, Settings switch): turn it
# on only when the panel asks for something outside the run sheet, then use
# Restore demo saves, since Dev warps save over the slot in play.
#
# Its own Android package ("AkeanQuest Demo"), so it installs beside the normal
# game and can never overwrite a player's saves.
extends RefCounted

## Prepared saves, bundled by the demo export preset's include filter.
## Hardcoded: DirAccess lists nothing inside an Android PCK.
const SAVES := {
	1: "res://demo/saves/save_1.dat",
	2: "res://demo/saves/save_2.dat",
	3: "res://demo/saves/save_3.dat",
}
## On-screen D-pad size against the full game's (hud.gd DPAD_SIZE), so it is
## easy to hit while the phone is mirrored. It still grows with UI Scale.
const DPAD_SCALE := 2.0

## The slot the demo is played from (Kalibo Public Market).
const PLAY_SLOT := 3

const SETTINGS_SECTION := "demo"
const INSTALLED_KEY := "saves_installed"

static func is_on() -> bool:
	return OS.has_feature("demo") or OS.get_cmdline_user_args().has("--demo")

## First launch of the demo build: put the prepared saves in the slots.
static func install_on_first_launch() -> void:
	if not is_on():
		return
	var path: String = GameState.save_dir.path_join("demo.cfg")
	var config := ConfigFile.new()
	config.load(path)
	if bool(config.get_value(SETTINGS_SECTION, INSTALLED_KEY, false)) and GameState.has_any_save():
		return
	if install_saves():
		config.set_value(SETTINGS_SECTION, INSTALLED_KEY, true)
		config.save(path)

## Copies every prepared save over its slot, as the save and as its backup
## copy, and makes PLAY_SLOT the one Continue points at. False if a file is
## missing from the build.
static func install_saves() -> bool:
	var ok := true
	for slot: int in SAVES:
		var bytes: PackedByteArray = FileAccess.get_file_as_bytes(SAVES[slot])
		if bytes.is_empty():
			push_error("Demo: prepared save missing from the build: %s" % SAVES[slot])
			ok = false
			continue
		GameState.delete_slot(slot)
		for path: String in [GameState._save_path(slot), GameState._save_backup_path(slot)]:
			var f := FileAccess.open(path, FileAccess.WRITE)
			if f == null:
				push_error("Demo: cannot write %s" % path)
				ok = false
				continue
			f.store_buffer(bytes)
			f.close()
	GameState.use_slot(PLAY_SLOT)
	GameState.clear_resume()
	return ok
