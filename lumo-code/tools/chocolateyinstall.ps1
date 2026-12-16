$ErrorActionPreference = 'Stop'
$toolsDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$url64    = 'https://lumo.protondownload.com/code/0.6.9/lumo-x86_64-pc-windows-msvc.zip'

$packageArgs = @{
  packageName    = $env:ChocolateyPackageName
  unzipLocation  = $toolsDir
  url64          = $url64
  checksum64     = 'e48c082b382a1988042d5940a9d76c35c8d9846b6ee565b2d6e277b6f5e74980'
  checksumType64 = 'sha256'
}

Install-ChocolateyZipPackage @packageArgs

$lumoExePath = Join-Path $toolsDir 'lumo.exe'
if (-not (Test-Path -LiteralPath $lumoExePath)) {
  throw "Lumo Code executable was not found after extraction: $lumoExePath"
}
