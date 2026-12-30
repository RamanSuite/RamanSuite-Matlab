# RamanSuite for MATLAB

[![Build](https://github.com/RamanSuite/RamanSuite-Matlab/actions/workflows/ci.yml/badge.svg)](https://github.com/RamanSuite/RamanSuite-Matlab/actions/workflows/ci.yml)
[![Version](https://img.shields.io/github/v/release/RamanSuite/RamanSuite-Matlab)](https://github.com/RamanSuite/RamanSuite-Matlab/releases)
![MATLAB](https://img.shields.io/badge/MATLAB-R2024b%20%7C%20R2025b-orange)

RamanSuite analyses Raman spectra from raw counts to physics. It loads a
folder of spectra (a parameter dependent series),
corrects them, fits a model of peaks and backgrounds to every spectrum, follows
each peak across the series, fits the temperature dependence (Klemens,
Balkanski, Landau and your own models), and exports publication figures with
the numbers behind them. Everything can be done in the app window or from the
command line, with the same code underneath.

Version **0.1.1** (see [docs/CHANGELOG.md](docs/CHANGELOG.md)). The main RamanSuite program is
[RamanSuite-Python](https://github.com/RamanSuite/RamanSuite-Python) (Windows, macOS, Linux);
this add-on is for MATLAB users. Website: [ramansuite.github.io](https://ramansuite.github.io)

## Requirements

**MATLAB R2024b or later.** RamanSuite is tested on R2024b and R2025b; older
releases are not tested. Each release has an installer for each:

| Your MATLAB | Installer |
|---|---|
| R2025b and later | `RamanSuite-R2025b.mlappinstall` |
| R2024b, R2025a | `RamanSuite-R2024b.mlappinstall` |

No toolbox is required. Each one below is used when present, and a fallback
takes over when it is not:

| Toolbox | Used for | Without it |
|---|---|---|
| Optimization Toolbox | `lsqnonlin`, the default fitting solver | bounded Nelder-Mead (`fminsearch`) |
| Curve Fitting Toolbox | loess smoothing of the instrument response | moving average, with a warning |
| Signal Processing Toolbox | `findpeaks` for automatic peak seeding | built-in peak finder |
| Statistics and Machine Learning Toolbox | Student-t quantiles for confidence intervals | normal approximation |
| Parallel Computing Toolbox | parallel batch fits | serial fits |

`startup` prints which of them it found.

## Install

**As an app.** Download the installer for your MATLAB (see above) from the
[Releases](https://github.com/RamanSuite/RamanSuite-Matlab/releases) page and double-click it, or in MATLAB use **Add-Ons > Install from
File**. RamanSuite then appears in the **Apps** tab.

```matlab
>> matlab.apputil.install('RamanSuite-R2025b.mlappinstall')
```

**From the source folder.**

```matlab
>> cd RamanSuite-Matlab
>> RamanSuite        % puts the code on the path and opens the window
```

To build the installer yourself, run `tools/buildApp` in the MATLAB you want it for. To build a standalone
executable (needs MATLAB Compiler; the target machine needs only the free MATLAB
Runtime R2024b), run `tools/buildStandalone`.

## Example: load, correct, fit

```matlab
ramanSuiteOnPath

s    = raman.io.read("sample_11K.txt");          % two columns: shift, counts
dark = raman.io.read("dark.txt");
s = raman.correct.darkSubtract(s, dark);
s = raman.correct.boseCorrect(s, Temperature=11);    % kelvin

M = raman.fit.Model();
M = M.add("lorentzian", Label="ph1", P0=[195 500 8]);
M = M.add("lorentzian", Label="ph2", P0=[233 300 12]);
M = M.add("linear");

R = raman.fit.fitSpectrum(s, M, Range=[150 300], Weights="poisson");
R.paramTable          % values, standard errors, 95% intervals, at-bound flags
R.plot
```

[examples/quickstart.m](examples/quickstart.m) runs this on a synthetic spectrum
it writes itself, so it works with no data of your own. The tutorials of the
paper are in [examples/](examples/README.md).

## Documentation

| | |
|---|---|
| [docs/methods.md](docs/methods.md) | lineshapes, corrections, constraints, the fitting algorithm, uncertainties, assumptions, references |
| [docs/validation.md](docs/validation.md) | recovered vs. planted parameters, and comparison with an established tool |
| [docs/reference.md](docs/reference.md) | every stage and function in detail |
| `help/` | the in-app help pages and the user guide PDF (**Help** menu) |

Tests are in `tests/`; each suite is a function, for example `test_fit_engine`.

## Links

[Contributing](docs/CONTRIBUTING.md) · [Privacy](docs/PRIVACY.md) · [Security](docs/SECURITY.md) · [Changes](docs/CHANGELOG.md) · [License](LICENSE) (MIT)

## Citing

If RamanSuite contributes to published work, please cite it as described in
[CITATION.cff](CITATION.cff), with the version you used.

## License

MIT, see [LICENSE](LICENSE).

## Acknowledgments

RamanSuite was developed in the Q² Lab, Department of Physics, Indian Institute
of Technology Delhi, under the supervision of Dr. Kaushik Sen.
