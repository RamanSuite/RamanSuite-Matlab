function results = test_physics(opts)
%TEST_PHYSICS  Check peak tracking, the physics models and the figure recipes.
%
%   results = test_physics()
%
%   Every case is synthetic: a temperature dependence is generated from known
%   constants, put through the whole chain, and the constants are asked for
%   back. That is the only way to know whether a Klemens fit is fitting the
%   Klemens model or merely something curved.
%
%   Covered:
%     1  klemensShift / klemensWidth / balkanski recover planted constants
%     2  the w0 identifiability rule, a width fit refuses to invent one
%     3  landauOP recovers Tc and beta; a Tc outside the data is flagged
%     4  spectralWeight against an analytic area, baselines, reference
%     5  external interpolation, inversion and out-of-range refusal
%     6  tracking: flags fire on a broken fit, exclusion works, legacy export
%     7  the whole pipeline: spectra -> fit -> track -> physics
%     8  figure recipes run and export their data
%
%   See also raman.physics.anharmonic, raman.peaks.track, raman.figures.export

arguments
    opts.Verbose (1,1) logical = true
end

results = struct('name', {}, 'pass', {}, 'detail', {});
HCK = 1.4387768775039337;
nB3 = @(w0, T) 1 + 2 ./ (exp(HCK*w0 ./ (2*T)) - 1);
nB4 = @(w0, T) 1 + 3./(exp(HCK*w0./(3*T)) - 1) + 3./(exp(HCK*w0./(3*T)) - 1).^2;

work = fullfile(tempdir, "ramansuite_physics_test");
if isfolder(work), rmdir(work, "s"); end
mkdir(work);
cleanup = onCleanup(@() rmdir(work, "s"));

% =====================================================================
%  1  anharmonic models recover what was planted
% =====================================================================
rng(17, "twister");
T = (10:10:300)';
w0True = 340.5; Ctrue = 2.4;
w = w0True - Ctrue * nB3(w0True, T) + 0.02*randn(size(T));
R = raman.physics.anharmonic(T, w, Errors=0.02*ones(size(T)));
p = raman.physics.paramStruct(R);
results(end+1) = check("klemensShift recovers w0 and C", ...
    abs(p.w0 - w0True) < 0.15 && abs(p.C - Ctrue) < 0.15, ...
    sprintf("w0 %.3f (340.5)  C %.3f (2.4)", p.w0, p.C));
results(end+1) = check("shift fit reports finite errors", ...
    all(isfinite([p.w0_err p.C_err])), ...
    sprintf("+-%.4f  +-%.4f", p.w0_err, p.C_err));

G0true = 1.8; Atrue = 3.1;
g = G0true + Atrue * nB3(w0True, T) + 0.03*randn(size(T));
[Rg, pg] = raman.physics.anharmonic(T, g, Target="width", ...
    Errors=0.03*ones(size(T)), Omega0=w0True);
results(end+1) = check("klemensWidth recovers G0 and A", ...
    abs(pg.G0 - G0true) < 0.15 && abs(pg.A - Atrue) < 0.15, ...
    sprintf("G0 %.3f (1.8)  A %.3f (3.1)", pg.G0, pg.A));
results(end+1) = check("w0 stays fixed in the width fit", ...
    pg.w0 == w0True && pg.w0_err == 0, sprintf("%.4f", pg.w0));
results(end+1) = check("width fit counts only two free parameters", ...
    Rg.GOF.nFree == 2, sprintf("nFree %d", Rg.GOF.nFree));

Dtrue = 0.04;
wb = w0True - Ctrue*nB3(w0True,T) - Dtrue*nB4(w0True,T) + 0.01*randn(size(T));
[~, pb] = raman.physics.anharmonic(T, wb, Model="balkanski", ...
    Errors=0.01*ones(size(T)));
results(end+1) = check("balkanskiShift recovers the four-phonon term", ...
    abs(pb.D - Dtrue) < 0.03 && abs(pb.w0 - w0True) < 0.3, ...
    sprintf("D %.4f (0.04)  w0 %.3f", pb.D, pb.w0));

