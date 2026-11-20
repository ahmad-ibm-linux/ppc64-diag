#!/bin/bash
# lib/fixture_selftest.sh - proves lib/fixture.sh builds what diag_fc reads and
# that each mutator changes the JSON the way later cases will assume.
#
#   DIAG_FC_SRC=/root/ppc64-diag lib/fixture_selftest.sh
#
# Temporary (sub-task 3). Writes only under the mktemp work dir. Host access is
# read-only and not needed by these checks.

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/build.sh"
. "$HERE/sandbox.sh"
. "$HERE/fixture.sh"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  PASS: $*"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL: $*"; }
check() { local d=$1; shift; if "$@"; then ok "$d"; else bad "$d"; fi; }

# jget PATH: print one value of $DFC_OUT as JSON (ports.0.x, remote_ports.1.y).
jget() {
	python3 - "$DFC_OUT" "$1" <<'EOF'
import json, sys
d = json.load(open(sys.argv[1]))
for k in sys.argv[2].split('.'):
    d = d[int(k)] if isinstance(d, list) else d[k]
print(json.dumps(d))
EOF
}
jeq() { # jeq PATH EXPECTED_JSON
	local got; got=$(jget "$1" 2>/dev/null) || got="<missing>"
	if [ "$got" = "$2" ]; then ok "$1 == $2"; else bad "$1 == $got (expected $2)"; fi
}
jlen() { # jlen PATH N: length of a JSON array
	local got; got=$(jget "$1" 2>/dev/null | python3 -c 'import json,sys;print(len(json.load(sys.stdin)))' 2>/dev/null) || got="<missing>"
	if [ "$got" = "$2" ]; then ok "len($1) == $2"; else bad "len($1) == $got (expected $2)"; fi
}
valid_json() { python3 -m json.tool <"$DFC_OUT" >/dev/null 2>&1; }
run() { # run: fresh run of diag_fc against 0155:90:00.0 with a pinned timestamp
	run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r baseline -T 2026-01-01T00:00:00Z -o -
}
expect_clean() { # expect_clean LABEL: rc 0, valid JSON, empty stderr
	if [ "$DFC_RC" -eq 0 ] && valid_json && [ ! -s "$DFC_ERR" ]; then ok "$1: rc 0, valid JSON, empty stderr"
	else bad "$1: rc=$DFC_RC stderr=$(cat "$DFC_ERR")"; fi
}
# expect_guard LABEL: the guard must FAIL on the current tree.
expect_guard_fails() {
	if fx_check_symlinks >/dev/null 2>"$DFC_WORK/out/guard.err"; then bad "$1: guard accepted a bad tree"
	else ok "$1: guard rejected the tree ($(head -1 "$DFC_WORK/out/guard.err"))"; fi
}

sandbox_install_cleanup_trap
dfc_build_all >/dev/null || { echo "SELFTEST: build failed"; exit 1; }
echo "SELFTEST_WORKDIR=$DFC_WORK"

