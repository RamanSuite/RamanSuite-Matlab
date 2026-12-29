function [out, cal] = calibrateAxis(s, opts)
%CALIBRATEAXIS  Correct the wavenumber axis against a reference standard.
%
%   Spectrometers drift. A reference material with known line positions: Si at
%   520.7, diamond at 1332.5, or a neon/argon lamp, measured in the same
%   session gives the correction.
%
%   [out, cal] = raman.correct.calibrateAxis(S, Reference=REF, Known=520.7)
%   locates the reference line in REF, compares it with the known value, and
%   shifts S. CAL reports what was found, which is worth checking before
%   applying it to a whole dataset.
%
%   With two or more known lines the fit is linear (offset and scale) rather
%   than a pure shift, which catches dispersion errors a single line cannot.
%
%   Options:
%       Reference   spectrum / file / [x y] of the standard
%       Known       known position(s), cm^-1. Required with Reference.
%       Search      +/- window to look in, cm^-1 (default 15)
%       Window      [lo hi] to fit over instead, one row per known line. What
%                   the app's calibration dialog passes when you drag a range
%                   across the standard.
%       Method      any peak component in the library: "lorentzian"
%                   (default), "voigt", "gaussian", "pseudoVoigt", ... or
%                   "centroid" / "max" for no fit at all
%       Offset      apply this shift directly and skip the fitting
%       Model       "shift" (default) | "linear"
%       Params      struct array overriding the line fit, one element per
%                   parameter: Name ("line.w", "bg.a0", ...), Value (NaN =
%                   the automatic seed), Fixed (logical), Lower and Upper
%                   (NaN = the automatic bound). Fixing and bounding are
%                   independent: a parameter can be held, or limited, or both.
%
%   FITTING THE STANDARD.  A named lineshape is fitted properly, over a linear
%   background, by the same engine the Fit stage uses, so the line position
%   comes with a standard error and the fit itself can be looked at:
%
%       [~, cal] = raman.correct.calibrateAxis(si, Reference=si, ...
%                       Known=520.7, Method="voigt");
%       cal.found      % where the line actually is
%       cal.error      % and how well that is known
%       cal.fit{1}.plot
%
%   Which lineshape to use is a judgement about the instrument: a Lorentzian
%   is the intrinsic line, a Voigt is that convolved with the spectrometer's
%   Gaussian response, and on a well-resolved Si line the two agree to well
%   under the calibration you are trying to measure. Disagreement between them
%   is itself worth seeing.
%
%   Applying a stored calibration to a whole set:
%       [~, cal] = raman.correct.calibrateAxis(si, Reference=si, Known=520.7);
%       S = raman.correct.calibrateAxis(S, Offset=cal.offset);
%
%   See also raman.correct.darkSubtract, raman.correct.instrumentResponse

arguments
    s
    opts.Reference = []
    opts.Known   (1,:) double = []
    opts.Search  (1,1) double = 15
    opts.Window  (:,2) double = []
    opts.Method  (1,1) string = "lorentzian"
    opts.Offset  (1,1) double = NaN
    opts.Model   (1,1) string = "shift"
    opts.Params  struct = struct('Name', {}, 'Value', {}, 'Fixed', {}, ...
                                 'Lower', {}, 'Upper', {})
end

% ---- direct offset ------------------------------------------------------
if ~isnan(opts.Offset)
    cal = struct('offset', opts.Offset, 'scale', 1, 'found', [], ...
        'known', [], 'residual', [], 'error', [], 'method', "explicit", ...
        'fit', {{}});
    out = applyCal(s, cal);
    return
end

if isempty(opts.Reference) || isempty(opts.Known)
    error("raman:correct:noReference", ...
        "Give either Offset=, or both Reference= and Known=.");
end

ref = raman.correct.asSpectrum(opts.Reference, "calibration standard");
known = sort(opts.Known);
found = nan(size(known));
foundErr = nan(size(known));
fits = cell(1, numel(known));

if ~isempty(opts.Window) && size(opts.Window,1) ~= 1 && ...
        size(opts.Window,1) ~= numel(known)
    error("raman:correct:badWindow", ...
        "Window must be one [lo hi], or one row per known line; got %d rows " + ...
        "for %d line(s).", size(opts.Window,1), numel(known));
end

for k = 1:numel(known)
    % An explicit window is the region you chose to fit over (dragged
    % across the plot, usually) and it need not be centred on where the
    % line is supposed to be, which a Search window always is.
    if isempty(opts.Window)
        win = [known(k)-opts.Search, known(k)+opts.Search];
    elseif size(opts.Window,1) == 1
        win = opts.Window;
    else
        win = opts.Window(k,:);
    end
    try
        seg = ref.crop(win);
    catch
        error("raman:correct:lineNotInRange", ...
            "The standard covers [%.4g %.4g] cm^-1, which does not include " + ...
            "the search window [%.4g %.4g] around the expected line at %.4g.", ...
            ref.xRange(1), ref.xRange(2), win(1), win(2), known(k));
    end
    [found(k), foundErr(k), fits{k}] = locate(seg.x, seg.y, opts.Method, opts.Params);
end

bad = isnan(found);
if any(bad)
    error("raman:correct:lineNotFound", ...
        "Could not locate the reference line(s) at %s cm^-1. Widen Search= " + ...
        "or check the standard spectrum.", mat2str(known(bad)));
end

if opts.Model == "linear" && numel(known) >= 2
    p = polyfit(found, known, 1);
    scale = p(1); offset = p(2);
    residual = known - polyval(p, found);
