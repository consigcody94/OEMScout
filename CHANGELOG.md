# Changelog

## v1.0.0 - 2026-12-05

First public release.

- Dell / Alienware signed catalog support (matched by BIOS system SKU)
- Per-device version comparison using PCI, USB and software-component hardware IDs
- Never downgrades: newer vendor drivers are detected and kept
- Authenticode signature + SHA-256 verification for catalogs and packages
- Mandatory System Restore point before installing
- Opt-in BIOS / SSD firmware updates (AC power required)
- Windows Update driver-offer cross-check and problem-device detection
- Dark WPF GUI with one-click install
- HTML + JSON reports, and a scriptable CLI (`-Install`, `-Only`, `-JsonOut`, `-Quiet`)
