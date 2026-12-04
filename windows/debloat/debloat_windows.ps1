# OneClick Kit - Windows debloat engine. Windows PowerShell 5.1.
# Reads profiles/debloat.json. Dry run changes nothing and writes no files.
param(
  [switch]$DryRun,
  [switch]$Auto,
  [switch]$Undo,
  [string]$ProfilePath = (Join-Path $PSScriptRoot '..\..\profiles\debloat.json')
)

$ErrorActionPreference = 'Continue'
$script:Removed = 0
$script:SettingsChanged = 0
$script:Skipped = 0
$script:Failed = 0
$script:LogFile = $null
$script:DataDir = Join-Path $env:LOCALAPPDATA 'OneClickKit'
$script:Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'

function Write-Log([string]$Message) {
  Write-Host $Message
  if ($script:LogFile) {
    Add-Content -LiteralPath $script:LogFile -Value $Message -Encoding UTF8
  }
}

function Test-IsAdmin {
  $id = [Security.Principal.WindowsIdentity]::GetCurrent()
  $principal = New-Object Security.Principal.WindowsPrincipal($id)
  return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-Interactive {
  if ($Auto) { return $false }
  if ([Console]::IsInputRedirected) { return $false }
  return [Environment]::UserInteractive
}

function Test-Protected([string]$Name) {
  foreach ($pattern in $script:Cfg.never) {
    if ($Name -like $pattern) { return $true }
  }
  return $false
}

function Get-PsRegPath([string]$Hive, [string]$Path) {
  return ($Hive + ':\' + $Path)
}

# Returns the current state of one registry value: Exists, Kind, Value.
function Get-ValueState([string]$Hive, [string]$Path, [string]$Name) {
  $state = [pscustomobject]@{ Exists = $false; Kind = $null; Value = $null }
  $psPath = Get-PsRegPath $Hive $Path
  try {
    $key = Get-Item -LiteralPath $psPath -ErrorAction Stop
    $names = @($key.GetValueNames())
    if ($names -contains $Name) {
      $state.Exists = $true
      $state.Kind = [string]$key.GetValueKind($Name)
      $state.Value = $key.GetValue($Name)
    }
  } catch {
    # Key missing: the value does not exist.
  }
  return $state
}

function Get-AppxLists {
  try {
    $script:InstalledApps = @(Get-AppxPackage -AllUsers -ErrorAction Stop)
  } catch {
    Write-Log '  Could not read the all-users app list. Using the current user only.'
    $script:InstalledApps = @(Get-AppxPackage -ErrorAction SilentlyContinue)
  }
  try {
    $script:ProvisionedApps = @(Get-AppxProvisionedPackage -Online -ErrorAction Stop)
  } catch {
    Write-Log '  Could not read the provisioned app list. Skipping it.'
    $script:ProvisionedApps = @()
  }
}

# Finds installed and provisioned packages matching any of the patterns.
function Get-Targets([string[]]$Patterns) {
  $found = @{}
  foreach ($pattern in $Patterns) {
    foreach ($app in $script:InstalledApps) {
      if ($app.Name -like $pattern) {
        if (-not $found.ContainsKey($app.Name)) {
          $found[$app.Name] = [pscustomobject]@{ Name = $app.Name; Full = $null; Prov = $null }
        }
        $found[$app.Name].Full = $app.PackageFullName
      }
    }
    foreach ($prov in $script:ProvisionedApps) {
      if ($prov.DisplayName -like $pattern) {
        if (-not $found.ContainsKey($prov.DisplayName)) {
          $found[$prov.DisplayName] = [pscustomobject]@{ Name = $prov.DisplayName; Full = $null; Prov = $null }
        }
        $found[$prov.DisplayName].Prov = $prov.PackageName
      }
    }
  }
  return @($found.Values | Sort-Object Name)
}

# Startup (Run key) values whose names match the patterns.
function Get-RunMatches([string]$Hive, [string]$Path, [string[]]$Patterns) {
  $matches = @()
  $state = $null
  try {
    $key = Get-Item -LiteralPath (Get-PsRegPath $Hive $Path) -ErrorAction Stop
  } catch {
    return $matches
  }
  foreach ($name in @($key.GetValueNames())) {
    foreach ($pattern in $Patterns) {
      if ($name -like $pattern) {
        $matches += [pscustomobject]@{
          Hive = $Hive; Path = $Path; Name = $name
          Kind = [string]$key.GetValueKind($name); Value = $key.GetValue($name)
        }
        break
      }
    }
  }
  return $matches
}

function Get-WingetFound($Group) {
  if (-not $Group.PSObject.Properties['detectPaths']) { return $false }
  foreach ($raw in $Group.detectPaths) {
    $path = [Environment]::ExpandEnvironmentVariables($raw)
    if (Test-Path -LiteralPath $path) { return $true }
  }
  return $false
}

# Notes that are shown once per run (for example, a missing elevation).
$script:NoticeShown = @{}
function Write-OnceNote([string]$Message) {
  if ($script:NoticeShown.ContainsKey($Message)) { return }
  $script:NoticeShown[$Message] = $true
  Write-Log $Message
}

# True when the value already holds the wanted data or one of the alsoOk values.
function Test-SettingDone($Setting, $State) {
  if (-not $State.Exists) { return $false }
  $current = [string]$State.Value
  if ($current -eq [string]$Setting.data) { return $true }
  if ($Setting.PSObject.Properties['alsoOk']) {
    foreach ($ok in @($Setting.alsoOk)) {
      if ($current -eq [string]$ok) { return $true }
    }
  }
  return $false
}

function Test-ProtectedFeature([string]$Name) {
  foreach ($pattern in @($script:Cfg.neverFeatures)) {
    if ($Name -like $pattern) { return $true }
  }
  return $false
}

# The StartType to restore later, or $null when the service is missing or already Disabled.
function Get-ServiceToDisable([string]$Name) {
  try {
    $svc = Get-Service -Name $Name -ErrorAction Stop
  } catch {
    return $null
  }
  $startType = [string]$svc.StartType
  if ($startType -eq 'Disabled') { return $null }
  return $startType
}

# Services that are present and not Disabled yet. Each item: Name, Service, Old.
function Get-ServiceFindings($Items) {
  $found = @()
  foreach ($item in @($Items)) {
    if ($null -eq $item) { continue }
    $service = [string]$item.service
    $old = Get-ServiceToDisable $service
    if ($old) {
      $label = $service
      if ($item.PSObject.Properties['name']) { $label = [string]$item.name }
      $found += [pscustomobject]@{ Name = $label; Service = $service; Old = $old }
    }
  }
  return @($found)
}

# 'Enabled', 'Disabled', ... or $null when the feature cannot be read.
function Get-FeatureState([string]$Name) {
  if (-not (Test-IsAdmin)) {
    Write-OnceNote 'Optional features need an elevated terminal to list.'
    return $null
  }
  try {
    $feature = Get-WindowsOptionalFeature -Online -FeatureName $Name -ErrorAction Stop
    return [string]$feature.State
  } catch {
    return $null
  }
}

# Optional features that are Enabled and not protected.
function Get-FeatureFindings($Names) {
  $found = @()
  foreach ($name in @($Names)) {
    if (Test-ProtectedFeature $name) { continue }
    if ((Get-FeatureState $name) -eq 'Enabled') { $found += [string]$name }
  }
  return @($found)
}

$script:CapabilityList = $null
# All Windows capabilities, read once per run. Empty when they cannot be read.
function Get-CapabilityList {
  if ($null -ne $script:CapabilityList) { return $script:CapabilityList }
  if (-not (Test-IsAdmin)) {
    Write-OnceNote 'Windows capabilities need an elevated terminal to list.'
    $script:CapabilityList = @()
    return $script:CapabilityList
  }
  try {
    $script:CapabilityList = @(Get-WindowsCapability -Online -ErrorAction Stop)
  } catch {
    $script:CapabilityList = @()
  }
  return $script:CapabilityList
}

# Installed capabilities whose names match the wildcard patterns and are not protected.
function Get-CapabilityFindings($Patterns) {
  $found = @()
  foreach ($cap in @(Get-CapabilityList)) {
    if ([string]$cap.State -ne 'Installed') { continue }
    foreach ($pattern in @($Patterns)) {
      if ($cap.Name -like $pattern) {
        if (-not (Test-ProtectedFeature $cap.Name)) { $found += [string]$cap.Name }
        break
      }
    }
  }
  return @($found)
}

function Get-ActionLabel([string]$Id) {
  switch ($Id) {
    'hibernate-off' { return 'turn off hibernation (deletes hiberfil.sys)' }
    'remove-windows-old' { return 'delete Windows.old' }
    'reserved-storage-on' { return 'turn reserved storage back on' }
    default { return $Id }
  }
}

function Test-ActionFound([string]$Id) {
  switch ($Id) {
    'hibernate-off' { return (Test-Path -LiteralPath (Join-Path $env:SystemDrive 'hiberfil.sys')) }
    'remove-windows-old' { return (Test-Path -LiteralPath (Join-Path $env:SystemDrive 'Windows.old')) }
    'reserved-storage-on' {
      try {
        $state = Get-WindowsReservedStorageState -ErrorAction Stop
        return ([string]$state.ReservedStorageState -eq 'Disabled')
      } catch {
        return $false
      }
    }
    default { return $false }
  }
}

# Everything one group would change on this PC (only what is found).
function Get-GroupFindings($Group) {
  $packages = @()
  if ($Group.PSObject.Properties['packages']) { $packages = @($Group.packages) }
  $targets = @()
  if ($packages.Count -gt 0) { $targets = @(Get-Targets $packages | Where-Object { -not (Test-Protected $_.Name) }) }
  $winget = ''
  if ($Group.PSObject.Properties['winget'] -and (Get-WingetFound $Group)) { $winget = [string]$Group.winget }
  $runs = @()
  if ($Group.PSObject.Properties['startupPatterns']) {
    $runHive = 'HKCU'
    $runPath = 'Software\Microsoft\Windows\CurrentVersion\Run'
    if ($Group.PSObject.Properties['startupHive']) { $runHive = [string]$Group.startupHive }
    if ($Group.PSObject.Properties['startupPath']) { $runPath = [string]$Group.startupPath }
    $runs = @(Get-RunMatches $runHive $runPath @($Group.startupPatterns) | Where-Object { -not (Test-Protected $_.Name) })
  }
  $settings = @()
  if ($Group.PSObject.Properties['settings']) {
    foreach ($s in $Group.settings) {
      $st = Get-ValueState $s.hive $s.path $s.value
      if (-not (Test-SettingDone $s $st)) { $settings += $s }
    }
  }
  $services = @()
  if ($Group.PSObject.Properties['services']) { $services = @(Get-ServiceFindings $Group.services) }
  $features = @()
  if ($Group.PSObject.Properties['features']) { $features = @(Get-FeatureFindings $Group.features) }
  $capabilities = @()
  if ($Group.PSObject.Properties['capabilities']) { $capabilities = @(Get-CapabilityFindings $Group.capabilities) }
  $actions = @()
  if ($Group.PSObject.Properties['actions']) { $actions = @($Group.actions | Where-Object { Test-ActionFound $_ }) }
  return [pscustomobject]@{
    Targets = $targets; Winget = $winget; Runs = $runs; Settings = $settings
    Services = $services; Features = $features; Capabilities = $capabilities; Actions = $actions
  }
}

function Get-FoundNames($Findings) {
  $names = @()
  foreach ($t in $Findings.Targets) { $names += $t.Name }
  if ($Findings.Winget) { $names += ('winget ' + $Findings.Winget) }
  foreach ($r in $Findings.Runs) { $names += ('startup ' + $r.Name) }
  foreach ($s in $Findings.Settings) { $names += $s.name }
  foreach ($x in $Findings.Services) { $names += ('service ' + $x.Service) }
  foreach ($f in $Findings.Features) { $names += ('feature ' + $f) }
  foreach ($c in $Findings.Capabilities) { $names += ('capability ' + ($c -split '~')[0]) }
  foreach ($a in $Findings.Actions) { $names += (Get-ActionLabel $a) }
  return ($names -join ', ')
}

function Test-FindingsAny($Findings) {
  $count = $Findings.Targets.Count + $Findings.Runs.Count + $Findings.Settings.Count
  $count += $Findings.Services.Count + $Findings.Features.Count + $Findings.Capabilities.Count + $Findings.Actions.Count
  return ($count -gt 0) -or ([bool]$Findings.Winget)
}

# Removes one installed or provisioned package. Returns $true on success.
function Remove-Target($Target) {
  $ok = $true
  if ($Target.Full) {
    try {
      Remove-AppxPackage -Package $Target.Full -AllUsers -ErrorAction Stop
    } catch {
      try {
        Remove-AppxPackage -Package $Target.Full -ErrorAction Stop
      } catch {
        $ok = $false
        Write-Log ('  FAILED to remove ' + $Target.Name + ': ' + $_.Exception.Message)
      }
    }
  }
  if ($Target.Prov) {
    try {
      Remove-AppxProvisionedPackage -Online -PackageName $Target.Prov -ErrorAction Stop | Out-Null
    } catch {
      $ok = $false
      Write-Log ('  FAILED to remove provisioned ' + $Target.Name + ': ' + $_.Exception.Message)
    }
  }
  return $ok
}

function Invoke-Winget($Group) {
  if ($DryRun) {
    Write-Log ('[dry run] would remove ' + $Group.id + ' (winget ' + $Group.winget + ')')
    return
  }
  & winget uninstall --id $Group.winget --exact --silent --accept-source-agreements | Out-Host
  if ($LASTEXITCODE -eq 0) {
    Write-Log ('  removed ' + $Group.id + ' with winget')
    $script:Removed++
  } elseif ($Group.id -eq 'edge') {
    Write-Log '  Windows does not allow removing Edge in your region. Skipped.'
    $script:Skipped++
  } else {
    Write-Log ('  FAILED winget uninstall of ' + $Group.winget + ' (exit ' + $LASTEXITCODE + ')')
    $script:Failed++
  }
}

function Set-Setting($Setting) {
  $psPath = Get-PsRegPath $Setting.hive $Setting.path
  if ($DryRun) {
    Write-Log ('[dry run] would set ' + $Setting.name + ' (' + $Setting.hive + '\' + $Setting.path + ' ' + $Setting.value + ' = ' + $Setting.data + ')')
    return
  }
  try {
    if (-not (Test-Path -LiteralPath $psPath)) {
      New-Item -Path $psPath -Force | Out-Null
    }
    New-ItemProperty -Path $psPath -Name $Setting.value -PropertyType $Setting.type -Value $Setting.data -Force | Out-Null
    Write-Log ('  set ' + $Setting.name)
    $script:SettingsChanged++
  } catch {
    if ($Setting.PSObject.Properties['optional'] -and $Setting.optional) {
      Write-Log ('  skipped ' + $Setting.name + ' (not supported on this Windows build)')
      $script:Skipped++
    } else {
      Write-Log ('  FAILED ' + $Setting.name + ': ' + $_.Exception.Message)
      $script:Failed++
    }
  }
}

function Remove-RunValue($Run) {
  $psPath = Get-PsRegPath $Run.Hive $Run.Path
  if ($DryRun) {
    Write-Log ('[dry run] would remove startup value ' + $Run.Name + ' (' + $Run.Hive + ' Run)')
    return
  }
  try {
    Remove-ItemProperty -LiteralPath $psPath -Name $Run.Name -ErrorAction Stop
    Write-Log ('  removed startup value ' + $Run.Name)
    $script:SettingsChanged++
  } catch {
    Write-Log ('  FAILED startup value ' + $Run.Name + ': ' + $_.Exception.Message)
    $script:Failed++
  }
}

function Set-ServiceDisabled($Finding) {
  if ($DryRun) {
    Write-Log ('[dry run] would disable service ' + $Finding.Name + ' (' + $Finding.Service + ', now ' + $Finding.Old + ')')
    return
  }
  try {
    Stop-Service -Name $Finding.Service -Force -ErrorAction SilentlyContinue
    Set-Service -Name $Finding.Service -StartupType Disabled -ErrorAction Stop
    Write-Log ('  disabled service ' + $Finding.Name)
    $script:SettingsChanged++
  } catch {
    Write-Log ('  FAILED service ' + $Finding.Name + ': ' + $_.Exception.Message)
    $script:Failed++
  }
}

function Disable-FeatureByName([string]$Name) {
  if ($DryRun) {
    Write-Log ('[dry run] would turn off Windows feature ' + $Name)
    return
  }
  try {
    Disable-WindowsOptionalFeature -Online -FeatureName $Name -NoRestart -ErrorAction Stop | Out-Null
    Write-Log ('  turned off Windows feature ' + $Name)
    $script:SettingsChanged++
  } catch {
    Write-Log ('  FAILED Windows feature ' + $Name + ': ' + $_.Exception.Message)
    $script:Failed++
  }
}

function Remove-CapabilityByName([string]$Name) {
  if ($DryRun) {
    Write-Log ('[dry run] would remove Windows capability ' + ($Name -split '~')[0])
    return
  }
  try {
    Remove-WindowsCapability -Online -Name $Name -ErrorAction Stop | Out-Null
    Write-Log ('  removed Windows capability ' + ($Name -split '~')[0])
    $script:SettingsChanged++
  } catch {
    Write-Log ('  FAILED Windows capability ' + $Name + ': ' + $_.Exception.Message)
    $script:Failed++
  }
}

function Invoke-ActionById([string]$Id) {
  $label = Get-ActionLabel $Id
  if ($DryRun) {
    Write-Log ('[dry run] would ' + $label)
    return
  }
  try {
    switch ($Id) {
      'hibernate-off' {
        & powercfg /h off | Out-Host
        if ($LASTEXITCODE -ne 0) { throw ('powercfg exit ' + $LASTEXITCODE) }
      }
      'remove-windows-old' {
        $cacheKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Previous Installations'
        New-ItemProperty -Path $cacheKey -Name 'StateFlags0077' -PropertyType DWord -Value 2 -Force | Out-Null
        Start-Process -FilePath 'cleanmgr.exe' -ArgumentList '/sagerun:77' -Wait
      }
      'reserved-storage-on' {
        Set-WindowsReservedStorageState -State Enabled -ErrorAction Stop
      }
      default { throw ('unknown action ' + $Id) }
    }
    Write-Log ('  done: ' + $label)
    if ($Id -ne 'hibernate-off') { Write-Log '  (debloat --undo cannot put this back)' }
    $script:SettingsChanged++
  } catch {
    Write-Log ('  FAILED ' + $label + ': ' + $_.Exception.Message)
    $script:Failed++
  }
}

function Invoke-Undo {
  $file = Get-ChildItem -LiteralPath $script:DataDir -Filter 'debloat-backup-*.json' -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1
  if (-not $file) {
    Write-Log 'No debloat backup found. Nothing to undo.'
    return 1
  }
  Write-Log ('Restoring from ' + $file.FullName)
  $entries = @(Get-Content -LiteralPath $file.FullName -Raw -Encoding UTF8 | ConvertFrom-Json)
  $failed = 0
  foreach ($e in $entries) {
    $label = $e.name
    if ($e.kind -in @('service', 'feature', 'capability', 'action')) {
      if ($DryRun) {
        Write-Log ('[dry run] would undo ' + $label)
        continue
      }
      try {
        if ($e.kind -eq 'service') {
          Set-Service -Name $e.service -StartupType $e.data -ErrorAction Stop
          Write-Log ('  restored ' + $label)
        } elseif ($e.kind -eq 'feature') {
          Enable-WindowsOptionalFeature -Online -FeatureName $e.value -NoRestart -All -ErrorAction Stop | Out-Null
          Write-Log ('  restored ' + $label)
        } elseif ($e.kind -eq 'capability') {
          Write-Log '  needs internet to download the capability again'
          Add-WindowsCapability -Online -Name $e.value -ErrorAction Stop | Out-Null
          Write-Log ('  restored ' + $label)
        } elseif ($e.value -eq 'hibernate-off') {
          & powercfg /h on | Out-Host
          if ($LASTEXITCODE -ne 0) { throw ('powercfg exit ' + $LASTEXITCODE) }
          Write-Log ('  restored ' + $label)
        } else {
          Write-Log ('  cannot be undone: ' + $label)
        }
      } catch {
        Write-Log ('  FAILED to restore ' + $label + ': ' + $_.Exception.Message)
        $failed++
      }
      continue
    }
    $psPath = Get-PsRegPath $e.hive $e.path
    if ($DryRun) {
      if ($e.existed) { Write-Log ('[dry run] would restore ' + $label + ' to its old value') }
      else { Write-Log ('[dry run] would remove value ' + $label) }
      continue
    }
    try {
      if ($e.existed) {
        New-ItemProperty -Path $psPath -Name $e.value -PropertyType $e.kind -Value $e.data -Force | Out-Null
      } else {
        Remove-ItemProperty -LiteralPath $psPath -Name $e.value -ErrorAction Stop
      }
      Write-Log ('  restored ' + $label)
    } catch {
      Write-Log ('  FAILED to restore ' + $label + ': ' + $_.Exception.Message)
      $failed++
    }
  }
  if (-not $DryRun) {
    Write-Log 'Removed apps come back from the Microsoft Store (search the app name).'
  }
  if ($failed -gt 0) { return 1 }
  return 0
}

function Get-GroupLabel($Group) {
  if ($Group.PSObject.Properties['label'] -and [string]$Group.label) { return [string]$Group.label }
  return [string]$Group.question
}

# Reads numbers and ranges (1 4 7, 1,4, 3-5). Returns the numbers, or $null when a token is not understood
# (the bad token is in $script:PickBadToken). Empty text gives an empty list.
$script:PickBadToken = ''
function ConvertFrom-PickInput([string]$Text, [int]$Count) {
  $script:PickBadToken = ''
  $text = $Text.Trim()
  if ($text -eq '') { return ,@() }
  $picked = @()
  foreach ($token in @($text -split '[\s,]+')) {
    if ($token -eq '') { continue }
    if ($token -match '^\d{1,6}$') {
      $from = [int]$token
      $to = $from
    } elseif ($token -match '^(\d{1,6})-(\d{1,6})$') {
      $from = [int]$Matches[1]
      $to = [int]$Matches[2]
    } else {
      $script:PickBadToken = $token
      return $null
    }
    if ($from -lt 1 -or $to -gt $Count -or $from -gt $to) {
      $script:PickBadToken = $token
      return $null
    }
    $picked += $from..$to
  }
  return ,@($picked | Sort-Object -Unique)
}

# Applies one typed answer to the on/off list. A = all on, N = all off, numbers and ranges switch the
# listed items. Returns the new states (bool array), or $null when the answer is not understood.
function Invoke-ToggleInput([bool[]]$States, [string]$Text) {
  $script:PickBadToken = ''
  $count = $States.Length
  $next = New-Object 'bool[]' $count
  [Array]::Copy($States, $next, $count)
  $text = $Text.Trim().ToLowerInvariant()
  if ($text -eq 'a' -or $text -eq 'all') {
    for ($i = 0; $i -lt $count; $i++) { $next[$i] = $true }
    return ,$next
  }
  if ($text -eq 'n' -or $text -eq 'none') {
    for ($i = 0; $i -lt $count; $i++) { $next[$i] = $false }
    return ,$next
  }
  $numbers = ConvertFrom-PickInput $text $count
  if ($null -eq $numbers) { return $null }
  foreach ($num in @($numbers)) { $next[$num - 1] = -not $next[$num - 1] }
  return ,$next
}

function Get-OnCount([bool[]]$States) {
  $n = 0
  foreach ($b in $States) { if ($b) { $n++ } }
  return $n
}

$script:SectionOrder = @('Apps', 'Settings', 'Services', 'Startup', 'Windows features and storage')

# True when a group has at least one entry in the named property.
function Test-GroupHas($Group, [string]$Name) {
  if (-not $Group.PSObject.Properties[$Name]) { return $false }
  return (@($Group.$Name).Count -gt 0)
}

# Section for an Ask group: features/capabilities/actions, then apps, settings or services only.
function Get-GroupSection($Group) {
  if ((Test-GroupHas $Group 'features') -or (Test-GroupHas $Group 'capabilities') -or (Test-GroupHas $Group 'actions')) {
    return 'Windows features and storage'
  }
  $hasApps = (Test-GroupHas $Group 'packages') -or [bool]$Group.PSObject.Properties['winget']
  if ($hasApps) { return 'Apps' }
  $hasSettings = Test-GroupHas $Group 'settings'
  $hasServices = Test-GroupHas $Group 'services'
  if ($hasServices -and -not $hasSettings) { return 'Services' }
  if ($hasSettings) { return 'Settings' }
  return 'Apps'
}

function New-ToggleItem([string]$Section, [bool]$DefaultOn, $Group) {
  return [pscustomobject]@{ Label = (Get-GroupLabel $Group); Section = $Section; DefaultOn = $DefaultOn; Group = $Group }
}

# Prints the numbered list with section headings. [x] = will be done, [ ] = kept.
function Show-ToggleList($Items, [bool[]]$States, $Findings) {
  Write-Log ''
  Write-Log '== Choose what to remove or turn off =='
  Write-Log '[x] = will be done.  [ ] = kept.'
  $count = @($Items).Count
  $width = ([string]$count).Length
  $indent = ' ' * (8 + $width)
  $section = ''
  for ($i = 0; $i -lt $count; $i++) {
    $item = $Items[$i]
    if ($item.Section -ne $section) {
      $section = [string]$item.Section
      Write-Log ''
      Write-Log $section
    }
    $mark = '[ ]'
    if ($States[$i]) { $mark = '[x]' }
    $num = ([string]($i + 1)).PadLeft($width)
    Write-Log ('  ' + $num + '. ' + $mark + ' ' + $item.Label)
    $prefix = 'found: '
    if ($item.Section -eq 'Settings') { $prefix = 'will set: ' }
    Write-Log ($indent + $prefix + (Get-FoundNames $Findings[$i]))
  }
}

# ---------------------------------------------------------------- main

if (-not (Test-Path -LiteralPath $ProfilePath)) {
  Write-Host ('Profile not found: ' + $ProfilePath)
  exit 1
}
$script:Cfg = (Get-Content -LiteralPath $ProfilePath -Raw -Encoding UTF8 | ConvertFrom-Json).windows

if (-not $DryRun -and -not (Test-IsAdmin)) {
  Write-Host 'Administrator rights are needed to debloat. Nothing was changed.'
  exit 1
}

if ($Undo) {
  $undoRc = Invoke-Undo
  exit $undoRc
}

if ($DryRun) {
  Write-Host 'DRY RUN - nothing will be changed, no restore point, no files written.'
} else {
  if (-not (Test-Path -LiteralPath $script:DataDir)) { New-Item -ItemType Directory -Path $script:DataDir -Force | Out-Null }
  $script:LogFile = Join-Path $script:DataDir ('debloat-' + $script:Stamp + '.log')
  Write-Log ('OneClick Kit debloat started ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
  try {
    Checkpoint-Computer -Description 'OneClick Kit debloat' -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
    Write-Log 'Restore point created.'
  } catch {
    Write-Log ('WARNING: no restore point (' + $_.Exception.Message + '). System Protection may be off. Continuing.')
  }
}

Get-AppxLists

# Every change the script knows about, as one list. Yes items start on, Ask items start off.
$removeTargets = New-Object System.Collections.ArrayList
$settingsToApply = New-Object System.Collections.ArrayList
$runToRemove = New-Object System.Collections.ArrayList
$wingetGroups = New-Object System.Collections.ArrayList
$servicesToDisable = New-Object System.Collections.ArrayList
$featuresToDisable = New-Object System.Collections.ArrayList
$capsToRemove = New-Object System.Collections.ArrayList
$actionsToRun = New-Object System.Collections.ArrayList

$items = New-Object System.Collections.ArrayList
foreach ($app in @($script:Cfg.apps)) {
  if ($app.mark -ne 'yes') { continue }
  $group = [pscustomobject]@{ id = $app.id; label = $app.name; packages = @($app.packages) }
  [void]$items.Add((New-ToggleItem 'Apps' $true $group))
}
foreach ($promo in @($script:Cfg.promo)) {
  if ($promo.mark -ne 'yes') { continue }
  $group = [pscustomobject]@{ id = ('promo-' + $promo.name); label = $promo.name; packages = @($promo.patterns) }
  [void]$items.Add((New-ToggleItem 'Apps' $true $group))
}
foreach ($settingGroup in @($script:Cfg.settingGroups)) {
  $groupSettings = @($script:Cfg.settings | Where-Object { $_.mark -eq 'yes' -and $_.group -eq $settingGroup.id })
  if ($groupSettings.Count -eq 0) { continue }
  $group = [pscustomobject]@{ id = $settingGroup.id; label = $settingGroup.label; settings = $groupSettings }
  [void]$items.Add((New-ToggleItem 'Settings' $true $group))
}
foreach ($svc in @($script:Cfg.services)) {
  if ($svc.mark -ne 'yes') { continue }
  $group = [pscustomobject]@{ id = $svc.id; label = $svc.name; services = @($svc) }
  [void]$items.Add((New-ToggleItem 'Services' $true $group))
}
foreach ($start in @($script:Cfg.startup)) {
  if ($start.mark -ne 'yes') { continue }
  $group = [pscustomobject]@{
    id = $start.id; label = $start.name; startupPatterns = @($start.patterns)
    startupHive = [string]$start.hive; startupPath = [string]$start.path
  }
  [void]$items.Add((New-ToggleItem 'Startup' $true $group))
}

# Ask groups, plus the PC maker promo apps as one Ask group.
$oemPatterns = @()
foreach ($o in @($script:Cfg.oemPromo)) { $oemPatterns += @($o.patterns) }
$askGroups = @($script:Cfg.askGroups)
$askGroups += [pscustomobject]@{
  id = 'oem-promo'
  label = 'PC maker welcome and promo apps'
  question = 'Remove these PC maker welcome and promo apps? (Listed below when found)'
  removeWhen = 'yes'
  packages = $oemPatterns
}
foreach ($g in $askGroups) {
  if ($g.PSObject.Properties['features']) {
    foreach ($name in @($g.features)) { if (Test-ProtectedFeature $name) { Write-Log ('  protected: ' + $name) } }
  }
  [void]$items.Add((New-ToggleItem (Get-GroupSection $g) $false $g))
}

# Order: section by section, default-on items first.
$ordered = @()
foreach ($section in $script:SectionOrder) {
  foreach ($wantOn in @($true, $false)) {
    foreach ($item in $items) {
      if ($item.Section -eq $section -and $item.DefaultOn -eq $wantOn) { $ordered += $item }
    }
  }
}

# Only items that are found or still need a change are listed.
$shown = @()
$shownFindings = @()
foreach ($item in $ordered) {
  $findings = Get-GroupFindings $item.Group
  if (-not (Test-FindingsAny $findings)) { continue }
  $shown += $item
  $shownFindings += $findings
}
$shownCount = @($shown).Count

$on = New-Object 'bool[]' $shownCount
for ($i = 0; $i -lt $shownCount; $i++) { $on[$i] = [bool]$shown[$i].DefaultOn }

if ($shownCount -eq 0) {
  Write-Log ''
  Write-Log '  Nothing to choose: nothing was found.'
} else {
  Show-ToggleList $shown $on $shownFindings
  if ($DryRun) {
    Write-Log '  When you run it, you switch items on or off by number, then press Enter.'
  } elseif (-not (Test-Interactive)) {
    Write-Log '  Using the default choices (no console to ask).'
    Write-Log ('Will do ' + (Get-OnCount $on) + ' of ' + $shownCount + ' items.')
  } else {
    while ($true) {
      $answer = ([string](Read-Host 'Type numbers to switch items on or off (for example 3 7 10-12), A = all on, N = all off, Enter = go with the list as shown')).Trim()
      if ($answer -eq '') {
        $doing = Get-OnCount $on
        if ($doing -eq 0) {
          Write-Log '  Nothing picked. Nothing will be changed.'
          break
        }
        Write-Log ('Will do ' + $doing + ' of ' + $shownCount + ' items.')
        $go = ([string](Read-Host 'Go ahead? [Y/n]')).Trim()
        if ($go -match '^(n|no)$') { continue }
        break
      }
      $next = Invoke-ToggleInput $on $answer
      if ($null -eq $next) {
        Write-Log ('  Not understood: ' + $script:PickBadToken + '. Try again.')
        continue
      }
      $on = $next
      Show-ToggleList $shown $on $shownFindings
    }
  }
}

# Real run: fill the apply lists from the items that are on.
if ($DryRun) {
  Write-Log ''
  Write-Log 'Dry run complete. Nothing was changed.'
  exit 0
}

for ($i = 0; $i -lt $shownCount; $i++) {
  if (-not $on[$i]) { continue }
  $findings = $shownFindings[$i]
  foreach ($t in $findings.Targets) { $removeTargets.Add($t) | Out-Null }
  if ($findings.Winget) { $wingetGroups.Add($shown[$i].Group) | Out-Null }
  foreach ($r in $findings.Runs) { $runToRemove.Add($r) | Out-Null }
  foreach ($s in $findings.Settings) { $settingsToApply.Add($s) | Out-Null }
  foreach ($x in $findings.Services) { $servicesToDisable.Add($x) | Out-Null }
  foreach ($f in $findings.Features) { $featuresToDisable.Add($f) | Out-Null }
  foreach ($c in $findings.Capabilities) { $capsToRemove.Add($c) | Out-Null }
  foreach ($a in $findings.Actions) { $actionsToRun.Add($a) | Out-Null }
}

# Backup every value that will change, before any change.
$backupRows = New-Object System.Collections.ArrayList
foreach ($s in $settingsToApply) {
  $st = Get-ValueState $s.hive $s.path $s.value
  $kind = [string]$s.type
  if ($st.Exists) { $kind = [string]$st.Kind }
  $backupRows.Add([pscustomobject]@{
    name = $s.name; hive = $s.hive; path = $s.path; value = $s.value
    existed = [bool]$st.Exists; kind = $kind; data = $st.Value
  }) | Out-Null
}
foreach ($r in $runToRemove) {
  $backupRows.Add([pscustomobject]@{
    name = ('startup ' + $r.Name); hive = $r.Hive; path = $r.Path; value = $r.Name
    existed = $true; kind = [string]$r.Kind; data = $r.Value
  }) | Out-Null
}
foreach ($x in $servicesToDisable) {
  $backupRows.Add([pscustomobject]@{
    name = ('service ' + $x.Name); kind = 'service'; service = $x.Service; value = $x.Service
    existed = $true; data = $x.Old
  }) | Out-Null
}
foreach ($f in $featuresToDisable) {
  $backupRows.Add([pscustomobject]@{
    name = ('feature ' + $f); kind = 'feature'; value = $f; existed = $true; data = 'Enabled'
  }) | Out-Null
}
foreach ($c in $capsToRemove) {
  $backupRows.Add([pscustomobject]@{
    name = ('capability ' + ($c -split '~')[0]); kind = 'capability'; value = $c; existed = $true; data = 'Installed'
  }) | Out-Null
}
foreach ($a in $actionsToRun) {
  $backupRows.Add([pscustomobject]@{
    name = (Get-ActionLabel $a); kind = 'action'; value = $a; existed = $true; data = ''
  }) | Out-Null
}
$backupFile = Join-Path $script:DataDir ('debloat-backup-' + $script:Stamp + '.json')
$backupJson = ConvertTo-Json -InputObject @($backupRows.ToArray()) -Depth 5
Set-Content -LiteralPath $backupFile -Value $backupJson -Encoding UTF8
Write-Log ('Backup written: ' + $backupFile + ' (' + $backupRows.Count + ' values)')

Write-Log ''
Write-Log '== Removing apps =='
foreach ($t in $removeTargets) {
  $ok = Remove-Target $t
  if ($ok) { Write-Log ('  removed ' + $t.Name); $script:Removed++ } else { $script:Failed++ }
}
foreach ($g in $wingetGroups) { Invoke-Winget $g }

Write-Log ''
Write-Log '== Startup values =='
foreach ($r in $runToRemove) { Remove-RunValue $r }

Write-Log ''
Write-Log '== Settings =='
foreach ($s in $settingsToApply) { Set-Setting $s }

Write-Log ''
Write-Log '== Services =='
foreach ($x in $servicesToDisable) { Set-ServiceDisabled $x }

Write-Log ''
Write-Log '== Windows features =='
foreach ($f in $featuresToDisable) { Disable-FeatureByName $f }
foreach ($c in $capsToRemove) { Remove-CapabilityByName $c }

Write-Log ''
Write-Log '== Actions =='
foreach ($a in $actionsToRun) { Invoke-ActionById $a }

Write-Log ''
Write-Log ('Summary: removed ' + $script:Removed + ', settings changed ' + $script:SettingsChanged + ', skipped ' + $script:Skipped + ', failed ' + $script:Failed)
Write-Log ('Log: ' + $script:LogFile)
Write-Log ('Undo: windows\debloat\debloat.bat /undo (backup ' + $backupFile + ')')
if ($script:Failed -gt 0) { exit 1 }
exit 0
