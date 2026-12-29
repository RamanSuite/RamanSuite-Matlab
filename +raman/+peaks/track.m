function K = track(F, opts)
%TRACK  Turn a fitted series into per-peak tracks, with quality flags.
%
%   K = raman.peaks.track(F) takes the raman.fit.Series from raman.fit.fitSet
%   and returns a raman.peaks.Tracks: one row per peak per spectrum, in the
%   order of the series variable, with every fitted parameter, the derived
%   centre / height / FWHM / area with errors, and a QC flag on each row.
%
%   Identity is not re-derived here. Sequential seeding in fitSet already keeps
%   a label attached to one mode; what this does is *check* that claim and say
%   where it breaks, which is a different job and the one that actually needs
%   doing before any physics is fitted to the numbers.
%
%   Flags raised (a row may carry several, and none of them delete anything):
%     not fitted     the spectrum has no result at all
%     not converged  the solver stopped without converging
%     at bound       some parameter of this term finished on its bound
%     low R2         the whole-spectrum fit is below R2Min
%     jump           the centre moved far more between neighbours than usual
%     big error      the centre error is far above the median for this track
%     narrow         the FWHM is at or under a couple of grid spacings
%     weak           this term carries less than MinFraction of the intensity
%
%   Options
%     Var           the series variable to order by (default: auto, the
%                   Temperature / Position / Time column, whichever exists)
%     R2Min         0.90
%     JumpFactor    4     multiples of the median centre step
%     ErrFactor     5     multiples of the median centre error
%     MinFraction   0.01  of the tallest term at that spectrum
%     Kinds         "peak" (pass "all" to track backgrounds too)
%
%   Example
%       F = raman.fit.fitSet(S, M, Range=[150 400]);
%       K = raman.peaks.track(F);
%       K                              % how many rows, how many flagged
%       K.qc                           % what was flagged, and why
%       K.plot("p1", "Centre")
%       [T, w, dw] = K.curve("p1", "FWHM");    % straight into raman.physics
%
%   See also raman.peaks.Tracks, raman.fit.fitSet, raman.physics.anharmonic

arguments
    F
    opts.Var (1,1) string = ""
    opts.R2Min (1,1) double = 0.90
    opts.JumpFactor (1,1) double = 4
    opts.ErrFactor (1,1) double = 5
    opts.MinFraction (1,1) double = 0.01
    opts.Kinds (1,:) string = "peak"
end

if ~isa(F, "raman.fit.Series")
    error("raman:peaks:notASeries", ...
        "track expects a raman.fit.Series from raman.fit.fitSet; got a %s.", ...
        class(F));
end
if F.nFitted == 0
    error("raman:peaks:noFits", ...
        "None of the %d spectra in this series has a fit.", F.nSpectra);
end

kinds = opts.Kinds;
if numel(kinds) == 1 && kinds == "all"
    kinds = raman.model.Component.SPECTRAL_KINDS;
end

% ---- the long table -----------------------------------------------------
rows = cell(1, F.nSpectra * max(1, numel(trackLabels(F, kinds))));
nr = 0;
for k = 1:F.nSpectra
    R = F.Results{k};
    head = seriesHead(F, k);
    if isempty(R)
        % A spectrum that did not fit still gets its rows, so a gap in a
        % trend is visible as a gap rather than as a missing point.
        for lbl = trackLabels(F, kinds)
            r = head;
            r.Term = lbl;
            r.Component = "";
            nr = nr + 1; rows{nr} = fillMissing(r);
        end
        continue
    end
    P = R.peakTable(Kinds=kinds);
    for j = 1:height(P)
        r = head;
        r.Term      = P.Term(j);
        r.Component = P.Component(j);
        r.Centre = P.Centre(j);   r.Centre_err = P.Centre_err(j);
        r.Height = P.Height(j);   r.Height_err = P.Height_err(j);
        r.FWHM   = P.FWHM(j);     r.FWHM_err   = P.FWHM_err(j);
        r.Area   = P.Area(j);     r.Area_err   = P.Area_err(j);
        r.Fraction = P.Fraction(j);
        r.R2 = R.GOF.R2;
        r.Converged = R.Converged;
        r.AtBound = termAtBound(R, P.Term(j));
        r.Fitted = true;
        r.Params = termParams(R, P.Term(j));
        nr = nr + 1; rows{nr} = r;
    end
end

T = assemble(rows(1:nr));

var = opts.Var;
if strlength(var) == 0, var = seriesVar(F, T); end
if strlength(var) > 0 && ismember(var, string(T.Properties.VariableNames))
    T = sortrows(T, [{'Term'}, {char(var)}]);
else
    T = sortrows(T, ["Term" "Index"]);
end

% ---- flags --------------------------------------------------------------
[fl, why] = raman.peaks.flag(T, var, R2Min=opts.R2Min, ...
    JumpFactor=opts.JumpFactor, ErrFactor=opts.ErrFactor, ...
    MinFraction=opts.MinFraction);
T.Flag = fl;
T.Reason = why;

K = raman.peaks.Tracks();
T = relativeIntensities(T);
K.Data = T;
K.Var = var;
K.Name = F.Name;
K.Series = F;
K.Excluded = false(height(T), 1);
K.Thresholds = struct('R2Min', opts.R2Min, 'JumpFactor', opts.JumpFactor, ...
    'ErrFactor', opts.ErrFactor, 'MinFraction', opts.MinFraction);
