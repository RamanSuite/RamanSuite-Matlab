function F = fitSet(S, model, opts)
%FITSET  Fit one model to every spectrum in a set, seeding each from the last.
%
%   F = raman.fit.fitSet(S, M) fits raman.fit.Model M to every spectrum of the
%   raman.SpectrumSet S and returns a raman.fit.Series.
%
%   SEQUENTIAL SEEDING is the point of this function. Fitting each spectrum
%   from the same cold start throws away the one thing a series gives you:
%   neighbouring spectra look almost identical, so the previous solution is a
%   far better guess than any default. It is also what keeps a peak label
%   attached to the same physical mode all the way along, instead of two peaks
%   swapping identity somewhere in the middle.
%
%   Options
%     Order    "ascending" | "descending": consecutively through the series,
%              by its variable (Temperature, Pressure, ...) low to high or
%              high to low; by position in the set when there is none.
%              A vector of spectrum indices: exactly those, in that order,
%              the rest are left unfitted, marked "not selected".
%              Also "asis" (default), "reverse" and "outward" (Start first,
%              then both ways from it).
%     Start    index to begin from, for "outward" (default: the middle)
%     Seed     "previous" (default) | "model" | "data"
%              "previous" carries the last solution forward; "model" restarts
%              every fit from M; "data" re-seeds each from the components' own
%              Guess functions.
%     Bounds   "model" (default) keeps M's bounds; "follow" recentres the
%              centre bounds on each carried-forward seed, which lets a mode
%              drift across the series without ever escaping its window.
%     Range, Weights, Solver, MultiStart, Jitter, Confidence, MaxIterations,
%     Display  passed straight to raman.fit.fitSpectrum.
%     Progress @(k, n, name) called before each fit, the app's progress bar.
%     Monitor  a raman.fit.Monitor handed to every fit, so one stop button
%              stops the whole run (raman:fit:cancelled) and nothing is kept.
%     Prepare  @(M, x, y) -> M, applied to each spectrum's starting model
%              just before it is fitted, with that spectrum's data in the
%              fit range, e.g. bounds read from the data (autoBounds).
%     Verbose  print a line per spectrum (default true when not in the app)
%     ContinueOnError  true (default) records the failure and carries on with
%              the seed from the last spectrum that did work. A stop is never
%              treated as a failure: it ends the run.
%
%   Example
%       S = app.Working;                       % or scanFolder(...)
%       M = raman.fit.autoModel(S.get(1), Range=[150 400], Peaks=3);
%       F = raman.fit.fitSet(S, M, Range=[150 400], Order="asis");
%       F.peakTable                            % every peak, every spectrum
%       F.trend("p1", "Centre")                % centre vs Temperature
%
%   See also raman.fit.fitSpectrum, raman.fit.Series, raman.fit.autoModel

arguments
    S
    model
    opts.Range      (1,2) double = [-Inf Inf]
    opts.Weights    = "none"
    opts.Solver     (1,1) string = "auto"
    opts.Seed       (1,1) string = "previous"
    opts.Bounds     (1,1) string = "model"
    opts.Order                   = "asis"     % a mode name, or a vector of indices
    opts.Start      (1,1) double = NaN
    opts.MultiStart (1,1) double = 1
    opts.Jitter     (1,1) double = 0.08
    opts.Background (1,1) string = "free"     % see raman.fit.fitSpectrum
    opts.Confidence (1,1) double = 0.95
    opts.MaxIterations (1,1) double = 600
    opts.Display    (1,1) string = "off"
    opts.Progress   = []
    opts.Monitor    = []
    opts.Prepare    = []
    opts.Verbose    (1,1) logical = true
    opts.ContinueOnError (1,1) logical = true
end

if ~isa(S, "raman.SpectrumSet")
    error("raman:fit:notASet", ...
        "fitSet expects a raman.SpectrumSet; got a %s. For one spectrum use " + ...
        "raman.fit.fitSpectrum.", class(S));
end
if ~isa(model, "raman.fit.Model")
    model = raman.fit.Model(model);
end
n = S.nSpectra;
if n == 0
    error("raman:fit:emptySet", "The set holds no spectra.");
