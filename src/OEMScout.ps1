<#
  OEMScout - OEM-aware driver, firmware and app updater for Windows.
  https://github.com/consigcody94/OEMScout   (MIT License)

  Reads the PC maker's own per-model catalog (Dell / Alienware, Lenovo, HP), matches it
  device-by-device against the live PnP inventory, and compares driver *versions*.
  Never downgrades. Verifies signatures and hashes before installing anything.

  Usage:
    .\OEMScout.ps1                               # scan + report (no admin needed)
    .\OEMScout.ps1 -Install                      # install "Safe" updates after a restore point (admin)
    .\OEMScout.ps1 -Install -Only 'Intel Rapid Storage Technology Driver'
    .\OEMScout.ps1 -Install -IncludeFirmware     # also BIOS / SSD firmware (needs AC power)
    .\OEMScout.ps1 -JsonOut result.json -Quiet   # machine-readable output (used by the GUI)
    .\OEMScout.ps1 -RegisterSchedule             # weekly check-only task with a notification
    .\OEMScout.ps1 -CatalogTest -Vendor HP -SystemId 8B41   # parse a catalog without matching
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
  [string]$OutDir = "$env:LOCALAPPDATA\OEMScout\reports",
  [switch]$Notify,
  [switch]$RegisterSchedule,
  [switch]$UnregisterSchedule,
  [ValidateSet('Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday')][string]$ScheduleDay = 'Sunday',
  [string]$ScheduleTime = '12:00',
  [switch]$SkipRestorePoint,
  [string[]]$Ignore,
  [string[]]$Unignore,
  [switch]$CatalogTest,
  [ValidateSet('Dell', 'Lenovo', 'HP')][string]$Vendor,
  [string]$SystemId
)
if ($PSVersionTable.PSVersion.Major -le 5) { $env:PSModulePath = @(([Environment]::GetFolderPath('MyDocuments') + '\WindowsPowerShell\Modules'), "$env:ProgramFiles\WindowsPowerShell\Modules", "$PSHOME\Modules") -join ';' }   # PowerShell 7 module paths break 5.1
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$Version = '1.1.0'
$Cache = "$env:LOCALAPPDATA\OEMScout\cache"
New-Item -ItemType Directory -Force $Cache, $OutDir | Out-Null
$TaskName = 'OEMScout Weekly Check'
$IgnoreFile = "$env:LOCALAPPDATA\OEMScout\ignore.txt"
$ignored = @(if (Test-Path $IgnoreFile) { Get-Content $IgnoreFile | Where-Object { $_.Trim() } })
if ($Ignore -or $Unignore) {
  $ignored = @(@($ignored + $Ignore) | Where-Object { $_ -and $Unignore -notcontains $_ } | Sort-Object -Unique)
  Set-Content $IgnoreFile $ignored -Encoding UTF8
  if ($Ignore) { Write-Host "Ignoring: $($Ignore -join '; ')" }
  if ($Unignore) { Write-Host "No longer ignoring: $($Unignore -join '; ')" }
  return
}

function Say($m, $c = 'Gray') { if (-not $Quiet) { Write-Host $m -ForegroundColor $c } }
function ConvertTo-Ver([string]$s) {
  if (-not $s) { return $null }
  $p = @([regex]::Matches($s, '\d+') | ForEach-Object { [int64]$_.Value } | Select-Object -First 4)
  if (-not $p.Count) { return $null }
  $p = @($p + @(0, 0, 0, 0))[0..3] | ForEach-Object { [int][math]::Min($_, [int]::MaxValue) }
  return [version]::new($p[0], $p[1], $p[2], $p[3])
}
function Text($node) { if ($node) { ($node.'#cdata-section', $node.InnerText | Where-Object { $_ } | Select-Object -First 1).Trim() } }
function Test-Signed($path, $signer) {
  $s = Get-AuthenticodeSignature $path
  return ($s.Status -eq 'Valid' -and $s.SignerCertificate.Subject -match $signer)
}
function Get-File($url, $dest, $sha256, [int]$maxAgeHours = 12) {
  if ((Test-Path $dest) -and -not $Refresh) {
    if ($sha256) { if ((Get-FileHash $dest -Algorithm SHA256).Hash -eq $sha256.ToUpper()) { return } }
    elseif ((Get-Item $dest).LastWriteTime -gt (Get-Date).AddHours(-$maxAgeHours)) { return }
  }
  Invoke-WebRequest -Uri $url -OutFile $dest -UseBasicParsing -TimeoutSec 600
  if ($sha256 -and (Get-FileHash $dest -Algorithm SHA256).Hash -ne $sha256.ToUpper()) { Remove-Item $dest -Force; throw "SHA256 mismatch for $url" }
}
function Expand-SignedCab($cab, $xml, $signer) {
  if (-not (Test-Signed $cab $signer)) { throw "Catalog $cab is not validly signed by the OEM" }
  Remove-Item $xml -Force -ErrorAction SilentlyContinue
  & expand.exe $cab $xml | Out-Null
  if (-not (Test-Path $xml)) { throw "Could not expand $cab" }
  return [xml](Get-Content $xml -Raw)
}
function Test-XmlSignature($path, $subject) {
  try {
    Add-Type -AssemblyName System.Security
    $doc = New-Object Xml.XmlDocument; $doc.PreserveWhitespace = $true; $doc.Load($path)
    $sig = $doc.GetElementsByTagName('Signature', 'http://www.w3.org/2000/09/xmldsig#')[0]; if (-not $sig) { return $false }
    $sx = New-Object Security.Cryptography.Xml.SignedXml $doc; $sx.LoadXml($sig)
    $cert = @($sx.KeyInfo | Where-Object { $_ -is [Security.Cryptography.Xml.KeyInfoX509Data] })[0].Certificates[0]
    return ($sx.CheckSignature($cert, $true) -and $cert.Subject -match $subject)
  } catch { return $false }
}
function Get-OsInfo {
  $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
  $build = [int]$cv.CurrentBuildNumber
  [pscustomobject]@{ Build = $build; Win11 = $build -ge 22000; Release = $cv.DisplayVersion }
}
function New-Component {
  [pscustomobject]@{
    Vendor = ''; Type = 'DRVR'; Name = ''; Category = ''; Criticality = ''; Available = ''; Released = ''
    Url = ''; Sha256 = ''; Size = 0; Signer = ''; InstallKind = ''; InstallCmd = ''; SuccessCodes = @(0)
    Targets = @(); AppKey = ''; DiskTokens = @(); PackageId = ''
  }
}

