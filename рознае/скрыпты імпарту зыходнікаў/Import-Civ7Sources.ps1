#requires -Version 5.1
<#
.SYNOPSIS
Imports original English and Russian Civilization VII text into versioned snapshots.
.EXAMPLE
& '.\рознае\скрыпты імпарту зыходнікаў\Import-Civ7Sources.ps1'
.EXAMPLE
& '.\рознае\скрыпты імпарту зыходнікаў\Import-Civ7Sources.ps1' -VerifyOnly
#>
[CmdletBinding()]
param(
    [string]$GamePath = "C:\Program Files (x86)\Steam\steamapps\common\Sid Meier's Civilization VII",
    [string]$DestinationRoot,
    [switch]$VerifyOnly,
    [switch]$ListOnly
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if ($VerifyOnly -and $ListOnly) { throw 'Choose VerifyOnly or ListOnly.' }
$projectRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
if (-not $DestinationRoot) {
    # Unicode escapes keep this script executable in Windows PowerShell 5.1 without a BOM.
    $translation = -join (0x43f,0x435,0x440,0x430,0x43a,0x43b,0x430,0x434,0x20,0x433,0x443,0x43b,0x44c,0x43d,0x456 | ForEach-Object { [char]$_ })
    $sources = -join (0x437,0x44b,0x445,0x43e,0x434,0x43d,0x456,0x43a,0x456 | ForEach-Object { [char]$_ })
    $DestinationRoot = Join-Path (Join-Path $projectRoot $translation) $sources
}
$gameRoot = (Resolve-Path -LiteralPath $GamePath).ProviderPath.TrimEnd('\', '/')
$destination = [IO.Path]::GetFullPath($DestinationRoot).TrimEnd('\', '/')
if ($destination -eq $gameRoot -or $destination.StartsWith($gameRoot + '\', [StringComparison]::OrdinalIgnoreCase) -or
    $gameRoot.StartsWith($destination + '\', [StringComparison]::OrdinalIgnoreCase)) {
    throw 'The output directory and the game installation must be separate.'
}
foreach ($required in @('Base', 'DLC')) {
    if (-not (Test-Path -LiteralPath (Join-Path $gameRoot $required) -PathType Container)) {
        throw "Missing game directory: $required"
    }
}

function Get-Sha256([string]$Path) {
    $stream = [IO.File]::OpenRead($Path)
    $algorithm = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($algorithm.ComputeHash($stream))).Replace('-', '').ToLowerInvariant() }
    finally { $stream.Dispose(); $algorithm.Dispose() }
}

function Get-VersionEvidence {
    $executable = Join-Path $gameRoot 'Base\Binaries\Win64\Civ7_Win64_DX12_FinalRelease.exe'
    $fileVersion = $null
    $productVersion = $null
    $gameVersion = $null
    if (Test-Path -LiteralPath $executable) {
        $info = [Diagnostics.FileVersionInfo]::GetVersionInfo($executable)
        $fileVersion = $info.FileVersion
        $productVersion = $info.ProductVersion
        $gameVersion = '{0}.{1}.{2}.{3}' -f $info.FileMajorPart, $info.FileMinorPart, $info.FileBuildPart, $info.FilePrivatePart
    }
    $steamApps = Split-Path (Split-Path $gameRoot -Parent) -Parent
    $acfPath = Join-Path $steamApps 'appmanifest_1295660.acf'
    $steam = [ordered]@{ app_id = '1295660'; manifest_path = $acfPath; build_id = $null; last_updated_utc = $null; depots = @() }
    if (Test-Path -LiteralPath $acfPath) {
        $acf = [IO.File]::ReadAllText($acfPath)
        if ($acf -notmatch '"appid"\s*"1295660"') { throw 'Unexpected Steam App ID.' }
        if ($acf -match '"buildid"\s*"(\d+)"') { $steam.build_id = $Matches[1] }
        if ($acf -match '"LastUpdated"\s*"(\d+)"') {
            $steam.last_updated_utc = ([DateTimeOffset]::FromUnixTimeSeconds([long]$Matches[1])).ToString('o')
        }
        $depotMatches = [regex]::Matches($acf, '"(?<id>\d+)"\s*\{\s*"manifest"\s*"(?<manifest>\d+)"\s*"size"\s*"(?<size>\d+)"\s*\}')
        $steam.depots = @($depotMatches | ForEach-Object {
            [ordered]@{ id = $_.Groups['id'].Value; manifest = $_.Groups['manifest'].Value; size = $_.Groups['size'].Value }
        })
    }
    if (-not $gameVersion -and -not $steam.build_id) { throw 'Cannot identify the version from the executable or Steam manifest.' }
    return [ordered]@{
        game_version = $gameVersion; file_version = $fileVersion; product_version = $productVersion
        executable = $executable; steam = $steam
    }
}

$version = Get-VersionEvidence
$versionKey = $version | ConvertTo-Json -Depth 10 -Compress
$snapshotName = if ($version.game_version) { 'v' + $version.game_version } else { 'version-unknown' }
if ($version.steam.build_id) { $snapshotName += '-steam-' + $version.steam.build_id }
$snapshot = Join-Path $destination $snapshotName
Write-Host "Version: $snapshotName"
Write-Host 'Discovering English and Russian XML and VTT files...'

$plan = [Collections.Generic.List[object]]::new()
$xmlCount = 0
foreach ($section in @('Base', 'DLC')) {
    $sectionRoot = Join-Path $gameRoot $section
    foreach ($path in [IO.Directory]::EnumerateFiles($sectionRoot, '*', [IO.SearchOption]::AllDirectories)) {
        $extension = [IO.Path]::GetExtension($path).ToLowerInvariant()
        if ($extension -notin @('.xml', '.vtt')) { continue }
        $relative = $path.Substring($gameRoot.Length + 1).Replace('\', '/')
        $languages = [Collections.Generic.List[string]]::new()
        $reason = $null
        if ($extension -eq '.xml') {
            $xmlCount++
            if ($xmlCount % 500 -eq 0) { Write-Host "XML examined: $xmlCount" }
            $content = [IO.File]::ReadAllText($path)
            # Inspect content as well as paths: EnglishText also occurs outside en_us,
            # and startup messages use String/@lang rather than LocalizedText.
            $inEnglishDirectory = $relative -match '(?i)(^|/)en[_-]us/'
            $inRussianDirectory = $relative -match '(?i)(^|/)ru[_-]ru/|/ru_RU[^/]*\.xml$'
            if (-not ($inEnglishDirectory -or $inRussianDirectory -or
                $content -match '<EnglishText\b|(?:Language|lang)\s*=\s*["''](?:en_US|ru_RU)["'']')) { continue }
            $doc = [Xml.XmlDocument]::new()
            $doc.XmlResolver = $null
            try { $doc.LoadXml($content) } catch { throw "Invalid localization XML: $relative : $_" }
            if ($inEnglishDirectory -or $doc.SelectSingleNode("//EnglishText | //*[@Language='en_US' or @lang='en_US']")) { $languages.Add('en_US') }
            if ($inRussianDirectory -or $doc.SelectSingleNode("//*[@Language='ru_RU' or @lang='ru_RU']")) { $languages.Add('ru_RU') }
            $reason = 'xml-language-table-attribute-or-directory'
        } else {
            if ($relative -match '(?i)(^|/)ru[_-]ru/') { $languages.Add('ru_RU'); $reason = 'russian-subtitles' }
            elseif ($relative -match '(?i)(^|/)en[_-]us/') { $languages.Add('en_US'); $reason = 'english-subtitles-directory' }
            elseif ($relative -notmatch '(?i)/l10n/' -and
                ($relative -match '(?i)/text/subtit(?:les|iles)/' -or $relative -eq 'Base/modules/base-standard/movies/intro.vtt')) {
                $languages.Add('en_US'); $reason = 'default-english-subtitles'
            }
        }
        if ($languages.Count -eq 0) { continue }
        $plan.Add([pscustomobject][ordered]@{
            path = $relative; languages = @($languages.ToArray()); format = $extension.Substring(1)
            bytes = ([IO.FileInfo]$path).Length; sha256 = Get-Sha256 $path; selection = $reason
        })
    }
}
$files = @($plan | Sort-Object path)
foreach ($language in @('en_US', 'ru_RU')) {
    if (@($files | Where-Object { $_.languages -contains $language }).Count -eq 0) { throw "No files found for $language." }
}
$stats = [ordered]@{
    files = $files.Count
    xml = @($files | Where-Object format -eq 'xml').Count
    vtt = @($files | Where-Object format -eq 'vtt').Count
    en_US = @($files | Where-Object { $_.languages -contains 'en_US' }).Count
    ru_RU = @($files | Where-Object { $_.languages -contains 'ru_RU' }).Count
    bytes = [long](($files | Measure-Object bytes -Sum).Sum)
}
Write-Host ($stats | ConvertTo-Json -Compress)
if ($ListOnly) { return }

# Existing snapshots are immutable. Re-running verifies source coverage and all bytes.
if (Test-Path -LiteralPath $snapshot) {
    $manifestPath = Join-Path $snapshot 'manifest.json'
    if (-not (Test-Path -LiteralPath $manifestPath)) { throw "Incomplete snapshot: $snapshot" }
    $previous = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($previous.schema_version -ne 1 -or $previous.files.Count -ne $files.Count) { throw 'Snapshot inventory differs from the installation. Keep the existing snapshot and inspect the change.' }
    if ($previous.version.game_version -ne $version.game_version -or
        $previous.version.file_version -ne $version.file_version -or
        $previous.version.product_version -ne $version.product_version -or
        $previous.version.steam.build_id -ne $version.steam.build_id -or
        (($previous.version.steam.depots | ConvertTo-Json -Depth 5 -Compress) -ne ($version.steam.depots | ConvertTo-Json -Depth 5 -Compress))) {
        throw 'Version evidence differs from the existing snapshot.'
    }
    $byPath = @{}
    foreach ($record in $previous.files) {
        if ($byPath.ContainsKey($record.path)) { throw 'Duplicate path in snapshot manifest.' }
        $byPath[$record.path] = $record
    }
    foreach ($file in $files) {
        if (-not $byPath.ContainsKey($file.path) -or $byPath[$file.path].sha256 -ne $file.sha256) { throw "Installation differs: $($file.path)" }
        $copy = Join-Path (Join-Path $snapshot 'originals') $file.path
        if (-not (Test-Path -LiteralPath $copy -PathType Leaf) -or (Get-Sha256 $copy) -ne $file.sha256) { throw "Snapshot missing or changed: $($file.path)" }
    }
    $copiedCount = @([IO.Directory]::EnumerateFiles((Join-Path $snapshot 'originals'), '*', [IO.SearchOption]::AllDirectories)).Count
    if ($copiedCount -ne $files.Count) { throw 'Unexpected extra files in snapshot originals.' }
    Write-Host "Verified $($files.Count) files against manifest and installation: $snapshot"
    return
}
if ($VerifyOnly) { throw "No snapshot for this version: $snapshot" }

[IO.Directory]::CreateDirectory($destination) | Out-Null
$staging = Join-Path $destination ('.import-' + [Guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($staging) | Out-Null
try {
    foreach ($file in $files) {
        $source = Join-Path $gameRoot $file.path
        $target = Join-Path (Join-Path $staging 'originals') $file.path
        [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target)) | Out-Null
        [IO.File]::Copy($source, $target, $false)
        if ((Get-Sha256 $target) -ne $file.sha256 -or (Get-Sha256 $source) -ne $file.sha256) { throw "File changed during import: $($file.path)" }
    }
    if (((Get-VersionEvidence) | ConvertTo-Json -Depth 10 -Compress) -ne $versionKey) { throw 'The game was updated during import. Retry after Steam finishes.' }
    $utc = [DateTimeOffset]::UtcNow
    $dlcDirectories = @(Get-ChildItem -LiteralPath (Join-Path $gameRoot 'DLC') -Directory | Sort-Object Name | ForEach-Object { $_.Name })
    $manifest = [ordered]@{
        schema_version = 1; imported_at_utc = $utc.ToString('o'); source_root = $gameRoot
        version = $version; dlc_directories = $dlcDirectories; statistics = $stats
        scope = 'Original English and Russian XML text and VTT subtitles from Base and DLC; multilingual XML is preserved intact.'
        importer_sha256 = Get-Sha256 $PSCommandPath
        files = $files
    }
    $utf8 = [Text.UTF8Encoding]::new($false)
    [IO.File]::WriteAllText((Join-Path $staging 'manifest.json'), ($manifest | ConvertTo-Json -Depth 12), $utf8)
    $versionFileName = (-join (0x432,0x44d,0x440,0x441,0x456,0x44f | ForEach-Object { [char]$_ })) + '.txt'
    $versionLines = @(
        "Civilization VII: $($version.game_version)", "File version: $($version.file_version)",
        "Product version: $($version.product_version)", "Steam App ID: 1295660", "Steam Build ID: $($version.steam.build_id)",
        "Steam last updated (UTC): $($version.steam.last_updated_utc)", "Import time (UTC): $($utc.ToString('o'))",
        "Game directory: $gameRoot", "Files: $($stats.files); XML: $($stats.xml); VTT: $($stats.vtt)",
        "English: $($stats.en_US); Russian: $($stats.ru_RU); multilingual files count in both.",
        'Depot manifests:'
    )
    $versionLines += @($version.steam.depots | ForEach-Object { "  $($_.id): $($_.manifest)" })
    $versionLines += 'DLC directories present (not an ownership or activation claim):'
    $versionLines += @($dlcDirectories | ForEach-Object { "  $_" })
    [IO.File]::WriteAllLines((Join-Path $staging $versionFileName), [string[]]$versionLines, $utf8)
    [IO.Directory]::Move($staging, $snapshot)
    Write-Host "Imported and SHA-256 verified: $snapshot"
} catch {
    Write-Warning "Incomplete import retained for inspection: $staging"
    throw
}
