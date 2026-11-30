#!/bin/bash
# cases/19-empty-attributes.sh - Sysfs attribute files are empty (0 bytes)

fx_build_baseline
# Truncate some key attributes
fx_set_attr_raw devices/pci0155:90/0155:90:00.0/vendor ""
fx_set_attr_raw devices/pci0155:90/0155:90:00.0/device ""
fx_set_attr_raw devices/pci0155:90/0155:90:00.0/host1/fc_host/host1/port_name ""
fx_set_attr_raw devices/pci0155:90/0155:90:00.0/host1/fc_host/host1/speed ""

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "empty attributes" -T 2026-01-01T00:00:00Z -o -
