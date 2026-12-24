#!/usr/bin/env bash
# Runs BitKiln's tests headless: tests/run.sh /path/to/godot [test_name ...]
# Builds a throwaway project from copies of addons/bitkiln and this folder, with its own home
# folder, so nothing is written into the repository, your editor settings or a game's user://.
# With no names, runs every tests/test_*.gd (as scripts) and tests/editor_*.gd (inside a
# headless editor with the plugin on; see editor_runner/plugin.gd).
set -u
godot=${1:?usage: tests/run.sh /path/to/godot [test_name ...]}
shift
here=$(cd "$(dirname "$0")" && pwd)
project=$(mktemp -d)
trap 'rm -rf "$project"' EXIT
mkdir -p "$project/addons" "$project/home"
touch "$project/home/.gdignore"
cp -R "$here/../addons/bitkiln" "$project/addons/bitkiln"
cp -R "$here" "$project/tests"
cp -R "$here/editor_runner" "$project/addons/bitkiln_test_runner"
export HOME="$project/home"
# A self-contained Godot (a _sc_ or ._sc_ file beside it) keeps its editor settings next to
# itself, whatever HOME says: run a copy without that file. On macOS that's the whole app,
# since its signature doesn't hold outside it.
bin=$(dirname "$godot")
if [ -e "$bin/_sc_" ] || [ -e "$bin/._sc_" ]; then
	case $bin in
		*.app/Contents/MacOS)
			cp -R "${bin%/Contents/MacOS}" "$project/home/Godot.app"
			godot="$project/home/Godot.app/Contents/MacOS/$(basename "$godot")"
			;;
		*)
			cp "$godot" "$project/home/godot"
			godot="$project/home/godot"
			;;
	esac
	rm -f "$(dirname "$godot")/_sc_" "$(dirname "$godot")/._sc_"
fi
write_project() { # the enabled plugins
	cat > "$project/project.godot" <<PROJECT
config_version=5

[application]
config/name="BitKiln Tests"

[editor_plugins]
enabled=PackedStringArray($1)
PROJECT
}
kiln='"res://addons/bitkiln/plugin.cfg"'
write_project "$kiln"
# Import once so class names are registered.
"$godot" --headless --path "$project" --editor --quit >/dev/null 2>&1
names=("$@")
if [ ${#names[@]} -eq 0 ]; then
	for file in "$here"/test_*.gd "$here"/editor_*.gd; do names+=("$(basename "$file" .gd)"); done
fi
failed=0
for name in "${names[@]}"; do
	# Every test starts without the files and bake records of the ones before it.
	find "$project" -mindepth 1 -maxdepth 1 ! -name addons ! -name tests ! -name home ! -name .godot ! -name project.godot \
		-exec rm -rf {} +
	rm -f "$project/.godot/editor/bitkiln.cfg"
	# --quit-after stops a test that crashed before it could finish, which fails it.
	case $name in
		editor_*)
			write_project "$kiln, \"res://addons/bitkiln_test_runner/plugin.cfg\""
			output=$(BITKILN_TEST=$name "$godot" --headless --path "$project" --editor --quit-after 20000 2>&1)
			write_project "$kiln"
			;;
		*)
			output=$("$godot" --headless --path "$project" --script "res://tests/$name.gd" --quit-after 2000 2>&1)
			;;
	esac
	# A test that breaks a script on purpose says "Expects script errors".
	if grep -q "^FAILURES: 0$" <<< "$output" \
			&& { ! grep -q "SCRIPT ERROR" <<< "$output" || grep -q "Expects script errors" "$here/$name.gd"; }; then
		echo "ok    $name"
	else
		echo "FAIL  $name"
		grep -E "FAIL:|SCRIPT ERROR|FAILURES" <<< "$output" | sed 's/^/      /'
		grep -q "^FAILURES:" <<< "$output" || echo "      the test never finished"
		failed=1
	fi
done
exit $failed
