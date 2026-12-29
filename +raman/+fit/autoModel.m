function [M, seeds] = autoModel(s, opts)
%AUTOMODEL  Build a starting model from the data: a background plus N peaks.
%
%   M = raman.fit.autoModel(S) inspects spectrum S, finds candidate peaks and
%   returns a raman.fit.Model of one background term plus one peak term per
%   candidate, already seeded and bounded.
%
%   [M, SEEDS] = ... also returns the candidate table that was used.
%
%   Options
%     Range       [lo hi] to model (default: the whole spectrum)
%     Peaks       the most to keep, strongest first (default Inf: every one
%                 that passes Sigma), or an explicit vector of positions, in
%                 which case no searching is done
%     Sigma       how many noise sigmas a peak must stand above (default 3)
%     Shoulders   also take shoulders, from the curvature (default true)
%     Shape       peak component name (default "lorentzian")
%     Background  background component name, or "" for none (default "linear")
%     Labels      names for the peak terms (default p1, p2, ...)
%     Smooth, MinSeparation  passed to raman.fit.detectPeaks
%
%   Peaks are found by raman.fit.detectPeaks: where the slope turns from
%   rising to falling (or the curvature dips, for a shoulder), kept only when
%   they stand Sigma times the noise above their surroundings.
%
%   This is a starting point to edit, not an answer. How many peaks a spectrum
%   really has is a question about the sample; what this does is save the
%   typing once you have decided.
%
%       [M, seeds] = raman.fit.autoModel(s, Range=[150 400], Peaks=3, ...
%                                        Shape="voigt", Background="quadratic");
%       R = raman.fit.fitSpectrum(s, M, Range=[150 400]);
%
%   See also raman.fit.seedPeaks, raman.fit.Model, raman.fit.fitSpectrum

arguments
    s
    opts.Range (1,2) double = [-Inf Inf]
    opts.Peaks = Inf
    opts.Sigma (1,1) double {mustBePositive} = 3
    opts.Shoulders (1,1) logical = true
    opts.Shape (1,1) string = "lorentzian"
    opts.Background (1,1) string = "linear"
    opts.Labels (1,:) string = string.empty(1,0)
    opts.MinSeparation (1,1) double = NaN
    opts.Smooth (1,1) double = 5
    opts.Name (1,1) string = ""
end

if ~isa(s, "raman.Spectrum")
    s = raman.correct.asSpectrum(s, "spectrum");
end
k = s.x >= opts.Range(1) & s.x <= opts.Range(2) & isfinite(s.y);
if nnz(k) < 5
    error("raman:fit:emptyRange", ...
        "Range [%g %g] leaves too few points (%d).", ...
        opts.Range(1), opts.Range(2), nnz(k));
end
x = s.x(k); y = s.y(k);

M = raman.fit.Model(Name=opts.Name);

% Background first, so it is term 1 and the peaks read in x order after it.
if strlength(opts.Background) > 0
    bg = raman.model.get(opts.Background);
    M = M.add(bg, Label="bg", SeedX=x, SeedY=y);
end

if isnumeric(opts.Peaks) && numel(opts.Peaks) > 1
    pos = opts.Peaks(:);
    wid = repmat(estimateWidth(x), numel(pos), 1);
    base = baselineAt(x, y, pos);
    hgt = interp1(x, y, pos, "linear", "extrap") - base;
    seeds = table(pos, hgt, wid, hgt, ...
        VariableNames=["Position" "Height" "Width" "Prominence"]);
else
    n = opts.Peaks;
    if ~isnumeric(n) || ~isscalar(n)
        error("raman:fit:badPeaks", ...
            "Peaks must be a count or a vector of positions.");
    end
    seeds = raman.fit.detectPeaks(x, y, Sigma=opts.Sigma, ...
        Shoulders=opts.Shoulders, MaxPeaks=n, ...
        MinSeparation=opts.MinSeparation, Smooth=opts.Smooth);
end

if isempty(seeds)
    warning("raman:fit:noPeaksFound", ...
        "No peak stood %g sigma above the noise in [%g %g]; the model has " + ...
        "only a background. Lower Sigma or give explicit positions.", ...
        opts.Sigma, min(x), max(x));
    return
end

shape = raman.model.get(opts.Shape);
if shape.Kind ~= "peak"
    warning("raman:fit:notAPeak", ...
        "Component '%s' is a %s, not a peak; using it anyway.", ...
        shape.Name, shape.Kind);
end

for i = 1:height(seeds)
    if i <= numel(opts.Labels)
        label = opts.Labels(i);
    else
        label = sprintf("p%d", i);
    end
    % The width was measured, so it is bounded close to what was measured:
    % left loose, a broad peak grows until it stands in for the background
    % and the background tilts to make room for it.
    [p0, lb, ub] = raman.fit.seedPeak(shape, seeds.Position(i), ...
        seeds.Height(i), seeds.Width(i), WidthFactor=3, ...
        CentreWindow=seeds.Width(i));
    M = M.add(shape, Label=label, P0=p0, Lower=lb, Upper=ub);
end
end

% =========================================================================
function w = estimateWidth(x)
w = max((max(x) - min(x)) / 40, 10 * median(abs(diff(x))));
end

function b = baselineAt(x, y, pos)
a1 = (y(end) - y(1)) / max(eps, x(end) - x(1));
b = y(1) + a1 * (pos - x(1));
end
