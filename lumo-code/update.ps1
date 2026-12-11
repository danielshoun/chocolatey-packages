[CmdletBinding(DefaultParameterSetName = 'Update')]
param(
    [Parameter(ParameterSetName = 'Update')]
    [switch]$Force,

    [Parameter(ParameterSetName = 'Update')]
    [Parameter(ParameterSetName = 'Repack')]
    [switch]$Pack,

    [Parameter(ParameterSetName = 'Repack', Mandatory)]
    [switch]$Repack
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$packageDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$nuspecPath = Join-Path $packageDir 'lumo-code.nuspec'
$installScriptPath = Join-Path $packageDir 'tools\chocolateyinstall.ps1'
$releasesUrl = 'https://lumo.protondownload.com/code'
$latestVersionUrl = "$releasesUrl/latest/VERSION"
$assetName = 'lumo-x86_64-pc-windows-msvc.zip'
$expectedSigner = 'Proton AG'

function Get-TextFile {
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )

    return Get-Content -LiteralPath $Path -Raw -Encoding utf8
}

function Write-TextFile {
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$Content
    )

    Set-Content -LiteralPath $Path -Value $Content -Encoding utf8 -NoNewline
}

function Get-RemoteText {
    param(
        [Parameter(Mandatory)]
        [string]$Uri
    )

    $response = Invoke-WebRequest -Uri $Uri -UseBasicParsing
    $content = $response.Content
    if ($content -is [byte[]]) {
        $content = [System.Text.Encoding]::UTF8.GetString($content)
    }

    return ([string]$content).Trim()
}

function Get-LatestVersion {
    param(
        [Parameter(Mandatory)]
        [string]$Uri
    )

    $version = (Get-RemoteText -Uri $Uri).TrimStart('v')
    if ($version -notmatch '^\d+\.\d+\.\d+$') {
        throw "The latest Lumo Code version at $Uri is not a three-part numeric version: '$version'"
    }

    return $version
}

function Get-PublishedChecksum {
    param(
        [Parameter(Mandatory)]
        [string]$Uri,

        [Parameter(Mandatory)]
        [string]$FileName
    )

    $content = Get-RemoteText -Uri $Uri
    $match = [regex]::Match($content, '^(?<hash>[0-9a-fA-F]{64})\s+\*?(?<name>\S+)$')
    if (-not $match.Success) {
        throw "The Lumo Code checksum file at $Uri is not in the expected '<sha256>  <file>' format: '$content'"
    }

    if ($match.Groups['name'].Value -ne $FileName) {
        throw "The Lumo Code checksum file at $Uri is for '$($match.Groups['name'].Value)', not '$FileName'."
    }

    return $match.Groups['hash'].Value.ToLowerInvariant()
}

function Assert-ProtonSignature {
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$Signer
    )

    if (-not (Get-Command Get-AuthenticodeSignature -ErrorAction SilentlyContinue)) {
        throw 'Get-AuthenticodeSignature is not available, so the Lumo Code executable''s signature could not be checked. Run this script on Windows.'
    }

    $signature = Get-AuthenticodeSignature -LiteralPath $Path
    if ($signature.Status -ne 'Valid') {
        throw "The Lumo Code executable's Authenticode signature is not valid: $($signature.Status) ($($signature.StatusMessage))"
    }

    $subject = [string]$signature.SignerCertificate.Subject
    if ($subject -notmatch "(^|,\s*)(CN|O)=$([regex]::Escape($Signer))(,|$)") {
        throw "The Lumo Code executable is signed by '$subject', not '$Signer'."
    }
}

function Get-CurrentPackageVersion {
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )

    $nuspec = [xml](Get-TextFile -Path $Path)
    return [string]$nuspec.package.metadata.version
}

function Split-PackageVersion {
    param(
        [Parameter(Mandatory)]
        [string]$Version
    )

    $match = [regex]::Match($Version, '^(?<base>\d+\.\d+\.\d+)(?:\.(?<fix>\d{8}))?$')
    if ($match.Success) {
        return [pscustomobject]@{
            BaseVersion = $match.Groups['base'].Value
            FixVersion = $match.Groups['fix'].Value
        }
    }

    return [pscustomobject]@{
        BaseVersion = $Version
        FixVersion = $null
    }
}

function Get-ChocolateyFixVersion {
    param(
        [Parameter(Mandatory)]
        [string]$Version,

        [datetime]$Date = (Get-Date)
    )

    $versionInfo = Split-PackageVersion -Version $Version
    if ($versionInfo.BaseVersion -notmatch '^\d+\.\d+\.\d+$') {
        throw "Chocolatey fix version notation requires a three-part numeric version. '$($versionInfo.BaseVersion)' is not supported."
    }

    $fixDate = $Date.ToString('yyyyMMdd', [System.Globalization.CultureInfo]::InvariantCulture)
    return "$($versionInfo.BaseVersion).$fixDate"
}

