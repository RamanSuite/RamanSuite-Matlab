function [p0, lb, ub] = seedPeak(comp, pos, height, width, opts)
%SEEDPEAK  Start values that put any peak component where you want it.
%
%   [P0, LB, UB] = raman.fit.seedPeak(COMP, POS, HEIGHT, WIDTH) returns a
%   parameter vector for component COMP describing a peak centred at POS, of
%   about HEIGHT and FWHM about WIDTH, together with sensible bounds around it.
%
%   The point of this function is that "A" does not mean the same thing in
%   every lineshape; it is a height in the Lorentzian, an integrated area in
%   the Voigt, an oscillator strength in the DHO, and whatever you chose in a
%   component you wrote yourself. So the centre and width parameters are set
%   by name, and then the amplitude is found *numerically*: the component is
%   evaluated and its scale parameter multiplied by whatever brings its
%   maximum to HEIGHT. That works for any additive shape without this function
%   needing to know its algebra.
%
%   Options
%     CentreWindow  half-width of the bound placed on the centre, in x units
%                   (default 3*WIDTH). Bounding the centre is what stops two
%                   peaks in a crowded region from swapping places.
%     WidthFactor   widths are bounded to [WIDTH/f, WIDTH*f] (default 6)
%     Bound         false returns the component's own bounds untouched
%
%   See also raman.fit.seedPeaks, raman.fit.autoModel, raman.fit.Model

arguments
    comp
    pos    (1,1) double
    height (1,1) double
    width  (1,1) double
    opts.CentreWindow (1,1) double = NaN
    opts.WidthFactor  (1,1) double = 6
    opts.Bound (1,1) logical = true
end

if ~isa(comp, "raman.model.Component")
    comp = raman.model.get(string(comp));
end
width = max(abs(width), 1e-3);

names = string(comp.paramNames);
p0 = reshape(comp.Params.Default, 1, []);
lb = reshape(comp.Params.Lower, 1, []);
ub = reshape(comp.Params.Upper, 1, []);

CENTRE = ["xc" "w0" "x0" "centre" "center" "pos"];
WIDTH  = ["w" "wG" "wL" "Gamma" "gamma" "fwhm" "FWHM" "sigma"];
AMP    = ["A" "I" "amp" "Amplitude" "height" "h"];

isCentre = ismember(names, CENTRE);
isWidth  = ismember(names, WIDTH);

p0(isCentre) = pos;

% Two widths in one shape (Voigt) share the job: each set so their combination
% lands near the requested FWHM rather than each being the full width.
nw = nnz(isWidth);
if nw == 1
    p0(isWidth) = width;
elseif nw > 1
    p0(isWidth) = 0.6 * width;
end

% Amplitude by measurement, not by algebra.
ia = find(ismember(names, AMP), 1);
if isempty(ia)
    ia = find(~isCentre & ~isWidth, 1);    % the first free scale-ish parameter
end
if ~isempty(ia) && height ~= 0
    probe = p0;
    if probe(ia) == 0, probe(ia) = 1; end
    xp = (pos - 4*width : width/20 : pos + 4*width)';
    if numel(xp) < 10, xp = linspace(pos - 4*width, pos + 4*width, 200)'; end
    try
        yp = comp.eval(probe, xp);
        peak = max(abs(yp));
        if isfinite(peak) && peak > 0
            p0(ia) = probe(ia) * height / peak * sign1(yp);
        end
    catch
        % A component that will not evaluate at this seed keeps its defaults;
        % the fit will report the trouble rather than this function guessing.
    end
end

if opts.Bound
    win = opts.CentreWindow;
    if isnan(win), win = 3 * width; end
    lb(isCentre) = max(lb(isCentre), pos - win);
    ub(isCentre) = min(ub(isCentre), pos + win);
    f = max(opts.WidthFactor, 1.01);
    lb(isWidth) = max(lb(isWidth), width / f * 0.1);
    ub(isWidth) = min(ub(isWidth), width * f);
end

% Keep the seed legal even where a component's own bounds are tighter than
% the window we just asked for.
bad = lb > ub;
lb(bad) = reshape(comp.Params.Lower(bad), 1, []);
ub(bad) = reshape(comp.Params.Upper(bad), 1, []);
p0 = min(max(p0, lb), ub);
end

function s = sign1(y)
[~, k] = max(abs(y));
s = sign(y(k));
if s == 0, s = 1; end
end
