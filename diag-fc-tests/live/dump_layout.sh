#!/bin/bash
# live/dump_layout.sh - dump normalized sysfs topology of a real FC adapter for fixture fidelity comparison
#
# Usage:
#   ./dump_layout.sh <pci_bdf> [output_file]
#
# Example:
#   ./dump_layout.sh 0155:90:00.0 /tmp/real_layout.txt

set -euo pipefail

if [ $# -lt 1 ]; then
	echo "Usage: $0 <pci_bdf> [output_file]" >&2
	exit 1
fi

BDF=$1
OUT_FILE=${2:-/dev/stdout}

exec >"$OUT_FILE"

echo "================================================================"
echo "  Live Sysfs Topology Dump for $BDF"
echo "  Date: $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
echo "================================================================"

PCI_DIR="/sys/bus/pci/devices/$BDF"
if [ ! -d "$PCI_DIR" ]; then
	echo "Error: $PCI_DIR does not exist." >&2
	exit 1
fi

echo "--- 1. PCI Function Attributes ---"
for attr in vendor device subsystem_vendor subsystem_device class devspec; do
	if [ -f "$PCI_DIR/$attr" ]; then
		val=$(cat "$PCI_DIR/$attr")
		echo "  $attr: $val"
	fi
done

if [ -L "$PCI_DIR/driver" ]; then
	drv_tgt=$(readlink "$PCI_DIR/driver")
	echo "  driver link: $drv_tgt"
	drv_name=$(basename "$drv_tgt")
	if [ -f "/sys/module/$drv_name/version" ]; then
		echo "  driver version: $(cat "/sys/module/$drv_name/version")"
	fi
fi

echo ""
echo "--- 2. Associated FC Hosts ---"
for h in /sys/class/fc_host/host*; do
	[ -e "$h" ] || continue
	if [ -L "$h/device" ]; then
		resolved=$(realpath "$h/device" 2>/dev/null || true)
		if [[ "$resolved" == *"$BDF"* ]]; then
			hname=$(basename "$h")
			echo "  [$hname]"
			for hattr in port_name node_name port_state port_type port_id speed supported_speeds fabric_name symbolic_name; do
				if [ -f "$h/$hattr" ]; then
					echo "    $hattr: $(cat "$h/$hattr" 2>/dev/null || echo '<unreadable>')"
				fi
			done
		fi
	fi
done

echo ""
echo "--- 3. Device Tree Location Code ---"
if [ -f "$PCI_DIR/devspec" ]; then
	ds=$(cat "$PCI_DIR/devspec")
	loc_file="/sys/firmware/devicetree/base$ds/ibm,loc-code"
	if [ -f "$loc_file" ]; then
		echo "  devspec: $ds"
		echo "  ibm,loc-code: $(tr -d '\0' <"$loc_file")"
	fi
fi

echo ""
echo "--- 4. VPD Summary ---"
if [ -f "$PCI_DIR/vpd" ]; then
	echo "  vpd size: $(stat -c %s "$PCI_DIR/vpd") bytes"
	echo "  vpd header (first 32 bytes hex):"
	hexdump -C -n 32 "$PCI_DIR/vpd" | sed 's/^/    /'
fi

echo "================================================================"
