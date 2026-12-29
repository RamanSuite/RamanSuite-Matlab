function [resp, info] = instrumentResponse(white, opts)
%INSTRUMENTRESPONSE  Build the spectral response curve from a white-light scan.
%
%   Grating efficiency, detector quantum efficiency and especially the edge
%   filter all shape the measured intensity. Near the notch this is severe: the
%   low-wavenumber side of a Raman spectrum can be suppressed by tens of
%   percent, which distorts every low-energy mode and any integrated weight.
%
%   R = raman.correct.instrumentResponse(WHITE, Dark=DARK) returns a
%   raman.Spectrum holding the normalised response. Divide spectra by it:
%
%       R = raman.correct.instrumentResponse(white, Dark=dark);
%       S = raman.correct.applyResponse(S, R);
%
%   Options:
%       Dark          dark frame for the white-light scan (strongly advised)
%       DarkFit       fit the dark with a polynomial of this order before
%                     subtracting, instead of subtracting it point by point.
%                     [] (default) subtracts directly; a small order such as 4
%                     suppresses the dark's own read noise.
%       Lamp          known lamp emission (spectrum/file/[x y]). When given, the
%                     response is (white-dark)/lamp, which is the physically
%                     correct calibration. Without it the response is the raw
%                     lamp-times-instrument product, adequate only for
%                     comparing spectra measured on the same setup.
%       Smooth        loess span as a fraction of the range (default 0.04).
%                     0 disables smoothing.
%       ResponseFit   "smooth" (default): the loess above. "polynomial": a
%                     polynomial of order PolyOrder fitted to the response
%                     instead. "none": the response as measured.
%       PolyOrder     order for ResponseFit="polynomial" (default 6)
%       Range         [lo hi] the response is built over (default: all of the
%                     white-light scan). Outside it the response is held at
%                     its end values.
%       SmoothStage   "before" (default) smooths the raw response, so the
%                     smoothing does what it is for, removing lamp shot
%                     noise. "after" smooths the finished curve, which also
%                     rounds off the corner PlateauAbove introduces. Choose
%                     "after" if a hard kink at the plateau edge is a problem,
%                     and be aware it lets the plateau bleed into the data.
%       Normalize     "max" (default) | "none" | "atX"
%       NormX         wavenumber to normalise at when Normalize="atX"
%       PlateauAbove  force the response to 1 above this wavenumber. Use when
%                     the lamp scan is noisy far from the notch and only the
%                     filter edge matters. [] (default) leaves it alone.
%       FloorScale    rescale the region below PlateauAbove into
%                     [FloorScale 1]. This is a cosmetic flattening of the
%                     correction's aggressiveness near the notch; it is not
%                     physical, so it is off ([]) unless asked for.
%       MinResponse   clamp the response from below (default 1e-3), since
%                     dividing by a near-zero response amplifies noise without
%                     limit.
%
%   INFO reports the intermediate curves, for plotting in the app's correction
%   tab so the user can see what the correction is actually doing.
%
%   See also raman.correct.applyResponse, raman.correct.darkSubtract

arguments
    white
    opts.Dark         = []
    opts.DarkFit      (1,:) double = []
    opts.Lamp         = []
    opts.Smooth       (1,1) double = 0.04
    opts.SmoothStage  (1,1) string = "before"
    opts.Normalize    (1,1) string = "max"
    opts.NormX        (1,1) double = NaN
    opts.PlateauAbove (1,:) double = []
    opts.FloorScale   (1,:) double = []
    opts.MinResponse  (1,1) double = 1e-3
    opts.ResponseFit  (1,1) string {mustBeMember(opts.ResponseFit, ["smooth" "polynomial" "none"])} = "smooth"
    opts.PolyOrder    (1,1) double {mustBeInteger, mustBeNonnegative} = 6
    opts.Range        (1,:) double = []
end

w = raman.correct.asSpectrum(white, "white-light scan");
if numel(opts.Range) == 2 && all(isfinite(opts.Range)) && opts.Range(2) > opts.Range(1)
    w = w.crop(opts.Range);
end
x = w.x;
y = w.y;

% --- dark -----------------------------------------------------------------
darkUsed = "none";
ydRaw = nan(size(x));
if ~isempty(opts.Dark)
    d = raman.correct.asSpectrum(opts.Dark, "white-light dark");
    % As measured, for drawing: blank where the dark was not measured.
    ydRaw = interp1(d.x, d.y, x, "linear", NaN);
    if isempty(opts.DarkFit)
        % Subtracted as measured: here going past its range matters, so say so.
        yd = raman.correct.matchGrid(d, x, "white-light dark");
        darkUsed = "direct";
    else
        % Centred and scaled, so a high order stays well conditioned.
        f = raman.correct.darkPolynomial(d, opts.DarkFit);
        yd = f(x);
        darkUsed = sprintf("poly%d", opts.DarkFit);
    end
    y = y - yd;
