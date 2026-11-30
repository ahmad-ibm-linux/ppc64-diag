#!/bin/bash
# cases/31-vpd-trunc-in-keyword.sh - Truncated inside VPD-R keyword header / data
#
# Finding: Partial VPD fields parsed before the error are retained while vpd_status is parse_error.
KNOWN_FINDING="FINDING-04"

fx_build_baseline
# Valid ID + valid PN + truncated SN keyword data
stream=$(fx_vpd_id "TestAdapter")'\x90\x20\x00'$(fx_vpd_kw PN "1234567")'SN\x10abc'
fx_vpd_write devices/pci0155:90/0155:90:00.0/vpd "$stream"

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "vpd trunc kw" -T 2026-01-01T00:00:00Z -o -