% a fit restricted to a range leaves the rest out but keeps it plottable
Rr = raman.physics.anharmonic(T, w, Range=[175 300]);
results(end+1) = check("Range restricts the fit, not the model", ...
    Rr.GOF.nPoints == nnz(T >= 175 & T <= 300) && ...
    isfinite(Rr.eval(11)), ...
    sprintf("%d points fitted, extrapolates to %.3f at 11 K", ...
        Rr.GOF.nPoints, Rr.eval(11)));

% =====================================================================
%  2  the identifiability rule
% =====================================================================
try
    raman.physics.anharmonic(T, g, Target="width");
    results(end+1) = check("width fit refuses to invent w0", false, "no error");
catch ME
    results(end+1) = check("width fit refuses to invent w0", ...
        ME.identifier == "raman:physics:noOmega0", ME.identifier);
end
results(end+1) = check("targetFor reads the quantity name", ...
    raman.physics.targetFor("FWHM") == "width" && ...
    raman.physics.targetFor("Centre") == "shift" && ...
    raman.physics.targetFor("wL") == "width", "FWHM/Centre/wL");

% =====================================================================
%  3  critical behaviour
% =====================================================================
rng(23, "twister");
TcTrue = 175; betaTrue = 0.25; Atrue2 = 0.9; Ctrue2 = 3.0;
Top = (30:5:250)';
Iop = Ctrue2 + Atrue2 * max(TcTrue - Top, 0).^(2*betaTrue) + 0.05*randn(size(Top));
[Rop, pop] = raman.physics.orderParameter(Top, Iop, Model="landau", ...
    Errors=0.05*ones(size(Top)));
results(end+1) = check("landauOP recovers Tc", ...
    abs(pop.Tc - TcTrue) < 3, sprintf("Tc %.2f (175)", pop.Tc));
results(end+1) = check("landauOP recovers beta", ...
    abs(pop.beta - betaTrue) < 0.06, ...
    sprintf("beta %.4f +- %.4f (0.25)", pop.beta, pop.beta_err));
results(end+1) = check("order-parameter fit is good", Rop.GOF.R2 > 0.99, ...
    sprintf("R2 %.5f", Rop.GOF.R2));

% Tc fixed: fewer free parameters, and beta better determined
[~, pfix] = raman.physics.orderParameter(Top, Iop, Tc=TcTrue, FixTc=true, ...
    Errors=0.05*ones(size(Top)));
results(end+1) = check("fixing Tc tightens beta", ...
    pfix.beta_err < pop.beta_err, ...
    sprintf("%.4f fixed vs %.4f free", pfix.beta_err, pop.beta_err));

% Data that stop below the transition: the fit finds a precise, wrong Tc, and
% the only defence is that it says so. This is the single most dangerous
% failure in the whole physics stage, so it is tested explicitly.
Tshort = (30:5:120)';
Ishort = Ctrue2 + Atrue2 * (TcTrue - Tshort).^(2*betaTrue);
warnState = warning("off", "raman:physics:TcNotBracketed");
warning("off", "raman:physics:TcAtBound");
lastwarn("");
[~, pshort] = raman.physics.orderParameter(Tshort, Ishort, Weights="none");
[~, wid] = lastwarn;
warning(warnState);
results(end+1) = check("an unbracketed Tc is flagged", ...
    ismember(string(wid), ["raman:physics:TcNotBracketed" ...
                           "raman:physics:TcAtBound"]), string(wid));
results(end+1) = check("...and it would otherwise look convincing", ...
    pshort.R2 > 0.99 && abs(pshort.Tc - TcTrue) > 20, ...
    sprintf("Tc %.1f +- %.2f (truth 175) at R2 %.5f", ...
        pshort.Tc, pshort.Tc_err, pshort.R2));

% =====================================================================
%  4  spectral weight
% =====================================================================
x = (100:0.5:400)';
areas = [500 400 300 200 150 120];
temps = [11 50 100 150 200 300];
sp = cell(1, numel(temps));
for i = 1:numel(temps)
    y = areas(i) * exp(-4*log(2)*((x-250)/20).^2) / (20*sqrt(pi/(4*log(2)))) + 10;
    sp{i} = raman.Spectrum(x, y, Name=sprintf("%dK", temps(i)), ...
        Meta=struct('Temperature', temps(i)));
