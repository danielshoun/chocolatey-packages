$ErrorActionPreference = 'Stop'
$toolsDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$url64    = 'https://lumo.protondownload.com/code/0.6.7/lumo-x86_64-pc-windows-msvc.zip'

$packageArgs = @{
  packageName    = $env:ChocolateyPackageName
  unzipLocation  = $toolsDir
  url64          = $url64
  checksum64     = '7362d2368ef0ff95a33034523adb36ea3f80e4af2a8adb6dbe41a3a3d04372f6'
  checksumType64 = 'sha256'
}

Install-ChocolateyZipPackage @packageArgs

$lumoExePath = Join-Path $toolsDir 'lumo.exe'
if (-not (Test-Path -LiteralPath $lumoExePath)) {
  throw "Lumo Code executable was not found after extraction: $lumoExePath"
}
