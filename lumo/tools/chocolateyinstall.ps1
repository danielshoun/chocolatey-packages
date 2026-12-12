$ErrorActionPreference = 'Stop'
$url64 = 'https://lumo.protondownload.com/windows/0.5.12/Lumo-0.5.12-setup.exe'

$packageArgs = @{
  packageName    = $env:ChocolateyPackageName
  fileType       = 'exe'
  url64          = $url64
  softwareName   = 'Lumo'
  checksum64     = '4094e6d916968892470a91dc6bd93b169c4ab1f6b9a6c1e2cdd5f87ba9a53aae4669797f18d04215761a52847c80af5d6bf30c63a8572661cce918a1c77a8f1a'
  checksumType64 = 'sha512'
  silentArgs     = '/S'
}

Install-ChocolateyPackage @packageArgs
