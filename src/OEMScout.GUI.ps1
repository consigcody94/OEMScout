# OEMScout GUI - WPF front end for OEMScout.ps1  (MIT License)
# Run via OEMScout.cmd, or: powershell -STA -ExecutionPolicy Bypass -File OEMScout.GUI.ps1
if ($PSVersionTable.PSVersion.Major -le 5) { $env:PSModulePath = @(([Environment]::GetFolderPath('MyDocuments') + '\WindowsPowerShell\Modules'), "$env:ProgramFiles\WindowsPowerShell\Modules", "$PSHOME\Modules") -join ';' }   # PowerShell 7 module paths break 5.1
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$Root   = Split-Path $PSScriptRoot -Parent
$Engine = Join-Path $PSScriptRoot 'OEMScout.ps1'
$Logo   = Join-Path $Root 'assets\logo.png'
$Icon   = Join-Path $Root 'assets\oemscout.ico'
$Work   = "$env:LOCALAPPDATA\OEMScout"; New-Item -ItemType Directory -Force $Work | Out-Null

Add-Type -Language CSharp @"
using System.ComponentModel;
public class ScoutRow : INotifyPropertyChanged {
  public event PropertyChangedEventHandler PropertyChanged;
  bool _sel; bool _can;
  public bool Selected { get { return _sel; } set { _sel = value; if (PropertyChanged != null) PropertyChanged(this, new PropertyChangedEventArgs("Selected")); } }
  public bool CanSelect { get { return _can; } set { _can = value; if (PropertyChanged != null) PropertyChanged(this, new PropertyChangedEventArgs("CanSelect")); } }
  public string Type { get; set; }
  public string Name { get; set; }
  public string Devices { get; set; }
  public string Installed { get; set; }
  public string Available { get; set; }
  public string Released { get; set; }
  public string Status { get; set; }
  public string Risk { get; set; }
  public string Pill { get; set; }
  public string PillText { get; set; }
}
"@

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="OEMScout" Width="1180" Height="760" MinWidth="900" MinHeight="560"
        WindowStartupLocation="CenterScreen" Background="#0A0F1F" FontFamily="Segoe UI" Foreground="#E6ECFF">
  <Window.Resources>
    <LinearGradientBrush x:Key="Accent" StartPoint="0,0" EndPoint="1,1">
      <GradientStop Color="#22D3EE" Offset="0"/><GradientStop Color="#A855F7" Offset="1"/>
    </LinearGradientBrush>
    <Style x:Key="Btn" TargetType="Button">
      <Setter Property="Foreground" Value="#E6ECFF"/><Setter Property="Background" Value="#18203A"/>
      <Setter Property="Padding" Value="18,9"/><Setter Property="Margin" Value="8,0,0,0"/><Setter Property="FontSize" Value="14"/>
      <Setter Property="Cursor" Value="Hand"/><Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="Button">
          <Border x:Name="b" CornerRadius="10" Background="{TemplateBinding Background}" Padding="{TemplateBinding Padding}">
            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.85"/></Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.35"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Card" TargetType="Border">
      <Setter Property="Background" Value="#111833"/><Setter Property="CornerRadius" Value="14"/>
      <Setter Property="Padding" Value="18,14"/><Setter Property="Margin" Value="0,0,12,0"/>
      <Setter Property="BorderBrush" Value="#1F2A4D"/><Setter Property="BorderThickness" Value="1"/>
    </Style>
  </Window.Resources>
  <Grid Margin="22">
    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>

    <!-- header -->
    <Grid Grid.Row="0" Margin="0,0,0,18">
      <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
      <Image x:Name="LogoImg" Width="58" Height="58" Margin="0,0,16,0"/>
      <StackPanel Grid.Column="1" VerticalAlignment="Center">
        <TextBlock FontSize="28" FontWeight="Bold"><Run Text="OEM"/><Run Text="Scout" Foreground="{StaticResource Accent}"/></TextBlock>
        <TextBlock x:Name="SysText" Foreground="#8FA0C8" FontSize="13" TextTrimming="CharacterEllipsis" Text="Press Scan to check this PC against its maker's catalog."/>
      </StackPanel>
      <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center">
        <CheckBox x:Name="FwChk" Content="Include BIOS / firmware" Foreground="#8FA0C8" VerticalAlignment="Center" Margin="0,0,10,0"/>
        <Button x:Name="ReportBtn" Content="Open report" Style="{StaticResource Btn}" IsEnabled="False"/>
        <Button x:Name="ScanBtn" Content="Scan" Style="{StaticResource Btn}"/>
        <Button x:Name="InstallBtn" Content="Install selected" Style="{StaticResource Btn}" Background="{StaticResource Accent}" Foreground="#0A0F1F" FontWeight="SemiBold" IsEnabled="False"/>
      </StackPanel>
    </Grid>

    <!-- summary cards -->
    <UniformGrid Grid.Row="1" Rows="1" Margin="0,0,-12,18">
      <Border Style="{StaticResource Card}"><StackPanel><TextBlock Text="UPDATES" Foreground="#8FA0C8" FontSize="11" FontWeight="SemiBold"/><TextBlock x:Name="CUpd" Text="-" FontSize="30" FontWeight="Bold" Foreground="#FBBF24"/></StackPanel></Border>
      <Border Style="{StaticResource Card}"><StackPanel><TextBlock Text="UP TO DATE" Foreground="#8FA0C8" FontSize="11" FontWeight="SemiBold"/><TextBlock x:Name="COk" Text="-" FontSize="30" FontWeight="Bold" Foreground="#34D399"/></StackPanel></Border>
      <Border Style="{StaticResource Card}"><StackPanel><TextBlock Text="NEWER THAN OEM (KEPT)" Foreground="#8FA0C8" FontSize="11" FontWeight="SemiBold"/><TextBlock x:Name="CNew" Text="-" FontSize="30" FontWeight="Bold" Foreground="#22D3EE"/></StackPanel></Border>
      <Border Style="{StaticResource Card}"><StackPanel><TextBlock Text="WINDOWS UPDATE OFFERS" Foreground="#8FA0C8" FontSize="11" FontWeight="SemiBold"/><TextBlock x:Name="CWu" Text="-" FontSize="30" FontWeight="Bold" Foreground="#A855F7"/></StackPanel></Border>
      <Border Style="{StaticResource Card}"><StackPanel><TextBlock Text="PROBLEM DEVICES" Foreground="#8FA0C8" FontSize="11" FontWeight="SemiBold"/><TextBlock x:Name="CPb" Text="-" FontSize="30" FontWeight="Bold" Foreground="#F87171"/></StackPanel></Border>
    </UniformGrid>

    <!-- grid -->
    <Border Grid.Row="2" Background="#0E1530" CornerRadius="14" BorderBrush="#1F2A4D" BorderThickness="1" Padding="6">
      <DataGrid x:Name="Grid" AutoGenerateColumns="False" CanUserAddRows="False" HeadersVisibility="Column" GridLinesVisibility="None"
                Background="Transparent" RowBackground="Transparent" AlternatingRowBackground="#111A38" BorderThickness="0"
                Foreground="#E6ECFF" FontSize="13" RowHeight="52" SelectionMode="Single" CanUserResizeRows="False">
        <DataGrid.ColumnHeaderStyle>
          <Style TargetType="DataGridColumnHeader">
            <Setter Property="Background" Value="Transparent"/><Setter Property="Foreground" Value="#8FA0C8"/>
            <Setter Property="FontSize" Value="11"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Padding" Value="10,8"/>
          </Style>
        </DataGrid.ColumnHeaderStyle>
        <DataGrid.CellStyle>
          <Style TargetType="DataGridCell">
            <Setter Property="BorderThickness" Value="0"/><Setter Property="Padding" Value="10,0"/>
            <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="DataGridCell">
              <Border Padding="{TemplateBinding Padding}" Background="Transparent"><ContentPresenter VerticalAlignment="Center"/></Border>
            </ControlTemplate></Setter.Value></Setter>
            <Style.Triggers><Trigger Property="IsSelected" Value="True"><Setter Property="Foreground" Value="#FFFFFF"/></Trigger></Style.Triggers>
          </Style>
        </DataGrid.CellStyle>
        <DataGrid.Columns>
          <DataGridTemplateColumn Width="44">
            <DataGridTemplateColumn.CellTemplate><DataTemplate>
              <CheckBox IsChecked="{Binding Selected, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged}" IsEnabled="{Binding CanSelect}" HorizontalAlignment="Center"/>
            </DataTemplate></DataGridTemplateColumn.CellTemplate>
          </DataGridTemplateColumn>
          <DataGridTextColumn Header="TYPE" Binding="{Binding Type}" Width="60" IsReadOnly="True"/>
          <DataGridTemplateColumn Header="COMPONENT" Width="*" IsReadOnly="True">
            <DataGridTemplateColumn.CellTemplate><DataTemplate>
              <StackPanel><TextBlock Text="{Binding Name}" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
                <TextBlock Text="{Binding Devices}" Foreground="#6B7BA3" FontSize="11" TextTrimming="CharacterEllipsis"/></StackPanel>
            </DataTemplate></DataGridTemplateColumn.CellTemplate>
          </DataGridTemplateColumn>
          <DataGridTextColumn Header="INSTALLED" Binding="{Binding Installed}" Width="170" IsReadOnly="True"/>
          <DataGridTextColumn Header="OEM LATEST" Binding="{Binding Available}" Width="170" IsReadOnly="True"/>
          <DataGridTextColumn Header="RELEASED" Binding="{Binding Released}" Width="95" IsReadOnly="True"/>
          <DataGridTemplateColumn Header="STATUS" Width="150" IsReadOnly="True">
            <DataGridTemplateColumn.CellTemplate><DataTemplate>
              <Border Background="{Binding Pill}" CornerRadius="9" Padding="10,3" HorizontalAlignment="Left">
                <TextBlock Text="{Binding PillText}" Foreground="#0A0F1F" FontSize="11" FontWeight="Bold"/></Border>
            </DataTemplate></DataGridTemplateColumn.CellTemplate>
          </DataGridTemplateColumn>
        </DataGrid.Columns>
      </DataGrid>
    </Border>

    <!-- footer -->
    <Grid Grid.Row="3" Margin="0,14,0,0">
      <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="220"/></Grid.ColumnDefinitions>
      <TextBlock x:Name="StatusText" Foreground="#8FA0C8" VerticalAlignment="Center" Text="Ready."/>
      <ProgressBar x:Name="Busy" Grid.Column="1" Height="6" IsIndeterminate="False" Background="#18203A" Foreground="#22D3EE" BorderThickness="0"/>
    </Grid>
  </Grid>
