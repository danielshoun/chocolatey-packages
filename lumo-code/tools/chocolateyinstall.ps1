$ErrorActionPreference = 'Stop'
$toolsDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$url64    = 'https://lumo.protondownload.com/code/0.6.10/lumo-x86_64-pc-windows-msvc.zip'

$packageArgs = @{
  packageName    = $env:ChocolateyPackageName
  unzipLocation  = $toolsDir
  url64          = $url64
  checksum64     = 'e4eb91312596939c0faa09a07f735704a3d0ed0c3bd04635c2165054c92420e6'
  checksumType64 = 'sha256'
}

Install-ChocolateyZipPackage @packageArgs

$lumoExePath = Join-Path $toolsDir 'lumo.exe'
if (-not (Test-Path -LiteralPath $lumoExePath)) {
  throw "Lumo Code executable was not found after extraction: $lumoExePath"
}
