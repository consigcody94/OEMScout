if ($PSVersionTable.PSVersion.Major -le 5) { $env:PSModulePath = @(([Environment]::GetFolderPath('MyDocuments') + '\WindowsPowerShell\Modules'), "$env:ProgramFiles\WindowsPowerShell\Modules", "$PSHOME\Modules") -join ';' }   # PowerShell 7 module paths break 5.1
# OEMScout GUI - WPF front end for OEMScout.ps1  (MIT License)
# Run via OEMScout.cmd, or: powershell -STA -ExecutionPolicy Bypass -File OEMScout.GUI.ps1
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$Root    = Split-Path $PSScriptRoot -Parent
$Engine  = Join-Path $PSScriptRoot 'OEMScout.ps1'
$Mark    = Join-Path $Root 'assets\mark.png'
$Icon    = Join-Path $Root 'assets\app.ico'
$Work    = "$env:LOCALAPPDATA\OEMScout"; New-Item -ItemType Directory -Force $Work | Out-Null
$AppVer  = if ((Get-Content $Engine -Raw) -match "\`$Version = '([\d.]+)'") { $Matches[1] } else { '' }
$TaskName = 'OEMScout Weekly Check'

Add-Type -Language CSharp @"
using System.ComponentModel;
public class ScoutRow : INotifyPropertyChanged {
  public event PropertyChangedEventHandler PropertyChanged;
  void N(string p) { if (PropertyChanged != null) PropertyChanged(this, new PropertyChangedEventArgs(p)); }
  bool _sel, _can;
  public bool Selected { get { return _sel; } set { _sel = value; N("Selected"); } }
  public bool CanSelect { get { return _can; } set { _can = value; N("CanSelect"); } }
  public bool IsUpdate { get; set; }
  public string Type { get; set; }
  public string Name { get; set; }
  public string Devices { get; set; }
  public string Installed { get; set; }
  public string Available { get; set; }
  public string Released { get; set; }
  public string Status { get; set; }
  public string Risk { get; set; }
  public string StatusText { get; set; }
  public string StatusColor { get; set; }
}
"@

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="OEMScout" Width="1120" Height="720" MinWidth="880" MinHeight="520"
        WindowStartupLocation="CenterScreen" Background="#F4F6F9" FontFamily="Segoe UI" FontSize="13" Foreground="#1F2937"
        TextOptions.TextFormattingMode="Display" UseLayoutRounding="True">
  <Window.Resources>
    <Style x:Key="Btn" TargetType="Button">
      <Setter Property="Foreground" Value="#1F2937"/><Setter Property="Background" Value="#FFFFFF"/>
      <Setter Property="BorderBrush" Value="#CBD2DC"/><Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Padding" Value="14,6"/><Setter Property="Margin" Value="8,0,0,0"/><Setter Property="MinWidth" Value="88"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="Button">
          <Border x:Name="b" CornerRadius="4" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" Padding="{TemplateBinding Padding}">
            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#EEF2F7"/></Trigger>
            <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Background" Value="#E2E8F0"/></Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter Property="Foreground" Value="#9CA3AF"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Primary" TargetType="Button" BasedOn="{StaticResource Btn}">
      <Setter Property="Background" Value="#1D63C9"/><Setter Property="BorderBrush" Value="#1D63C9"/><Setter Property="Foreground" Value="#FFFFFF"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="Button">
          <Border x:Name="b" CornerRadius="4" Background="{TemplateBinding Background}" Padding="{TemplateBinding Padding}">
            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#1853A9"/></Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Background" Value="#A9C3EA"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Stat" TargetType="TextBlock"><Setter Property="Margin" Value="0,0,22,0"/><Setter Property="Foreground" Value="#4B5563"/></Style>
  </Window.Resources>
  <DockPanel>
    <Border DockPanel.Dock="Top" Background="#FFFFFF" BorderBrush="#E3E8EF" BorderThickness="0,0,0,1" Padding="20,14">
      <Grid>
        <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
        <Image x:Name="MarkImg" Width="40" Height="40" Margin="0,0,12,0" RenderOptions.BitmapScalingMode="HighQuality"/>
        <StackPanel Grid.Column="1" VerticalAlignment="Center">
          <TextBlock Text="OEMScout" FontSize="18" FontWeight="SemiBold" Foreground="#0F2B5B"/>
          <TextBlock x:Name="SysText" Foreground="#6B7280" TextTrimming="CharacterEllipsis" Text="Checking this PC against its manufacturer's catalog..."/>
        </StackPanel>
        <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center">
          <Button x:Name="ReportBtn" Content="View report" Style="{StaticResource Btn}" IsEnabled="False"/>
          <Button x:Name="ScanBtn" Content="Rescan" Style="{StaticResource Btn}"/>
          <Button x:Name="InstallBtn" Content="Install selected" Style="{StaticResource Primary}" IsEnabled="False"/>
        </StackPanel>
      </Grid>
    </Border>

    <Border DockPanel.Dock="Bottom" Background="#FFFFFF" BorderBrush="#E3E8EF" BorderThickness="0,1,0,0" Padding="20,7">
      <Grid>
        <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
          <ProgressBar x:Name="Busy" Width="90" Height="4" Margin="0,0,10,0" Visibility="Collapsed" IsIndeterminate="True" Foreground="#1D63C9" Background="#E5E7EB" BorderThickness="0"/>
          <TextBlock x:Name="StatusText" Foreground="#6B7280" Text="Ready"/>
        </StackPanel>
        <CheckBox x:Name="RestoreChk" Grid.Column="1" Content="Create restore point" IsChecked="True" Foreground="#4B5563" VerticalAlignment="Center" Margin="0,0,18,0" ToolTip="Recommended. Untick to install faster and save disk space, without a way to roll back."/>
        <CheckBox x:Name="WeeklyChk" Grid.Column="2" Content="Weekly check" Foreground="#4B5563" VerticalAlignment="Center" Margin="0,0,18,0" ToolTip="Scan every Sunday and show a notification when updates are available. Never installs anything on its own."/>
        <CheckBox x:Name="FwChk" Grid.Column="3" Content="Allow BIOS / firmware" Foreground="#4B5563" VerticalAlignment="Center" Margin="0,0,18,0" ToolTip="Firmware updates are opt-in and require the charger to be connected."/>
        <TextBlock x:Name="VerText" Grid.Column="4" Foreground="#9CA3AF" VerticalAlignment="Center"/>
      </Grid>
    </Border>

    <Grid Margin="20,14,20,14">
      <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
      <Grid Margin="2,0,2,10">
        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
          <TextBlock Style="{StaticResource Stat}"><Run x:Name="CUpd" Text="-" FontWeight="SemiBold" Foreground="#B45309"/><Run Text=" updates available"/></TextBlock>
          <TextBlock Style="{StaticResource Stat}"><Run x:Name="COk" Text="-" FontWeight="SemiBold" Foreground="#15803D"/><Run Text=" up to date"/></TextBlock>
          <TextBlock Style="{StaticResource Stat}"><Run x:Name="CNew" Text="-" FontWeight="SemiBold" Foreground="#1D63C9"/><Run Text=" newer than OEM (kept)"/></TextBlock>
          <TextBlock Style="{StaticResource Stat}"><Run x:Name="CWu" Text="-" FontWeight="SemiBold"/><Run Text=" Windows Update offers"/></TextBlock>
          <TextBlock Style="{StaticResource Stat}"><Run x:Name="CPb" Text="-" FontWeight="SemiBold"/><Run Text=" problem devices"/></TextBlock>
        </StackPanel>
        <CheckBox x:Name="ShowAllChk" Content="Show up-to-date items" HorizontalAlignment="Right" VerticalAlignment="Center" Foreground="#4B5563"/>
      </Grid>

      <Border Grid.Row="1" Background="#FFFFFF" BorderBrush="#E3E8EF" BorderThickness="1" CornerRadius="6">
        <Grid>
          <DataGrid x:Name="Grid" AutoGenerateColumns="False" CanUserAddRows="False" HeadersVisibility="Column" GridLinesVisibility="Horizontal"
                    HorizontalGridLinesBrush="#EEF1F5" Background="Transparent" RowBackground="#FFFFFF" BorderThickness="0"
                    RowHeight="46" SelectionMode="Single" CanUserResizeRows="False" CanUserReorderColumns="False">
            <DataGrid.ContextMenu>
              <ContextMenu>
                <MenuItem Header="Ignore this update"/>
                <MenuItem Header="Stop ignoring"/>
              </ContextMenu>
            </DataGrid.ContextMenu>
            <DataGrid.ColumnHeaderStyle>
              <Style TargetType="DataGridColumnHeader">
                <Setter Property="Background" Value="#F8FAFC"/><Setter Property="Foreground" Value="#6B7280"/>
                <Setter Property="FontWeight" Value="SemiBold"/><Setter Property="FontSize" Value="12"/><Setter Property="Padding" Value="10,7"/>
                <Setter Property="BorderBrush" Value="#E3E8EF"/><Setter Property="BorderThickness" Value="0,0,0,1"/>
              </Style>
            </DataGrid.ColumnHeaderStyle>
            <DataGrid.CellStyle>
              <Style TargetType="DataGridCell">
                <Setter Property="BorderThickness" Value="0"/><Setter Property="Padding" Value="10,0"/><Setter Property="Foreground" Value="#1F2937"/>
                <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="DataGridCell">
                  <Border Padding="{TemplateBinding Padding}" Background="Transparent"><ContentPresenter VerticalAlignment="Center"/></Border>
                </ControlTemplate></Setter.Value></Setter>
              </Style>
            </DataGrid.CellStyle>
            <DataGrid.RowStyle>
              <Style TargetType="DataGridRow">
                <Style.Triggers>
                  <Trigger Property="IsMouseOver" Value="True"><Setter Property="Background" Value="#F7F9FC"/></Trigger>
                  <Trigger Property="IsSelected" Value="True"><Setter Property="Background" Value="#EEF4FD"/></Trigger>
                </Style.Triggers>
              </Style>
            </DataGrid.RowStyle>
            <DataGrid.Columns>
              <DataGridTemplateColumn Width="40">
                <DataGridTemplateColumn.CellTemplate><DataTemplate>
                  <CheckBox IsChecked="{Binding Selected, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged}" IsEnabled="{Binding CanSelect}" HorizontalAlignment="Center"/>
                </DataTemplate></DataGridTemplateColumn.CellTemplate>
              </DataGridTemplateColumn>
              <DataGridTemplateColumn Header="Component" Width="*" IsReadOnly="True">
                <DataGridTemplateColumn.CellTemplate><DataTemplate>
                  <StackPanel><TextBlock Text="{Binding Name}" TextTrimming="CharacterEllipsis"/>
                    <TextBlock Text="{Binding Devices}" Foreground="#9CA3AF" FontSize="11.5" TextTrimming="CharacterEllipsis"/></StackPanel>
                </DataTemplate></DataGridTemplateColumn.CellTemplate>
              </DataGridTemplateColumn>
              <DataGridTextColumn Header="Type" Binding="{Binding Type}" Width="62" IsReadOnly="True"/>
              <DataGridTextColumn Header="Installed" Binding="{Binding Installed}" Width="160" IsReadOnly="True"/>
              <DataGridTextColumn Header="Available" Binding="{Binding Available}" Width="160" IsReadOnly="True"/>
              <DataGridTextColumn Header="Released" Binding="{Binding Released}" Width="92" IsReadOnly="True"/>
              <DataGridTemplateColumn Header="Status" Width="150" IsReadOnly="True">
                <DataGridTemplateColumn.CellTemplate><DataTemplate>
                  <StackPanel Orientation="Horizontal">
                    <Ellipse Width="7" Height="7" Fill="{Binding StatusColor}" Margin="0,0,7,0" VerticalAlignment="Center"/>
                    <TextBlock Text="{Binding StatusText}" Foreground="{Binding StatusColor}"/>
                  </StackPanel>
                </DataTemplate></DataGridTemplateColumn.CellTemplate>
              </DataGridTemplateColumn>
            </DataGrid.Columns>
          </DataGrid>
          <TextBlock x:Name="EmptyText" HorizontalAlignment="Center" VerticalAlignment="Center" Foreground="#9CA3AF" Visibility="Collapsed"/>
        </Grid>
      </Border>
    </Grid>
  </DockPanel>
