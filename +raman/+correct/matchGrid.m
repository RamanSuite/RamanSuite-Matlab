function y = matchGrid(ref, x, what)
%MATCHGRID  Interpolate a reference spectrum onto a target abscissa.
%
%   Warns rather than fails when the target extends beyond the reference, since
%   extrapolating an instrument response or a dark frame past its measured range
%   is a real risk of quiet nonsense and the user should know it happened.

arguments
    ref (1,1) raman.Spectrum
    x   (:,1) double
    what (1,1) string = "reference"
end

if isequal(ref.x, x)
    y = ref.y;
    return
end

lo = min(ref.x); hi = max(ref.x);
nOut = nnz(x < lo | x > hi);
if nOut > 0
    warning("raman:correct:extrapolating", ...
        "%d of %d points lie outside the %s's range [%.4g %.4g]; " + ...
        "those values are extrapolated.", nOut, numel(x), what, lo, hi);
end
y = interp1(ref.x, ref.y, x, "linear", "extrap");
end
