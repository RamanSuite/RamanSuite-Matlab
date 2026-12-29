function [R, p] = anharmonic(source, term, quantity, opts)
%ANHARMONIC  Fit a phonon frequency or linewidth against temperature.
%
%   R = raman.physics.anharmonic(K, "p1", "Centre") fits the Klemens
%   three-phonon decay to track "p1" of a raman.peaks.Tracks and returns a
%   raman.fit.Result: the same object a spectral fit returns, so it carries
%   errors, confidence intervals, at-bound flags and goodness of fit, and it
%   plots and exports the same way.
%
%   [R, p] = ... also returns a plain struct of the fitted constants
%   (p.w0, p.w0_err, p.C, p.C_err, ...), which is usually what you want to
%   quote or feed into the next fit.
%
%   Also accepts raw vectors:
%       R = raman.physics.anharmonic(T, omega, Errors=domega)
%
%   Options
%     Model     "klemens" (default, three-phonon) | "balkanski" (adds the
%               four-phonon channel)
%     Target    "shift" | "width" | "auto" (default, read off the quantity
%               name: Centre/xc go to the shift model, FWHM/Gamma/w to the
%               width model)
%     Omega0    the bare frequency in the occupation factor of the WIDTH
%               model. Held fixed, because fitting it against a linewidth
%               alone is not identifiable. Defaults to the lowest-temperature
%               centre of the same track, which is the closest thing to w0
%               that the data actually contain.
%     FreeOmega0  true fits it anyway. Read the correlation matrix afterwards
%               before believing the error bars.
%     Range     [Tmin Tmax] actually fitted. Everything outside is kept in the
%               result for plotting but takes no part in the fit, which is
%               how the previous scripts drew a solid line over the fit range
%               and a dotted one below it.
%     Weights   "errors" (default when errors exist) | "none" | a vector
%     DropFlagged  leave out rows raman.peaks.track flagged (default false)
%     MultiStart, Confidence  passed to the fitter
%
%   Example
%       K  = raman.peaks.track(F);
%       Rw = raman.physics.anharmonic(K, "p1", "Centre", Range=[175 300]);
%       Rg = raman.physics.anharmonic(K, "p1", "FWHM", ...
%                Omega0=Rw.P(1), Range=[10 300]);
%       Rw.plot; Rg.paramTable
%
%   WHAT TO WATCH.  Over a narrow temperature window w0 and C are strongly
%   correlated, the curve can be reproduced by many pairs. R.correlation
%   shows it. A tight error bar from a 100 K window usually means the window,
%   not the physics.
%
%   See also raman.model.trendComponents, raman.physics.orderParameter,
%            raman.peaks.track, raman.fit.fitSpectrum

arguments
    source
    term = ""
    quantity (1,1) string = "Centre"
    opts.Model (1,1) string = "klemens"
    opts.Target (1,1) string = "auto"
    opts.Omega0 (1,1) double = NaN
    opts.FreeOmega0 (1,1) logical = false
    opts.Range (1,2) double = [-Inf Inf]
    opts.Weights = "errors"
    opts.Errors (:,1) double = []
    opts.DropFlagged (1,1) logical = false
    opts.MultiStart (1,1) double = 5
    opts.Confidence (1,1) double = 0.95
    opts.Label (1,1) string = ""
end

[T, y, e, label, omega0Auto] = raman.physics.pullCurve(source, term, quantity, ...
    Errors=opts.Errors, DropFlagged=opts.DropFlagged);
if strlength(opts.Label) > 0, label = opts.Label; end

target = opts.Target;
if target == "auto", target = raman.physics.targetFor(quantity); end

switch lower(opts.Model)
    case "klemens"
        comp = "klemensShift";
        if target == "width", comp = "klemensWidth"; end
    case "balkanski"
        comp = "balkanskiShift";
        if target == "width", comp = "balkanskiWidth"; end
    otherwise
        error("raman:physics:badModel", ...
            "Model must be ""klemens"" or ""balkanski""; got ""%s"".", opts.Model);
end

M = raman.fit.Model(Name=comp);
M = M.add(comp, Label="an", SeedX=T, SeedY=y);

% The width models carry w0 as a fixed parameter. Give it a value that means
% something rather than the component default.
if target == "width"
    w0 = opts.Omega0;
    if isnan(w0), w0 = omega0Auto; end
    if isnan(w0)
        error("raman:physics:noOmega0", ...
            "The %s model needs the bare frequency w0 in its occupation " + ...
            "factor. Pass Omega0=..., or fit the shift first and use its w0. " + ...
            "(It cannot be taken from a linewidth alone: the two are not " + ...
            "separable.)", comp);
    end
    M = M.setParam("an.w0", Value=w0, Fixed=~opts.FreeOmega0, ...
        Lower=min(w0*0.5, w0-50), Upper=max(w0*1.5, w0+50));
end

w = raman.physics.weightsFrom(opts.Weights, e, numel(y));

s = raman.Spectrum(T, y, Name=label, xUnit="K", yUnit="cm^-1");
R = raman.fit.fitSpectrum(s, M, Range=opts.Range, Weights=w, ...
    MultiStart=opts.MultiStart, Confidence=opts.Confidence);

R.XName = "Temperature (K)";
R.YName = raman.physics.axisLabel(quantity, target);
R.Name  = label + "  " + comp;

p = raman.physics.paramStruct(R);
end
