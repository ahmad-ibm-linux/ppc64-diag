# Live LPAR Verification Checklist for diag_fc

This checklist provides **strictly read-only** commands to verify Fibre Channel
sysfs layout, device-tree nodes, and `diag_fc` execution on a live PowerVM LPAR.

**SAFETY GUARANTEE:**
- **Zero modification to system state.**
- **No unbind/bind, no driver unload, no remove/rescan, no reset, no EEH injection.**

---

## 1. Locate Fibre Channel Adapters

List all FC host ports detected by the Linux kernel:
```bash
ls -l /sys/class/fc_host/
```
For each `hostN` found, resolve its underlying PCI device symlink:
```bash
ls -l /sys/class/fc_host/host*/device
```
*Expected:* Symlink targets point to the corresponding PCI function directory
(e.g., `../../../devices/pciXXXX:YY/.../0155:90:00.0`).

---

## 2. Inspect PCI Attributes & Driver Binding

For a target BDF (e.g. `0155:90:00.0`):
```bash
BDF="0155:90:00.0"
ls -la "/sys/bus/pci/devices/$BDF/"
cat "/sys/bus/pci/devices/$BDF/vendor"
cat "/sys/bus/pci/devices/$BDF/device"
cat "/sys/bus/pci/devices/$BDF/class"
ls -l "/sys/bus/pci/devices/$BDF/driver"
```
*Expected:*
- Class starts with `0x0c04` (Fibre Channel controller).
- Driver symlink points to `../../../../bus/pci/drivers/lpfc` or similar FC driver.

---

## 3. Verify Hardware VPD Layout

Examine raw VPD header and keyword tags:
```bash
xxd "/sys/bus/pci/devices/$BDF/vpd" | head -n 16
```
*Expected:*
- Initial byte `0x82` (Large Resource: Identifier string).
- Tag `0x90` (VPD-R section) with standard ASCII keywords (`PN`, `SN`, `EC`, etc.).
- Tag `0x78` (End Tag).

---

## 4. Verify Open Firmware Devspec and IBM Location Code

Check device tree path mapping:
```bash
DEVSPEC=$(cat "/sys/bus/pci/devices/$BDF/devspec")
echo "Devspec: $DEVSPEC"
hexdump -C "/sys/firmware/devicetree/base$DEVSPEC/ibm,loc-code"
```
*Expected:*
- `devspec` begins with `/` (e.g. `/pci@800000020000155/pci@0/fibre-channel@0`).
- `ibm,loc-code` contains a valid ASCII location code (e.g. `U78DA.ND0.WZS0001-P1-C5-T1\0`).

---

## 5. Verify Remote Ports and Multipath Devices

Check remote FC ports visible to the host:
```bash
ls -la /sys/class/fc_remote_ports/
for rp in /sys/class/fc_remote_ports/rport-*; do
    [ -d "$rp" ] || continue
    echo "=== $(basename "$rp") ==="
    cat "$rp/port_id" "$rp/port_name" "$rp/port_state" "$rp/roles" 2>/dev/null
done
```

Check block layer DM multipath slaves:
```bash
ls -la /sys/block/dm-*/slaves/ 2>/dev/null || echo "No dm devices"
```

---

## 6. Run Read-Only diag_fc Against Live Hardware

Run the real `diag_fc` tool on stdout without writing to disk:
```bash
diag_fc -p "$BDF" -t EEH_PERMANENT_FAILURE -s manual -r "Live validation check" -o -
```
*Expected:*
- Exit code 0.
- Clean JSON output matching schema version 1.0.
- `ports` array contains all sibling FC ports on the same physical card.
- `location_status` and `vpd_status` are `"collected"`.

---

## 7. Run Read-Only diag_fc Against Non-Existent Address

```bash
diag_fc -p 9999:99:99.0 -t EEH_PERMANENT_FAILURE -s manual -r "Missing test" -o -
```
*Expected:*
- Exit code 0.
- Stderr warns: `diag_fc: warn: 9999:99:99.0 not in sysfs — adapter may be gone; collecting partial data`.
- JSON output returned with partial/unknown data.
