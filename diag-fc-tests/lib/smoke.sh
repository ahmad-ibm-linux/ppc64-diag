#!/bin/bash
# lib/smoke.sh - temporary smoke test for build.sh + sandbox.sh.
#
#   DIAG_FC_SRC=/root/ppc64-diag lib/smoke.sh
#
# Read-only with respect to the host: the only host paths touched are
# `ls` / `cat` reads under /sys/bus/pci/devices to pick a real PCI address
# for the negative control. All writes go under the mktemp work dir.
#
# The script re-runs itself as a child (SMOKE_CHILD=1) so the parent can check
# that the work dir is gone after the child has exited, including when the
# child fails or is killed.

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

# ---------------------------------------------------------------- parent ---
if [ -z "${SMOKE_CHILD:-}" ]; then
	rc_all=0
	parent_check() {	# parent_check <label> <env...>: run child, verify cleanup
		local label=$1 out wd rc; shift
		out=$(env SMOKE_CHILD=1 "$@" bash "${BASH_SOURCE[0]}" 2>&1); rc=$?
		printf '%s\n' "$out"
		wd=$(printf '%s\n' "$out" | sed -n 's/^SMOKE_WORKDIR=//p' | head -1)
		echo "[parent] $label: child rc=$rc work dir was '$wd'"
		if [ -z "$wd" ]; then echo "[parent] FAIL: child did not report a work dir"; return 1; fi
		if [ -e "$wd" ]; then echo "[parent] FAIL: work dir still exists: $wd"; return 1; fi
		echo "[parent] PASS: work dir $wd is gone after exit ($label)"
		PARENT_RC=$rc
	}

	echo "##### normal run"
	parent_check "normal" || rc_all=1
	[ "$PARENT_RC" -eq 0 ] || rc_all=1

	echo; echo "##### cleanup on failure (child exits 1 right after the build)"
	parent_check "forced failure" SMOKE_MODE=fail || rc_all=1
	[ "$PARENT_RC" -eq 1 ] || { echo "[parent] FAIL: expected child rc=1"; rc_all=1; }

	echo; echo "##### cleanup on interrupt (child gets SIGTERM while sleeping)"
	tmpout=$(mktemp /tmp/dfcsmoke.XXXXXX)
	SMOKE_CHILD=1 SMOKE_MODE=hang bash "${BASH_SOURCE[0]}" >"$tmpout" 2>&1 &
	cpid=$!
	for _ in $(seq 1 100); do grep -q '^SMOKE_HANGING' "$tmpout" 2>/dev/null && break; sleep 0.1; done
	wd=$(sed -n 's/^SMOKE_WORKDIR=//p' "$tmpout" | head -1)
	[ -d "$wd" ] && echo "[parent] work dir exists while child hangs: $wd"
	kill -TERM "$cpid"; wait "$cpid"; crc=$?
	rm -f "$tmpout"
	echo "[parent] child rc=$crc (143 = TERM)"
	if [ -n "$wd" ] && [ ! -e "$wd" ] && [ "$crc" -eq 143 ]; then
		echo "[parent] PASS: work dir $wd is gone after SIGTERM"
	else
		echo "[parent] FAIL: work dir '$wd' still present or rc != 143"; rc_all=1
	fi

	echo
	if [ $rc_all -eq 0 ]; then echo "SMOKE: ALL PASSED"; else echo "SMOKE: FAILED"; fi
	exit $rc_all
fi

# ----------------------------------------------------------------- child ---
. "$HERE/build.sh"
. "$HERE/sandbox.sh"

PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "  PASS: $*"; }
bad()  { FAIL=$((FAIL+1)); echo "  FAIL: $*"; }
check() { # check <description> <command...>
	local d=$1; shift
	if "$@"; then ok "$d"; else bad "$d"; fi
}
# jget <jsonpath>: print a field of $DFC_OUT, e.g. jget ports.0.fc_host_present
jget() {
	python3 - "$DFC_OUT" "$1" <<'EOF'
import json, sys
d = json.load(open(sys.argv[1]))
for k in sys.argv[2].split('.'):
    d = d[int(k)] if isinstance(d, list) else d[k]
print(json.dumps(d))
EOF
}
jeq() { # jeq <jsonpath> <expected-json>
	local got; got=$(jget "$1")
	if [ "$got" = "$2" ]; then ok "$1 == $2"; else bad "$1 == $got (expected $2)"; fi
}
valid_json() { python3 -m json.tool <"$DFC_OUT" >/dev/null 2>&1; }

