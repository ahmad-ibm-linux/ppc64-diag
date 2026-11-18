#!/bin/bash
# lib/sandbox.sh - per-case fake system tree under the work dir, run helper,
# and trap-based cleanup.
#
# Source it (after or before build.sh). Sourcing defines functions only; no
# trap is installed and no variable is changed until you call a function.
#
# Contract (variables):
#   DFC_WORK      work dir (set by dfc_mkwork in build.sh); holds the built
#                 diag_fc binary plus the fake sys/, proc/, etc/ trees.
#   DFC_OUT       file with the stdout of the last run_diag_fc
#   DFC_ERR       file with the stderr of the last run_diag_fc
#   DFC_RC        exit code of the last run_diag_fc
#   VALGRIND      optional wrapper command prefix (word-split on purpose)
#
# Safety: every function only touches paths under $DFC_WORK, and refuses to
# act unless $DFC_WORK looks like /tmp/dfc.XXXXXX. Nothing here writes to the
# real /sys, /proc or /etc.

# Print an error and fail unless $DFC_WORK is a plausible work dir.
sandbox__check_work() {
	case ${DFC_WORK:-} in
	/tmp/dfc.??????|/tmp/dfc.?*) ;;
	*) echo "sandbox: refusing to act: DFC_WORK='${DFC_WORK:-}' is not /tmp/dfc.*" >&2
	   return 1 ;;
	esac
	[ -d "$DFC_WORK" ] || { echo "sandbox: DFC_WORK is not a directory: $DFC_WORK" >&2; return 1; }
}

# sandbox_reset: wipe and recreate <work>/sys, <work>/proc, <work>/etc, and
# write the always-present pSeries /proc/cpuinfo. Also clears the last
# captured output.
sandbox_reset() {
	sandbox__check_work || return 1
	rm -rf -- "$DFC_WORK/sys" "$DFC_WORK/proc" "$DFC_WORK/etc" "$DFC_WORK/out"
	mkdir -p -- "$DFC_WORK/sys" "$DFC_WORK/proc" "$DFC_WORK/etc" "$DFC_WORK/out" || return 1
	sandbox_write_cpuinfo
}

# sandbox_write_cpuinfo [content]: write <work>/proc/cpuinfo. Default content
# has a `pSeries` platform line and no `PowerNV` / `emulated by qemu`, so
# get_platform() returns PLATFORM_PSERIES_LPAR. Pass content to override
# (used by gate-fails controls).
sandbox_write_cpuinfo() {
	sandbox__check_work || return 1
	mkdir -p -- "$DFC_WORK/proc" || return 1
	if [ $# -ge 1 ]; then
		printf '%s\n' "$1" >"$DFC_WORK/proc/cpuinfo"
	else
		cat >"$DFC_WORK/proc/cpuinfo" <<'EOF'
processor	: 0
cpu		: POWER10 (architected), altivec supported
clock		: 3000.000000MHz
revision	: 2.0 (pvr 0080 0200)

timebase	: 512000000
platform	: pSeries
model		: IBM,9105-22A
machine		: CHRP IBM,9105-22A
MMU		: Radix
EOF
	fi
}

# sandbox_write_config <content>: write
# <work>/etc/ppc64-diag/diag_fc.config with exactly the given content
# (a trailing newline is added). Not called => no config file exists.
sandbox_write_config() {
	sandbox__check_work || return 1
	mkdir -p -- "$DFC_WORK/etc/ppc64-diag" || return 1
	printf '%s\n' "$1" >"$DFC_WORK/etc/ppc64-diag/diag_fc.config"
}

# run_diag_fc ARGS...: run $DFC_WORK/diag_fc (optionally under $VALGRIND),
# capturing stdout, stderr and the exit code separately:
#   $DFC_OUT, $DFC_ERR (file names) and $DFC_RC. Returns 0 if the binary was
# run, whatever its exit status; read $DFC_RC for that.
run_diag_fc() {
	sandbox__check_work || return 1
	[ -x "$DFC_WORK/diag_fc" ] || { echo "sandbox: $DFC_WORK/diag_fc not built" >&2; return 1; }
	mkdir -p -- "$DFC_WORK/out" || return 1
	DFC_OUT=$DFC_WORK/out/stdout
	DFC_ERR=$DFC_WORK/out/stderr
	# shellcheck disable=SC2086  # $VALGRIND is a command prefix on purpose
	${VALGRIND:-} "$DFC_WORK/diag_fc" "$@" </dev/null >"$DFC_OUT" 2>"$DFC_ERR"
	DFC_RC=$?
	return 0
}

# --- cleanup ---------------------------------------------------------------

sandbox_cleanup() {
	local w=${DFC_WORK:-}
	[ -n "$w" ] || return 0
	case $w in
	/tmp/dfc.?*) [ -d "$w" ] && rm -rf -- "$w" ;;
	esac
	DFC_WORK=
	return 0
}

# sandbox_keep_workdir: cancel removal of the work dir (debugging aid).
sandbox_keep_workdir() { DFC_KEEP=1; }

sandbox__on_exit() {
	if [ "${DFC_KEEP:-0}" = 1 ]; then
		echo "sandbox: keeping work dir ${DFC_WORK:-}" >&2
	else
		sandbox_cleanup
	fi
}

# sandbox_install_cleanup_trap: call once from the top-level script. Removes
# the work dir on normal exit, failure, and INT/TERM/HUP (the signal traps
# exit so the EXIT trap runs once).
sandbox_install_cleanup_trap() {
	trap sandbox__on_exit EXIT
	trap 'exit 130' INT
	trap 'exit 143' TERM
	trap 'exit 129' HUP
}
