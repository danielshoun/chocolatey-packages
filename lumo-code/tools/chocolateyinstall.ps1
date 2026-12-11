$ErrorActionPreference = 'Stop'
$toolsDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$url64    = 'https://lumo.protondownload.com/code/0.6.5/lumo-x86_64-pc-windows-msvc.zip'

$packageArgs = @{
  packageName    = $env:ChocolateyPackageName
  unzipLocation  = $toolsDir
  url64          = $url64
  checksum64     = 'ebc1c13f28d6b17c6e148919f0746ea4798f28c444cead8799a4f6e7bb8bb6c8'
  checksumType64 = 'sha256'
}

Install-ChocolateyZipPackage @packageArgs

$lumoExePath = Join-Path $toolsDir 'lumo.exe'
if (-not (Test-Path -LiteralPath $lumoExePath)) {
  throw "Lumo Code executable was not found after extraction: $lumoExePath"
}