</Window>
'@

$win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$ui = @{}; foreach ($n in 'MarkImg', 'SysText', 'FwChk', 'RestoreChk', 'WeeklyChk', 'ShowAllChk', 'ReportBtn', 'ScanBtn', 'InstallBtn', 'CUpd', 'COk', 'CNew', 'CWu', 'CPb', 'Grid', 'StatusText', 'Busy', 'VerText', 'EmptyText') { $ui[$n] = $win.FindName($n) }
if (Test-Path $Mark) { $ui.MarkImg.Source = [Windows.Media.Imaging.BitmapImage]::new([uri]$Mark) }
if (Test-Path $Icon) { $win.Icon = [Windows.Media.Imaging.BitmapFrame]::Create([uri]$Icon) }
$ui.VerText.Text = "v$AppVer"
$ui.WeeklyChk.IsChecked = [bool](Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue)
$rows = New-Object System.Collections.ObjectModel.ObservableCollection[ScoutRow]
$ui.Grid.ItemsSource = $rows
$view = [Windows.Data.CollectionViewSource]::GetDefaultView($rows)
$view.Filter = [Predicate[object]] { param($r) $ui.ShowAllChk.IsChecked -or $r.IsUpdate }
$script:report = $null; $script:proc = $null; $script:onDone = $null; $script:busy = $false

