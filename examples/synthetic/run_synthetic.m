function out = run_synthetic(opts)
%RUN_SYNTHETIC  Tutorial 1: a synthetic temperature series from the forward model.
%
%   out = run_synthetic() builds the raw counts of a temperature series from
%   the forward model of the paper (Eq. 1 with the additions of Eq. 3),
%   puts them through the same correction chain and fits a user would run on
%   real data, and compares what comes out with what went in.
%
%   Planted:
%     two phonons, Lorentzian of FWHM Gamma_j(T) at omega_j(T), following the
%       three-phonon (Klemens) forms omega0 - C3*N3 and Gamma0 + Gamma3*N3;
%     a relaxational (Drude) continuum, part of chi'';
%     the Bose-Einstein factor n+1 at each temperature;
%     a Gaussian instrumental function g (FWHM wG);
%     a response R(omega) with an edge filter near 110 cm^-1;
%     an axis offset delta; a dark frame; shot and read noise.
%   The references (Si line, white light, darks) are generated with their own
%   noise and corrected exactly as real references would be.
%
%   Options
%     OutDir     where the CSV results go (default: output/ next to this file)
%     Seed       random seed (default 1)
%     Noise      false generates noise-free counts: the chain test (default true)
%     Order      "ascending" (default) | "descending" seeding order
%     Brightness multiplies chi'' (and so the signal-to-noise ratio, as its
%                square root); default 10, which puts the stronger phonon
%                at a peak SNR of about 30 at 10 K
%     Background "free" (default, as in the library): no condition;
%                "le": continuum held at or below the data point by point,
%                which biases the widths of noisy spectra (see validate_pulls)
%     Write      write the CSV files (default true)
%     Verbose    print the comparison (default true)
%
%   Returns a struct with the planted and recovered constants, the
%   deviation of the recovered chi'' from the planted one, and the fits.

arguments
    opts.OutDir (1,1) string = fullfile(fileparts(mfilename("fullpath")), "output")
    opts.Seed (1,1) double = 1
    opts.Noise (1,1) logical = true
    opts.Order (1,1) string = "ascending"
    opts.Brightness (1,1) double = 10
    opts.Background (1,1) string = "free"
    opts.Write (1,1) logical = true
    opts.Verbose (1,1) logical = true
end
b = opts.Brightness;

rng(opts.Seed);
hcK = 1.4387768775039337;                 % hc/kB, cm K (CODATA)

% ---- the planted truth ----------------------------------------------------
T     = (10:20:310)';                     % 16 temperatures, K
delta = 0.85;                             % axis offset, cm^-1
wG    = 2.0;                              % FWHM of g, cm^-1 (the "resolution")
dark0 = 300;                              % dark level, ADU
readN = 5;                                % read noise, ADU
ph(1) = struct("w0", 350, "C3", 2.2, "G0", 2.0, "G3", 2.8, "area", 4000*b);
ph(2) = struct("w0", 425, "C3", 3.0, "G0", 3.0, "G3", 4.0, "area", 3000*b);
drude = struct("A", 400*b, "Gc", 250);

xm  = (100:0.2:600)';                     % measured (uncalibrated) axis, 0.2 cm^-1
xt  = xm + delta;                         % true Raman shift of each channel
xf  = (60:0.02:660)';                     % fine grid for the convolution
Rfn = @(w) (0.65 + 0.35*exp(-((w - 420)/300).^2)) ./ (1 + exp(-(w - 110)/4));

N3  = @(w0, T) 1 + 2 ./ expm1(hcK*w0 ./ (2*T));
nB  = @(w, T) 1 ./ expm1(hcK*w ./ T);
lor = @(w, c, G, A) A/pi * (G/2) ./ ((w - c).^2 + (G/2)^2);
gk  = gaussKernel(wG, 0.02);

