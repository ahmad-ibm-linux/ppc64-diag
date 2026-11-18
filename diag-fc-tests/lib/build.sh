#!/bin/bash
# lib/build.sh - copy, sed-rewrite, verify and compile a private copy of diag_fc.
#
# Source it for the dfc_* functions, or run it directly:
#
#   DIAG_FC_SRC=/root/ppc64-diag lib/build.sh [--keep]
#
# Safety: the repo sources under $DIAG_FC_SRC are only READ. Everything else
# happens under a mktemp work directory ($DFC_WORK). Only the copies of
# diag_fc.c and platform.h are rewritten, so the compiled binary opens
# $DFC_WORK/sys, $DFC_WORK/proc and $DFC_WORK/etc instead of the real ones.
#
# Sourcing this file defines functions only; it has no other side effects.

# Default source tree: the bug_fix working tree (diag_fc.c has uncommitted
# edits, so the working-tree files are copied, never `git show HEAD:`).
DFC_DEFAULT_SRC=/root/ppc64-diag

# Absolute string literals that are allowed to remain in the rewritten files.
# These are output paths, not inputs read from the host.
DFC_BENIGN_LITERALS=('"/tmp/diag_fc_%s.json"')

# Files copied from $DIAG_FC_SRC: "<subdir>/<file>".
DFC_SOURCES=(diags/diag_fc.c diags/diag_fc.h common/platform.c
	     common/platform.h common/utils.c common/utils.h)

# Files rewritten with sed (basenames), and files scanned for leftovers.
DFC_REWRITE_FILES=(diag_fc.c platform.h)
DFC_SCAN_FILES=(diag_fc.c platform.c platform.h)
# Files that must stay byte-identical to the originals.
DFC_UNCHANGED_FILES=(diag_fc.h platform.c utils.c utils.h)

dfc_err() { printf 'build.sh: ERROR: %s\n' "$*" >&2; }
dfc_msg() { printf 'build.sh: %s\n' "$*"; }

# dfc_src_path <src> <basename>: print the original path of a copied file.
dfc_src_path() {
	local src=$1 base=$2 rel
	for rel in "${DFC_SOURCES[@]}"; do
		[ "${rel##*/}" = "$base" ] && { printf '%s/%s\n' "$src" "$rel"; return 0; }
	done
	return 1
}

# dfc_mkwork: create the work dir, set DFC_WORK. Short name keeps path
# lengths realistic.
dfc_mkwork() {
	DFC_WORK=$(mktemp -d /tmp/dfc.XXXXXX) || { dfc_err "mktemp failed"; return 1; }
	export DFC_WORK
}

# dfc_copy_sources <src> <work>
dfc_copy_sources() {
	local src=$1 work=$2 rel
	for rel in "${DFC_SOURCES[@]}"; do
		if [ ! -f "$src/$rel" ]; then
			dfc_err "missing source $src/$rel (set DIAG_FC_SRC)"
			return 1
		fi
		cp -- "$src/$rel" "$work/${rel##*/}" || return 1
	done
}

# dfc_sed_escape <string>: escape for the replacement part of s#..#..#.
dfc_sed_escape() { printf '%s' "$1" | sed -e 's/[\\&#]/\\&/g'; }

# dfc_rewrite <work>: prefix every string literal that starts with "/sys,
# "/proc or "/etc with the work dir. Anchored on the opening quote and
# on the path component boundary ("/sys/ or "/sys").
dfc_rewrite() {
	local work=$1 esc f
	esc=$(dfc_sed_escape "$work")
	for f in "${DFC_REWRITE_FILES[@]}"; do
		sed -E -i "s#\"/(sys|proc|etc)([/\"])#\"${esc}/\\1\\2#g" "$work/$f" || return 1
	done
}