</Window>
'@

$win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$ui = @{}; foreach ($n in 'LogoImg','SysText','FwChk','ReportBtn','ScanBtn','InstallBtn','CUpd','COk','CNew','CWu','CPb','Grid','StatusText','Busy') { $ui[$n] = $win.FindName($n) }
if (Test-Path $Logo) { $ui.LogoImg.Source = [Windows.Media.Imaging.BitmapImage]::new([uri]$Logo) }
if (Test-Path $Icon) { $win.Icon = [Windows.Media.Imaging.BitmapFrame]::Create([uri]$Icon) }
$rows = New-Object System.Collections.ObjectModel.ObservableCollection[ScoutRow]
$ui.Grid.ItemsSource = $rows
$script:report = $null; $script:proc = $null; $script:onDone = $null

function Set-Busy($on, $msg) {
  $ui.Busy.IsIndeterminate = $on; $ui.StatusText.Text = $msg
  $ui.ScanBtn.IsEnabled = -not $on; $ui.InstallBtn.IsEnabled = (-not $on) -and @($rows | Where-Object Selected).Count -gt 0
}
function Update-InstallButton { $n = @($rows | Where-Object Selected).Count; $ui.InstallBtn.Content = if ($n) { "Install selected ($n)" } else { 'Install selected' }; $ui.InstallBtn.IsEnabled = $n -gt 0 -and -not $ui.Busy.IsIndeterminate }