else
    yd = zeros(size(x));
    warning("raman:correct:noDark", ...
        "No dark frame given for the white-light scan; the detector offset " + ...
        "will be carried into the response curve.");
end
rawResponse = y;

% --- divide by the known lamp emission, when available --------------------
if ~isempty(opts.Lamp)
    L = raman.correct.asSpectrum(opts.Lamp, "lamp reference");
    yl = raman.correct.matchGrid(L, x, "lamp reference");
    bad = yl <= 0;
    if any(bad)
        error("raman:correct:badLamp", ...
            "The lamp reference is zero or negative at %d point(s); " + ...
            "cannot divide by it.", nnz(bad));
    end
    y = y ./ yl;
end

if ~ismember(opts.SmoothStage, ["before" "after"])
    error("raman:correct:badSmoothStage", ...
        "SmoothStage must be 'before' or 'after', got '%s'.", opts.SmoothStage);
end

% --- smooth, or fit -------------------------------------------------------
switch opts.ResponseFit
    case "smooth",     doSmooth = @(v) smoothCurve(x, v, opts.Smooth);
    case "polynomial", doSmooth = @(v) polyCurve(x, v, opts.PolyOrder);
    otherwise,         doSmooth = @(v) v;
end
if opts.SmoothStage == "before"
    y = doSmooth(y);
end
smoothed = y;

% --- normalise ------------------------------------------------------------
switch opts.Normalize
    case "max"
        y = y ./ max(y);
    case "atX"
        if isnan(opts.NormX)
            error("raman:correct:noNormX", "Normalize='atX' needs NormX=.");
        end
        y = y ./ interp1(x, y, opts.NormX, "linear", "extrap");
    case "none"
    otherwise
        error("raman:correct:badNormalize", ...
            "Normalize must be 'max', 'atX' or 'none'; got '%s'.", opts.Normalize);
end

% --- plateau and floor ----------------------------------------------------
if ~isempty(opts.PlateauAbove)
    y(x >= opts.PlateauAbove) = 1;
    if ~isempty(opts.FloorScale)
        k = x < opts.PlateauAbove;
        if any(k)
            lo = min(y(k)); hi = max(y(k));
            if hi > lo
                y(k) = opts.FloorScale + (y(k) - lo) .* (1 - opts.FloorScale) / (hi - lo);
            end
        end
    end
end

beforeFit = y;          % normalised, edge-treated, not yet smoothed or fitted
if opts.SmoothStage == "after"
    y = doSmooth(y);
end

% --- clamp ----------------------------------------------------------------
nClamped = nnz(y < opts.MinResponse);
if nClamped > 0
    warning("raman:correct:responseClamped", ...
        "%d response point(s) below %.3g were clamped; spectra there are " + ...
        "not reliably correctable.", nClamped, opts.MinResponse);
    y = max(y, opts.MinResponse);
end

resp = raman.Spectrum(x, y, Name="instrument response", ...
    xUnit=w.xUnit, yUnit="relative");
resp = resp.addHistory("instrumentResponse", struct( ...
    'dark', darkUsed, 'lamp', ~isempty(opts.Lamp), 'smooth', opts.Smooth, ...
    'smoothStage', opts.SmoothStage, 'normalize', opts.Normalize, ...
    'nClamped', nClamped));

info = struct('x', x, 'white', w.y, 'dark', yd, 'darkRaw', ydRaw, ...
    'rawResponse', rawResponse, 'smoothed', smoothed, 'beforeFit', beforeFit, ...
    'response', y, 'darkUsed', darkUsed);
end

function y = polyCurve(x, y, order)
%POLYCURVE  A polynomial through the response, on centred and scaled x.
mu = [mean(x), max(std(x), eps)];
p = polyfit((x - mu(1)) / mu(2), y, order);
y = polyval(p, (x - mu(1)) / mu(2));
end

% ===========================================================================
function y = smoothCurve(x, y, span)
if span <= 0, return, end
if exist("smooth", "file") == 2
    y = smooth(x, y, span, "loess");
else
    % Curve Fitting Toolbox absent: a moving average over the same span is a
    % fair substitute for a response curve, which is smooth by nature.
    n = max(3, round(span * numel(x)));
    y = movmean(y, n);
    warning("raman:correct:noLoess", ...
        "Curve Fitting Toolbox not available; used a %d-point moving " + ...
        "average instead of loess.", n);
end
end
