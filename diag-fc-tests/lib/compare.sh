#!/bin/bash
# lib/compare.sh - normalize and compare diag_fc output (stdout, stderr, rc)
#
# Functions:
#   cmp_mask_json <input_file> <output_file> [work_dir]
#       Normalizes JSON: masks machine context, collection timestamp,
#       and sorts readdir-dependent array keys (remote_ports, mpath_devices).
#   cmp_mask_err <input_file> <output_file> [work_dir]
#       Normalizes stderr: replaces any work-dir path with <WORK>.
#   cmp_check_json_valid <file>
#       Returns 0 if valid JSON according to python3 -m json.tool.
#   cmp_diff_case <case_name> <actual_out> <actual_err> <actual_rc> <expected_dir> [update_mode]
#       Compares actual outputs against expected/case_name.{json,err,rc}.
#       If update_mode=1, overwrites expected files instead of diffing.
#       Returns 0 on match / update, non-zero on mismatch.

# Ensure python3 is available for JSON parsing and normalization
if ! command -v python3 >/dev/null 2>&1; then
	echo "compare: python3 is required for JSON processing" >&2
	return 1 2>/dev/null || exit 1
fi

# Python normalization script:
# 1. Parses JSON.
# 2. Replaces machine.* and collection.timestamp with fixed masked values.
# 3. Sorts 'remote_ports' by (port_id, port_name) and 'mpath_devices' by (dm_name, dev_name).
# 4. Emits formatted JSON with 2-space indentation.
cmp__normalize_json_py() {
	python3 -c '
import sys, json

try:
    with open(sys.argv[1], "r", encoding="utf-8") as f:
        data = json.load(f)
except Exception as e:
    sys.stderr.write(f"JSON parse error: {e}\n")
    sys.exit(1)

# Mask machine fields
if "machine" in data and isinstance(data["machine"], dict):
    m = data["machine"]
    for k in ["hostname", "os", "kernel_release", "kernel_build", "architecture"]:
        if k in m:
            m[k] = "<MASKED>"

# Mask collection timestamp
if "collection" in data and isinstance(data["collection"], dict):
    if "timestamp" in data["collection"]:
        data["collection"]["timestamp"] = "<MASKED>"

# Sort remote_ports deterministically if present
if "remote_ports" in data and isinstance(data["remote_ports"], list):
    data["remote_ports"].sort(key=lambda x: (x.get("port_id", ""), x.get("port_name", "")))

# Sort mpath_devices deterministically if present
if "mpath_devices" in data and isinstance(data["mpath_devices"], list):
    data["mpath_devices"].sort(key=lambda x: (x.get("dm_name", ""), x.get("dev_name", "")))

# Write out normalized JSON
with open(sys.argv[2], "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
' "$1" "$2"
}

# Check JSON validity without mutating
cmp_check_json_valid() {
	local f=$1
	python3 -m json.tool "$f" >/dev/null 2>&1
}

# Mask JSON output
cmp_mask_json() {
	local infile=$1 outfile=$2 workdir=${3:-${DFC_WORK:-}}
	local tmp
	tmp=$(mktemp) || return 1
	if cmp__normalize_json_py "$infile" "$tmp"; then
		if [ -n "$workdir" ]; then
			sed "s|$workdir|<WORK>|g" "$tmp" >"$outfile"
		else
			cp "$tmp" "$outfile"
		fi
		rm -f "$tmp"
		return 0
	else
		rm -f "$tmp"
		return 1
	fi
}

# Mask stderr output
cmp_mask_err() {
	local infile=$1 outfile=$2 workdir=${3:-${DFC_WORK:-}}
	if [ -n "$workdir" ]; then
		sed "s|$workdir|<WORK>|g" "$infile" >"$outfile"
	else
		cp "$infile" "$outfile"
	fi
}

# Compare case output against expected/
cmp_diff_case() {
	local name=$1 act_out=$2 act_err=$3 act_rc=$4 exp_dir=$5 update=${6:-0}
	local workdir=${DFC_WORK:-}
	local norm_out norm_err
	local exp_json="$exp_dir/$name.json"
	local exp_err="$exp_dir/$name.err"
	local exp_rc="$exp_dir/$name.rc"
	local diff_failed=0

	norm_out=$(mktemp) || return 1
	norm_err=$(mktemp) || return 1

	# Mask actual stdout and stderr
	if ! cmp_mask_json "$act_out" "$norm_out" "$workdir"; then
		echo "  [FAIL] $name: stdout is not valid JSON" >&2
		rm -f "$norm_out" "$norm_err"
		return 1
	fi
	cmp_mask_err "$act_err" "$norm_err" "$workdir"

	if [ "$update" = "1" ]; then
		mkdir -p -- "$exp_dir"
		cp "$norm_out" "$exp_json"
		cp "$norm_err" "$exp_err"
		printf '%s\n' "$act_rc" >"$exp_rc"
		echo "  [UPDATED] $name expected files updated"
		rm -f "$norm_out" "$norm_err"
		return 0
	fi

	# 1. Compare Exit Code
	if [ -f "$exp_rc" ]; then
		local expected_rc
		expected_rc=$(tr -d '[:space:]' <"$exp_rc")
		if [ "$act_rc" != "$expected_rc" ]; then
			echo "  [FAIL] $name: exit code mismatch (got $act_rc, expected $expected_rc)" >&2
			diff_failed=1
		fi
	else
		echo "  [FAIL] $name: missing expected file $exp_rc" >&2
		diff_failed=1
	fi

	# 2. Compare Masked JSON
	if [ -f "$exp_json" ]; then
		if ! diff -u "$exp_json" "$norm_out" >/dev/null 2>&1; then
			echo "  [FAIL] $name: JSON output mismatch:" >&2
			diff -u "$exp_json" "$norm_out" >&2
			diff_failed=1
		fi
	else
		echo "  [FAIL] $name: missing expected file $exp_json" >&2
		diff_failed=1
	fi

	# 3. Compare Masked Stderr
	if [ -f "$exp_err" ]; then
		if ! diff -u "$exp_err" "$norm_err" >/dev/null 2>&1; then
			echo "  [FAIL] $name: Stderr output mismatch:" >&2
			diff -u "$exp_err" "$norm_err" >&2
			diff_failed=1
		fi
	else
		echo "  [FAIL] $name: missing expected file $exp_err" >&2
		diff_failed=1
	fi

	rm -f "$norm_out" "$norm_err"
	return $diff_failed
}