end

% =========================================================================
function labels = trackLabels(F, kinds)
labels = string.empty(1,0);
if isempty(F.Template), return, end
for k = 1:F.Template.nTerms
    if ismember(F.Template.Terms(k).Comp.Kind, kinds)
        labels(end+1) = F.Template.Terms(k).Label; %#ok<AGROW>
    end
end
end

function s = seriesHead(F, k)
s = struct('Index', k, 'Name', "");
if ~isempty(F.Meta) && height(F.Meta) >= k
    v = string(F.Meta.Properties.VariableNames);
    for c = reshape(setdiff(v, "Source", "stable"), 1, [])
        val = F.Meta.(c)(k);
        if iscell(val), val = string(val{1}); end
        s.(c) = val;
    end
end
end

function r = fillMissing(r)
for f = ["Centre" "Centre_err" "Height" "Height_err" "FWHM" "FWHM_err" ...
         "Area" "Area_err" "Fraction" "R2"]
    r.(f) = NaN;
end
r.Converged = false;
r.AtBound = false;
r.Fitted = false;
r.Params = struct();
end

function tf = termAtBound(R, label)
names = R.paramNames;
mine = startsWith(names, label + ".");
tf = any(R.AtBound(mine));
end

function s = termParams(R, label)
%TERMPARAMS  This term's own fitted parameters, as name -> value and _err.
s = struct();
names = R.paramNames;
for i = 1:numel(names)
    if ~startsWith(names(i), label + "."), continue, end
    parts = split(names(i), ".");
    f = matlab.lang.makeValidName(parts(2));
    s.(f) = R.P(i);
    s.(f + "_err") = R.SE(i);
end
end

% -------------------------------------------------------------------------
function T = assemble(rows)
%ASSEMBLE  Struct rows -> one table, parameter fields spread into columns.
if isempty(rows)
    T = table(); return
end
% Union of parameter names across every term, so terms with different
% lineshapes coexist in one table with NaN where a parameter does not apply.
% Gathered once and de-duplicated once: a union per row is quadratic.
n = numel(rows);
pn = cell(n,1); fn = cell(n,1);
for i = 1:n
    fn{i} = fieldnames(rows{i});
    if isfield(rows{i}, "Params"), pn{i} = fieldnames(rows{i}.Params); end
end
pnames = reshape(string(unique(vertcat(pn{:}, {}), "stable")), 1, []);
base = ["Index" "Name"];
extra = reshape(string(unique(vertcat(fn{:}), "stable")), 1, []);
extra = setdiff(extra, [base "Params"], "stable");

T = table();
T.Index = zeros(n,1);
for i = 1:n, T.Index(i) = rows{i}.Index; end
T.Name = strings(n,1);
for i = 1:n, T.Name(i) = string(rows{i}.Name); end

for c = reshape(extra, 1, [])
    vals = cell(1,n);
    for i = 1:n
        if isfield(rows{i}, c), vals{i} = rows{i}.(c); else, vals{i} = missing; end
    end
    T.(c) = packColumn(vals);
end

for c = reshape(pnames, 1, [])
    col = nan(n,1);
    for i = 1:n
        if isfield(rows{i}, "Params") && isfield(rows{i}.Params, c)
            col(i) = rows{i}.Params.(c);
        end
    end
    T.(c) = col;
end
end

function col = packColumn(vals)
n = numel(vals);
isNum = cellfun(@(v) isnumeric(v) && isscalar(v), vals);
isLog = cellfun(@islogical, vals);
if all(isLog)
    col = false(n,1);
    for i = 1:n, col(i) = vals{i}; end
elseif all(isNum | cellfun(@(v) all(ismissing(v)), vals))
    col = nan(n,1);
    for i = 1:n
        if isNum(i), col(i) = vals{i}; end
    end
else
    col = strings(n,1);
    for i = 1:n
        if all(ismissing(vals{i})), col(i) = ""; else, col(i) = string(vals{i}); end
    end
end
end

% -------------------------------------------------------------------------
function v = seriesVar(F, T)
v = "";
names = string(T.Properties.VariableNames);
preferred = ["Temperature" "Position" "Time" "Pressure" "Field" "Z"];
for p = preferred
    if ismember(p, names) && isnumeric(T.(p)) && ...
            numel(unique(T.(p)(isfinite(T.(p))))) > 1
        v = p; return
    end
end
if ~isempty(F.Meta)
    for c = string(F.Meta.Properties.VariableNames)
        if ismember(c, names) && isnumeric(T.(c)) && ...
                numel(unique(T.(c)(isfinite(T.(c))))) > 1
            v = c; return
        end
    end
end
end

function T = relativeIntensities(T)
% The relative intensity of each peak in its own spectrum, with its error:
% its height over the height of the strongest peak in that spectrum, so the
% strongest reads 1 and every other its fraction of it. (Any other
% reference (one peak over another, an area instead of a height) is
% raman.peaks.relativeTo, which the Peaks and Physics stages offer.)
n = height(T);
T.RelIntensity = nan(n, 1); T.RelIntensity_err = nan(n, 1);
if n == 0, return, end
[v, e] = raman.peaks.relativeTo(T, "Height", "strongest");
T.RelIntensity = v; T.RelIntensity_err = e;
end
