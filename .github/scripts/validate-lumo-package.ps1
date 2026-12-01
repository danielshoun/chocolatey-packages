param(
  [Parameter(Mandatory = $true)]
  [ValidateSet('pack', 'verify-install', 'verify-cleanup')]
  [string]$Command,

  [string]$ExpectedVersion
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$lumoInstallDir = Join-Path $env:LOCALAPPDATA 'Lumo'
$lumoUninstallKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Lumo'

function Set-StepOutput {
  param(
    [Parameter(Mandatory = $true)]
    [string]$Name,

    [Parameter(Mandatory = $true)]
    [string]$Value
  )

  if ($env:GITHUB_OUTPUT) {
    "$Name=$Value" >> $env:GITHUB_OUTPUT
    return
  }

  Write-Host "$Name=$Value"
}

switch ($Command) {
  'pack' {
    $runnerTemp = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { [System.IO.Path]::GetTempPath() }
    $packageOutputDir = Join-Path $runnerTemp 'lumo-package'
    New-Item -ItemType Directory -Path $packageOutputDir -Force | Out-Null

    choco pack (Join-Path $repoRoot 'lumo\lumo.nuspec') --outputdirectory $packageOutputDir --yes --no-progress

    $package = Get-ChildItem -Path $packageOutputDir -Filter 'lumo.*.nupkg' |
      Sort-Object LastWriteTime -Descending |
      Select-Object -First 1

    if (-not $package) {
      throw 'Failed to create the Lumo Chocolatey package.'
    }

    $installScriptPath = Join-Path $repoRoot 'lumo\tools\chocolateyinstall.ps1'
    $installScript = Get-Content -Path $installScriptPath -Raw
    $versionMatch = [regex]::Match($installScript, '/windows/([^/]+)/Lumo-')

    if (-not $versionMatch.Success) {
      throw "Could not determine the expected Lumo version from $installScriptPath."
    }

    Set-StepOutput -Name 'package_source' -Value $packageOutputDir
    Set-StepOutput -Name 'expected_lumo_version' -Value $versionMatch.Groups[1].Value
  }

  'verify-install' {
    if (-not $ExpectedVersion) {
      throw 'The verify-install command requires -ExpectedVersion.'
    }

    $lumoExePath = Join-Path $lumoInstallDir 'lumo-desktop.exe'
    if (-not (Test-Path -LiteralPath $lumoExePath)) {
      throw "The Lumo executable was not found after installation: $lumoExePath"
    }

    $fileVersion = (Get-Item -LiteralPath $lumoExePath).VersionInfo.ProductVersion
    if ($fileVersion -ne $ExpectedVersion) {
      throw "Expected Lumo version $ExpectedVersion, but $lumoExePath reports $fileVersion."
    }

    $uninstallEntry = Get-ItemProperty -LiteralPath $lumoUninstallKey -ErrorAction SilentlyContinue
    if (-not $uninstallEntry) {
      throw "Lumo's uninstall registry entry was not created: $lumoUninstallKey"
    }

    if ($uninstallEntry.DisplayVersion -ne $ExpectedVersion) {
      throw "Expected Lumo's uninstall registry entry to report version $ExpectedVersion, but it reports $($uninstallEntry.DisplayVersion)."
    }

    $packageInstallDir = Join-Path $env:ChocolateyInstall 'lib\lumo'
    if (-not (Test-Path -LiteralPath $packageInstallDir)) {
      throw "Chocolatey package directory was not created: $packageInstallDir"
    }
  }

  'verify-cleanup' {
    $pathsThatMustBeRemoved = @(
      $lumoInstallDir
      $lumoUninstallKey
      'HKCU:\Software\Classes\proton-lumo'
      (Join-Path ([Environment]::GetFolderPath('Programs')) 'Lumo.lnk')
      (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Lumo.lnk')
      (Join-Path $env:ChocolateyInstall 'lib\lumo')
      (Join-Path $env:ChocolateyInstall 'lib-bad\lumo')
    )

    $remainingPaths = $pathsThatMustBeRemoved | Where-Object { Test-Path -LiteralPath $_ }
    if ($remainingPaths) {
      throw "Expected these paths to be removed after uninstall:`n$($remainingPaths -join "`n")"
    }
  }
}
