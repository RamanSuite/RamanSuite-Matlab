function [out, base] = baseline(s, opts)
%BASELINE  Subtract a smooth baseline (fluorescence, a substrate) found by
%   asymmetric least squares.
%
%   [out, base] = raman.correct.baseline(S) subtracts from spectrum (or set) S
%   the baseline z found by penalised least squares (Eilers & Boelens 2005):
%
%       minimise  sum_i w_i (y_i - z_i)^2  +  lambda * sum_i (d^2 z_i)^2
%
%   The second term keeps z smooth; the weights make it asymmetric: points
%   above z (the Raman lines) count for almost nothing and points below it
%   count fully, so z settles under the lines, along the background.
%   BASE is the baseline, as a spectrum (or set) on the same axis.
%
%   Options
%     Method   "arpls" (default): asymmetrically reweighted penalised least
%              squares (Baek et al., Analyst 140 (2015) 250), the weights
%              follow from the noise of the points below the baseline, so
%              only Lambda needs choosing.
%              "als": the original asymmetric least squares, points above
%              get weight P, below 1 - P.
%     Lambda   smoothness (default 1e6). Larger: stiffer, broader background.
%              It scales with the number of points: about 1e4 for a narrow
%              feature over a few hundred points, 1e6-1e8 for a slow
%              fluorescence slope over thousands.
%     P        the asymmetry of "als" (default 0.01; 0.001-0.05)
%     MaxIter  iterations (default 50; it usually settles in 10-20)
%     Region   [lo hi]: find the baseline from these points only and
%              subtract it there; outside the region the data are unchanged
%
%   WHEN NOT TO.  A baseline is whatever the method decides is not a peak. A
%   genuine broad signal: an electronic (Drude, marginal Fermi liquid)
%   continuum, a two-magnon band, a quasi-elastic wing, is physics, and this
%   removes it. Fit those as terms of the model instead (Fit stage), where
%   they keep their parameters and errors. Use this for fluorescence, a glass
%   or substrate background, and before a spectral weight or a peak search.
%
%   Accepts a raman.Spectrum or a raman.SpectrumSet.
%
%   See also raman.correct.darkSubtract, raman.physics.spectralWeight

arguments
    s
    opts.Method (1,1) string {mustBeMember(opts.Method, ["arpls" "als"])} = "arpls"
    opts.Lambda (1,1) double {mustBePositive} = 1e6
    opts.P (1,1) double {mustBeInRange(opts.P, 0, 0.5, "exclude-lower")} = 0.01
    opts.MaxIter (1,1) double {mustBePositive, mustBeInteger} = 50
    opts.Region (1,:) double = []
end

if isa(s, "raman.SpectrumSet")
    o = opts;
    out = s; base = s;
    for k = 1:s.nSpectra
        [a, b] = raman.correct.baseline(s.get(k), Method=o.Method, Lambda=o.Lambda, ...
            P=o.P, MaxIter=o.MaxIter, Region=o.Region);
        out = out.set(k, a);
        base = base.set(k, b);
    end
    out = out.addHistory("baseline", struct('method', o.Method, 'lambda', o.Lambda, ...
        'p', o.P, 'region', o.Region));
    return
end

x = s.x(:); y = s.y(:);
k = isfinite(y);
if ~isempty(opts.Region)
    r = sort(opts.Region);
    k = k & x >= r(1) & x <= r(2);
end
if nnz(k) < 5
    error("raman:correct:baselineRange", ...
        "Too few points of '%s' to find a baseline (%d).", s.name, nnz(k));
end

z = zeros(size(y));                      % outside the region: subtract nothing
z(k) = fitBaseline(y(k), opts);
params = struct('method', opts.Method, 'lambda', opts.Lambda, 'p', opts.P, ...
    'region', opts.Region);
out = s.withY(y - z, "baseline", params);
base = s.withY(z, "baseline (the curve subtracted)", params);
end

% =========================================================================
function z = fitBaseline(y, opts)
%FITBASELINE  The penalised, asymmetrically weighted smoother.
n = numel(y);
D = diff(speye(n), 2);                   % second differences
H = opts.Lambda * (D' * D);
w = ones(n, 1);
for it = 1:opts.MaxIter
    W = spdiags(w, 0, n, n);
    z = (W + H) \ (w .* y);
    d = y - z;
    switch opts.Method
        case "als"
            wNew = opts.P * (d > 0) + (1 - opts.P) * (d <= 0);
        case "arpls"
            dn = d(d < 0);
            if numel(dn) < 2, break, end
            m = mean(dn); sd = std(dn);
            if ~(sd > 0), break, end
            % A logistic step: about 1 below the noise band, about 0 above it
            wNew = 1 ./ (1 + exp(min(2 * (d - (2*sd - m)) / sd, 700)));
    end
    if norm(w - wNew) / max(norm(w), eps) < 1e-6
        w = wNew; break
    end
    w = wNew;
end
W = spdiags(w, 0, n, n);
z = (W + H) \ (w .* y);
end