function Update-NuspecVersion {
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$Version
    )

    $content = Get-TextFile -Path $Path
    $pattern = '(?s)(<version>)([^<]+)(</version>)'
    if ($content -notmatch $pattern) {
        throw "Failed to locate <version> in $Path."
    }

    $updated = $content -replace $pattern, "`${1}$Version`${3}"

    if ($updated -ne $content) {
        Write-TextFile -Path $Path -Content $updated
    }
}

function Update-InstallScript {
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$Url64,

        [Parameter(Mandatory)]
        [string]$Checksum64
    )

    $content = Get-TextFile -Path $Path
    $urlPattern = '(?m)(^\$url64\s*=\s*)''[^'']+'''
    $checksumPattern = '(?m)(^\s*checksum64\s*=\s*)''[^'']+'''

    if ($content -notmatch $urlPattern) {
        throw "Failed to locate `$url64 in $Path."
    }

    if ($content -notmatch $checksumPattern) {
        throw "Failed to locate checksum64 in $Path."
    }

    $updated = $content `
        -replace $urlPattern, "`$1'$Url64'" `
        -replace $checksumPattern, "`$1'$Checksum64'"

    if ($updated -ne $content) {
        Write-TextFile -Path $Path -Content $updated
    }
}

function Invoke-ChocolateyPack {
    param(
        [Parameter(Mandatory)]
        [string]$NuspecPath,

        [Parameter(Mandatory)]
        [string]$OutputDirectory
    )

    $choco = Get-Command choco -ErrorAction SilentlyContinue
    if (-not $choco) {
        throw 'Chocolatey CLI was not found in PATH, so the package could not be packed.'
    }

    & $choco.Source pack $NuspecPath --outputdirectory $OutputDirectory
}

if (-not (Test-Path -LiteralPath $nuspecPath)) {
    throw "Could not find nuspec file at $nuspecPath."
}

if (-not (Test-Path -LiteralPath $installScriptPath)) {
    throw "Could not find install script at $installScriptPath."
}

if ($Repack) {
    $currentVersion = Get-CurrentPackageVersion -Path $nuspecPath
    Write-Host "Repacking Lumo Code package at current version $currentVersion."

    if ($Pack) {
        Invoke-ChocolateyPack -NuspecPath $nuspecPath -OutputDirectory $packageDir
    }

    return
}

$latestVersion = Get-LatestVersion -Uri $latestVersionUrl
$currentVersion = Get-CurrentPackageVersion -Path $nuspecPath
$currentVersionInfo = Split-PackageVersion -Version $currentVersion

if (-not $Force -and $currentVersionInfo.BaseVersion -eq $latestVersion) {
    Write-Host "Lumo Code is already up to date at version $currentVersion."
    return
}

$installerUrl = "$releasesUrl/$latestVersion/$assetName"
$expectedChecksum64 = Get-PublishedChecksum -Uri "$installerUrl.sha256" -FileName $assetName

$packageVersion = $latestVersion
if ($Force -and $currentVersionInfo.BaseVersion -eq $latestVersion) {
    $packageVersion = Get-ChocolateyFixVersion -Version $latestVersion
}

$tempDir = Join-Path ([System.IO.Path]::GetTempPath()) ("lumo-code-choco-update-" + [System.Guid]::NewGuid().ToString('N'))
$downloadPath = Join-Path $tempDir $assetName
$extractDir = Join-Path $tempDir 'extracted'

try {
    New-Item -Path $tempDir -ItemType Directory | Out-Null
    Invoke-WebRequest -Uri $installerUrl -OutFile $downloadPath -UseBasicParsing

    $checksum64 = (Get-FileHash -LiteralPath $downloadPath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($checksum64 -ne $expectedChecksum64) {
        throw "The downloaded Lumo Code archive's SHA256 checksum '$checksum64' does not match the published '$expectedChecksum64'."
    }

    Expand-Archive -LiteralPath $downloadPath -DestinationPath $extractDir
    $lumoExePath = Join-Path $extractDir 'lumo.exe'
    if (-not (Test-Path -LiteralPath $lumoExePath)) {
        throw "The Lumo Code archive at $installerUrl has no lumo.exe."
    }

    Assert-ProtonSignature -Path $lumoExePath -Signer $expectedSigner

    Update-NuspecVersion -Path $nuspecPath -Version $packageVersion
    Update-InstallScript -Path $installScriptPath -Url64 $installerUrl -Checksum64 $checksum64

    Write-Host "Updated Lumo Code package files to version $packageVersion."
    Write-Host "URL: $installerUrl"
    Write-Host "SHA256: $checksum64"

    if ($Pack) {
        Invoke-ChocolateyPack -NuspecPath $nuspecPath -OutputDirectory $packageDir
    }
}
finally {
    if (Test-Path -LiteralPath $tempDir) {
        Remove-Item -LiteralPath $tempDir -Recurse -Force
    }
}
