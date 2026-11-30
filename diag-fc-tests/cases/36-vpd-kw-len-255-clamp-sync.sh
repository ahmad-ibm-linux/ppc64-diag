#!/bin/bash
# cases/36-vpd-kw-len-255-clamp-sync.sh - Keyword length byte is 255 (0xFF)
#
# Finding: diag_fc clamps kw_len to 254 but advances loop by kw_len + 3 (257),
# leaving 1 unread byte from the 255-byte data in the stream, causing parse_error.
KNOWN_FINDING="FINDING-01"

fx_build_baseline
# Generate 255 'A' characters
long_val=$(printf 'A%.0s' {1..255})
stream=$(fx_vpd_id "TestAdapter")$(fx_vpd_r "$(fx_vpd_kw PN "$long_val" 255)")$(fx_vpd_end)
fx_vpd_write devices/pci0155:90/0155:90:00.0/vpd "$stream"

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "vpd kw len 255" -T 2026-01-01T00:00:00Z -o -
