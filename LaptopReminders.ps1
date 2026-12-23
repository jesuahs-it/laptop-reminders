<#
  ACT Laptop Reminders 1.0.1 - one file does everything.

  1. Duplicate tabs : popup when the same Chrome tab is open 5 or more times (repeats after 2 hours)
  2. Restart        : popup when the laptop has been on for more than 7 days (repeats after 4 hours)

  Restart now lists unsaved Word, Excel and PowerPoint files and saves them only after the user agrees.
  If one cannot be saved, the laptop is NOT restarted. A countdown gives a last chance to cancel.
  No popups while the user is in a call, presenting, in full screen or away (screen locked).
  Files that never had a name are saved in Documents\Saved before restart.

  -Test       Show both popups now. Ignores limits and waiting times. "Save all and restart" really
              saves the open Office files, but never restarts the laptop.
  -Logs       Show the latest log lines. Add -Computer NAME to read another laptop (needs admin rights on it).
  -Install    Copy to C:\IT_Scripts and run every 30 minutes (needs an Administrator PowerShell)
  -Uninstall  Remove the scheduled task and the installed script

  Log: %LOCALAPPDATA%\LaptopReminders\reminder.log (tab names and file names are never written to it)
#>
param([switch]$Test, [switch]$Install, [switch]$Uninstall, [switch]$Logs, [string]$Computer)

# ================= SETTINGS =================
$TabLimit           = 5     # same tab open this many times or more
$TabRepeatHours     = 2
$UptimeLimitDays    = 7     # more than this many days since the last restart
$RestartRepeatHours = 4
$TabPopupMinutes    = 5     # tab popup closes by itself after this, so it never blocks the restart check
$CountdownSeconds   = 30    # last chance to cancel before the restart
$IgnoreTabs         = @('New Tab')
$InstallDir         = 'C:\IT_Scripts'
$Version            = '1.0.1'
$TaskName           = 'ACT Laptop Reminders'
# ============================================

$InstalledFile = "$InstallDir\LaptopReminders.ps1"

# ---------------- Install / uninstall ----------------
if ($Install -or $Uninstall) {
    $ErrorActionPreference = 'Stop'
    $me = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $me.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Write-Host 'Please open PowerShell with "Run as administrator" and try again.' -ForegroundColor Red
        return
    }

    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue

    if ($Uninstall) {
        Remove-Item -LiteralPath $InstalledFile -Force -ErrorAction SilentlyContinue
        Write-Host 'ACT Laptop Reminders removed.' -ForegroundColor Green
        return
    }

    New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null
    # Uses this script's own text, so it also works when run straight from a download command
    $source = $MyInvocation.MyCommand.ScriptBlock.ToString()
    if ($PSCommandPath) { $source = [IO.File]::ReadAllText($PSCommandPath) }
    [IO.File]::WriteAllText($InstalledFile, $source)

    # Only administrators may change the installed file (SYSTEM, Administrators: full. Users: read)
    & icacls.exe $InstalledFile /inheritance:r /grant '*S-1-5-18:F' '*S-1-5-32-544:F' '*S-1-5-32-545:RX' | Out-Null
    if ($LASTEXITCODE -ne 0) { Write-Host 'WARNING: could not lock the installed file against changes.' -ForegroundColor Yellow }

    foreach ($scope in 'MachinePolicy', 'UserPolicy') {
        $policy = [string](Get-ExecutionPolicy -Scope $scope)
        if ($policy -eq 'AllSigned' -or $policy -eq 'Restricted') {
            Write-Host "WARNING: Group Policy ($scope = $policy) blocks unsigned scripts on this laptop." -ForegroundColor Yellow
        }
    }

    $trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(2) -RepetitionInterval (New-TimeSpan -Minutes 30)
    # Runs as whoever is signed in, with normal (not admin) rights
    $principal = New-ScheduledTaskPrincipal -GroupId 'S-1-5-32-545' -RunLevel Limited
    # Without the battery options Windows would skip the task on a laptop that is not plugged in
    $options = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Hours 12)
    # First way shows no window at all. If this Windows version does not support it, use the second.
    $arguments = '-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "{0}"' -f $InstalledFile
    $ways = @(
        @{ Program = "$env:SystemRoot\System32\conhost.exe"; Arguments = "--headless powershell.exe $arguments" }
        @{ Program = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"; Arguments = $arguments }
    )
    $working = $false
    foreach ($way in $ways) {
        $action = New-ScheduledTaskAction -Execute $way.Program -Argument $way.Arguments
        Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger `
            -Principal $principal -Settings $options -Force | Out-Null

        # Run it once and wait for a new log entry: the only real proof that it works
        Write-Host 'Checking that the scheduled task works...'
        $since = (Get-Date).AddSeconds(-1)
        Start-ScheduledTask -TaskName $TaskName
        for ($n = 0; $n -lt 30 -and -not $working; $n++) {
            Start-Sleep -Seconds 1
            $working = @(Get-ChildItem -Path "$env:SystemDrive\Users\*\AppData\Local\LaptopReminders\reminder.log" -ErrorAction SilentlyContinue |
                Where-Object { $_.LastWriteTime -ge $since }).Count -gt 0
        }
        if ($working) { break }
        Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    }

    if ($working) {
        Write-Host "SUCCESS: version $Version is installed and running every 30 minutes." -ForegroundColor Green
    } else {
        Write-Host 'PROBLEM: the task is installed, but it did not run. Security software or policy may be blocking it.' -ForegroundColor Red
        Write-Host "Check Task Scheduler > $TaskName > Last Run Result." -ForegroundColor Red
    }
    return
}

# ---------------- Show logs ----------------
if ($Logs) {
    $users = "$env:SystemDrive\Users"
    if ($Computer) { $users = "\\$Computer\c$\Users" }
    $found = @(Get-ChildItem -Path "$users\*\AppData\Local\LaptopReminders\reminder.log" -ErrorAction SilentlyContinue)
    if ($found.Count -eq 0) { Write-Host "No log found under $users (no run yet, laptop offline, or no admin rights)." -ForegroundColor Yellow }
    foreach ($file in $found) {
        Write-Host "`n== $($file.FullName)" -ForegroundColor Cyan
        Get-Content -LiteralPath $file.FullName -Tail 40
    }
    return
}