end
S = raman.SpectrumSet(sp, Name="sw");
W = raman.physics.spectralWeight(S, Region=[200 300], Baseline="linear");
results(end+1) = check("spectralWeight recovers a known area", ...
    all(abs(W.Area - areas(:)) < 3), ...
    sprintf("%s (planted %s)", strjoin(compose("%.0f", W.Area'), " "), ...
        strjoin(compose("%.0f", areas), " ")));

Wn = raman.physics.spectralWeight(S, Region=[200 300], Baseline="none");
results(end+1) = check("a flat pedestal shows up without a baseline", ...
    all(Wn.Area - W.Area > 900), ...
    sprintf("difference %.0f (pedestal 10 over 100 cm^-1)", ...
        mean(Wn.Area - W.Area)));

Wr = raman.physics.spectralWeight(S, Region=[200 300], Baseline="linear", ...
    Reference=300);
results(end+1) = check("reference subtraction and percentages", ...
    abs(Wr.Delta(end)) < 1e-9 && ...
    abs(Wr.RelPct(1) - 100*(areas(1)-areas(end))/areas(end)) < 2, ...
    sprintf("Delta(300K) %.2g, RelPct(11K) %.1f%%", Wr.Delta(end), Wr.RelPct(1)));
results(end+1) = check("spectral weight carries the metadata", ...
    ismember("Temperature", string(Wr.Properties.VariableNames)), ...
    strjoin(string(Wr.Properties.VariableNames), " "));

% and it feeds the order-parameter fit. These data stop at 300 K with the
% transition near the top, so the bracket warning is expected here.
warnState = warning("off", "raman:physics:TcNotBracketed");
Rsw = raman.physics.orderParameter(Wr, "", "Delta", Model="landau", ...
    Weights="none");
warning(warnState);
results(end+1) = check("spectral weight feeds orderParameter", ...
    isa(Rsw, "raman.fit.Result") && isfinite(Rsw.GOF.R2), ...
    sprintf("R2 %.4f, Tc %.1f", Rsw.GOF.R2, Rsw.P(2)));

% =====================================================================
%  5  external comparison data
% =====================================================================
Tchi = (5:5:320)';
chi = 0.02 + 0.5 ./ (Tchi + 40);
chiFile = fullfile(work, "chi.txt");
writematrix([Tchi chi], chiFile, Delimiter="tab", FileType="text");
E = raman.physics.external(chiFile, Onto=temps(:), RefValue=0.0472);
results(end+1) = check("external interpolates onto the Raman grid", ...
    height(E) == numel(temps) && all(isfinite(E.Value)), ...
    sprintf("%d rows", height(E)));
results(end+1) = check("external subtracts a reference", ...
    all(abs(E.AbsDelta - abs(E.Value - 0.0472)) < 1e-12), "AbsDelta ok");

Einv = raman.physics.external([Tchi, 1./chi], Onto=temps(:), Invert=true);
results(end+1) = check("external inverts a 1/chi file", ...
    max(abs(Einv.Value - E.Value)) < 1e-9, ...
    sprintf("max difference %.2g", max(abs(Einv.Value - E.Value))));

warnState = warning("off", "raman:physics:outsideRange");
lastwarn("");
Eout = raman.physics.external(chiFile, Onto=[400; 500]);
[~, wid] = lastwarn;
warning(warnState);
results(end+1) = check("extrapolation is refused, not silently done", ...
    string(wid) == "raman:physics:outsideRange" && all(isnan(Eout.Value)), ...
    "NaN outside the source range");

% =====================================================================
%  6+7  the whole pipeline: spectra -> fit -> track -> physics
% =====================================================================
rng(41, "twister");
xs = (150:0.4:420)';
Tser = [11 25 50 75 100 150 200 250 300];
w0P = 350; Cp = 2.2; G0p = 2.0; Ap = 2.6;
sp = cell(1, numel(Tser));
for i = 1:numel(Tser)
    t = Tser(i);
    c1 = w0P - Cp*nB3(w0P, t);
    g1 = G0p + Ap*nB3(w0P, t);
    y = 1200 ./ (1 + 4*((xs - c1)/g1).^2) + ...
        500 ./ (1 + 4*((xs - 220)/16).^2) + 60 + 6*randn(size(xs));
    sp{i} = raman.Spectrum(xs, y, Name=sprintf("%dK", t), ...
        Meta=struct('Temperature', t));
end
Sser = raman.SpectrumSet(sp, Name="chain");

M = raman.fit.Model();
M = M.add("constant", Label="bg", P0=60);
M = M.add("lorentzian", Label="soft", P0=[348 1200 3], ...
    Lower=[335 0 0.5], Upper=[360 5e3 60]);
M = M.add("lorentzian", Label="ref", P0=[220 500 16], ...
    Lower=[205 0 1], Upper=[235 5e3 80]);
F = raman.fit.fitSet(Sser, M, Verbose=false);
K = raman.peaks.track(F);

results(end+1) = check("tracking produced a row per peak per spectrum", ...
    K.nRows == 2*numel(Tser), sprintf("%d rows", K.nRows));
results(end+1) = check("tracks carry the fitted parameters", ...
    all(ismember(["xc" "A" "w"], string(K.Data.Properties.VariableNames))), ...
    strjoin(string(K.Data.Properties.VariableNames), " "));
results(end+1) = check("the series variable was found", K.Var == "Temperature", ...
    K.Var);

[Tt, cc] = K.curve("soft", "Centre");
results(end+1) = check("curve comes back sorted and complete", ...
    numel(Tt) == numel(Tser) && issorted(Tt), sprintf("%d points", numel(Tt)));

Rp = raman.physics.anharmonic(K, "soft", "Centre");
pp = raman.physics.paramStruct(Rp);
results(end+1) = check("end-to-end: w0 recovered from raw spectra", ...
    abs(pp.w0 - w0P) < 0.6, sprintf("w0 %.3f (350)", pp.w0));
results(end+1) = check("end-to-end: C recovered from raw spectra", ...
    abs(pp.C - Cp) < 0.4, sprintf("C %.3f (2.2)", pp.C));

Rw2 = raman.physics.anharmonic(K, "soft", "FWHM", Omega0=pp.w0);
pw2 = raman.physics.paramStruct(Rw2);
results(end+1) = check("end-to-end: linewidth constants recovered", ...
    abs(pw2.G0 - G0p) < 0.6 && abs(pw2.A - Ap) < 0.6, ...
    sprintf("G0 %.3f (2.0)  A %.3f (2.6)", pw2.G0, pw2.A));

% w0 taken automatically from the coldest measured centre
Rauto = raman.physics.anharmonic(K, "soft", "FWHM");
results(end+1) = check("w0 defaults to the coldest measured centre", ...
    abs(Rauto.P(3) - cc(1)) < 1e-9, ...
    sprintf("used %.4f, coldest centre %.4f", Rauto.P(3), cc(1)));

% --- QC ---------------------------------------------------------------
Kbad = K;
Kbad.Data.Centre(3) = Kbad.Data.Centre(3) + 40;      % a planted jump
Kbad = Kbad.reflag();
results(end+1) = check("a planted jump is flagged", ...
    Kbad.Data.Flag(3) || Kbad.Data.Flag(4), ...
    char(Kbad.Data.Reason(3) + " | " + Kbad.Data.Reason(4)));

Kx = K.exclude(K.Data.Index == 1 & K.Data.Term == "soft");
[Tx, ~] = Kx.curve("soft", "Centre");
results(end+1) = check("exclusion removes a point from the curve", ...
    numel(Tx) == numel(Tser) - 1, sprintf("%d points left", numel(Tx)));

files = K.write(fullfile(work, "tracks"));
agg = fullfile(work, "tracks", "aggregated", "soft.txt");
results(end+1) = check("tracks written, legacy per-peak files included", ...
    numel(files) >= 3 && isfile(agg), sprintf("%d files", numel(files)));
raw = readmatrix(agg, FileType="text", NumHeaderLines=2);
results(end+1) = check("legacy file reads back the old way", ...
    size(raw,1) == numel(Tser) && all(abs(sort(raw(:,1)) - Tser(:)) < 1e-9), ...
    sprintf("%d x %d, first column is temperature", size(raw,1), size(raw,2)));

% =====================================================================
%  8  figures
% =====================================================================
figDir = fullfile(work, "figs");
try
    [ax1, d1] = raman.figures.waterfall(Sser, Range=[180 420], Offset=800, ...
        ColorBy="Temperature");
    f1 = raman.figures.export(ax1, fullfile(figDir, "waterfall"), Data=d1, ...
        Formats="png", Resolution=150);
    close(ancestor(ax1, "figure"));
    results(end+1) = check("waterfall drew and exported", ...
        numel(f1) >= 3 && isfile(fullfile(figDir, "waterfall_data.csv")), ...
        sprintf("%d files", numel(f1)));
    results(end+1) = check("waterfall data table matches the plot", ...
        height(d1) > 0 && ismember("y_plotted", string(d1.Properties.VariableNames)), ...
        sprintf("%d rows", height(d1)));
catch ME
    results(end+1) = check("waterfall drew and exported", false, ME.message);
end

try
    [ax2, d2] = raman.figures.overlay(Sser, Range=[330 370], ...
        Select=[11 50 300], ColorBy="Temperature", Normalize="max", ...
        LegendUnit="K");
    close(ancestor(ax2, "figure"));
    results(end+1) = check("overlay selected by temperature value", ...
        numel(unique(d2.Trace)) == 3, ...
        strjoin(unique(d2.Trace)', " "));
catch ME
    results(end+1) = check("overlay selected by temperature value", false, ME.message);
end

try
    [ax3, d3] = raman.figures.trendPanel(K, "soft", "Centre", Fit=Rr2(K, Rp));
    close(ancestor(ax3, "figure"));
    results(end+1) = check("trend panel carries data and fit", ...
        all(ismember(["x" "y" "y_err" "y_fit" "InFitRange"], ...
            string(d3.Properties.VariableNames))), ...
        strjoin(string(d3.Properties.VariableNames), " "));
catch ME
    results(end+1) = check("trend panel carries data and fit", false, ME.message);
end

try
    [ax4, d4] = raman.figures.dualAxis(Wr.Temperature, Wr.Area, ...
        Err1=Wr.Area_err, Y2=E.AbsDelta, Name1="Raman area", Name2="|dchi|");
    f4 = raman.figures.export(ax4, fullfile(figDir, "dual"), Data=d4, ...
        Formats="png", Resolution=150);
    close(ancestor(ax4, "figure"));
    results(end+1) = check("dual-axis figure exported with both series", ...
        height(d4) == numel(temps) && numel(f4) >= 3, ...
        sprintf("%d rows, %d files", height(d4), numel(f4)));
catch ME
    results(end+1) = check("dual-axis figure exported with both series", false, ME.message);
end

try
    [ax5, d5] = raman.figures.fitPanel(F.get(1), Fill=true);
    f5 = raman.figures.export(ax5(1), fullfile(figDir, "fit11K"), Data=d5, ...
        Formats="png", Resolution=150);
    close(ancestor(ax5(1), "figure"));
    results(end+1) = check("fit panel exported curve, parameters and peaks", ...
        isfile(fullfile(figDir, "fit11K_curve.csv")) && ...
        isfile(fullfile(figDir, "fit11K_parameters.csv")) && ...
        isfile(fullfile(figDir, "fit11K_peaks.csv")), ...
        sprintf("%d files", numel(f5)));
catch ME
    results(end+1) = check("fit panel exported curve, parameters and peaks", ...
        false, ME.message);
end

if opts.Verbose
    fprintf("\n  test_physics\n");
    fprintf("  %s\n", repmat('-', 1, 74));
    for k = 1:numel(results)
        if results(k).pass, mark = "pass"; else, mark = "FAIL"; end
        fprintf("  %-4s  %-44s %s\n", mark, results(k).name, results(k).detail);
    end
    np = sum([results.pass]);
    fprintf("  %s\n  %d of %d passed\n\n", repmat('-', 1, 74), np, numel(results));
end
end

% =========================================================================
function r = check(name, pass, detail)
r = struct('name', string(name), 'pass', logical(pass), 'detail', string(detail));
end

function R = Rr2(K, Rp)
% Refit over a restricted range so the panel has something to draw dotted.
R = raman.physics.anharmonic(K, "soft", "Centre", Range=[100 300]);
if isempty(R), R = Rp; end
end