# ---------------- scheduled task management ----------------
if ($RegisterSchedule -or $UnregisterSchedule) {
  Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
  if ($UnregisterSchedule) { Say "Weekly check removed." Green; return }
  $act = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Quiet -Notify"
  $trg = New-ScheduledTaskTrigger -Weekly -DaysOfWeek $ScheduleDay -At $ScheduleTime
  $set = New-ScheduledTaskSettingsSet -StartWhenAvailable -RunOnlyIfNetworkAvailable -ExecutionTimeLimit (New-TimeSpan -Minutes 30) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
  $pri = New-ScheduledTaskPrincipal -UserId ([Security.Principal.WindowsIdentity]::GetCurrent().Name) -LogonType Interactive -RunLevel Limited
  Register-ScheduledTask -TaskName $TaskName -Action $act -Trigger $trg -Settings $set -Principal $pri -Description 'OEMScout: check-only scan of the OEM driver catalog. Never installs anything.' | Out-Null
  Say "Weekly check registered: every $ScheduleDay at $ScheduleTime (check only, never installs)." Green
  return
}

# ---------------- 1. System identity ----------------
$cs = Get-CimInstance Win32_ComputerSystem
$bios = Get-CimInstance Win32_BIOS
$os = Get-OsInfo
if (-not $Vendor) {
  $Vendor = switch -Regex ($cs.Manufacturer) { 'Dell|Alienware' { 'Dell' } '^LENOVO' { 'Lenovo' } '^HP|Hewlett' { 'HP' } default { '' } }
}
if (-not $SystemId) {
  $SystemId = switch ($Vendor) {
    'Dell'   { $cs.SystemSKUNumber }
    'Lenovo' { if ($cs.Model.Length -ge 4) { $cs.Model.Substring(0, 4) } }
    'HP'     { (Get-CimInstance Win32_BaseBoard).Product }
  }
}
$modelName = if ($Vendor -eq 'Lenovo') { (Get-CimInstance Win32_ComputerSystemProduct).Version } else { $cs.Model }
Say "OEMScout $Version  |  $($cs.Manufacturer) $modelName  |  $Vendor id $SystemId  |  BIOS $($bios.SMBIOSBIOSVersion)" Cyan