sandbox_install_cleanup_trap
dfc_build_all || { echo "SMOKE: build failed"; exit 1; }
echo "SMOKE_WORKDIR=$DFC_WORK"

case ${SMOKE_MODE:-} in
fail) echo "SMOKE: forced failure"; exit 1 ;;
hang) echo "SMOKE_HANGING"; sleep 60 & wait $!; exit 0 ;;
esac

ADDR=0155:90:00.0	# the address used in the plan's examples
TS=2026-01-01T00:00:00Z

echo
echo "== (i) platform gate passes with pSeries cpuinfo, EMPTY fake /sys"
sandbox_reset
echo "  cpuinfo platform line: $(grep -E '^platform' "$DFC_WORK/proc/cpuinfo")"
check "cpuinfo has pSeries"        grep -q pSeries "$DFC_WORK/proc/cpuinfo"
check "cpuinfo has no PowerNV"     bash -c '! grep -q PowerNV "$1"' _ "$DFC_WORK/proc/cpuinfo"
check "cpuinfo has no qemu"        bash -c '! grep -q "emulated by qemu" "$1"' _ "$DFC_WORK/proc/cpuinfo"
check "fake sys is empty"          bash -c '[ -z "$(ls -A "$1/sys")" ]' _ "$DFC_WORK"
run_diag_fc -p "$ADDR" -T "$TS" -o -
echo "  exit code: $DFC_RC"
check "exit is not 1"              test "$DFC_RC" -ne 1
check "no 'only supported in PowerVM LPARs'" bash -c '! grep -q "only supported in PowerVM LPARs" "$1"' _ "$DFC_ERR"

echo
echo "== (ii) empty fake /sys: degraded but valid report"
check "exit 0"                     test "$DFC_RC" -eq 0
check "stdout is valid JSON (python3 -m json.tool)" valid_json
jeq ports.0.fc_host_present false
jeq ports.0.pci_function_present false
jeq adapter.vpd_status '"unavailable"'
jeq adapter.location_status '"unavailable"'
check "stderr has 'not in sysfs' warning" grep -q 'not in sysfs' "$DFC_ERR"
echo "  stderr: $(cat "$DFC_ERR")"
echo "  fallback values observed:"
for p in trigger.timestamp adapter.symbolic_name adapter.model adapter.pci_vendor_id \
	 adapter.pci_device_id adapter.pci_subsystem_vendor adapter.pci_subsystem_device \
	 adapter.driver adapter.driver_version adapter.location_code \
	 ports.0.fc_host ports.0.wwpn ports.0.wwnn ports.0.port_state ports.0.port_type \
	 ports.0.port_id ports.0.speed ports.0.supported_speeds ports.0.fabric_name \
	 ports.0.statistics.error_frames ports.0.statistics.dumped_frames \
	 remote_ports mpath_devices; do
	printf '    %-36s %s\n' "$p" "$(jget "$p")"
done

echo
echo "== (iii-a) NEGATIVE CONTROL: a PCI address that really exists on this host"
# Read-only host access: ls and cat of sysfs attributes, nothing else.
REAL=
for d in /sys/bus/pci/devices/*; do
	[ -e "$d" ] || continue
	if [ "$(cat "$d/class" 2>/dev/null)" = 0x0c0400 ]; then REAL=${d##*/}; break; fi
done
[ -n "$REAL" ] || REAL=$(ls /sys/bus/pci/devices 2>/dev/null | head -1)
if [ -z "$REAL" ]; then
	echo "  SKIP: no PCI device on this host"
else
	echo "  host really has $REAL: vendor=$(cat /sys/bus/pci/devices/$REAL/vendor 2>/dev/null)" \
	     "driver=$(basename "$(readlink /sys/bus/pci/devices/$REAL/driver 2>/dev/null)" 2>/dev/null)" \
	     "vpd=$([ -e /sys/bus/pci/devices/$REAL/vpd ] && echo present || echo absent)" \
	     "devspec=$([ -e /sys/bus/pci/devices/$REAL/devspec ] && echo present || echo absent)"
	sandbox_reset
	run_diag_fc -p "$REAL" -T "$TS" -o -
	check "exit 0"                         test "$DFC_RC" -eq 0
	check "valid JSON"                     valid_json
	jeq adapter.pci_vendor_id '"unknown"'
	jeq adapter.pci_device_id '"unknown"'
	jeq adapter.driver '"unknown"'
	jeq adapter.driver_version '"unknown"'
	jeq adapter.vpd_status '"unavailable"'
	jeq adapter.location_status '"unavailable"'
	jeq ports.0.pci_function_present false
	jeq ports.0.fc_host_present false
	check "stderr has 'not in sysfs' for the real address" grep -q "$REAL not in sysfs" "$DFC_ERR"
