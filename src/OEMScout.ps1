<#
  OEMScout - OEM-aware driver, firmware and app updater for Windows.
  https://github.com/consigcody94/OEMScout   (MIT License)

  Sources: the OEM's own signed per-model catalog (matched by BIOS SKU) + live PnP inventory
  + Windows Update driver offers. Never downgrades. Treats Microsoft inbox drivers correctly
  (ignores their 2006 placeholder date). Currently supports Dell / Alienware catalogs.

  Usage:
    .\OEMScout.ps1                               # scan + report only (no admin needed)
    .\OEMScout.ps1 -Install                      # install "Safe" updates after a restore point (admin)
    .\OEMScout.ps1 -Install -Only 'Intel Graphics/UHD/Iris Xe/Arc/Arc Pro Graphics Driver'
    .\OEMScout.ps1 -Install -IncludeFirmware     # also BIOS / SSD firmware (needs AC power)
    .\OEMScout.ps1 -JsonOut result.json -Quiet   # machine-readable output (used by the GUI)
#>
[CmdletBinding()]
param(
  [switch]$Install,
  [switch]$IncludeFirmware,
  [switch]$NoWindowsUpdate,
  [switch]$Refresh,
  [switch]$Quiet,
  [string[]]$Only,
  [string]$JsonOut,
  [string]$OutDir = "$env:LOCALAPPDATA\OEMScout\reports"
)
if ($PSVersionTable.PSVersion.Major -le 5) { $env:PSModulePath = @(([Environment]::GetFolderPath('MyDocuments') + '\WindowsPowerShell\Modules'), "$env:ProgramFiles\WindowsPowerShell\Modules", "$PSHOME\Modules") -join ';' }   # PowerShell 7 module paths break 5.1
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$Version = '1.0.0'
$Cache = "$env:LOCALAPPDATA\OEMScout\cache"
New-Item -ItemType Directory -Force $Cache, $OutDir | Out-Null
$NS = 'openmanage/cm/dm'
function Say($m, $c = 'Gray') { if (-not $Quiet) { Write-Host $m -ForegroundColor $c } }

function ConvertTo-Ver([string]$s) {
  if (-not $s) { return $null }
  $p = [regex]::Matches($s, '\d+') | ForEach-Object { [int64]$_.Value } | Select-Object -First 4
  if (-not $p) { return $null }
  $p = @($p) + @(0, 0, 0, 0) | Select-Object -First 4
  try { return [version]::new([int]([math]::Min($p[0], 2147483647)), [int]([math]::Min($p[1], 2147483647)), [int]([math]::Min($p[2], 2147483647)), [int]([math]::Min($p[3], 2147483647))) } catch { return $null }
}
function Test-DellSigned($path) {
  $s = Get-AuthenticodeSignature $path
  return ($s.Status -eq 'Valid' -and $s.SignerCertificate.Subject -match 'O=Dell')
}
function Get-File($url, $dest, $sha256) {
  if ((Test-Path $dest) -and -not $Refresh -and (-not $sha256 -or (Get-FileHash $dest -Algorithm SHA256).Hash -eq $sha256)) {
    if ($sha256 -or ((Get-Item $dest).LastWriteTime -gt (Get-Date).AddHours(-12))) { return }
  }
  Invoke-WebRequest -Uri $url -OutFile $dest -UseBasicParsing -TimeoutSec 600
  if ($sha256 -and (Get-FileHash $dest -Algorithm SHA256).Hash -ne $sha256) { Remove-Item $dest -Force; throw "SHA256 mismatch for $url" }
}
function Expand-Cab($cab, $xml) {
  if (-not (Test-DellSigned $cab)) { throw "Catalog $cab is not validly signed by Dell" }
  Remove-Item $xml -Force -ErrorAction SilentlyContinue
  & expand.exe $cab $xml | Out-Null
  if (-not (Test-Path $xml)) { throw "Could not expand $cab" }
  return [xml](Get-Content $xml -Raw)
}
function Text($node) { if ($node) { ($node.'#cdata-section', $node.InnerText | Where-Object { $_ } | Select-Object -First 1).Trim() } }

# ---------------- 1. System + inventory ----------------
$cs = Get-CimInstance Win32_ComputerSystem
$bios = Get-CimInstance Win32_BIOS
$sku = $cs.SystemSKUNumber
Say "OEMScout $Version  |$($cs.Manufacturer) $($cs.Model)  |  SKU $sku  |  BIOS $($bios.SMBIOSBIOSVersion)" Cyan
if ($cs.Manufacturer -notmatch 'Dell|Alienware') { Say "Not a Dell/Alienware system - Dell catalog step will be skipped." Yellow }