# ---------------- Log and saved state ----------------
$DataDir   = Join-Path $env:LOCALAPPDATA 'LaptopReminders'
$LogFile   = Join-Path $DataDir 'reminder.log'
$StateFile = Join-Path $DataDir 'state.txt'
New-Item -ItemType Directory -Force -Path $DataDir | Out-Null

function Write-Log([string]$Message) {
    $line = '{0}  {1}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $Message
    Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8
    if ($Test) { Write-Host $line }
}

# Tab names are saved only as a hash
function Get-Hash([string]$Text) {
    $sha = [Security.Cryptography.SHA256]::Create()
    [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text))).Replace('-', '')
}

$LastShown = @{}   # key -> time that reminder was last shown
if (Test-Path -LiteralPath $StateFile) {
    foreach ($line in @(Get-Content -LiteralPath $StateFile)) {
        $part = $line -split '\|', 2
        $when = [datetime]::MinValue
        if ($part.Count -eq 2 -and [datetime]::TryParse($part[1], [Globalization.CultureInfo]::InvariantCulture,
                [Globalization.DateTimeStyles]::RoundtripKind, [ref]$when)) { $LastShown[$part[0]] = $when }
    }
}

function Test-Due([string]$Key, [double]$Hours) {
    if ($Test -or -not $LastShown.ContainsKey($Key)) { return $true }
    return ((Get-Date) - $LastShown[$Key]).TotalHours -ge $Hours
}

function Save-Shown([string[]]$Keys) {
    if ($Test) { return }   # a test must not delay the real reminders
    foreach ($key in $Keys) { $LastShown[$key] = Get-Date }
    $lines = foreach ($key in $LastShown.Keys) {
        if (((Get-Date) - $LastShown[$key]).TotalHours -lt 24) { '{0}|{1}' -f $key, $LastShown[$key].ToString('o') }
    }
    Set-Content -LiteralPath $StateFile -Value @($lines) -Encoding UTF8
}

