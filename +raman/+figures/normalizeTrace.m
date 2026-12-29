function y = normalizeTrace(x, y, how)
%NORMALIZETRACE  Scale one trace for display.
%
%   "none" leaves it alone, "max" divides by its maximum, "area" by its
%   integral, "minmax" maps it to 0..1. Normalisation happens AFTER cropping,
%   so a zoomed panel is normalised on what it shows, which is what makes
%   two spectra comparable in a zoom, and what the earlier softening figures
%   did by hand.
%
%   See also raman.figures.waterfall, raman.figures.overlay

arguments
    x (:,1) double
    y (:,1) double
    how (1,1) string = "none"
end

if isempty(y), return, end
switch lower(how)
    case "none"
    case "max"
        m = max(y);
        if m ~= 0, y = y / m; end
    case "area"
        a = trapz(x, y);
        if a ~= 0, y = y / a; end
    case "minmax"
        lo = min(y); hi = max(y);
        if hi > lo, y = (y - lo) / (hi - lo); end
    otherwise
        error("raman:figures:badNormalize", ...
            "Normalize must be ""none"", ""max"", ""area"" or ""minmax""; " + ...
            "got ""%s"".", how);
end
end
