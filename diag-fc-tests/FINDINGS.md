# diag_fc Findings & Code Analysis Catalog

This document records the specific design edge cases, parsing bugs, and error-handling
behaviors identified during test suite development for `diags/diag_fc.c`.

Each finding is asserted in the test suite so that current behavior passes cleanly,
while any future code update will produce an intentional, reviewable diff.

---

## Catalog of Findings

### FINDING-01: VPD Keyword Length Clamp Causes Parser Stream Desync
- **Source Location:** `diags/diag_fc.c:798-804`
- **Associated Test Case:** `cases/36-vpd-kw-len-255-clamp-sync.sh`
- **Observed Behavior:**
  When a VPD-R keyword declares a length of `255` (`0xFF`), `diag_fc` clamps `kw_len` to `254`:
  ```c
  if (kw_len >= sizeof(data) - 1)
      kw_len = (uint8_t)(sizeof(data) - 2);
  ```
  However, `diag_fc` advances the outer byte counter by `parsed += (uint16_t)(kw_len + 3);` (which evaluates to `257` bytes), but only read `254` bytes from the file descriptor. The 255th byte remains unconsumed in the `fd`, causing subsequent keyword reads to misinterpret payload data as keyword headers, terminating the parse with `parse_error`.
- **Expected Diff When Fixed:** `vpd_status` will remain `"collected"` and keyword values up to buffer capacity will be retained without desynchronizing the file stream.

---

### FINDING-02: Missing Driver Symlink Results in `/sys/module/unknown/version` Lookup
- **Source Location:** `diags/diag_fc.c:1003-1021`
- **Associated Test Case:** `cases/11-missing-driver-symlink.sh`
- **Observed Behavior:**
  When a PCI function directory lacks a `driver` symlink, `inc->driver_name` is set to `"unknown"`. Next, `collect_adapter_identity` attempts:
  ```c
  snprintf(path, sizeof(path), "/sys/module/%s/version", inc->driver_name);
  ```
  This tries to open `/sys/module/unknown/version`, failing and setting `driver_version` to `"unknown"`.
- **Note:** Behavior is safe and degrades gracefully; test asserts both `driver` and `driver_version` are `"unknown"`.

---

### FINDING-03: Duplicate VPD Keywords Silently Overwrite Prior Values
- **Source Location:** `diags/diag_fc.c:808-837`
- **Associated Test Case:** `cases/39-vpd-duplicate-keywords.sh`
- **Observed Behavior:**
  If a VPD section contains duplicate keyword tags (e.g. multiple `PN` entries), `collect_vpd` overwrites the earlier value with the later occurrence without logging a warning or rejecting the duplicate.
- **Expected Diff When Fixed:** If duplicate rejection or warning is introduced, `vpd_status` or stderr output will reflect the validation.

---

### FINDING-04: Partial VPD Fields Retained When Parser Encounters Error
- **Source Location:** `diags/diag_fc.c:844-864`
- **Associated Test Cases:**
  - `cases/31-vpd-trunc-in-keyword.sh`
  - `cases/32-vpd-unknown-tag.sh`
- **Observed Behavior:**
  When the VPD parser hits an unknown tag (`default:` in switch) or an unexpected EOF (`goto read_err:`), `vpd_status` is marked `"parse_error"`, but fields successfully populated prior to the error (e.g. `part_number`) are retained in the JSON output rather than cleared.

---

### FINDING-05: Overlong `symbolic_name` Silently Truncated Without Marker
- **Source Location:** `diags/diag_fc.c:1034-1037`
- **Associated Test Case:** `cases/50-string-overlong-attributes.sh`
- **Observed Behavior:**
  If `/sys/class/fc_host/hostN/symbolic_name` exceeds `SYMBOLIC_NAME_LEN` (256 bytes), `read_sysfs_str` truncates at 255 bytes and NUL-terminates. No warning or truncation indicator is added to the report.

---

### FINDING-06: `collect_mpath_devices` Early Returns on NULL Config Pointer
- **Source Location:** `diags/diag_fc.c:623-625`
- **Associated Context:** `diags/diag_fc.h:208`
- **Observed Behavior:**
  `diag_fc.h` documents that `collect_fc_incident` accepts `cfg=NULL` for default configuration values. However, `collect_mpath_devices` checks:
  ```c
  if (!inc || !cfg)
      return;
  ```
  If called directly via C API with `cfg=NULL`, multipath device collection is skipped entirely rather than applying defaults (`mpath_enabled=1`). (The CLI binary always parses/allocates a config struct, so CLI invocations are unaffected).
