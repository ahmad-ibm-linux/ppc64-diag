#!/bin/bash
# lib/fixture.sh - generate fake sysfs, device-tree and VPD fixtures under
# $DFC_WORK/sys for diag_fc.
#
# Source it after lib/sandbox.sh (it uses sandbox__check_work). Sourcing
# defines functions only; no variable is set and no trap is installed.
#
# Safety: every function writes only under $DFC_WORK/sys and refuses any
# other path. Every symlink is RELATIVE. fx_check_symlinks is the guard that
# enforces this and must pass before a case runs.
#
# ----------------------------------------------------------------------------
# API (all names prefixed fx_; defaults are documented per function)
#
#   fx_build_baseline
#       Healthy two-function adapter 0155:90:00.{0,1} (see "Baseline" below).
#       Call sandbox_reset first; it does not wipe sys/.
#   fx_rm PATH...
#       rm -rf of PATH, relative to sys/ (or absolute under $DFC_WORK/sys).
#       Refuses "..", trailing "/" and anything outside sys/.
#   fx_set_attr PATH VALUE
#       Write VALUE followed by a newline (sysfs-style attribute).
#   fx_set_attr_raw PATH PRINTF_FMT
#       printf %b expansion of PRINTF_FMT, no newline added (NULs, control
#       bytes, missing trailing newline; e.g. 'abc\x00').
#   fx_add_pci_func BDF [CLASS=0x0c0400] [DEVSPEC=/pci@800000020000155/pci@0/fibre-channel@<fn>]
#       PCI function directory with class, vendor, device, subsystem_vendor,
#       subsystem_device, devspec and a driver symlink to lpfc; creates the
#       bus/pci/devices/<BDF> symlink. No vpd, no fc_host.
#   fx_add_fc_host N BDF
#       fc_host hostN wired to the function BDF (requires fx_add_pci_func BDF).
#       Attributes: port_name, node_name, port_state, port_type, port_id,
#       speed, supported_speeds, fabric_name, symbolic_name, statistics/.
#       Override by fx_set_attr class/fc_host/hostN/<attr> VALUE.
#   fx_add_rport H B I [key=value ...]
#       class/fc_remote_ports/rport-H:B-I. Keys: port_id port_name
#       port_state roles. Defaults are fixture-only values.
#   fx_add_dm N SLAVE BDF
#       block/dm-N/slaves/SLAVE -> relative link to a block dir under BDF
#       (requires fx_add_pci_func BDF).
#   fx_vpd_default BDF
#       Valid VPD (identifier + VPD-R + end) for BDF's vpd file.
#   fx_vpd_write PATH STREAM
#       Write an escape stream (printf %b syntax) to PATH under sys/.
#   fx_vpd_id STRING          -> escape stream: tag 0x82, LE16 length, STRING
#   fx_vpd_section TAG CONTENT [DECLARED_LEN]
#                             -> TAG (e.g. '\x90'), LE16 DECLARED_LEN (default
#                                real byte count of CONTENT), CONTENT
#   fx_vpd_r CONTENT [DECLARED_LEN]    -> fx_vpd_section '\x90' ...
#   fx_vpd_kw KW VALUE [DECLARED_LEN]  -> KW (2 bytes), 1-byte length, VALUE
#   fx_vpd_end                -> '\x78'
#       VPD helpers print escape streams (plain ASCII, printf %b syntax) so
#       they can be concatenated with $(...). Use DECLARED_LEN to inject lies.
#   fx_check_symlinks         -> guard: every symlink under sys/ is relative and
#                                resolves inside $DFC_WORK. Non-zero on failure.
#
# Baseline (fx_build_baseline), addresses from the plan:
#   adapter 0155:90:00.0  host1   (trigger, function 0)
#   adapter 0155:90:00.1  host2   (sibling FC function)
#   rports: rport-1:0-0, rport-1:0-1 (host1), rport-2:0-0 (host2)
#   dm-0 slaves sdb, dm-1 slaves sdc (both under 0155:90:00.0)
#   driver lpfc 14.4.0.5, devspec and ibm,loc-code for .0 only
#
# Layout (real sysfs is mirrored in shape, shortened):
#   sys/devices/pci<DOM>:<BUS>/<BDF>/                   PCI function dir (real)
#   sys/devices/pci<DOM>:<BUS>/<BDF>/host<N>/fc_host/host<N>/   fc_host dir (real)
#       device -> ../../..            (the PCI function dir)
#       statistics/                   (error_frames, dumped_frames)
#   sys/devices/pci<DOM>:<BUS>/<BDF>/block/<sdX>/      slave block dir (real)
#   sys/bus/pci/devices/<BDF>  -> ../../../devices/pci<DOM>:<BUS>/<BDF>
#   sys/bus/pci/drivers/lpfc/                           driver dir
#   sys/class/fc_host/host<N> -> ../../devices/pci<DOM>:<BUS>/<BDF>/host<N>/fc_host/host<N>
#   sys/class/fc_remote_ports/rport-H:B-I/              plain dir (not symlinked)
#   sys/block/dm-N/slaves/<sdX> -> ../../../devices/pci<DOM>:<BUS>/<BDF>/block/<sdX>
#   sys/module/lpfc/version
#   sys/firmware/devicetree/base<devspec>/ibm,loc-code
#
# Fixture-only values (not copied from a real adapter): device 0xf100,
# subsystem 0x10df/0xfc00, WWPN 0x10000090fa00000N, FN 00ML123.
# ----------------------------------------------------------------------------

