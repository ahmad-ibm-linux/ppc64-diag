#!/bin/bash
# cases/53-pci-addr-no-dot.sh - PCI address with no '.' (e.g. invalid BDF format)

fx_build_baseline

run_diag_fc -p 0155:90:00 -t EEH_PERMANENT_FAILURE -s test -r "pci addr no dot" -T 2026-01-01T00:00:00Z -o -
