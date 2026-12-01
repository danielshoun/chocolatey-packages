$ErrorActionPreference = 'Stop'

[array]$keys = Get-UninstallRegistryKey -SoftwareName 'Lumo' |
  Where-Object { $_.PSChildName -eq 'Lumo' -and $_.Publisher -eq 'Proton AG' }

if ($keys.Count -eq 0) {
  Write-Warning 'Lumo has already been uninstalled by other means.'
  return
}

if ($keys.Count -gt 1) {
  throw "Found $($keys.Count) Lumo uninstall entries, so the one to remove is ambiguous:`n$($keys.PSPath -join "`n")"
}

$uninstaller = ([string]$keys[0].UninstallString).Trim().Trim('"')
if (-not (Test-Path -LiteralPath $uninstaller)) {
  Write-Warning "Lumo's uninstaller was not found at '$uninstaller', so it may have been removed by other means."
  return
}

$installLocation = Split-Path -Parent $uninstaller

$null = Start-ChocolateyProcessAsAdmin -Statements "/S _?=$installLocation" -ExeToRun $uninstaller -ValidExitCodes @(0)

try {
  Remove-Item -LiteralPath $uninstaller -Force

  if (-not (Get-ChildItem -LiteralPath $installLocation -Force | Select-Object -First 1)) {
    Remove-Item -LiteralPath $installLocation -Force
  }
}
catch {
  Write-Warning "Lumo was uninstalled, but '$installLocation' could not be fully removed: $($_.Exception.Message)"
}
