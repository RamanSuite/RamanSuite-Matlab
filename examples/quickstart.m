%QUICKSTART  Load, correct and fit one spectrum: the README example, runnable.
%
%   Writes a synthetic spectrum (two Lorentzians on a sloping background,
%   planted at 195 and 233 cm^-1 with FWHM 8 and 12) and a dark frame to a
%   temporary folder, then reads, corrects and fits them exactly as the README
%   shows. Run from the MATLAB folder:
%
%       >> addpath examples, quickstart

ramanSuiteOnPath

% ---- a synthetic measurement --------------------------------------------
d = fullfile(tempdir, "ramansuite_quickstart");
if ~isfolder(d), mkdir(d); end
x = linspace(100, 600, 1001)';
rng(0)
truth = 500 ./ (1 + 4*((x - 195)/8).^2) + 300 ./ (1 + 4*((x - 233)/12).^2) ...
        + 50 + 0.05*x;
darkLevel = 300;
writematrix([x, truth + darkLevel + 3*randn(size(x))], fullfile(d, "sample_11K.txt"), Delimiter="\t");
writematrix([x, darkLevel + 3*randn(size(x))], fullfile(d, "dark.txt"), Delimiter="\t");

% ---- the README example ---------------------------------------------------
s    = raman.io.read(fullfile(d, "sample_11K.txt"));   % two columns: shift, counts
dark = raman.io.read(fullfile(d, "dark.txt"));
s = raman.correct.darkSubtract(s, dark);
s = raman.correct.boseCorrect(s, Temperature=11);      % kelvin

M = raman.fit.Model();
M = M.add("lorentzian", Label="ph1", P0=[195 500 8]);
M = M.add("lorentzian", Label="ph2", P0=[233 300 12]);
M = M.add("linear");

R = raman.fit.fitSpectrum(s, M, Range=[150 300], Weights="poisson");
disp(R)
disp(R.paramTable)
R.plot;
