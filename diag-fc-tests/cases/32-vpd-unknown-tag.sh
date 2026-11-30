#!/bin/bash
# cases/32-vpd-unknown-tag.sh - Unknown VPD resource tag (e.g. 0x00 padding or 0xFF)
#
# Finding: Unknown tag halts parsing and sets parse_error, retaining earlier fields.
KNOWN_FINDING="FINDING-04"

fx_build_baseline
# Valid ID + valid PN + unknown tag 0x00 + garbage
stream=$(fx_vpd_id "TestAdapter")$(fx_vpd_r "$(fx_vpd_kw PN "03HD016")")'\x00\x00\x00\x00'
fx_vpd_write devices/pci0155:90/0155:90:00.0/vpd "$stream"

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "vpd unknown tag" -T 2026-01-01T00:00:00Z -o -