# ---------------- 2. Catalog adapters (each returns normalized components) ----------------
function Get-DellComponents($sku) {
  $signer = 'O=Dell'
  $idxCab = Join-Path $Cache 'dell_CatalogIndexPC.cab'
  Get-File 'https://downloads.dell.com/catalog/CatalogIndexPC.cab' $idxCab $null
  $idx = Expand-SignedCab $idxCab (Join-Path $Cache 'dell_CatalogIndexPC.xml') $signer
  $gm = $idx.GetElementsByTagName('GroupManifest') | Where-Object { @($_.GetElementsByTagName('Model') | Where-Object { $_.systemID -eq $sku }).Count } | Select-Object -First 1
  if (-not $gm) { throw "Dell system id $sku not found in the Dell catalog index" }
  $mi = $gm.ManifestInformation
  Say "Catalog: $(Text $gm.Display) (v$($mi.version))"
  $modelCab = Join-Path $Cache "dell_$sku.cab"
  Get-File "https://downloads.dell.com/$($mi.path)" $modelCab (($mi.Cryptography.Hash | Where-Object algorithm -eq 'SHA256').'#text')
  $cat = Expand-SignedCab $modelCab (Join-Path $Cache "dell_$sku.xml") $signer
  $newest = $cat.Manifest.SoftwareComponent | Group-Object { Text $_.Name.Display } | ForEach-Object {
    $_.Group | Sort-Object { ConvertTo-Ver $_.vendorVersion } -Descending | Select-Object -First 1 }
  foreach ($c in $newest) {
    $o = New-Component
    $o.Vendor = 'Dell'; $o.Type = $c.ComponentType.value; $o.Name = Text $c.Name.Display
    $o.Category = Text $c.Category.Display; $o.Criticality = Text $c.Criticality.Display
    $o.Available = $c.vendorVersion; $o.Released = ([string]$c.dateTime).Substring(0, 10)
    $o.Url = "https://downloads.dell.com/$($c.path)"; $o.Sha256 = ($c.Cryptography.Hash | Where-Object algorithm -eq 'SHA256').'#text'
    $o.Size = [int64]$c.size; $o.Signer = $signer; $o.InstallKind = 'DellDUP'; $o.PackageId = $c.releaseID
    $targets = foreach ($dev in $c.GetElementsByTagName('Device')) {
      $ids = @()
      foreach ($p in $dev.GetElementsByTagName('PCIInfo')) {
        $id = "PCI\VEN_$($p.vendorID)&DEV_$($p.deviceID)"
        if ($p.subDeviceID -and $p.subVendorID) { $id += "&SUBSYS_$($p.subDeviceID)$($p.subVendorID)" }
        $ids += $id
      }
      foreach ($g in $dev.GetElementsByTagName('Generic')) { $ids += $g.InnerText }
      if ($ids) { [pscustomobject]@{ Ids = $ids; Version = $(if ($dev.version) { $dev.version } else { $c.vendorVersion }) } }
    }
    $o.Targets = @($targets)
    if ($o.Type -eq 'APAC') {
      $label = Text ($c.GetElementsByTagName('Device') | Select-Object -First 1).Display
      $o.AppKey = switch -Regex ($o.Name) {
        'Command Center' { 'Command Center Package Manager|^CoreInstaller$' } 'Purchased Apps' { 'Purchased Apps' }
        'OS Recovery' { 'OS Recovery Plugin' } default { [regex]::Escape($label) } }
    }
    if ($o.Type -eq 'FRMW') { $o.DiskTokens = @(($o.Name -replace 'Solid State Drive Firmware Update', '').Trim().Split(' ') | Where-Object { $_ }) }
    $o
  }
}

function Get-LenovoComponents($mtm) {
  $signer = 'O=Lenovo'
  $osTag = if ($os.Win11) { 'Win11' } else { 'Win10' }
  $catFile = Join-Path $Cache "lenovo_${mtm}_$osTag.xml"
  try { Get-File "https://download.lenovo.com/catalog/${mtm}_$osTag.xml" $catFile $null }
  catch { if ($osTag -eq 'Win11') { $osTag = 'Win10'; $catFile = Join-Path $Cache "lenovo_${mtm}_Win10.xml"; Get-File "https://download.lenovo.com/catalog/${mtm}_Win10.xml" $catFile $null } else { throw } }
  $cat = [xml](Get-Content $catFile -Raw)
  $pkgs = @($cat.packages.package)
  if (-not $pkgs) { throw "Lenovo catalog for $mtm is empty" }
  Say "Catalog: Lenovo $mtm ($osTag, $($pkgs.Count) packages)"
  $dir = Join-Path $Cache "lenovo_$mtm"; New-Item -ItemType Directory -Force $dir | Out-Null
  foreach ($p in $pkgs) {
    $loc = [string]$p.location
    $descFile = Join-Path $dir (Split-Path $loc -Leaf)
    try { Get-File $loc $descFile ([string]$p.checksum.'#text') } catch { Say "  skipped $loc ($($_.Exception.Message))" DarkYellow; continue }
    if (-not (Test-XmlSignature $descFile $signer)) { Say "  skipped $(Split-Path $loc -Leaf): descriptor signature invalid" DarkYellow; continue }
    $x = [xml](Get-Content $descFile -Raw); $pk = $x.Package
    $o = New-Component
    $o.Vendor = 'Lenovo'; $o.Name = Text $pk.Title.Desc; $o.Category = [string]$p.category; $o.Available = $pk.version
    $o.Released = [string]$pk.ReleaseDate; $o.PackageId = $pk.id; $o.Signer = $signer; $o.InstallKind = 'LenovoCmd'
    $o.Criticality = switch ([string]$pk.Severity.type) { '1' { 'Critical' } '2' { 'Recommended' } default { 'Optional' } }
    $file = $x.GetElementsByTagName('Installer') | ForEach-Object { $_.GetElementsByTagName('File') } | Select-Object -First 1
    $base = $loc.Substring(0, $loc.LastIndexOf('/') + 1)
    $o.Url = $base + $file.Name; $o.Sha256 = [string]$file.CRC; $o.Size = [int64]$file.Size
    $o.InstallCmd = Text $pk.Install.Cmdline
    if ($pk.Install.rc) { $o.SuccessCodes = @(([string]$pk.Install.rc).Split(',') | ForEach-Object { [int]$_ }) }
    if ($o.Category -match 'BIOS') { $o.Type = 'BIOS' }
    elseif ($o.Category -match 'Firmware') { $o.Type = 'FRMW' }
    $di = $x.GetElementsByTagName('DetectInstall') | Select-Object -First 1
    $drivers = if ($di) { @($di.GetElementsByTagName('_Driver')) } else { @() }
    if (-not $o.Url -or -not $file) { continue }
    $o.Targets = @(foreach ($dv in $drivers) {
        $hw = @($dv.GetElementsByTagName('HardwareID') | ForEach-Object { Text $_ })
        $ver = [string]$dv.Version
        if ($hw -and $ver) { [pscustomobject]@{ Ids = $hw; Version = $ver.TrimEnd('^') } } })
    if ($o.Type -eq 'FRMW' -and -not $o.Targets) { continue }   # firmware we cannot detect is skipped
    $o
  }
}

