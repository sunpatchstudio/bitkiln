# BitKiln handoff (2026-12-24)

## Where things are
- `claude/hardening` (from `origin/main` 5b85881): tests, bug fixes, docs. `claude/reshape` is the same commit: nothing qualified for a cut or an addition.
- Merged into `main` and pushed on 24 Dec, approved by Jinwoo. No version bump or tag yet: plugin.cfg still says 0.6.0.
- The main checkout has an uncommitted README edit of yours (support email). The merge doesn't include it, so the README on GitHub has the old address.

## Tests
`tests/run.sh /path/to/godot [test...]`: scripts (`test_*.gd`) and tests inside a headless editor (`editor_*.gd`). Last run: every test passes on 4.8, 4.7.2, 4.7.0 and 4.6.3. wallup's 12 recipes bake byte-identical files on 4.8 and 4.7.2.

## What changes when a game updates
- wallup runs 0.5.3 (exactly 7bd1423), magpie and the boilerplate 0.6.0. No recipe in them changes its pixels.
- Pixels change only for: 90°/270° Rotate on frames with one odd and one even side; dithered Quantize, Glow or Blur on frames that aren't a multiple of the pattern; one-row palettes with gaps and fewer colors than the base.
- A recipe whose source, palette or op is missing now fails instead of baking without it. `bake_all` exits with 1 for it, so CI may start failing where it silently baked wrong art.
- Recipes with ops or materials saved in their own files show as changed once, and Tile Sets made by Autotile are rewritten once.

## Known limits
- Deleting the source or palette of the recipe open in the dock and putting it back makes the recipe ask to be saved, and saving breaks its link to that file. Don't save: reopen the project.
- `bake_all` can take a palette the recipe makes itself for a hand-made one, exit with 1 and write the sprite in the wrong colors (bake in the editor, then `bake_all` twice with art changes between). Delete `.godot/editor/bitkiln.cfg` and run it again. No recipe in a game makes its own palette today.
- A palette a recipe makes for itself has to be committed for `bake_all`: only the editor can make a deleted one again.
- Saving a recipe while an op's file or palette is missing drops it for good, and the next bake goes without. Only a lost source is noticed.
- A palette a recipe makes itself is only known to be changed by hand from the bake record in `.godot`: not in a fresh checkout, or after renaming the recipe.
- Two recipes sharing a saved op or gradient: if one was opened while a file was missing, the other can bake without it, or lose unsaved edits to the shared file.
- Files are paired by source, output number and variant. Removing the first of two Color outputs while moving the second, or replacing one palette with another, still hands over the old file's UID.
- A fixed recipe has to be saved before it bakes: the check reads the file.
- Shader `#include` files don't count as changes.
- Two recipes that write the same file overwrite each other without a warning.
- Many recipes all feeding each other stop, but only after many bakes (12 recipes over 4 files: 1188).
- After 600 frames a bake stops waiting for a running scan; in huge projects the import catches up a moment later.

## Not tested
Bake Material's rendering (needs a GPU; headless it skips itself), how the docks look, mouse input, a real AssetLib install, Windows and Linux.

## Decisions for Jinwoo
1. Release it as a new version? If so: version number and tag, then update wallup, magpie and the boilerplate.
2. `wallup/resources/recipes/canvas_kiln.tres` has a Gradient Map without a gradient: it does nothing and warns on every bake. Remove it, or give it colors?
3. Quantize does what Dither does with fewer options, and no project uses either. Keep both?
4. PNGs are exported from Aseprite by hand in magpie and nb-01, and have drifted. Want recipes to read `.aseprite` files?
