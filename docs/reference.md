# RamanSuite for MATLAB: full reference

A general-purpose Raman spectroscopy analysis application for MATLAB. Not tied to
any one experiment: a temperature series, a line scan, a 2D map and a kinetics
run are all the same object, and any instrument's file format can be taught to it.

Status: **the whole pipeline works, end to end.** Load a folder, correct it,
fit a model to every spectrum, follow each peak across the series, fit the
temperature dependence, and export a publication figure with the numbers behind
it. Six stages, all live.

## Install

**Version 0.1.1.** Double-click the installer for your MATLAB (`RamanSuite-R2025b.mlappinstall` for R2025b and later, `RamanSuite-R2024b.mlappinstall` for R2024b and R2025a), or in MATLAB use
**Add-Ons ▸ Install from File**. RamanSuite then appears in the **Apps** tab:
one click to launch, no path to set, nothing to remember.

```matlab
>> matlab.apputil.install('RamanSuite.mlappinstall')   % or double-click it
```

The app launches from any current folder, including this source folder. Its
entry point is `app/RamanSuiteLauncher.m`, so nothing in the top folder can
shadow it. `RamanSuite` and `startup` keep exactly one copy of the suite on the
path (see `ramanSuiteOnPath`). From the source folder, the source copy runs,
because MATLAB always prefers the current folder.

To rebuild the installer after changing the code:

```matlab
>> cd RamanSuite/tools
>> buildApp                     % -> RamanSuite.mlappinstall
```

To build a Windows executable for a machine without full MATLAB, use MATLAB
Compiler:

```matlab
>> cd RamanSuite/tools
>> buildStandalone              % -> standalone/RamanSuite.exe
```

The target machine still needs MATLAB Runtime R2024b. It does not need a MATLAB
license.

`buildApp` refuses to package a release whose version strings disagree,
`RamanApp.Version`, the `Contents.m` banner that `ver` reads, and the changelog
all have to say the same thing.

### Or from the source tree

```matlab
>> cd RamanSuite
>> RamanSuite       % opens the window
```

or, when you want to see what MATLAB has to work with first:

```matlab
>> startup          % path setup, prints the toolbox and component counts
>> RamanApp         % opens the window
```

`startup` alone opens nothing; it only puts the code on the path. `RamanSuite`
and `RamanApp` are what open the application, the first sets the path itself,
the second assumes it is already set.

`startup.m` is deliberately **not** in the packaged app: MATLAB runs any
`startup.m` it finds on the path when it launches, and an installed app whose
folder is on the path would then run ours every time MATLAB started.

## The window

A menu bar across the top, a pipeline rail on the left to select a stage, that
stage's controls beside a live plot, and a status line at the bottom that says
what just happened, what is loaded, and where output goes.

There is deliberately no toolbar and no project bar. Every command that acts on
a stage already has a button on that stage, and a button in two places is a
button that has to be kept in step in two places; what those two rows would
have spent on duplicates goes to the work instead.

Commands that need something the pipeline has not produced yet grey themselves
out, so the window always shows what can be done next: *Build tracks* stays
dead until a batch fit exists, *Export* until a figure has been drawn.

| | |
|---|---|
| **File** | New / Open project, Recent projects, Save session, Show structure |
| **Edit** | Preferences, Forget recent projects, What it has learned |
| **View** | jump to any stage (Ctrl+1 … Ctrl+6), show provenance |
| **Analysis** | Scan folder, Apply all ticked, Fit (F5), Fit all (Shift+F5), Build tracks, Physics fit, Results, Quality report |
| **Figures** | Draw (Ctrl+D), Pop out, Export (Ctrl+E) |
| **Help** | Documentation, About |

Each stage puts controls on the left and a live plot on the right.

| Stage | State |
|---|---|
| 1 Data | working: folder scan, an editable metadata table with Include ticks, a rules editor you can write your own regular expressions in, load report, waterfall plot, and a Save beside each of Offset and Normalise |
| 2 Correct | working: an **Input** picker naming the stage-1 folder it reads; dark, a wavenumber calibration that fits the standard in its own window, instrument response, Bose and normalisation, each with **its own Apply and Save** and a line saying what it reads; before/after plots, and a console of what has been done |
| 3 Fit | working: a **Source** picker saying which stage's data is fitted, separate peak and background pickers, split parameter grid, click-to-seed, peaks and bounds and the fit range all dragged on the plot, single and batch fits, residuals, result tables |
| 4 Peaks | working: tracks with QC flags, click to exclude a point, legacy per-peak export |
| 5 Physics | working: Klemens / Balkanski, order parameter, spectral weight, your own trend model, correlations |
| 6 Figures | working: five recipes, journal styling, image + CSV + provenance |

The app is a thin shell over the library: every button calls the same function
you would call yourself, so the window can also be driven from a script, which
is how it is tested:

```matlab
app = RamanApp;
app.Ctrl.folder.Value = "D:\data";
app.doScan();
app.Ctrl.useBose.Value = true;
app.doCorrect();
S = app.Working;        % the corrected SpectrumSet

app.Sources.labels()                    % what the fit may be run on
app.Sources.select("corrected.norm");   % fit the normalised data instead

app.addTerm("linear"); app.addTerm("lorentzian");
app.doFit();            % the spectrum on screen
app.doFitAll();         % the whole series
app.doTrack();          % follow every peak across it
app.doPhysics();        % fit the temperature dependence
F = app.Fits;           % a raman.fit.Series
K = app.Tracks;         % a raman.peaks.Tracks
R = app.Physics;        % a raman.fit.Result for omega(T)
```

It is written programmatically rather than as a `.mlapp`, so it diffs, merges
and version-controls like ordinary source.

### How it is put together

`RamanApp` is the application object. It owns the window, the rail, the status
line and the data (`Raw`, `Working`, `Model`, `Fits`, `Tracks`) and almost no
behaviour. Each stage of the pipeline is a class of its own under `raman.app`,
and the pieces of direct manipulation that more than one stage wants are
classes again under `raman.app.ui`. A stage builds its controls into the panel
the shell hands it, and reaches the data through `App`, so every stage sees the
same one.

The methods at the bottom of `RamanApp.m` are a facade: one line each,
forwarding to the module that implements them. That is why nothing above had to
change: `app.doFit()` still works, it just lands in `raman.app.FitStage` now.

```
app.doScan()      ->  app.Stages.data.doScan()
app.doFit()       ->  app.Stages.fit.doFit()
app.refreshParamTable()  ->  app.Grid.refreshParamTable()
app.SelParam      ->  app.Grid.SelParam        (dependent property)
```

Menus and keyboard shortcuts are generated from a single table in
`raman.app.Commands`. Adding a command is adding a row: it then appears under
the right menu, gets its shortcut, and greys itself out until whatever it needs
exists.

```matlab
row("track", "Analysis", "Build tracks", "", "fits", @() app.doTrack())
%    id       menu        label          key  needs   what it does
```

