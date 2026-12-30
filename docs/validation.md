# Validation

Evidence that RamanSuite for MATLAB returns the right numbers, with the right
uncertainties. Every table below comes from a script in this repository; the
command that produced it is given with it, so anyone can rerun it. Outputs are
written beside each script.

## Environment of the recorded run

| | |
|---|---|
| RamanSuite version | 0.1.1 (`RamanApp.Version`) |
| MATLAB release | R2024b |
| Toolboxes present | all optional ones `startup` checks: Optimization, Curve Fitting, Statistics and Machine Learning, Parallel Computing, Signal Processing |
| Solver | `lsqnonlin` (trust-region-reflective, analytic Jacobians) |
| Comparison tools | Python 3.12.15, NumPy 2.5.5, SciPy 1.18.1, lmfit 1.3.4 |
| OS, CPU | Windows 11, Intel Core i7-14700HX |
| Date | 2026-12-13 |

## Summary

| Check | Result |
|---|---|
| Planted parameters recovered (9 cases, 1 realization) | all peak parameters within 1.3σ; `AT BOUND` reported with NaN error |
| Peak-parameter errors over 200 realizations | mean pull −0.17 to 0.20, SD 0.93 to 1.13 |
| Background level with Poisson weights from the data | biased low by 1.3 to 2.0σ (known effect, Section 2); removed by smoothed weights |
| Anharmonic constants from a synthetic series | 8 constants within 1.5σ; pulls over 100 series: SD 1.02 to 1.29 |
| Correction chain, noise free | χ″ recovered to 6.6×10⁻⁵ or better |
| Against the original lab scripts (TbFeO₃ raw data) | 18 of 20 spectra identical to 10⁻¹⁵; 1 explained; 1 not reproducible |
| Against lmfit on identical spectra | values agree to 1.2×10⁻³σ, errors to 10⁻⁴ |
| Against the Python port on identical spectra | values agree to 4.5×10⁻⁶σ |
| Test suites | 14 suites, 464 of 464 checks passed |

## 1 Synthetic spectra with known parameters

**Method.** Each case in `examples/validation/cases.json` is generated on
1001 points from 100 to 600 cm⁻¹ with planted parameters and a constant (or
linear) background of 100 counts, plus noise $\sqrt{\max(y,1)}\cdot N(0,1)$
(seed 1). It is fitted over 200 to 400 cm⁻¹ from starting values away from the
truth, with Poisson weights $1/\sqrt{\max(y,1)}$. Reported: recovered value
$\hat p$, its standard error $\sigma$, and the pull
$(\hat p - p_\text{true})/\sigma$, which should be of order 1.

Run: `addpath examples/validation, validate_recovery`; output
`examples/validation/output/recovery.csv`.

| Case | Parameter | True | Recovered ± σ | Pull |
|---|---|---|---|---|
| Lorentzian on a line | $x_c$ | 300 | 299.983 ± 0.046 | −0.37 |
| | $w$ | 10 | 9.975 ± 0.123 | −0.21 |
| | $A$ | 1000 | 993.6 ± 11.1 | −0.58 |
| Gaussian | $x_c$ | 300 | 299.957 ± 0.036 | −1.20 |
| | $w$ | 10 | 9.948 ± 0.073 | −0.72 |
| Three overlapping Lorentzians | $x_{c,1}$ | 280 | 279.953 ± 0.071 | −0.66 |
| | $x_{c,2}$ | 300 | 299.982 ± 0.059 | −0.31 |
| | $x_{c,3}$ | 318 | 318.057 ± 0.102 | 0.56 |
| | $A_3$ | 600 | 610.6 ± 8.4 | 1.26 |
| Voigt, $w_G = 4$ fixed | $w_L$ | 8 | 7.968 ± 0.110 | −0.29 |
| | $w_G$ | 4 | 4 (fixed, not counted) | |
| Pseudo-Voigt | $\eta$ | 0.6 | 0.616 ± 0.029 | 0.56 |
| Fano | $q$ | −6 | −5.928 ± 0.094 | 0.77 |
| | $w$ | 12 | 12.021 ± 0.130 | 0.16 |
| DHO | $\omega_0$ | 300 | 299.968 ± 0.056 | −0.57 |
| | $\Gamma$ | 15 | 15.056 ± 0.156 | 0.36 |
| Tied widths ($w_2 = w_1$) | $w_1 = w_2$ | 10 | 9.944 ± 0.107 | −0.52 |
| | $n_\text{free}$ | 6 | 6 | |
| Centre bounded to [305, 320] | $x_c$ | 300 | 305, error NaN | `AT BOUND` |
| | $A$ | 1000 | 500.1 ± 28.0 | −17.8 |

