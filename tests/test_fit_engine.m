function results = test_fit_engine(opts)
%TEST_FIT_ENGINE  Check the fitting pipeline against data whose answer is known.
%
%   results = test_fit_engine()
%
%   Every case here is synthetic, because the only way to know a fit engine is
%   right is to fit something whose parameters you chose yourself. Noise is
%   drawn from a fixed seed, so a failure is reproducible rather than a bad
%   afternoon.
%
%   Covered:
%     1  a single Lorentzian on a line             parameters recovered
%     2  three overlapping peaks                   no identity swaps
%     3  tied widths                               one free parameter, not two
%     4  fixed parameters                          held exactly, dof correct
%     5  standard errors                           scale as 1/sqrt(N) with noise
%     6  seedPeaks / autoModel                     finds the planted peaks
%     7  seedPeak across every peak lineshape      lands on the right height
%     8  a series with sequential seeding          tracks a drifting mode
%     9  weights, multistart, bounds reporting
%    10  the fminsearch fallback                   agrees with lsqnonlin
%
%   See also raman.fit.fitSpectrum, raman.fit.fitSet

arguments
    opts.Verbose (1,1) logical = true
end

results = struct('name', {}, 'pass', {}, 'detail', {});
V = opts.Verbose;

% =====================================================================
%  1  single Lorentzian on a linear background
% =====================================================================
rng(7, "twister");
x = (100:0.5:300)';
truth = [195 500 12];            % xc A w
bgTrue = [50 0.1];
yClean = truth(2) ./ (1 + 4*((x - truth(1))/truth(3)).^2) + bgTrue(1) + bgTrue(2)*x;
y = yClean + 2*randn(size(x));
s = raman.Spectrum(x, y, Name="single");

M = raman.fit.Model();
M = M.add("lorentzian", Label="p1", P0=[190 400 20]);
M = M.add("linear", Label="bg");
R = raman.fit.fitSpectrum(s, M);

got = R.P(1:3);
results(end+1) = check("single peak recovered", ...
    all(abs(got - truth) < [0.2 20 0.6]), ...
    sprintf("xc %.3f (195)  A %.1f (500)  w %.3f (12)", got));
results(end+1) = check("R2 high on clean data", R.GOF.R2 > 0.99, ...
    sprintf("R2 = %.6f", R.GOF.R2));
results(end+1) = check("errors are finite and small", ...
    all(isfinite(R.SE(1:3))) && R.SE(1) < 0.2, ...
    sprintf("se(xc) = %.4f", R.SE(1)));
results(end+1) = check("CI brackets the truth", ...
    R.CI(1,1) < truth(1) && R.CI(1,2) > truth(1), ...
    sprintf("[%.3f %.3f]", R.CI(1,1), R.CI(1,2)));
results(end+1) = check("dof accounting", ...
    R.GOF.nFree == 5 && R.GOF.dof == numel(x) - 5, ...
    sprintf("nFree %d, dof %d", R.GOF.nFree, R.GOF.dof));

% peakTable measures the shape rather than reading parameters
PT = R.peakTable();
results(end+1) = check("peakTable FWHM from the curve", ...
    abs(PT.FWHM(1) - truth(3)) < 0.5, sprintf("FWHM %.3f (12)", PT.FWHM(1)));
results(end+1) = check("peakTable height from the curve", ...
    abs(PT.Height(1) - truth(2)) < 25, sprintf("height %.1f (500)", PT.Height(1)));

% =====================================================================
%  2  three overlapping peaks
% =====================================================================
rng(11, "twister");
x = (100:0.4:400)';
pk = [180 400 14; 210 250 16; 260 600 20];
y = zeros(size(x));
for k = 1:3
    y = y + pk(k,2) ./ (1 + 4*((x - pk(k,1))/pk(k,3)).^2);
end
y = y + 30 + 3*randn(size(x));
s3 = raman.Spectrum(x, y, Name="triple");

