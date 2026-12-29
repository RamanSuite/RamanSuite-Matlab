function T = detectPeaks(x, y, opts)
%DETECTPEAKS  Find peaks by where the slope turns, kept only above the noise.
%
%   T = raman.fit.detectPeaks(X, Y) returns one row per peak found, in x
%   order: Position, Height (above the local background), Width (FWHM
%   estimate), Prominence, SNR (signal over the noise at the scale it was
%   found) and Kind ("peak" or "shoulder").
%
%   T = raman.fit.detectPeaks(S) takes a raman.Spectrum.
%
%   HOW.  A peak is where the slope changes from rising to falling. The slope
%   is a Savitzky-Golay derivative, so noise does not turn every wiggle into
%   a sign change. A candidate is kept only if it stands at least Sigma times
%   the noise above the higher of the two valleys either side of it, so
%   "3 sigma" means what it says, whatever the units of the data.
%
%   NOISE.  sigma is the scatter of the point-to-point differences (a median
%   absolute deviation), which peaks and sloping backgrounds barely move. The
%   noise left after smoothing, and in the curvature, is worked out exactly
%   from the filter coefficients, so each test is against the noise of the
%   quantity being tested.
%
%   SHOULDERS.  Two overlapping peaks often make one maximum. The second still
%   bends the curve: the curvature (second derivative) dips where it sits.
%   With Shoulders=true those dips count too, under the same Sigma test.
%
%   SCALES.  A sharp line and a band forty wavenumbers wide are not seen at
%   the same smoothing. The search runs at several windows, doubling from the
%   finest; a peak is placed by the finest window that sees it, and the
%   coarser ones only add what is genuinely broader.
%
%   Options
%     Sigma          how many noise sigmas a peak must stand above (default 3)
%     Shoulders      also find shoulders from the curvature (default true)
%     MaxPeaks       keep at most this many, strongest first (default Inf)
%     Smooth         finest Savitzky-Golay window in points, odd (default 5)
%     Scales         how many window sizes to search (default 4)
%     MinSeparation  in x units; closer candidates merge (default: 3 points)
%     Range          [lo hi] to search in
%
%   See also raman.fit.autoModel, raman.fit.seedPeak

arguments
    x
    y (:,1) double = []
    opts.Sigma (1,1) double {mustBePositive} = 3
    opts.Shoulders (1,1) logical = true
    opts.MaxPeaks (1,1) double = Inf
    opts.Smooth (1,1) double = 5
    opts.Scales (1,1) double = 4
    opts.MinSeparation (1,1) double = NaN
    opts.Range (1,2) double = [-Inf Inf]
end

if isa(x, "raman.Spectrum"), y = x.y; x = x.x; end
x = x(:); y = y(:);
k = x >= opts.Range(1) & x <= opts.Range(2) & isfinite(x) & isfinite(y);
x = x(k); y = y(k);
[x, o] = sort(x); y = y(o);
n = numel(x);
T = emptyTable();
if n < 7, return, end
dx = median(diff(x));

% ---- noise of one point ------------------------------------------------------
d = diff(y);
sigma = 1.4826 * median(abs(d - median(d))) / sqrt(2);
if ~(sigma > 0), sigma = eps(max(abs(y))); end

% ---- every scale --------------------------------------------------------------
w = max(5, 2*floor(opts.Smooth/2) + 1);
C = struct('pos', {}, 'hgt', {}, 'prom', {}, 'wid', {}, 'snr', {}, 'kind', {});
used = [];
for s = 1:max(1, round(opts.Scales))
    if w > floor(n/3), break, end
    C = [C, detectAt(x, y, w, dx, sigma, opts)]; %#ok<AGROW>
    used(end+1) = w; %#ok<AGROW>
    w = 2*w + 1;
end
if isempty(C), return, end
pos = vertcat(C.pos); hgt = vertcat(C.hgt); prom = vertcat(C.prom);
wid = vertcat(C.wid); snr = vertcat(C.snr); kind = vertcat(C.kind);
if isempty(pos), return, end

% ---- one detection per peak ----------------------------------------------------
% Candidates arrive finest scale first, so the first to claim a place keeps
% its position; a coarser one only stands if nothing finer is there already.
sep = opts.MinSeparation;
if ~isfinite(sep), sep = 3 * dx; end
keep = false(size(pos));
best = snr;
for i = 1:numel(pos)
    lim = max(sep, 0.5 * min(wid(i), wid));
    near = keep & abs(pos - pos(i)) < lim;
    if any(near)
        j = find(near, 1);
        best(j) = max(best(j), snr(i));      % seen again, at another scale
    else
        keep(i) = true;
    end
end
snr = best;
% A band on the flank of a bigger one reads its half-height line off the
% bigger one, and comes out far too wide. No seed is wider than the gap to
% its nearest neighbour.
idx = find(keep);
if numel(idx) > 1
    p = pos(idx);
    for j = 1:numel(idx)
        gap = min(abs(p([1:j-1, j+1:end]) - p(j)));
        wid(idx(j)) = min(wid(idx(j)), gap);
    end
end
if isfinite(opts.MaxPeaks)
    idx = find(keep);
    [~, o2] = sort(snr(idx), "descend");
    keep(idx(o2(max(1, round(opts.MaxPeaks))+1:end))) = false;
end
T = table(pos(keep), hgt(keep), wid(keep), prom(keep), snr(keep), kind(keep), ...
    VariableNames=["Position" "Height" "Width" "Prominence" "SNR" "Kind"]);
