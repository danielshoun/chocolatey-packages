$ErrorActionPreference = 'Stop'
$toolsDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$url64    = 'https://lumo.protondownload.com/code/0.6.6/lumo-x86_64-pc-windows-msvc.zip'

$packageArgs = @{
  packageName    = $env:ChocolateyPackageName
  unzipLocation  = $toolsDir
  url64          = $url64
  checksum64     = '8f95b52fb708d3748d473263bfd175315f93693bd025009df0a4ac7f8e84d4ac'
  checksumType64 = 'sha256'
}

Install-ChocolateyZipPackage @packageArgs

$lumoExePath = Join-Path $toolsDir 'lumo.exe'
if (-not (Test-Path -LiteralPath $lumoExePath)) {
  throw "Lumo Code executable was not found after extraction: $lumoExePath"
}