# ---------------- Chrome tabs ----------------
function Get-ChromeTabNames {
    Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
    $ids = @(Get-Process -Name chrome -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
    if ($ids.Count -eq 0) { return }

    $element = [Windows.Automation.AutomationElement]
    $isChrome = New-Object Windows.Automation.PropertyCondition($element::ClassNameProperty, 'Chrome_WidgetWin_1')
    $isTab = New-Object Windows.Automation.PropertyCondition($element::ControlTypeProperty, [Windows.Automation.ControlType]::TabItem)
    foreach ($window in $element::RootElement.FindAll([Windows.Automation.TreeScope]::Children, $isChrome)) {
        try {
            if ($ids -notcontains $window.Current.ProcessId) { continue }
            foreach ($tab in $window.FindAll([Windows.Automation.TreeScope]::Descendants, $isTab)) { $tab.Current.Name }
        } catch { }   # a window or tab was closed while being read
    }
}

# Chrome adds extra text to tab names (group, memory, audio, unread count). Without removing it,
# two copies of the same tab can look different.
function Get-CleanTabName([string]$Name) {
    $Name = $Name -replace ' - Part of (unnamed )?group.*$', ''
    $Name = $Name -replace ' - (High memory usage|Memory usage|Audio playing|Audio muted|Inactive tab)\b.*$', ''
    $Name = $Name -replace '^\(\d+\+?\)\s*', ''
    return $Name.Trim()
}

function Get-RepeatedTabs([string[]]$Names, [int]$Limit) {
    $Names | Where-Object { $_ } | ForEach-Object { Get-CleanTabName $_ } |
        Where-Object { $_ -and $IgnoreTabs -notcontains $_ } |
        Group-Object | Where-Object { $_.Count -ge $Limit } |
        Sort-Object -Property @{ Expression = 'Count'; Descending = $true }, Name |
        ForEach-Object { [pscustomobject]@{ Name = $_.Name; Count = $_.Count } }
}

# ---------------- Popups ----------------
$LogoBase64 = @'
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
AAAABJRU5ErkJggg==
'@

function Get-LogoImage {
    $image = New-Object Windows.Media.Imaging.BitmapImage
    $image.BeginInit()
    $image.StreamSource = New-Object IO.MemoryStream(, [Convert]::FromBase64String($LogoBase64))
    $image.EndInit()
    return $image
}

# The real icon of an app that is open now
function Get-AppImage([string]$Process) {
    $paths = @(Get-Process -Name $Process -ErrorAction SilentlyContinue | Select-Object -First 1 | ForEach-Object { $_.Path })
    foreach ($path in $paths) {
        try {
            if ($path -and (Test-Path -LiteralPath $path)) {
                $icon = [Drawing.Icon]::ExtractAssociatedIcon($path)
                return [Windows.Interop.Imaging]::CreateBitmapSourceFromHIcon($icon.Handle,
                    [Windows.Int32Rect]::Empty, [Windows.Media.Imaging.BitmapSizeOptions]::FromEmptyOptions())
            }
        } catch { }
    }
}

function Show-Popup([string]$Label, [string]$Body, [hashtable]$Text, [scriptblock]$Prepare, [int]$CloseAfterMinutes) {
    [xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="ACT IT Support" Width="600" SizeToContent="Height" WindowStartupLocation="CenterScreen" WindowStyle="None"
        ResizeMode="NoResize" AllowsTransparency="True" Background="Transparent" Topmost="True" ShowInTaskbar="True"
        FontFamily="Segoe UI, Open Sans" UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    <Style x:Key="Btn" TargetType="Button">
      <Setter Property="Height" Value="42"/><Setter Property="MinWidth" Value="128"/><Setter Property="FontSize" Value="14"/>
      <Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="B" CornerRadius="8" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" Padding="20,0">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Opacity" Value="0.86"/></Trigger>
          <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="#080808"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Primary" TargetType="Button" BasedOn="{StaticResource Btn}">
      <Setter Property="Background" Value="#D81F3A"/><Setter Property="BorderBrush" Value="#D81F3A"/><Setter Property="Foreground" Value="White"/></Style>
    <Style x:Key="Plain" TargetType="Button" BasedOn="{StaticResource Btn}">
      <Setter Property="Background" Value="White"/><Setter Property="BorderBrush" Value="#C9C9CC"/><Setter Property="Foreground" Value="#080808"/></Style>
    <Style x:Key="Close" TargetType="Button">
      <Setter Property="Width" Value="36"/><Setter Property="Height" Value="36"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="B" CornerRadius="8" Background="Transparent">
          <Path Data="M0,0 L11,11 M11,0 L0,11" Stroke="White" StrokeThickness="1.6" HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
        <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#333333"/></Trigger></ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
  </Window.Resources>
  <Border Margin="20" CornerRadius="14" Background="White">
    <Border.Effect><DropShadowEffect BlurRadius="20" ShadowDepth="3" Opacity="0.35"/></Border.Effect>
    <StackPanel>
      <Border x:Name="Header" Background="#080808" CornerRadius="14,14,0,0" Height="66">
        <DockPanel Margin="28,0,16,0">
          <Button x:Name="CloseX" DockPanel.Dock="Right" Style="{StaticResource Close}" IsCancel="True" ToolTip="Close"/>
          <Image x:Name="Logo" Height="26" VerticalAlignment="Center" RenderOptions.BitmapScalingMode="HighQuality"/>
          <Border Width="1" Height="24" Background="#4A4A4A" Margin="16,0"/>
          <TextBlock Text="$Label" Foreground="#DCE63C" FontSize="14" VerticalAlignment="Center"/>
        </DockPanel>
      </Border>
      <Border Height="4" Background="#EB334D"/>
      $Body
    </StackPanel>
  </Border>
</Window>
"@
    $window = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $xaml))
    $window.FindName('Logo').Source = Get-LogoImage
    foreach ($name in $Text.Keys) { $window.FindName($name).Text = [string]$Text[$name] }

    $script:Choice = 'Closed'
    $window.FindName('Header').Add_MouseLeftButtonDown({ $window.DragMove() }.GetNewClosure())
    $window.FindName('CloseX').Add_Click({ $window.Close() }.GetNewClosure())
    foreach ($name in 'Later', 'Main') {
        $button = $window.FindName($name)
        if ($button) { $button.Add_Click({ $script:Choice = $this.Name; [Windows.Window]::GetWindow($this).Close() }) }
    }
    foreach ($name in $Text.Keys) { if ("$($Text[$name])" -eq '') { $window.FindName($name).Visibility = 'Collapsed' } }
    if ($Prepare) { & $Prepare $window }
    if ($CloseAfterMinutes -gt 0) {
        $timer = New-Object Windows.Threading.DispatcherTimer
        $timer.Interval = [timespan]::FromMinutes($CloseAfterMinutes)
        $timer.Add_Tick({ $timer.Stop(); $window.Close() }.GetNewClosure())
        $timer.Start()
    }
    $window.Add_ContentRendered({ [void]$this.Activate() })
    [void]$window.ShowDialog()
    return $script:Choice
}