echo
echo "== (1) baseline: every field diag_fc reads comes out as designed"
sandbox_reset
fx_build_baseline || { echo "baseline build failed"; exit 1; }
check "symlink guard passes on the baseline" fx_check_symlinks
run; expect_clean "baseline"
jeq schema_version '"1.0"'
jeq trigger.timestamp '"2026-01-01T00:00:00Z"'
jeq adapter.pci_vendor_id '"0x10df"'
jeq adapter.pci_device_id '"0xf100"'
jeq adapter.pci_subsystem_vendor '"0x10df"'
jeq adapter.pci_subsystem_device '"0xfc00"'
jeq adapter.driver '"lpfc"'
jeq adapter.driver_version '"14.4.0.5"'
jeq adapter.symbolic_name '"Emulex LPe38102-P FV14.2.624.10 DV14.4.0.5"'
jeq adapter.location_code '"U78DA.ND0.WZS0001-P1-C5-T1"'
jeq adapter.location_status '"collected"'
jeq adapter.vpd_status '"collected"'
jeq adapter.vpd.part_number '"03HD016"'
jeq adapter.vpd.fru_part_number '"00ML123"'
jeq adapter.vpd.serial_number '"Y050HY1CR00A"'
jeq adapter.vpd.ccin '"2CFD"'
jeq adapter.vpd.feature_code '"EN1N"'
jeq adapter.vpd.firmware_level '"FP15162532"'
jeq adapter.vpd.ec_level '"P45971"'
jlen ports 2
jeq ports.0.pci_function '"0155:90:00.0"'
jeq ports.0.fc_host '"host1"'
jeq ports.0.pci_function_present true
jeq ports.0.fc_host_present true
jeq ports.0.wwpn '"0x10000090fa000001"'
jeq ports.0.wwnn '"0x20000090fa000001"'
jeq ports.0.port_state '"Online"'
jeq ports.0.port_id '"0x010100"'
jeq ports.0.speed '"16 Gbit"'
jeq ports.0.fabric_name '"0x100000051e0f1234"'
jeq ports.0.statistics.error_frames '"12"'
jeq ports.0.statistics.dumped_frames '"3"'
jeq ports.1.pci_function '"0155:90:00.1"'
jeq ports.1.fc_host '"host2"'
jeq ports.1.wwpn '"0x10000090fa000002"'
jeq ports.1.port_id '"0x010200"'
jlen remote_ports 3
jeq remote_ports.0.port_id '"0x010f00"'
jeq remote_ports.2.port_name '"0x500a0990a0000003"'
jlen mpath_devices 2
jeq mpath_devices.0.dm_name '"dm-0"'
jeq mpath_devices.0.dev_name '"sdb"'
jeq mpath_devices.1.dev_name '"sdc"'

echo
echo "== (2) mutators: each one changes the JSON as later cases will assume"
sandbox_reset; fx_build_baseline
sandbox_reset; fx_build_baseline
fx_rm devices/pci0155:90/0155:90:00.0/driver
run; expect_clean "no driver symlink"
jeq adapter.driver '"unknown"'
jeq adapter.driver_version '"unknown"'   # no driver name, so /sys/module/unknown/version is read and missing

sandbox_reset; fx_build_baseline
fx_rm class/fc_host/host1
run; expect_clean "fc_host symlink removed"
jeq ports.0.fc_host_present false
jeq ports.0.fc_host '"unknown"'
jeq ports.1.fc_host_present true
jlen remote_ports 1

sandbox_reset; fx_build_baseline
fx_rm firmware/devicetree/base/pci@800000020000155/pci@0/fibre-channel@0
run; expect_clean "devspec target node removed"
jeq adapter.location_status '"unavailable"'
jeq adapter.location_code '"unknown"'

sandbox_reset; fx_build_baseline
fx_rm devices/pci0155:90/0155:90:00.0/vpd
run; expect_clean "vpd removed"
jeq adapter.vpd_status '"unavailable"'
jeq adapter.vpd.part_number '""'

sandbox_reset; fx_build_baseline
fx_set_attr devices/pci0155:90/0155:90:00.0/host1/fc_host/host1/symbolic_name \
	"$(printf 'X%.0s' $(seq 1 300))"
run; expect_clean "over-long symbolic_name"
jeq adapter.symbolic_name "\"$(printf 'X%.0s' $(seq 1 255))\""

sandbox_reset; fx_build_baseline
fx_add_pci_func 0155:90:00.2 0x020000
run; expect_clean "non-FC sibling (class 0x0200)"
jlen ports 2
jeq ports.1.pci_function '"0155:90:00.1"'

sandbox_reset; fx_build_baseline
fx_add_pci_func 0155:90:00.2 0x0c0400
fx_add_fc_host 3 0155:90:00.2
run; expect_clean "extra FC sibling 0155:90:00.2"
jlen ports 3
jeq ports.2.pci_function '"0155:90:00.2"'
jeq ports.2.fc_host '"host3"'
jeq ports.2.fc_host_present true

sandbox_reset; fx_build_baseline
fx_add_rport 9 0 7
run; expect_clean "rport on host9 (no such host)"
jlen remote_ports 3