function Update-InstallButton {
  $n = @($rows | Where-Object Selected).Count
  $ui.InstallBtn.Content = if ($n) { "Install selected ($n)" } else { 'Install selected' }
  $ui.InstallBtn.IsEnabled = $n -gt 0 -and -not $script:busy
}
function Set-Busy($on, $msg) {
  $script:busy = $on; $ui.StatusText.Text = $msg
  $ui.Busy.Visibility = if ($on) { 'Visible' } else { 'Collapsed' }
  $ui.ScanBtn.IsEnabled = -not $on; Update-InstallButton
}
function Update-Empty {
  $visible = @($rows | Where-Object { $ui.ShowAllChk.IsChecked -or $_.IsUpdate }).Count
  $ui.EmptyText.Visibility = if ($visible -or $script:busy) { 'Collapsed' } else { 'Visible' }
  $ui.EmptyText.Text = if ($rows.Count) { 'Everything is up to date.' } else { 'No catalog components matched this PC.' }
}

function Start-Engine([string]$cmd, [switch]$Elevated, [scriptblock]$Done) {
  $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))
  $psi = @{ FilePath = 'powershell.exe'; ArgumentList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', $enc); PassThru = $true; WindowStyle = 'Hidden' }
  if ($Elevated) { $psi.Verb = 'RunAs' }
  try { $script:proc = Start-Process @psi } catch { Set-Busy $false "Cancelled"; return }
  $script:onDone = $Done
  $t = New-Object Windows.Threading.DispatcherTimer; $t.Interval = [TimeSpan]::FromMilliseconds(400)
  $t.Add_Tick({ if ($script:proc.HasExited) { $this.Stop(); & $script:onDone } })
  $t.Start()
}

