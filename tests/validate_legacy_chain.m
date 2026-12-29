function results = validate_legacy_chain(opts)
%VALIDATE_LEGACY_CHAIN  Check the ported corrections against the original scripts.
%
%   The port of a correction pipeline is only trustworthy if it reproduces what
%   the original scripts produced. This test rebuilds the Bose-corrected spectra
%   from the raw archives using raman.correct.*, and compares them point by
%   point with the files the legacy scripts wrote.
%
%   Chain under test, matching darkSubtraction.m -> Si_OffsetCorrection.m ->
%   Filter_Bose_Correction_Script.m:
%
%       raw
%        -> dark subtract      (dark_50_120 s ..., negatives clipped)
%        -> axis offset        (+0.53 cm^-1 from the Si standard)
%        -> instrument response (white_2 - poly4(dark_2), plateau above 125,
%                                floor 0.7, loess span 0.04)
%        -> Bose factor        (Stokes)
%
%   results = validate_legacy_chain(RawDir=..., LegacyDir=..., WhiteDir=...)
%
%   A note on the response step. The original applied the response curve to the
%   spectra element by element, after the x axis had been shifted by +0.53 but
%   while the response still sat on the unshifted axis, so response point i
%   was divided into spectrum point i, which is 0.53 cm^-1 away. AlignBy="index"
%   reproduces that exactly; AlignBy="x" does the physically correct thing and
%   interpolates. Running both quantifies how much the original mismatch
%   actually mattered.

arguments
    opts.RawDir    (1,1) string = ""
    opts.LegacyDir (1,1) string = ""
    opts.WhiteDir  (1,1) string = ""
    opts.AlignBy   (1,1) string = "index"
    opts.HCoverKB  (1,1) double = 2*pi*6.58212e-16*2.997e10/8.6173e-5
    opts.Tolerance (1,1) double = 1e-6
    opts.Verbose   (1,1) logical = true
end

if strlength(opts.RawDir) == 0
    error("validate:noRawDir", ...
        "Pass RawDir= pointing at the extracted 17-07-2025\\Data folder.");
end

%% ---- references ---------------------------------------------------------
darkFile = firstMatch(opts.RawDir, "dark_*.txt");
white    = firstMatch(opts.WhiteDir, "white_2*.txt");
whiteDk  = firstMatch(opts.WhiteDir, "dark_2*.txt");

dark = raman.io.read(darkFile);

%% ---- instrument response ------------------------------------------------
resp = raman.correct.instrumentResponse(white, ...
    Dark         = whiteDk, ...
    DarkFit      = 4, ...
    Smooth       = 0.04, ...
    SmoothStage  = "after", ...
    Normalize    = "max", ...
    PlateauAbove = 125, ...
    FloorScale   = 0.7);

%% ---- the spectra --------------------------------------------------------
[S, report] = raman.io.scanFolder(opts.RawDir, Pattern="TFO*.txt", ...
    SortBy="Temperature", Verbose=false);
S = S.subset(~isnan(S.meta.Temperature));

if opts.Verbose
    fprintf("Loaded %d raw spectra (%d files skipped)\n", ...
        S.nSpectra, sum(report.Status ~= "ok"));
end

OFFSET = 0.53;
n = S.nSpectra;
results = table(Size=[n 6], ...
    VariableTypes=["double" "string" "double" "double" "double" "string"], ...
    VariableNames=["Temperature" "LegacyFile" "MaxAbsDiff" "MaxRelDiff" ...
                   "RMSRel" "Verdict"]);

for k = 1:n
    s = S.get(k);
    T = s.meta.Temperature;

    % 1. dark
    s = raman.correct.darkSubtract(s, dark, ClipNegative=true);

    % 2. axis calibration
    s = raman.correct.calibrateAxis(s, Offset=OFFSET);

    % 3. instrument response
    r = resp;
    if opts.AlignBy == "index"
        % Reproduce the legacy element-wise application: put the response on
        % the spectrum's own axis so index i meets index i.
        if r.n ~= s.n
            error("validate:lengthMismatch", ...
                "Index alignment needs equal lengths (response %d, spectrum %d).", ...
                r.n, s.n);
        end
        r.x = s.x;
    end
    s = raman.correct.applyResponse(s, r);

    % 4. Bose, using the legacy script's rounded constants
    %    (hbar=6.58212e-16 eV s, c=2.997e10 cm/s, kB=8.6173e-5 eV/K), so that
    %    what is being tested is the port, not the physical constants.
    s = raman.correct.boseCorrect(s, Temperature=T, MinShift=0, ...
        HCoverKB=opts.HCoverKB);

    % ---- compare -------------------------------------------------------
    legacyFile = fullfile(opts.LegacyDir, sprintf("%gK_Bose_corrected.txt", T));
    results.Temperature(k) = T;
    results.LegacyFile(k) = sprintf("%gK_Bose_corrected.txt", T);

    if ~isfile(legacyFile)
        results.Verdict(k) = "no legacy file";
        continue
    end
    L = raman.io.read(legacyFile);

    if L.n ~= s.n
        results.Verdict(k) = sprintf("length %d vs %d", L.n, s.n);
        continue
    end

    dx = max(abs(L.x - s.x));
    if dx > 1e-6
        results.Verdict(k) = sprintf("x axis differs by %.3g", dx);
        continue
    end

    d = s.y - L.y;
    scale = max(abs(L.y));
    results.MaxAbsDiff(k) = max(abs(d));
    results.MaxRelDiff(k) = max(abs(d)) / scale;
    results.RMSRel(k)     = sqrt(mean(d.^2)) / scale;
    if results.MaxRelDiff(k) <= opts.Tolerance
        results.Verdict(k) = "match";
    else
        results.Verdict(k) = "DIFFERS";
    end
end

if opts.Verbose
    fprintf("\n=== legacy chain validation (AlignBy=%s) ===\n", opts.AlignBy);
    disp(results);
    nMatch = sum(results.Verdict == "match");
    fprintf("%d/%d spectra reproduce the legacy output within %.1e relative.\n", ...
        nMatch, height(results), opts.Tolerance);
    if nMatch < height(results)
        fprintf("Worst relative deviation: %.3g\n", max(results.MaxRelDiff));
    end
end
end

% ---------------------------------------------------------------------------
function f = firstMatch(folder, pattern)
if strlength(folder) == 0
    error("validate:missingFolder", "A folder for '%s' was not supplied.", pattern);
end
d = dir(fullfile(folder, pattern));
d = d(~[d.isdir]);
if isempty(d)
    error("validate:noMatch", "No file matching '%s' in %s", pattern, folder);
end
f = string(fullfile(d(1).folder, d(1).name));
end
