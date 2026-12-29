function out = boseCorrect(s, opts)
%BOSECORRECT  Remove the thermal Bose-Einstein population factor.
%
%   The measured Stokes intensity carries a temperature-dependent population
%   factor that has nothing to do with the sample's excitations:
%
%       I_Stokes(w,T)      ~ [n(w,T) + 1] * chi''(w,T)
%       I_antiStokes(w,T)  ~  n(w,T)      * chi''(w,T)
%       n(w,T) = 1 / (exp(hc*w / kB*T) - 1)
%
%   Dividing it out leaves the Raman response chi''(w), which is what should be
%   compared between temperatures. Without this step every band appears to grow
%   on warming, and integrated intensities are meaningless.
%
%   out = raman.correct.boseCorrect(S, Temperature=T) with T in kelvin.
%   If S carries a Temperature metadata field, that is used and the option may
%   be omitted, the usual case for a set loaded by raman.io.scanFolder.
%
%   Options:
%       Temperature  in K (default: the spectrum's Temperature metadata)
%       Branch       "stokes" (default) | "antistokes" | "auto"
%                    "auto" chooses per point from the sign of x, for spectra
%                    spanning both sides of the laser line
%       Frequency    additionally divide by w      (false)
%       Fourth       additionally divide by w^4    (false)
%                    Together these give the full chi'' = I / [w (n+1)] form;
%                    which convention you want depends on the comparison being
%                    made, so both are off by default and must be asked for.
%       MinShift     |w| below this is left untouched (default 1 cm^-1)
%                    n diverges as w -> 0, so the elastic line would otherwise
%                    be amplified without limit
%       HCoverKB     the constant hc/kB, in kelvin per cm^-1. Defaults to the
%                    CODATA value 1.4387768775. Override it only to reproduce
%                    an older analysis that used rounded constants, a 1e-4
%                    error here is invisible at 10 K and a 1e-3 error in the
%                    corrected intensity at 300 K, which is enough to bend a
%                    spectral weight versus temperature curve.
%
%   Accepts a raman.Spectrum or a raman.SpectrumSet.
%
%   See also raman.correct.darkSubtract, raman.correct.instrumentResponse

arguments
    s
    opts.Temperature (1,1) double  = NaN
    opts.Branch      (1,1) string  = "stokes"
    opts.Frequency   (1,1) logical = false
    opts.Fourth      (1,1) logical = false
    opts.MinShift    (1,1) double  = 1
    opts.HCoverKB    (1,1) double  = 1.4387768775039337
end

if ~ismember(opts.Branch, ["stokes" "antistokes" "auto"])
    error("raman:correct:badBranch", ...
        "Branch must be 'stokes', 'antistokes' or 'auto', got '%s'.", opts.Branch);
end

if isa(s, "raman.SpectrumSet") && s.isShared && s.nSpectra > 0
    out = boseSet(s, opts);
    return
end
if isa(s, "raman.SpectrumSet")
    o = opts;
    out = s.apply(@(sp) raman.correct.boseCorrect(sp, ...
        Temperature=o.Temperature, Branch=o.Branch, Frequency=o.Frequency, ...
        Fourth=o.Fourth, MinShift=o.MinShift, HCoverKB=o.HCoverKB), Label="boseCorrect");
    out.yUnit = "chi";          % see the note at the end
    return
end

T = opts.Temperature;
if isnan(T)
    T = double(s.getMeta("Temperature", NaN));
end
if isnan(T)
    error("raman:correct:noTemperature", ...
        "No temperature for spectrum '%s'. Pass Temperature=, or add a " + ...
        "metadata rule so it is read from the filename.", s.name);
end
if T <= 0
    error("raman:correct:badTemperature", ...
        "Temperature must be positive, got %g K.", T);
end

x = s.x;
% hc/kB in kelvin per cm^-1: a Raman shift of 1 cm^-1 corresponds to 1.4388 K.
K_PER_WAVENUMBER = opts.HCoverKB;
u = K_PER_WAVENUMBER .* abs(x) ./ T;

n = 1 ./ expm1(u);          % expm1 keeps precision as u -> 0

switch opts.Branch
    case "stokes",     factor = n + 1;
    case "antistokes", factor = n;
    case "auto"
        factor = n;                       % x < 0 : anti-Stokes
        factor(x >= 0) = n(x >= 0) + 1;   % x > 0 : Stokes
end

if opts.Frequency, factor = factor .* abs(x); end
if opts.Fourth,    factor = factor .* abs(x).^4; end

y = s.y;
k = abs(x) >= opts.MinShift & isfinite(factor) & factor ~= 0;
y(k) = y(k) ./ factor(k);

out = s.withY(y, "boseCorrect", struct( ...
    'temperature', T, 'branch', opts.Branch, 'frequency', opts.Frequency, ...
    'fourth', opts.Fourth, 'minShift', opts.MinShift, 'hcOverKB', opts.HCoverKB, ...
    'nUntouched', nnz(~k)));
% Divided by the thermal population, the spectrum is the imaginary part of
% the Raman susceptibility, chi''(omega), not an intensity in counts; every
% plot labels its y axis from this (raman.figures.yLabel).
out.yUnit = "chi";
end

% =========================================================================
function out = boseSet(S, opts)
% The whole set at once: on a shared grid the thermal factor is one matrix,
% a row per spectrum (its own temperature), so the correction is a single
% elementwise division, on the GPU when the set is large enough to gain
% (raman.util.Perf), and the same numbers as correcting one at a time.
n = S.nSpectra;
T = repmat(opts.Temperature, n, 1);
if isnan(opts.Temperature)
    if ismember("Temperature", S.vars)
        T = double(S.meta.Temperature(:));
    else
        T = nan(n, 1);
    end
end
bad = find(isnan(T), 1);
if ~isempty(bad)
    error("raman:correct:noTemperature", ...
        "No temperature for spectrum '%s'. Pass Temperature=, or add a " + ...
        "metadata rule so it is read from the filename.", ...
        string(S.meta.Name(bad)));
end
bad = find(T <= 0, 1);
if ~isempty(bad)
    error("raman:correct:badTemperature", ...
        "Temperature must be positive, got %g K.", T(bad));
end

x = S.x(:).';
ax = abs(x);
U = raman.util.Perf.toDevice(opts.HCoverKB .* ax ./ T);   % n x nPoints
N = 1 ./ expm1(U);
switch opts.Branch
    case "stokes",     F = N + 1;
    case "antistokes", F = N;
    case "auto",       F = N + (x >= 0);
end
if opts.Frequency, F = F .* ax; end
if opts.Fourth,    F = F .* ax.^4; end
Y = raman.util.Perf.toDevice(S.Y);
k = (ax >= opts.MinShift) & isfinite(F) & F ~= 0;
Y(k) = Y(k) ./ F(k);

out = S;
out.Y = gather(Y);
out.yUnit = "chi";
out = out.addHistory("boseCorrect", struct('n', n, ...
    'branch', opts.Branch, 'frequency', opts.Frequency, 'fourth', opts.Fourth, ...
    'minShift', opts.MinShift, 'hcOverKB', opts.HCoverKB));
end
