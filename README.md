<div align="center">

<img src="assets/wordmark.png" alt="OEMScout - Verified OEM driver sourcing and updates" width="560">

Driver, firmware and app updates straight from your PC maker's own signed catalog, matched device by device to your exact model.

[![Release](https://img.shields.io/github/v/release/consigcody94/OEMScout?color=1D63C9&label=release)](https://github.com/consigcody94/OEMScout/releases/latest)
[![Build](https://img.shields.io/github/actions/workflow/status/consigcody94/OEMScout/build.yml?branch=main&label=build)](https://github.com/consigcody94/OEMScout/actions/workflows/build.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-1D63C9)](LICENSE)
[![Windows 10 | 11](https://img.shields.io/badge/Windows-10%20%7C%2011-1D63C9)](#requirements)
[![OEMs](https://img.shields.io/badge/OEMs-Dell%20%C2%B7%20Alienware%20%C2%B7%20Lenovo%20%C2%B7%20HP-1D63C9)](#supported-manufacturers)

[Download](https://github.com/consigcody94/OEMScout/releases/latest) &nbsp;·&nbsp; [Features](#features) &nbsp;·&nbsp; [How it works](#how-it-works) &nbsp;·&nbsp; [Comparison](#compared-with-driver-pack-tools) &nbsp;·&nbsp; [CLI](#command-line) &nbsp;·&nbsp; [Security](#security-model) &nbsp;·&nbsp; [FAQ](#faq)

<br>

<img src="assets/screenshot.png" alt="OEMScout main window" width="88%">

</div>

<br>

## Why OEMScout

Most driver updaters work from huge generic driver packs. They match on hardware IDs and **driver dates**, and that has a well-known flaw: Microsoft's in-box drivers carry a **placeholder date from 2006**. Pack-based tools can therefore offer *older* generic drivers as "newer", and they never know which packages your manufacturer actually validated for your model.

OEMScout starts from the other end. It reads the **signed catalog your manufacturer publishes for your exact model**. It compares the **version** the OEM ships for each device against what is installed, and it never replaces a driver that is already newer.

A scan downloads a few hundred kilobytes of catalog data, not gigabytes of driver packs, and finishes in under a minute.

## Features

| | | |
|:-:|---|---|
| <img src="assets/icons/target.svg" width="20"> | **Exact-model matching** | Picks your model's catalog by system SKU, machine type or platform ID, then matches components to devices by PCI, USB, ACPI and software-component IDs |
| <img src="assets/icons/versions.svg" width="20"> | **Per-device versions** | Compares the version the OEM ships *for that device*, not a package label or a date |
| <img src="assets/icons/shield.svg" width="20"> | **Never downgrades** | Drivers installed straight from NVIDIA, Intel and so on are reported as *Newer (kept)* and left alone |
| <img src="assets/icons/signed.svg" width="20"> | **Verified end to end** | Catalogs and packages must carry a valid OEM signature, and every package's SHA-256 must match the signed catalog |
| <img src="assets/icons/restore.svg" width="20"> | **Restore point first** | A System Restore point is created before installing, on by default (skip it with one checkbox when you need speed or disk space) |
| <img src="assets/icons/chip.svg" width="20"> | **BIOS and firmware aware** | Detects BIOS and SSD firmware updates, but keeps them opt-in and refuses them on battery |
| <img src="assets/icons/sync.svg" width="20"> | **Windows Update cross-check** | Lists pending driver offers from Windows Update next to the OEM results |
| <img src="assets/icons/alert.svg" width="20"> | **Problem devices** | Flags any device with a missing or failing driver |
| <img src="assets/icons/calendar.svg" width="20"> | **Weekly check** | An optional scheduled scan shows a notification when updates are available. It never installs anything on its own |
| <img src="assets/icons/window.svg" width="20"> | **App and CLI** | A native Windows interface for everyday use, and a scriptable CLI with JSON output for automation |
| <img src="assets/icons/report.svg" width="20"> | **Reports** | Every scan writes an HTML report and a JSON file |
| <img src="assets/icons/lock.svg" width="20"> | **No services, no telemetry** | Plain, readable PowerShell. Nothing runs in the background unless you enable the weekly check, and the only network traffic is catalog and package downloads from the OEM |

## Supported manufacturers

| | Manufacturer | Catalog source | Model key | Integrity checks |
|:-:|---|---|---|---|
| <img src="assets/icons/factory.svg" width="18"> | **Dell / Alienware** | Dell Command Update catalog (`CatalogIndexPC.cab` → per-model cab) | BIOS system SKU | Dell-signed cabs, SHA-256 per package, Dell-signed installers |
| <img src="assets/icons/factory.svg" width="18"> | **Lenovo** | Lenovo update catalog (`<MTM>_Win11.xml` → package descriptors) | Machine type (first 4 characters of the model) | SHA-256 per descriptor, Lenovo XML-DSig signature, SHA-256 + Lenovo signature per installer |
| <img src="assets/icons/factory.svg" width="18"> | **HP** | HP Image Assistant reference file | Baseboard platform ID | HP-signed cab, SHA-256 per SoftPaq, HP-signed installers |

Other brands still get the Windows Update and problem-device checks.

## How it works

```mermaid
flowchart LR
    A[Identify model<br/>SKU / MTM / platform ID] --> B[Download OEM catalog<br/>signature + hash verified]
    C[Live device inventory<br/>hardware IDs + driver versions] --> D{Per-device<br/>version compare}
    B --> D
    E[Windows Update<br/>driver offers] --> F[Results<br/>app / HTML / JSON]
    D --> F
    F -->|you choose| G[Restore point, download,<br/>verify, silent install]
```

1. **Identify:** read the model key from firmware.
2. **Fetch:** download the OEM catalog and check its signature and hashes.
3. **Inventory:** collect every device's hardware IDs and installed driver version.
4. **Match:** find the devices each catalog component targets and compare versions.
5. **Classify:** label each one *Update available*, *Up to date*, *Newer (kept)*, *Superseded* or *Firmware (opt-in)*.
6. **Install (optional):** create a restore point, download, verify the SHA-256 and signature, run the OEM installer silently, and read its exit code.

## Compared with driver-pack tools

Tools like **Snappy Driver Installer Origin** are excellent for offline installs and generic hardware. OEMScout is built for a different job: **keeping a branded PC on the drivers its manufacturer actually ships**.

| | Driver-pack tools | OEMScout |
|---|---|---|
| Data source | Community-assembled driver packs | The OEM's own signed per-model catalog |
| Download needed to scan | Index files, often hundreds of MB | A few hundred KB |
| Model awareness | Generic hardware-ID match | Exact model |
| Deciding "newer" | Driver date and rank heuristics | Per-device version from the OEM |
| Microsoft in-box drivers (2006 date) | May be offered older generic drivers | Version-based, never downgrades |
| Integrity checks | Varies | OEM signature and SHA-256 for every file |
| BIOS / SSD firmware | No | Yes (opt-in, AC power required) |
| OEM apps (control centers and so on) | No | Yes (Dell) |
| Restore point before install | Optional | On by default, can be skipped |
| Works offline | Yes | No |
| Any brand | Yes | Dell, Alienware, Lenovo and HP catalogs; others get the Windows Update and problem-device checks |

OEMScout is an independent project. It is not affiliated with, endorsed by or derived from SDIO, Dell, Lenovo, HP or any other vendor, and it contains no code from other driver tools.

## Install

1. Download `OEMScout-vX.Y.Z.zip` from the [latest release](https://github.com/consigcody94/OEMScout/releases/latest).
2. Right-click the zip → **Properties** → **Unblock**, then extract it, for example to `C:\Tools\OEMScout`.
3. Run **`OEMScout.cmd`**.

The scan starts on its own. Review the list, then press **Install selected**. Windows asks once for administrator permission.

### Verify your download

Each release zip is built by GitHub Actions from this repository and carries a signed [build-provenance attestation](https://docs.github.com/actions/security-guides/using-artifact-attestations-to-establish-provenance-for-builds):

```powershell
gh attestation verify OEMScout-v1.1.0.zip -R consigcody94/OEMScout
```

`SHA256SUMS.txt` is attached to every release as well.

### Requirements

- Windows 10 or 11, x64
- Windows PowerShell 5.1, which is built into Windows. PowerShell 7 works for scans from the command line
- Internet access to the OEM's download servers

## Command line

```powershell
# Scan and write a report (no admin needed)
.\src\OEMScout.ps1

# Install all safe updates (elevated); a restore point is created first
.\src\OEMScout.ps1 -Install

# Install specific components only
.\src\OEMScout.ps1 -Install -Only 'Intel Rapid Storage Technology Driver'

# Include BIOS / SSD firmware (charger must be connected)
.\src\OEMScout.ps1 -Install -IncludeFirmware

# Machine-readable output
.\src\OEMScout.ps1 -Quiet -JsonOut C:\Temp\scan.json

# Weekly check with a notification (check only)
.\src\OEMScout.ps1 -RegisterSchedule -ScheduleDay Sunday -ScheduleTime 12:00
.\src\OEMScout.ps1 -UnregisterSchedule

# Never offer a package again (right-click it in the app does the same)
.\src\OEMScout.ps1 -Ignore 'Dell/Alienware Purchased Apps'

# Install quickly without a restore point
.\src\OEMScout.ps1 -Install -SkipRestorePoint

# Parse any model's catalog without touching this PC
.\src\OEMScout.ps1 -CatalogTest -Vendor Lenovo -SystemId 21CB
```

| Parameter | Description |
|---|---|
| `-Install` | Install the selected updates (admin) after creating a restore point |
| `-SkipRestorePoint` | Install without creating a restore point (faster, saves disk space, no rollback) |
| `-Ignore <names>` / `-Unignore <names>` | Hide an update you never want (for example OEM bloatware), or bring it back |
| `-Only <names>` | Limit the install to these component names |
| `-IncludeFirmware` | Allow BIOS / SSD firmware (blocked on battery) |
| `-NoWindowsUpdate` | Skip the Windows Update driver query |
| `-Refresh` | Ignore cached catalogs and download them again |
| `-JsonOut <path>` | Write the results as JSON |
| `-Quiet` | No console output |
| `-Notify` | Show a Windows notification when anything needs attention |
| `-RegisterSchedule` / `-UnregisterSchedule` | Manage the weekly check-only task (`-ScheduleDay`, `-ScheduleTime`) |
| `-Vendor`, `-SystemId` | Override model detection |
| `-CatalogTest` | Parse a catalog and report what it contains; exits non-zero on failure |
| `-OutDir <path>` | Report folder (default `%LOCALAPPDATA%\OEMScout\reports`) |

## Security model

- **Read-only by default.** A scan changes nothing.
- **Chain of trust.** Every catalog is checked before use: an OEM Authenticode signature on Dell and HP cabs, and SHA-256 plus Lenovo's XML signature on Lenovo descriptors. Every package must match the SHA-256 published in that catalog *and* carry a valid OEM signature. Anything that fails a check is skipped.
- **No downgrades.** A device counts as outdated only when its installed driver version is lower than the version the OEM ships for that device.
- **Restore point by default.** OEMScout temporarily lifts Windows' 24-hour restore-point limit and puts it back afterwards. If the restore point cannot be created, nothing is installed. You can opt out per install (the "Create restore point" checkbox or `-SkipRestorePoint`).
- **Firmware is opt-in** and refused on battery power.
- **The weekly task runs unelevated**, only scans, and never installs.

## FAQ

<details><summary><b>Why is my NVIDIA driver listed as "Newer (kept)"?</b></summary>

You installed a newer driver from NVIDIA directly than the one your OEM ships. OEMScout never replaces a newer driver with an older OEM build.
</details>

<details><summary><b>What does "Superseded" mean?</b></summary>

The catalog contains several packages that update the same app. Only the newest one is offered.
</details>

<details><summary><b>Where are logs and reports stored?</b></summary>

In `%LOCALAPPDATA%\OEMScout\`: `reports\` (HTML and JSON per scan), `cache\` (catalogs and downloaded packages), and `last-install.log`.
</details>

<details><summary><b>Can I use it on many machines?</b></summary>

Yes. Run `OEMScout.ps1 -Quiet -JsonOut <path>` from your RMM or deployment tool, and `-Install` from an elevated context.
</details>

## Roadmap

- [x] Dell / Alienware catalogs
- [x] Native Windows app with one-click install
- [x] Lenovo update catalogs
- [x] HP Image Assistant reference files
- [x] Scheduled check-only scan with notification
- [x] Verifiable release builds (Sigstore build provenance)
- [ ] Microsoft Surface and Acer catalogs
- [ ] Driver rollback from the app
- [ ] Authenticode-signed scripts

## Contributing

Issues and pull requests are welcome, especially catalog adapters for more manufacturers. Please keep the core rules intact: **verify signatures and hashes, never downgrade, restore point first.**

## License

[MIT](LICENSE). Dell, Alienware, Lenovo, HP, Intel, NVIDIA, Realtek, MediaTek and other names are trademarks of their respective owners. Icons are original line drawings in the style of Lucide.