# fx__require: refuse unless DFC_WORK is a plausible work dir (sandbox.sh).
fx__require() {
	sandbox__check_work || return 1
	mkdir -p -- "$DFC_WORK/sys"
}

# fx__abs PATH: print the absolute path under $DFC_WORK/sys, or fail.
# PATH is relative to sys/ or absolute under $DFC_WORK/sys.
fx__abs() {
	local p=$1
	case $p in
	/*) ;;
	*) p=$DFC_WORK/sys/$p ;;
	esac
	case $p in
	*/|*/..|*/../*|*/.|*/./*|'') echo "fixture: refusing path '$1'" >&2; return 1 ;;
	esac
	case $p in
	"$DFC_WORK/sys/"?*) printf '%s\n' "$p" ;;
	*) echo "fixture: refusing path outside sys/: '$1'" >&2; return 1 ;;
	esac
}

# fx__bdf_ok BDF: DDDD:BB:DD.F with hex digits.
fx__bdf_ok() {
	case $1 in
	[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]:[0-9a-fA-F][0-9a-fA-F]:[0-9a-fA-F][0-9a-fA-F].[0-7]) return 0 ;;
	*) echo "fixture: bad PCI address '$1'" >&2; return 1 ;;
	esac
}

# fx__pci_rel BDF: "pci<DOM>:<BUS>/<BDF>" (path below sys/devices).
fx__pci_rel() {
	local dom=${1%%:*} rest=${1#*:}
	printf 'pci%s:%s/%s\n' "$dom" "${rest%%:*}" "$1"
}

# fx__pci_dir BDF: absolute real PCI function directory.
fx__pci_dir() {
	printf '%s/sys/devices/%s\n' "$DFC_WORK" "$(fx__pci_rel "$1")"
}

# fx__blen STREAM: number of bytes STREAM expands to (printf %b).
fx__blen() { printf '%b' "$1" | wc -c | tr -d ' '; }

# fx__le16 N: escape stream for N as little-endian 16-bit.
fx__le16() {
	printf '\\x%02x\\x%02x' $(($1 & 255)) $((($1 >> 8) & 255))
}

# ----------------------------------------------------------------- mutators --

fx_rm() {
	fx__require || return 1
	local p abs
	for p in "$@"; do
		abs=$(fx__abs "$p") || return 1
		rm -rf -- "$abs" || return 1
	done
}

fx_set_attr() {
	fx__require || return 1
	local abs
	abs=$(fx__abs "$1") || return 1
	printf '%s\n' "${2-}" >"$abs"
}

fx_set_attr_raw() {
	fx__require || return 1
	local abs
	abs=$(fx__abs "$1") || return 1
	printf '%b' "${2-}" >"$abs"
}

fx_add_pci_func() {
	fx__require || return 1
	local bdf=$1 class=${2:-0x0c0400} fn d dom bus
	fx__bdf_ok "$bdf" || return 1
	fn=${bdf##*.}
	d=$(fx__pci_dir "$bdf")
	dom=${bdf%%:*}; bus=${bdf#*:}; bus=${bus%%:*}
	mkdir -p -- "$d" "$DFC_WORK/sys/bus/pci/devices" "$DFC_WORK/sys/bus/pci/drivers/lpfc" || return 1
	printf '%s\n' "$class"     >"$d/class"
	printf '%s\n' 0x10df       >"$d/vendor"
	printf '%s\n' 0xf100       >"$d/device"
	printf '%s\n' 0x10df       >"$d/subsystem_vendor"
	printf '%s\n' 0xfc00       >"$d/subsystem_device"
	printf '%s\n' "${3:-/pci@800000020000155/pci@0/fibre-channel@$fn}" >"$d/devspec"
	ln -sfn -- "../../../bus/pci/drivers/lpfc" "$d/driver" || return 1
	ln -sfn -- "../../../devices/pci$dom:$bus/$bdf" "$DFC_WORK/sys/bus/pci/devices/$bdf" || return 1
}

fx_add_fc_host() {
	fx__require || return 1
	local n=$1 bdf=$2 d h dom bus
	case $n in ''|*[!0-9]*) echo "fixture: bad host number '$n'" >&2; return 1 ;; esac
	fx__bdf_ok "$bdf" || return 1
	d=$(fx__pci_dir "$bdf")
	[ -d "$d" ] || { echo "fixture: fx_add_fc_host: $bdf has no PCI function (call fx_add_pci_func first)" >&2; return 1; }
	dom=${bdf%%:*}; bus=${bdf#*:}; bus=${bus%%:*}
	h=$d/host$n/fc_host/host$n
	mkdir -p -- "$h/statistics" "$DFC_WORK/sys/class/fc_host" || return 1
	printf '0x10000090fa%06x\n' "$n" >"$h/port_name"
	printf '0x20000090fa%06x\n' "$n" >"$h/node_name"
	printf 'Online\n'                  >"$h/port_state"
	printf 'NPort (fabric via point-to-point)\n' >"$h/port_type"
	printf '0x%06x\n' $((0x010000 + n * 0x100)) >"$h/port_id"
	printf '16 Gbit\n'                 >"$h/speed"
	printf '16 Gbit, 32 Gbit\n'        >"$h/supported_speeds"
	printf '0x100000051e0f1234\n'      >"$h/fabric_name"
	printf 'Emulex LPe38102-P FV14.2.624.10 DV14.4.0.5\n' >"$h/symbolic_name"
	printf '12\n'                      >"$h/statistics/error_frames"
	printf '3\n'                       >"$h/statistics/dumped_frames"
	ln -sfn -- "../../.." "$h/device" || return 1
	ln -sfn -- "../../devices/pci$dom:$bus/$bdf/host$n/fc_host/host$n" \
		"$DFC_WORK/sys/class/fc_host/host$n" || return 1
}

fx_add_rport() {
	fx__require || return 1
	local h=$1 b=$2 i=$3 dir kv k v
	[ $# -ge 3 ] || { echo "fixture: fx_add_rport needs H B I" >&2; return 1; }
	case $h in ''|*[!0-9]*) echo "fixture: rport H must be a number" >&2; return 1 ;; esac
	case $b in ''|*[!0-9]*) echo "fixture: rport B must be a number" >&2; return 1 ;; esac
	case $i in ''|*[!0-9]*) echo "fixture: rport I must be a number" >&2; return 1 ;; esac
	dir=$DFC_WORK/sys/class/fc_remote_ports/rport-$h:$b-$i
	mkdir -p -- "$dir" || return 1
	printf '0x010f00\n'           >"$dir/port_id"
	printf '0x500a0990a0000000\n' >"$dir/port_name"
	printf 'Online\n'             >"$dir/port_state"
	printf 'FCP Target\n'         >"$dir/roles"
	shift 3
	for kv in "$@"; do
		k=${kv%%=*}; v=${kv#*=}
		case $k in
		port_id|port_name|port_state|roles) printf '%s\n' "$v" >"$dir/$k" ;;
		*) echo "fixture: fx_add_rport: unknown key '$k'" >&2; return 1 ;;
		esac
	done
}

fx_add_dm() {
	fx__require || return 1
	local n=$1 slave=$2 bdf=$3 d tgt
	case $n in ''|*[!0-9]*) echo "fixture: bad dm number '$n'" >&2; return 1 ;; esac
	fx__bdf_ok "$bdf" || return 1
	d=$(fx__pci_dir "$bdf")
	[ -d "$d" ] || { echo "fixture: fx_add_dm: $bdf has no PCI function" >&2; return 1; }
	case $slave in ''|*/*|.|..) echo "fixture: bad slave name '$slave'" >&2; return 1 ;; esac
	tgt=$d/block/$slave
	mkdir -p -- "$tgt" "$DFC_WORK/sys/block/dm-$n/slaves" || return 1
	ln -sfn -- "../../../devices/$(fx__pci_rel "$bdf")/block/$slave" \
		"$DFC_WORK/sys/block/dm-$n/slaves/$slave" || return 1
}

