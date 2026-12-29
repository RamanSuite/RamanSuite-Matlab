function [f, info] = darkPolynomial(dark, order)
%DARKPOLYNOMIAL  A polynomial fitted to a dark spectrum, as a function of x.
%
%   [F, INFO] = raman.correct.darkPolynomial(DARK, ORDER) fits a polynomial
%   of the given order to the dark counts and returns F, a function giving
%   the fitted dark at any x, and INFO: Order, RMS (of the residual), R2,
%   Range (the x the dark was measured over), and X, Y, Fit, Residual for
%   drawing.
%
%   Fitted on centred, scaled x so that high orders stay well conditioned.
%   Outside the measured range F holds the end values rather than
%   extrapolating, which for any order above one would run away.
%
%   This is what raman.correct.darkSubtract(..., Method="polynomial") takes
%   away from every spectrum.
%
%   See also raman.correct.darkSubtract

arguments
    dark
    order (1,1) double {mustBeInteger, mustBeNonnegative} = 3
end

d = raman.correct.asSpectrum(dark, "dark reference");
x = d.x(:); y = d.y(:);
k = isfinite(x) & isfinite(y);
x = x(k); y = y(k);
[x, o] = sort(x); y = y(o);
if numel(x) <= order
    error("raman:correct:darkTooShort", ...
        "A polynomial of order %d needs more than %d dark points; the dark " + ...
        "has %d.", order, order, numel(x));
end
mu = [mean(x), max(std(x), eps)];
p = polyfit((x - mu(1)) / mu(2), y, order);
lo = min(x); hi = max(x);
f = @(xq) polyval(p, (min(max(xq(:), lo), hi) - mu(1)) / mu(2));

if nargout > 1
    fit = f(x);
    r = y - fit;
    info = struct('Order', order, 'RMS', sqrt(mean(r.^2)), ...
        'R2', 1 - sum(r.^2) / max(sum((y - mean(y)).^2), eps), ...
        'Range', [lo hi], 'X', x, 'Y', y, 'Fit', fit, 'Residual', r, ...
        'Name', string(d.name));
end
end