function Start-Engine([string]$cmd, [switch]$Elevated, [scriptblock]$Done) {
  $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))
  $psi = @{ FilePath = 'powershell.exe'; ArgumentList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', $enc); PassThru = $true; WindowStyle = 'Hidden' }
  if ($Elevated) { $psi.Verb = 'RunAs' }
  try { $script:proc = Start-Process @psi } catch { Set-Busy $false "Cancelled: $($_.Exception.Message)"; return }
  $script:onDone = $Done
  $t = New-Object Windows.Threading.DispatcherTimer; $t.Interval = [TimeSpan]::FromMilliseconds(400)
  $t.Add_Tick({ if ($script:proc.HasExited) { $this.Stop(); & $script:onDone } })
  $t.Start()
}

function Load-Result($path) {
  $r = Get-Content $path -Raw | ConvertFrom-Json
  $script:report = $r.report; $ui.ReportBtn.IsEnabled = [bool]$r.report
  $ui.SysText.Text = "$($r.system)  ·  SKU $($r.sku)  ·  BIOS $($r.bios)  ·  scanned $(([datetime]$r.scanned).ToString('t'))"
  $rows.Clear()
  foreach ($c in $r.components) {
    $row = New-Object ScoutRow
    $row.Type = $c.Type; $row.Name = $c.Name; $row.Devices = $c.Devices; $row.Installed = $c.Installed; $row.Available = $c.Available
    $row.Released = $c.Released; $row.Status = $c.Status; $row.Risk = $c.Risk
    switch -Regex ($c.Status) {
      '^UPDATE' { $row.Pill = if ($c.Risk -eq 'Firmware') { '#FB923C' } else { '#FBBF24' }; $row.PillText = if ($c.Risk -eq 'Firmware') { 'FIRMWARE UPDATE' } else { 'UPDATE' } }
      'MIXED'   { $row.Pill = '#FB923C'; $row.PillText = 'REVIEW' }
      'NEWER'   { $row.Pill = '#22D3EE'; $row.PillText = 'NEWER - KEPT' }
      'Superseded' { $row.Pill = '#475569'; $row.PillText = 'SUPERSEDED' }
      default   { $row.Pill = '#34D399'; $row.PillText = 'UP TO DATE' }
    }
    $row.CanSelect = $c.Status -eq 'UPDATE AVAILABLE' -and ($c.Risk -eq 'Safe' -or ($c.Risk -eq 'Firmware' -and $ui.FwChk.IsChecked))
    $row.Selected = $row.CanSelect -and $c.Risk -eq 'Safe'
    $row.Add_PropertyChanged({ Update-InstallButton })
    $rows.Add($row)
  }
  $ui.CUpd.Text = @($r.components | Where-Object { $_.Status -match '^UPDATE|MIXED' }).Count
  $ui.COk.Text  = @($r.components | Where-Object Status -eq 'Current').Count
  $ui.CNew.Text = @($r.components | Where-Object Status -match 'NEWER').Count
  $ui.CWu.Text  = @($r.windowsUpdate).Count
  $ui.CPb.Text  = @($r.problems).Count
  Update-InstallButton
}