function Show-TabPopup([object[]]$Tabs) {
    $total = ($Tabs | Measure-Object -Property Count -Sum).Sum
    $body = @'
      <StackPanel Margin="28,24,28,26">
        <TextBlock x:Name="Title" FontSize="23" FontWeight="Bold" Foreground="#080808" TextWrapping="Wrap"/>
        <TextBlock Margin="0,6,0,18" FontSize="14" Foreground="#5C5C61" TextWrapping="Wrap"
                   Text="Closing the extra copies frees up memory and keeps your laptop fast."/>
        <StackPanel x:Name="Rows"/>
        <TextBlock x:Name="More" FontSize="13" Foreground="#5C5C61" Margin="2,2,0,0"/>
        <Button x:Name="Main" Content="Got it" Style="{StaticResource Primary}" IsDefault="True" HorizontalAlignment="Right" Margin="0,16,0,0"/>
      </StackPanel>
'@
    $title = '{0} Chrome tabs are open more than once' -f $Tabs.Count
    if ($Tabs.Count -eq 1) { $title = 'The same Chrome tab is open {0} times' -f $total }
    $more = ''
    if ($Tabs.Count -gt 5) { $more = '+ {0} more' -f ($Tabs.Count - 5) }

    $prepare = {
        param($window)
        $chrome = Get-AppImage 'chrome'
        $rows = $window.FindName('Rows')
        foreach ($tab in @($Tabs | Select-Object -First 5)) {
            [xml]$rowXaml = @'
<Border xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Background="#F4F4F5" CornerRadius="8" Height="52" Margin="0,0,0,8">
  <DockPanel Margin="14,0">
    <Border DockPanel.Dock="Right" Background="#D81F3A" CornerRadius="13" Height="26" MinWidth="70" Padding="10,0" Margin="12,0,0,0" VerticalAlignment="Center">
      <TextBlock x:Name="Count" Foreground="White" FontSize="13" FontWeight="SemiBold" HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
    <Image x:Name="Icon" Width="24" Height="24" Margin="0,0,12,0" RenderOptions.BitmapScalingMode="HighQuality"/>
    <TextBlock x:Name="Name" FontSize="14" Foreground="#080808" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
  </DockPanel>
</Border>
'@
            $row = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $rowXaml))
            $row.FindName('Name').Text = $tab.Name
            $row.FindName('Count').Text = '{0} times' -f $tab.Count
            if ($chrome) { $row.FindName('Icon').Source = $chrome } else { $row.FindName('Icon').Visibility = 'Collapsed' }
            [void]$rows.Children.Add($row)
        }
    }
    Show-Popup -Label 'Chrome tabs' -Body $body -Text @{ Title = $title; More = $more } -Prepare $prepare -CloseAfterMinutes $TabPopupMinutes
}

