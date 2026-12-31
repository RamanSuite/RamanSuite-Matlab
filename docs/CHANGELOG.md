# Changes

Newest first. Each release is a `## <version> · <day> <Month> <year>` section, and its tag is
`v<version>`. `tools/buildApp` builds only a version that has its section here.

## 0.1.1 · 31 December 2026

### In this release

* Stable release, recommended for everyone: install it over 0.1.0, your projects and settings are kept.
* The sidebar folds to icons: the arrow at its top, Ctrl+B, or Edit > Hide or show the sidebar. The choice is remembered.
* Copy, in the Parameters header, puts every parameter on the clipboard as a table to paste into a spreadsheet: term, name, value, standard error once fitted, bounds and fixed.
* Clear model also clears the names given to the peaks it removes, so a new peak does not inherit one. Ctrl+Z brings them back.
* Fixed: in R2024b, errors from the plot toolbar ("setPosition") when a project opened or the window was resized.

## 0.1.0 · 30 December 2026

### In this release

* RamanSuite as a MATLAB add-on: all seven stages, from raw files to a draft paper.
* Two installers: `RamanSuite-R2025b.mlappinstall` for R2025b and later, `RamanSuite-R2024b.mlappinstall` for R2024b.
* Corrected marginal Fermi liquid background, `A tanh(hbar w / 2 kB T)`.
* New background: generalized memory function (Fermi liquid to marginal Fermi liquid).
* Help and user guide with new pictures.
* Help > Report a problem and Check for updates use this repository; Check for updates downloads the installer for the MATLAB it runs in.

### Known limitations

* Tested on MATLAB R2024b and R2025b.
* The main RamanSuite program is now the Python one ([RamanSuite-Python](https://github.com/RamanSuite/RamanSuite-Python)); this add-on is for MATLAB users.