nT = numel(T);
truthChi = zeros(numel(xt), nT);          % (chi''(x)g) on the true axis
spectra  = cell(1, nT);
for k = 1:nT
    chi = drude.A * xf * drude.Gc ./ (xf.^2 + drude.Gc^2);
    for j = 1:2
        c = ph(j).w0 - ph(j).C3 * N3(ph(j).w0, T(k));
        G = ph(j).G0 + ph(j).G3 * N3(ph(j).w0, T(k));
        chi = chi + lor(xf, c, G, ph(j).area);
    end
    signal = conv((nB(xf, T(k)) + 1) .* chi, gk, "same");   % [(n+1) chi''] (x) g
    chiG   = conv(chi, gk, "same");                          % chi'' (x) g, the target
    truthChi(:, k) = interp1(xf, chiG, xt);
    counts = Rfn(xt) .* interp1(xf, signal, xt) + dark0 + 0.02*(xm - 350);
    if k == 1      % peak signal-to-noise ratio of each phonon at the lowest T
        cont = conv((nB(xf, T(k)) + 1) .* (drude.A * xf * drude.Gc ./ (xf.^2 + drude.Gc^2)), gk, "same");
        bgc  = Rfn(xt) .* interp1(xf, cont, xt) + dark0 + 0.02*(xm - 350);
        snr  = zeros(1, 2);
        for j = 1:2
            [~, at] = min(abs(xt - (ph(j).w0 - ph(j).C3 * N3(ph(j).w0, T(k)))));
            snr(j) = (counts(at) - bgc(at)) / sqrt(counts(at) + readN^2);
        end
    end
    spectra{k} = raman.Spectrum(xm, addNoise(counts, opts.Noise, readN), ...
        Name=sprintf("T%03dK", T(k)), yUnit="ADU", Meta=struct("Temperature", T(k)));
end
S = raman.SpectrumSet(spectra, Name="synthetic");

% references, on the same uncalibrated axis
darkY = dark0 + 0.02*(xm - 350);
dark  = raman.Spectrum(xm, addNoise(darkY, opts.Noise, readN), Name="dark");
siY   = darkY + lor(xt, 520.7, 3.0, 2e4);                   % Si line at its known value
si    = raman.Spectrum(xm, addNoise(siY, opts.Noise, readN), Name="Si");
whiteY = darkY + 3e4 * Rfn(xt);                             % flat lamp through R
white  = raman.Spectrum(xm, addNoise(whiteY, opts.Noise, readN), Name="white");
whiteDark = raman.Spectrum(xm, addNoise(darkY, opts.Noise, readN), Name="white dark");

% ---- the correction chain, as on real data --------------------------------
S = raman.correct.darkSubtract(S, dark, Method="polynomial", Order=1);
[~, cal] = raman.correct.calibrateAxis(si, Reference=si, Known=520.7, ...
    Method="voigt", Window=[512 530]);
S     = raman.correct.calibrateAxis(S, Offset=cal.offset);
white = raman.correct.calibrateAxis(white, Offset=cal.offset);       % the response
whiteDark = raman.correct.calibrateAxis(whiteDark, Offset=cal.offset); % on the same axis
R = raman.correct.instrumentResponse(white, Dark=whiteDark);
S = raman.correct.applyResponse(S, R);
S = raman.correct.boseCorrect(S);

% chain test: recovered chi'' against the planted chi''(x)g, up to the one
% scale the response normalisation leaves (R is normalised to its maximum)
win   = S.x >= 150 & S.x <= 590;
truth = zeros(nnz(win), nT);
for k = 1:nT, truth(:, k) = interp1(xt, truthChi(:, k), S.x(win)); end
rec   = S.Y(:, win)';
scale = (rec(:) \ truth(:));
dev   = max(abs(scale*rec - truth), [], 1) ./ max(truth, [], 1);

% ---- fit chi'' through the series ----------------------------------------
fixG = [false false true false];                              % [xc A wG wL]
M = raman.fit.Model();
M = M.add("voigt", Label="ph1", P0=[348 4000*b/scale wG 3], Fixed=fixG);
M = M.add("voigt", Label="ph2", P0=[422 3000*b/scale wG 4], Fixed=fixG);
M = M.add("qepDrude", Label="cont", P0=[400*b/scale 250]);
F = raman.fit.fitSet(S, M, Range=[150 590], Order=opts.Order, ...
    Seed="previous", Background=opts.Background, Verbose=opts.Verbose);

