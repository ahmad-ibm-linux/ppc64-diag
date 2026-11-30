#!/bin/bash
# cases/39-vpd-duplicate-keywords.sh - Duplicate VPD keywords in same section
#
# Finding: diag_fc silently overwrites earlier parsed values with later ones.
KNOWN_FINDING="FINDING-03"

fx_build_baseline
# PN FIRST_PN followed by PN SECOND_PN
stream=$(fx_vpd_id "TestAdapter")$(fx_vpd_r "$(fx_vpd_kw PN "FIRST_PN")$(fx_vpd_kw PN "SECOND_PN")")$(fx_vpd_end)
fx_vpd_write devices/pci0155:90/0155:90:00.0/vpd "$stream"

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "vpd dup kw" -T 2026-01-01T00:00:00Z -o -