# dfc_verify_rewrite <src> <work>: return non-zero (with a loud message on
# stderr) if the rewrite is incomplete or touched anything unexpected.
dfc_verify_rewrite() {
	local src=$1 work=$2 fails=0 f orig line lit n_old n_new
	local hit lineno text b ok

	# (a) no un-prefixed absolute string literal left in the scanned files.
	for f in "${DFC_SCAN_FILES[@]}"; do
		[ -f "$work/$f" ] || { dfc_err "verify: $work/$f missing"; fails=$((fails+1)); continue; }
		while IFS= read -r hit; do
			[ -n "$hit" ] || continue
			lineno=${hit%%:*}
			lit=${hit#*:}
			case $lit in
			"\"$work/"*) continue ;;	# rewritten: ok
			esac
			ok=0
			for b in "${DFC_BENIGN_LITERALS[@]}"; do
				# lit is cut at the closing quote; compare with prefix.
				case $b in "$lit"*) ok=1 ;; esac
			done
			if [ $ok -eq 1 ]; then
				dfc_msg "verify: allowed benign literal $f:$lineno: $lit\""
				continue
			fi
			case $lit in
			\"/sys*|\"/proc*|\"/etc*|\"/dev*)
				dfc_err "verify: UNREWRITTEN host path literal $f:$lineno: $lit\" (would read the real host)" ;;
			*)
				dfc_err "verify: unknown absolute path literal $f:$lineno: $lit\"" ;;
			esac
			fails=$((fails+1))
		done < <(grep -n -o -E '"/[^"]*' "$work/$f")
	done

	# (b) every changed line in the rewritten files carries the prefix.
	for f in "${DFC_REWRITE_FILES[@]}"; do
		orig=$(dfc_src_path "$src" "$f") || { dfc_err "verify: no source for $f"; return 1; }
		n_old=0; n_new=0
		while IFS= read -r line; do
			case $line in
			"> "*)
				n_new=$((n_new+1))
				case $line in
				*"$work/"*) ;;
				*) dfc_err "verify: $f changed line lacks work-dir prefix: ${line#> }"
				   fails=$((fails+1)) ;;
				esac ;;
			"< "*)
				n_old=$((n_old+1))
				case $line in
				*"$work/"*) dfc_err "verify: $f original line already holds the work dir?: ${line#< }"
					    fails=$((fails+1)) ;;
				esac ;;
			[0-9]*[ad][0-9]*)
				dfc_err "verify: $f has added/deleted lines (diff hunk $line); only 1:1 line changes allowed"
				fails=$((fails+1)) ;;
			esac
		done < <(diff -- "$orig" "$work/$f")
		if [ "$n_new" -eq 0 ]; then
			dfc_err "verify: $f was not rewritten at all"
			fails=$((fails+1))
		elif [ "$n_new" -ne "$n_old" ]; then
			dfc_err "verify: $f changed-line count mismatch ($n_old old, $n_new new)"
			fails=$((fails+1))
		else
			dfc_msg "verify: $f: $n_new line(s) rewritten, all carry $work/"
		fi
	done

	# Everything else must be byte-identical to the original.
	for f in "${DFC_UNCHANGED_FILES[@]}"; do
		orig=$(dfc_src_path "$src" "$f") || continue
		if ! cmp -s -- "$orig" "$work/$f"; then
			dfc_err "verify: $f differs from the original but must not be rewritten"
			fails=$((fails+1))
		fi
	done

	if [ $fails -ne 0 ]; then
		dfc_err "REWRITE VERIFICATION FAILED ($fails problem(s)); refusing to build"
		return 1
	fi
	dfc_msg "verify: rewrite OK"
}

# dfc_compile <work>: build $work/diag_fc. Warnings are reported and fail the
# build unless DFC_ALLOW_WARNINGS=1. DIAG_FC_NO_MAIN is deliberately not set.
dfc_compile() {
	local work=$1 log rc
	log=$work/build.log
	( cd "$work" && gcc -Wall -Wextra -g -O2 -DDEBUG -Wno-stringop-truncation \
		-I"$work" -o "$work/diag_fc" diag_fc.c platform.c utils.c ) >"$log" 2>&1
	rc=$?
	if [ $rc -ne 0 ]; then
		dfc_err "gcc failed (rc=$rc):"; cat "$log" >&2
		return 1
	fi
	if [ -s "$log" ]; then
		dfc_err "gcc produced warnings:"; cat "$log" >&2
		[ "${DFC_ALLOW_WARNINGS:-0}" = 1 ] || return 1
	else
		dfc_msg "gcc: 0 warnings"
	fi
	[ -x "$work/diag_fc" ] || { dfc_err "no binary produced"; return 1; }
}

# dfc_build_all [src]: mktemp (unless DFC_WORK is already set), copy, rewrite,
# verify, compile. On success DFC_WORK is the work dir and $DFC_WORK/diag_fc
# the binary. The caller owns cleanup (see sandbox.sh).
dfc_build_all() {
	local src=${1:-${DIAG_FC_SRC:-$DFC_DEFAULT_SRC}}
	[ -d "$src" ] || { dfc_err "DIAG_FC_SRC not a directory: $src"; return 1; }
	[ -n "${DFC_WORK:-}" ] || dfc_mkwork || return 1
	dfc_msg "source tree: $src"
	dfc_msg "work dir:    $DFC_WORK"
	dfc_copy_sources "$src" "$DFC_WORK" || return 1
	dfc_rewrite "$DFC_WORK" || return 1
	dfc_verify_rewrite "$src" "$DFC_WORK" || return 1
	dfc_compile "$DFC_WORK" || return 1
	dfc_msg "built $DFC_WORK/diag_fc"
}

# Direct execution.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
	keep=0
	case ${1:-} in
	--keep) keep=1 ;;
	"") ;;
	*) echo "usage: $0 [--keep]" >&2; exit 2 ;;
	esac
	# shellcheck source=sandbox.sh
	. "$(dirname "$0")/sandbox.sh"
	sandbox_install_cleanup_trap
	if dfc_build_all; then
		[ $keep -eq 1 ] && { sandbox_keep_workdir; dfc_msg "kept $DFC_WORK"; }
		exit 0
	fi
	exit 1
fi
