function T = seedPeaks(x, y, opts)
%SEEDPEAKS  Find candidate peak positions to seed a fit with.
%
%   T = raman.fit.seedPeaks(X, Y) returns a table of candidates, strongest
%   first: Position, Height (above the local baseline), Width (FWHM estimate)
%   and Prominence.
%
%   T = raman.fit.seedPeaks(S) takes a raman.Spectrum instead.
%
%   Options
%     N              keep at most this many (default 6)
%     Range          [lo hi] to search in
%     MinProminence  as a fraction of the data range (default 0.02)
%     MinSeparation  in x units (default: 1% of the range searched)
%     Smooth         moving-average span in points used for detection only
%                    (default 5); the returned heights come from the raw data
%     Baseline       "linear" (default) subtracts the line through the ends
%                    before ranking, so a sloping background does not make
%                    every candidate land on the high side; "none" disables it
%
%   Detection uses findpeaks when the Signal Processing Toolbox is present and
%   an equivalent local-maximum scan otherwise, so the result is the same
%   shape either way.
%
%   This only ever produces a *seed*. Nothing here decides how many peaks are
%   real: that is a judgement about the physics, and the fit report (errors,
%   AT BOUND flags, the residual) is what should settle it.
%
%   See also raman.fit.autoModel, raman.fit.Model

arguments
    x
    y (:,1) double = []
    opts.N (1,1) double = 6
    opts.Range (1,2) double = [-Inf Inf]
    opts.MinProminence (1,1) double = 0.02
    opts.MinSeparation (1,1) double = NaN
    opts.Smooth (1,1) double = 5
    opts.Baseline (1,1) string = "linear"
end

if isa(x, "raman.Spectrum")
    y = x.y; x = x.x;
end
x = x(:); y = y(:);
if numel(x) ~= numel(y)
    error("raman:fit:sizeMismatch", ...
        "x has %d points but y has %d.", numel(x), numel(y));
end

k = x >= opts.Range(1) & x <= opts.Range(2) & isfinite(y);
x = x(k); y = y(k);
if numel(x) < 5
    T = emptyTable(); return
end

% Detection baseline: only for ranking, never for the reported height.
yd = y;
if opts.Baseline == "linear"
    a1 = (y(end) - y(1)) / max(eps, x(end) - x(1));
    yd = y - (y(1) + a1 * (x - x(1)));
end
ys = movmean(yd, max(1, round(opts.Smooth)));

span = max(ys) - min(ys);
if span <= 0, T = emptyTable(); return, end
minProm = opts.MinProminence * span;
minSep = opts.MinSeparation;
if isnan(minSep), minSep = 0.01 * (max(x) - min(x)); end

if exist("findpeaks", "file") == 2
    [pk, loc, wid, prom] = findpeaks(ys, x, ...
        MinPeakProminence = minProm, ...
        MinPeakDistance   = minSep);
    pos = loc(:); prom = prom(:); wid = wid(:); pk = pk(:);
else
    [pos, pk, prom, wid] = localMaxima(x, ys, minProm, minSep);
end

if isempty(pos), T = emptyTable(); return, end

% Rank by prominence, keep the strongest N, then report in x order.
[~, ord] = sort(prom, "descend");
ord = ord(1:min(numel(ord), max(1, round(opts.N))));
pos = pos(ord); pk = pk(ord); prom = prom(ord); wid = wid(ord);

% Heights against the raw data, so the seed matches what will be fitted.
hgt = interp1(x, y, pos, "linear", "extrap") - interp1(x, y - yd, pos, "linear", "extrap");
hgt(~isfinite(hgt)) = pk(~isfinite(hgt));

wid(~isfinite(wid) | wid <= 0) = max(minSep, (max(x)-min(x))/50);

T = table(pos, hgt, wid, prom, ...
    VariableNames=["Position" "Height" "Width" "Prominence"]);
T = sortrows(T, "Position");
end

% =========================================================================
function [pos, pk, prom, wid] = localMaxima(x, y, minProm, minSep)
%LOCALMAXIMA  findpeaks-equivalent scan for a MATLAB without Signal Processing.
n = numel(y);
isMax = false(n,1);
isMax(2:n-1) = y(2:n-1) > y(1:n-2) & y(2:n-1) >= y(3:n);
idx = find(isMax);
pos = x(idx); pk = y(idx);

% Prominence: height above the higher of the two lowest points between this
% maximum and the nearest higher maximum on each side. Approximated here by
% the deepest minimum out to the neighbouring maxima, which is what matters
% for ranking candidate peaks.
prom = zeros(size(idx));
for i = 1:numel(idx)
    L = 1; R = n;
    higher = find(pk > pk(i));
    hl = higher(higher < i); if ~isempty(hl), L = idx(hl(end)); end
    hr = higher(higher > i); if ~isempty(hr), R = idx(hr(1)); end
    prom(i) = pk(i) - max(min(y(L:idx(i))), min(y(idx(i):R)));
end

keep = prom >= minProm;
pos = pos(keep); pk = pk(keep); prom = prom(keep); idx = idx(keep);

% Enforce the separation, strongest first.
[~, ord] = sort(prom, "descend");
taken = false(size(ord));
chosen = [];
for i = reshape(ord,1,[])
    if isempty(chosen) || all(abs(pos(i) - pos(chosen)) >= minSep)
        chosen(end+1) = i; %#ok<AGROW>
        taken(i) = true;
    end
end
pos = pos(taken); pk = pk(taken); prom = prom(taken); idx = idx(taken);

% Width at half prominence.
wid = zeros(size(idx));
for i = 1:numel(idx)
    half = pk(i) - prom(i)/2;
    j = idx(i); while j > 1 && y(j) > half, j = j - 1; end
    m = idx(i); while m < n && y(m) > half, m = m + 1; end
    wid(i) = x(m) - x(j);
end
end

% -------------------------------------------------------------------------
function T = emptyTable()
T = table(Size=[0 4], VariableTypes=repmat("double",1,4), ...
    VariableNames=["Position" "Height" "Width" "Prominence"]);
end
