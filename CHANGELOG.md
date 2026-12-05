# Changelog

## v1.1.0

Multi-vendor release. Everything on the v1.0 roadmap is now done.

**New**
- Lenovo support: per-model update catalog matched by machine type (MTM). Each package descriptor is checked against its SHA-256 in the catalog and its Lenovo XML signature is verified.
- HP support: HP Image Assistant reference file matched by platform ID, signed by HP Inc., with per-device driver versions and SHA-256 for every SoftPaq.
- Weekly check: an optional scheduled task scans every week (check only, never installs) and shows a Windows notification when updates are available. Toggle it in the app or with `-RegisterSchedule` / `-UnregisterSchedule`.
- Verifiable builds: releases are built and tested on GitHub Actions against the live Dell, Lenovo and HP catalogs. Each zip carries a signed build-provenance attestation (Sigstore) and a `SHA256SUMS.txt`.
- Restore point is now optional: untick "Create restore point" in the app, or pass `-SkipRestorePoint`. It stays on by default.
- Ignore list: right-click an update and choose "Ignore this update" (or use `-Ignore` / `-Unignore`) to hide packages you never want, such as OEM bloatware.
- `-CatalogTest -Vendor <Dell|Lenovo|HP> -SystemId <id>` parses any model's catalog without touching the local machine.

**Improved**
- Redesigned app: a cleaner, native-looking light interface with a "Show up-to-date items" filter and plain-language types and statuses.
- New logo and icon.
- Device matching now also uses vendor-specific compatible IDs. This catches packages that target a whole chip family, such as Realtek Ethernet.
- The HTML report has a new design.

## v1.0.0

First public release.

- Dell / Alienware signed catalog support (matched by BIOS system SKU)
- Per-device version comparison using PCI, USB and software-component hardware IDs
- Never downgrades: newer vendor drivers are detected and kept
- Authenticode signature + SHA-256 verification for catalogs and packages
- System Restore point before installing
- Opt-in BIOS / SSD firmware updates (AC power required)
- Windows Update driver-offer cross-check and problem-device detection
- WPF GUI with one-click install
- HTML + JSON reports, and a scriptable CLI (`-Install`, `-Only`, `-JsonOut`, `-Quiet`)