Settings that outlive a session (recent projects, whether each stage is saved
as it finishes) live in MATLAB's preference store via `raman.app.Prefs`, not
next to the code, so the suite folder stays read-only and movable. Everything
about a particular analysis still lives in its project folder.

### It learns how you work

Everyone has a way of working: this laser line, that normalisation, a Voigt
rather than a Lorentzian for the silicon standard, Poisson weights, three
restarts. None of it belongs to any one project, and setting it all again on
every new one is the sort of friction that eventually gets done wrong. So
`raman.app.Habits` watches which values you pick and offers them back as the
starting state of the next window.

**It learns from people, not from programs.** Every control is watched through
its `ValueChanged` event, which MATLAB fires for a click and not for a
programmatic assignment, so the hundred values the app sets on itself while
refreshing a picker or restoring a session teach it nothing, and no existing
callback had to be touched to add this.

Old choices decay: each new one counts 1 and everything before it is multiplied
by 0.85. Changing your mind therefore takes a handful of choices rather than as
many as the old habit took. A value picked once stays a value picked once,
three consistent choices, holding a majority, before anything is applied.

Four things it will not do:

- **Learn what belongs to the data rather than to you.** Which spectrum was on
  screen, which folder it came from, the offset a standard happened to imply,
  none of that is a habit, and none of it is recorded.
- **Override a project.** Habits are applied when the window opens; a project's
  own `settings.json` is restored after that and wins. The project knows about
  that analysis, this only knows about you.
- **Second-guess a script.** Nothing is applied when MATLAB was started in
  batch, so a script that sets four controls means those four and the defaults,
  on every machine.
- **Do any of it quietly.** *Edit ▸ What it has learned…* shows every value, how
  sure it is, how often it has seen it, and whether it is being used, with a
  switch to stop it and a button to forget the lot.

```matlab
app.Habits.report()            % what it thinks you do, and how sure
app.Habits.forget()            % throw it away
raman.app.Prefs.set("Learn", false)
```

## Changing the look

Every colour, the typeface and how each kind of control is drawn live in
**one file**: `+raman/+app/+ui/Theme.m`.

| To change | Edit in `Theme.m` |
|---|---|
| the accent (selected stage, primary buttons) | `Accent` in `colors()` |
| the sidebar | `Navy`, `NavyHi`, `NavyText` |
| the workspace and cards | `Workspace`, `Card`, `Border` |
| text colours | `Text`, `Muted` |
| the typeface | `font()` |
| how a kind of control is styled | the matching `case` in `styleOne()` |

The main window is styled once it is built (`RamanApp.build`), and every other
window the app opens is styled through `RamanApp.own`, so a new dialog gets the
look without any code of its own. A component tagged `themeSkip` is left alone.
A bold button is treated as its panel's primary action and drawn in the accent.

## What exists now

```
RamanSuite/
├── RamanSuite.m                    the launcher: path setup, then the window
├── app/RamanSuiteLauncher.m        what the Apps tab runs (calls RamanSuite)
├── ramanSuiteOnPath.m              keeps one copy of the suite on the path
├── standalone/TrackViewer/         read-only viewer for saved tracks; compiles to .exe
├── startup.m                       path setup + toolbox report, for the command line
├── RamanApp.m                      the window, the data, and a facade over the modules
├── Contents.m                      the version banner ver() reads
├── docs/CHANGELOG.md               what is in each release
├── tools/buildApp.m                package it as an installable MATLAB app
├── +raman/
│   ├── +app/                       the application itself, one module at a time
│   │   ├── Stage.m                 what every stage has in common
│   │   ├── DataStage.m             1  find and read the files
│   │   ├── CorrectStage.m          2  the correction pipeline
│   │   ├── FitStage.m              3  build a model and fit it
│   │   ├── PeaksStage.m            4  follow peaks across the series
│   │   ├── PhysicsStage.m          5  temperature dependence
│   │   ├── FiguresStage.m          6  the figure recipes
│   │   ├── Commands.m              menus and shortcuts, generated from one table
│   │   ├── ProjectIO.m             the project folder: open, restore, write
│   │   ├── Sources.m               which stage's data a fit runs on
│   │   ├── Habits.m                what this user usually picks
│   │   ├── Prefs.m                 what the app remembers between sessions
│   │   └── +ui/
│   │       ├── ParamGrid.m         peaks and backgrounds, side by side
│   │       ├── Console.m           what has been done, inside a stage
│   │       ├── CalibrationDialog.m fit the wavenumber standard, range and all
│   │       ├── BoundHandles.m      bounds you can drag on the plot
│   │       ├── RangePicker.m       a lo/hi pair picked by dragging
│   │       └── PeakDrag.m          pick a peak up and move it
│   ├── Spectrum.m                  one spectrum: x, y, units, metadata, provenance
│   ├── SpectrumSet.m               a collection: series, map, line scan or kinetics
│   ├── +io/
│   │   ├── sniffText.m             detect delimiter/header/decimal from content
│   │   ├── readText.m              read any delimited text file
│   │   ├── importers.m             reader registry (+ your own plugins)
│   │   ├── read.m                  dispatcher
│   │   ├── MetaRules.m             configurable metadata extraction
│   │   └── scanFolder.m            load a folder into a SpectrumSet
│   ├── +model/
│   │   ├── Component.m             one additive model term
│   │   ├── builtinComponents.m     21 peaks / backgrounds / continua
│   │   ├── trendComponents.m       9 models for omega(T), Gamma(T), area(T)
│   │   ├── params.m                parameter table builder
│   │   ├── fromExpression.m        build a component from a typed formula
│   │   ├── symbolsIn.m             the free parameters a formula asks for
│   │   ├── library.m               catalogue: built-ins + plugins + session
│   │   ├── register.m              add for this session
│   │   ├── get.m                   fetch by name
│   │   └── exportPlugin.m          make a component permanent
│   ├── +project/
│   │   ├── layout.m                the folder structure, declared as data
│   │   └── Project.m               the folder itself: save, settings, archive
│   ├── +peaks/
│   │   ├── track.m                 series of fits -> tracks with QC flags
│   │   ├── Tracks.m                the tracks, exclusion, legacy export
│   │   └── flag.m                  the quality checks, in one place
│   ├── +physics/
│   │   ├── anharmonic.m            Klemens / Balkanski for omega(T), Gamma(T)
│   │   ├── orderParameter.m        Landau and power-law critical fits
│   │   ├── spectralWeight.m        model-free region integral vs temperature
│   │   ├── trendFit.m              any trend model you write, fitted to any curve
│   │   ├── external.m              bring a bulk measurement onto the same axis
│   │   └── pullCurve.m …           shared input handling, weights, labels
│   ├── +figures/
│   │   ├── waterfall.m  overlay.m  the two spectra figures
│   │   ├── fitPanel.m   trendPanel.m  dualAxis.m
│   │   ├── style.m                 the journal axis style, one call
│   │   └── export.m                image + data CSV + provenance note
│   ├── +fit/
│   │   ├── Model.m                 a composite model: terms, bounds, ties
│   │   ├── fitSpectrum.m           fit one spectrum, with errors and GOF
│   │   ├── Result.m                one fit: parameters, errors, curves
│   │   ├── fitSet.m                batch fit with sequential seeding
│   │   ├── Series.m                the whole series, with its metadata
│   │   ├── seedPeaks.m             find candidate peaks in the data
│   │   ├── seedPeak.m              start values for any peak lineshape
│   │   └── autoModel.m             background + N peaks, straight from data
│   ├── +correct/
│   │   ├── darkSubtract.m          dark / background reference
│   │   ├── calibrateAxis.m         wavenumber calibration: fit the standard, shift the axis
│   │   ├── instrumentResponse.m    white-light response curve
│   │   ├── applyResponse.m         divide it out
│   │   ├── boseCorrect.m           thermal population factor
│   │   ├── normalize.m             7 normalisation conventions
│   │   ├── asSpectrum.m            coerce file/matrix/Spectrum
│   │   └── matchGrid.m             interpolate a reference, warn on extrapolation
│   ├── +util/
│   │   ├── fadf.m                  Faddeeva function (Abrarov & Quine)
│   │   └── struct2str.m            provenance rendering
├── userlib/                        your own components and readers go here
└── tests/
    ├── validate_legacy_chain.m     reproduces the previous pipeline exactly
    ├── test_fit_engine.m           31 checks against data with known answers
    ├── test_fit_app.m              54 checks driving the Fit stage as a user
    ├── test_physics.m              42 checks on tracking, physics and figures
    ├── test_stages_app.m           29 checks driving stages 4-6 as a user
    ├── test_project.m              28 checks that output lands where promised
    ├── test_app_shell.m            32 checks on the modules, menus and shortcuts
    ├── test_sources.m              26 checks on which data a fit runs on
    ├── test_data.m                 51 checks on stages 1-2 and what they write
    └── test_habits.m               13 checks on what it learns, and what it will not
```