function Import-Result($path) {
  $r = Get-Content $path -Raw | ConvertFrom-Json
  $script:report = $r.report; $ui.ReportBtn.IsEnabled = [bool]$r.report
  $ui.SysText.Text = "$($r.system)   |   $($r.vendor) $($r.sku)   |   BIOS $($r.bios)   |   checked $(([datetime]$r.scanned).ToString('t'))"
  $rows.Clear()
  foreach ($c in $r.components) {
    $row = New-Object ScoutRow
    $row.Type = switch ($c.Type) { 'DRVR' { 'Driver' } 'APAC' { 'App' } 'BIOS' { 'BIOS' } 'FRMW' { 'Firmware' } default { $c.Type } }; $row.Name = $c.Name; $row.Devices = $c.Devices; $row.Installed = $c.Installed; $row.Available = $c.Available
    $row.Released = $c.Released; $row.Status = $c.Status; $row.Risk = $c.Risk
    $row.IsUpdate = $c.Status -match '^UPDATE|MIXED'
    switch -Regex ($c.Status) {
      '^UPDATE'    { $row.StatusColor = '#B45309'; $row.StatusText = if ($c.Risk -eq 'Firmware') { 'Firmware update' } else { 'Update available' } }
      'MIXED'      { $row.StatusColor = '#B45309'; $row.StatusText = 'Review' }
      'NEWER'      { $row.StatusColor = '#1D63C9'; $row.StatusText = 'Newer (kept)' }
      'Superseded' { $row.StatusColor = '#9CA3AF'; $row.StatusText = 'Superseded' }
      'Ignored'    { $row.StatusColor = '#9CA3AF'; $row.StatusText = 'Ignored' }
      default      { $row.StatusColor = '#15803D'; $row.StatusText = 'Up to date' }
    }
    $row.CanSelect = $c.Status -eq 'UPDATE AVAILABLE' -and ($c.Risk -eq 'Safe' -or ($c.Risk -eq 'Firmware' -and $ui.FwChk.IsChecked))
    $row.Selected = $row.CanSelect -and $c.Risk -eq 'Safe'
    $row.Add_PropertyChanged({ Update-InstallButton })
    $rows.Add($row)
  }
  $view.Refresh()
  $ui.CUpd.Text = @($r.components | Where-Object { $_.Status -match '^UPDATE|MIXED' }).Count
  $ui.COk.Text  = @($r.components | Where-Object Status -eq 'Current').Count
  $ui.CNew.Text = @($r.components | Where-Object Status -match 'NEWER').Count
  $ui.CWu.Text  = @($r.windowsUpdate).Count
  $ui.CPb.Text  = @($r.problems).Count
  Update-InstallButton
  if ($r.catalogError) { $ui.StatusText.Text = "Catalog unavailable: $($r.catalogError)" }
}

