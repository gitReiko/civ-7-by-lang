param(
    [string]$ProjectRoot = (Join-Path $PSScriptRoot '..\..')
)

$ErrorActionPreference = 'Stop'
$ProjectRoot = (Resolve-Path -LiteralPath $ProjectRoot).Path
$sourceRoot = Join-Path $ProjectRoot 'пераклад гульні\зыходнікі\originals'
$glossaryRoot = Join-Path $ProjectRoot 'слоўнікі'
$sourceByTag = @{}
$labelsByFile = @{}
$englishRowCount = 0
$xmlCount = 0
$vttCount = 0
$techCivicNames = @{
    'Government' = $true; 'Celebration' = $true
    'Great Work' = $true; 'Great Works' = $true
    'Codex' = $true; 'Codices' = $true; 'Relic' = $true; 'Artifact' = $true
    'Memento' = $true; 'Mementos' = $true
}
$techCivicEntries = @{}

# These are terminology catalogues, not dialogue or narrative title collections.
$catalogues = @(
    'CultureText.xml', 'TechnologiesText.xml', 'ResourcesText.xml',
    'TerrainText.xml', 'UnitText.xml', 'ConstructibleText.xml',
    'ProjectsText.xml', 'ReligionText.xml', 'LeaderText.xml',
    'GreatPeopleText.xml', 'UnitPromotionsText.xml', 'MementoText.xml',
    'GreatWorksText.xml', 'IndependentsText.xml', 'ConfigText.xml',
    'AdvancedOptionText.xml', 'MapText.xml'
)
foreach ($file in $catalogues) { $labelsByFile[$file] = @{} }

foreach ($file in Get-ChildItem -LiteralPath $sourceRoot -Recurse -Filter '*.xml') {
    $xmlCount++
    [xml]$xml = Get-Content -LiteralPath $file.FullName -Encoding UTF8 -Raw
    foreach ($row in $xml.SelectNodes('//EnglishText/Row')) {
        if (-not $row.Text) { continue }
        $englishRowCount++
        $tag = [string]$row.Tag
        $text = [string]$row.Text
        if (($tag -match '^LOC_(TECH|TREE_TECHS|CIVIC|NODE_CIVIC|TREE_CIVICS|INNOVATION)_.+_NAME$' -or
             $tag -match '^LOC_(AQ|EX|MO)_FUTURE_CIVIC_NAME$' -or
             $tag -match '^LOC_(TRADITION|GOVERNMENT|GREAT_?WORK)_.+_(NAME|TITLE)$' -or
             ($file.Name -eq 'MementoText.xml' -and $tag -match '(_NAME|_TITLE)$' -and
              $text -notmatch '^Unlock at ')) -and $text -notmatch '[{}]') {
            $techCivicNames[$text.Trim()] = $true
        }
        if (-not $sourceByTag.ContainsKey($tag)) {
            $sourceByTag[$tag] = [Collections.Generic.List[string]]::new()
        }
        $sourceByTag[$tag].Add($text)
        if ($labelsByFile.ContainsKey($file.Name) -and
            $tag -match '(_NAME|_TITLE)$' -and
            $text.Length -lt 100 -and $text -notmatch '[{}]' -and
            $text -notmatch '^Unlock at ') {
            $labelsByFile[$file.Name][$text.Trim()] = $true
        }
    }
}
foreach ($file in Get-ChildItem -LiteralPath $sourceRoot -Recurse -Filter '*.vtt') {
    if ($file.FullName -match '[\\/]l10n[\\/]') { continue }
    $vttCount++
    $relative = $file.FullName.Substring($sourceRoot.Length + 1)
    $text = (Get-Content -LiteralPath $file.FullName -Encoding UTF8 |
        Where-Object { $_ -and $_ -ne 'WEBVTT' -and $_ -notmatch '-->' }) -join ' '
    $sourceByTag['VTT:' + $relative] = @($text)
}

