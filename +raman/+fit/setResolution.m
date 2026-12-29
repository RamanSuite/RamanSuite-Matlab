function M = setResolution(M, res, opts)
%SETRESOLUTION  Put the instrument resolution into every Voigt of a model.
%
%   M = raman.fit.setResolution(M, RES) sets the Gaussian width wG of every
%   Voigt term to RES, the spectrometer's resolution (its Gaussian FWHM, in
%   the units of the axis), and holds it there. The Lorentzian width wL is
%   then whatever keeps the peak's overall FWHM where it was, and the area A
%   whatever keeps its height, so the peak on the plot does not jump.
%
%   Options
%     Fix     hold wG at RES during the fit (default true); false only starts
%             it there
%     Labels  terms to change (default: every term with a wG and a wL)
%
%   The Voigt FWHM is taken from Olivero & Longbothum (1977):
%       F = 0.5346 wL + sqrt(0.2166 wL^2 + wG^2)
%
%   See also raman.fit.keepHeight, raman.fit.termShape

arguments
    M
    res (1,1) double {mustBePositive}
    opts.Fix (1,1) logical = true
    opts.Labels (1,:) string = string.empty(1,0)
end

for t = 1:M.nTerms
    T = M.Terms(t);
    pn = string(T.Comp.paramNames);
    iG = find(pn == "wG", 1); iL = find(pn == "wL", 1);
    if isempty(iG) || isempty(iL), continue, end
    if ~isempty(opts.Labels) && ~ismember(T.Label, opts.Labels), continue, end
    [~, F, H] = raman.fit.termShape(T.Comp, T.P0);
    if ~(F > 0), F = 0.5346*T.P0(iL) + sqrt(0.2166*T.P0(iL)^2 + T.P0(iG)^2); end
    wL = lorentzPart(F, res);
    base = T.Label + ".";
    M = widen(M, base + "wG", res);
    M = M.setParam(base + "wG", Value=res, Fixed=opts.Fix);
    if ~T.Fixed(iL)
        M = widen(M, base + "wL", wL);
        M = M.setParam(base + "wL", Value=wL);
    end
    if H > 0, M = raman.fit.keepHeight(M, T.Label, H); end
end
end

function wL = lorentzPart(F, G)
% The wL that, with wG = G, gives a Voigt of FWHM F. A peak no wider than the
% resolution is all Gaussian: its Lorentzian part is made small, not zero.
if F <= G * 1.0001
    wL = max(0.02 * G, 1e-3);
    return
end
a = 0.0692; b = -1.0692 * F; c = F^2 - G^2;
wL = (-b - sqrt(max(b^2 - 4*a*c, 0))) / (2*a);
wL = max(wL, 1e-3);
end

function M = widen(M, name, v)
% Make room for V inside the parameter's bounds, so setting it is not clamped.
[t, p] = M.paramIndex(name);
if ismember(name, M.LockedBounds), return, end
if v < M.Terms(t).Lower(p), M = M.setParam(name, Lower=v); end
if v > M.Terms(t).Upper(p), M = M.setParam(name, Upper=v); end
end
