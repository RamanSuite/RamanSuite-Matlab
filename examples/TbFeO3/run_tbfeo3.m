function out = run_tbfeo3(opts)
%RUN_TBFEO3  Tutorial 2: a measured temperature series of TbFeO3, from raw
%   counts to omega(T), Gamma(T) and the spectral weight beside the magnetic
%   susceptibility.
%
%   out = run_tbfeo3(DataDir=...) expects in DATADIR
%       raw/          the spectra, one file per temperature (e.g. TFO_11K.txt)
%       dark.txt      the dark frame of the series
%       si.txt        the Si standard of the same session
%       white.txt     the white-light spectrum, and
%       white_dark.txt  its dark frame
%       chi.txt       the magnetic susceptibility, two columns (T, chi)
%   and writes a RamanSuite project to OutDir, where every step keeps its
%   output and its settings.
%
%   The files, with the complete project folder, are on Zenodo:
%   https://doi.org/10.5281/zenodo.25659827
%   TODO: fill in the values marked TODO below from the measurement.

arguments
    opts.DataDir (1,1) string = fullfile(fileparts(mfilename("fullpath")), "data")
    opts.OutDir  (1,1) string = fullfile(fileparts(mfilename("fullpath")), "project")
    opts.Known   (1,1) double = 520.7     % TODO: Si value used, with its source
    opts.wG      (1,1) double = NaN       % TODO: measured resolution, cm^-1
    opts.Tref    (1,1) double = 300       % reference temperature for Delta W
end
d = @(f) fullfile(opts.DataDir, f);
assert(isfinite(opts.wG), "Set wG to the measured resolution (FWHM of a Ne line).");

P = raman.project.Project(opts.OutDir, Create=true);

% ---- read: temperatures from the file names ------------------------------
[S, report] = raman.io.scanFolder(d("raw"), Pattern="*.txt", SortBy="Temperature");
disp(report)

% ---- approximately invert the forward model, one recorded step each -------
S = raman.clean.cosmic(S);                                   % S_i
S = raman.correct.darkSubtract(S, d("dark.txt"));            % D_i
si = raman.io.read(d("si.txt"));
[~, cal] = raman.correct.calibrateAxis(si, Reference=si, Known=opts.Known, ...
    Method="voigt", Window=[512 530]);
S = raman.correct.calibrateAxis(S, Offset=cal.offset);       % delta
white = raman.correct.calibrateAxis(raman.io.read(d("white.txt")), Offset=cal.offset);
whiteDark = raman.correct.calibrateAxis(raman.io.read(d("white_dark.txt")), Offset=cal.offset);
R = raman.correct.instrumentResponse(white, Dark=whiteDark); % R(omega), same axis
S = raman.correct.applyResponse(S, R);
S = raman.correct.boseCorrect(S);                            % n + 1
P.saveSet(S, "corrected.bose");

% ---- fit chi'' through the series ----------------------------------------
fixG = [false false true false];                             % [xc A wG wL]
M = raman.fit.Model();
M = M.add("voigt", Label="ph1", P0=[195 500 opts.wG 8],  Fixed=fixG);   % TODO modes
M = M.add("voigt", Label="ph2", P0=[233 300 opts.wG 12], Fixed=fixG);
M = M.add("qepDrude", Label="cont");
F = raman.fit.fitSet(S, M, Range=[150 400], Order="ascending", ...
    Seed="previous", Background="free");
Fd = raman.fit.fitSet(S, M, Range=[150 400], Order="descending", ...
    Seed="previous", Background="free");                     % path check

% ---- temperature dependence ----------------------------------------------
K  = raman.peaks.track(F);
[Rw, pw] = raman.physics.anharmonic(K, "ph1", "Centre", Range=[175 300]);
Rg = raman.physics.anharmonic(K, "ph1", "wL", Target="width", ...
    Omega0=pw.w0, Range=[175 300]);
W  = raman.physics.spectralWeight(S, Region=[180 232], Reference=opts.Tref);
X  = raman.physics.external(d("chi.txt"), Onto=S.meta.Temperature, ...
    Reference=opts.Tref);

out = struct("Corrected", S, "Fits", F, "FitsDescending", Fd, "Tracks", K, ...
    "Shift", Rw, "Width", Rg, "Weight", W, "Susceptibility", X, "Calibration", cal);
end