function Show-RestartPopup([int]$Days, [datetime]$BootTime, [string]$Memory, [bool]$UpdateWaiting) {
    $body = @'
      <StackPanel Margin="28,24,28,26">
        <TextBlock Text="Time for a quick restart" FontSize="23" FontWeight="Bold" Foreground="#080808"/>
        <TextBlock x:Name="Message" Margin="0,6,0,18" FontSize="14" Foreground="#5C5C61" TextWrapping="Wrap"/>
        <Border Background="#F4F4F5" CornerRadius="10" Padding="22,20">
          <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <Grid Width="124" Height="124" Margin="0,0,28,0">
              <Path Data="M 86.5,13.9 A 54,54 0 1 0 110.7,38.3" Stroke="#EB334D" StrokeThickness="9" StrokeStartLineCap="Round"/>
              <Path Data="M 98,44 L 121,39 L 105,21 Z" Fill="#EB334D"/>
              <StackPanel VerticalAlignment="Center">
                <TextBlock x:Name="Days" FontSize="38" FontWeight="Bold" Foreground="#080808" HorizontalAlignment="Center" LineHeight="42" LineStackingStrategy="BlockLineHeight"/>
                <TextBlock x:Name="DaysWord" FontSize="13" Foreground="#5C5C61" HorizontalAlignment="Center"/>
              </StackPanel>
            </Grid>
            <StackPanel Grid.Column="1" VerticalAlignment="Center">
              <DockPanel><TextBlock x:Name="Boot" DockPanel.Dock="Right" FontSize="14" FontWeight="SemiBold" Foreground="#080808"/><TextBlock Text="Last restart" FontSize="14" Foreground="#5C5C61"/></DockPanel>
              <Border Height="1" Background="#DADADD" Margin="0,11"/>
              <DockPanel><TextBlock x:Name="Memory" DockPanel.Dock="Right" FontSize="14" FontWeight="SemiBold" Foreground="#080808"/><TextBlock Text="Memory in use" FontSize="14" Foreground="#5C5C61"/></DockPanel>
              <Border Height="1" Background="#DADADD" Margin="0,11"/>
              <DockPanel><TextBlock x:Name="Update" DockPanel.Dock="Right" FontSize="14" FontWeight="SemiBold" Foreground="#080808"/><TextBlock Text="Windows updates" FontSize="14" Foreground="#5C5C61"/></DockPanel>
            </StackPanel>
          </Grid>
        </Border>
        <TextBlock Margin="0,16,0,0" FontSize="13" Foreground="#5C5C61" TextWrapping="Wrap"
                   Text="Unsaved Word, Excel and PowerPoint files can be saved in the next step. Please save work in other apps yourself."/>
        <DockPanel Margin="0,18,0,0" LastChildFill="False">
          <Button x:Name="Main" Content="Restart now" Style="{StaticResource Primary}" DockPanel.Dock="Right"/>
          <Button x:Name="Later" Content="Later" Style="{StaticResource Plain}" DockPanel.Dock="Right" Margin="0,0,10,0" IsDefault="True"/>
        </DockPanel>
      </StackPanel>
'@
    $word = 'days'
    if ($Days -eq 1) { $word = 'day' }
    $message = 'Your laptop has been running for {0} {1}. A restart clears memory and keeps it running smoothly.' -f $Days, $word
    $update = 'None waiting for restart'
    if ($UpdateWaiting) {
        $message = 'Your laptop has been running for {0} {1}. A restart clears memory and finishes installing Windows updates.' -f $Days, $word
        $update = 'Waiting for restart'
    }
    $text = @{
        Message = $message; Days = $Days; DaysWord = $word; Memory = $Memory; Update = $update
        Boot = $BootTime.ToString('d MMM, h:mm tt', [Globalization.CultureInfo]::InvariantCulture)
    }
    Show-Popup -Label 'Restart reminder' -Body $body -Text $text
}

function Show-UnsavedPopup([object[]]$Files) {
    $body = @'
      <StackPanel Margin="28,24,28,26">
        <TextBlock x:Name="Title" FontSize="23" FontWeight="Bold" Foreground="#080808" TextWrapping="Wrap"/>
        <TextBlock Margin="0,6,0,18" FontSize="14" Foreground="#5C5C61" TextWrapping="Wrap"
                   Text="Save your changes before the laptop restarts?"/>
        <ScrollViewer MaxHeight="264" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="Rows"/></ScrollViewer>
        <TextBlock Margin="0,8,0,0" FontSize="13" Foreground="#5C5C61" TextWrapping="Wrap"
                   Text="To discard changes in a file, choose Cancel and close that file without saving. Other apps are not saved."/>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,18,0,0">
          <Button x:Name="Later" Content="Cancel" Style="{StaticResource Plain}" Margin="0,0,10,0"/>
          <Button x:Name="Main" Content="Save all and restart" Style="{StaticResource Primary}" IsDefault="True"/>
        </StackPanel>
      </StackPanel>
'@
    $title = 'You have {0} unsaved files' -f $Files.Count
    if ($Files.Count -eq 1) { $title = 'You have 1 unsaved file' }
    $prepare = {
        param($window)
        $rows = $window.FindName('Rows')
        foreach ($file in $Files) {
            [xml]$rowXaml = @'
<Border xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Background="#F4F4F5" CornerRadius="8" Height="58" Margin="0,0,0,8">
  <DockPanel Margin="14,0">
    <Image x:Name="Icon" Width="28" Height="28" Margin="0,0,14,0" RenderOptions.BitmapScalingMode="HighQuality"/>
    <StackPanel VerticalAlignment="Center">
      <TextBlock x:Name="Name" FontSize="14" FontWeight="SemiBold" Foreground="#080808" TextTrimming="CharacterEllipsis"/>
      <TextBlock x:Name="Where" FontSize="12" Foreground="#5C5C61" TextTrimming="CharacterEllipsis"/>
    </StackPanel>
  </DockPanel>
</Border>
'@
            $row = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $rowXaml))
            $row.FindName('Name').Text = $file.Name
            $where = 'Will be saved in its current location'
            if ($file.NewCopy) { $where = 'Will be saved as a new copy in Documents\Saved before restart' }
            $row.FindName('Where').Text = '{0}  |  {1}' -f $file.App, $where
            $icon = Get-AppImage $file.Process
            if ($icon) { $row.FindName('Icon').Source = $icon } else { $row.FindName('Icon').Visibility = 'Collapsed' }
            [void]$rows.Children.Add($row)
        }
    }
    Show-Popup -Label 'Unsaved files' -Body $body -Text @{ Title = $title } -Prepare $prepare
}

