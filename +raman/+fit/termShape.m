function [xPeak, fwhm, height] = termShape(comp, p)
%TERMSHAPE  Where one peak term peaks, how wide it is and how tall.
%
%   [XPEAK, FWHM, HEIGHT] = raman.fit.termShape(COMP, P) evaluates component
%   COMP at parameters P on a fine grid around its centre and measures the
%   curve itself, so it is right for any lineshape, including a Voigt whose
%   "A" is an area and whose two widths are neither of them the FWHM.
%
%   See also raman.fit.keepHeight, raman.fit.setResolution

if ~isa(comp, "raman.model.Component"), comp = raman.model.get(string(comp)); end
pn = string(comp.paramNames);
p = reshape(p, 1, []);
ic = find(ismember(pn, ["xc" "w0" "x0" "centre" "center" "pos"]), 1);
iw = ismember(pn, ["w" "wG" "wL" "Gamma" "gamma" "fwhm" "FWHM" "sigma"]);
xc = 0; if ~isempty(ic), xc = p(ic); end
W = sum(abs(p(iw)));
if ~(W > 0), W = max(abs(xc), 1) * 0.05; end
xs = linspace(xc - 25*W, xc + 25*W, 8001)';
xPeak = xc; fwhm = NaN; height = 0;
try
    f = comp.eval(p, xs);
catch
    return
end
[height, k] = max(f);
xPeak = xs(k);
if ~(height > 0), height = 0; return, end
above = f >= height/2;
l = k; while l > 1 && above(l-1), l = l - 1; end
r = k; while r < numel(xs) && above(r+1), r = r + 1; end
fwhm = xs(r) - xs(l);
end
