# Releasing an Android build

## Version numbers

Format: `MAJOR.MINOR.PATCH-stage`, for example `0.3.0-alpha`.

| Part | Bump when | Example |
|---|---|---|
| MINOR | a content milestone lands (a chapter, a system like the economy) | `0.3.0` → `0.4.0` |
| PATCH | a build that only fixes bugs or polishes a milestone | `0.3.0` → `0.3.1` |
| MAJOR | the finished game (capstone defense / public) | `1.0.0` |
| stage | `-alpha` until every chapter is playable, then `-beta`; none at `1.0.0` | |

Reset PATCH to 0 when MINOR goes up. No leading zeros (`0.3.1`, not `0.3.01`).

History: `0.1.0`–`0.1.19` used PATCH as a build counter. `0.2.0` is skipped;
`0.3.0` is the first release on this scheme (onboarding, Chapter 2 polish, economy).

## Version code

Android's `version/code` must always go up, or phones refuse the update:

```
code = MAJOR * 10000 + MINOR * 100 + PATCH
```

`0.3.0` → 300, `0.3.1` → 301, `0.4.0` → 400, `1.0.0` → 10000. Keep PATCH under 100.

## Steps

1. Merge everything for the release into `main` (through a PR). Godot exports the
   files on disk, so the working tree must be clean: `git status` shows nothing.
2. Set the version in **both** places, same string:
   - `project.godot` → `config/version="0.3.0-alpha"` (shown on the title screen)
   - `export_presets.cfg` → `version/name="0.3.0-alpha"` and `version/code=300`
3. Run the static check: `bash .claude/skills/playtest/scripts/run.sh static`.
4. Export: Project → Export → AkeanQuest → Export Project, to `../AkeanQuest.apk`
   (or `godot --headless --path . --export-debug AkeanQuest ../AkeanQuest.apk`;
   use `--export-release` once a release keystore is set up).
5. Commit the version bump to `main` and push.
6. Publish:
   ```bash
   gh release create v0.3.0-alpha ../AkeanQuest.apk --target main --title v0.3.0-alpha --prerelease --generate-notes
   ```
   Tag is `v` + the version name. Drop `--prerelease` from `1.0.0`.

## Presentation demo build

A second export preset, **AkeanQuest Demo**, builds the final-defense demo
(`scripts/util/demo.gd`). Its feature tag is `demo` (or `-- --demo` on desktop).
It's the same game with these differences:

- Its own Android package (`…demo`, app name "AkeanQuest Demo"), so it installs
  beside the full game and never touches its saves.
- Three prepared saves (`demo/saves/save_1..3.dat`: Chapters 2, 3 and 4, slot 3 at
  the Kalibo Public Market) are copied into the slots on first launch.
- Pause menu → Demo shortcuts: Vocabulary quiz, Habi-Habi round, Restore demo saves.
- The on-screen D-pad is 2x the full game's size (`Demo.DPAD_SCALE`) and drawn
  above the HUD quest panels, so all four keys stay tappable.
- Nothing else differs: NPC Review and dev mode (off on install, switch in
  Settings) work as in the full game. Dev warps save over the slot in play, so
  use Restore demo saves afterwards. (v1.1.15-demo also forced Review to the quiz
  and hid dev mode; demo2 brought dev mode back; demo3 brought Review back.)

```bash
godot --headless --path . --export-debug "AkeanQuest Demo" ../AkeanQuest-Demo.apk
```

Publish it as a **pre-release that is not Latest** (tag `v<version>-demo`, asset
`AkeanQuest-Demo.apk`), on both repos. The public download page serves the latest
non-prerelease `AkeanQuest.apk`, so the full game's download stays as it is.
The saves are made from end-of-segment auto-player saves (autoplay `--mode=segment`
3 and 4, each with its own `--save-dir`) by
`.claude/skills/playtest/scripts/build_demo_saves.gd -- --src=<dir with seg_3/ seg_4/>`;
rebuild them when the save format or story changes.

## Signing

Builds up to `0.3.0-alpha` are signed with this PC's debug keystore
(`~/.android/debug.keystore`). A build signed with a different key can't update
over an installed one: the player has to uninstall, which deletes the save.

Before builds go to more testers, make a release keystore once, keep it and its
password out of the repo (backed up somewhere safe), and set it in
Project → Export → AkeanQuest → Keystore → Release. From then on export with
`--export-release`. Testers uninstall once at that switch.