sandbox_reset; fx_build_baseline
fx_add_dm 2 sdd 0155:90:00.1
run; expect_clean "dm over the sibling function (.1)"
jlen mpath_devices 3
jeq mpath_devices.2.dm_name '"dm-2"'
jeq mpath_devices.2.dev_name '"sdd"'

sandbox_reset; fx_build_baseline
fx_add_pci_func 0199:aa:00.0
fx_add_dm 3 sdz 0199:aa:00.0
run; expect_clean "dm over an unrelated adapter (0199:aa:00.0) excluded"
jlen mpath_devices 2

echo
echo "== (3) VPD helpers: declared-length and tag edge cases (observed, recorded)"
vpd_expect() { # vpd_expect LABEL STREAM STATUS: run and pin observed vpd_status
	vpd_case "$1" "$2" >/dev/null
	local got; got=$(jget adapter.vpd_status 2>/dev/null)
	if [ "$got" = "\"$3\"" ]; then ok "VPD [$1] vpd_status == $3"; else bad "VPD [$1] vpd_status == $got (expected $3)"; fi
}
vpd_case() { # vpd_case LABEL STREAM
	sandbox_reset; fx_build_baseline
	fx_vpd_write devices/pci0155:90/0155:90:00.0/vpd "$2"
	run
	echo "  observed [$1]: rc=$DFC_RC vpd_status=$(jget adapter.vpd_status 2>/dev/null)" \
		"stderr=$(cat "$DFC_ERR")"
	jget adapter.vpd 2>/dev/null | sed 's/^/    vpd: /'
}
vpd_expect "valid default" "$(fx_vpd_id 'LPe38102-P')$(fx_vpd_r "$(fx_vpd_kw PN 03HD016)$(fx_vpd_kw SN Y050HY1CR00A)")$(fx_vpd_end)" collected
vpd_expect "duplicate keyword PN" "$(fx_vpd_id 'x')$(fx_vpd_r "$(fx_vpd_kw PN AAAA)$(fx_vpd_kw PN BBBB)")$(fx_vpd_end)" collected
vpd_expect "unknown tag 0x00" "$(fx_vpd_id 'x')\\x00\\x00$(fx_vpd_end)" parse_error
vpd_expect "missing end tag" "$(fx_vpd_id 'x')$(fx_vpd_r "$(fx_vpd_kw PN AAAA)")" parse_error
vpd_expect "VPD-R declared length too long" "$(fx_vpd_id 'x')$(fx_vpd_r "$(fx_vpd_kw PN AAAA)" 200)$(fx_vpd_end)" parse_error
vpd_expect "keyword length 255 (clamped to 254)" "$(fx_vpd_id 'x')$(fx_vpd_r "$(fx_vpd_kw PN "$(printf 'Q%.0s' $(seq 1 255))" 255)")$(fx_vpd_end)" parse_error

echo
echo "== (4) symlink guard catches absolute and escaping links"
sandbox_reset; fx_build_baseline
ln -s /sys/bus/pci/devices/0155:90:00.0 "$DFC_WORK/sys/class/absolute_trap"
expect_guard_fails "absolute symlink"
rm -f "$DFC_WORK/sys/class/absolute_trap"
ln -s ../../../../../../../../../../../../etc/passwd "$DFC_WORK/sys/class/escape_trap"
expect_guard_fails "relative symlink escaping the work dir"
rm -f "$DFC_WORK/sys/class/escape_trap"
check "guard passes again after cleanup" fx_check_symlinks

echo
echo "== (5) refusals: helpers never write outside sys/"
for bad in "/etc/passwd" "../x" "devices/../../x" "" "/tmp/notdfc.guard"; do
	if ( fx_rm "$bad" ) 2>/dev/null; then bad "fx_rm accepted '$bad'"; else ok "fx_rm refuses '$bad'"; fi
done
check "bad BDF refused" bash -c '! ( fx_add_pci_func 0155:90:00 ) 2>/dev/null'
check "bad rport key refused" bash -c '! ( fx_add_rport 1 0 0 bogus=1 ) 2>/dev/null'

echo
echo "SELFTEST: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
