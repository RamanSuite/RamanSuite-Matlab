function out = validate_recovery(opts)
%VALIDATE_RECOVERY  Recover planted parameters from synthetic spectra.
%
%   out = validate_recovery() generates one noisy spectrum per case in
%   cases.json (beside this file), fits it from the case's start values, and
%   compares the result with the planted truth: value, standard error, and the
%   pull (value - true)/error. Writes, in OutDir:
%       recovery.csv          one row per parameter
%       spectra/<case>.csv    x, y, truth: the exact spectra fitted, for
%                             PYTHON/examples/validation/compare_lmfit.py
%
%   out = validate_recovery(M=200) also repeats every case for M noise
%   realizations (seeds 1..M) and writes pulls.csv: per parameter, the mean
%   and standard deviation of the pulls and the fraction within +-1 and +-2.
%   If the standard errors are right, the pulls have mean 0 and SD 1.
%
%   Weights="none" fits unweighted instead of the default "poisson" (weights
%   1/sqrt(max(y,1)) from the data), to show the bias that data-derived
%   weights put on a low background; Weights="smoothed" takes the Poisson
%   weights from a 15-point moving average of the data instead.
%
%   Run from the MATLAB folder:
%       >> addpath examples/validation, out = validate_recovery(M=200);

arguments
    opts.M      (1,1) double = 0
    opts.Weights (1,1) string = "poisson"
    opts.OutDir (1,1) string = ""
    opts.Verbose (1,1) logical = true
end

here = string(fileparts(mfilename("fullpath")));
if exist("raman.fit.Model", "class") ~= 8
    addpath(fileparts(fileparts(here))); ramanSuiteOnPath;
end
if strlength(opts.OutDir) == 0, opts.OutDir = fullfile(here, "output"); end
if ~isfolder(fullfile(opts.OutDir, "spectra")), mkdir(fullfile(opts.OutDir, "spectra")); end

C = jsondecode(fileread(fullfile(here, "cases.json")));
x = linspace(C.x(1), C.x(2), C.x(3))';
cases = C.cases;
if ~iscell(cases), cases = num2cell(cases); end

rows = {};
pullRows = {};
for k = 1:numel(cases)
    c = cases{k};
    [M0, truth, names] = buildModel(c, C.range);
    yTrue = M0.eval(truth, x);

    % ---- one realization, recorded in full --------------------------------
    y = noisy(yTrue, C.seed);
    writematrix([x y yTrue], fullfile(opts.OutDir, "spectra", c.name + ".csv"));
    R = fitOne(x, y, M0, C.range, opts.Weights);
    T = R.paramTable;
    for j = 1:numel(names)
        r = T(T.Term + "." + T.Parameter == names(j), :);
        pull = (r.Value - truth(j)) / r.StdErr;
        rows(end+1, :) = {string(c.name), names(j), truth(j), r.Value, r.StdErr, ...
                          pull, string(r.Status), R.GOF.nFree, R.GOF.R2}; %#ok<AGROW>
    end

    % ---- M realizations: are the errors the right size? -------------------
    if opts.M > 0 && c.name ~= "at_bound"
        P = nan(opts.M, numel(names));
        for m = 1:opts.M
            Rm = fitOne(x, noisy(yTrue, m), M0, C.range, opts.Weights);
            Tm = Rm.paramTable;
            v = Tm.Value; e = Tm.StdErr;
            P(m, :) = (v' - truth) ./ e';
        end
        tied = M0.ties ~= "";
        for j = 1:numel(names)
            pj = P(isfinite(P(:, j)), j);
            if isempty(pj) || tied(j), continue, end   % fixed (error 0) or tied (a copy)
            pullRows(end+1, :) = {string(c.name), names(j), numel(pj), mean(pj), ...
                std(pj), mean(abs(pj) <= 1), mean(abs(pj) <= 2)}; %#ok<AGROW>
        end
    end
end

out.recovery = cell2table(rows, VariableNames=["Case" "Parameter" "True" ...
    "Value" "StdErr" "Pull" "Status" "nFree" "R2"]);
writetable(out.recovery, fullfile(opts.OutDir, "recovery.csv"));
if opts.Verbose, disp(out.recovery), end
if ~isempty(pullRows)
    out.pulls = cell2table(pullRows, VariableNames=["Case" "Parameter" "N" ...
        "PullMean" "PullSD" "Within1" "Within2"]);
    writetable(out.pulls, fullfile(opts.OutDir, "pulls.csv"));
    if opts.Verbose, disp(out.pulls), end
end
end

% =========================================================================
function y = noisy(yTrue, seed)
% Counting noise: Gaussian with variance max(y, 1), seeded.
s = RandStream("mt19937ar", Seed=seed);
y = yTrue + sqrt(max(yTrue, 1)) .* randn(s, size(yTrue));
end

function R = fitOne(x, y, M0, range, weights)
s = raman.Spectrum(x, y, Name="synthetic");
w = weights;
if weights == "smoothed"
    % Poisson weights from a 15-point moving average of the data, not from the
    % data itself, so a downward fluctuation does not earn extra weight.
    w = 1 ./ sqrt(max(movmean(y, 15), 1));
end
R = raman.fit.fitSpectrum(s, M0, Range=range(:)', Weights=w);
end

function [M, truth, names] = buildModel(c, ~)
terms = c.terms;
if ~iscell(terms), terms = num2cell(terms); end
M = raman.fit.Model();
truth = [];
for t = 1:numel(terms)
    tt = terms{t};
    M = M.add(string(tt.component), Label=string(tt.label), P0=tt.start(:)');
    truth = [truth, tt.true(:)']; %#ok<AGROW>
end
names = M.paramNames;
for f = asStrings(c.fixed)
    j = find(names == f);
    M = M.setParam(f, Value=truth(j), Fixed=true);
end
for tie = asPairs(c.ties)
    M = M.setParam(tie{1}(1), Tie=tie{1}(2));
end
for b = asPairs(c.bounds)
    M = M.setParam(string(b{1}{1}), Lower=b{1}{2}, Upper=b{1}{3});
end
end

function s = asStrings(v)
if isempty(v), s = string.empty(1, 0); else, s = string(v(:))'; end
end

function p = asPairs(v)
% jsondecode turns [["a","b"]] into a cell of cells or a char matrix; make a
% cell array of rows either way.
if isempty(v), p = {}; return, end
if ~iscell(v), v = {v}; end
p = cell(1, numel(v));
for i = 1:numel(v)
    e = v{i};
    if iscell(e)
        if all(cellfun(@(z) ischar(z) || isstring(z), e)), p{i} = string(e(:))';
        else, p{i} = e(:)'; end
    else
        p{i} = string(e(:))';
    end
end
end