## Where everything is saved

Pick a **project folder** once, from the bar at the top of the window, and every
stage writes into it in a fixed structure. Nothing else has to be decided, and
nothing lands somewhere you have to remember.

```
<your project>/
  project.json                    when it was made, and by what
  measurement conditions.csv      laser, grating, filter, acquisition: the master file
  Settings/session.json           what the window had set, reloaded on open
  01 Raw Data/
    settings.json                 source folder, pattern, sort, offset, normalisation
    data/                         exactly what was read, one .txt per spectrum
    data offset/                  the same, with the waterfall offset baked in
    normalized/                   normalised, by whichever convention was chosen
    normalized offset/            normalised and offset
    data/metadata.csv             what was parsed out of the filenames, and
                                  what each spectrum was saved as
  02 Data Corrected/
    01 dark subtracted/           each step's own output, plus the settings used
    02 si corrected/
    03 filter corrected/
    04 bose corrected/
    05 normalized/                normalised after the corrections, if that was asked for
    calibration/                  the standard, the line fitted to it, and the figure
    final/                        the end of the chain, with the whole chain named
    references/                   the dark, white, its dark, Si and response curve
  03 Fitting/
    settings.json  model.json     the range, weights, solver, and the model itself
    parameters/                   gof.csv  params.csv  peaks.csv
    per spectrum/                 x, y, fit, each component, residual, one per file
    peaks/                        tracks.csv  qc.csv
    peaks/aggregated/             one file per peak, in the old Aggregated_Peaks layout
  04 Physics/
    anharmonic/  order parameter/  spectral weight/  external/
  05 Figures/
    01 Raw Data/  02 Data Corrected/  03 Fitting/  04 Physics/
                                  each figure in its own folder: image, CSV, note
  06 Report/
  Archive/
    2026-08-27_2240/              output a later run replaced, same structure inside
```

**Saved files are named after the measurement, not after the file it arrived
in.** A temperature series becomes `11K.txt`, `80K.txt`, `160K.txt`, and the
display variants add a suffix, so one measurement has one name in all four
folders and they line up row for row:

```
01 Raw Data/data/11K.txt   data offset/11K_offset.txt
           normalized/11K_norm.txt   normalized offset/11K_norm_offset.txt
```

A pressure, a field or a position is used the same way when there is no
temperature; with none of them the spectrum keeps the name it was read under,
and two spectra at the same value get `_2`, `_3` rather than overwriting each
other. The original filename and everything parsed from it stay in
`metadata.csv`, in a `SavedAs` column, which is how a folder read back later
recovers metadata that renaming would otherwise have thrown away.

Four rules hold everywhere in it:

- **Every folder of data has a `settings.json` beside it** saying what produced
  its contents, the reference file that was subtracted, the constant used, the
  fit range, the weighting. A folder of numbers with no record of how it was
  made is the thing this whole suite exists to stop.
- **The window's own state is saved too**, so reopening a project offers to put
  your values back in the boxes.
- **Nothing is silently overwritten.** A second run that would land on the
  first asks: keep the old one in `Archive/`, dated and with the same structure
  inside, or replace it. Set `app.OverwritePolicy` to `"archive"` or
  `"replace"` to run a whole pipeline from a script without stopping.
- **Nothing is written quietly.** Every save names its folder in the footer, as
  a link that opens it, and goes into the session log, `log` in the footer, or
  `app.eventTable()` from the command line. A save you cannot see is a save you
  cannot check.

The structure is declared as data in one file, `raman.project.layout`, and
nothing anywhere builds a path by joining strings, so changing a folder name
is one edit and cannot leave anything pointing at the old place.

```matlab
P = raman.project.Project("D:\work\TbFeO3 2025", Create=true);
P.build();                          % make the whole structure
P.tree                              % what is there, and how many files
P.saveSet(S, "corrected.bose", Settings=s);
P.archive("fit")                    % move the fitting output aside, dated
P.archives                          % what has been superseded, and when
```

## The data model

One class covers every measurement kind. A `SpectrumSet` is a shared wavenumber
grid, an `nSpectra × nPoints` matrix of intensities, and a metadata table with
arbitrary named columns:

| measurement | metadata columns |
|---|---|
| temperature series | `Temperature` |
| line scan / depth profile | `Position` or `Z` |
| 2D map | `X`, `Y` → `.cube()` reshapes to `(nY, nX, nPoints)` |
| kinetics | `Time` |
| single spectrum | a set of length 1 |

Nothing in the class knows which it is holding. Analyses call
`requireVar("Temperature")` and fail with a readable message listing what the set
*does* have. Ragged sets (different grids) are supported and `regrid()` puts them
on a common axis using only the overlap, so nothing is extrapolated silently.

## Reading files

Layout is detected from content, not declared. Tab, comma, semicolon,
whitespace and pipe delimiters; `#`/`%`/`//` comment blocks; instrument
preambles; header rows; European decimal commas; CRLF; UTF-8 BOM; descending
axes; multi-column exports.