T = sortrows(T, "Position");
T.Properties.UserData = struct('Sigma', sigma, 'Threshold', opts.Sigma, ...
    'Windows', used);
end

% =========================================================================
function C = detectAt(x, y, w, dx, sigma, opts)
%DETECTAT  Maxima and shoulders at one smoothing window.
n = numel(y); h = (w-1)/2;
[ys, d1, d2, c0, c2] = savgol(y, w, dx);
sigS = sigma * norm(c0);               % noise left on the smoothed curve
sigC = sigma * norm(c2) * 2 / dx^2;    % noise on the curvature
inner = false(n,1); inner(h+1:n-h) = true;

pos = zeros(0,1); hgt = pos; prom = pos; wid = pos; snr = pos; kind = strings(0,1);

% maxima: the slope turns from + to -
turn = find(d1(1:end-1) > 0 & d1(2:end) <= 0);
pick = unique(turn + (ys(turn+1) > ys(turn)));
pick = pick(inner(pick));
valley = [1; find(d1(1:end-1) < 0 & d1(2:end) >= 0) + 1; n];
for i = reshape(pick, 1, [])
    L = valley(find(valley < i, 1, "last"));  if isempty(L), L = 1; end
    R = valley(find(valley > i, 1, "first")); if isempty(R), R = n; end
    [vl, il] = min(ys(L:i)); il = il + L - 1;
    [vr, ir] = min(ys(i:R)); ir = ir + i - 1;
    p = ys(i) - max(vl, vr);
    if p < opts.Sigma * sigS, continue, end
    % Above the line between the two valleys: what a peak on a sloping
    % background actually adds.
    base = vl + (vr - vl) * (x(i) - x(il)) / max(x(ir) - x(il), eps);
    hh = ys(i) - base;
    pos(end+1,1) = x(i); hgt(end+1,1) = max(hh, p); prom(end+1,1) = p; %#ok<AGROW>
    wid(end+1,1) = halfWidth(x, ys, i, ys(i) - max(hh, p)/2, dx); %#ok<AGROW>
    snr(end+1,1) = p / sigS; kind(end+1,1) = "peak"; %#ok<AGROW>
end

% shoulders: the curvature dips where no maximum is
if opts.Shoulders
    m = find(d2(2:end-1) < d2(1:end-2) & d2(2:end-1) <= d2(3:end)) + 1;
    m = m(inner(m) & d2(m) < 0);
    pk0 = pos; wd0 = wid;
    for i = reshape(m, 1, [])
        if -d2(i) < opts.Sigma * sigC, continue, end
        if any(abs(x(i) - pk0) < max(0.5*wd0, 3*dx)), continue, end
        % Width from the nearer inflection (curvature back through zero):
        % a Lorentzian's sit at +-FWHM/(2*sqrt(3)). A shoulder on a flank
        % often has one on one side only, so the nearer is used.
        a = find(d2(1:i) >= 0, 1, "last"); b = find(d2(i:end) >= 0, 1, "first");
        da = Inf; db = Inf;
        if ~isempty(a), da = x(i) - x(a); end
        if ~isempty(b), db = x(b + i - 1) - x(i); end
        half = min(da, db);
        if ~isfinite(half), continue, end
        fw = max(2*sqrt(3)*half, 3*dx);
        hh = -d2(i) * fw^2 / 8;            % Lorentzian: y''(0) = -8 H / FWHM^2
        if ~(hh > opts.Sigma * sigS), continue, end
        pos(end+1,1) = x(i); hgt(end+1,1) = hh; prom(end+1,1) = hh; %#ok<AGROW>
        wid(end+1,1) = fw; snr(end+1,1) = -d2(i) / sigC; %#ok<AGROW>
        kind(end+1,1) = "shoulder"; %#ok<AGROW>
    end
end
C = struct('pos', pos, 'hgt', hgt, 'prom', prom, 'wid', wid, 'snr', snr, ...
    'kind', kind);
end

function [ys, d1, d2, c0, c2] = savgol(y, w, dx)
%SAVGOL  Savitzky-Golay smoothing and first two derivatives, quadratic fit.
%   Least squares on each window, written as convolutions so no toolbox is
%   needed. Also returns the smoothing and curvature coefficients, from
%   which the noise each leaves is exact. Half a window at each end is left
%   as the data; the caller does not look for peaks there.
n = numel(y); h = (w-1)/2;
t = (-h:h)';
A = [ones(w,1) t t.^2];
Cf = (A' * A) \ A';                 % rows give a0, a1, a2 of each window
c0 = Cf(1,:)'; c2 = Cf(3,:)';
ys = conv(y, flipud(c0), "same");
d1 = conv(y, flipud(Cf(2,:)'), "same") / dx;
d2 = 2 * conv(y, flipud(c2), "same") / dx^2;
e = [1:h, n-h+1:n];
g1 = gradient(y, dx); g2 = gradient(g1, dx);
ys(e) = y(e); d1(e) = g1(e); d2(e) = g2(e);
end

function fw = halfWidth(x, ys, i, level, dx)
%HALFWIDTH  Full width where the smoothed curve crosses LEVEL around i.
n = numel(ys);
a = find(ys(1:i) < level, 1, "last");
b = find(ys(i:n) < level, 1, "first") + i - 1;
if isempty(a), a = 1; end
if isempty(b), b = n; end
fw = max(x(b) - x(a), 3*dx);
end

function T = emptyTable()
T = table(Size=[0 6], ...
    VariableTypes=["double" "double" "double" "double" "double" "string"], ...
    VariableNames=["Position" "Height" "Width" "Prominence" "SNR" "Kind"]);
end
