#!/bin/bash
# cases/50-string-overlong-attributes.sh - Attribute longer than its buffer
#
# Finding: Overlong attribute (e.g. symbolic_name > 255 chars) is silently truncated without a marker.
KNOWN_FINDING="FINDING-05"

fx_build_baseline
# Create a 300-char symbolic_name
long_sym=$(printf 'S%.0s' {1..300})
fx_set_attr devices/pci0155:90/0155:90:00.0/host1/fc_host/host1/symbolic_name "$long_sym"

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "overlong sym name" -T 2026-01-01T00:00:00Z -o -