R² is 0.992 to 0.996 for every case except the bounded one (0.611). The bounded
case is meant to fail: the fit pins $x_c$ at the bound, reports no error for it
instead of a meaningless one, and flags it; the other parameters of that fit are
wrong (pull −17.8 for $A$), which the flag and the R² make visible. Background
parameters are in `recovery.csv`; see Section 2 for their behaviour.

## 2 Error calibration over many realizations

**Method.** Every case of Section 1 is repeated for $M = 200$ noise realizations
(seeds 1 to 200). If the standard errors are right, the pulls have mean 0 and
standard deviation 1, and about 68 % and 95 % of them lie within ±1 and ±2.
With $M = 200$, the expected scatter of the mean is ±0.07 and of the SD ±0.05.
Tied and fixed parameters, and the bounded case, are left out.

Run: `validate_recovery(M=200)` (22 s); `validate_recovery(M=200,
Weights="smoothed", OutDir="examples/validation/output_smoothed")`;
`validate_recovery(M=200, Weights="none", OutDir="examples/validation/output_unweighted")`.
Output `pulls.csv` in each folder.

| Weights | Peak parameters (35): mean pull | SD of pulls | Constant background $c_0$ (7 cases): mean pull | SD |
|---|---|---|---|---|
| Poisson, $1/\sqrt{\max(y,1)}$ from the data (default) | −0.17 to 0.20 | 0.93 to 1.13 | **−1.27 to −2.01** | 0.96 to 1.04 |
| Poisson, from a 15-point moving average of the data | −0.18 to 0.19 | 0.92 to 1.13 | −0.16 to −0.28 | 0.95 to 1.03 |
| None | −0.24 to 0.29 | **1.18 to 2.72** | −0.06 to −0.18 | 0.74 to 0.91 |

For the peak parameters (centres, widths, areas, $\eta$, $q$, $\Gamma$) the
errors are right: within ±1 lie 60 % to 74 %, within ±2 lie 92 % to 97 %.

**Finding: the default weights bias a flat background low.** Weights taken from
the noisy counts themselves give points that fluctuated low more weight than
points that fluctuated high, so the fitted level is pulled down. The effect is
about $-1$ count on a level of 100 (−1.3 to −2.0σ here, because the level is
known to ±0.5 to 0.9 counts from hundreds of points); it is negligible on peaks.
It is the known bias of Neyman's χ², and it grows as the counts per point
fall. Weights from a smoothed copy of the data remove it (bias ≤ 0.28σ) without
spoiling the peak errors. Unweighted fits are unbiased but, because the noise is
larger on the peak than on the background, they understate the peak errors by
up to a factor 2.7. The linear background of the first case shows the same bias
in its intercept (−0.28σ) but not its slope (−0.12σ).

## 3 A synthetic temperature series, end to end

**Method.** 16 spectra from 10 to 310 K are generated with two phonons whose
frequencies and widths follow the three-phonon (Klemens) law with planted
constants, a continuum, dark counts, an instrument response and the Bose
factor. They are put through the correction chain, fitted spectrum by spectrum
with sequential seeding, tracked, and the law fitted to the tracked
$\omega(T)$ and $\Gamma(T)$. An axis offset of 0.850 cm⁻¹ is also planted and
found by the calibration step.

Run: `addpath examples/synthetic, run_synthetic` (seed 1, `Brightness=10`; 16
fits in 1.2 s, R² 0.990 to 0.993); output
`examples/synthetic/output/constants_ascending.csv`.