Say "Inventorying devices..."
$drv = @{}
Get-CimInstance Win32_PnPSignedDriver | Where-Object DeviceID | ForEach-Object { $drv[$_.DeviceID] = $_ }
$devices = Get-CimInstance Win32_PnPEntity | ForEach-Object {
  $d = $drv[$_.DeviceID]
  [pscustomobject]@{
    Name = $_.Name; DeviceID = $_.DeviceID; Error = $_.ConfigManagerErrorCode
    HardwareIDs = @($_.HardwareID) | Where-Object { $_ }
    Version = $d.DriverVersion; Provider = $d.DriverProviderName; Inf = $d.InfName
    Date = $(if ($d.DriverDate) { $d.DriverDate.ToString('yyyy-MM-dd') })
  }
}
$hwIndex = @{}
foreach ($dv in $devices) { foreach ($h in $dv.HardwareIDs) { $k = $h.ToUpper(); if (-not $hwIndex[$k]) { $hwIndex[$k] = New-Object System.Collections.ArrayList }; [void]$hwIndex[$k].Add($dv) } }
$problems = $devices | Where-Object { $_.Error -and $_.Error -ne 0 -and $_.Error -ne 22 }   # 22 = disabled by user

$apps = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue |
  Where-Object DisplayName | Select-Object DisplayName, DisplayVersion, Publisher

