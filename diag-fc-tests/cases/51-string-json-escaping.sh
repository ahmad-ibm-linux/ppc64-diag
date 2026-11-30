#!/bin/bash
# cases/51-string-json-escaping.sh - Embedded quotes, backslashes, tabs, and control characters

fx_build_baseline
# Set reason and attributes containing JSON special chars: ", \, \t, \n
reason_str='Error: "device failed" \ path: C:\test	tabbed
newline'
fx_set_attr devices/pci0155:90/0155:90:00.0/host1/fc_host/host1/port_state 'State "with quotes" and \ backslash'

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "$reason_str" -T 2026-01-01T00:00:00Z -o -