```matlab
s = raman.io.read("spectrum.txt");                 % auto
s = raman.io.read("wide.csv", XColumn=1, YColumn=3);
fmt = raman.io.sniffText("odd.dat")                % inspect the detection

[S, report] = raman.io.scanFolder("data/", Pattern="*.txt", SortBy="Temperature");
```

Always read `report`. It lists every file considered and why any was skipped:
a folder that quietly loads 18 of 19 spectra is the classic way an analysis goes
wrong.

### Metadata from filenames

Every lab names files differently, so the extraction rules are data, not code.

```matlab
R = raman.io.MetaRules.default();
R.preview("data/")            % table: file -> parsed variables. CHECK THIS.

R = R.add("Pressure", "(\d+(?:\.\d+)?)\s*GPa", Unit="GPa");
R = R.add("Sample",   "^([A-Za-z]+)_", Type="string");
R.save("myrules.json");
```

Defaults cover temperature (including `11_6K` → 11.6), laser wavelength,
grating, exposure, ND filter, power, position, pressure, field, time and
polarization. Rules likely to fire spuriously (`Objective`, `Field`, `Grating`)
ship disabled.

**In the window.** *Metadata rules…* on stage 1 is the same list, editable. Every
column can be changed, rules can be added and removed, and **Test** shows what
the set makes of the files actually in the folder before you commit to a rescan.
A rule set can be saved to JSON and loaded again, so a lab's naming convention
is written once and shared.

Writing one, in full: say the files are `YMO_scan3_45deg_11K.txt` and the angle
is wanted.

| Var | Source | Type | Enabled | Pattern |
|---|---|---|---|---|
| Angle | name | double | ✓ | `(\d+(?:\.\d+)?)\s*deg` |

The brackets are the part that is kept; everything outside them only has to
match. `\d` is a digit, `\d+` one or more of them, `(?:\.\d+)?` an optional
decimal part, `\s*` any spaces. Source is where to look: `name` (the filename),
`path` (the folders above it) or `header` (the first lines of the file).

**When a rule gets one file wrong, fix the file, not the rule.** Every cell of
the metadata table is editable: type the right temperature in and it goes
straight into the set the later stages read. A number typed into a numeric
column that is not a number is refused and the cell put back, rather than being
stored as a silent `NaN` that later reads as "this spectrum has no temperature".

### The master file

What was the same for every spectrum is nowhere in the data: the laser, the
grating, the objective, the slit, the acquisition time, the accumulations, the
filter. *Measurement conditions…* on stage 1 records it once, as
`measurement conditions.csv` at the root of the project, rewritten whenever the
raw data is saved and read back when the project is opened. Fields can be added
to the supplied list.

### Readers for other formats

`.l6s`, `.wdf`, `.wip`, `.spc`, `.jdx`, `.spe` and OPUS are **registered but not
implemented**, they fail with a specific message naming the export workaround
rather than a parse error. To add one, drop `reader_*.m` into `userlib/`; see
`help raman.io.importers`.

## Models

30 built-in components. 21 for spectra: `gaussian` `lorentzian` `voigt` `pseudoVoigt` `fano`
`dho` `breitWigner` · `constant` `linear` `quadratic` `cubic` `qepDrude` `mfl`
`expTail` `powerLaw` `constPower` `boseTail` · `logisticPlateau` `sigmoidEdge`
`stretchedExp` `gaussianHump`.

Nine more have kind `"trend"`: they are functions of **temperature**, not
wavenumber, and are what the physics stage fits: `klemensShift` `klemensWidth`
`balkanskiShift` `balkanskiWidth` `landauOP` `powerLawOP` `linearT` `constantT`
`expDecayT`. They are ordinary components, fitted by the same engine, so they
get bounds, ties, errors and at-bound flags for free; the kind only keeps them
out of the spectral component picker.

```matlab
raman.model.library(AsTable=true)     % the catalogue
c = raman.model.get("voigt");
c.preview()                           % plot it at its defaults
```

### Your own background function

Three routes, in increasing permanence.

**1: a typed formula.** Every symbol that is not `x`, a constant, or a function
being called becomes a fitted parameter, in order of first appearance, the `a`
in `a*gamma(x)` is a parameter, the `gamma` is not. `*` `/` `^` are vectorised
for you. This is the route the app's custom-component dialog uses; only
mathematical syntax is accepted, so a formula box can never become an `eval`
console. `raman.model.symbolsIn` answers the same question on its own, which is
how the dialog keeps the Defaults, Lower and Upper boxes cut to the length the
formula currently asks for as you type it.

```matlab
c = raman.model.fromExpression("background", "myTail", ...
        "A*exp(-x/tau) + c0", ...
        Defaults=[500 150 20], Lower=[0 1 0], Upper=[1e5 1e4 1e4]);
c.preview(linspace(0,800,500)');
raman.model.register(c);              % available this session
```

**2: a hand-written function**, when you want something a formula can't say:

```matlab
c = raman.model.Component( ...
    Name   = "myTail", ...
    Kind   = "background", ...          % "peak" | "background" | "continuum"
    Fcn    = @(p,x) p(1)*exp(-x/p(2)) + p(3), ...
    Params = raman.model.params(["A" "tau" "c0"], [500 150 20], ...
                                [0 1 0], [1e5 1e4 1e4]), ...
    Guess  = @(x,y) [max(y) 150 min(y)], ...   % optional, seeds from the data
    Description = "Exponential tail on a pedestal");
raman.model.register(c);
```

**3: a permanent plugin.** `exportPlugin` writes readable MATLAB you can edit
and share; a colleague just drops the file in their own `userlib/`.

```matlab
raman.model.exportPlugin(c);          % -> userlib/bg_myTail.m
```

Files named `bg_*.m`, `peak_*.m` or `cont_*.m` in `userlib/` are discovered
automatically. **A user plugin overrides a built-in of the same name**, so any
supplied component can be replaced without editing the app.

Components are validated on construction: bad kind, missing parameters,
defaults outside bounds, wrong `Fcn` signature, non-vectorised output, complex
output, each with a message naming the component and the fix.

## Corrections

```matlab
s = raman.correct.darkSubtract(s, dark);
s = raman.correct.calibrateAxis(s, Reference=si, Known=520.7, Method="voigt");  % or Known=[520.7 1332.5], Model="linear"
R = raman.correct.instrumentResponse(white, Dark=whiteDark, DarkFit=4);
s = raman.correct.applyResponse(s, R);
s = raman.correct.boseCorrect(s, Temperature=11);                % or from metadata
s = raman.correct.normalize(s, Method="area", Region=[100 800]);
```

Every one accepts a `Spectrum` or a whole `SpectrumSet`, and appends to
`s.history`; `s.historyTable()` renders it.