# ---------------------------------------------------------------- VPD ------

# fx_vpd_id STRING: identifier string resource (tag 0x82).
fx_vpd_id() {
	printf '\\x82%s%s' "$(fx__le16 "$(fx__blen "$1")")" "$1"
}

# fx_vpd_section TAG CONTENT [DECLARED_LEN]: large resource with a 2-byte
# length. TAG is an escape such as '\x90'.
fx_vpd_section() {
	local len=${3:-$(fx__blen "$2")}
	printf '%s%s%s' "$1" "$(fx__le16 "$len")" "$2"
}

fx_vpd_r() { fx_vpd_section '\x90' "$1" "${2:-}"; }

# fx_vpd_kw KW VALUE [DECLARED_LEN]: one VPD-R keyword record.
fx_vpd_kw() {
	local len=${3:-$(fx__blen "$2")}
	printf '%s\\x%02x%s' "$1" $((len & 255)) "$2"
}

fx_vpd_end() { printf '\\x78'; }

fx_vpd_write() {
	fx__require || return 1
	local abs
	abs=$(fx__abs "$1") || return 1
	printf '%b' "$2" >"$abs"
}

fx_vpd_default() {
	local bdf=$1 stream
	fx__bdf_ok "$bdf" || return 1
	stream=$(fx_vpd_id 'LPe38102-P')$(fx_vpd_r \
		"$(fx_vpd_kw PN 03HD016)$(fx_vpd_kw FN 00ML123)$(fx_vpd_kw SN Y050HY1CR00A)$(fx_vpd_kw EC P45971)$(fx_vpd_kw FC EN1N)$(fx_vpd_kw VH 2CFD)$(fx_vpd_kw V0 FP15162532)")$(fx_vpd_end)
	fx_vpd_write "devices/$(fx__pci_rel "$bdf")/vpd" "$stream"
}

