function L = layout(opts)
%LAYOUT  The folder structure a RamanSuite project writes into.
%
%   L = raman.project.layout() returns the whole tree as a table: a short KEY
%   the code uses, the PATH on disk, and what belongs there.
%
%   The structure lives here, in one file, as data. Renaming a folder or adding
%   a section is an edit to this table and nothing else, no code anywhere
%   builds a path by concatenating strings, so nothing can drift out of step
%   with what is actually on disk.
%
%   Every data folder has a settings.json beside it recording what produced its
%   contents, which is what makes "load the previous values" possible when the
%   app opens again.
%
%   The tree:
%
%     <root>/
%       project.json                  when it was made, by what, and where the
%                                     source data came from
%       Settings/                     what the window had set, reloaded on open
%       01 Raw Data/                  as loaded, plus the display variants
%         data/  data offset/
%         normalized/max/  normalized/max/offset/
%         normalized/background/  normalized/background/offset/
%         metadata.csv  settings.json
%       02 Data Corrected/            one folder per correction, in pipeline order
%         01 dark subtracted/  02 si corrected/  03 filter corrected/  03b baseline subtracted/
%         04 normalized/  05 bose corrected/  final/  calibration/
%       03 Fitting/                   the model, the parameters, the per-spectrum curves
%         parameters/  per spectrum/  peaks/  peaks/aggregated/
%       04 Physics/                   temperature dependences
%         anharmonic/  order parameter/  spectral weight/  external/
%       05 Figures/                   mirrors the data folders above
%         01 Raw Data/  02 Data Corrected/  03 Fitting/  04 Physics/
%       06 Report/                    what was done, in order, with the numbers
%       Archive/                      superseded output, same structure inside
%
%   Options
%     AsTable   false returns a struct array instead
%
%   See also raman.project.Project

arguments
    opts.AsTable (1,1) logical = true
end

E = {};
add = @(k, p, d) struct('Key', string(k), 'Path', string(p), 'What', string(d));

% --- top level ------------------------------------------------------------
E{end+1} = add("settings",        "Settings", ...
    "The window's own settings, reloaded when the app opens");
E{end+1} = add("archive",         "Archive", ...
    "Superseded output, one dated folder per supersession, same structure inside");

% --- 01 raw ---------------------------------------------------------------
E{end+1} = add("raw",             "01 Raw Data", ...
    "The spectra as loaded, and the display variants of them");
E{end+1} = add("raw.data",        "01 Raw Data/data", ...
    "Exactly what was read from the source files");
E{end+1} = add("raw.refs",        "01 Raw Data/references", ...
    "The dark, white light, its dark and Si standard, as picked");
E{end+1} = add("raw.offset",      "01 Raw Data/data offset", ...
    "The same, with the waterfall offset added, ready to plot elsewhere");
E{end+1} = add("raw.norm",        "01 Raw Data/normalized", ...
    "Normalised spectra, one folder per kind of normalisation");
E{end+1} = add("raw.norm.max",    "01 Raw Data/normalized/max", ...
    "Each spectrum divided by its own maximum");
E{end+1} = add("raw.norm.max.offset", "01 Raw Data/normalized/max/offset", ...
    "The same, with the waterfall offset added");
E{end+1} = add("raw.norm.background", "01 Raw Data/normalized/background", ...
    "Each spectrum divided by its mean over the background range");
E{end+1} = add("raw.norm.background.offset", ...
    "01 Raw Data/normalized/background/offset", ...
    "The same, with the waterfall offset added");

% --- 02 corrections -------------------------------------------------------
E{end+1} = add("corrected",       "02 Data Corrected", ...
    "One folder per correction step, in the order the pipeline applies them");
E{end+1} = add("corrected.dark",  "02 Data Corrected/01 dark subtracted", ...
    "After the dark or background reference was subtracted");
