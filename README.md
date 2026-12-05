<div align="center">

<img src="assets/banner.png" alt="OEMScout" width="100%">

<br>

**Driver, firmware and app updates straight from your PC maker's own signed catalog, matched device by device to your exact model.**

[![Release](https://img.shields.io/github/v/release/consigcody94/OEMScout?style=for-the-badge&color=22D3EE&labelColor=0B1224)](https://github.com/consigcody94/OEMScout/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/consigcody94/OEMScout/total?style=for-the-badge&color=A855F7&labelColor=0B1224)](https://github.com/consigcody94/OEMScout/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-34D399?style=for-the-badge&labelColor=0B1224)](LICENSE)
[![Windows 10 | 11](https://img.shields.io/badge/Windows-10%20%7C%2011-60A5FA?style=for-the-badge&logo=windows11&logoColor=white&labelColor=0B1224)](#requirements)
[![PowerShell 5.1+](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE?style=for-the-badge&logo=powershell&logoColor=white&labelColor=0B1224)](#requirements)

[**Download**](https://github.com/consigcody94/OEMScout/releases/latest) · [Features](#-features) · [How it works](#-how-it-works) · [Comparison](#-why-not-a-driver-pack-tool) · [CLI](#-command-line) · [Safety](#-safety-model) · [FAQ](#-faq)

<br>

<img src="assets/screenshot.png" alt="OEMScout screenshot" width="92%">

</div>

---

## ✨ Why OEMScout?

Most driver updaters work from huge generic driver packs. They match on hardware IDs and **driver dates**, and that has a well-known flaw: Microsoft's in-box drivers carry a **placeholder date from 2006**. Pack-based tools can therefore offer *older* generic drivers as "newer", and they never know which packages your PC maker actually tested for your model.

OEMScout starts from the other end. It reads the **cryptographically signed driver catalog your manufacturer publishes for your exact model** (matched by BIOS system SKU). It compares the **version** the OEM ships for each device with the one you have installed. It tells you exactly what's behind, what's current, and what's already *newer* than the OEM build, and it never downgrades the newer ones.

A full scan downloads **about 130 KB of catalog data**, not gigabytes of driver packs, and finishes in under a minute.

## 🚀 Features

| | |
|---|---|
| 🎯 **Exact-model matching** | Picks your model's catalog by BIOS SKU, then matches each component to your devices by PCI vendor/device/subsystem IDs, USB and software-component IDs |
| 🔢 **Per-device versions** | Compares the version the OEM ships *for that specific device*, not a package label or a date |
| 🛡️ **Never downgrades** | If you run a newer driver straight from NVIDIA, Intel and so on, OEMScout marks it **Newer – kept** and leaves it alone |
| ✍️ **Verified end to end** | Catalogs and packages must carry a valid OEM Authenticode signature, *and* every package's SHA-256 must match the signed catalog |
| ♻️ **Restore point first** | Installs never start until a System Restore point exists. If the restore point fails, nothing is installed |
| 🧬 **BIOS & SSD firmware aware** | Detects BIOS and SSD firmware updates for your exact drive model, but keeps them opt-in and requires AC power |
| 🪟 **Windows Update cross-check** | Lists pending driver offers from Windows Update next to the OEM results |
| 🩺 **Problem device finder** | Flags any device with a missing or failing driver |
| 🖥️ **Clean GUI + scriptable CLI** | Dark WPF app with one-click install, or a CLI with JSON output for automation |
| 📄 **Shareable reports** | Every scan writes an HTML report and a JSON file |
| 🪶 **No install, no services, no telemetry** | Plain, readable PowerShell. Nothing runs in the background, and nothing is sent anywhere except catalog and package downloads from the OEM |

## 🔍 How it works

```mermaid
flowchart LR
    A[BIOS SKU<br/>Win32_ComputerSystem] --> B[OEM catalog index<br/>signed .cab]
    B --> C[Model catalog<br/>SHA-256 + signature verified]
    D[Live PnP inventory<br/>hardware IDs + driver versions] --> E{Per-device<br/>version compare}
    C --> E
    F[Windows Update<br/>driver offers] --> G[Report<br/>GUI · HTML · JSON]
    E --> G
    G -->|you pick| H[Restore point → download →<br/>verify hash + signature → silent install]
```

1. **Identify:** read the system SKU from firmware (for example `0E56` = Alienware 15 DA15260).
2. **Fetch:** download the OEM's signed catalog index, then the per-model catalog it points to, checking each signature and hash.
3. **Inventory:** collect every device's hardware IDs and installed driver version.
4. **Match:** for each catalog component, find the devices it targets and compare versions.
5. **Decide:** label each one as **Update**, **Up to date**, **Newer – kept**, **Superseded** or **Firmware (opt-in)**.
6. **Install (optional):** restore point, then download, verify the SHA-256 and signature, run the OEM package silently, and read its exit code.

## ⚖️ Why not a driver-pack tool?

Tools like **Snappy Driver Installer Origin** are great for offline installs and for generic hardware. OEMScout is designed differently, for one specific job: **keeping a branded PC on the drivers its maker actually ships**.

| | Driver-pack tools | **OEMScout** |
|---|---|---|
| Data source | Community-assembled driver packs | **OEM's own signed per-model catalog** |
| Download size to scan | Index files (often hundreds of MB to GB) | **About 130 KB** |
| Model awareness | Generic hardware-ID match | **Exact model via BIOS SKU** |
| "Is it newer?" | Driver **date** + rank heuristics | **Per-device version** from the OEM |
| Microsoft in-box drivers (2006 date) | Can be offered older generic drivers | **Handled: version-based, never downgrades** |
| Integrity checks | Varies | **Authenticode signature + SHA-256 for every file** |
| BIOS / SSD firmware | ❌ | ✅ (opt-in, AC power required) |
| OEM apps (control center and so on) | ❌ | ✅ |
| Restore point before install | Optional | **Mandatory** |
| Offline use | ✅ | ❌ (needs internet) |
| Any PC brand | ✅ | Dell / Alienware today ([roadmap](#-roadmap)) |

> OEMScout is an independent project. It is not affiliated with, endorsed by or derived from SDIO, Dell or any other vendor, and it uses no code from other driver tools.

## 📦 Install

1. Download **`OEMScout-vX.Y.Z.zip`** from the [latest release](https://github.com/consigcody94/OEMScout/releases/latest).
2. Unzip it anywhere, for example `C:\Tools\OEMScout`.
3. Double-click **`OEMScout.cmd`**.

The scan starts on its own. Tick what you want and press **Install selected**, and Windows will ask once for administrator permission.

> **SmartScreen / blocked files:** files downloaded from the internet may be marked as blocked. Right-click the zip → **Properties** → **Unblock** before extracting, or run `Get-ChildItem -Recurse | Unblock-File` in the folder.

### Requirements

- Windows 10 or 11 (x64)
- Windows PowerShell 5.1, which is built into Windows (PowerShell 7 works for the CLI scan)
- A Dell or Alienware PC for catalog results. Other brands still get the Windows Update and problem-device checks

## ⌨️ Command line

```powershell
# scan + report only (no admin needed)
.\src\OEMScout.ps1

# install every "Safe" update (run elevated): restore point first
.\src\OEMScout.ps1 -Install

# install specific components only
.\src\OEMScout.ps1 -Install -Only 'Intel Rapid Storage Technology Driver'

# include BIOS / SSD firmware (charger must be connected)
.\src\OEMScout.ps1 -Install -IncludeFirmware

# machine-readable output for scripts / RMM
.\src\OEMScout.ps1 -Quiet -JsonOut C:\Temp\scan.json
```

| Switch | What it does |
|---|---|
| `-Install` | Installs selected updates (needs admin) after creating a restore point |
| `-Only <names>` | Limits the install to these component names |
| `-IncludeFirmware` | Allows BIOS / SSD firmware (blocked on battery) |
| `-NoWindowsUpdate` | Skips the Windows Update driver query |
| `-Refresh` | Ignores the cached catalogs and downloads them again |
| `-JsonOut <path>` | Writes the results as JSON |
| `-Quiet` | No console output |
| `-OutDir <path>` | Report folder (default `%LOCALAPPDATA%\OEMScout\reports`) |

## 🛡️ Safety model

- **Read-only by default.** A scan changes nothing.
- **Trust chain:** the catalog index and model catalog must be validly signed by the OEM. Each package's SHA-256 must equal the value in that signed catalog, and the package itself must be OEM-signed. Anything that fails is skipped.
- **No downgrades:** a device only counts as outdated when its installed driver version is lower than the OEM's version *for that device*.
- **Restore point is mandatory** for installs. OEMScout temporarily lifts Windows' 24-hour restore-point throttle and puts it back afterwards.
- **Firmware is opt-in** and refused on battery power.
- **OEM exit codes are honored.** "Reboot required", "not applicable" and the rest are reported, not ignored.

## ❓ FAQ

<details><summary><b>Why does it say my NVIDIA driver is "Newer – kept"?</b></summary>

You installed a newer driver directly from NVIDIA (or through the NVIDIA App) than the one Dell ships. That's fine. OEMScout never replaces a newer driver with an older OEM build.
</details>

<details><summary><b>What does "Superseded" mean?</b></summary>

The OEM catalog sometimes lists several packages that update the same app. OEMScout keeps only the newest and marks the rest as superseded.
</details>

<details><summary><b>Does it support HP / Lenovo?</b></summary>

Not yet. Both publish similar signed catalogs, and they're next on the [roadmap](#-roadmap). PRs welcome!
</details>

<details><summary><b>Where are logs and reports?</b></summary>

`%LOCALAPPDATA%\OEMScout\`: `reports\` (HTML + JSON per scan), `cache\` (catalogs and packages), and `last-install.log`.
</details>

## 🗺️ Roadmap

- [x] Dell / Alienware catalogs
- [x] WPF GUI with one-click install
- [ ] Lenovo (`catalogv2.xml` / per-model update catalogs)
- [ ] HP (HPIA reference files / SoftPaq catalog)
- [ ] Scheduled "check only" task with a toast notification
- [ ] Signed release builds

## 🤝 Contributing

Issues and PRs are welcome, especially catalog adapters for more OEMs. Please keep the core rules intact: **verify signatures and hashes, never downgrade, restore point first.**

## 📜 License

[MIT](LICENSE) © 2026 OEMScout contributors. Dell, Alienware, Intel, NVIDIA, MediaTek and other names are trademarks of their respective owners.