function Show-CountdownPopup([int]$SavedCount) {
    $body = @'
      <StackPanel Margin="28,24,28,26">
        <Grid>
          <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
          <Border Width="92" Height="92" CornerRadius="46" BorderBrush="#EB334D" BorderThickness="7" Margin="0,0,24,0">
            <TextBlock x:Name="Seconds" FontSize="32" FontWeight="Bold" Foreground="#080808" HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
          <StackPanel Grid.Column="1" VerticalAlignment="Center">
            <TextBlock Text="Restarting shortly" FontSize="23" FontWeight="Bold" Foreground="#080808"/>
            <TextBlock x:Name="Message" Margin="0,6,0,0" FontSize="14" Foreground="#5C5C61" TextWrapping="Wrap"/>
          </StackPanel>
        </Grid>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,22,0,0">
          <Button x:Name="Later" Content="Cancel restart" Style="{StaticResource Plain}" Margin="0,0,10,0" IsDefault="True"/>
          <Button x:Name="Main" Content="Restart now" Style="{StaticResource Primary}"/>
        </StackPanel>
      </StackPanel>
'@
    $message = 'No unsaved Word, Excel or PowerPoint files were found.'
    if ($SavedCount -eq 1) { $message = '1 file was saved.' }
    if ($SavedCount -gt 1) { $message = "$SavedCount files were saved." }
    $prepare = {
        param($window)
        $state = @{ Left = $CountdownSeconds; Label = $window.FindName('Seconds'); Button = $window.FindName('Main') }
        $countdown = New-Object Windows.Threading.DispatcherTimer
        $countdown.Interval = [timespan]::FromSeconds(1)
        $countdown.Add_Tick({
            $state.Left--
            $state.Label.Text = [string]$state.Left
            if ($state.Left -le 0) {
                $countdown.Stop()
                $state.Button.RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
            }
        }.GetNewClosure())
        $window.Add_Closed({ $countdown.Stop() }.GetNewClosure())
        $countdown.Start()
    }
    Show-Popup -Label 'Restart reminder' -Body $body -Text @{ Message = $message; Seconds = $CountdownSeconds } -Prepare $prepare
}

function Show-SaveFailedPopup([string[]]$Names) {
    $body = @'
      <StackPanel Margin="28,24,28,26">
        <TextBlock Text="Your laptop was not restarted" FontSize="23" FontWeight="Bold" Foreground="#080808"/>
        <TextBlock Margin="0,6,0,18" FontSize="14" Foreground="#5C5C61" TextWrapping="Wrap"
                   Text="These files could not be saved automatically. Please save them yourself, then restart from the Start menu."/>
        <Border Background="#F4F4F5" CornerRadius="8" Padding="16,14">
          <TextBlock x:Name="Files" FontSize="14" Foreground="#080808" TextWrapping="Wrap" LineHeight="24"/></Border>
        <Button x:Name="Main" Content="OK" Style="{StaticResource Primary}" IsDefault="True" HorizontalAlignment="Right" Margin="0,18,0,0"/>
      </StackPanel>
'@
    $list = @($Names | Select-Object -First 6)
    if ($Names.Count -gt 6) { $list += '+ {0} more' -f ($Names.Count - 6) }
    Show-Popup -Label 'Restart reminder' -Body $body -Text @{ Files = ($list -join "`n") }
}

# ---------------- Save open Office files ----------------
function Get-OfficeApp([string]$ProgId) {
    # Only connects to an app that is already open. Never starts one.
    try { [Runtime.InteropServices.Marshal]::GetActiveObject($ProgId) } catch { }
}

# Office refuses calls for a moment when it is busy, so try three times
function Invoke-Retry([scriptblock]$Action) {
    for ($try = 1; $try -le 3; $try++) {
        try { & $Action; return } catch { if ($try -eq 3) { throw }; Start-Sleep -Seconds 1 }
    }
}

$OfficeApps = @(
    @{ Name = 'Word';       Process = 'WINWORD'; Id = 'Word.Application';       Files = 'Documents';     Ext = '.docx'; Format = 16; Quiet = 0;      Normal = -1 }
    @{ Name = 'Excel';      Process = 'EXCEL'; Id = 'Excel.Application';      Files = 'Workbooks';     Ext = '.xlsx'; Format = 51; Quiet = $false; Normal = $true }
    @{ Name = 'PowerPoint'; Process = 'POWERPNT'; Id = 'PowerPoint.Application'; Files = 'Presentations'; Ext = '.pptx'; Format = 24; Quiet = 1;      Normal = 2 }
)

