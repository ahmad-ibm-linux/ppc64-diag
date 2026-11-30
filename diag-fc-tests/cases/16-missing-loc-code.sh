#!/bin/bash
# cases/16-missing-loc-code.sh - Devspec points to node with no ibm,loc-code

fx_build_baseline
fx_rm firmware/devicetree/base/pci@800000020000155/pci@0/fibre-channel@0/ibm,loc-code

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "missing loc code" -T 2026-01-01T00:00:00Z -o -