function Invoke-Scan {
  $script:out = Join-Path $Work 'last-scan.json'; Remove-Item $script:out -ErrorAction SilentlyContinue
  $script:err = Join-Path $Work 'last-scan.err'; Remove-Item $script:err -ErrorAction SilentlyContinue
  Set-Busy $true 'Scanning devices, downloading the signed OEM catalog and checking Windows Update...'
  Start-Engine "try { & '$Engine' -Quiet -JsonOut '$($script:out)' } catch { `$_ | Out-String | Set-Content '$($script:err)'; exit 1 }" -Done {
    if (Test-Path $script:out) { Set-Busy $false 'Scan complete'; Import-Result $script:out }
    else { $m = if (Test-Path $script:err) { (Get-Content $script:err -Raw).Trim() } else { 'unknown error' }; Set-Busy $false "Scan failed: $m" }
    Update-Empty
  }
}

$ui.ScanBtn.Add_Click({ Invoke-Scan })
$ui.ReportBtn.Add_Click({ if ($script:report -and (Test-Path $script:report)) { Start-Process $script:report } })
$ui.ShowAllChk.Add_Click({ $view.Refresh(); Update-Empty })
$ui.FwChk.Add_Click({ foreach ($r in $rows) { if ($r.Risk -eq 'Firmware' -and $r.Status -eq 'UPDATE AVAILABLE') { $r.CanSelect = [bool]$ui.FwChk.IsChecked; if (-not $r.CanSelect) { $r.Selected = $false } } }; Update-InstallButton })
$ui.WeeklyChk.Add_Click({
  $sw = if ($ui.WeeklyChk.IsChecked) { '-RegisterSchedule' } else { '-UnregisterSchedule' }
  & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Engine $sw -Quiet | Out-Null
  $on = [bool](Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue); $ui.WeeklyChk.IsChecked = $on
  $ui.StatusText.Text = if ($on) { 'Weekly check enabled (Sundays 12:00, check only)' } else { 'Weekly check disabled' }
})
$ui.InstallBtn.Add_Click({
  $sel = @($rows | Where-Object Selected)
  if (-not $sel) { return }
  $list = ($sel | ForEach-Object { "'" + ($_.Name -replace "'", "''") + "'" }) -join ','
  $fw = if ($sel | Where-Object Risk -eq 'Firmware') { ' -IncludeFirmware' } else { '' }
  if (-not $ui.RestoreChk.IsChecked) { $fw += ' -SkipRestorePoint' }
  $rpText = if ($ui.RestoreChk.IsChecked) { 'A System Restore point is created first.' } else { 'No restore point will be created.' }
  $msg = "Install $($sel.Count) update(s)?`n`n" + (($sel | ForEach-Object { "  $($_.Name)`n      $($_.Installed)  ->  $($_.Available)" }) -join "`n") + "`n`n$rpText Windows will ask for administrator permission."
  if ([Windows.MessageBox]::Show($msg, 'OEMScout', 'OKCancel', 'Question') -ne 'OK') { return }
  $script:log = Join-Path $Work 'last-install.log'
  Set-Busy $true 'Installing: download, signature and hash checks, silent install...'
  Start-Engine "Start-Transcript -Path '$($script:log)' -Force | Out-Null; try { & '$Engine' -Install -NoWindowsUpdate$fw -Only @($list) } finally { Stop-Transcript | Out-Null }" -Elevated -Done {
    $txt = if (Test-Path $script:log) { Get-Content $script:log -Raw } else { '' }
    $fails = ([regex]::Matches($txt, 'FAILED: .*|Failed \(exit \d+\)')).Value
    $summary = if ($fails) { "Finished with problems:`n" + ($fails -join "`n") } else { 'All selected updates were installed.' }
    if ($txt -match 'Reboot required') { $summary += "`n`nRestart Windows to finish." }
    [void][Windows.MessageBox]::Show($summary + "`n`nLog: $($script:log)", 'OEMScout')
    Invoke-Scan
  }
})
$cm = $ui.Grid.ContextMenu
$cm.Items[0].Add_Click({
  $r = $ui.Grid.SelectedItem; if (-not $r) { return }
  & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Engine -Ignore $r.Name | Out-Null
  Invoke-Scan
})
$cm.Items[1].Add_Click({
  $r = $ui.Grid.SelectedItem; if (-not $r) { return }
  & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Engine -Unignore $r.Name | Out-Null
  Invoke-Scan
})
$cm.Add_Opened({
  $r = $ui.Grid.SelectedItem
  $cm.Items[0].IsEnabled = [bool]$r -and $r.Status -ne 'Ignored'
  $cm.Items[1].IsEnabled = [bool]$r -and $r.Status -eq 'Ignored'
})
$ui.Grid.Add_PreviewMouseRightButtonDown({ param($s, $e)
  $d = $e.OriginalSource; while ($d -and -not ($d -is [Windows.Controls.DataGridRow])) { $d = [Windows.Media.VisualTreeHelper]::GetParent($d) }
  if ($d) { $d.IsSelected = $true }
})
$win.Add_ContentRendered({ Invoke-Scan })
[void]$win.ShowDialog()
