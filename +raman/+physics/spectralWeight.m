function W = spectralWeight(S, opts)
%SPECTRALWEIGHT  Integrate a window of every spectrum in a set.
%
%   W = raman.physics.spectralWeight(S, Region=[180 232]) returns a table with
%   one row per spectrum: the series variable, the integrated area over that
%   window, and an error.
%
%   This is the model-free counterpart to fitting: no lineshape is assumed, so
%   it works where a fit will not; an overdamped continuum, a two-magnon
%   band, anything without a defined peak. The cost is that whatever else sits
%   under the window is counted too, which is what BASELINE is for.
%
%   Options
%     Region      [lo hi] in x units. Required.
%     Baseline    "none" (default) integrates the data as they are
%                 "linear" subtracts the straight line joining the two ends of
%                 the window first, which removes a sloping background but
%                 also removes any genuine flat continuum, say which you mean
%                 "endpoints" as "linear" but averaging EndSpan points at each
%                 end, so noise on a single endpoint cannot tilt the baseline
%     EndSpan     points averaged at each end for "endpoints" (default 5)
%     RelError    fractional intensity error assumed per point (default 0.01).
%                 The integration error is sqrt(sum((dx * RelError * y)^2)),
%                 the same convention the earlier integration scripts used.
%     Reference   a value of the series variable (e.g. 300) to subtract. Adds
%                 Delta = |A(T) - A(Tref)|, its error, and the relative change
%                 in percent with its error.
%     Var         which metadata variable to report against (default: auto)
%     Normalize   "none" (default) | "max" | "first", divides every area by
%                 that reference, for comparing shapes rather than magnitudes
%
%   Example
%       W = raman.physics.spectralWeight(S, Region=[180 232], Reference=300);
%       R = raman.physics.orderParameter(W, "", "Delta", Model="landau");
%
%   See also raman.physics.orderParameter, raman.correct.normalize

arguments
    S
    opts.Region (1,2) double
    opts.Baseline (1,1) string = "none"
    opts.EndSpan (1,1) double = 5
    opts.RelError (1,1) double = 0.01
    opts.Reference (1,1) double = NaN
    opts.Var (1,1) string = ""
    opts.Normalize (1,1) string = "none"
end

if ~isa(S, "raman.SpectrumSet")
    error("raman:physics:notASet", ...
        "spectralWeight works on a raman.SpectrumSet; got a %s.", class(S));
end
if opts.Region(2) <= opts.Region(1)
    error("raman:physics:badRegion", ...
        "Region must be [lo hi] with hi > lo; got [%g %g].", opts.Region);
end

n = S.nSpectra;
area = nan(n,1); err = nan(n,1); npts = nan(n,1);

for k = 1:n
    s = S.get(k);
    m = s.x >= opts.Region(1) & s.x <= opts.Region(2) & isfinite(s.y);
    if nnz(m) < 2, continue, end
    x = s.x(m); y = s.y(m);
    y = subtractBaseline(x, y, opts);
    area(k) = trapz(x, y);
    dx = mean(abs(diff(x)));
    err(k) = sqrt(sum((dx * opts.RelError * abs(y)).^2));
    npts(k) = numel(x);
end

if all(isnan(area))
    error("raman:physics:emptyRegion", ...
        "No spectrum has data in [%g %g]. The set spans [%g %g].", ...
        opts.Region(1), opts.Region(2), min(S.x), max(S.x));
end

W = headTable(S, n);
var = opts.Var;
if strlength(var) == 0, var = pickVar(W); end

switch lower(opts.Normalize)
    case "none"
    case "max"
        ref = max(area, [], "omitnan");
        err = err / ref; area = area / ref;
    case "first"
        ref = area(find(isfinite(area), 1));
        err = err / ref; area = area / ref;
    otherwise
        error("raman:physics:badNormalize", ...
            "Normalize must be ""none"", ""max"" or ""first""; got ""%s"".", ...
            opts.Normalize);
end

W.Area = area;
W.Area_err = err;
W.nPoints = npts;

if ~isnan(opts.Reference)
    if strlength(var) == 0
        error("raman:physics:noVariable", ...
            "Reference needs a series variable to find the reference " + ...
            "spectrum by. Pass Var=""...""; the set has: %s.", ...
            strjoin(string(W.Properties.VariableNames), ", "));
    end
    v = W.(var);
    [~, iref] = min(abs(v - opts.Reference));
    Aref = area(iref); Eref = err(iref);
    if ~isfinite(Aref)
        error("raman:physics:badReference", ...
            "The spectrum nearest %s = %g has no area to subtract.", ...
            var, opts.Reference);
    end
    W.Delta = abs(area - Aref);
    W.Delta_err = sqrt(err.^2 + Eref^2);
    W.RelPct = 100 * abs(area - Aref) / abs(Aref);
    W.RelPct_err = 100 * sqrt((err/abs(Aref)).^2 + ...
                              (area * Eref / Aref^2).^2);
    W.Properties.UserData = struct('ReferenceRow', iref, ...
        'ReferenceValue', v(iref), 'ReferenceArea', Aref, ...
        'Region', opts.Region, 'Baseline', opts.Baseline);
else
    W.Properties.UserData = struct('Region', opts.Region, ...
        'Baseline', opts.Baseline);
end
end

% =========================================================================
function y = subtractBaseline(x, y, opts)
switch lower(opts.Baseline)
    case "none"
        return
    case "linear"
        y = y - lineThrough(x(1), y(1), x(end), y(end), x);
    case "endpoints"
        m = min(max(1, round(opts.EndSpan)), floor(numel(y)/2));
        y1 = mean(y(1:m)); y2 = mean(y(end-m+1:end));
        x1 = mean(x(1:m)); x2 = mean(x(end-m+1:end));
        y = y - lineThrough(x1, y1, x2, y2, x);
    otherwise
        error("raman:physics:badBaseline", ...
            "Baseline must be ""none"", ""linear"" or ""endpoints""; " + ...
            "got ""%s"".", opts.Baseline);
end
end

function v = lineThrough(x1, y1, x2, y2, x)
a1 = (y2 - y1) / max(eps, x2 - x1);
v = y1 + a1 * (x - x1);
end

function T = headTable(S, n)
if isempty(S.meta) || height(S.meta) ~= n
    T = table((1:n)', VariableNames="Index");
    return
end
v = string(S.meta.Properties.VariableNames);
T = S.meta(:, setdiff(v, "Source", "stable"));
T = addvars(T, (1:n)', Before=1, NewVariableNames="Index");
end

function v = pickVar(T)
v = "";
names = string(T.Properties.VariableNames);
for cand = ["Temperature" "Position" "Time" "Pressure" "Field" "Z"]
    if ismember(cand, names) && isnumeric(T.(cand)) && ...
            numel(unique(T.(cand)(isfinite(T.(cand))))) > 1
        v = cand; return
    end
end
end