| Phonon | Constant | Planted | Recovered ± σ | Pull |
|---|---|---|---|---|
| 1 | $\omega_0$ (cm⁻¹) | 350 | 350.0100 ± 0.0080 | 1.24 |
| | $C_3$ (cm⁻¹) | 2.2 | 2.1919 ± 0.0056 | −1.46 |
| | $\Gamma_0$ (cm⁻¹) | 2 | 1.928 ± 0.051 | −1.42 |
| | $\Gamma_3$ (cm⁻¹) | 2.8 | 2.843 ± 0.035 | 1.23 |
| 2 | $\omega_0$ (cm⁻¹) | 425 | 425.024 ± 0.023 | 1.05 |
| | $C_3$ (cm⁻¹) | 3 | 3.001 ± 0.017 | 0.08 |
| | $\Gamma_0$ (cm⁻¹) | 3 | 3.010 ± 0.092 | 0.11 |
| | $\Gamma_3$ (cm⁻¹) | 4 | 4.026 ± 0.069 | 0.37 |
| | axis offset (cm⁻¹) | 0.850 | 0.8693 ± 0.0057 | |

`Order="descending"` (seeding from the hottest spectrum) gives the same
constants to 10⁻⁸ cm⁻¹.

**Without noise** (`run_synthetic(Noise=false, OutDir="examples/synthetic/output_noisefree")`)
the constants come back as 350.0000 and 425.0000 ($\omega_0$), 2.1994 and 2.9995
($C_3$), 2.0001 and 3.0001 ($\Gamma_0$), 2.7999 and 3.9999 ($\Gamma_3$), and
the offset as 0.8500. These deviations (6×10⁻⁴ cm⁻¹ at most) are the method's
own floor, about ten times smaller than the standard errors at `Brightness=10`.

**Over 100 series** (`addpath examples/synthetic, s = validate_pulls(M=100)`, 170 s; output
`examples/synthetic/output/pulls_summary.csv`):

| Background | Quantity | $M$ | Mean pull | SD of pulls |
|---|---|---|---|---|
| free | $\omega_0$ (ph1, ph2) | 100 | 0.02, 0.05 | 1.29, 1.21 |
| | $C_3$ | 100 | 0.12, 0.00 | 1.06, 1.25 |
| | $\Gamma_0$ | 100 | −0.06, −0.14 | 1.15, 1.02 |
| | $\Gamma_3$ | 100 | 0.06, 0.11 | 1.16, 1.07 |
| | centre of each spectrum | 1600 | −0.12, 0.06 | 1.64, 1.31 |
| | width of each spectrum | 1600 | 0.00, −0.02 | 1.35, 1.19 |
| `le` | $\Gamma_3$ | 100 | 11.8, 8.1 | 2.7, 1.9 |
| | width of each spectrum | 1600 | 11.1, 12.5 | 1.1, 1.5 |

With a free background the constants are unbiased and their errors are right to
within about 30 %. The per-spectrum errors after the correction chain are too
small, by 20 % to 60 % (most for the centre of phonon 1). The cause is not yet
established; a likely one is that the Poisson weights are computed from the
corrected values (after response and Bose correction) rather than from the raw
counts. Holding the continuum at or below every data point (`Background="le"`)
biases every width upward by about 11σ: in noisy spectra the downward
fluctuations push the continuum down, and the peaks widen to fill the gap. Use
it only for spectra with little noise.

## 4 The correction chain

**Method.** Noise-free synthetic spectra go through dark subtraction, response
and Bose correction; the recovered $\chi''$ is compared with the planted one.

Run: `run_synthetic(Noise=false, OutDir="examples/synthetic/output_noisefree")`;
output `chain_deviation.csv` there.

| Temperature (K) | 10 | 50 | 110 | 170 | 230 | 310 |
|---|---|---|---|---|---|---|
| Max relative deviation of $\chi''$ | 2.3×10⁻⁶ | 2.1×10⁻⁶ | 1.6×10⁻⁵ | 4.3×10⁻⁵ | 6.0×10⁻⁵ | 6.6×10⁻⁵ |

With noise (`Brightness=10`) the same comparison gives 2.7×10⁻² to 4.9×10⁻²
(median 3.3×10⁻²), which is the noise itself.

**Against the earlier lab scripts on measured data.** `tests/validate_legacy_chain.m`
rebuilds the Bose-corrected TbFeO₃ spectra (17 July 2025, 20 temperatures) from
the raw and white-light archives and compares them point by point with the files
the lab scripts produced. The archives are not part of this repository.