# ------------------------------------------------------------ baseline -----

fx_build_baseline() {
	fx__require || return 1
	local a0=0155:90:00.0 a1=0155:90:00.1 loc=firmware/devicetree/base/pci@800000020000155/pci@0/fibre-channel@0
	fx_add_pci_func "$a0" 0x0c0400 /pci@800000020000155/pci@0/fibre-channel@0 || return 1
	fx_add_fc_host 1 "$a0" || return 1
	fx_add_pci_func "$a1" 0x0c0400 || return 1
	fx_add_fc_host 2 "$a1" || return 1
	fx_add_rport 1 0 0 port_id=0x010f00 port_name=0x500a0990a0000001 || return 1
	fx_add_rport 1 0 1 port_id=0x010f01 port_name=0x500a0990a0000002 || return 1
	fx_add_rport 2 0 0 port_id=0x020f00 port_name=0x500a0990a0000003 || return 1
	fx_add_dm 0 sdb "$a0" || return 1
	fx_add_dm 1 sdc "$a0" || return 1
	mkdir -p -- "$DFC_WORK/sys/module/lpfc" || return 1
	fx_set_attr module/lpfc/version 14.4.0.5 || return 1
	fx_vpd_default "$a0" || return 1
	fx_vpd_default "$a1" || return 1
	mkdir -p -- "$DFC_WORK/sys/$loc" || return 1
	fx_set_attr_raw "$loc/ibm,loc-code" 'U78DA.ND0.WZS0001-P1-C5-T1\x00' || return 1
}

# ------------------------------------------------------------ guard --------

# fx_check_symlinks: every symlink under sys/ must be relative and must
# resolve (lexically or through existing links; dangling is allowed) to a
# path under $DFC_WORK. Prints a summary. Returns non-zero on any violation.
fx_check_symlinks() {
	sandbox__check_work || return 1
	command -v realpath >/dev/null 2>&1 || { echo "fixture: realpath not found" >&2; return 1; }
	local root=$DFC_WORK/sys l t r n=0 bad=0
	[ -d "$root" ] || { echo "fixture: no sys/ to check"; return 0; }
	while IFS= read -r -d '' l; do
		n=$((n + 1))
		t=$(readlink -- "$l")
		case $t in
		/*) echo "fixture: ABSOLUTE symlink ${l#"$DFC_WORK"/} -> $t" >&2; bad=$((bad + 1)); continue ;;
		esac
		r=$(realpath -m -- "$l")
		case $r in
		"$DFC_WORK"/*) ;;
		*) echo "fixture: symlink ${l#"$DFC_WORK"/} escapes work dir -> $r" >&2; bad=$((bad + 1)) ;;
		esac
	done < <(find "$root" -type l -print0)
	if [ "$bad" -ne 0 ]; then
		echo "fixture: symlink guard FAILED: $bad of $n link(s)" >&2
		return 1
	fi
	echo "fixture: symlink guard OK ($n link(s))"
}