In the window each of these is a step down stage 2 with **its own Apply, its own
Save, and its own folder**: dark subtracted, Si corrected, filter corrected,
bose corrected, normalized, and `final/`. Normalisation comes last, because it
is a statement about the spectra you are going to compare rather than a
correction to them, and it is optional in exactly the same way as the rest,
which is what lets stage 3 fit the normalised data, or the Bose-corrected data
underneath it, without either being recomputed.

**A pipeline is a convenience, not a contract.** Plenty of measurements need a
dark subtraction and nothing else, or a Bose factor and nothing else. So every
step runs on its own (press its **Apply**) and under each one a line says
what it is about to read:

```
[x] Bose thermal factor              [Apply] [Save]
    from   (follows: 2  Si calibrated)      ▾
```

That entry follows the chain: the nearest step above that is ticked and has
been run, or the stage input when there is none. Open the picker and it lists
every dataset in the project instead, so a step can be pointed anywhere,
deliberately, and visibly. **Apply all ticked** runs the ticked steps in order,
each on the last one's output, which is exactly what pressing Apply down the
list would do.

### The wavenumber standard

Spectrometers drift, so the axis is calibrated against a line whose position is
known: Si at 520.7 cm⁻¹, diamond at 1332.5. Measure the standard in the same
session, *Pick* it as the standard, choose a **shape**, and press **Fit Si…**.

That opens a **fitting window**, not a picture. Drag a range across the plot
(or type it, or press *Peak*), choose the lineshape, press *Fit*, and look at
the residual before believing anything: a calibration is a fit, and a fit whose
range you cannot see is a number you have to take on trust. What lies outside
the fitted range stays on screen in grey, because a line found in a window you
chose badly looks exactly like one found in a window you chose well.

The line is **fitted**, not read off the highest pixel, which quantises the
answer to the detector's step and is the usual reason a calibration comes out
suspiciously round. The lineshapes are the model library's own, so anything you
wrote yourself can be used here as well:

| shape | what it says |
|---|---|
| `lorentzian` | the intrinsic line, and the right default |
| `voigt` | that convolved with the spectrometer's Gaussian response |
| `gaussian` | a resolution-limited line |
| `pseudoVoigt` | the cheap approximation to the Voigt |
| `centroid`, `max` | no fit at all, for comparison |

The window reports the centre **with its standard error**, the FWHM measured off
the fitted curve, and R²:

> `voigt over [512 530]:  centre 519.846 +- 0.003 cm^-1,  FWHM 3.402,  R^2 0.99982`
> `Known 520.7, so every spectrum's axis moves by +0.854 cm^-1.`

Then four buttons do the four things you would want:

| | |
|---|---|
| **Use this offset** | the shift goes into the pipeline, ticking the calibration on |
| **Save to the project** | parameters, the curve behind the plot, and the figure |
| **To the workspace** | `siCal` and `siFit` at the command line |
| **Close** | |

*Save to the project* writes into `02 Data Corrected/calibration`, beside the
folders every other step writes:

```
02 Data Corrected/calibration/
  Si_520 calibration parameters.csv   every fitted parameter with its error
  Si_520 calibration curve.csv        x, data, fit, each component, residual
  Si_520 calibration.png              the figure, at 300 dpi
  Si_520 calibration_about.txt        what produced it
  settings.json                       shape, known, found, error, range, R2
```

A line fitted to ±0.003 cm⁻¹ on a 0.2 cm⁻¹ grid is the point of doing this at
all: `max` on the same data can only ever answer in multiples of the pixel.

```matlab
[~, cal] = raman.correct.calibrateAxis(si, Reference=si, Known=520.7, ...
               Method="voigt", Window=[512 530]);
cal.found      % 519.8465, where the spectrometer put it
cal.error      % 0.0027
cal.offset     % +0.8535, what every spectrum is out by
cal.fit{1}.plot
S = raman.correct.calibrateAxis(S, Offset=cal.offset);
```

Typing a number into the offset box instead skips the fitting entirely, and
ticking the box with a standard picked but the offset left at zero fits it for
you when Apply is pressed. Either way, `02 Data Corrected/02 si corrected`
records the shape used, where the line was found, its error and the R² of that
fit, a shift of 0.85 cm⁻¹ means nothing on its own; a shift of 0.85 from a
line fitted to ±0.003 does.

### Saving

Saving works as it does in stage 1: **a Save beside each step** writes that
step's folder and nothing else, *Save all* writes every step that has been run
plus `final/`, and each is announced in the footer and in the stage's own
**What has been done** console. The settings written beside a step are the ones
that produced it, not whatever the boxes say when the button is pressed, so
saving the Bose folder an hour later still records the run it came from.

**Input** at the top of the stage names the stage-1 folder the corrections read
`01 Raw Data/data` by default, with *Reload* to read it from disk again,
discarding the copy held in memory. The "before" plot shows that input and is
titled with it, and the "after" plot is titled with the step stage 3 will fit,
so the two panels can never be mistaken for a different pair.

Two defaults are deliberately *not* what the previous scripts did:

- **`darkSubtract` does not clip negatives.** Clipping biases the noise floor
  upward and corrupts any later integration or weak-background fit. Pass
  `ClipNegative=true` for display only.
- **`boseCorrect` applies only the population factor.** The extra `ω` and `ω⁴`
  factors are off unless requested, since which convention you want depends on
  the comparison being made.

## Fitting

### Which data is fitted

Stage 1 and stage 2 each leave their output behind under its own name and in its
own folder, and the **Source** picker at the top of stage 3 says which of them
the fit runs on. It is not "whatever the pipeline produced last": raw, dark
subtracted, Si calibrated, filter corrected, Bose corrected, normalised and the
end of the chain all stay available, and moving between them replots and refits
without anything being recomputed.

**The Bose-corrected data is the default** whenever it exists. Intensities
compared between temperatures have to have the thermal population divided out
first, so that is what a temperature series should normally be fitted on; when
there is no Bose step the choice falls back down the chain, ending at the raw
data. *Folder…* fits a folder that is not one of this project's own stages.

Choosing a source sets what the whole rest of the window works on, and the key
and the folder go into `03 Fitting/settings.json`, so the results say which
spectra produced them. Reopening a project fills the picker from the folders on
disk and reads the spectra back the moment one is chosen, the corrections you
ran last week are selectable today without rerunning them.

```matlab
app.Sources.labels()                     % what is on offer
app.Sources.select("corrected.bose");    % the default
S = app.Sources.current();               % the SpectrumSet behind it
```

A model is a **sum of terms**. Each term is one component from the library
(built-in, plugin or one you wrote this session), with a short label, its own
start values, bounds, fixed flags and ties. Parameters are named
`label.param`, so `ph1.xc` means exactly one number anywhere in the app.

```matlab
M = raman.fit.Model();
M = M.add("lorentzian", Label="ph1", P0=[195 500 8]);
M = M.add("lorentzian", Label="ph2", P0=[233 300 12]);
M = M.add("quadratic");
M = M.setParam("ph2.w", Tie="ph1.w");        % one shared width
M = M.setParam("ph1.xc", Lower=190, Upper=200);

R = raman.fit.fitSpectrum(s, M, Range=[150 400], Weights="poisson", MultiStart=5);
R.plot;  R.paramTable;  R.peakTable
```

