#requires -Version 5.1
# Integration checks use a synthetic installation, never the actual game.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$importer = Join-Path $PSScriptRoot 'Import-Civ7Sources.ps1'
$tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\', '/')
$testRoot = Join-Path $tempRoot ('civ7-import-test-' + [Guid]::NewGuid().ToString('N'))
$game = Join-Path $testRoot 'steamapps\common\CivilizationVII'
$output = Join-Path $testRoot 'snapshots'
$utf8 = [Text.UTF8Encoding]::new($false)
function Write-Fixture([string]$Relative, [string]$Text) {
    $path = Join-Path $game $Relative
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path)) | Out-Null
    [IO.File]::WriteAllText($path, $Text, $utf8)
}
function Run-Importer([string[]]$Extra = @(), [bool]$ExpectSuccess = $true) {
    $savedPreference = $ErrorActionPreference
    try {
        # Windows PowerShell wraps native stderr as ErrorRecord, including expected failures.
        $ErrorActionPreference = 'Continue'
        $lines = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $importer -GamePath $game -DestinationRoot $output @Extra 2>&1
    } finally { $ErrorActionPreference = $savedPreference }
    if (($LASTEXITCODE -eq 0) -ne $ExpectSuccess) { throw "Unexpected importer result: $lines" }
}
try {
    Write-Fixture 'Base/modules/core/text/plain.xml' '<Database><EnglishText><Row Tag="LOC_TEST"><Text>{1} [B]text[/B] &amp; more</Text></Row></EnglishText></Database>'
    Write-Fixture 'DLC/test/l10n/ru_RU_Text.xml' '<Database><LocalizedText><Replace Tag="LOC_TEST" Language="ru_RU"><Text>Russian</Text></Replace></LocalizedText></Database>'
    Write-Fixture 'DLC/test/l10n/mixed.xml' '<Database><LocalizedText><Row Tag="LOC_SHARED" Language="en_US"><Text>English</Text></Row><Row Tag="LOC_SHARED" Language="ru_RU"><Text>Russian</Text></Row><Row Language="de_DE"><Text>German preserved</Text></Row></LocalizedText></Database>'
    Write-Fixture 'Base/Assets/Text/StartupErrorMessages.xml' '<StartupErrorMessages><Entry id="START"><String lang="en_US">English</String><String lang="ru_RU">Russian</String></Entry></StartupErrorMessages>'
    Write-Fixture 'Base/Assets/Text/en_US/empty.xml' '<Database/>'
    Write-Fixture 'DLC/test/l10n/de_DE_Text.xml' '<Database><LocalizedText><Row Language="de_DE"><Text>Excluded</Text></Row></LocalizedText></Database>'
    $vtt = "WEBVTT`r`n`r`n00:00:01.000 --> 00:00:02.000`r`nText`r`n"
    Write-Fixture 'DLC/test/text/subtitles/default.vtt' $vtt
    Write-Fixture 'DLC/test/text/subtitiles/typo.vtt' $vtt
    Write-Fixture 'DLC/test/text/en_us/subtitles/explicit.vtt' $vtt
    Write-Fixture 'DLC/test/l10n/ru_RU/default.vtt' $vtt
    Write-Fixture 'DLC/test/l10n/de_DE/default.vtt' $vtt
    Write-Fixture 'Base/modules/base-standard/movies/intro.vtt' $vtt
    $acf = Join-Path $testRoot 'steamapps/appmanifest_1295660.acf'
    [IO.File]::WriteAllText($acf, '"AppState" { "appid" "1295660" "buildid" "123" "LastUpdated" "1700000000" "InstalledDepots" { "1295661" { "manifest" "999" "size" "10" } } }', $utf8)
    Run-Importer -Extra @('-ListOnly')
    if (Test-Path -LiteralPath $output) { throw 'ListOnly wrote files.' }
    Run-Importer
    $snapshot = Join-Path $output 'version-unknown-steam-123'
    $manifestPath = Join-Path $snapshot 'manifest.json'
    $manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($manifest.statistics.files -ne 10 -or $manifest.statistics.xml -ne 5 -or $manifest.statistics.vtt -ne 5) { throw 'Incomplete or overbroad source selection.' }
    if ($manifest.version.steam.depots[0].manifest -ne '999') { throw 'Depot version was not captured.' }
    $mixed = Join-Path $snapshot 'originals/DLC/test/l10n/mixed.xml'
    if ([IO.File]::ReadAllText($mixed) -notmatch 'German preserved') { throw 'Multilingual original was filtered.' }
    $before = [IO.File]::ReadAllText($manifestPath)
    Run-Importer
    Run-Importer -Extra @('-VerifyOnly')
    if ([IO.File]::ReadAllText($manifestPath) -cne $before) { throw 'Repeat import modified the snapshot.' }
    [IO.File]::AppendAllText($mixed, 'changed')
    Run-Importer -Extra @('-VerifyOnly') -ExpectSuccess $false
    [IO.File]::Copy((Join-Path $game 'DLC/test/l10n/mixed.xml'), $mixed, $true)
    Write-Fixture 'DLC/test/text/added.xml' '<Database><EnglishText><Row Tag="LOC_NEW"><Text>New</Text></Row></EnglishText></Database>'
    Run-Importer -Extra @('-VerifyOnly') -ExpectSuccess $false
    Remove-Item -LiteralPath (Join-Path $game 'DLC/test/text/added.xml')
    [IO.File]::WriteAllText($acf, '"AppState" { "appid" "1295660" "buildid" "124" }', $utf8)
    Run-Importer -Extra @('-VerifyOnly') -ExpectSuccess $false
    Run-Importer
    if (-not (Test-Path -LiteralPath $manifestPath) -or -not (Test-Path -LiteralPath (Join-Path $output 'version-unknown-steam-124/manifest.json'))) { throw 'Version snapshots were not preserved.' }
    Write-Host 'PASS: selection, byte preservation, version evidence, read-only modes, repeat import, corruption detection, coverage, version isolation.'
} finally {
    $resolvedTest = [IO.Path]::GetFullPath($testRoot)
    if (-not $resolvedTest.StartsWith($tempRoot + '\', [StringComparison]::OrdinalIgnoreCase) -or
        [IO.Path]::GetFileName($resolvedTest) -notlike 'civ7-import-test-*') { throw 'Unsafe test cleanup path.' }
    if (Test-Path -LiteralPath $resolvedTest) { Remove-Item -LiteralPath $resolvedTest -Recurse -Force }
}
