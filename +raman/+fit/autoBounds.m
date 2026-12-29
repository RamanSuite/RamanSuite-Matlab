function [M, notes] = autoBounds(M, x, y, opts)
%AUTOBOUNDS  Bounds for every parameter, read from the data.
%
%   M = raman.fit.autoBounds(M, X, Y) gives every free parameter of model M a
%   finite Lower and Upper worked out from the spectrum (X, Y), the data
%   the model is about to be fitted to. Nothing is left at -Inf or Inf.
%
%   PEAKS.  Each peak is measured where it sits in the data: the highest
%   point near its centre, the local floor under it, and the half-height
%   points either side.
%     centre     within half the half-width either side of the measured
%                maximum (a sharp peak gets a tight window, a broad one a
%                wide one), and never less than two points of the grid
%     width      from a quarter of the measured FWHM to three times it
%     amplitude  from 0 to whatever makes the peak 1.5x as tall as the data
%                there, at the widest the width bounds allow, so an
%                area-type amplitude (the Voigt's) is bounded as well as a
%                height
%   A peak too small or too buried to measure (a shoulder, a weak band) is
%   bounded from its own current shape instead.
%
%   BACKGROUNDS AND CONTINUA.  A parameter the term is linear in (an
%   amplitude, a polynomial coefficient, an offset) is bounded so the term
%   alone could reach twice the data's largest value: the coefficients of
%   a polynomial together, so they may still cancel, as a curve in raw x
%   needs (see jointLimits); a position may lie up
%   to one span beyond the data; a width or decay length runs from half a
%   point spacing to ten spans. Amplitudes of a background start at 0, so a
%   background term cannot turn into a negative one.
%
%   Every bound stays inside what the component itself declares, and always
%   contains the parameter's current value. Fixed parameters, tied ones and
%   any whose bounds are locked (Model.lockBounds) are left alone.
%
%   Options
%     Mode   "data" (default) works out every bound afresh;
%            "fill" only replaces the bounds that are still infinite
%     Only   term labels to touch (default: all)
%
%   [M, NOTES] = ... also returns one line per term saying what was used.
%
%   See also raman.fit.seedPeak, raman.fit.Model, raman.fit.fitSpectrum

arguments
    M
    x (:,1) double
    y (:,1) double
    opts.Mode (1,1) string {mustBeMember(opts.Mode, ["data" "fill"])} = "data"
    opts.Only (1,:) string = string.empty(1,0)
end

notes = strings(0,1);
k = isfinite(x) & isfinite(y);
x = x(k); y = y(k);
if numel(x) < 5 || M.nTerms == 0, return, end
[x, o] = sort(x); y = y(o);
dx = median(diff(x));
if ~(dx > 0), dx = (max(x) - min(x)) / numel(x); end
span = max(x) - min(x);
Ymax = max(abs(y));
d = diff(y);
noise = 1.4826 * median(abs(d - median(d))) / sqrt(2);

names = M.paramNames;
locked = M.boundsLocked();
ties = M.ties();
fixed = M.fixed();
lo = M.lower(); hi = M.upper(); v = M.start();

CENTRE = ["xc" "w0" "x0" "centre" "center" "pos" "x1" "x2"];
WIDTH  = ["w" "wG" "wL" "Gamma" "gamma" "fwhm" "FWHM" "sigma" "w1" "w2" ...
          "tau" "xT"];
AMP    = ["A" "I" "amp" "Amplitude" "height" "h"];

i0 = 0;
for t = 1:M.nTerms
    T = M.Terms(t);
    c = T.Comp;
    m = numel(T.P0);
    ii = i0 + (1:m);
    i0 = i0 + m;
    if ~isempty(opts.Only) && ~ismember(T.Label, opts.Only), continue, end
    pn = string(c.paramNames);
    [dlo, dup] = c.bounds();
    p = T.P0;
    newLo = lo(ii); newHi = hi(ii);

    if c.Kind == "peak"
        [newLo, newHi, note] = peakBounds(c, p, pn, newLo, newHi);
    else
        [newLo, newHi, note] = backgroundBounds(c, p, pn, newLo, newHi);
    end
    notes(end+1, 1) = T.Label + ": " + note; %#ok<AGROW>

    % Inside the component's own limits, containing the current value, and
    % only where this function is allowed to write.
    newLo = max(newLo, dlo); newHi = min(newHi, dup);
    newLo = min(newLo, p);   newHi = max(newHi, p);
    for a = 1:m
        j = ii(a);
        if fixed(j) || locked(j) || strlength(ties(j)) > 0, continue, end
        if opts.Mode == "fill"
            if isinf(lo(j)) && isfinite(newLo(a)), lo(j) = newLo(a); end
            if isinf(hi(j)) && isfinite(newHi(a)), hi(j) = newHi(a); end
        else
            if isfinite(newLo(a)), lo(j) = newLo(a); end
            if isfinite(newHi(a)), hi(j) = newHi(a); end
        end
        if lo(j) >= hi(j)
            pad = max(abs(v(j)), 1) * 1e-3;
            lo(j) = v(j) - pad; hi(j) = v(j) + pad;
        end
    end
end

% Written back term by term, through the model's own bookkeeping.
for j = 1:numel(names)
    if fixed(j) || locked(j) || strlength(ties(j)) > 0, continue, end
    M = M.setParam(names(j), Lower=lo(j), Upper=hi(j));
end

% =====================================================================
    function [nl, nh, note] = peakBounds(c, p, pn, nl, nh)
        ic = find(ismember(pn, CENTRE), 1);
        iw = find(ismember(pn, WIDTH));
        ia = find(ismember(pn, AMP), 1);
        if isempty(ia), ia = find(~ismember(1:numel(pn), [ic iw]), 1); end
        % The term's own shape: where it peaks and how wide it is now.
        [own.x, own.F, own.H] = shapeOf(c, p);
        if isempty(ic), xc = own.x; else, xc = p(ic); end
        F0 = own.F; if ~(F0 > 0), F0 = max(span/40, 4*dx); end
        % The data there.
        meas = measure(xc, F0);
        if meas.ok
            F = meas.F; H = meas.H;
            note = sprintf("measured at %.4g: FWHM %.3g, height %.3g", meas.x, F, H);
        else
            F = F0; H = max(y) - min(y);
            note = "too weak to measure; bounded from its own shape";
        end
        if ~isempty(ic)
            if meas.ok
                dl = max(0.5 * meas.hwl, 2*dx); dr = max(0.5 * meas.hwr, 2*dx);
                nl(ic) = min(xc, meas.x) - dl;
                nh(ic) = max(xc, meas.x) + dr;
            else
                nl(ic) = xc - max(F, 3*dx);
                nh(ic) = xc + max(F, 3*dx);
            end
        end
        for a = reshape(iw, 1, [])
            if pn(a) == "wG" || pn(a) == "wL"
                nl(a) = max(0.01, dx/10);
            else
                nl(a) = max(dx/2, F/4);
            end
            nh(a) = 3 * F;
        end
        if ~isempty(ia)
            % The amplitude that makes the peak 1.5x the data's height when
            % the widths are as wide as they are now allowed to be.
            q = p;
            for a = reshape(iw, 1, []), q(a) = max(nh(a), p(a)); end
            if q(ia) == 0, q(ia) = 1; end
            [~, ~, hWide] = shapeOf(c, q);
            if hWide > 0
                nh(ia) = abs(q(ia)) * 1.5 * max(H, noise) / hWide;
            else
                nh(ia) = max(abs(p(ia)), 1) * 10;
            end
            nl(ia) = 0;
        end
        % Anything still open, around where it is.
        open = ~isfinite(nl) | ~isfinite(nh);
        for a = find(open)
            s = max(abs(p(a)), 1);
            if ~isfinite(nl(a)), nl(a) = p(a) - 10*s; end
            if ~isfinite(nh(a)), nh(a) = p(a) + 10*s; end
        end
    end

    function [nl, nh, note] = backgroundBounds(c, p, pn, nl, nh)
        note = "bounded by the data's range";
        isPos = ismember(pn, CENTRE);
        isWid = ismember(pn, WIDTH) & ~ismember(pn, AMP);
        np = numel(pn);
        lin = false(1, np); G = zeros(numel(x), np);
        for a = 1:np
            [lin(a), g0, g1] = linearIn(c, p, a);
            if lin(a), G(:, a) = g1 - g0; end
        end
        Kjoint = jointLimits(G(:, lin), Ymax);
        kj = zeros(1, np); kj(lin) = Kjoint;
        for a = 1:np
            if lin(a)
                % How much the term changes per unit of this parameter.
                unit = max(abs(G(:, a)));
                if kj(a) > 0
                    K = kj(a);
                elseif unit > 0
                    K = 2 * Ymax / unit;
                else
                    K = 10 * max(abs(p(a)), 1);
                end
                [dl, ~] = c.bounds();
                if ismember(pn(a), [AMP "c0"]) || dl(a) >= 0
                    nl(a) = 0;
                else
                    nl(a) = -K;
                end
                nh(a) = K;
            elseif isPos(a)
                nl(a) = min(x) - span; nh(a) = max(x) + span;
            elseif isWid(a)
                nl(a) = dx/2; nh(a) = 10 * span;
            else
                s = max(abs(p(a)), 1);
                nl(a) = p(a) - 10*s; nh(a) = p(a) + 10*s;
            end
            if ~isfinite(nl(a)), nl(a) = p(a) - 10*max(abs(p(a)), 1); end
            if ~isfinite(nh(a)), nh(a) = p(a) + 10*max(abs(p(a)), 1); end
        end
    end

    function [isLin, g0, g1] = linearIn(c, p, a)
        %LINEARIN  Is the term an affine function of parameter A? Checked
        %   numerically, so a component you wrote yourself is read the same way.
        %   Tried at 0, 1 and 2, and at the value it has and a step either
        %   side: a position that moves nothing over the data at 0, 1 and 2
        %   (a step that sits below the data) is flat there, not linear.
        %   G1 - G0 is the change per unit.
        isLin = false; g0 = []; g1 = [];
        h = max(abs(p(a)), 1);
        try
            q = p; q(a) = 0; g0 = c.eval(q, x);
            q(a) = 1; g1 = c.eval(q, x);
            q(a) = 2; g2 = c.eval(q, x);
            q(a) = p(a) - h; f0 = c.eval(q, x);
            q(a) = p(a);     f1 = c.eval(q, x);
            q(a) = p(a) + h; f2 = c.eval(q, x);
        catch
            return
        end
        all6 = [g0; g1; g2; f0; f1; f2];
        if ~all(isfinite(all6)), return, end
        sc = max([abs(all6); eps]);
        unit = max(abs(g1 - g0));
        isLin = unit > 1e-9 * sc && ...
            max(abs(g2 - 2*g1 + g0)) <= 1e-8 * sc && ...
            max(abs(f2 - 2*f1 + f0)) <= 1e-8 * sc && ...
            max(abs((f2 - f0)/(2*h) - (g1 - g0))) <= 1e-8 * sc;
    end

    function [xp, F, H] = shapeOf(c, p)
        %SHAPEOF  Where the term peaks, its FWHM and its height, measured off
        %   its own curve on a fine grid.
        xs = linspace(min(x) - 0.1*span, max(x) + 0.1*span, 6001)';
        try
            f = c.eval(p, xs);
        catch
            xp = NaN; F = NaN; H = 0; return
        end
        [H, k] = max(f);
        xp = xs(k);
        if ~(H > 0), F = NaN; H = 0; return, end
        above = f >= H/2;
        l = k; while l > 1 && above(l-1), l = l - 1; end
        r = k; while r < numel(xs) && above(r+1), r = r + 1; end
        F = xs(r) - xs(l);
    end

    function s = measure(xc, F0)
        %MEASURE  The data's own peak near XC: its maximum, the floor under
        %   it, and the half-height points either side.
        s = struct('ok', false, 'x', xc, 'F', NaN, 'H', NaN, 'hwl', NaN, 'hwr', NaN);
        W = max(F0, 5*dx);
        near = abs(x - xc) <= W;
        wide = abs(x - xc) <= 3*W;
        if nnz(near) < 3 || nnz(wide) < 5, return, end
        floorY = min(y(wide));
        xi = find(near);
        [ym, k] = max(y(xi));
        k = xi(k);
        H = ym - floorY;
        if ~(H > 3 * max(noise, eps)), return, end
        half = floorY + H/2;
        l = k; while l > 1 && y(l-1) >= half && abs(x(l-1) - xc) <= 3*W, l = l - 1; end
        r = k; while r < numel(x) && y(r+1) >= half && abs(x(r+1) - xc) <= 3*W, r = r + 1; end
        % Interpolated crossings, so the width is not quantised to the grid.
        xl = x(l); xr = x(r);
        if l > 1, xl = interp1(y([l-1 l]), x([l-1 l]), half); end
        if r < numel(x), xr = interp1(y([r r+1]), x([r r+1]), half); end
        F = xr - xl;
        if ~(F > dx), return, end
        s = struct('ok', true, 'x', x(k), 'F', F, 'H', H, ...
            'hwl', x(k) - xl, 'hwr', xr - x(k));
    end
end

% =====================================================================
function K = jointLimits(G, Ymax)
%JOINTLIMITS  Bounds on the coefficients of a term linear in several
%   parameters at once (a polynomial): bounding each on its own would forbid
%   the large, cancelling coefficients a curved polynomial in raw x needs.
%   Any coefficients c for which the term stays within 2*Ymax of zero have
%   |G*c|_2 <= 2*Ymax*sqrt(n), and so |c_k| <= 2*Ymax*sqrt(n)*sqrt(inv(G'G)_kk):
%   wide enough never to cut off such a curve, finite all the same. Zeros
%   where it cannot say (one parameter, or a basis too degenerate to invert).
%   A local function, not a nested one, so its names stay its own.
m = size(G, 2);
K = zeros(1, m);
if m < 2, return, end
d = vecnorm(G);
if any(d == 0) || any(~isfinite(d)), return, end
Gs = G ./ d;
A = Gs' * Gs;
if rcond(A) < 1e-13, return, end
v = diag(inv(A))';
K = 2 * Ymax * sqrt(size(G, 1)) * sqrt(max(v, 0)) ./ d;
K(~isfinite(K)) = 0;
end