# ---------------- 2. Dell catalog ----------------
$results = New-Object System.Collections.ArrayList
if ($cs.Manufacturer -match 'Dell|Alienware' -and $sku) {
  Say "Fetching Dell catalog index..."
  $idxCab = Join-Path $Cache 'CatalogIndexPC.cab'
  Get-File 'https://downloads.dell.com/catalog/CatalogIndexPC.cab' $idxCab $null
  $idx = Expand-Cab $idxCab (Join-Path $Cache 'CatalogIndexPC.xml')
  $gm = $idx.GetElementsByTagName('GroupManifest') | Where-Object { @($_.GetElementsByTagName('Model') | Where-Object { $_.systemID -eq $sku }).Count } | Select-Object -First 1
  if (-not $gm) { throw "SKU $sku not found in Dell catalog index" }
  $mi = $gm.ManifestInformation
  $miSha = ($mi.Cryptography.Hash | Where-Object algorithm -eq 'SHA256').'#text'
  Say "Model catalog: $(Text $gm.Display) (v$($mi.version))"
  $modelCab = Join-Path $Cache ("model_$sku.cab")
  Get-File "https://downloads.dell.com/$($mi.path)" $modelCab $miSha
  $cat = Expand-Cab $modelCab (Join-Path $Cache "model_$sku.xml")

  # newest package per component name
  $comps = $cat.Manifest.SoftwareComponent | Group-Object { Text $_.Name.Display } | ForEach-Object {
    $_.Group | Sort-Object { ConvertTo-Ver $_.vendorVersion } -Descending | Select-Object -First 1
  }
  foreach ($c in $comps) {
    $type = $c.ComponentType.value; $name = Text $c.Name.Display
    $catVer = $c.vendorVersion
    $base = [ordered]@{
      Type = $type; Name = $name; Category = (Text $c.Category.Display); Criticality = (Text $c.Criticality.Display)
      Available = $catVer; Installed = $null; Status = 'Not applicable'; Risk = ''; Devices = ''
      Released = ([string]$c.dateTime).Substring(0, 10); Url = "https://downloads.dell.com/$($c.path)"
      Sha256 = ($c.Cryptography.Hash | Where-Object algorithm -eq 'SHA256').'#text'; Size = [int64]$c.size
    }
    switch ($type) {
      'DRVR' {
        $hits = @()
        foreach ($dev in $c.GetElementsByTagName('Device')) {
          $want = ConvertTo-Ver $dev.version; if (-not $want) { $want = ConvertTo-Ver $catVer }
          $ids = @()
          foreach ($p in $dev.GetElementsByTagName('PCIInfo')) {
            $id = "PCI\VEN_$($p.vendorID)&DEV_$($p.deviceID)"
            if ($p.subDeviceID -and $p.subVendorID) { $id += "&SUBSYS_$($p.subDeviceID)$($p.subVendorID)" }
            $ids += $id.ToUpper()
          }
          foreach ($g in $dev.GetElementsByTagName('Generic')) { $ids += $g.InnerText.ToUpper() }
          foreach ($id in $ids) { if ($hwIndex[$id]) { foreach ($m in $hwIndex[$id]) { $hits += [pscustomobject]@{ Dev = $m; Want = $want } } } }
        }
        $hits = $hits | Sort-Object { $_.Dev.DeviceID } -Unique
        if ($hits) {
          $older = $hits | Where-Object { (ConvertTo-Ver $_.Dev.Version) -lt $_.Want }
          $newer = $hits | Where-Object { (ConvertTo-Ver $_.Dev.Version) -gt $_.Want }
          $base.Installed = ($hits.Dev.Version | Sort-Object -Unique) -join ', '
          $base.Available = ($hits.Want | Sort-Object -Unique | ForEach-Object { $_.ToString() }) -join ', '
          $base.Devices = ($hits.Dev.Name | Sort-Object -Unique) -join '; '
          if ($older) {
            # if the device already runs a driver newer than Dell's from the chip vendor (e.g. NVIDIA/Intel direct), keep it
            $base.Status = 'UPDATE AVAILABLE'; $base.Risk = 'Safe'
            if ($newer) { $base.Status = 'MIXED (some devices newer)'; $base.Risk = 'Review' }
          } elseif ($newer) { $base.Status = 'Installed is NEWER - keep' }
          else { $base.Status = 'Current' }
        }
      }
      'APAC' {
        $label = Text ($c.GetElementsByTagName('Device') | Select-Object -First 1).Display
        $key = switch -Regex ($name) {
          'Command Center' { 'Command Center Package Manager|^CoreInstaller$' } 'Purchased Apps' { 'Purchased Apps' }
          'OS Recovery' { 'OS Recovery Plugin' } default { [regex]::Escape($label) } }
        $a = $apps | Where-Object { $_.DisplayName -match $key } | Sort-Object { ConvertTo-Ver $_.DisplayVersion } -Descending | Select-Object -First 1
        if ($a) {
          $base.Installed = $a.DisplayVersion; $base.Devices = $a.DisplayName
          $iv = ConvertTo-Ver $a.DisplayVersion; $cv = ConvertTo-Ver $catVer
          if ($iv -lt $cv) { $base.Status = 'UPDATE AVAILABLE'; $base.Risk = 'Safe' } elseif ($iv -gt $cv) { $base.Status = 'Installed is NEWER - keep' } else { $base.Status = 'Current' }
        }
      }
      'BIOS' {
        $base.Installed = $bios.SMBIOSBIOSVersion; $base.Devices = 'System BIOS'
        $iv = ConvertTo-Ver $bios.SMBIOSBIOSVersion; $cv = ConvertTo-Ver $catVer
        if ($iv -lt $cv) { $base.Status = 'UPDATE AVAILABLE'; $base.Risk = 'Firmware' } elseif ($iv -gt $cv) { $base.Status = 'Installed is NEWER - keep' } else { $base.Status = 'Current' }
      }
      'FRMW' {
        $tok = ($name -replace 'Solid State Drive Firmware Update', '').Trim().Split(' ') | Where-Object { $_ }
        $disk = Get-CimInstance Win32_DiskDrive | Where-Object { $m = $_.Model; @($tok | Where-Object { $m -notmatch [regex]::Escape($_) }).Count -eq 0 } | Select-Object -First 1
        if ($disk) {
          $base.Installed = $disk.FirmwareRevision; $base.Devices = $disk.Model
          if ($disk.FirmwareRevision -ne $catVer) { $base.Status = 'UPDATE AVAILABLE (verify)'; $base.Risk = 'Firmware' } else { $base.Status = 'Current' }
        }
      }
    }
    [void]$results.Add([pscustomobject]$base)
  }
}

# several Dell app packages can map to the same installed app: keep only the newest
$results | Where-Object { $_.Type -eq 'APAC' -and $_.Status -eq 'UPDATE AVAILABLE' } | Group-Object Devices | ForEach-Object {
  $_.Group | Sort-Object { ConvertTo-Ver $_.Available } -Descending | Select-Object -Skip 1 | ForEach-Object { $_.Status = 'Superseded'; $_.Risk = '' }
}

