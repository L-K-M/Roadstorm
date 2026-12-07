#!/bin/sh
# Final eight-car Jolt tick budget table: every course, interleaved repeats
# of two or more source trees, one engine process at a time.
#
# Usage: run_budget_table.sh --tree NAME=DIR --tree NAME=DIR [...] --out DIR
#          [--godot PATH] [--repeats N] [--ticks N] [--courses "id ..."]
#          [--lab-from NAME] [--python python3] [-- extra lab arguments]
#
# OUT must not exist or be an empty directory, so the table never mixes in
# runs from an earlier invocation. NAME is lowercase letters, digits and
# underscores. Each tree is copied to OUT/trees/NAME (without .godot,
# tools/ci/out and work/), given a unique config/name so user:// is private,
# and imported.
# The budget lab directory of tree --lab-from (default: the last tree) is
# copied over every other tree first, so all trees run the same lab; the
# copy is recorded in OUT/run.log. Per course, each repeat runs the trees in
# order and then in reverse (A B B A), so with --repeats 2 every tree runs
# four times per course. The load average is logged before and after every
# run. Godot exits 0 on script errors, so every log is checked. HOME is
# never changed; set TMPDIR and XDG_* in the environment to isolate a run.
set -eu

out=""
godot="godot"
repeats=2
ticks=1500
courses="course.riviera_run course.metro_sunset course.alpine_switchback course.canyon_voltage course.emerald_rally course.stormpeak_finale"
python=python3
lab_from=""
names=""
count=0
# One NAME=DIR record per line; DIR is absolute and has no newline.
trees=""
newline='
'

fail() { echo "run_budget_table.sh: $*" >&2; exit 2; }

# The source directory recorded for tree NAME, or nothing.
tree_dir() {
	printf '%s\n' "$trees" | while IFS= read -r record; do
		if [ "${record%%=*}" = "$1" ]; then
			printf '%s\n' "${record#*=}"
			break
		fi
	done
}

while [ $# -gt 0 ]; do
	case "$1" in
		--tree)
			[ $# -ge 2 ] || fail "--tree needs NAME=DIR"
			case "$2" in *=*) ;; *) fail "--tree needs NAME=DIR, got '$2'" ;; esac
			name=${2%%=*}
			dir=${2#*=}
			case "$name" in ''|*[!a-z0-9_]*) fail "bad tree name '$name'" ;; esac
			case "$dir" in *"$newline"*) fail "tree directory names must not contain a newline" ;; esac
			[ -z "$(tree_dir "$name")" ] || fail "tree name '$name' given twice"
			[ -d "$dir" ] && [ -f "$dir/project.godot" ] || fail "'$dir' is not a Godot project"
			dir=$(cd -- "$dir" && pwd -P) || fail "cannot resolve '$dir'"
			trees="$trees$name=$dir$newline"
			names="$names $name"
			count=$((count + 1))
			shift 2 ;;
		--out|--godot|--repeats|--ticks|--courses|--lab-from|--python)
			[ $# -ge 2 ] || fail "$1 needs a value"
			case "$1" in
				--out) out=$2 ;;
				--godot) godot=$2 ;;
				--repeats) repeats=$2 ;;
				--ticks) ticks=$2 ;;
				--courses) courses=$2 ;;
				--lab-from) lab_from=$2 ;;
				--python) python=$2 ;;
			esac
			shift 2 ;;
		# Everything after -- stays in "$@" and reaches the lab unchanged.
		--) shift; break ;;
		-h|--help) awk 'NR > 1 && /^#/ { print; next } NR > 1 { exit }' "$0"; exit 0 ;;
		*) fail "unknown argument $1" ;;
	esac
done
if [ "$count" -lt 2 ] || [ -z "$out" ]; then
	fail "at least two --tree NAME=DIR and --out are required"
fi
case "$repeats" in ''|*[!0-9]*|0) fail "--repeats must be a positive integer" ;; esac
case "$ticks" in ''|*[!0-9]*|0) fail "--ticks must be a positive integer" ;; esac
for course in $courses; do
	case "$course" in course.[a-z0-9_]*) ;; *) fail "bad course id '$course'" ;; esac
	case "${course#course.}" in *[!a-z0-9_]*) fail "bad course id '$course'" ;; esac
done
if [ -z "$lab_from" ]; then
	for name in $names; do lab_from=$name; done