# New files have no folder yet. Read-only files cannot be overwritten. Saving a CSV would lose formatting.
function Test-NeedsCopy($File) {
    return [bool](-not $File.Path -or $File.ReadOnly -or [string]$File.Name -match '\.(csv|txt|prn)$')
}

function Get-UnsavedOfficeFiles {
    foreach ($app in $OfficeApps) {
        $office = Get-OfficeApp $app.Id
        if (-not $office) { continue }
        try {
            foreach ($file in @($office.($app.Files))) {
                if (-not $file.Saved) {
                    [pscustomobject]@{ App = $app.Name; Process = $app.Process; Name = [string]$file.Name; NewCopy = (Test-NeedsCopy $file) }
                }
            }
        } catch {
            [pscustomobject]@{ App = $app.Name; Process = $app.Process; Name = "$($app.Name) is busy - please close its open message"; NewCopy = $false }
        }
    }
}

function Save-OfficeFiles {
    $result = @{ Saved = 0; Copies = 0; Failed = @() }
    foreach ($app in $OfficeApps) {
        $office = Get-OfficeApp $app.Id
        if (-not $office) { Write-Log "$($app.Name): not open"; continue }
        $saved = 0; $copies = 0; $failed = 0
        try {
            Invoke-Retry { $office.DisplayAlerts = $app.Quiet }
            foreach ($file in @($office.($app.Files))) {
                $name = 'A file in ' + $app.Name
                try {
                    $name = [string]$file.Name
                    if ($file.Saved) { continue }   # no unsaved changes
                    if (Test-NeedsCopy $file) {
                        $folder = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Saved before restart'
                        New-Item -ItemType Directory -Force -Path $folder -ErrorAction Stop | Out-Null
                        $ext = $app.Ext; $format = $app.Format
                        if ($file.HasVBProject) {   # keep macros
                            if ($app.Name -eq 'Word') { $ext = '.docm'; $format = 13 }
                            if ($app.Name -eq 'Excel') { $ext = '.xlsm'; $format = 52 }
                            if ($app.Name -eq 'PowerPoint') { $ext = '.pptm'; $format = 25 }
                        }
                        $base = '{0} {1}' -f [IO.Path]::GetFileNameWithoutExtension($name), (Get-Date).ToString('yyyy-MM-dd HHmmss')
                        $path = Join-Path $folder ($base + $ext)
                        for ($n = 2; Test-Path -LiteralPath $path; $n++) { $path = Join-Path $folder ("$base ($n)$ext") }
                        if ($app.Name -eq 'Word') { Invoke-Retry { [void]$file.SaveAs2([string]$path, [int]$format) } }
                        else { Invoke-Retry { [void]$file.SaveAs([string]$path, [int]$format) } }
                        $copies++
                    } else {
                        Invoke-Retry { [void]$file.Save() }
                        $saved++
                    }
                    if (-not $file.Saved) { throw 'still has unsaved changes' }
                } catch {
                    $failed++
                    $result.Failed += $name
                    Write-Log "$($app.Name): one file could not be saved (error $('0x{0:X8}' -f $_.Exception.HResult))"
                }
            }
        } catch {
            $failed++
            $result.Failed += "$($app.Name) (busy or showing a message)"
            Write-Log "$($app.Name): not responding (error $('0x{0:X8}' -f $_.Exception.HResult))"
        } finally {
            try { $office.DisplayAlerts = $app.Normal } catch { }
        }
        Write-Log ('{0}: {1} saved, {2} saved as new copy, {3} failed' -f $app.Name, $saved, $copies, $failed)
        $result.Saved += $saved; $result.Copies += $copies
    }
    return $result
}

# ---------------- Checks ----------------
# Returns the reason when this is a bad moment for a popup, otherwise nothing
function Get-BusyReason {
    try {
        Add-Type -Namespace ActIT -Name Shell -MemberDefinition '[DllImport("shell32.dll")] public static extern int SHQueryUserNotificationState(out int state);'
        $state = 0
        if ([ActIT.Shell]::SHQueryUserNotificationState([ref]$state) -eq 0) {
            if ($state -eq 1) { return 'the user is away or the screen is locked' }
            if ($state -ge 2 -and $state -le 4) { return 'presentation or full-screen app' }
        }
    } catch { }
    # Windows records which apps use the microphone. Stop time 0 means it is in use now (Meet, Zoom, Teams).
    # Entries older than 8 hours are ignored, because a crashed app can leave one behind.
    try {
        $mic = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone'
        foreach ($key in @(Get-ChildItem -Path $mic, "$mic\NonPackaged" -ErrorAction SilentlyContinue)) {
            $start = $key.GetValue('LastUsedTimeStart'); $stop = $key.GetValue('LastUsedTimeStop')
            if ($start -and $null -ne $stop -and $stop -eq 0 -and
                ((Get-Date) - [datetime]::FromFileTime($start)).TotalHours -lt 8) { return 'microphone in use (call or meeting)' }
        }
    } catch { }
}

