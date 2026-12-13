---
name: civ7-import-sources
description: Import versioned English and Russian Civilization VII text sources into the civ-7-by-lang translation project after installation or a game update.
---

Import the game's original text files using the maintained PowerShell script, rather than reconstructing selection rules or rewriting XML.

Project: `C:\Users\khorn\OneDrive\Рабочий стол\civ-7-by-lang`. If the project moved, locate `рознае/скрыпты імпарту зыходнікаў/Import-Civ7Sources.ps1` in the current workspace.

Read `рознае/скрыпты імпарту зыходнікаў/README.md` for parameters and output semantics. Run the script from the project root. Its default game directory is `C:\Program Files (x86)\Steam\steamapps\common\Sid Meier's Civilization VII`; use `-GamePath` for another installation. No Python or external dependencies are required.

Preserve separate version snapshots under `пераклад гульні/зыходнікі`. Every import must record the available executable version, Steam Build ID, depot manifest identifiers, UTC import time, DLC directories and SHA-256 file inventory. Missing evidence must stay unknown rather than being inferred from release dates or the latest online release. Directory presence does not establish DLC ownership or activation.

The source selection includes EnglishText outside en_us, Russian l10n XML, multilingual ModuleText and startup messages, and English/Russian VTT including the original misspelling subtitiles. Keep multilingual originals intact. Keep translations outside originals. Do not modify the game installation.

After import, run the same script with `-VerifyOnly`. Report version, Steam Build ID, snapshot location and file counts. If files change during import or an existing snapshot differs, investigate the reported paths; retain the existing snapshot and do not silently overwrite it. Steam should finish updating before retrying. An intentionally modified installation with the same version can use a separate DestinationRoot.

Project translation policy: use Belarusian classical orthography (be-tarask), preserve uppercase and lowercase letters according to the English source, and consult the glossaries in `слоўнікі/` at the project root. For translation or glossary edits, follow [civ7-translate](../civ7-translate/SKILL.md). Import keeps original source files intact.