elseif opts.Model == "linear"
    error("raman:correct:tooFewLines", ...
        "Model='linear' needs at least two known lines; %d given.", numel(known));
else
    scale = 1;
    offset = mean(known - found);
    residual = known - (found + offset);
end

cal = struct('offset', offset, 'scale', scale, 'found', found, ...
    'known', known, 'residual', residual, 'error', foundErr, ...
    'method', opts.Method, 'fit', {fits});

if abs(offset) > 5*opts.Search
    warning("raman:correct:largeOffset", ...
        "Calibration offset is %.4g cm^-1, which is large. Check that the " + ...
        "right line was found before applying this.", offset);
end

out = applyCal(s, cal);
end

% ===========================================================================
function out = applyCal(s, cal)
if isa(s, "raman.SpectrumSet")
    out = s;
    if out.isShared
        out.x = cal.scale .* out.x + cal.offset;
        out = out.addHistory("calibrateAxis", ...
            struct('offset', cal.offset, 'scale', cal.scale));
    else
        out = out.apply(@(sp) applyCal(sp, cal), Label="calibrateAxis");
    end
    return
end
xNew = cal.scale .* s.x + cal.offset;
out = s;
out.x = xNew;
out = out.addHistory("calibrateAxis", ...
    struct('offset', cal.offset, 'scale', cal.scale, 'method', cal.method));
end

function [xc, se, R] = locate(x, y, method, over)
%LOCATE  Find a line centre inside an already-cropped window.
%   Returns the centre, its standard error where there is one, and the fit it
%   came from so that it can be looked at rather than trusted.
y = y(:); x = x(:);
se = NaN; R = [];

if method == "max"
    [~, k] = max(y);
    xc = x(k);
    return
end
if method == "centroid"
    w = y - min(y);
    w(w < 0.1*max(w)) = 0;      % ignore the wings, which bias a centroid
    if sum(w) == 0, xc = NaN; else, xc = sum(x.*w)/sum(w); end
    return
end

% --- a named lineshape, fitted ------------------------------------------
% The same engine, library and parameter conventions as the Fit stage: a
% calibration line is a peak like any other, and a second way of fitting one
% would be a second way of being wrong.
try
    c = raman.model.get(method);
catch
    error("raman:correct:badMethod", ...
        "Method must be 'centroid', 'max', or a peak in the model library " + ...
        "(lorentzian, voigt, gaussian, pseudoVoigt, ...); got '%s'.", method);
end
if c.Kind ~= "peak"
    error("raman:correct:notAPeak", ...
        "'%s' is a %s, not a peak; a calibration line has to be fitted with " + ...
        "a lineshape.", method, c.Kind);
end

% Seeded by hand rather than from the component's defaults: "A" is a height
% in one lineshape and an area in another, and a Voigt started at its
% declared centre of 200 cm^-1 will never find a line at 520.
[~, k] = max(y);
edge = max(1, round(0.1*numel(y)));
base = median([y(1:edge); y(end-edge+1:end)]);
height = y(k) - base;
half = y >= base + height/2;
width = max(x(half)) - min(x(half));
if ~(width > 0) || ~isfinite(width), width = range(x)/10; end

try
    [p0, lb, ub] = raman.fit.seedPeak(c, x(k), height, width);
    M = raman.fit.Model();
    M = M.add(c, Label="line", P0=p0, Lower=lb, Upper=ub);
    M = M.add("linear", Label="bg", SeedX=x, SeedY=y);
    M = applyOverrides(M, over);
    R = raman.fit.fitSpectrum(raman.Spectrum(x, y), M);
    j = find(R.paramNames == "line.xc", 1);
    if isempty(j) || ~isfinite(R.P(j))
        xc = x(k); R = []; return
    end
    xc = R.P(j);
    if numel(R.SE) >= j, se = R.SE(j); end
    % A centre that has wandered outside the window it was found in is not a
    % measurement of anything; the raw maximum is the honest answer.
    if xc < min(x) || xc > max(x)
        xc = x(k); se = NaN; R = [];
    end
catch ME
    % A fixed value or bound you set that cannot be satisfied is your
    % mistake to see, not one to hide behind the raw maximum.
    if ME.identifier == "raman:correct:badOverride", rethrow(ME), end
    xc = x(k);          % fall back to the raw maximum rather than failing
    R = [];
end
end

function M = applyOverrides(M, over)
%APPLYOVERRIDES  The values, fixes and bounds set by hand, over the seeds.
names = M.paramNames;
for i = 1:numel(over)
    o = over(i);
    if ~any(names == string(o.Name)), continue, end   % another shape's
    [t, p] = M.paramIndex(o.Name);
    lo = M.Terms(t).Lower(p); hi = M.Terms(t).Upper(p);
    if isfinite(o.Lower), lo = o.Lower; end
    if isfinite(o.Upper), hi = o.Upper; end
    if lo >= hi
        error("raman:correct:badOverride", ...
            "%s: the lower bound %g is not below the upper bound %g.", ...
            o.Name, lo, hi);
    end
    v = M.Terms(t).P0(p);
    if isfinite(o.Value), v = o.Value; end
    if logical(o.Fixed) && (v < lo || v > hi)
        error("raman:correct:badOverride", ...
            "%s is fixed at %g, outside its bounds [%g %g].", o.Name, v, lo, hi);
    end
    v = min(max(v, lo), hi);
    M = M.setParam(o.Name, Lower=lo, Upper=hi, Value=v, Fixed=logical(o.Fixed));
end
end