fi
lab_dir=$(tree_dir "$lab_from")
if [ -z "$lab_dir" ]; then
	fail "--lab-from '$lab_from' is not one of the trees:$names"
fi
if [ ! -f "$lab_dir/tools/jolt_budget_lab/jolt_budget_lab.gd" ]; then
	fail "--lab-from tree '$lab_from' has no budget lab"
fi
# A fresh output directory: refuse anything that already holds files.
if [ -e "$out" ] && { [ ! -d "$out" ] || [ -n "$(ls -A -- "$out")" ]; }; then
	fail "--out '$out' already exists and is not an empty directory; use a fresh one"
fi
mkdir -p -- "$out"
out=$(cd -- "$out" && pwd -P)
here=$(cd "$(dirname "$0")" && pwd)
mkdir "$out/trees" "$out/runs"
log="$out/run.log"
loadavg() { sysctl -n vm.loadavg 2>/dev/null || cut -d' ' -f1-3 /proc/loadavg 2>/dev/null || echo unknown; }
stamp() { date -u +%Y-%m-%dT%H:%M:%SZ; }
started=$(date +%s)
echo "$(stamp) budget table: trees$names, lab from $lab_from, repeats $repeats, ticks $ticks" | tee -a "$log"

for name in $names; do
	src=$(tree_dir "$name")
	# A new directory inside the fresh output directory; nothing is deleted
	# outside it.
	dst="$out/trees/$name"
	mkdir "$dst"
	(cd "$src" && tar -cf - --exclude ./.godot --exclude ./tools/ci/out --exclude ./work --exclude .DS_Store .) \
		| (cd "$dst" && tar -xf -)
	if [ "$name" != "$lab_from" ]; then
		rm -rf "$dst/tools/jolt_budget_lab"
		cp -R "$lab_dir/tools/jolt_budget_lab" "$dst/tools/jolt_budget_lab"
		echo "$(stamp) $name: budget lab copied from $lab_from" | tee -a "$log"
	fi
	sed "s/^config\/name=.*/config\/name=\"Roadstorm budget table $name\"/" "$dst/project.godot" > "$dst/project.godot.tmp"
	mv "$dst/project.godot.tmp" "$dst/project.godot"
	echo "$(stamp) import $name" | tee -a "$log"
	timeout -k 10 1800 "$godot" --headless --path "$dst" --import > "$out/import-$name.log" 2>&1 || {
		echo "run_budget_table.sh: import of $name failed" >&2; exit 1; }
	if grep -Eq 'SCRIPT ERROR|Parse Error|^ERROR:' "$out/import-$name.log"; then
		echo "run_budget_table.sh: import of $name logged errors, see $out/import-$name.log" >&2
		exit 1
	fi
done

reversed=""
for name in $names; do reversed="$name $reversed"; done
status=0
for course in $courses; do
	short=${course#course.}
	run=0
	repeat=0
	while [ "$repeat" -lt "$repeats" ]; do
		for name in $names $reversed; do
			run=$((run + 1))
			file="$out/runs/$short-$(printf %02d "$run")-$name.log"
			before=$(loadavg)
			rc=0
			timeout -k 10 900 "$godot" --headless --fixed-fps 60 --path "$out/trees/$name" \
				--script res://tools/jolt_budget_lab/jolt_budget_lab.gd -- \
				"--course=$course" "--ticks=$ticks" "--label=$name" "$@" > "$file" 2>&1 || rc=$?
			after=$(loadavg)
			echo "LOADAVG_BEFORE $before" >> "$file"
			echo "LOADAVG_AFTER $after" >> "$file"
			echo "$(stamp) $short run $run $name rc $rc load before $before after $after" | tee -a "$log"
			if [ "$rc" -ne 0 ] || grep -Eq 'SCRIPT ERROR|Parse Error|^ERROR:|JOLT_BUDGET_FAIL' "$file" \
					|| ! grep -Eq '^JOLT_BUDGET_SUMMARY .*"pass":true' "$file"; then
				echo "run_budget_table.sh: $short run $run ($name) failed, see $file" | tee -a "$log" >&2
				status=1
			fi
		done
		repeat=$((repeat + 1))
	done
done
echo "$(stamp) runs finished in $(( $(date +%s) - started )) s" | tee -a "$log"
"$python" "$here/summarize_table.py" $names -- "$out"/runs/*.log > "$out/budget-table.md" || status=1
cat "$out/budget-table.md"
exit "$status"