$dictionary = @{}
$errors = [Collections.Generic.List[string]]::new()
foreach ($name in @('слоўнік тэрміналогіі.csv', 'слоўнік уласных назваў.csv', 'слоўнік тэхналогіяў і цывікаў.csv', 'слоўнік будынкаў і адзінак.csv')) {
    $path = Join-Path $glossaryRoot $name
    # Throw on invalid UTF-8 rather than silently accepting replacement characters.
    $utf8 = [Text.UTF8Encoding]::new($false, $true)
    [void]$utf8.GetString([IO.File]::ReadAllBytes($path))
    $rows = @(Import-Csv -LiteralPath $path -Encoding UTF8)
    if ($rows.Count -eq 0) { throw "Empty glossary: $name" }
    $columns = @($rows[0].PSObject.Properties.Name)
    if (($columns -join '|') -ne 'ангельская|беларуская|удакладненьні') {
        throw "Unexpected CSV columns: $name"
    }
    foreach ($row in $rows) {
        $en = $row.'ангельская'
        $be = $row.'беларуская'
        $notes = $row.'удакладненьні'
        if (-not $en -or -not $be -or -not $notes) {
            $errors.Add("Empty field: $name / $en")
            continue
        }
        if ($dictionary.ContainsKey($en)) { $errors.Add("Duplicate English entry: $en") }
        $dictionary[$en] = $true
        if (($notes -match '^Прыметнікі цывілізацыяў і супольнасьцяў\.' -or
             $notes -match 'Крыніца: LOC_INDEPENDENT_.*_(MINOR(_[A-Z0-9_]+)?_NAME|ADJECTIVE(_NAME)?)\.$') -and
            $name -ne 'слоўнік уласных назваў.csv') {
            $errors.Add("State name or adjective in another glossary: $en / $name")
        }
        if ($name -eq 'слоўнік тэхналогіяў і цывікаў.csv') {
            $techCivicEntries[$en] = $true
        } elseif ($techCivicNames.ContainsKey($en) -or
                  $notes -match '^Ступеневыя традыцыі\.' -or
                  $notes -match '^Вялікія творы( і археалягічныя знаходкі|: назвы)\.' -or
                  $notes -match '^Памятныя рэчы\.' -or
                  $notes -match 'Крыніца: LOC_(TRADITION|GOVERNMENT|GREAT_?WORK|MEMENTO)_.+_(NAME|TITLE)\.$') {
            $errors.Add("Development/culture term in another glossary: $en / $name")
        }
        if ($be -match '[\u0000-\u001f\u007f\ufffd\u00ad]') {
            $errors.Add("Control or invalid character: $en")
        }
        $letters = $be -replace ' (I|II|III|IV|V)$', '' -replace '^\[WIP\]', ''
        if ($en -ne 'Note G' -and $letters -match '(?=\p{L})[\u0000-\u024f]') {
            $errors.Add("Unexpected Latin letter in Belarusian: $en / $be")
        }
        # Whole-string lowercase and uppercase can be checked without guessing
        # how words correspond across languages. Mixed/title case needs review.
        $visibleEn = [regex]::Replace($en, '\[[^\]]+\]', '')
        $englishLetters = [regex]::Replace($visibleEn, '[^\p{L}]', '')
        if ($englishLetters -and $englishLetters -ceq $englishLetters.ToLowerInvariant() -and
            $be -cne $be.ToLowerInvariant()) {
            $errors.Add("Lowercase source has uppercase translation: $en / $be")
        }
        if ($englishLetters -and $englishLetters -ceq $englishLetters.ToUpperInvariant() -and
            $be -cne $be.ToUpperInvariant()) {
            $errors.Add("Uppercase source has lowercase translation: $en / $be")
        }
        $reference = [regex]::Match($notes, 'Крыніца: (.+)\.$')
        if (-not $reference.Success -or -not $sourceByTag.ContainsKey($reference.Groups[1].Value)) {
            $errors.Add("Missing source reference: $en")
            continue
        }
        $found = $false
        foreach ($text in $sourceByTag[$reference.Groups[1].Value]) {
            $plain = [regex]::Replace($text, '\[[^\]]+\]', '')
            if ($text.IndexOf($en, [StringComparison]::OrdinalIgnoreCase) -ge 0 -or
                $plain.IndexOf($en, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
                $found = $true
                break
            }
        }
        if (-not $found) { $errors.Add("Source does not contain English term: $en") }
    }
    Write-Output "$name : $($rows.Count)"
}

foreach ($label in $techCivicNames.Keys) {
    if (-not $techCivicEntries.ContainsKey($label)) {
        $errors.Add("Missing development/culture term in dedicated glossary: $label")
    }
}
$coverage = foreach ($file in $catalogues) {
    $labels = $labelsByFile[$file]
    $missing = @($labels.Keys | Where-Object { -not $dictionary.ContainsKey($_) } | Sort-Object)
    foreach ($label in $missing) { $errors.Add("Missing catalogue entry: $file / $label") }
    [pscustomobject]@{
        Catalogue = $file
        Covered = $labels.Count - $missing.Count
        Total = $labels.Count
    }
}
$coverage | Format-Table -AutoSize
Write-Output "Sources: $xmlCount XML; $englishRowCount EnglishText rows; $vttCount English VTT."
if ($errors.Count -gt 0) {
    $errors | ForEach-Object { Write-Output "ERROR: $_" }
    throw "Glossary validation failed: $($errors.Count) errors."
}
Write-Output "OK: $($dictionary.Count) entries; no duplicates, empty fields or missing catalogue labels."
