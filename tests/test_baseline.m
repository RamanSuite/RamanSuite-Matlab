function results = test_baseline(opts)
%TEST_BASELINE  Baseline subtraction: arPLS and ALS find a fluorescence
%   background under Raman lines, the lines keep their area, a range leaves
%   the outside alone, and a set is handled spectrum by spectrum.
%
%   results = test_baseline()
%
%   See also raman.correct.baseline

arguments
    opts.Verbose (1,1) logical = true
end

results = struct('name', {}, 'pass', {}, 'detail', {});
rng(11, "twister");
x = (100:0.5:900)';
lor = @(c, w, a) a ./ (1 + 4*((x - c)/w).^2);
peaks = lor(300, 6, 1500) + lor(520, 4, 2500) + lor(700, 15, 800);
bg = 800 + 1.2*(x - 100) + 600*exp(-((x - 650)/300).^2);   % a sloping fluorescence hump
y = bg + peaks + randn(size(x)) * 8;
s = raman.Spectrum(x, y, Name="fluorescent");
area = @(v, c) trapz(x(abs(x - c) < 40), v(abs(x - c) < 40));

% --- arPLS ----------------------------------------------------------------
[out, base] = raman.correct.baseline(s, Method="arpls", Lambda=1e6);
err = max(abs(base.y - bg));
results = check(results, "arPLS finds the background", err < 0.05 * max(peaks), ...
    sprintf("largest error %.1f (peaks %.0f)", err, max(peaks)));
results = check(results, "out + base is the data", max(abs(out.y + base.y - y)) < 1e-9, "");
% arPLS sits about one noise sigma high and takes a little of the Lorentzian
% wings, so a sharp line loses a few per cent; a stiffer curve loses less
a0 = area(peaks, 520);
a1 = area(raman.correct.baseline(s, Method="arpls", Lambda=1e7).y, 520);
results = check(results, "the 520 line keeps its area (arPLS, 1e7)", abs(a1 - a0) / a0 < 0.07, ...
    sprintf("%.0f against %.0f", a1, a0));

% --- ALS ------------------------------------------------------------------
[outA, baseA] = raman.correct.baseline(s, Method="als", Lambda=1e6, P=0.005);
errA = max(abs(baseA.y - bg));
results = check(results, "ALS finds the background", errA < 0.08 * max(peaks), ...
    sprintf("largest error %.1f", errA));
a2 = area(raman.correct.baseline(s, Method="als", Lambda=1e7, P=0.005).y, 520);
results = check(results, "the 520 line keeps its area (ALS, 1e7)", abs(a2 - a0) / a0 < 0.03, ...
    sprintf("%.0f against %.0f", a2, a0));
results = check(results, "ALS stays under the peaks", ...
    median(outA.y(abs(x - 520) > 60 & abs(x - 300) > 60 & abs(x - 700) > 80)) > -30, "");

% --- range ----------------------------------------------------------------
[outR, baseR] = raman.correct.baseline(s, Region=[200 600]);
outside = x < 200 | x > 600;
results = check(results, "outside the range the data are unchanged", ...
    all(outR.y(outside) == y(outside)) && all(baseR.y(outside) == 0), "");
results = check(results, "inside the range the background is gone", ...
    abs(median(outR.y(x > 380 & x < 470))) < 60, ...
    sprintf("median between lines %.1f", median(outR.y(x > 380 & x < 470))));

% --- a set ----------------------------------------------------------------
s2 = raman.Spectrum(x, 0.5*bg + peaks + randn(size(x)) * 8, Name="weaker");
S = raman.SpectrumSet({s, s2});
[SO, SB] = raman.correct.baseline(S, Lambda=1e6);
results = check(results, "each spectrum of a set gets its own curve", SO.nSpectra == 2 && ...
    max(abs(SB.get(2).y - 0.5*bg)) < 0.05 * max(peaks) && ...
    max(abs(SB.get(1).y - bg)) < 0.05 * max(peaks), "");
h = SO.history(end);
results = check(results, "history records the step", h.op == "baseline" && ...
    h.params.method == "arpls" && h.params.lambda == 1e6, "");

if opts.Verbose
    for r = results
        fprintf("  [%s] %s  %s\n", ternary(r.pass, "PASS", "FAIL"), r.name, r.detail);
    end
    fprintf("  %d of %d passed\n", nnz([results.pass]), numel(results));
end
end

function results = check(results, name, pass, detail)
results(end+1) = struct('name', name, 'pass', logical(pass), 'detail', detail);
end

function s = ternary(c, a, b)
if c, s = a; else, s = b; end
end