# ---------------- 3. Windows Update driver offers ----------------
$wu = @()
if (-not $NoWindowsUpdate) {
  Say "Asking Windows Update for driver offers..."
  try {
    $s = (New-Object -ComObject Microsoft.Update.Session).CreateUpdateSearcher()
    $r = $s.Search("IsInstalled=0 and Type='Driver' and IsHidden=0")
    $wu = foreach ($u in $r.Updates) {
      $hw = $u.DriverHardwareID; $cur = if ($hwIndex[$hw.ToUpper()]) { $hwIndex[$hw.ToUpper()][0] }
      [pscustomobject]@{ Title = $u.Title; Class = $u.DriverClass; Date = $u.DriverVerDate.ToString('yyyy-MM-dd'); HardwareID = $hw
        CurrentDriver = $(if ($cur) { "$($cur.Version) ($($cur.Provider), $($cur.Date))" }) }
    }
  } catch { Say "  Windows Update query failed: $($_.Exception.Message)" Yellow }
}

# ---------------- 4. Report ----------------
$applicable = $results | Where-Object Status -ne 'Not applicable' | Sort-Object @{e = { $_.Status -notmatch 'UPDATE|MIXED' } }, Type, Name
Say "`n=== Dell catalog: components that apply to this PC ===" Cyan
if (-not $Quiet) { $applicable | Format-Table -AutoSize -Wrap Type, Name, Installed, Available, Status, Risk | Out-String -Width 220 | Write-Host }
Say ("Skipped {0} catalog entries for hardware this PC does not have." -f @($results | Where-Object Status -eq 'Not applicable').Count) DarkGray
Say "`n=== Windows Update driver offers ===" Cyan
if ($wu -and -not $Quiet) { $wu | Format-Table -AutoSize -Wrap Title, Date, CurrentDriver | Out-String -Width 220 | Write-Host } else { Say "  none" }
Say "`n=== Problem devices ===" Cyan
if ($problems -and -not $Quiet) { $problems | Format-Table -AutoSize Name, Error, DeviceID | Out-String -Width 220 | Write-Host } else { Say "  none - every device has a working driver" Green }

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$enc = { param($t) [System.Net.WebUtility]::HtmlEncode([string]$t) }
$rows = ($applicable | ForEach-Object {
  $cls = if ($_.Status -match 'UPDATE|MIXED') { 'upd' } elseif ($_.Status -match 'NEWER') { 'new' } else { 'ok' }
  "<tr class='$cls'><td>$(& $enc $_.Type)</td><td>$(& $enc $_.Name)<div class='d'>$(& $enc $_.Devices)</div></td><td>$(& $enc $_.Installed)</td><td>$(& $enc $_.Available)</td><td>$(& $enc $_.Released)</td><td>$(& $enc $_.Status)</td><td>$(& $enc $_.Risk)</td></tr>" }) -join "`n"
