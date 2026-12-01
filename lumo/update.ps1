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
$nuspecPath = Join-Path $packageDir 'lumo.nuspec'
$installScriptPath = Join-Path $packageDir 'tools\chocolateyinstall.ps1'
$versionManifestUrl = 'https://proton.me/download/lumo/desktop/windows/v1/version.json'
$releaseCategory = 'Stable'
$installerIdentifier = 'exe'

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

function Get-VersionManifest {
    param(
        [Parameter(Mandatory)]
        [string]$Uri
    )

    $response = Invoke-WebRequest -Uri $Uri -UseBasicParsing
    $content = $response.Content
    if ($content -is [byte[]]) {
        $content = [System.Text.Encoding]::UTF8.GetString($content)
    }

    return $content | ConvertFrom-Json
}

function Get-LatestRelease {
    param(
        [Parameter(Mandatory)]
        [object]$Manifest,

        [Parameter(Mandatory)]
        [string]$Category
    )

    $releases = @($Manifest.Releases | Where-Object { $_.CategoryName -eq $Category })
    if ($releases.Count -eq 0) {
        throw "The Lumo version manifest has no '$Category' release."
    }

    return $releases | Sort-Object -Property { [version]$_.Version } -Descending | Select-Object -First 1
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

if (-not (Test-Path -LiteralPath $nuspecPath)) {
    throw "Could not find nuspec file at $nuspecPath."
}

if (-not (Test-Path -LiteralPath $installScriptPath)) {
    throw "Could not find install script at $installScriptPath."
}

if ($Repack) {
    $currentVersion = Get-CurrentPackageVersion -Path $nuspecPath
    Write-Host "Repacking Lumo package at current version $currentVersion."

    if ($Pack) {
        $choco = Get-Command choco -ErrorAction SilentlyContinue
        if (-not $choco) {
            throw 'Chocolatey CLI was not found in PATH, so the package could not be packed.'
        }

        & $choco.Source pack $nuspecPath --outputdirectory $packageDir
    }

    return
}

$manifest = Get-VersionManifest -Uri $versionManifestUrl
$release = Get-LatestRelease -Manifest $manifest -Category $releaseCategory
$currentVersion = Get-CurrentPackageVersion -Path $nuspecPath
$latestVersion = [string]$release.Version

$currentVersionInfo = Split-PackageVersion -Version $currentVersion

$installer = @($release.File | Where-Object { $_.Identifier -eq $installerIdentifier }) | Select-Object -First 1

if (-not $installer) {
    throw "Could not find the Windows installer in the latest Lumo $releaseCategory release."
}

$installerUrl = [string]$installer.Url
$expectedChecksum64 = ([string]$installer.Sha512CheckSum).ToLowerInvariant()

if ($installerUrl -notmatch '^https://') {
    throw "The Lumo installer URL is not HTTPS: $installerUrl"
}

if ($installerUrl -notmatch "/$([regex]::Escape($latestVersion))/") {
    throw "Release version '$latestVersion' does not appear in the installer URL: $installerUrl"
}

if ($expectedChecksum64 -notmatch '^[0-9a-f]{128}$') {
    throw "The Lumo version manifest has an invalid SHA512 checksum: '$expectedChecksum64'"
}

if (-not $Force -and $currentVersionInfo.BaseVersion -eq $latestVersion) {
    Write-Host "Lumo is already up to date at version $currentVersion."
    return
}

$packageVersion = $latestVersion
if ($Force -and $currentVersionInfo.BaseVersion -eq $latestVersion) {
    $packageVersion = Get-ChocolateyFixVersion -Version $latestVersion
}

$tempDir = Join-Path ([System.IO.Path]::GetTempPath()) ("lumo-choco-update-" + [System.Guid]::NewGuid().ToString('N'))
$downloadPath = Join-Path $tempDir ([System.IO.Path]::GetFileName(([uri]$installerUrl).LocalPath))

try {
    New-Item -Path $tempDir -ItemType Directory | Out-Null
    Invoke-WebRequest -Uri $installerUrl -OutFile $downloadPath -UseBasicParsing

    $checksum64 = (Get-FileHash -LiteralPath $downloadPath -Algorithm SHA512).Hash.ToLowerInvariant()
    if ($checksum64 -ne $expectedChecksum64) {
        throw "The downloaded Lumo installer's SHA512 checksum '$checksum64' does not match the manifest's '$expectedChecksum64'."
    }

    Update-NuspecVersion -Path $nuspecPath -Version $packageVersion
    Update-InstallScript -Path $installScriptPath -Url64 $installerUrl -Checksum64 $checksum64

    Write-Host "Updated Lumo package files to version $packageVersion."
    Write-Host "URL: $installerUrl"
    Write-Host "SHA512: $checksum64"

    if ($Pack) {
        $choco = Get-Command choco -ErrorAction SilentlyContinue
        if (-not $choco) {
            throw 'Chocolatey CLI was not found in PATH, so the package could not be packed.'
        }

        & $choco.Source pack $nuspecPath --outputdirectory $packageDir
    }
}
finally {
    if (Test-Path -LiteralPath $tempDir) {
        Remove-Item -LiteralPath $tempDir -Recurse -Force
    }
}