Or let the data propose the model and edit it from there:

```matlab
[M, seeds] = raman.fit.autoModel(s, Range=[150 400], Peaks=3, Shape="voigt");
```

**Fixed vs tied.** A fixed parameter is held at its start value; a tied one is
forced equal to another. Both are handled by *reducing the parameter vector
before the solver sees it*, so a tie removes a degree of freedom rather than
adding a penalty term, and the reported errors, dof, χ²ᵣ and AIC all count the
same number of free parameters.

**Errors** come from the covariance matrix `(JᵀJ)⁻¹·SSE/(n−nFree)` with `J` the
Jacobian of the weighted residual at the solution. A tied parameter reports the
error of the parameter it follows. A parameter that finished **on a bound** has
no meaningful error, so it is returned as `NaN` and flagged `AT BOUND`, that
flag is the most useful line in the table, because a peak pinned to a bound is
a model problem, not a fit.

`peakTable` measures centre, height, FWHM and area **off the fitted curve**
rather than reading them off parameters, so those four columns mean the same
thing for a Lorentzian, a Voigt, a Fano, a DHO and a lineshape you invented,
whose `A` may be a height, an area or neither.

**Solver.** `lsqnonlin` when the Optimization Toolbox is present; otherwise a
bounded Nelder-Mead (the usual sin/sqrt transform) so a fit still runs on a
bare MATLAB. `MultiStart=n` repeats from jittered starts and keeps the best,
which is the cheapest defence against a local minimum.

### A whole series at once

```matlab
F = raman.fit.fitSet(S, M, Range=[150 400], Order="asis", Seed="previous");
F.peakTable                    % one row per peak per spectrum, metadata attached
F.trend("ph1", "Centre")       % centre vs Temperature, with error bars
F.gofTable                     % R², convergence, at-bound count, per spectrum
F.write("out/")                % the three tables as CSV
```

Each fit is seeded from the previous solution. That is the point: neighbouring
spectra look almost identical, so the last answer is a far better guess than any
default, and it is what keeps a label attached to the same physical mode all the
way along instead of two peaks swapping identity in the middle. `Order="outward"`
starts from one well-behaved spectrum (usually the lowest temperature, where the
peaks are sharpest) and walks both ways from it.

A spectrum that fails to fit **keeps its row**, with NaNs and the reason in
`gofTable`, rather than disappearing. A series that quietly returns 17 of 20 fits
is how a trend line acquires a kink that is not in the sample.

### In the window

Stage 3 is the same thing with the typing done for you: pick a component and
**Add term**, or **Auto-model** to have one proposed; tick *click adds a peak*
and click the plot to place peaks by eye; edit Value / Lower / Upper / Fixed /
Tie directly in the parameter grid: peaks in one section, backgrounds and
continua in another, because a centre and a width belong to a mode while a
polynomial coefficient belongs to the instrument; **Fit this spectrum**, then
**Fit all**.
The fit, its components and the residual are drawn live, and **Results
tables...** gives the goodness-of-fit, peak and parameter tables plus a trend
plot against whatever variable the series runs in.

Peaks and backgrounds are picked from **separate lists**, because a lineshape
and a baseline are different decisions and neither should be a needle in the
other's haystack. **New component...** builds one from a typed formula
(`raman.model.fromExpression`) and registers it for the session, a background
of your own is written exactly as a peak is, and lands in the background
picker, marked *(yours)*. Only mathematical syntax is accepted, so the box
cannot become an `eval` console.

```matlab
% the same thing without the window
c = raman.model.fromExpression("background", "myTail", ...
        "A*exp(-x/tau) + c0", Defaults=[500 150 20], Lower=[0 1 -Inf]);
raman.model.register(c);            % this session
raman.model.exportPlugin(c);        % or permanently, into userlib/
```

### Picking a peak up

Press on a component's curve and drag: the peak follows the mouse. Sideways
moves its centre, up and down its height, and it keeps the offset you grabbed
it at, so it does not jump to the cursor when you take hold of a flank rather
than the apex.

The drag obeys what the model already says. A bound stops the peak dead at it,
so the bound markers below and this are the same conversation from two ends. A
parameter that is `Fixed` does not move at all, so pinning a centre and then
dragging changes only the height. Which parameters move is read off the
component rather than hard-coded, so a background with no centre cannot be
picked up and its curve stays inert.

Nothing is written into the model until the mouse comes up, so a drag costs one
evaluation of the model per mouse move and no replot. While *click adds a peak*
is ticked the curves let the press through instead, that is a mode, and
placing a new peak wins.

### Bounds on the plot

Selecting a row in the parameter grid does two things. The term that row
belongs to is drawn heavy and filled while every other component fades to a
dotted line, so with four Lorentzians on screen there is no doubt which one is
being edited. And that parameter's Lower and Upper appear on the plot as two
markers you can drag; let go and the value is written back into the model,
exactly as if it had been typed into the grid. The *drag bounds* tick box above
the plot turns the markers off.

What a bound looks like follows from what the parameter means:

| Parameter | Drawn as | Dragging it |
|---|---|---|
| a centre (`xc`, `w0`) | a vertical line at the bound | sets the bound to the position under the cursor |
| a width (`w`, `wG`, `Gamma`) | a vertical line at the half-maximum edge that width allows, with its mirror on the other flank | sets the FWHM to twice the distance from the centre |
| a height (`A` where it is a height) | a horizontal line at the top of the peak that height allows, sitting on whatever the rest of the model contributes there | sets the height above that baseline |

A bound at ±Inf, or one dragged out of view, is parked against the edge of the
axes as a dotted line and can be pulled back into range. A lower bound cannot
be dragged past its upper, or the other way round, and a drag is confined to
the visible window so the mouse leaving the axes cannot fling a bound to an
absurd number. Pan and zoom are suspended for the duration of a drag and handed
back on release.

Which role a parameter plays is read from the component's own parameter table
(its name, unit and description), so a component you wrote yourself gets the
same handles without doing anything. A parameter with no place on the plot (a
Fano `q`, a polynomial coefficient, an integrated area) draws no markers rather
than misleading ones; edit those in the grid.

### Ranges picked on the plot

Several stages ask for a lo/hi pair over the wavenumber axis: the window the
fit runs in, the window a figure is drawn over. Typing two numbers to say
"that peak, there" is the wrong instrument, so a range is registered once with
`attachRange` and gets two things for free.

**Pick.** Press the *Pick* button beside the pair, then drag across the plot.
The drag becomes the range and the button releases itself. A click that is not
a drag is ignored, so the range cannot be wiped out by a stray press.

