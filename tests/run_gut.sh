#!/usr/bin/env bash
# Runs the GUT suite the way CI gates on it (.github/workflows/). Use it locally
# to get CI's answer.
#
#   GODOT=/path/to/godot bash tests/run_gut.sh            # everything
#   ... bash tests/run_gut.sh -gtest=res://tests/test_x.gd   # one file; any GUT options
#
# What the bare GUT command does not do:
#
# - Import first. Without an up-to-date .godot/ cache a new class_name does not
#   parse, and the suite reports failures in files that have nothing wrong.
# - Fail on SCRIPT ERROR. A runtime error in GDScript aborts the function and
#   carries on, so a test that crashes before its first assert is only "risky" to
#   GUT 9.4 and the run exits 0. Nine tests passed CI that way.
# - Run only what you ask for. .gutconfig.json names the whole tests/ folder, and
#   GUT adds -gtest to it, so the config is bypassed here.
#
# The output goes to a file and is printed at the end: through a pipe, Godot on
# Windows writes GUT's log about ten times slower.
set -uo pipefail

cd "$(dirname "$0")/.."
godot="${GODOT:-godot}"
log="$(mktemp)"
trap 'rm -f "$log"' EXIT

if [[ $# -eq 0 ]]; then
	set -- -gdir=res://tests/ -ginclude_subdirs
fi

# The first import of a fresh checkout reports errors for files it has not reached yet.
"$godot" --headless --path . --import >/dev/null 2>&1 || true

"$godot" --headless --path . -s addons/gut/gut_cmdln.gd -gconfig= -gexit -glog=1 "$@" >"$log" 2>&1
code=$?
cat "$log"
if [[ $code -ne 0 ]]; then
	exit "$code"
fi
if grep -q "SCRIPT ERROR" "$log"; then
	echo
	echo "FAILED: GUT passed, but these script errors aborted a test or the code under it:"
	grep -A1 "SCRIPT ERROR" "$log" | grep -v "^--$" | sort | uniq -c
	exit 1
fi
# A typo in -gtest, or a suite that never started, runs nothing and exits 0.
if ! grep -qE "^Passing Tests|^ *Passing +[1-9]" "$log"; then
	echo "FAILED: no test passed; did the suite run?"
	exit 1
fi
