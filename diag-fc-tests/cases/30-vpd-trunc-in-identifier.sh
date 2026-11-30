#!/bin/bash
# cases/30-vpd-trunc-in-identifier.sh - Truncated inside tag 0x82 identifier string

fx_build_baseline
# Tag 0x82 declared length 20, but only 5 bytes provided
stream='\x82\x14\x00abcde'
fx_vpd_write devices/pci0155:90/0155:90:00.0/vpd "$stream"

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "vpd trunc id" -T 2026-01-01T00:00:00Z -o -