Run: `validate_legacy_chain(RawDir=..., WhiteDir=..., LegacyDir=...)`.

| Spectra compared | Agree within 10⁻⁶ | Differ |
|---|---|---|
| 20 | 18 (worst relative difference 1.6×10⁻¹⁵) | 2 |

- **20 K**: the legacy file was made from the repeat measurement
  `..._20K_1.txt`, not `..._20K.txt`. Against the repeat it agrees to machine
  precision.
- **11 K**: no combination of raw and dark files in the archives reproduces the
  legacy file (best 7.6×10⁻⁴ relative). Its processing differed from the other
  19, and it is the lowest temperature in the series; its provenance is open.

## 5 Comparison with an established fitting tool

**Method.** The exact spectra of Section 1 (written to
`examples/validation/output/spectra/`) are fitted again with **lmfit 1.3.4**
(Levenberg-Marquardt) using the same model, range, bounds, ties, fixed values,
starting values and weights. Reported: the difference of each parameter in
units of RamanSuite's standard error, and the ratio of the standard errors.

Run, from `PYTHON/`: `uv run --with lmfit python examples/validation/compare_lmfit.py --dir ../MATLAB/examples/validation/output --python`;
output `comparison.csv` there.

| Case | Worst \|Δ\|/σ | σ ratio (lmfit / RamanSuite) |
|---|---|---|
| Lorentzian on a line | 1.4×10⁻⁴ | 0.99999 to 1.00003 |
| Gaussian | 1.3×10⁻⁵ | 1.00000 to 1.00007 |
| Three Lorentzians | 1.4×10⁻⁴ | 0.99989 to 1.00009 |
| Voigt | 1.4×10⁻⁴ | 0.99996 to 1.00000 |
| Pseudo-Voigt | 1.6×10⁻⁵ | 0.99995 to 1.00002 |
| Fano | 2.4×10⁻⁴ | 0.99999 to 1.00007 |
| DHO | 1.3×10⁻⁴ | 0.99994 to 1.00002 |
| Tied widths | 6.7×10⁻⁴ | 0.99999 to 1.00004 |
| Centre at bound | 1.2×10⁻³ | 0.99991 to 1.00008 |
| **All 47 compared parameters** | median 2.6×10⁻⁵ | 0.9999 to 1.0001 |

Both tools find the same minimum; the differences are the solvers' stopping
tolerances. One difference is deliberate: for the centre pinned at its bound,
lmfit reports an error of 0.030 cm⁻¹, while RamanSuite reports NaN and
`AT BOUND`, since a curvature-based error means nothing at a bound.

## 6 MATLAB and Python agree

The same run fits the MATLAB spectra with the Python engine (`--python`): over
the 47 compared parameters the values differ by a median of 2.2×10⁻⁷σ and at most
4.5×10⁻⁶σ. Module by module, the Python port is tested against reference outputs
written by this code (`PYTHON/tests/data/*_reference.json`); see
`PYTHON/docs/validation.md`.

## 7 Test suites

Run: `startup`, then each suite (`r = test_fit_engine; all([r.pass])`), or
`addpath tests, run_ci` for the four suites without a window.

| Suite | Checks | Passed |
|---|---|---|
| `test_fit_engine` | 34 | 34 |
| `test_baseline` | 10 | 10 |
| `test_clean` | 8 | 8 |
| `test_physics` | 42 | 42 |
| `test_data` | 60 | 60 |
| `test_sources` | 29 | 29 |
| `test_project` | 30 | 30 |
| `test_fit_app` (window) | 55 | 55 |
| `test_stages_app` (window) | 50 | 50 |
| `test_app_shell` (window) | 38 | 38 |
| `test_habits` (window) | 13 | 13 |
| `test_snapshots` (window) | 19 | 19 |
| `test_draggable` (window) | 9 | 9 |
| `test_feedback` (window) | 67 | 67 |
| **All** | **464** | **464** |

## Open points

- Background bias of the default Poisson weights (Section 2): a change of the
  default to smoothed weights would remove it; not yet decided.
- Per-spectrum errors after the correction chain are 20 % to 60 % small
  (Section 3).
- Provenance of the 11 K legacy spectrum (Section 4).
