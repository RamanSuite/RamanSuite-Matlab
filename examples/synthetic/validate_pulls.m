function summary = validate_pulls(opts)
%VALIDATE_PULLS  Are the reported errors right? Repeat Tutorial 1 over many
%   noise realizations and look at the pull distributions.
%
%   summary = validate_pulls() runs run_synthetic for M independent seeds,
%   for each background condition asked for, and returns per quantity the
%   mean and standard deviation of the pull (p_fit - p_true)/sigma_p and the
%   fraction of pulls inside +-1 (68.3% expected) and +-2 (95.4% expected).
%   A pull SD of 1 means the error bars are the right size; SD > 1 means they
%   are too small; a mean far from 0 means the estimate is biased.
%
%   Options
%     M           realizations per condition (default 100)
%     Background  conditions to compare (default ["free" "le"])
%     Brightness  as in run_synthetic (default 10)
%     OutDir      where summary CSVs go (default output/ next to this file)

arguments
    opts.M (1,1) double = 100
    opts.Background (1,:) string = ["free" "le"]
    opts.Brightness (1,1) double = 10
    opts.OutDir (1,1) string = fullfile(fileparts(mfilename("fullpath")), "output")
end

summary = table();
for bg = opts.Background
    cons = cell(1, opts.M); spec = cell(1, opts.M); ok = false(1, opts.M);
    tic
    parfor m = 1:opts.M
        try
            o = run_synthetic(Seed=1000 + m, Background=bg, ...
                Brightness=opts.Brightness, Verbose=false, Write=false);
            cons{m} = o.Constants; spec{m} = o.SpectralPulls; ok(m) = true;
        catch
        end
    end
    fprintf("%s: %d of %d realizations in %.0f s\n", bg, nnz(ok), opts.M, toc);
    C = vertcat(cons{ok});
    P = vertcat(spec{ok});
    summary = [summary; summarise(bg, C.Term + "." + C.Constant, C.Pull)];   %#ok<AGROW>
    summary = [summary; summarise(bg, P.Term + "." + P.Quantity + "(T)", P.Pull)]; %#ok<AGROW>
end
if ~isfolder(opts.OutDir), mkdir(opts.OutDir); end
writetable(summary, fullfile(opts.OutDir, "pulls_summary.csv"));
disp(summary)
end

function t = summarise(bg, name, pull)
[g, keys] = findgroups(name);
good = isfinite(pull);
f = @(fn) splitapply(fn, pull(good), g(good));
t = table(repmat(bg, numel(keys), 1), keys, ...
    f(@numel), f(@mean), f(@std), ...
    f(@(p) mean(abs(p) <= 1)), f(@(p) mean(abs(p) <= 2)), ...
    VariableNames=["Background" "Quantity" "N" "PullMean" "PullSD" "Within1" "Within2"]);
end