function Invoke-Scan {
  $script:out = Join-Path $Work 'last-scan.json'; Remove-Item $script:out -ErrorAction SilentlyContinue
  $script:err = Join-Path $Work 'last-scan.err'; Remove-Item $script:err -ErrorAction SilentlyContinue
  Set-Busy $true 'Scanning devices, fetching the signed OEM catalog and asking Windows Update...'
  Start-Engine "try { & '$Engine' -Quiet -JsonOut '$($script:out)' } catch { `$_ | Out-String | Set-Content '$($script:err)'; exit 1 }" -Done {
    if (Test-Path $script:out) { Load-Result $script:out; Set-Busy $false 'Scan complete.'; Update-InstallButton }
    else { $m = if (Test-Path $script:err) { (Get-Content $script:err -Raw).Trim() } else { 'unknown error' }; Set-Busy $false "Scan failed: $m" }
  }
}

$ui.ScanBtn.Add_Click({ Invoke-Scan })
$ui.ReportBtn.Add_Click({ if ($script:report -and (Test-Path $script:report)) { Start-Process $script:report } })
$ui.FwChk.Add_Click({ foreach ($r in $rows) { if ($r.Risk -eq 'Firmware' -and $r.Status -eq 'UPDATE AVAILABLE') { $r.CanSelect = [bool]$ui.FwChk.IsChecked; if (-not $r.CanSelect) { $r.Selected = $false } } }; Update-InstallButton })
$ui.InstallBtn.Add_Click({
  $sel = @($rows | Where-Object Selected)
  if (-not $sel) { return }
  $list = ($sel | ForEach-Object { "'" + ($_.Name -replace "'", "''") + "'" }) -join ','
  $fw = if ($sel | Where-Object Risk -eq 'Firmware') { ' -IncludeFirmware' } else { '' }
  $msg = "Install $($sel.Count) update(s)?`n`n" + (($sel | ForEach-Object { " - $($_.Name)  ($($_.Installed) -> $($_.Available))" }) -join "`n") + "`n`nA System Restore point is created first. Windows will ask for administrator permission."
  if ([Windows.MessageBox]::Show($msg, 'OEMScout', 'OKCancel', 'Question') -ne 'OK') { return }
  $script:log = Join-Path $Work 'last-install.log'
  Set-Busy $true 'Installing... (restore point, download, verify hash + signature, silent install)'
  Start-Engine "Start-Transcript -Path '$($script:log)' -Force | Out-Null; try { & '$Engine' -Install -NoWindowsUpdate$fw -Only @($list) } finally { Stop-Transcript | Out-Null }" -Elevated -Done {
    $txt = if (Test-Path $script:log) { Get-Content $script:log -Raw } else { '' }
    $reboot = $txt -match 'Reboot required'
    $fails = ([regex]::Matches($txt, 'FAILED: .*')).Value
    $summary = if ($fails) { "Finished with problems:`n" + ($fails -join "`n") } else { 'All selected updates installed.' }
    if ($reboot) { $summary += "`n`nRestart Windows to finish." }
    [void][Windows.MessageBox]::Show($summary + "`n`nLog: $($script:log)", 'OEMScout')
    Invoke-Scan
  }
})
$win.Add_ContentRendered({ Invoke-Scan })
[void]$win.ShowDialog()
