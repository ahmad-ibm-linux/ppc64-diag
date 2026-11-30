#!/bin/bash
# run_all.sh - test runner for diag_fc standalone test suite
#
# Usage:
#   ./run_all.sh [-u] [-k] [-s <src_dir>] [case_patterns...]
#
# Options:
#   -u              Update expected files with actual test outputs
#   -k              Keep work directory (/tmp/dfc.XXXXXX) on exit for debugging
#   -s <src_dir>    Path to ppc64-diag repo (defaults to $DIAG_FC_SRC or /root/ppc64-diag)
#   -h              Show help
#
# Environment variables:
#   DIAG_FC_SRC     Path to ppc64-diag source tree (default: /root/ppc64-diag)
#   VALGRIND        Prefix command, e.g. "valgrind -q" (optional)

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$SCRIPT_DIR"

UPDATE_MODE=0
KEEP_WORK=0
SRC_DIR=${DIAG_FC_SRC:-/root/ppc64-diag}
FILTER_CASES=()

while getopts ":uks:h" opt; do
	case "$opt" in
	u) UPDATE_MODE=1 ;;
	k) KEEP_WORK=1 ;;
	s) SRC_DIR=$OPTARG ;;
	h)
		echo "Usage: $0 [-u] [-k] [-s <src_dir>] [case_patterns...]"
		exit 0
		;;
	\?)
		echo "Error: Unknown option -$OPTARG" >&2
		exit 1
		;;
	esac
done
shift $((OPTIND - 1))

if [ $# -gt 0 ]; then
	FILTER_CASES=("$@")
fi

# Load test library components
. "$SCRIPT_DIR/lib/build.sh"
. "$SCRIPT_DIR/lib/sandbox.sh"
. "$SCRIPT_DIR/lib/fixture.sh"
. "$SCRIPT_DIR/lib/compare.sh"

sandbox_install_cleanup_trap
if [ "$KEEP_WORK" = "1" ]; then
	sandbox_keep_workdir
fi

echo "================================================================"
echo "  diag_fc Standalone Test Suite"
echo "  Source: $SRC_DIR"
if [ "$UPDATE_MODE" = "1" ]; then
	echo "  Mode:   UPDATE EXPECTED FILES (-u)"
fi
echo "================================================================"

# 1. Build rewritten diag_fc binary
echo -n "Building rewritten diag_fc... "
dfc_build_all "$SRC_DIR" >/dev/null
echo "OK (in $DFC_WORK)"

# 2. Discover test cases
CASES_DIR="$SCRIPT_DIR/cases"
EXPECTED_DIR="$SCRIPT_DIR/expected"
mkdir -p "$CASES_DIR" "$EXPECTED_DIR"

ALL_CASES=()
for f in "$CASES_DIR"/*.sh; do
	[ -e "$f" ] || continue
	b=$(basename "$f" .sh)
	if [ ${#FILTER_CASES[@]} -gt 0 ]; then
		MATCH=0
		for pattern in "${FILTER_CASES[@]}"; do
			# shellcheck disable=SC2053
			if [[ "$b" == $pattern* || "$b" == *$pattern* ]]; then
				MATCH=1
				break
			fi
		done
		[ "$MATCH" = "1" ] || continue
	fi
	ALL_CASES+=("$f")
done

if [ ${#ALL_CASES[@]} -eq 0 ]; then
	echo "No test cases found in $CASES_DIR matching filters."
	exit 0
fi

PASSED=0
FAILED=0
TAGGED_FINDINGS=()

echo "Running ${#ALL_CASES[@]} test case(s)..."
echo "----------------------------------------------------------------"

for case_file in "${ALL_CASES[@]}"; do
	case_name=$(basename "$case_file" .sh)
	KNOWN_FINDING=""
	
	# Reset sandbox before running case
	sandbox_reset

	# Run case definition directly in current shell so DFC_OUT, DFC_ERR, DFC_RC are set
	# Contract for case scripts:
	#   Sets KNOWN_FINDING if it exercises a known finding.
	#   Executes setup & run_diag_fc, leaving DFC_OUT, DFC_ERR, DFC_RC populated.
	# shellcheck source=/dev/null
	. "$case_file" || {
		echo "[FAIL] $case_name: Script execution error"
		FAILED=$((FAILED + 1))
		continue
	}

	# Re-read KNOWN_FINDING if defined in case file
	KNOWN_FINDING=$(grep -E '^[[:space:]]*KNOWN_FINDING=' "$case_file" | head -n 1 | cut -d= -f2- | tr -d '"'\'' ' || true)

	TAG_STR=""
	if [ -n "$KNOWN_FINDING" ]; then
		TAG_STR=" [$KNOWN_FINDING]"
		TAGGED_FINDINGS+=("$case_name: $KNOWN_FINDING")
	fi

	if cmp_diff_case "$case_name" "$DFC_OUT" "$DFC_ERR" "$DFC_RC" "$EXPECTED_DIR" "$UPDATE_MODE"; then
		if [ "$UPDATE_MODE" = "1" ]; then
			echo "[UPDATE] $case_name$TAG_STR"
		else
			echo "[PASS]   $case_name$TAG_STR"
		fi
		PASSED=$((PASSED + 1))
	else
		echo "[FAIL]   $case_name$TAG_STR"
		FAILED=$((FAILED + 1))
	fi
done

echo "----------------------------------------------------------------"
echo "Results: $PASSED passed, $FAILED failed."
if [ ${#TAGGED_FINDINGS[@]} -gt 0 ]; then
	echo "Tagged known findings: ${#TAGGED_FINDINGS[@]}"
	for tf in "${TAGGED_FINDINGS[@]}"; do
		echo "  - $tf"
	done
fi
echo "================================================================"

if [ "$FAILED" -ne 0 ]; then
	exit 1
fi
exit 0
