param(
  [Parameter(Mandatory = $true)]
  [ValidateSet('pack', 'verify-install', 'verify-cleanup')]
  [string]$Command,

  [string]$ExpectedVersion
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$packageInstallDir = Join-Path $env:ChocolateyInstall 'lib\lumo-code'
$shimPath = Join-Path $env:ChocolateyInstall 'bin\lumo.exe'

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
    $packageOutputDir = Join-Path $runnerTemp 'lumo-code-package'
    New-Item -ItemType Directory -Path $packageOutputDir -Force | Out-Null

    choco pack (Join-Path $repoRoot 'lumo-code\lumo-code.nuspec') --outputdirectory $packageOutputDir --yes --no-progress

    $package = Get-ChildItem -Path $packageOutputDir -Filter 'lumo-code.*.nupkg' |
      Sort-Object LastWriteTime -Descending |
      Select-Object -First 1

    if (-not $package) {
      throw 'Failed to create the Lumo Code Chocolatey package.'
    }

    $installScriptPath = Join-Path $repoRoot 'lumo-code\tools\chocolateyinstall.ps1'
    $installScript = Get-Content -Path $installScriptPath -Raw
    $versionMatch = [regex]::Match($installScript, '/code/([^/]+)/lumo-')

    if (-not $versionMatch.Success) {
      throw "Could not determine the expected Lumo Code version from $installScriptPath."
    }

    Set-StepOutput -Name 'package_source' -Value $packageOutputDir
    Set-StepOutput -Name 'expected_lumo_code_version' -Value $versionMatch.Groups[1].Value
  }

  'verify-install' {
    if (-not $ExpectedVersion) {
      throw 'The verify-install command requires -ExpectedVersion.'
    }

    if (-not (Test-Path -LiteralPath $packageInstallDir)) {
      throw "Chocolatey package directory was not created: $packageInstallDir"
    }

    if (-not (Test-Path -LiteralPath $shimPath)) {
      throw "Chocolatey shim was not created: $shimPath"
    }

    $lumoExePath = Join-Path $packageInstallDir 'tools\lumo.exe'
    if (-not (Test-Path -LiteralPath $lumoExePath)) {
      throw "The Lumo Code executable was not found after installation: $lumoExePath"
    }

    $signature = Get-AuthenticodeSignature -LiteralPath $lumoExePath
    if ($signature.Status -ne 'Valid') {
      throw "The installed Lumo Code executable's Authenticode signature is not valid: $($signature.Status) ($($signature.StatusMessage))"
    }

    $signer = [string]$signature.SignerCertificate.Subject
    if ($signer -notmatch '(^|,\s*)(CN|O)=Proton AG(,|$)') {
      throw "The installed Lumo Code executable is signed by '$signer', not Proton AG."
    }

    $lumoCommand = Get-Command lumo -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $lumoCommand) {
      throw 'The lumo command was not available after installation.'
    }

    if ($lumoCommand.Source -ne $shimPath) {
      throw "The lumo command resolves to $($lumoCommand.Source), not the Chocolatey shim at $shimPath."
    }

    $env:LUMO_NO_UPDATE_CHECK = '1'
    $versionOutput = (& lumo --version 2>&1 | Out-String).Trim()
    $exitCode = $LASTEXITCODE

    if ($exitCode -ne 0) {
      throw "Unable to read the installed Lumo Code version.`n$versionOutput"
    }

    if ($versionOutput -notmatch "(?<![\d.])$([regex]::Escape($ExpectedVersion))(?![\d.])") {
      throw "Expected Lumo Code version $ExpectedVersion, but got:`n$versionOutput"
    }
  }

  'verify-cleanup' {
    $pathsThatMustBeRemoved = @(
      $packageInstallDir
      (Join-Path $env:ChocolateyInstall 'lib-bad\lumo-code')
      $shimPath
    )

    $remainingPaths = $pathsThatMustBeRemoved | Where-Object { Test-Path -LiteralPath $_ }
    if ($remainingPaths) {
      throw "Expected these paths to be removed after uninstall:`n$($remainingPaths -join "`n")"
    }
  }
}