$wuRows = ($wu | ForEach-Object { "<tr><td>$(& $enc $_.Title)</td><td>$(& $enc $_.Date)</td><td>$(& $enc $_.CurrentDriver)</td></tr>" }) -join "`n"
$pbRows = ($problems | ForEach-Object { "<tr><td>$(& $enc $_.Name)</td><td>$($_.Error)</td><td>$(& $enc $_.DeviceID)</td></tr>" }) -join "`n"
$html = @"
<!DOCTYPE html><html><head><meta charset='utf-8'><title>OEMScout report</title><style>
body{font:14px Segoe UI,sans-serif;margin:24px;background:#111;color:#ddd}h1{color:#4cf}h2{color:#9cf;margin-top:28px}
table{border-collapse:collapse;width:100%}td,th{border:1px solid #333;padding:6px 8px;text-align:left;vertical-align:top}th{background:#222}
tr.upd{background:#3a2a00}tr.new{background:#0f2a1a}.d{color:#888;font-size:12px}</style></head><body>
<h1>OEMScout</h1><p>$(& $enc "$($cs.Manufacturer) $($cs.Model)") &middot; SKU $sku &middot; BIOS $($bios.SMBIOSBIOSVersion) &middot; $(Get-Date)</p>
<h2>Dell catalog (applicable components)</h2><table><tr><th>Type</th><th>Component</th><th>Installed</th><th>Dell latest</th><th>Released</th><th>Status</th><th>Risk</th></tr>$rows</table>
<h2>Windows Update driver offers</h2><table><tr><th>Title</th><th>Date</th><th>Current driver</th></tr>$(if ($wuRows) { $wuRows } else { '<tr><td colspan=3>none</td></tr>' })</table>
<h2>Problem devices</h2><table><tr><th>Device</th><th>Code</th><th>ID</th></tr>$(if ($pbRows) { $pbRows } else { '<tr><td colspan=3>none</td></tr>' })</table>
</body></html>
"@
$htmlPath = Join-Path $OutDir "OEMScout-$stamp.html"
$html | Set-Content $htmlPath -Encoding UTF8
$json = [ordered]@{ tool = "OEMScout $Version"; scanned = (Get-Date).ToString('s'); system = "$($cs.Manufacturer) $($cs.Model)"; sku = $sku; bios = $bios.SMBIOSBIOSVersion
  report = $htmlPath; components = @($applicable); windowsUpdate = @($wu); problems = @($problems | Select-Object Name, Error, DeviceID) } | ConvertTo-Json -Depth 5
$json | Set-Content (Join-Path $OutDir "OEMScout-$stamp.json") -Encoding UTF8
if ($JsonOut) { $json | Set-Content $JsonOut -Encoding UTF8 }
Say "`nReport: $htmlPath" Green

# ---------------- 5. Install ----------------
$todo = @($applicable | Where-Object { $_.Status -eq 'UPDATE AVAILABLE' -and ($_.Risk -eq 'Safe' -or ($IncludeFirmware -and $_.Risk -eq 'Firmware')) })
if ($Only) { $todo = @($todo | Where-Object { $Only -contains $_.Name }) }
if (-not $Install) { if ($todo) { Say "$($todo.Count) safe update(s) available. Re-run elevated with -Install to apply." Yellow }; return }
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw "-Install needs an elevated PowerShell." }
if (-not $todo) { Say "Nothing to install." Green; return }
if ($todo | Where-Object Risk -eq 'Firmware') {
  $bat = Get-CimInstance Win32_Battery
  if ($bat -and $bat.BatteryStatus -ne 2) { throw "Firmware updates need the charger plugged in." }
}

Say "Creating restore point..." Cyan
$srKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
$old = (Get-ItemProperty $srKey -ErrorAction SilentlyContinue).SystemRestorePointCreationFrequency
try {
  Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction SilentlyContinue
  Set-ItemProperty $srKey SystemRestorePointCreationFrequency 0 -Type DWord
  Checkpoint-Computer -Description "OEMScout $stamp" -RestorePointType MODIFY_SETTINGS
  Say "  restore point created" Green
} catch { throw "Restore point failed ($($_.Exception.Message)) - aborting install." }
finally { if ($null -ne $old) { Set-ItemProperty $srKey SystemRestorePointCreationFrequency $old } else { Remove-ItemProperty $srKey SystemRestorePointCreationFrequency -ErrorAction SilentlyContinue } }

$dl = Join-Path $Cache 'packages'; New-Item -ItemType Directory -Force $dl | Out-Null
$codes = @{ 0 = 'Success'; 1 = 'Failed'; 2 = 'Success - reboot required'; 3 = 'Already current/soft dependency'; 4 = 'Missing prerequisite'; 5 = 'Not applicable to this system'; 6 = 'Success - rebooting' }
$reboot = $false
foreach ($t in ($todo | Sort-Object { $_.Risk -eq 'Firmware' })) {   # firmware last
  $file = Join-Path $dl (Split-Path $t.Url -Leaf)
  Say "-> $($t.Name) $($t.Installed) => $($t.Available)" Cyan
  try {
    Get-File $t.Url $file $t.Sha256
    if (-not (Test-DellSigned $file)) { throw "package signature is not a valid Dell signature" }
    $log = Join-Path $OutDir ("install-" + [IO.Path]::GetFileNameWithoutExtension($file) + ".log")
    $p = Start-Process $file -ArgumentList '/s', "/l=`"$log`"" -Wait -PassThru
    $msg = $codes[[int]$p.ExitCode]; if (-not $msg) { $msg = "exit $($p.ExitCode)" }
    if ($p.ExitCode -in 2, 6) { $reboot = $true }
    Say "   $msg" $(if ($p.ExitCode -in 0, 2, 3, 6) { 'Green' } else { 'Yellow' })
  } catch { Say "   FAILED: $($_.Exception.Message)" Red }
}
if ($reboot) { Say "`nReboot required to finish." Yellow } else { Say "`nDone. Re-run OEMScout to verify." Green }