fi

echo
echo "== (iii-b) minimal fixture: the work dir sys IS read"
# 1) Address that does not exist on the host at all.
FAKE=0199:aa:00.0
check "address $FAKE does not exist on the host" test ! -e "/sys/bus/pci/devices/$FAKE"
sandbox_reset
mkdir -p "$DFC_WORK/sys/bus/pci/devices/$FAKE"
printf '0x10df\n' >"$DFC_WORK/sys/bus/pci/devices/$FAKE/vendor"
run_diag_fc -p "$FAKE" -T "$TS" -o -
check "exit 0"                             test "$DFC_RC" -eq 0
check "valid JSON"                         valid_json
jeq adapter.pci_vendor_id '"0x10df"'
jeq ports.0.pci_function_present true
jeq adapter.pci_device_id '"unknown"'
check "no 'not in sysfs' warning now"      bash -c '! grep -q "not in sysfs" "$1"' _ "$DFC_ERR"
# 2) Same address as the real host adapter, but with a value the host does not
#    have: the fixture value must win over the host's real 0x10df.
if [ -n "$REAL" ]; then
	sandbox_reset
	mkdir -p "$DFC_WORK/sys/bus/pci/devices/$REAL"
	printf '0xabcd\n' >"$DFC_WORK/sys/bus/pci/devices/$REAL/vendor"
	run_diag_fc -p "$REAL" -T "$TS" -o -
	echo "  host vendor for $REAL is $(cat /sys/bus/pci/devices/$REAL/vendor 2>/dev/null); fixture says 0xabcd"
	jeq adapter.pci_vendor_id '"0xabcd"'
	jeq adapter.pci_device_id '"unknown"'
	jeq adapter.driver '"unknown"'
fi

echo
echo "== (iv) gate-fails control: cpuinfo without pSeries"
sandbox_reset
sandbox_write_cpuinfo 'platform	: SomethingElse'
run_diag_fc -p "$ADDR" -T "$TS" -o -
echo "  exit code: $DFC_RC; stderr: $(cat "$DFC_ERR")"
check "exit 1"                             test "$DFC_RC" -eq 1
check "stderr says only supported in PowerVM LPARs" grep -q 'is only supported in PowerVM LPARs' "$DFC_ERR"
check "stdout is empty"                    test ! -s "$DFC_OUT"
# Also: PowerNV and qemu cpuinfo are rejected, and a missing cpuinfo too.
sandbox_write_cpuinfo 'platform	: PowerNV'
run_diag_fc -p "$ADDR" -o -;  check "PowerNV cpuinfo -> exit 1" test "$DFC_RC" -eq 1
sandbox_write_cpuinfo 'platform	: pSeries (emulated by qemu)'
run_diag_fc -p "$ADDR" -o -;  check "qemu cpuinfo -> exit 1"    test "$DFC_RC" -eq 1
rm -f "$DFC_WORK/proc/cpuinfo"
run_diag_fc -p "$ADDR" -o -;  check "missing cpuinfo -> exit 1" test "$DFC_RC" -eq 1

echo
echo "== (v) sandbox helpers"
sandbox_reset
sandbox_write_config 'MPATH_ENABLED=0'
check "config file written under work dir" grep -q '^MPATH_ENABLED=0$' "$DFC_WORK/etc/ppc64-diag/diag_fc.config"
sandbox_reset
check "sandbox_reset wipes the config"     test ! -e "$DFC_WORK/etc/ppc64-diag"
check "sandbox_reset rewrites cpuinfo"     grep -q pSeries "$DFC_WORK/proc/cpuinfo"
# The guard must refuse anything that is not /tmp/dfc.*; use paths that do not
# exist so that nothing can be touched even if the guard were broken.
for bogus in /tmp/notdfc.guard "" /nonexistent/dfc.guard; do
	if ( DFC_WORK=$bogus; sandbox_reset ) 2>/dev/null; then
		bad "guard accepted DFC_WORK='$bogus'"
	else
		ok "guard refuses DFC_WORK='$bogus'"
	fi
done

echo
echo "SMOKE child: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
