---
name: civ7-verify-sources
description: Verify that the current Civilization VII English and Russian source snapshot matches its manifest and installed game, including version and complete file coverage.
---

Project: `C:\Users\khorn\OneDrive\Рабочий стол\civ-7-by-lang`. If moved, locate `рознае/скрыпты імпарту зыходнікаў/Import-Civ7Sources.ps1` in the current workspace.

Read the adjacent script README and run `Import-Civ7Sources.ps1 -VerifyOnly` from the project root, with GamePath or DestinationRoot only if needed. This mode does not write files. It discovers all applicable sources again, checks executable and Steam version evidence, compares the inventory and SHA-256 against both the manifest and original copies, and rejects unexpected extra files in originals.

Report which version and Steam Build ID were verified and the file count. A missing current-version snapshot means an import is needed; it does not mean an older snapshot is corrupt. A hash mismatch can mean the snapshot was edited, the installation was modified, or Steam is updating; inspect the reported path before deciding. Preserve existing sources and translations. Do not repair a mismatch by copying over an existing snapshot or editing its hashes.

For a historical snapshot whose game version is no longer installed, compare originals with its manifest hashes separately and explicitly state that installed-game coverage was not verified. Do not present a historical manifest-only check as current-version verification.

Project translation policy: use Belarusian classical orthography (be-tarask), preserve uppercase and lowercase letters according to the English source, and consult the glossaries in `слоўнікі/` at the project root. For translation or glossary edits, follow [civ7-translate](../civ7-translate/SKILL.md). Source verification does not rewrite originals or translations.