% ---- temperature dependence ----------------------------------------------
K = raman.peaks.track(F);
res = table();
for j = 1:2
    lab = "ph" + j;
    [~, pw] = raman.physics.anharmonic(K, lab, "Centre", Model="klemens");
    [~, pg] = raman.physics.anharmonic(K, lab, "wL", Model="klemens", ...
        Target="width", Omega0=pw.w0);
    res = [res; row(lab, "omega0", ph(j).w0, pw.w0, pw.w0_err)];   %#ok<AGROW>
    res = [res; row(lab, "C3",     ph(j).C3, pw.C,  pw.C_err)];    %#ok<AGROW>
    res = [res; row(lab, "Gamma0", ph(j).G0, pg.G0, pg.G0_err)];   %#ok<AGROW>
    res = [res; row(lab, "Gamma3", ph(j).G3, pg.A,  pg.A_err)];    %#ok<AGROW>
end
res.Pull = (res.Recovered - res.Planted) ./ res.Error;

% spectrum-level pulls: every fitted centre and Lorentzian width against the
% value planted at that temperature
sp = table();
for j = 1:2
    lab = "ph" + j;
    [Tc, c, ce] = K.curve(lab, "Centre");
    [Tw, g, ge] = K.curve(lab, "wL");
    cTrue = ph(j).w0 - ph(j).C3 * N3(ph(j).w0, Tc);
    gTrue = ph(j).G0 + ph(j).G3 * N3(ph(j).w0, Tw);
    sp = [sp; table(repmat(lab, numel(Tc), 1), repmat("Centre", numel(Tc), 1), ...
        Tc(:), (c(:) - cTrue(:)) ./ ce(:), VariableNames=["Term" "Quantity" "T" "Pull"])]; %#ok<AGROW>
    sp = [sp; table(repmat(lab, numel(Tw), 1), repmat("wL", numel(Tw), 1), ...
        Tw(:), (g(:) - gTrue(:)) ./ ge(:), VariableNames=["Term" "Quantity" "T" "Pull"])]; %#ok<AGROW>
end

% ---- report ----------------------------------------------------------------
out = struct("Calibration", cal, "ChainDeviation", dev, "ChainScale", scale, "PeakSNR", snr, ...
    "Constants", res, "SpectralPulls", sp, "Fits", F, "Tracks", K, "Corrected", S);
if opts.Write
    if ~isfolder(opts.OutDir), mkdir(opts.OutDir); end
    writetable(res, fullfile(opts.OutDir, "constants_" + opts.Order + ".csv"));
    writetable(table(T, dev(:), VariableNames=["Temperature" "MaxRelDeviation"]), ...
        fullfile(opts.OutDir, "chain_deviation.csv"));
end

if opts.Verbose
    fprintf("\nAxis offset: planted %.3f, found %.4f +- %.4f cm^-1\n", ...
        delta, cal.offset, cal.error);
    fprintf("Correction chain: max relative deviation of chi'' over 150-590 cm^-1\n");
    fprintf("   median %.2e, worst %.2e (over %d temperatures)\n", ...
        median(dev), max(dev), nT);
    fprintf("\nTemperature dependence (%s seeding):\n", opts.Order);
    disp(res)
end
end

% =========================================================================
function y = addNoise(y, on, readN)
if ~on, return, end
y = y + sqrt(max(y, 0)) .* randn(size(y)) + readN * randn(size(y));
end

function k = gaussKernel(fwhm, dx)
s = fwhm / (2*sqrt(2*log(2)));
u = (-ceil(5*s/dx):ceil(5*s/dx))' * dx;
k = exp(-u.^2 / (2*s^2));
k = k / sum(k);
end

function t = row(term, name, planted, recovered, err)
t = table(string(term), string(name), planted, recovered, err, ...
    VariableNames=["Term" "Constant" "Planted" "Recovered" "Error"]);
end