M3 = raman.fit.Model();
M3 = M3.add("constant", Label="bg");
for k = 1:3
    M3 = M3.add("lorentzian", Label=sprintf("p%d", k), ...
        P0=pk(k,:) + [4 -80 4], Lower=[pk(k,1)-25 0 1], Upper=[pk(k,1)+25 5e3 200]);
end
R3 = raman.fit.fitSpectrum(s3, M3, MultiStart=3);
centres = sort(R3.peakTable().Centre)';
results(end+1) = check("three overlapping peaks resolved", ...
    all(abs(centres - pk(:,1)') < 1.5), ...
    sprintf("%.2f %.2f %.2f  (180 210 260)", centres));
results(end+1) = check("no peak parked on a bound", ...
    ~any(R3.AtBound), sprintf("%d at bound", nnz(R3.AtBound)));

% =====================================================================
%  3  tied widths
% =====================================================================
Mt = raman.fit.Model();
Mt = Mt.add("constant", Label="bg");
Mt = Mt.add("lorentzian", Label="a", P0=[180 400 16]);
Mt = Mt.add("lorentzian", Label="b", P0=[210 250 16]);
Mt = Mt.setParam("b.w", Tie="a.w");
q = Mt.reduce();
results(end+1) = check("a tie removes one free parameter", ...
    numel(q) == Mt.nParams - 1, ...
    sprintf("%d free of %d", numel(q), Mt.nParams));

Rt = raman.fit.fitSpectrum(s3, Mt, Range=[140 240]);
ia = find(Rt.paramNames == "a.w"); ib = find(Rt.paramNames == "b.w");
results(end+1) = check("tied parameters end equal", ...
    Rt.P(ia) == Rt.P(ib), sprintf("%.6f vs %.6f", Rt.P(ia), Rt.P(ib)));
results(end+1) = check("tied parameter inherits the error", ...
    Rt.SE(ia) == Rt.SE(ib), sprintf("%.6g vs %.6g", Rt.SE(ia), Rt.SE(ib)));
results(end+1) = check("tie is reported in the table", ...
    contains(Rt.paramTable().Status(ib), "tied"), ...
    char(Rt.paramTable().Status(ib)));

% =====================================================================
%  4  fixed parameters
% =====================================================================
Mf = raman.fit.Model();
Mf = Mf.add("constant", Label="bg", P0=30, Fixed=true);
Mf = Mf.add("lorentzian", Label="p1", P0=[180 400 14]);
Rf = raman.fit.fitSpectrum(s3, Mf, Range=[140 220]);
results(end+1) = check("fixed parameter held exactly", ...
    Rf.P(1) == 30, sprintf("%.6f", Rf.P(1)));
results(end+1) = check("fixed parameter not counted as free", ...
    Rf.GOF.nFree == 3, sprintf("nFree %d", Rf.GOF.nFree));
results(end+1) = check("fixed parameter has zero error", ...
    Rf.SE(1) == 0, sprintf("%.6g", Rf.SE(1)));

% =====================================================================
%  5  standard errors track the noise
% =====================================================================
se = zeros(1,2);
noiseLevels = [1 4];
for i = 1:2
    rng(23, "twister");
    x = (100:0.5:300)';
    yy = 500 ./ (1 + 4*((x - 195)/12).^2) + noiseLevels(i)*randn(size(x));
    Mi = raman.fit.Model();
    Mi = Mi.add("lorentzian", Label="p1", P0=[193 450 14]);
    Ri = raman.fit.fitSpectrum(raman.Spectrum(x, yy), Mi);
    se(i) = Ri.SE(1);
end
ratio = se(2)/se(1);
results(end+1) = check("errors scale with the noise", ...
    ratio > 2.7 && ratio < 5.3, sprintf("ratio %.2f (expect ~4)", ratio));

% =====================================================================
%  6  seedPeaks and autoModel
% =====================================================================
T = raman.fit.seedPeaks(s3, N=3, MinProminence=0.02);
results(end+1) = check("seedPeaks finds three peaks", height(T) == 3, ...
    sprintf("%d found at %s", height(T), strjoin(compose("%.0f", T.Position'), " ")));
if height(T) == 3
    results(end+1) = check("seed positions are close", ...
        all(abs(sort(T.Position)' - pk(:,1)') < 8), ...
        sprintf("%.1f %.1f %.1f", sort(T.Position)));
end

[Ma, seeds] = raman.fit.autoModel(s3, Peaks=3, Shape="lorentzian", ...
    Background="constant");
results(end+1) = check("autoModel builds background + peaks", ...
    Ma.nTerms == 4 && height(seeds) == 3, ...
    sprintf("%d terms", Ma.nTerms));
Ra = raman.fit.fitSpectrum(s3, Ma, MultiStart=3);
results(end+1) = check("autoModel fit converges well", Ra.GOF.R2 > 0.99, ...
    sprintf("R2 = %.6f", Ra.GOF.R2));

% detectPeaks: where the slope turns, above N sigma of the noise
rng(11, "twister");
xd = (100:0.5:500)'; nz = 20;
Ld = @(c, a, w) a ./ (1 + 4*((xd - c)/w).^2);
yd = 300 + 0.5*xd + Ld(180, 4000, 10) + Ld(300, 2500, 14) + ...
     Ld(420, 900, 20) + Ld(470, 1.5*nz, 8) + nz*randn(size(xd));
Td = raman.fit.detectPeaks(xd, yd, Sigma=5);
results(end+1) = check("detectPeaks finds the planted peaks", ...
    height(Td) == 3 && all(abs(Td.Position' - [180 300 420]) < 2), ...
    sprintf("%s", mat2str(round(Td.Position', 1))));
results(end+1) = check("detectPeaks measures the noise", ...
    abs(Td.Properties.UserData.Sigma - nz) < 0.35*nz, ...
    sprintf("sigma %.1f for %g", Td.Properties.UserData.Sigma, nz));
% The 420 band stands ~150 sigma above the smoothed noise, the others far
% more: a 200-sigma threshold drops it and keeps them.
Th = raman.fit.detectPeaks(xd, yd, Sigma=200);
results(end+1) = check("a higher threshold drops the weakest", ...
    height(Th) == 2 && ~any(abs(Th.Position - 420) < 5), ...
    sprintf("%s at 200 sigma", mat2str(round(Th.Position', 1))));

% =====================================================================
%  7  seedPeak across every peak lineshape
% =====================================================================
shapes = ["gaussian" "lorentzian" "voigt" "pseudoVoigt" "dho" "fano" "breitWigner"];
worst = 0; worstName = "";
for nm = shapes
    c = raman.model.get(nm);
    p0 = raman.fit.seedPeak(c, 250, 100, 20);
    xp = (150:0.2:350)';
    yp = c.eval(p0, xp);
    err = abs(max(yp) - 100) / 100;
    if err > worst, worst = err; worstName = nm; end
end
results(end+1) = check("seedPeak lands on the asked-for height", worst < 0.15, ...
    sprintf("worst %.1f%% (%s)", 100*worst, worstName));

% =====================================================================
%  8  a series with a drifting mode
% =====================================================================
rng(31, "twister");
Tset = 10:20:210;
spectra = cell(1, numel(Tset));
xs = (150:0.5:320)';
for i = 1:numel(Tset)
    c1 = 250 - 0.03*Tset(i);            % softens with temperature
    w1 = 8 + 0.05*Tset(i);              % broadens
    yy = 800 ./ (1 + 4*((xs - c1)/w1).^2) + ...
         300 ./ (1 + 4*((xs - 200)/15).^2) + 20 + 4*randn(size(xs));
    spectra{i} = raman.Spectrum(xs, yy, Name=sprintf("%dK", Tset(i)), ...
        Meta=struct('Temperature', Tset(i)));
end
S = raman.SpectrumSet(spectra, Name="drift");

Ms = raman.fit.Model();
Ms = Ms.add("constant", Label="bg", P0=20);
Ms = Ms.add("lorentzian", Label="soft", P0=[250 800 9], ...
    Lower=[235 0 1], Upper=[260 1e4 100]);
Ms = Ms.add("lorentzian", Label="ref", P0=[200 300 15], ...
    Lower=[190 0 1], Upper=[210 1e4 100]);
F = raman.fit.fitSet(S, Ms, Verbose=false);

results(end+1) = check("every spectrum in the series fitted", ...
    F.nFitted == S.nSpectra, sprintf("%d of %d", F.nFitted, S.nSpectra));
PTs = F.peakTable();
soft = PTs(PTs.Term == "soft", :);
expected = 250 - 0.03*Tset(:);
results(end+1) = check("the drifting mode is tracked", ...
    all(abs(soft.Centre - expected) < 1.0), ...
    sprintf("max deviation %.3f cm^-1", max(abs(soft.Centre - expected))));
results(end+1) = check("peakTable carries the metadata", ...
    ismember("Temperature", string(PTs.Properties.VariableNames)), ...
    strjoin(string(PTs.Properties.VariableNames), " "));
PW = F.paramTable();
results(end+1) = check("paramTable has value and error columns", ...
    ismember("soft_xc", string(PW.Properties.VariableNames)) && ...
    ismember("soft_xc_err", string(PW.Properties.VariableNames)), ...
    strjoin(string(PW.Properties.VariableNames(1:min(8,end))), " "));
G = F.gofTable();
results(end+1) = check("gofTable keeps one row per spectrum", ...
    height(G) == S.nSpectra, sprintf("%d rows", height(G)));

% =====================================================================
%  9  weights, multistart, bound reporting
% =====================================================================
Rw = raman.fit.fitSpectrum(s3, M3, Weights="poisson");
results(end+1) = check("poisson weighting runs and fits", Rw.GOF.R2 > 0.98, ...
    sprintf("R2 = %.6f", Rw.GOF.R2));

Mb = raman.fit.Model();
Mb = Mb.add("constant", Label="bg");
Mb = Mb.add("lorentzian", Label="p1", P0=[180 400 14], ...
    Lower=[150 0 1], Upper=[168 1e4 100]);      % centre bound away from truth
Rb = raman.fit.fitSpectrum(s3, Mb, Range=[140 220]);
results(end+1) = check("a parameter pinned to a bound is flagged", ...
    any(Rb.AtBound), sprintf("%d flagged", nnz(Rb.AtBound)));
results(end+1) = check("a bound parameter has no error", ...
    all(isnan(Rb.SE(Rb.AtBound))), "NaN as expected");

% =====================================================================
% 10  fminsearch fallback agrees with the toolbox solver
% =====================================================================
Rls = raman.fit.fitSpectrum(s, M, Solver="auto");
Rfm = raman.fit.fitSpectrum(s, M, Solver="fminsearch");
results(end+1) = check("fallback solver agrees with lsqnonlin", ...
    abs(Rfm.P(1) - Rls.P(1)) < 0.5, ...
    sprintf("xc %.4f vs %.4f", Rfm.P(1), Rls.P(1)));

% =====================================================================
%  report
% =====================================================================
if V
    fprintf("\n  test_fit_engine\n");
    fprintf("  %s\n", repmat('-', 1, 66));
    for k = 1:numel(results)
        if results(k).pass, mark = "pass"; else, mark = "FAIL"; end
        fprintf("  %-4s  %-42s %s\n", mark, results(k).name, results(k).detail);
    end
    np = sum([results.pass]);
    fprintf("  %s\n  %d of %d passed\n\n", repmat('-', 1, 66), np, numel(results));
end
end

% =========================================================================
function r = check(name, pass, detail)
r = struct('name', string(name), 'pass', logical(pass), 'detail', string(detail));
end