function Get-HPComponents($platform) {
  $signer = 'O=HP Inc|O=Hewlett'
  $id = $platform.ToLower()
  $osVer = if ($os.Win11) { '11.0' } else { '10.0' }
  $releases = @($os.Release, '26h2', '25h2', '24h2', '23h2', '22h2', '21h2') | Where-Object { $_ } | ForEach-Object { $_.ToLower() } | Select-Object -Unique
  $cab = $null
  foreach ($r in $releases) {
    $f = Join-Path $Cache "hp_${id}_$r.cab"
    try { Get-File "https://hpia.hpcloud.hp.com/ref/$id/${id}_64_$osVer.$r.cab" $f $null; $cab = $f; break } catch { }
  }
  if (-not $cab) { throw "No HP reference file found for platform $platform" }
  $x = Expand-SignedCab $cab ($cab -replace '\.cab$', '.xml') $signer
  $sol = @{}; foreach ($u in $x.ImagePal.Solutions.UpdateInfo) { $sol[[string]$u.Id] = $u }
  Say "Catalog: HP platform $platform ($(Split-Path $cab -Leaf), $($sol.Count) SoftPaqs)"
  $targets = @{}
  foreach ($d in $x.ImagePal.Devices.Device) {
    $refs = @($d.Solutions.UpdateInfo | ForEach-Object { $_.IdRef }); if (-not $refs) { continue }
    $hw = [string]$d.HardwareId
    if (-not $hw) { $parts = ([string]$d.DeviceId).Split('\'); $hw = if ($parts.Count -ge 3) { ($parts[0..($parts.Count - 2)]) -join '\' } else { [string]$d.DeviceId } }
    $ids = @($hw, ($hw -replace '&REV_[0-9A-F]+', '')) | Select-Object -Unique
    foreach ($r in $refs) { if (-not $targets[$r]) { $targets[$r] = @() }; $targets[$r] += [pscustomobject]@{ Ids = $ids; Version = [string]$d.DriverVersion } }
  }
  foreach ($k in $sol.Keys) {
    $u = $sol[$k]
    $o = New-Component
    $o.Vendor = 'HP'; $o.Name = [string]$u.Name; $o.Category = [string]$u.Category; $o.Criticality = [string]$u.ReleaseType
    $o.Available = [string]$u.Version; $o.Released = [string]$u.DateReleased; $o.PackageId = $k
    $o.Url = 'https://' + ([string]$u.Url -replace '^(https?|ftp)://', ''); $o.Sha256 = [string]$u.SHA256; $o.Size = [int64]$u.Size
    $o.Signer = $signer; $o.InstallKind = 'HPSoftPaq'; $o.InstallCmd = [string]$u.SilentInstall; $o.SuccessCodes = @(0, 3010)
    if ($o.Category -match '^BIOS') { $o.Type = 'BIOS' }
    elseif ($o.Category -match '^Firmware') { $o.Type = 'FRMW' }
    $o.Targets = @($targets[$k])
    if ($o.Type -ne 'BIOS' -and -not $o.Targets) { continue }   # software without device detection is skipped
    $o
  }
}

# ---------------- catalog self-test (CI) ----------------
if ($CatalogTest) {
  if (-not $Vendor -or -not $SystemId) { throw "-CatalogTest needs -Vendor and -SystemId" }
  $comps = @(switch ($Vendor) { 'Dell' { Get-DellComponents $SystemId } 'Lenovo' { Get-LenovoComponents $SystemId } 'HP' { Get-HPComponents $SystemId } })
  $withTargets = @($comps | Where-Object { $_.Targets.Count })
  $ids = ($comps | ForEach-Object { $_.Targets } | ForEach-Object { $_.Ids }).Count
  Write-Host ("{0} {1}: {2} components, {3} with device targets, {4} hardware IDs" -f $Vendor, $SystemId, $comps.Count, $withTargets.Count, $ids)
  $comps | Select-Object -First 6 | ForEach-Object { Write-Host ("  [{0}] {1}  v{2}  targets={3}" -f $_.Type, $_.Name, $_.Available, $_.Targets.Count) }
  $bad = @($comps | Where-Object { -not $_.Url -or -not $_.Sha256 })
  if (-not $comps.Count -or -not $withTargets.Count -or $bad.Count) { Write-Host "CATALOG TEST FAILED ($($bad.Count) without url/hash)"; exit 1 }
  Write-Host "CATALOG TEST OK"; exit 0
}

# ---------------- 3. Inventory ----------------
Say "Inventorying devices..."
$drv = @{}
Get-CimInstance Win32_PnPSignedDriver | Where-Object DeviceID | ForEach-Object { $drv[$_.DeviceID] = $_ }
$devices = Get-CimInstance Win32_PnPEntity | ForEach-Object {
  $d = $drv[$_.DeviceID]
  [pscustomobject]@{
    Name = $_.Name; DeviceID = $_.DeviceID; Error = $_.ConfigManagerErrorCode
    HardwareIDs = @(@($_.HardwareID) + @($_.CompatibleID | Where-Object { $_ -match 'VEN_|VID_' -and $_ -notmatch 'CC_' })) | Where-Object { $_ }
    Version = $d.DriverVersion; Provider = $d.DriverProviderName; Inf = $d.InfName
    Date = $(if ($d.DriverDate) { $d.DriverDate.ToString('yyyy-MM-dd') })
  }
}
$hwIndex = @{}
foreach ($dv in $devices) { foreach ($h in $dv.HardwareIDs) { $k = $h.ToUpper(); if (-not $hwIndex[$k]) { $hwIndex[$k] = New-Object System.Collections.ArrayList }; if (-not $hwIndex[$k].Contains($dv)) { [void]$hwIndex[$k].Add($dv) } } }
$problems = @($devices | Where-Object { $_.Error -and $_.Error -ne 0 -and $_.Error -ne 22 })   # 22 = disabled by user
$apps = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue |
  Where-Object DisplayName | Select-Object DisplayName, DisplayVersion, Publisher
$biosVer = switch ($Vendor) {
  'HP'     { if ($bios.SMBIOSBIOSVersion -match 'Ver\.\s*([\d.]+)') { $Matches[1] } else { $bios.SMBIOSBIOSVersion } }
  'Lenovo' { if ($bios.SMBIOSBIOSVersion -match '\(([\d.]+)') { $Matches[1] } else { $bios.SMBIOSBIOSVersion } }
  default  { $bios.SMBIOSBIOSVersion }
}

# ---------------- 4. Fetch + evaluate ----------------
$results = New-Object System.Collections.ArrayList
$catalogError = $null
if ($Vendor -and $SystemId) {
  try {
    Say "Fetching $Vendor catalog..."
    $comps = @(switch ($Vendor) { 'Dell' { Get-DellComponents $SystemId } 'Lenovo' { Get-LenovoComponents $SystemId } 'HP' { Get-HPComponents $SystemId } })
  } catch { $catalogError = $_.Exception.Message; Say "Catalog step failed: $catalogError" Yellow; $comps = @() }
  foreach ($c in $comps) {
    $r = [ordered]@{
      Vendor = $c.Vendor; Type = $c.Type; Name = $c.Name; Category = $c.Category; Criticality = $c.Criticality
      Available = $c.Available; Installed = $null; Status = 'Not applicable'; Risk = ''; Devices = ''; Released = $c.Released
      Url = $c.Url; Sha256 = $c.Sha256; Size = $c.Size; Signer = $c.Signer; InstallKind = $c.InstallKind
      InstallCmd = $c.InstallCmd; SuccessCodes = $c.SuccessCodes; PackageId = $c.PackageId
    }
    if ($c.Type -eq 'BIOS') {
      $r.Installed = $biosVer; $r.Devices = 'System BIOS'
      $iv = ConvertTo-Ver $biosVer; $cv = ConvertTo-Ver $c.Available
      if ($iv -lt $cv) { $r.Status = 'UPDATE AVAILABLE'; $r.Risk = 'Firmware' } elseif ($iv -gt $cv) { $r.Status = 'Installed is NEWER - keep' } else { $r.Status = 'Current' }
    }
    elseif ($c.Type -eq 'APAC') {
      $a = $apps | Where-Object { $_.DisplayName -match $c.AppKey } | Sort-Object { ConvertTo-Ver $_.DisplayVersion } -Descending | Select-Object -First 1
      if ($a) {
        $r.Installed = $a.DisplayVersion; $r.Devices = $a.DisplayName
        $iv = ConvertTo-Ver $a.DisplayVersion; $cv = ConvertTo-Ver $c.Available
        if ($iv -lt $cv) { $r.Status = 'UPDATE AVAILABLE'; $r.Risk = 'Safe' } elseif ($iv -gt $cv) { $r.Status = 'Installed is NEWER - keep' } else { $r.Status = 'Current' }
      }
    }
    elseif ($c.DiskTokens.Count) {
      $tok = $c.DiskTokens
      $disk = Get-CimInstance Win32_DiskDrive | Where-Object { $m = $_.Model; @($tok | Where-Object { $m -notmatch [regex]::Escape($_) }).Count -eq 0 } | Select-Object -First 1
      if ($disk) {
        $r.Installed = $disk.FirmwareRevision; $r.Devices = $disk.Model
        if ($disk.FirmwareRevision -ne $c.Available) { $r.Status = 'UPDATE AVAILABLE'; $r.Risk = 'Firmware' } else { $r.Status = 'Current' }
      }
    }
    else {
      $hits = @(foreach ($t in $c.Targets) {
          $want = ConvertTo-Ver $t.Version
          foreach ($id in $t.Ids) { $k = ([string]$id).ToUpper(); if ($hwIndex[$k]) { foreach ($m in $hwIndex[$k]) { [pscustomobject]@{ Dev = $m; Want = $want } } } } })
      # one device can be matched by several IDs: keep its highest target
      $hits = @($hits | Group-Object { $_.Dev.DeviceID } | ForEach-Object { $_.Group | Sort-Object Want -Descending | Select-Object -First 1 })
      if ($hits.Count) {
        $older = @($hits | Where-Object { (ConvertTo-Ver $_.Dev.Version) -lt $_.Want })
        $newer = @($hits | Where-Object { (ConvertTo-Ver $_.Dev.Version) -gt $_.Want })
        $r.Installed = ($hits.Dev.Version | Sort-Object -Unique) -join ', '
        $r.Available = ($hits.Want | Sort-Object -Unique | ForEach-Object { $_.ToString() }) -join ', '
        $r.Devices = ($hits.Dev.Name | Sort-Object -Unique) -join '; '
        $risk = if ($c.Type -eq 'FRMW') { 'Firmware' } else { 'Safe' }
        if ($older.Count -and $newer.Count) { $r.Status = 'MIXED (some devices newer)'; $r.Risk = 'Review' }
        elseif ($older.Count) { $r.Status = 'UPDATE AVAILABLE'; $r.Risk = $risk }
        elseif ($newer.Count) { $r.Status = 'Installed is NEWER - keep' }
        else { $r.Status = 'Current' }
      }
    }
    [void]$results.Add([pscustomobject]$r)
  }
  # components the user chose to ignore
  $results | Where-Object { $ignored -contains $_.Name -and $_.Status -ne 'Not applicable' } | ForEach-Object { $_.Status = 'Ignored'; $_.Risk = '' }
  # several packages can map to the same installed app: keep only the newest
  $results | Where-Object { $_.Type -eq 'APAC' -and $_.Status -eq 'UPDATE AVAILABLE' } | Group-Object Devices | ForEach-Object {
    $_.Group | Sort-Object { ConvertTo-Ver $_.Available } -Descending | Select-Object -Skip 1 | ForEach-Object { $_.Status = 'Superseded'; $_.Risk = '' } }
} else { Say "Unsupported manufacturer '$($cs.Manufacturer)': only Windows Update and problem-device checks will run." Yellow }

# ---------------- 5. Windows Update driver offers ----------------
$wu = @()
if (-not $NoWindowsUpdate) {
  Say "Asking Windows Update for driver offers..."
  try {
    $s = (New-Object -ComObject Microsoft.Update.Session).CreateUpdateSearcher()
    $res = $s.Search("IsInstalled=0 and Type='Driver' and IsHidden=0")
    $wu = @(foreach ($u in $res.Updates) {
        $hw = [string]$u.DriverHardwareID; $cur = if ($hw -and $hwIndex[$hw.ToUpper()]) { $hwIndex[$hw.ToUpper()][0] }
        [pscustomobject]@{ Title = $u.Title; Class = $u.DriverClass; Date = $u.DriverVerDate.ToString('yyyy-MM-dd'); HardwareID = $hw
          CurrentDriver = $(if ($cur) { "$($cur.Version) ($($cur.Provider), $($cur.Date))" }) } })
  } catch { Say "  Windows Update query failed: $($_.Exception.Message)" Yellow }
}

# ---------------- 6. Report ----------------
$applicable = @($results | Where-Object Status -ne 'Not applicable' | Sort-Object @{e = { $_.Status -notmatch 'UPDATE|MIXED' } }, Type, Name)
$updates = @($applicable | Where-Object Status -match '^UPDATE|MIXED')
Say "`n=== $Vendor catalog: components that apply to this PC ===" Cyan
if (-not $Quiet) { $applicable | Format-Table -AutoSize -Wrap Type, Name, Installed, Available, Status, Risk | Out-String -Width 220 | Write-Host }
Say ("Skipped {0} catalog entries for hardware this PC does not have." -f @($results | Where-Object Status -eq 'Not applicable').Count) DarkGray
Say "`n=== Windows Update driver offers ===" Cyan
if ($wu.Count -and -not $Quiet) { $wu | Format-Table -AutoSize -Wrap Title, Date, CurrentDriver | Out-String -Width 220 | Write-Host } elseif (-not $wu.Count) { Say "  none" }
Say "`n=== Problem devices ===" Cyan
if ($problems.Count -and -not $Quiet) { $problems | Format-Table -AutoSize Name, Error, DeviceID | Out-String -Width 220 | Write-Host } elseif (-not $problems.Count) { Say "  none - every device has a working driver" Green }

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$enc = { param($t) [System.Net.WebUtility]::HtmlEncode([string]$t) }
$rows = ($applicable | ForEach-Object {
    $cls = if ($_.Status -match 'UPDATE|MIXED') { 'upd' } elseif ($_.Status -match 'NEWER') { 'new' } else { 'ok' }
    "<tr class='$cls'><td>$(& $enc $_.Type)</td><td><b>$(& $enc $_.Name)</b><div class='d'>$(& $enc $_.Devices)</div></td><td>$(& $enc $_.Installed)</td><td>$(& $enc $_.Available)</td><td>$(& $enc $_.Released)</td><td>$(& $enc $_.Status)</td></tr>" }) -join "`n"
$wuRows = ($wu | ForEach-Object { "<tr><td>$(& $enc $_.Title)</td><td>$(& $enc $_.Date)</td><td>$(& $enc $_.CurrentDriver)</td></tr>" }) -join "`n"
$pbRows = ($problems | ForEach-Object { "<tr><td>$(& $enc $_.Name)</td><td>$($_.Error)</td><td>$(& $enc $_.DeviceID)</td></tr>" }) -join "`n"
$html = @"
<!DOCTYPE html><html><head><meta charset='utf-8'><title>OEMScout report</title><style>
body{font:14px 'Segoe UI',sans-serif;margin:32px;background:#f6f8fb;color:#1f2937}h1{font-size:22px;margin:0 0 4px}h2{font-size:15px;margin:28px 0 8px;color:#334155}
.meta{color:#64748b}table{border-collapse:collapse;width:100%;background:#fff;border:1px solid #e2e8f0}td,th{border-bottom:1px solid #e2e8f0;padding:8px 10px;text-align:left;vertical-align:top}
th{background:#f1f5f9;font-weight:600;font-size:12px;color:#475569}tr.upd td:last-child{color:#b45309;font-weight:600}tr.new td:last-child{color:#0369a1}.d{color:#94a3b8;font-size:12px}</style></head><body>
<h1>OEMScout report</h1><div class='meta'>$(& $enc "$($cs.Manufacturer) $modelName") &middot; $Vendor id $SystemId &middot; BIOS $($bios.SMBIOSBIOSVersion) &middot; $(Get-Date) &middot; OEMScout $Version</div>
<h2>Catalog components that apply to this PC</h2><table><tr><th>Type</th><th>Component</th><th>Installed</th><th>OEM latest</th><th>Released</th><th>Status</th></tr>$(if ($rows) { $rows } else { '<tr><td colspan=6>none</td></tr>' })</table>
<h2>Windows Update driver offers</h2><table><tr><th>Title</th><th>Date</th><th>Current driver</th></tr>$(if ($wuRows) { $wuRows } else { '<tr><td colspan=3>none</td></tr>' })</table>
<h2>Problem devices</h2><table><tr><th>Device</th><th>Code</th><th>ID</th></tr>$(if ($pbRows) { $pbRows } else { '<tr><td colspan=3>none</td></tr>' })</table>
</body></html>
"@
$htmlPath = Join-Path $OutDir "OEMScout-$stamp.html"
$html | Set-Content $htmlPath -Encoding UTF8
$json = [ordered]@{ tool = "OEMScout $Version"; scanned = (Get-Date).ToString('s'); system = "$($cs.Manufacturer) $modelName"; vendor = $Vendor; sku = $SystemId; bios = $bios.SMBIOSBIOSVersion
  catalogError = $catalogError; report = $htmlPath; components = @($applicable); windowsUpdate = @($wu); problems = @($problems | Select-Object Name, Error, DeviceID) } | ConvertTo-Json -Depth 5
$json | Set-Content (Join-Path $OutDir "OEMScout-$stamp.json") -Encoding UTF8
if ($JsonOut) { $json | Set-Content $JsonOut -Encoding UTF8 }
Say "`nReport: $htmlPath" Green

# ---------------- 7. Notification (scheduled check) ----------------
if ($Notify -and ($updates.Count -or $wu.Count -or $problems.Count)) {
  try {
    [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
    [void][Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]
    $parts = @(); if ($updates.Count) { $parts += "$($updates.Count) OEM update(s)" }; if ($wu.Count) { $parts += "$($wu.Count) Windows Update driver(s)" }; if ($problems.Count) { $parts += "$($problems.Count) problem device(s)" }
    $line = [Security.SecurityElement]::Escape(($parts -join ', '))
    $launch = [Security.SecurityElement]::Escape(([uri]$htmlPath).AbsoluteUri)
    $tx = New-Object Windows.Data.Xml.Dom.XmlDocument
    $tx.LoadXml("<toast activationType='protocol' launch='$launch'><visual><binding template='ToastGeneric'><text>OEMScout</text><text>$line available for this PC.</text><text>Click to open the report. Open OEMScout to install.</text></binding></visual></toast>")
    $aumid = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
    [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($aumid).Show([Windows.UI.Notifications.ToastNotification]::new($tx))
  } catch { Say "Notification failed: $($_.Exception.Message)" Yellow }
}

# ---------------- 8. Install ----------------
$todo = @($applicable | Where-Object { $_.Status -eq 'UPDATE AVAILABLE' -and ($_.Risk -eq 'Safe' -or ($IncludeFirmware -and $_.Risk -eq 'Firmware')) })
if ($Only) { $todo = @($todo | Where-Object { $Only -contains $_.Name }) }
if (-not $Install) { if ($todo.Count) { Say "$($todo.Count) safe update(s) available. Re-run elevated with -Install to apply." Yellow }; return }
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw "-Install needs an elevated PowerShell." }
if (-not $todo.Count) { Say "Nothing to install." Green; return }
if ($todo | Where-Object Risk -eq 'Firmware') {
  $bat = Get-CimInstance Win32_Battery
  if ($bat -and $bat.BatteryStatus -ne 2) { throw "Firmware updates need the charger plugged in." }
}

if ($SkipRestorePoint) {
  Say "Skipping restore point (requested with -SkipRestorePoint)." Yellow
} else {
  Say "Creating restore point..." Cyan
  $srKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
  $old = (Get-ItemProperty $srKey -ErrorAction SilentlyContinue).SystemRestorePointCreationFrequency
  try {
    Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction SilentlyContinue
    Set-ItemProperty $srKey SystemRestorePointCreationFrequency 0 -Type DWord
    Checkpoint-Computer -Description "OEMScout $stamp" -RestorePointType MODIFY_SETTINGS
    Say "  restore point created" Green
  } catch { throw "Restore point failed ($($_.Exception.Message)) - aborting install. Use -SkipRestorePoint to install without one." }
  finally { if ($null -ne $old) { Set-ItemProperty $srKey SystemRestorePointCreationFrequency $old } else { Remove-ItemProperty $srKey SystemRestorePointCreationFrequency -ErrorAction SilentlyContinue } }
}

$dl = Join-Path $Cache 'packages'; New-Item -ItemType Directory -Force $dl | Out-Null
$dellCodes = @{ 0 = 'Success'; 1 = 'Failed'; 2 = 'Success - reboot required'; 3 = 'Already current/soft dependency'; 4 = 'Missing prerequisite'; 5 = 'Not applicable to this system'; 6 = 'Success - rebooting' }
$reboot = $false
foreach ($t in ($todo | Sort-Object { $_.Risk -eq 'Firmware' })) {   # firmware last
  Say "-> $($t.Name) $($t.Installed) => $($t.Available)" Cyan
  try {
    $pkgDir = Join-Path $dl ($t.Vendor + '_' + ($(if ($t.PackageId) { $t.PackageId } else { [IO.Path]::GetFileNameWithoutExtension($t.Url) }) -replace '[^\w.-]', '_'))
    New-Item -ItemType Directory -Force $pkgDir | Out-Null
    $file = Join-Path $pkgDir (Split-Path $t.Url -Leaf)
    Get-File $t.Url $file $t.Sha256
    if (-not (Test-Signed $file $t.Signer)) { throw "package is not validly signed by the OEM" }
    $log = Join-Path $OutDir ("install-" + [IO.Path]::GetFileNameWithoutExtension($file) + ".log")
    switch ($t.InstallKind) {
      'DellDUP' {
        $p = Start-Process $file -ArgumentList '/s', "/l=`"$log`"" -Wait -PassThru
        $code = [int]$p.ExitCode; $msg = $dellCodes[$code]; if (-not $msg) { $msg = "exit $code" }
        $ok = $code -in 0, 2, 3, 6; if ($code -in 2, 6) { $reboot = $true }
      }
      'LenovoCmd' {
        $cmd = $t.InstallCmd -replace '%PACKAGEPATH%', $pkgDir
        $p = Start-Process cmd.exe -ArgumentList "/c `"$cmd`"" -WorkingDirectory $pkgDir -Wait -PassThru -WindowStyle Hidden
        $code = [int]$p.ExitCode; $ok = $t.SuccessCodes -contains $code; if ($code -eq 3010) { $reboot = $true }
        $msg = if ($ok) { if ($code -eq 3010) { 'Success - reboot required' } else { 'Success' } } else { "Failed (exit $code)" }
      }
      'HPSoftPaq' {
        $ext = Join-Path $pkgDir 'x'
        $p = Start-Process $file -ArgumentList '/s', '/e', '/f', "`"$ext`"" -Wait -PassThru
        if ($p.ExitCode -ne 0 -or -not (Test-Path $ext)) { throw "SoftPaq extraction failed (exit $($p.ExitCode))" }
        $p = Start-Process cmd.exe -ArgumentList "/c $($t.InstallCmd)" -WorkingDirectory $ext -Wait -PassThru -WindowStyle Hidden
        $code = [int]$p.ExitCode; $ok = $t.SuccessCodes -contains $code; if ($code -eq 3010) { $reboot = $true }
        $msg = if ($ok) { if ($code -eq 3010) { 'Success - reboot required' } else { 'Success' } } else { "Failed (exit $code)" }
      }
    }
    Say "   $msg" $(if ($ok) { 'Green' } else { 'Yellow' })
  } catch { Say "   FAILED: $($_.Exception.Message)" Red }
}
if ($reboot) { Say "`nReboot required to finish." Yellow } else { Say "`nDone. Re-run OEMScout to verify." Green }
