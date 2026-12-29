function [R, p] = trendFit(source, term, quantity, opts)
%TRENDFIT  Fit any trend model to any curve the pipeline has produced.
%
%   The other functions in raman.physics each answer one question: Klemens
%   decay, a Landau order parameter, a power law. This one answers whichever
%   question you write down. You supply the model; the data comes from what
%   has already been measured.
%
%   [R, P] = raman.physics.trendFit(SOURCE, TERM, QUANTITY, Component=C)
%
%   SOURCE, TERM and QUANTITY are what every raman.physics function takes: a
%   raman.peaks.Tracks and a track name, a table, or plain vectors. C is any
%   component of kind "trend", one of the built-ins, or one you wrote.
%
%   Returns the same raman.fit.Result the rest of the suite returns, so the
%   figures, the parameter tables, the error bars and the project writer all
%   work on it without knowing the model was yours.
%
%   TYPING A MODEL IN.  A trend model is a formula in x, where x is whatever
%   the curve runs in: temperature, field, pressure:
%
%       c = raman.model.fromExpression("trend", "arrhenius", ...
%               "w0 - A*exp(-Ea/(8.617e-5*x))", ...
%               Defaults=[500 20 0.05], Lower=[0 0 0], Upper=[Inf Inf 5]);
%       raman.model.register(c);
%       R = raman.physics.trendFit(tracks, "lorentzian1", "Centre", ...
%               Component="arrhenius");
%
%   The same thing is on the Physics stage: pick *Custom* as the analysis,
%   then any trend model in the list, or *New model...* to type one in.
%
%   Name-value arguments:
%       Component    the trend component, by name or as an object (required)
%       Range        fit only within these x limits
%       Weights      "errors" | "none" | a vector
%       Errors       supply the error bars rather than reading them off
%       DropFlagged  leave out points the quality checks flagged
%       Fix          parameter names to hold at their start values
%       Start        struct of start values, e.g. struct('w0', 500)
%       MultiStart   restarts from scattered starts, default 5
%       XName/YName  axis labels, when the defaults are not what you meant
%
%   See also raman.physics.anharmonic, raman.physics.orderParameter,
%            raman.model.fromExpression, raman.model.trendComponents

arguments
    source
    term = ""
    quantity (1,1) string = "Centre"
    opts.Component = ""
    opts.Range (1,2) double = [-Inf Inf]
    opts.Weights = "errors"
    opts.Errors (:,1) double = []
    opts.DropFlagged (1,1) logical = false
    opts.Fix (1,:) string = string.empty(1,0)
    opts.Start struct = struct()
    opts.MultiStart (1,1) double = 5
    opts.Confidence (1,1) double = 0.95
    opts.Label (1,1) string = ""
    opts.XName (1,1) string = ""
    opts.YName (1,1) string = ""
    opts.XUnit (1,1) string = "K"
end

% --- the model is yours ---------------------------------------------------
comp = opts.Component;
if (isstring(comp) || ischar(comp)) && strlength(string(comp)) == 0
    error("raman:physics:noComponent", ...
        "trendFit needs a model: pass Component=""klemensShift"", or any " + ...
        "other component of kind ""trend"". raman.model.library(Kind=""trend"") " + ...
        "lists what is available.");
end
if ~isa(comp, "raman.model.Component")
    comp = raman.model.get(string(comp));
end
if comp.Kind ~= "trend"
    error("raman:physics:notATrend", ...
        "'%s' is a %s component. A trend fit runs against a derived curve " + ...
        "(omega(T), Gamma(T), area(T)), so it needs a component of kind " + ...
        """trend"".", comp.Name, comp.Kind);
end

% --- the data is the pipeline's ------------------------------------------
[x, y, e, label] = raman.physics.pullCurve(source, term, quantity, ...
    Errors=opts.Errors, DropFlagged=opts.DropFlagged);
if strlength(opts.Label) > 0, label = opts.Label; end
if numel(x) < 2
    error("raman:physics:tooFewPoints", ...
        "'%s' gives %d usable point(s); a trend needs at least two.", ...
        label, numel(x));
end

M = raman.fit.Model(Name=comp.Name);
M = M.add(comp, Label="tr", SeedX=x, SeedY=y);

for f = string(fieldnames(opts.Start))'
    M = M.setParam("tr." + f, Value=opts.Start.(f));
end
for f = opts.Fix
    M = M.setParam("tr." + f, Fixed=true);
end

w = raman.physics.weightsFrom(opts.Weights, e, numel(y));

s = raman.Spectrum(x, y, Name=label, xUnit=opts.XUnit, yUnit="");
R = raman.fit.fitSpectrum(s, M, Range=opts.Range, Weights=w, ...
    MultiStart=opts.MultiStart, Confidence=opts.Confidence);

R.XName = opts.XName;
if strlength(R.XName) == 0
    R.XName = "Temperature (" + opts.XUnit + ")";
end
R.YName = opts.YName;
if strlength(R.YName) == 0
    R.YName = raman.physics.axisLabel(quantity, raman.physics.targetFor(quantity));
end
R.Name = label + "  " + comp.Name;

p = raman.physics.paramStruct(R);
end