**Draggable edges.** Where the plot shows more than the range itself, the range
is drawn as two edges with the excluded data shaded behind them, and either
edge can be dragged. The Fit stage does this: its plot deliberately runs a
little wider than the fit range, so what the fit is being denied is visible
rather than merely cropped away, and the edges land inside the axes where they
can be grabbed. The Figures stage takes only the Pick half, there the range
*is* the figure's x limits, so there is no exterior to show and the preview has
to keep matching what gets exported.

Adding this to another stage is one `attachRange` call and nothing else. The
spectral-weight region in stage 5 still uses its two fields: it is a window in
cm⁻¹, and the plot on that stage runs in temperature, so there is nothing there
to drag along.

## Peak tracking

Sequential seeding in `fitSet` already keeps a label attached to one mode all
the way along a series. `raman.peaks.track` **checks that claim** and says where
it breaks, a different job, and the one that has to happen before any physics
is fitted to the numbers.

```matlab
K = raman.peaks.track(F);
K                      % 18 rows, 2 tracks against Temperature, 1 flagged
K.qc                   % only the flagged rows, with the reason
K.plot("p1", "FWHM")
K = K.exclude(K.Data.Flag);          % drop them, deliberately
[T, w, dw] = K.curve("p1", "FWHM");  % straight into raman.physics
```

Each row carries the derived centre / height / FWHM / area **with errors**, plus
every fitted parameter of that term (`xc`, `A`, `wG`, `wL`, …) with its own
error, beside the metadata. Flags raised:

| flag | what it means |
|---|---|
| `not fitted` / `not converged` | the spectrum has no usable result |
| `at bound` | some parameter of this term finished pinned |
| `low R2` | the whole-spectrum fit is below threshold |
| `jump` | the centre moved far more between neighbours than usual, the signature of two peaks swapping identity |
| `big error` | the centre error is far above this track's own typical error |
| `narrow` | the FWHM collapsed relative to the track median |

Every threshold is compared **within a track**, not globally: a 2 cm⁻¹ step is
nothing for a broad magnon band and enormous for a sharp phonon.

**A flag never removes a point.** `exclude` does, and only when you call it, so
the decision to drop data stays visible in the script instead of buried in a
threshold. `K.write("out/")` saves the long table, the QC rows, and one file per
peak in the old `Aggregated_Peaks` layout, two header lines, then temperature
and each parameter with its error, so the earlier Klemens and order-parameter
scripts keep working against output from this app.

## Physics

Every model here is fitted by the **same engine as a spectrum**. A temperature
dependence is a `raman.fit.Model` of `"trend"` components, so it comes back as
an ordinary `raman.fit.Result`: parameters, standard errors, confidence
intervals, at-bound flags, R², and the same `plot` and export paths.

```matlab
Rw = raman.physics.anharmonic(K, "p1", "Centre", Range=[175 300]);
[Rg, p] = raman.physics.anharmonic(K, "p1", "FWHM", Omega0=Rw.P(1));
p.G0, p.G0_err, p.A, p.A_err
```

**ω₀ is not fitted against a linewidth.** `Γ(T) = Γ₀ + A[1 + 2/(e^u − 1)]` with
`u = hcω₀/2kT` cannot separate `A` from `ω₀` given only linewidths, so the width
models ship with `w0` **fixed**, defaulting to the coldest measured centre of
the same track, and better still to the value from the frequency fit.
`FreeOmega0=true` overrides it, and then `R.correlation` shows why you probably
should not have.

`Range` restricts the **fit**, not the model: points outside it stay in the
result and the fitted curve can be evaluated anywhere, which is what draws a
solid line over the fitted window and a dotted one beyond it.

### Critical behaviour

```matlab
W = raman.physics.spectralWeight(S, Region=[180 232], Baseline="linear", ...
                                 Reference=300);
R = raman.physics.orderParameter(W, "", "Delta", Model="landau");
```

`landauOP` fits `I(T) = A(Tc − T)^{2β} + C` for a quantity that goes as M²;
`powerLawOP` fits `M(T) = M₀(1 − T/Tc)^β + C` for one linear in M.

This is where a fit will lie to you, so it is worth being blunt about the two
ways it does:

- **Correlated parameters.** Tc, β, A and C trade against each other. A fit at
  R² = 0.999 can still put 50% on β, which is exactly what the earlier Landau
  fit in this project found (β = 0.14 ± 0.08). `R.correlation` is the check, and
  the Physics stage prints a note whenever two parameters exceed 0.98.
- **Data that stop below the transition.** Fed the low-temperature half of a
  curve whose true Tc was 175 K but cut off at 120 K, the model returns
  **Tc = 118.3 ± 0.3 K at R² = 0.99992**, precise, confident and wrong. So the
  fit warns whenever fewer than three fitted points lie above the Tc it found.
  That warning is the result, not a nuisance.

### Spectral weight

The model-free counterpart to fitting: integrate a window of every spectrum. It
works where a fit will not: an overdamped continuum, a two-magnon band, a
feature with no defined lineshape. The cost is that whatever else sits under the
window is counted too, which is what `Baseline` is for (`"none"`, `"linear"`, or
`"endpoints"`, which averages a few points at each end so noise on one endpoint
cannot tilt the baseline). `Reference` subtracts a chosen temperature and adds
`Delta` and `RelPct` with propagated errors.

### Your own temperature dependence

The functions above each answer one question. `raman.physics.trendFit` answers
whichever one you write down: **you supply the model, the pipeline supplies the
data.** It takes any component of kind `"trend"` (built in, or typed in) and
fits it to a curve the app has already produced, returning the same
`raman.fit.Result` everything else returns. The figures, the parameter tables,
the error bars and the project writer all work on it without knowing the model
was yours.

```matlab
c = raman.model.fromExpression("trend", "arrhenius", ...
        "w0 - A*exp(-Ea/(8.617e-5*x))", ...
        Defaults=[500 20 0.05], Lower=[0 0 0], Upper=[Inf Inf 5]);
raman.model.register(c);

R = raman.physics.trendFit(tracks, "lorentzian1", "Centre", ...
        Component="arrhenius", Range=[0 300]);
```

`x` is whatever the curve runs in: temperature, field, pressure. Every other
symbol becomes a fitted parameter, in the order it first appears. `Fix` holds
named parameters, `Start` seeds them, `Weights` and `Range` behave as they do
everywhere else. A lineshape passed as `Component` is refused rather than
quietly fitted against temperature.

In the window: stage 5, **Analysis → Custom - your own trend model**, then pick
any trend model in the list, or **New model...** to write one. The data comes
from the peak tracks or the spectral weight, whichever the *Source* says, the
same tables that were written into the project folder.

### Comparing with a bulk measurement

```matlab
E = raman.physics.external("chiEmupermol.txt", Onto=W.Temperature, ...
                           RefValue=0.0472);   % or Invert=true for a 1/chi file
```

Interpolation onto the Raman temperatures is explicit and on the record: which
file, which column, inverted or not, and how far outside its own range it was
asked to go. Points beyond that range come back **NaN** rather than
extrapolated, because extrapolating a susceptibility past its data is how a
comparison figure acquires a feature the sample never had.