function Invoke-TabCheck {
    $names = @(Get-ChromeTabNames)
    $limit = $TabLimit
    if ($Test) { $limit = 2 }
    $repeated = @(Get-RepeatedTabs $names $limit)
    Write-Log ('Tabs: {0} open, {1} repeated {2} times or more' -f $names.Count, $repeated.Count, $limit)

    if ($Test -and $repeated.Count -eq 0) {
        $repeated = @([pscustomobject]@{ Name = 'Example tab (test only)'; Count = 6 })
    }
    $due = @($repeated | Where-Object { Test-Due (Get-Hash $_.Name) $TabRepeatHours })
    if ($due.Count -eq 0) { Write-Log 'Tab popup: not needed'; return }

    [void](Show-TabPopup $due)
    Save-Shown @($due | ForEach-Object { Get-Hash $_.Name })
    Write-Log 'Tab popup: shown'
}

function Invoke-RestartCheck {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem
    $uptime = (Get-Date) - $os.LastBootUpTime
    Write-Log ('Uptime: {0:N1} days' -f $uptime.TotalDays)

    if (-not $Test -and $uptime.TotalDays -le $UptimeLimitDays) { Write-Log 'Restart popup: not needed'; return }
    if (-not (Test-Due 'restart' $RestartRepeatHours)) { Write-Log 'Restart popup: shown recently'; return }

    # Windows sets this key when updates are waiting for a restart. Reading it is instant.
    $waiting = Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'
    $totalGB = $os.TotalVisibleMemorySize / 1MB
    $usedGB = $totalGB - ($os.FreePhysicalMemory / 1MB)
    $memory = '{0:N1} of {1:N0} GB ({2:P0})' -f $usedGB, $totalGB, ($usedGB / $totalGB)

    $choice = Show-RestartPopup ([math]::Floor($uptime.TotalDays)) $os.LastBootUpTime $memory $waiting
    Save-Shown @('restart')
    Write-Log "Restart popup: shown, choice = $choice"

    if ($choice -eq 'Main') {
        $me = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
        if ($me.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
            Write-Log 'NOTE: running as administrator. Windows hides normally opened Office apps from it, so files may show as "not open"'
        }
        $unsaved = @(Get-UnsavedOfficeFiles)
        Write-Log "Unsaved Office files: $($unsaved.Count)"
        if ($unsaved.Count -gt 0 -and (Show-UnsavedPopup $unsaved) -ne 'Main') {
            Write-Log 'Restart cancelled by the user at the unsaved files popup'
            return
        }
        $files = Save-OfficeFiles
        if ($files.Failed.Count -gt 0) {
            Write-Log "Restart cancelled: $($files.Failed.Count) file(s) could not be saved"
            [void](Show-SaveFailedPopup $files.Failed)
            return
        }
        if ((Show-CountdownPopup ($files.Saved + $files.Copies)) -ne 'Main') {
            Write-Log 'Restart cancelled by the user at the countdown'
            return
        }
        if ($Test) { Write-Log 'Test only: the laptop was not restarted'; return }
        # No forced close: apps with unsaved work can still ask to save
        & "$env:SystemRoot\System32\shutdown.exe" /r /t 0
        Write-Log "Restart requested (code $LASTEXITCODE, 0 = accepted)"
    }
}

# ---------------- Run ----------------
$lock = New-Object Threading.Mutex($false, 'Local\ACTLaptopReminders')
$owned = $false
try { $owned = $lock.WaitOne(0) } catch [Threading.AbandonedMutexException] { $owned = $true }
if (-not $owned) { Write-Log 'Skipped: another reminder is still open on screen'; return }

try {
    Write-Log "Started (version $Version, test = $Test)"
    if ((Get-Item -LiteralPath $LogFile).Length -gt 200KB) {
        $recent = @(Get-Content -LiteralPath $LogFile -Tail 500)
        Set-Content -LiteralPath $LogFile -Value $recent -Encoding UTF8
    }
    $busy = Get-BusyReason
    if ($busy) {
        if (-not $Test) { Write-Log "Skipped: $busy. Trying again at the next run"; return }
        Write-Log "NOTE: a normal run would wait now: $busy"
    }
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml, System.Drawing
    # Separate checks: a problem in one never stops the other
    try { Invoke-TabCheck } catch { Write-Log "ERROR in tab check: $($_.Exception.Message) (line $($_.InvocationInfo.ScriptLineNumber))" }
    try { Invoke-RestartCheck } catch { Write-Log "ERROR in restart check: $($_.Exception.Message) (line $($_.InvocationInfo.ScriptLineNumber))" }
    Write-Log 'Finished'
} finally {
    $lock.ReleaseMutex()
    $lock.Dispose()
}
