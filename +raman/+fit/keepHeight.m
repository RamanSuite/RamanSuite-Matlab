function M = keepHeight(M, label, height)
%KEEPHEIGHT  Rescale a peak's amplitude so it is HEIGHT tall again.
%
%   M = raman.fit.keepHeight(M, LABEL, HEIGHT) multiplies the amplitude of
%   term LABEL by whatever brings the top of its curve back to HEIGHT.
%
%   Narrowing a Voigt at fixed area makes it taller: its "A" is an area,
%   so changing a width by hand, or holding wG at the instrument resolution,
%   would otherwise turn a modest peak into a spike that dwarfs the data.
%   Call this after such a change with the height the peak had before.
%   For a shape whose A is already a height nothing changes.
%
%   See also raman.fit.termShape, raman.fit.setResolution

t = M.termIndex(label);
T = M.Terms(t);
pn = string(T.Comp.paramNames);
ia = find(ismember(pn, ["A" "I" "amp" "Amplitude" "height" "h"]), 1);
if isempty(ia) || ~(height > 0), return, end
[~, ~, now] = raman.fit.termShape(T.Comp, T.P0);
if ~(now > 0), return, end
v = T.P0(ia) * height / now;
name = T.Label + "." + pn(ia);
up = T.Upper(ia);
if v > up, M = M.setParam(name, Upper=v * 1.5); end
M = M.setParam(name, Value=v);
end