E{end+1} = add("corrected.si",    "02 Data Corrected/02 si corrected", ...
    "After the wavenumber axis was calibrated against the Si standard");
E{end+1} = add("corrected.filter","02 Data Corrected/03 filter corrected", ...
    "After the instrument response curve was divided out");
% 03b, so the folders keep their numbers and older projects open as before
E{end+1} = add("corrected.baseline", "02 Data Corrected/03b baseline subtracted", ...
    "After a smooth baseline (fluorescence, a substrate) was subtracted by asymmetric least squares");
E{end+1} = add("corrected.norm",  "02 Data Corrected/04 normalized", ...
    "After the corrected spectra were normalised, by whichever convention was chosen");
E{end+1} = add("corrected.bose",  "02 Data Corrected/05 bose corrected", ...
    "After the thermal population factor was removed");
E{end+1} = add("corrected.final", "02 Data Corrected/final", ...
    "The end of the chain: what the fitting stage actually works on");
E{end+1} = add("corrected.refs",  "02 Data Corrected/references", ...
    "The dark, white-light, its dark, and Si reference spectra used");
E{end+1} = add("corrected.calibration", "02 Data Corrected/calibration", ...
    "The wavenumber standard, the line fitted to it, and the shift it implies");

% --- 03 fitting -----------------------------------------------------------
E{end+1} = add("fit",             "03 Fitting", ...
    "The model that was fitted and everything it produced");
E{end+1} = add("fit.parameters",  "03 Fitting/parameters", ...
    "Goodness of fit, every parameter with its error, every peak");
E{end+1} = add("fit.spectra",     "03 Fitting/per spectrum", ...
    "One file per spectrum: data, total fit, each component, residual");
E{end+1} = add("fit.final",       "03 Fitting/final", ...
    "The fits you accepted with Final fit: what stage 4 plots and stage 5 fits");
E{end+1} = add("fit.peaks",       "03 Fitting/peaks", ...
    "Peaks followed across the series, with the quality flags");
E{end+1} = add("fit.aggregated",  "03 Fitting/peaks/aggregated", ...
    "One file per peak in the older Aggregated_Peaks layout");

% --- 04 physics -----------------------------------------------------------
E{end+1} = add("physics",         "04 Physics", ...
    "Temperature dependences fitted to the tracked peaks");
E{end+1} = add("physics.anharmonic", "04 Physics/anharmonic", ...
    "Klemens and Balkanski fits of frequency and linewidth");
E{end+1} = add("physics.order",   "04 Physics/order parameter", ...
    "Critical fits: transition temperature and exponent");
E{end+1} = add("physics.weight",  "04 Physics/spectral weight", ...
    "Region integrals, a folder per region, with their fits");
E{end+1} = add("physics.external","04 Physics/external", ...
    "Bulk measurements brought onto the same temperature axis");
E{end+1} = add("physics.custom",  "04 Physics/your analysis", ...
    "Your own plots, columns and model fits, from Your analysis");

% --- 05 figures -----------------------------------------------------------
E{end+1} = add("figures",         "05 Figures", ...
    "Every figure, with the numbers behind it and a note saying what made it");
E{end+1} = add("figures.raw",     "05 Figures/01 Raw Data", ...
    "Figures of the raw and normalised spectra, one folder per figure");
E{end+1} = add("figures.corrected","05 Figures/02 Data Corrected", ...
    "Before and after each correction, and the response curve");
E{end+1} = add("figures.fit",     "05 Figures/03 Fitting", ...
    "Fitted spectra and residuals, one folder per figure");
E{end+1} = add("figures.physics", "05 Figures/04 Physics", ...
    "Shift, linewidth, order parameter and spectral weight against temperature");

% --- 06 report ------------------------------------------------------------
E{end+1} = add("report",          "06 Report", ...
    "What was done, in order, with the numbers and the warnings");

S = [E{:}];
if opts.AsTable
    L = struct2table(S);
else
    L = S;
end
end