## Figures

Five recipes, each returning both the axes and **the numbers plotted**:

| recipe | what it is for |
|---|---|
| `waterfall` | the whole series offset up the page, coloured by a variable |
| `overlay` | a handful of temperatures over a narrow window, optionally normalised, the softening argument |
| `fitPanel` | one spectral fit with its components and residual |
| `trendPanel` | a tracked quantity with its physics fit, solid over the fitted range and **dotted outside it** |
| `dualAxis` | Raman on the left, a bulk measurement on the right |

```matlab
[ax, d] = raman.figures.waterfall(S, Range=[240 450], Offset=600, ...
                                  ColorBy="Temperature");
raman.figures.export(ax, "Figures/Fig1_waterfall", Data=d, ...
                     Resolution=1200, Size=[6 4.5]);
```

`export` writes the image (PNG and PDF by default), the data as CSV, and a note
recording the recipe, the corrections the data went through, and the fitted
constants. The CSV is not a courtesy: a figure whose numbers cannot be recovered
is not reproducible, and a year later it is the CSV, not the PNG, that answers
the question.

`raman.figures.style(ax)` applies the journal axis style (Times New Roman,
ticks in, minor ticks, box, `Layer="top"`) to any axes, including one you drew
yourself.

The dotted-outside-the-fit-range rule in `trendPanel` is the one worth insisting
on: an anharmonic fit made above 175 K and drawn as a single continuous line
down to 10 K silently claims a measurement that was never made.

## Validation

### The analysis pipeline

The only way to know a fit engine is right is to fit something whose parameters
you chose yourself, so every suite is synthetic, with a fixed noise seed.

```matlab
>> test_fit_engine        % 31 checks: the fitting library
>> test_fit_app           % 54 checks: the same work through the window
>> test_physics           % 42 checks: tracking, physics models, figures
>> test_stages_app        % 29 checks: stages 4-6 through the window
>> test_project           % 28 checks: output lands where the structure says
>> test_app_shell         % 32 checks: the modules, menus and shortcuts
>> test_sources           % 26 checks, which data a fit runs on, and the formula box
>> test_data              % 51 checks: stages 1-2: metadata, rules, folders, calibration
>> test_habits            % 13 checks; the learned defaults, and their guards
```

**Result: 306/306.** What they pin down, rather than merely exercise:

| check | result |
|---|---|
| single peak recovered from noisy data | xc 195.013 (planted 195), w 12.008 (12) |
| three overlapping peaks | centres to <0.05 cm⁻¹, none on a bound |
| a tie removes one free parameter | 6 free of 7; tied values and errors identical |
| a fixed parameter | held exactly, not counted in dof, zero error |
| standard errors vs noise | 4× the noise gives 3.97× the error |
| `peakTable` off the curve | FWHM 12.009 from a fit that never had a "FWHM" |
| `seedPeak` across 7 lineshapes | worst height error 0.0% |
| a mode softening 0.04 cm⁻¹/K over 11 spectra | tracked to 0.023 cm⁻¹ |
| the same series through the app | slope recovered as −0.0400 cm⁻¹/K |
| fminsearch fallback vs `lsqnonlin` | identical to 4 decimals |
| a peak bounded away from its true centre | flagged `AT BOUND`, error `NaN` |
| planted Klemens constants, from ω(T) alone | ω₀ 340.498 (340.5), C 2.402 (2.4) |
| the same, from raw spectra through fit → track → physics | ω₀ 350.005 (350), C 2.202 (2.2), Γ₀ 2.04 (2.0), A 2.77 (2.8) |
| a planted Landau transition | Tc 175.00 (175), β 0.2496 ± 0.0014 (0.25) |
| a transition outside the data | flagged, and shown to look convincing anyway |
| `spectralWeight` against an analytic area | 500 400 300 200 150 120, exactly as planted |
| a planted identity swap | flagged as a 39.9 cm⁻¹ jump against a 0.01 typical step |
| the legacy per-peak export | reads back with `readmatrix(…, NumHeaderLines=2)` |
| a whole pipeline into a project folder | every stage's files and settings where the structure says |
| reopening that project | 64 control values restored, stale ones skipped |
| a second run over the first | archived dated, structure intact, new run in place |

The last few rows are the ones worth keeping: the engine is expected to *report*
a bad model, not to rescue it, and the loudest failures (a peak on a bound, a
swapped identity, an unbracketed Tc) are all tested for the warning, not just
for the number.

### The correction pipeline against the legacy scripts

`tests/validate_legacy_chain.m` rebuilds the Bose-corrected spectra from the raw
archives and compares them point-by-point with the files the previous scripts
produced.

**Result: 18 of 20 spectra reproduce the legacy output to ~10⁻¹⁵ relative**,
machine precision. Two findings came out of the mismatches:

- **20 K** was produced from `..._20K_1.txt` (the repeat), not `..._20K.txt`.
  Recovered provenance; reproduces exactly.
- **11 K cannot be reproduced from any raw + dark combination in the archives**
  (best 7.6×10⁻⁴). Its processing route differs from the other 19. This is the
  lowest-temperature point and therefore the most load-bearing one in any
  order-parameter or softening analysis, worth resolving before it is used again.

Two legacy behaviours are reproducible but not the default, and both are
documented as options rather than silently inherited:

- `instrumentResponse(SmoothStage="after")`: the original smoothed *after*
  imposing the plateau, rounding off the plateau corner. Default is `"before"`,
  which is what smoothing is actually for.
- `boseCorrect(HCoverKB=...)`: the original used rounded constants giving
  hc/k_B = 1.43834 rather than the CODATA 1.4387769. A 3×10⁻⁴ error in the
  exponent, invisible at 10 K, reaching ~10⁻³ in corrected intensity at 300 K,
  enough to bend a spectral-weight-versus-temperature curve.

The original also applied the response curve **by array index** while the
spectra had been shifted +0.53 cm⁻¹ and the response had not, so each point was
divided by a response 0.53 cm⁻¹ away. `AlignBy="index"` reproduces that;
`AlignBy="x"` interpolates correctly.

## Roadmap

| Phase | Contents | State |
|---|---|---|
| 0 | data model, IO, model components, corrections, validation | **done** |
| 2a | application window: rail, Data stage, Correct stage | **done** |
| 1 | fit engine: composite models, ties, solver wrapper, GOF + errors, batch with sequential seeding | **done** |
| 2b | Fit stage wired to the engine: parameter grid, click-to-seed, live residuals, result tables | **done** |
| 3 | peak tracking across a series; physics modules (anharmonic, order parameter, spectral weight) | **done** |
| 4 | figure recipes, export, provenance report | **done** |
| 4b | the project folder: fixed structure, settings beside every output, archive on supersede | **done** |
| 5 | the Report stage; bootstrap errors, legacy-result importer, vendor binary readers, map clustering, multi-panel figure layouts | next |
