function out = normalize(s, opts)
%NORMALIZE  Scale a spectrum by a chosen convention.
%
%   Options for Method:
%       "max"     divide by the maximum                      (default)
%       "area"    divide by the trapezoidal area
%       "range"   map [min max] onto [0 1]
%       "atX"     divide by the value at NormX
%       "region"  divide by the mean over Region = [lo hi]
%       "vector"  divide by the Euclidean norm
%       "value"   divide by Value, a number you give
%       "snv"     standard normal variate: subtract mean, divide by std.
%                 The usual choice before multivariate analysis of maps.
%
%   Options:
%       Method   as above
%       Region   [lo hi] used by "region", and to restrict "max"/"area"
%       NormX    wavenumber used by "atX"
%       Value    the divisor for "value"
%
%   Accepts a raman.Spectrum or a raman.SpectrumSet.

arguments
    s
    opts.Method (1,1) string = "max"
    opts.Region (1,:) double = []
    opts.NormX  (1,1) double = NaN
    opts.Value  (1,1) double = NaN
end

if isa(s, "raman.SpectrumSet")
    o = opts;
    out = s.apply(@(sp) raman.correct.normalize(sp, Method=o.Method, ...
        Region=o.Region, NormX=o.NormX, Value=o.Value), Label="normalize");
    return
end

x = s.x; y = s.y;
if isempty(opts.Region)
    k = true(size(x));
else
    k = x >= opts.Region(1) & x <= opts.Region(2);
    if ~any(k)
        error("raman:correct:emptyRegion", ...
            "Region [%g %g] selects no points of '%s'.", ...
            opts.Region(1), opts.Region(2), s.name);
    end
end

switch opts.Method
    case "max",    f = max(y(k));            yOut = y ./ f;
    case "area",   f = trapz(x(k), y(k));    yOut = y ./ f;
    case "vector", f = norm(y(k));           yOut = y ./ f;
    case "range"
        lo = min(y(k)); hi = max(y(k));
        f = hi - lo;
        yOut = (y - lo) ./ f;
    case "region", f = mean(y(k));           yOut = y ./ f;
    case "value",  f = opts.Value;           yOut = y ./ f;
    case "atX"
        if isnan(opts.NormX)
            error("raman:correct:noNormX", "Method='atX' needs NormX=.");
        end
        f = interp1(x, y, opts.NormX, "linear", "extrap");
        yOut = y ./ f;
    case "snv"
        f = std(y(k));
        yOut = (y - mean(y(k))) ./ f;
    otherwise
        error("raman:correct:badMethod", ...
            "Unknown normalisation '%s'. Use max, area, range, atX, region, " + ...
            "vector or snv.", opts.Method);
end

if ~isfinite(f) || f == 0
    error("raman:correct:degenerateNormalizer", ...
        "Normalising '%s' by method '%s' gave a factor of %g; the spectrum is " + ...
        "flat or empty over the chosen region.", s.name, opts.Method, f);
end

out = s.withY(yOut, "normalize", ...
    struct('method', opts.Method, 'factor', f, 'region', opts.Region));
end
