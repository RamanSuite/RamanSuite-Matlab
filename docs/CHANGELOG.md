# Changes

Newest first. Each release is a `## <version> · <day> <Month> <year>` section, and its tag is
`v<version>`. `tools/buildApp` builds only a version that has its section here.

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
