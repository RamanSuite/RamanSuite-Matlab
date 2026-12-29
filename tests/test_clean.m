function results = test_clean(opts)
%TEST_CLEAN  Data cleaning: cosmic-ray spikes found and bridged, real lines
%   left alone; windows stitched with the right scale factor and no step.
%
%   results = test_clean()
%
%   See also raman.clean.cosmic, raman.clean.stitch, raman.clean.deletePoints

arguments
    opts.Verbose (1,1) logical = true
end

results = struct('name', {}, 'pass', {}, 'detail', {});
rng(7, "twister");
x = (100:0.5:600)';
lor = @(c, w, a) a ./ (1 + 4*((x - c)/w).^2);
clean = 200 + lor(300, 4, 3000) + lor(450, 12, 800);   % a sharp line and a broad one
noisy = clean + randn(size(x)) * 5;

% --- cosmic: one single-point and one two-point spike ---------------------
y = noisy;
i1 = find(x == 380); i2 = find(x == 520);
y(i1) = y(i1) + 4000;
y(i2:i2+1) = y(i2:i2+1) + [2500; 2200];
S = raman.SpectrumSet({raman.Spectrum(x, y, Name="spiky"), raman.Spectrum(x, noisy, Name="clean")});
[S2, found] = raman.clean.cosmic(S, Threshold=5, Width=3);
results = check(results, "both spikes found, in the spiky spectrum only", ...
    height(found) == 2 && all(found.Spectrum == 1) && ...
    any(abs(found.Position - 380) < 0.6) && any(abs(found.Position - 520) < 1.1), ...
    sprintf("%d found at %s", height(found), mat2str(found.Position')));
s = S2.get(1);
results = check(results, "spikes bridged to the noise level", ...
    max(abs(s.y([i1 i2 i2+1]) - clean([i1 i2 i2+1]))) < 40, ...
    sprintf("largest residual %.1f", max(abs(s.y([i1 i2 i2+1]) - clean([i1 i2 i2+1])))));
results = check(results, "the sharp Raman line is untouched", ...
    max(abs(s.y(abs(x - 300) < 10) - y(abs(x - 300) < 10))) == 0, "");
results = check(results, "history records the step", ...
    S2.history(end).op == "cosmic" && S2.history(end).params.spikes == 2, "");

% --- stitch: two windows, the second with a different gain ----------------
xa = (100:0.5:420)'; xb = (380:0.5:600)';
ya = interp1(x, clean, xa); yb = 1/1.37 * interp1(x, clean, xb);
S = raman.SpectrumSet({raman.Spectrum(xa, ya, Name="w1"), raman.Spectrum(xb, yb, Name="w2")}, ...
    ForceRagged=true);
[S3, info] = raman.clean.stitch(S, Groups={[1 2]}, Overlap="scale");
j = S3.get(1);
results = check(results, "one spectrum from two windows", S3.nSpectra == 1 && ...
    min(j.x) == 100 && max(j.x) == 600, sprintf("%d spectra, %g-%g", S3.nSpectra, min(j.x), max(j.x)));
results = check(results, "scale factor recovered", abs(info.Factor - 1.37) < 1e-3 && info.Overlap == 40, ...
    sprintf("factor %.4f, overlap %g", info.Factor, info.Overlap));
results = check(results, "no step at the join", ...
    max(abs(j.y - interp1(x, clean, j.x))) < 1e-6 * max(clean) + 1e-9, ...
    sprintf("max deviation %.3g", max(abs(j.y - interp1(x, clean, j.x)))));
[S4, info4] = raman.clean.stitch(S, Groups={[1 2]}, Overlap="first");
results = check(results, "'first' keeps the first window in the overlap", ...
    info4.Factor == 1 && all(abs(S4.get(1).y(S4.get(1).x <= 420) - ya) < 1e-12), "");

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