end

order = fitOrder(opts.Order, opts.Start, n, S);

results = cell(1, n);
errs    = strings(1, n);
ok      = false(1, n);
% A spectrum left out of a custom order is not a failure; it says why.
errs(setdiff(1:n, order)) = "not selected";

current = model;          % the seed carried along the sequence
t0 = tic;

% Fits that do not hand their solution on are independent of each other,
% so with a worker pool allowed (raman.util.Perf) they run side by side.
% "previous" seeding is a chain and always runs in order.
nSeq = numel(order);
if opts.Seed ~= "previous" && isempty(opts.Monitor) && isempty(opts.Prepare) && ...
        raman.util.Perf.useWorkers(numel(order))
    [results, ok, errs] = fitParallel(S, model, order, opts, results, ok, errs);
    nSeq = 0;             % done; the sequential loop below has nothing to do
end

for j = 1:nSeq
    k = order(j);
    s = S.get(k);
    if ~isempty(opts.Progress)
        opts.Progress(j, numel(order), s.name);
    end

    switch opts.Seed
        case "previous", useModel = current;
        case "model",    useModel = model;
        case "data",     useModel = model;
        otherwise
            error("raman:fit:badSeed", ...
                "Seed must be ""previous"", ""model"" or ""data""; got ""%s"".", ...
                opts.Seed);
    end
    seedMode = "model";
    if opts.Seed == "data", seedMode = "data"; end

    if opts.Bounds == "follow" && opts.Seed == "previous"
        useModel = recentreBounds(useModel, model);
    end

    try
        if ~isempty(opts.Prepare)
            kx = s.x >= opts.Range(1) & s.x <= opts.Range(2) & isfinite(s.y);
            useModel = opts.Prepare(useModel, s.x(kx), s.y(kx));
        end
        R = raman.fit.fitSpectrum(s, useModel, ...
            Range = opts.Range, Weights = opts.Weights, Solver = opts.Solver, ...
            Seed = seedMode, MultiStart = opts.MultiStart, Jitter = opts.Jitter, ...
            Background = opts.Background, Monitor = opts.Monitor, ...
            Confidence = opts.Confidence, MaxIterations = opts.MaxIterations, ...
            Display = opts.Display);
        results{k} = R;
        ok(k) = true;
        if opts.Seed == "previous"
            % Carry the solution forward but keep the *original* bounds, so a
            % fit that wandered cannot progressively loosen the whole series.
            current = model.setValues(R.P);
        end
        if opts.Verbose
            fprintf("  [%3d/%3d] %-28s R2 = %.5f  RMSE = %.4g%s\n", ...
                j, numel(order), s.name, R.GOF.R2, R.GOF.RMSE, ...
                boundNote(R));
        end
    catch ME
        if ME.identifier == "raman:fit:cancelled", rethrow(ME); end
        errs(k) = string(ME.message);
        if opts.Verbose
            fprintf(2, "  [%3d/%3d] %-28s FAILED: %s\n", ...
                j, numel(order), s.name, ME.message);
        end
        if ~opts.ContinueOnError
            rethrow(ME)
        end
    end
end

F = raman.fit.Series();
F.Results = results;
F.OK = ok;
F.Errors = errs;
F.Template = model;
F.Meta = S.meta;
F.Name = S.name;
F.Range = opts.Range;
F.Order = order;
F.Elapsed = toc(t0);

if opts.Verbose
    fprintf("  %d of %d fitted in %.1f s\n", nnz(ok), n, F.Elapsed);
end
end

