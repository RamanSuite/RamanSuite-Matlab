# Methods

What RamanSuite for MATLAB computes, and how. This file covers the theory,
the algorithms, their assumptions and limitations, and the source of each
model. Function names refer to the `+raman` package; every function has a
`help` page with its options.

Contents: [1 Data](#1-data) · [2 Corrections](#2-corrections) ·
[3 Lineshapes and backgrounds](#3-lineshapes-and-backgrounds) ·
[4 The model and its constraints](#4-the-model-and-its-constraints) ·
[5 Fitting algorithm](#5-fitting-algorithm) ·
[6 Uncertainties and goodness of fit](#6-uncertainties-and-goodness-of-fit) ·
[7 Peak tracking](#7-peak-tracking) · [8 Physics models](#8-physics-models) ·
[9 Assumptions and limitations](#9-assumptions-and-limitations) ·
[10 References](#10-references)

## 1 Data

A `raman.Spectrum` holds the Raman shift $x$ (cm⁻¹), the intensity $y$, its
metadata (temperature, field, pressure, any variable read from the file name
or a master file) and a **history**: every correction appends what it did and
with which settings. A `raman.SpectrumSet` is an ordered set of spectra with a
metadata table; a temperature series, a line scan, a map and a kinetics run are
all sets, ordered by whichever variable they run in.

## 2 Corrections

Each correction accepts a spectrum or a whole set and can run on its own. The
usual order, and the one the Correct stage follows, is the order below.

### 2.1 Cosmic rays (`raman.clean.cosmic`)

A cosmic ray raises one or a few pixels and drops straight back; a Raman line,
however narrow, rises and falls over several points. Spikes are found in the
first differences $\Delta y_i$ with the modified z-score (Whitaker and Hayes
2018):

$$ z_i = 0.6745\,\frac{\Delta y_i - \operatorname{median}(\Delta y)}{\operatorname{MAD}(\Delta y)} $$

A spike is a step up with $z > $ `Threshold` (default 5) followed within
`Width` points by a step down with $z < -$`Threshold` that returns below half
the jump, on a quiet stretch. Its points are replaced by a straight line
between the neighbouring good points.

### 2.2 Dark subtraction (`raman.correct.darkSubtract`)

$y \leftarrow y - s\,y_\text{dark}$, with the dark either as measured or as a
low-order polynomial fitted to it (which removes the dark's own read noise).
Negative values are **not** clipped by default: clipping biases the noise floor
upwards and corrupts any later integration or weak-background fit.

### 2.3 Wavenumber calibration (`raman.correct.calibrateAxis`)

A reference line of known position (Si 520.7 cm⁻¹, diamond 1332.5 cm⁻¹, lamp
lines) measured in the same session is **fitted** with a lineshape from the
library (Lorentzian by default; Voigt, Gaussian, pseudo-Voigt) over a chosen
window, giving its centre with a standard error. Every spectrum's axis is then
shifted by $x_\text{known} - x_\text{found}$, or corrected by a linear map when
two or more lines are given. Reading the position off the highest pixel
(`max`) or the centroid is available for comparison only, since it quantises
the answer to the pixel spacing.

### 2.4 Instrument response (`raman.correct.instrumentResponse`, `applyResponse`)

The grating, detector and especially the edge filter shape the measured
intensity. A white-light scan, minus its own dark, gives the response
$R(x)$; with the lamp's known emission $L(x)$ the response is
$(W - D)/L$, the physically correct calibration, and without it the raw
lamp-times-instrument product, adequate for comparing spectra from the same
setup. $R$ is smoothed (loess, span 4 % of the range by default; a moving
average if the Curve Fitting Toolbox is absent), normalised, and spectra are
divided by it after interpolation onto their own axis (`AlignBy="x"`).

### 2.5 Bose-Einstein factor (`raman.correct.boseCorrect`)

The measured intensity carries the thermal population of the excitation:

$$ I_\text{S}(\omega,T) \propto [n(\omega,T)+1]\,\chi''(\omega,T), \qquad
   I_\text{AS}(\omega,T) \propto n(\omega,T)\,\chi''(\omega,T), \qquad
   n = \frac{1}{e^{hc\omega/k_BT} - 1} $$

Dividing by $n+1$ (Stokes) or $n$ (anti-Stokes) gives the Raman response
$\chi''(\omega)$, the quantity to compare between temperatures. $hc/k_B =
1.4387769$ K cm (CODATA). The extra factors $\omega$ and $\omega^4$ are off by
default and can be requested, since the convention depends on the comparison
being made. Points with $|\omega| <$ 1 cm⁻¹ are left untouched, as $n$
diverges at $\omega \to 0$.

### 2.6 Baseline (`raman.correct.baseline`)

Penalised least squares (Eilers and Boelens 2005) finds a smooth baseline $z$:

$$ \min_z \; \sum_i w_i\,(y_i - z_i)^2 + \lambda \sum_i (\Delta^2 z_i)^2 $$

With asymmetric weights the baseline settles under the lines. **arPLS**
(default; Baek et al. 2015) derives the weights from the noise of the points
below the baseline, so only $\lambda$ (default 10⁶) is chosen; **ALS** uses
weight $p$ above and $1-p$ below. A baseline removes whatever the method
decides is not a peak, so a genuine broad signal (an electronic continuum, a
two-magnon band) should be fitted as a model term instead (Section 3.2).

### 2.7 Normalisation (`raman.correct.normalize`)

By the maximum, the area over a region, the value at a chosen shift, a fixed
value or SNV. It is a statement about which spectra are compared, so it comes
last and is optional.

## 3 Lineshapes and backgrounds

A model is a sum of terms, each one component of the library
(`raman.model.library`). In the formulas $x$ is the Raman shift, $x_c$ the
centre, $w$ the FWHM and $A$ the height unless stated.

### 3.1 Peaks

| Name | $f(x)$ | Parameters | Source |
|---|---|---|---|
| `lorentzian` | $\dfrac{A}{1 + 4\left(\frac{x-x_c}{w}\right)^2}$ | $x_c, A, w$ | damped oscillator near resonance; the default phonon line |
| `gaussian` | $A\exp\!\left[-4\ln 2\left(\frac{x-x_c}{w}\right)^2\right]$ | $x_c, A, w$ | resolution-limited line |
| `voigt` | $\dfrac{A}{\sigma\sqrt{2\pi}}\operatorname{Re}\,w(z)$, $z = \dfrac{x - x_c + i\gamma}{\sigma\sqrt2}$, $\sigma = \dfrac{w_G}{2\sqrt{2\ln2}}$, $\gamma = \dfrac{w_L}{2}$ | $x_c$, area $A$, $w_G$, $w_L$ | Lorentzian convolved with the Gaussian instrument function; $w(z)$ the Faddeeva function (Abrarov and Quine 2011), accuracy ~10⁻¹³ |
| `pseudoVoigt` | $A\left[\eta\,L(x) + (1-\eta)\,G(x)\right]$, same $w$ | $x_c, A, w, \eta$ | linear Lorentzian/Gaussian blend |
| `fano` | $A\,\dfrac{(q + \epsilon)^2}{q^2(1 + \epsilon^2)}$, $\epsilon = \dfrac{2(x-x_c)}{w}$ | $x_c, A, w, q$ | discrete phonon interfering with a continuum (Fano 1961); $|q| \to \infty$ gives a Lorentzian of height $A$ |
| `breitWigner` | $A\,\dfrac{\left(1 + \frac{x-x_c}{qw/2}\right)^2}{1 + \left(\frac{x-x_c}{w/2}\right)^2}$ | $x_c, A, w, q$ | Breit-Wigner-Fano in the convention of carbon Raman |
| `dho` | $\dfrac{A\,\Gamma\,\omega_0^2\,x}{(x^2-\omega_0^2)^2 + \Gamma^2x^2}$ | $\omega_0, A, \Gamma$ | damped harmonic oscillator; correct for overdamped modes where a Lorentzian fails |

### 3.2 Backgrounds and continua

| Name | $f(x)$ | Use |
|---|---|---|
| `constant`, `linear`, `quadratic`, `cubic` | polynomial | instrumental baseline |
| `qepDrude` | $\dfrac{A\,\Gamma\,x}{x^2 + \Gamma^2}$ | quasi-elastic / Drude relaxational scattering |
| `mfl` | $A\,\dfrac{x}{x^2 + \omega_c^2}\tanh\dfrac{x}{\omega_c}$ | marginal-Fermi-liquid electronic continuum |
| `boseTail` | $\dfrac{A\,x}{1 - e^{-x/\theta}}$ | Bose-weighted continuum |
| `expTail` | $A\,e^{-x/\tau} + c$ | stray light near the notch |
| `powerLaw` | $A\,(x + x_0)^{-\alpha} + c$ | power-law decay |
| `constPower` | $c + A\,x^\alpha$ | free-exponent power law |
| `logisticPlateau`, `sigmoidEdge` | logistic rise/fall | a band-limited continuum, a step |
| `stretchedExp` | $A\,e^{-(x/\tau)^\beta}$ | Kohlrausch relaxation |
| `gaussianHump`, `sloppyGauss` | broad Gaussian | a featureless band |

Users add components as a typed formula (`raman.model.fromExpression`; every
symbol that is not $x$, a constant or a function becomes a parameter), as a
MATLAB function handle (`raman.model.Component`), or as a plugin file in
`userlib/`. Only mathematical syntax is accepted in a formula. Components are
validated on construction: kind, parameters, defaults inside bounds,
vectorised real output.

## 4 The model and its constraints

Parameters are named `label.param` (for example `ph1.xc`). Each has a start
value, lower and upper bounds, a fixed flag and an optional tie.

- **Bounds** are passed to the solver as box constraints.
- **Fixed** parameters are held at their start value.
- **Ties** force one parameter equal to another (for example two widths).

Fixed and tied parameters are removed **before** the solver sees the parameter
vector: the solver works on the $n_\text{free}$ independent parameters only.
A tie therefore removes a degree of freedom instead of adding a penalty, and
the reported errors, degrees of freedom, $\chi^2_\text{red}$ and AIC all count
the same $n_\text{free}$.

**Background conditions** (`Background` option): `"pos"` keeps every
non-peak term $\ge 0$; `"le"` keeps the total background at or below the data
($y_\text{bg} \le y$), `"lt"` strictly below; `"le0"` and `"lt0"` combine both.
They are applied as a penalty on the points that break the condition, zero once
it holds, so $R^2$, the errors and the residual are those of the unpenalised
fit. `BackgroundSlack` allows the background to rise by the noise level.

**Weights**: `"none"` ($w_i = 1$), `"poisson"` ($w_i = 1/\sqrt{\max(y_i,1)}$,
counting statistics), `"inverse"` ($w_i = 1/|y_i|$), or any vector (for example
$1/\sigma_i$ when error bars are known). The fit minimises
$\sum_i [w_i(y_i - f(x_i;\mathbf p))]^2$ over the chosen `Range`.

**Starting values**: from the model, or seeded from the data
(`Seed="data"`): peaks are found by prominence (`findpeaks` or a built-in
equivalent), and each term's height, centre and width are estimated from the
data around it (`raman.fit.seedPeak`, `autoModel`); `autoBounds` sets finite
bounds from the spectrum.

## 5 Fitting algorithm

**Solver.** `lsqnonlin` (trust-region-reflective, Optimization Toolbox) on the
weighted residual vector, with `MaxIterations` 600, `FunctionTolerance` and
`StepTolerance` 10⁻¹⁰. The Jacobian is supplied by the model: each term is
differentiated on its own, analytically for the Lorentzian, Gaussian, Voigt
(from the same Faddeeva evaluation), pseudo-Voigt and polynomials, and by finite
differences of that term alone for any other component.

**Without the Optimization Toolbox** the same objective is minimised by
Nelder-Mead (`fminsearch`) with the bounds folded into a sin/sqrt change of
variables; its errors come from a finite-difference Jacobian at the solution.
On the test cases the two agree to four decimals.

**Restarts.** `MultiStart=n` repeats the fit from $n-1$ starts jittered by a
relative 8 % of each parameter (clipped to the bounds, repeatable seed) and
keeps the lowest cost: the cheapest defence against a local minimum.

**Series** (`raman.fit.fitSet`). Spectra are fitted in a chosen order, each
seeded from the previous solution (`Seed="previous"`). Neighbouring spectra are
nearly identical, so this keeps each label on the same physical mode along the
series. `Order="outward"` starts from one well-behaved spectrum (usually the
lowest temperature) and walks both ways. A spectrum that fails keeps its row,
with NaN values and the reason.

## 6 Uncertainties and goodness of fit

**Covariance.** At the solution $\hat{\mathbf q}$, with $J$ the Jacobian of the
weighted residual with respect to the free parameters,

$$ C = (J^\mathsf{T}J)^{-1}\,s^2, \qquad s^2 = \frac{\sum_i w_i^2 r_i^2}{n - n_\text{free}} $$

(pseudo-inverse when $J^\mathsf{T}J$ is near singular). Standard errors are
$\sqrt{C_{jj}}$. Scaling by $s^2$ makes the errors independent of the absolute
scale of the weights. A tied parameter reports the error of the parameter it
follows; a fixed one reports zero.

**Confidence intervals** are $\hat p \pm t_{1-\alpha/2,\,\nu}\,\sigma_p$ with
$\nu = n - n_\text{free}$ (default 95 %; the normal quantile when the
Statistics Toolbox is absent).

**Parameters on a bound** have no meaningful error: it is reported as NaN and
the parameter is flagged `AT BOUND`. A peak pinned to a bound signals a model
problem, not a fit.

**Derived quantities.** `peakTable` measures centre, height, FWHM and area
**off the fitted curve**, so they mean the same for every lineshape. Errors on
any function $g(\mathbf p)$ (a Voigt FWHM, an area) are propagated with the full
covariance, $\sigma_g^2 = \nabla g^\mathsf{T} C\,\nabla g$, with a numerical
gradient (`Result.propagate`), so correlations such as $w_G$ with $w_L$ are
included.

**Goodness of fit.** $R^2 = 1 - \text{SSE}/\text{SST}$, adjusted $R^2$,
$\text{RMSE} = \sqrt{\text{SSE}/\nu}$ (unweighted, in data units);
$\chi^2_\text{red} = \text{WSSE}/\nu$,
$\text{AIC} = n\ln(\text{WSSE}/n) + 2n_\text{free}$ and
$\text{BIC} = n\ln(\text{WSSE}/n) + n_\text{free}\ln n$ (weighted, the quantity
minimised). AIC compares models with different numbers of terms (Akaike 1974).

## 7 Peak tracking

`raman.peaks.track` collects each term across the series (derived centre,
height, FWHM, area with errors, and every parameter) and flags rows; it never
removes them. Flags: not fitted / not converged, at bound, low $R^2$, **jump**
(the centre moves far more between neighbours than the track's median step:
the signature of two peaks swapping identity), big error, narrow. Thresholds are
relative to each track, since a 2 cm⁻¹ step is nothing for a broad band and
large for a sharp phonon. Points are excluded only by an explicit call.

## 8 Physics models

Temperature dependences are models of `"trend"` components, fitted by the same
engine as spectra (Sections 4 to 6), so they carry bounds, ties, errors and
flags. With $u_3 = hc\omega_0/(2k_BT)$ and $u_4 = hc\omega_0/(3k_BT)$:

| Model | Formula | Source |
|---|---|---|
| `klemensShift` | $\omega(T) = \omega_0 - C\left[1 + \dfrac{2}{e^{u_3}-1}\right]$ | three-phonon decay (Klemens 1966) |
| `klemensWidth` | $\Gamma(T) = \Gamma_0 + A\left[1 + \dfrac{2}{e^{u_3}-1}\right]$ | Klemens 1966 |
| `balkanskiShift` | $\omega_0 - C\left[1 + \frac{2}{e^{u_3}-1}\right] - D\left[1 + \frac{3}{e^{u_4}-1} + \frac{3}{(e^{u_4}-1)^2}\right]$ | three- and four-phonon decay (Balkanski et al. 1983) |
| `balkanskiWidth` | $\Gamma_0 + A[\ldots]_3 + B[\ldots]_4$ | Balkanski et al. 1983 |
| `landauOP` | $I(T) = A\,(T_c - T)^{2\beta}\,\Theta(T_c - T) + C$ | a quantity $\propto M^2$ |
| `powerLawOP` | $M(T) = M_0\,(1 - T/T_c)^{\beta}\,\Theta(T_c - T) + C$ | a quantity $\propto M$ |
| `linearT`, `constantT`, `expDecayT`, `powerLawT` | simple trends | |

$\omega_0$ cannot be separated from $A$ using linewidths alone, so the width
models fix $\omega_0$ by default (to the coldest measured centre, or better to
the value from the frequency fit). Any formula can be fitted as a trend
(`raman.physics.trendFit`).

**Spectral weight** (`raman.physics.spectralWeight`): the trapezoid-rule
integral over a window, after an optional baseline (`"linear"` or
`"endpoints"`, which averages a few points at each end), with errors
propagated; `Reference` adds the change relative to one temperature.

**External data** (`raman.physics.external`): a bulk measurement (for example
a susceptibility) interpolated onto the Raman temperatures; points outside its
measured range return NaN, never an extrapolation.

## 9 Assumptions and limitations

- **Noise**: the error estimates assume independent residuals and a correct
  model. Correlated noise or a missing term make them too small. Use
  `"poisson"` weights for raw counts, or supplied $1/\sigma$.
- **Linearisation**: errors come from the local curvature at the minimum; they
  are not reliable for strongly non-linear or bounded parameters (flagged
  `AT BOUND`).
- **Correlated parameters**: $T_c$, $\beta$, $A$ and $C$ of an order-parameter
  fit trade off; a fit with $R^2 = 0.999$ can still leave 50 % on $\beta$.
  The Physics stage notes any correlation above 0.98.
- **Data below the transition**: fitting only the low-temperature side of a
  transition can return a precise and wrong $T_c$; a warning is raised when
  fewer than three points lie above the fitted $T_c$.
- **Local minima**: the solver is local; use seeding, `MultiStart`, and
  sequential seeding along a series.
- **Background conditions** are penalties, not hard constraints; check
  `gof.BgAbove` for points still breaking them.
- **Baseline subtraction** removes broad physical signals along with
  fluorescence (Section 2.6).
- **Bose correction** assumes thermal equilibrium at the stated temperature;
  laser heating changes the true sample temperature.
- **Spectral weight** counts everything inside the window, including any
  background left under it.

## 10 References

- W. Hayes and R. Loudon, *Scattering of Light by Crystals* (Wiley, 1978).
- M. Cardona (ed.), *Light Scattering in Solids I*, Topics Appl. Phys. 8
  (Springer, 1983).
- P. G. Klemens, Phys. Rev. **148**, 845 (1966). Anharmonic decay of optical
  phonons.
- M. Balkanski, R. F. Wallis and E. Haro, Phys. Rev. B **28**, 1928 (1983).
  Three- and four-phonon processes.
- U. Fano, Phys. Rev. **124**, 1866 (1961). Fano lineshape.
- P. H. C. Eilers and H. F. M. Boelens, *Baseline correction with asymmetric
  least squares smoothing*, Leiden University Medical Centre report (2005).
- S.-J. Baek, A. Park, Y.-J. Ahn and J. Choo, Analyst **140**, 250 (2015).
  arPLS baseline.
- D. A. Whitaker and K. Hayes, Chemometr. Intell. Lab. Syst. **179**, 82 (2018).
  Cosmic-ray removal.
- S. M. Abrarov and B. M. Quine, Appl. Math. Comput. **218**, 1894 (2011).
  Faddeeva function (see `+raman/+util/fadf.m` for all its references).
- H. Akaike, IEEE Trans. Autom. Control **19**, 716 (1974). AIC.
- A. Savitzky and M. J. E. Golay, Anal. Chem. **36**, 1627 (1964). Smoothing.
- MATLAB Optimization Toolbox, `lsqnonlin` (trust-region-reflective).
