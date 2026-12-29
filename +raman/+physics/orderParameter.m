function [R, p] = orderParameter(source, term, quantity, opts)
%ORDERPARAMETER  Fit critical behaviour: a transition temperature and exponent.
%
%   R = raman.physics.orderParameter(K, "p1", "Area") fits
%
%       I(T) = A (Tc - T)^(2 beta) + C     below Tc,   C above
%
%   and returns a raman.fit.Result; errors, confidence intervals, at-bound
%   flags and goodness of fit included.
%
%   [R, p] = ... also returns the constants as a struct: p.Tc, p.Tc_err,
%   p.beta, p.beta_err, p.A, p.C.
%
%   Also takes a spectral-weight table from raman.physics.spectralWeight, or
%   plain vectors:
%       W = raman.physics.spectralWeight(S, Region=[180 232], Reference=300);
%       R = raman.physics.orderParameter(W, "", "Delta");
%
%   Options
%     Model     "landau" (default) for a quantity that goes as M^2; an
%               intensity, an area, a spectral weight.
%               "powerLaw" for one linear in M, a splitting, a shift:
%                   M(T) = M0 (1 - T/Tc)^beta + C
%     Tc        starting value; default is read off where the curve leaves its
%               high-temperature level
%     FixTc     hold Tc at that value (when it is known independently)
%     Beta      starting exponent (default 0.25 for landau, 0.35 for powerLaw)
%     FixBeta   hold it; worth doing to see how much Tc depends on it
%     Range     [Tmin Tmax] actually fitted
%     Weights   "errors" (default) | "none" | a vector
%     DropFlagged, MultiStart, Confidence
%
%   THE HONEST CAVEAT.  Tc, beta, A and C trade against each other badly, and
%   a fit that reaches R^2 = 0.999 can still put 50% error on beta, exactly
%   what the earlier Landau fit in this project found (beta = 0.14 +/- 0.08).
%   Read R.correlation and the error column, not just R^2, and if beta is what
%   you care about, fit with Tc fixed from an independent measurement.
%
%   Worse, and quieter: data that stop below the transition give a Tc pinned
%   near the last measured point with a small error bar. Fed the top half of a
%   curve whose true Tc was 175 K but cut off at 120 K, this model returns
%   Tc = 118.3 +/- 0.3 K at R^2 = 0.99992, precise, confident and wrong. So
%   the fit warns when fewer than three fitted points lie above the Tc it
%   found. That warning is the result, not a nuisance.
%
%   See also raman.physics.spectralWeight, raman.physics.anharmonic,
%            raman.model.trendComponents

arguments
    source
    term = ""
    quantity (1,1) string = "Area"
    opts.Model (1,1) string = "landau"
    opts.Tc (1,1) double = NaN
    opts.FixTc (1,1) logical = false
    opts.Beta (1,1) double = NaN
    opts.FixBeta (1,1) logical = false
    opts.Range (1,2) double = [-Inf Inf]
    opts.Weights = "errors"
    opts.Errors (:,1) double = []
    opts.DropFlagged (1,1) logical = false
    opts.MultiStart (1,1) double = 8
    opts.Confidence (1,1) double = 0.95
    opts.Label (1,1) string = ""
end

[T, y, e, label] = raman.physics.pullCurve(source, term, quantity, ...
    Errors=opts.Errors, DropFlagged=opts.DropFlagged);
if strlength(opts.Label) > 0, label = opts.Label; end

switch lower(opts.Model)
    case "landau",   comp = "landauOP";   defBeta = 0.25;
    case "powerlaw", comp = "powerLawOP"; defBeta = 0.35;
    otherwise
        error("raman:physics:badModel", ...
            "Model must be ""landau"" or ""powerLaw""; got ""%s"".", opts.Model);
end

M = raman.fit.Model(Name=comp);
M = M.add(comp, Label="op", SeedX=T, SeedY=y);

if ~isnan(opts.Tc)
    M = M.setParam("op.Tc", Value=opts.Tc);
end
if opts.FixTc
    if isnan(opts.Tc)
        error("raman:physics:noTc", ...
            "FixTc needs a value: pass Tc=... as well.");
    end
    M = M.setParam("op.Tc", Fixed=true);
else
    % Keep Tc inside the measured range plus a little: a Tc fitted far outside
    % the data is not a measurement of anything.
    span = max(T) - min(T);
    M = M.setParam("op.Tc", Lower=min(T), Upper=max(T) + 0.25*span);
end

b = opts.Beta;
if isnan(b), b = defBeta; end
M = M.setParam("op.beta", Value=b, Fixed=opts.FixBeta);

w = raman.physics.weightsFrom(opts.Weights, e, numel(y));

s = raman.Spectrum(T, y, Name=label, xUnit="K", yUnit="a.u.");
R = raman.fit.fitSpectrum(s, M, Range=opts.Range, Weights=w, ...
    MultiStart=opts.MultiStart, Confidence=opts.Confidence);

R.XName = "Temperature (K)";
R.YName = raman.physics.axisLabel(quantity, "shift");
R.Name  = label + "  " + comp;

p = raman.physics.paramStruct(R);

% Two failures are worth saying out loud rather than leaving to be noticed in
% a table, because both produce a confident-looking wrong answer.
iTc = find(R.paramNames == "op.Tc", 1);
if ~isempty(iTc) && ~opts.FixTc
    Tc = R.P(iTc);
    if R.AtBound(iTc)
        warning("raman:physics:TcAtBound", ...
            "Tc finished on its bound (%.4g K). The data do not constrain it. " + ...
            "Measure through the transition, or fix Tc from another " + ...
            "measurement.", Tc);
    else
        nAbove = nnz(R.x > Tc);
        if nAbove < 3
            warning("raman:physics:TcNotBracketed", ...
                "Only %d of %d fitted points lie above the fitted Tc = %.4g K. " + ...
                "With the transition at the very edge of the data, Tc and beta " + ...
                "are an extrapolation rather than a measurement: this fit " + ...
                "reached R^2 = %.5f, which says nothing about whether Tc is " + ...
                "right. Measure above the transition, or fix Tc.", ...
                nAbove, R.GOF.nPoints, Tc, R.GOF.R2);
        end
    end
end
end