% =========================================================================
function order = fitOrder(mode, startIdx, n, S)
if isnumeric(mode)
    % A custom order: these spectra, in this sequence, each once.
    order = round(mode(:)');
    order = order(order >= 1 & order <= n & isfinite(order));
    [~, first] = unique(order, "stable");
    order = order(sort(first));
    if isempty(order)
        error("raman:fit:emptyOrder", ...
            "The custom order names no spectrum between 1 and %d.", n);
    end
    return
end
switch lower(string(mode))
    case {"ascending", "descending"}
        % Through the series by its own variable, so "low to high" means
        % 10 K, 20 K, 50 K whatever order the files were listed in.
        v = (1:n)';
        if ~isempty(S.meta)
            for cand = ["Temperature" "Pressure" "Field" "Position" "Time"]
                if ismember(cand, S.vars) && isnumeric(S.meta.(cand)) && ...
                        all(isfinite(S.meta.(cand)))
                    v = S.meta.(cand); break
                end
            end
        end
        dir = "ascend";
        if lower(string(mode)) == "descending", dir = "descend"; end
        [~, order] = sort(v, dir);
        order = reshape(order, 1, []);
    case "asis"
        order = 1:n;
    case "reverse"
        order = n:-1:1;
    case "outward"
        if isnan(startIdx), startIdx = max(1, round(n/2)); end
        startIdx = min(max(round(startIdx), 1), n);
        order = startIdx;
        up = startIdx+1; dn = startIdx-1;
        while up <= n || dn >= 1
            if up <= n, order(end+1) = up; up = up + 1; end %#ok<AGROW>
            if dn >= 1, order(end+1) = dn; dn = dn - 1; end %#ok<AGROW>
        end
    otherwise
        error("raman:fit:badOrder", ...
            "Order must be ""ascending"", ""descending"", ""asis"", " + ...
            """reverse"", ""outward"" or a vector of indices; got ""%s"".", mode);
end
end

% -------------------------------------------------------------------------
function M = recentreBounds(M, template)
%RECENTREBOUNDS  Slide each centre's window along with the carried-forward seed.
names = M.paramNames;
tw = template.paramNames;
lo = template.lower(); hi = template.upper();
v  = M.start();
lk = M.boundsLocked();          % bounds fixed by the user stay put
for i = 1:numel(names)
    parts = split(names(i), ".");
    if lk(i), continue, end
    if ~ismember(parts(2), ["xc" "w0" "x0"]), continue, end
    j = find(tw == names(i), 1);
    if isempty(j), continue, end
    if ~isfinite(lo(j)) || ~isfinite(hi(j)), continue, end
    win = (hi(j) - lo(j)) / 2;
    M = M.setParam(names(i), Lower=v(i) - win, Upper=v(i) + win);
end
end

% -------------------------------------------------------------------------
function note = boundNote(R)
nb = nnz(R.AtBound);
if nb == 0 && R.Converged
    note = "";
elseif ~R.Converged
    note = "   <- did not converge";
else
    note = sprintf("   <- %d at bound", nb);
end
end

% =========================================================================
function [results, ok, errs] = fitParallel(S, model, order, opts, results, ok, errs)
% Independent fits on the worker pool. The spectra are taken out of the set
% first, so each worker receives only its own spectrum; progress comes back
% through a data queue as each fit finishes, in whatever order they finish.
m = numel(order);
spectra = cell(1, m);
for j = 1:m, spectra{j} = S.get(order(j)); end
seedMode = "model";
if opts.Seed == "data", seedMode = "data"; end
fitOpts = {"Range", opts.Range, "Weights", opts.Weights, "Solver", opts.Solver, ...
    "Seed", seedMode, "MultiStart", opts.MultiStart, "Jitter", opts.Jitter, ...
    "Background", opts.Background, "Confidence", opts.Confidence, ...
    "MaxIterations", opts.MaxIterations, "Display", opts.Display};
q = [];
if ~isempty(opts.Progress)
    done = 0;
    % By name, like every parallel call (see raman.util.Perf): the compiled
    % program is built without that package and never comes here.
    q = feval("parallel.pool.DataQueue");
    q.afterEach(@tick);
end
R = cell(1, m); E = strings(1, m); good = false(1, m);
parfor j = 1:m
    try
        R{j} = raman.fit.fitSpectrum(spectra{j}, model, fitOpts{:});
        good(j) = true;
    catch ME
        E(j) = string(ME.message);
    end
    if ~isempty(q), q.send(spectra{j}.name); end
end
results(order) = R;
ok(order) = good;
errs(order(~good)) = E(~good);

    function tick(name)
        done = done + 1;
        try, opts.Progress(done, m, name); catch, end
    end
end
