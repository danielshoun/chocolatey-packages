$ErrorActionPreference = 'Stop'
$url64 = 'https://lumo.protondownload.com/windows/0.5.11/Lumo-0.5.11-setup.exe'

$packageArgs = @{
  packageName    = $env:ChocolateyPackageName
  fileType       = 'exe'
  url64          = $url64
  softwareName   = 'Lumo'
  checksum64     = '614b2e5ec6aed178950ff0525f7785bb6d6ad3c35d99ae1e67d09bb562e13081d6dcd1b57ec994829632b1c7234631444297060e2076d40600304a3600cd861b'
  checksumType64 = 'sha512'
  silentArgs     = '/S'
}

Install-ChocolateyPackage @packageArgs
