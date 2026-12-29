function R = fitSpectrum(s, model, opts)
%FITSPECTRUM  Fit a composite model to one spectrum.
%
%   R = raman.fit.fitSpectrum(S, M) fits raman.fit.Model M to raman.Spectrum S
%   and returns a raman.fit.Result.
%
%   R = raman.fit.fitSpectrum(S, ["lorentzian" "linear"]) builds the model on
%   the spot from component names.
%
%   Options
%     Range        [lo hi] window actually fitted (default: everything)
%     Weights      "none" | "poisson" | "inverse" | numeric vector
%                  "poisson" is 1/sqrt(max(y,1)), counting statistics, the
%                  right choice for CCD counts and the one that stops a strong
%                  peak from dominating a weak one.
%     Solver       "auto" | "lsqnonlin" | "lsqcurvefit" | "fminsearch"
%                  "auto" uses lsqnonlin when the Optimization Toolbox is
%                  present and falls back to a bounded fminsearch otherwise,
%                  so a fit still runs on a bare MATLAB.
%     Seed         "model" (default) | "data"; "data" re-seeds every term
%                  from its own Guess against the cropped data first.
%     MultiStart   n > 1 repeats the fit from jittered starts and keeps the
%                  best. The cheapest defence against a local minimum.
%     Jitter       relative scatter of those restarts (default 0.08)
%     Background   "free" (default) | "pos" | "le" | "lt" | "le0" | "lt0",
%                  "pos" keeps every background term (every term that is not
%                  a peak) at or above zero, each on its own. "le" holds the
%                  background at or below the data, y_bg <= y_raw, "lt"
%                  strictly below it (kept a hair under: 1e-6 of the data's
%                  span). "le0" and "lt0" do both: every term >= 0 and
%                  0 <= y_bg <= y_raw (or 0 < y_bg < y_raw). Applied as a
%                  penalty on the points where it is broken, so it works with
%                  every solver; it is zero once the condition holds, so R^2,
%                  the errors and the residual are those of the plain fit.
%     BackgroundSlack  how far (in y) the background may rise above the data
%                  before "le"/"lt"/"le0"/"lt0" count it as over (default 0).
%                  Give it the noise when the points fitted are themselves
%                  background, or the curve is held under the noise.
%     Monitor      a raman.fit.Monitor, or @(info) -> true to stop: called a
%                  few times a second with the time taken so far. Stopping
%                  ends the fit with the error "raman:fit:cancelled".
%     Confidence   for the reported interval (default 0.95)
%     MaxIterations, FunctionTolerance, StepTolerance, Display
%
%   SPEED.  Each term is evaluated on its own and its derivatives come from
%   the component's Jac when it has one (the Voigt, Lorentzian, Gaussian,
%   pseudo-Voigt and polynomials do), or from finite differences of that
%   term alone, never of the whole model, so the cost of a step grows
%   with the number of parameters, not with their square.
%
%   Example
%       M = raman.fit.Model();
%       M = M.add("lorentzian", Label="ph1", P0=[195 500 8]);
%       M = M.add("quadratic");
%       R = raman.fit.fitSpectrum(S.get(1), M, Range=[150 260], ...
%                                 Weights="poisson", MultiStart=5);
%       R.plot; R.paramTable
%
%   See also raman.fit.Model, raman.fit.Result, raman.fit.fitSet

arguments
    s
    model
    opts.Range      (1,2) double = [-Inf Inf]
    opts.Weights    = "none"
    opts.Solver     (1,1) string = "auto"
    opts.Seed       (1,1) string = "model"
    opts.MultiStart (1,1) double = 1
    opts.Jitter     (1,1) double = 0.08
    opts.Background (1,1) string {mustBeMember(opts.Background, ["free" "pos" "le" "lt" "le0" "lt0"])} = "free"
    opts.BackgroundSlack (1,1) double {mustBeNonnegative, mustBeFinite} = 0
    opts.Monitor    = []
    opts.Confidence (1,1) double = 0.95
    opts.MaxIterations (1,1) double = 600
    opts.MaxFunctionEvaluations (1,1) double = 2e5
    opts.FunctionTolerance (1,1) double = 1e-10
    opts.StepTolerance (1,1) double = 1e-10
    opts.Display    (1,1) string = "off"
end

t0 = tic;

% ---- data ---------------------------------------------------------------
if ~isa(s, "raman.Spectrum")
    s = raman.correct.asSpectrum(s, "spectrum");
end
if ~isa(model, "raman.fit.Model")
    model = raman.fit.Model(model);
end
if model.nTerms == 0
    error("raman:fit:emptyModel", ...
        "The model has no terms. Add at least one component, e.g. " + ...
        "M = M.add(""lorentzian"").");
end

keep = s.x >= opts.Range(1) & s.x <= opts.Range(2) & isfinite(s.y);
if nnz(keep) < 3
    error("raman:fit:emptyRange", ...
        "Range [%g %g] leaves %d usable points; the spectrum spans [%g %g].", ...
        opts.Range(1), opts.Range(2), nnz(keep), s.xRange(1), s.xRange(2));
end
x = s.x(keep);
y = s.y(keep);
n = numel(x);

w = resolveWeights(opts.Weights, y, keep);

if opts.Seed == "data"
    model = model.autoSeed(x, y);
end

% ---- reduce to the free parameters --------------------------------------
[q0, ql, qu, expand, root] = model.reduce();
nFree = numel(q0);
if nFree == 0
    error("raman:fit:nothingToFit", ...
        "Every parameter in this model is fixed or tied to a fixed one.");
end
if nFree >= n
    error("raman:fit:underdetermined", ...
        "%d free parameters against %d data points. Narrow the model or " + ...
        "widen the range.", nFree, n);
end

% Evaluated once through the model itself, which checks every component and
% names the one that fails; after that the terms are called directly.
model.evalTerms(model.start(), x);

% Which free parameter each full parameter follows (0: fixed).
nP = model.nParams;
slot = zeros(1, nP);
freeRoots = uniqueFreeRoots(model);
slot(freeRoots) = 1:nFree;
sFull = slot(root);
free = sFull > 0;

% ---- the problem the solver sees ---------------------------------------
% The background condition, if asked for: what the solver minimises is the
% residual plus a stiff penalty on every point where the background breaks
% it. The plain residual is kept apart, for the errors and the goodness of fit.
isBg = ~model.kindMask("peak");
rule = opts.Background;
useBg = rule ~= "free" && any(isBg);
% TOL is how close counts as "on" a limit when counting breaches.
tol = 1e-6 * max(max(y) - min(y), eps);
margin = 0;
if startsWith(rule, "lt"), margin = 2 * tol; end
pen = struct('on', useBg, ...
    'upper', useBg && ismember(rule, ["le" "lt" "le0" "lt0"]), ...
    'floorAt', -Inf, ...
    'each', useBg && ismember(rule, ["pos" "le0" "lt0"]), ...
    'margin', margin, 'tol', tol, 'isBg', isBg, ...
    'wPen', 1e3 * max(w, eps));
if useBg && endsWith(rule, "0"), pen.floorAt = margin; end
% Slack lets the background reach that far above the data before the
% "<= data" rule bites: on noisy points that are themselves background, a
% curve held under every point is held under the noise, not on the data.
pen.margin = margin - opts.BackgroundSlack;

mon = opts.Monitor;
if ~isempty(mon) && ~isa(mon, "raman.fit.Monitor")
    mon = raman.fit.Monitor(mon);
end

C = compileProblem(model, x, y, w, expand, sFull, nFree, pen, mon);
plain = C; plain.pen.on = false; plain.mon = [];
solveResid = @(q) objective(q, C, 1);

% ---- solve --------------------------------------------------------------
solver = chooseSolver(opts.Solver);

starts = q0;
if opts.MultiStart > 1
    starts = jitterStarts(q0, ql, qu, opts.MultiStart, opts.Jitter);
end

best = struct('cost', Inf, 'q', q0, 'flag', NaN, 'msg', "");
lastErr = [];
nS = size(starts,1);
if nS > 1 && raman.util.Perf.useWorkers(nS, 8) && isempty(mon)
    % The restarts do not depend on each other: on the pool they run side
    % by side, and the cheapest is kept exactly as it would be in turn.
    tries = cell(1, nS);
    parfor k = 1:nS
        try
            [qk, fk, mk] = runSolver(solver, solveResid, starts(k,:), ql, qu, opts);
            tries{k} = struct('cost', sum(solveResid(qk).^2), 'q', qk, ...
                'flag', fk, 'msg', mk, 'err', []);
        catch ME
            tries{k} = struct('cost', Inf, 'q', [], 'flag', NaN, 'msg', "", ...
                'err', ME);
        end
    end
    for k = 1:nS
        t = tries{k};
        if ~isempty(t.err), lastErr = t.err; continue, end
        if t.cost < best.cost, best = rmfield(t, "err"); end
    end
else
    % Restarts look for a better minimum. Once two different starts have
    % come down to the same best one, the rest almost never find another,
    % so the search stops there: the same answer for a fraction of the time.
    hits = 0;
    for k = 1:nS
        if ~isempty(mon)
            if nS > 1, mon.Stage = sprintf("start %d of %d", k, nS); end
        end
        try
            [q, flag, msg] = runSolver(solver, solveResid, starts(k,:), ql, qu, opts);
        catch ME
            if ME.identifier == "raman:fit:cancelled", rethrow(ME); end
            lastErr = ME;
            continue
        end
        c = sum(solveResid(q).^2);
        same = isfinite(best.cost) && abs(c - best.cost) <= 1e-7 * max(best.cost, eps);
        if c < best.cost && ~same
            best = struct('cost', c, 'q', q, 'flag', flag, 'msg', msg);
            hits = 1;
        elseif same
            hits = hits + 1;
            if c < best.cost
                best = struct('cost', c, 'q', q, 'flag', flag, 'msg', msg);
            end
        end
        if hits >= 2 && k >= 3, break, end
    end
end
if ~isfinite(best.cost)
    if ~isempty(lastErr), rethrow(lastErr); end
    error("raman:fit:failed", "The fit produced no finite solution.");
end

q = best.q;
% A penalty is soft: the solver can leave a point a hair over the data when
% that buys a better fit everywhere else. Stiffen it and carry on from where
% it stopped until nothing is outside, or it stops mattering.
if useBg
    stiff = 1;
    for round = 1:4
        if breaches(C, q) == 0, break, end
        stiff = stiff * 10;
        if ~isempty(mon), mon.Stage = "holding the background"; end
        try
            [q2, flag2, msg2] = runSolver(solver, @(v) objective(v, C, stiff), ...
                q, ql, qu, opts);
        catch ME
            if ME.identifier == "raman:fit:cancelled", rethrow(ME); end
            break
        end
        q = q2; best.flag = flag2; best.msg = msg2;
    end
end
p = expand(q);
fitted = model.setValues(p);

% ---- curves and residuals -----------------------------------------------
Yt   = evalTermsFast(C.E, p, x);
yFit = sum(Yt, 2);
res  = y - yFit;

% ---- errors -------------------------------------------------------------
% The Jacobian of the plain weighted residual, without the penalty rows.
[~, J] = objective(q, plain, 1);
dof  = max(n - nFree, 1);
s2   = sum((w .* res).^2) / dof;
seQ  = nan(1, nFree);
covQ = [];
warnState = warning("off", "MATLAB:singularMatrix");
warning("off", "MATLAB:nearlySingularMatrix");
try
    JtJ = full(J' * J);
    if rcond(JtJ) > eps
        covQ = inv(JtJ) * s2;
    else
        covQ = pinv(JtJ) * s2;
    end
    d = diag(covQ);
    d(d < 0) = NaN;
    seQ = sqrt(d)';
catch
    % leave the errors as NaN rather than invent them
end
warning(warnState);

atBoundQ = boundFlags(q, ql, qu);
seQ(atBoundQ) = NaN;

% Spread the free-parameter errors back over the full vector: a tied
% parameter inherits the error of the parameter it follows.
se = zeros(1, nP);
atBound = false(1, nP);
se(free) = seQ(sFull(free));
se(~free) = 0;
atBound(free) = atBoundQ(sFull(free));

% The full covariance matrix, tied parameters and all. Fixed parameters get
% zero rows and columns; a tied parameter shares its root's row exactly, which
% is right; it is the same number, perfectly correlated with itself. This is
% what lets Result.propagate put an honest error on a derived quantity like a
% Voigt FWHM, where adding the parameter errors in quadrature would ignore the
% (usually strong) correlation between wG and wL.
Cov = zeros(nP, nP);
if ~isempty(covQ)
    G = zeros(nP, nFree);
    idx = find(free);
    for i = reshape(idx, 1, [])
        G(i, sFull(i)) = 1;
    end
    Cov = G * covQ * G';
end

tcrit = tMultiplier(opts.Confidence, dof);
ci = [p' - tcrit*se', p' + tcrit*se'];
ci(isnan(se), :) = NaN;

% ---- goodness of fit ----------------------------------------------------
SSE = sum(res.^2);
SST = sum((y - mean(y)).^2);
gof = struct();
gof.SSE     = SSE;
gof.R2      = 1 - SSE / max(SST, eps);
gof.adjR2   = 1 - (1 - gof.R2) * (n - 1) / max(n - nFree - 1, 1);
gof.RMSE    = sqrt(SSE / dof);
% chi2red, AIC and BIC use the weighted residuals, the quantity the fit
% minimised, so a weighted fit is ranked by the same rule it was fitted by.
% With no weighting (w = 1) WSSE equals SSE and nothing changes. R2 and RMSE
% stay unweighted, in the data's own units.
WSSE = sum((w .* res).^2);
gof.chi2red = WSSE / dof;
gof.AIC     = n * log(WSSE / n) + 2 * nFree;
gof.BIC     = n * log(WSSE / n) + nFree * log(n);
gof.nFree   = nFree;
gof.dof     = dof;
gof.nPoints = n;
% How many points still break the background condition (0 when it held):
% above the data, below the floor, or a background term below zero.
gof.BgAbove = NaN;
if useBg
    gof.BgAbove = breaches(C, q);
end

% ---- assemble -----------------------------------------------------------
R = raman.fit.Result();
R.Model = fitted;
R.Name = s.name; R.Source = s.source; R.Meta = s.meta;
R.x = x; R.y = y; R.yFit = yFit; R.Terms = Yt; R.Residual = res; R.Weights = w;
R.P = p; R.SE = se; R.CI = ci; R.AtBound = atBound; R.Free = free;
R.Cov = Cov;
R.GOF = gof;
R.XName = sprintf("Raman shift (%s)", s.xUnit);
R.YName = raman.figures.yLabel(s.yUnit);
R.Range = [min(x) max(x)];
R.Solver = solver;
R.ExitFlag = best.flag;
R.Message = string(best.msg);
if useBg
    conds = struct('pos', "every background term >= 0", ...
        'le', "y_bg <= y_raw", 'lt', "y_bg < y_raw", ...
        'le0', "0 <= y_bg <= y_raw, every term >= 0", ...
        'lt0', "0 < y_bg < y_raw, every term >= 0");
    R.Message = R.Message + sprintf(" [background held to %s; %d point(s) outside]", ...
        conds.(char(rule)), gof.BgAbove);
end
R.Converged = best.flag > 0;
R.Elapsed = toc(t0);
R.Confidence = opts.Confidence;
end

% =========================================================================
%  The problem, compiled once: every term's function, derivative and place
%  in the parameter vector, so a step costs nothing but arithmetic.
% =========================================================================
function C = compileProblem(model, x, y, w, expand, sFull, nFree, pen, mon)
nT = model.nTerms;
E = struct('fcn', {cell(1, nT)}, 'jac', {cell(1, nT)}, 'idx', {cell(1, nT)});
i = 0;
for k = 1:nT
    c = model.Terms(k).Comp;
    m = numel(model.Terms(k).P0);
    E.fcn{k} = c.Fcn;
    E.jac{k} = jacobianOf(c);
    E.idx{k} = i + (1:m);
    i = i + m;
end
nP = i;
live = sFull > 0;
liveIdx = find(live);
% Free parameter s collects the columns of every parameter that follows it.
Gs = sparse(1:numel(liveIdx), sFull(liveIdx), 1, numel(liveIdx), nFree);
bgParam = false(1, nP);
for k = find(pen.isBg)
    bgParam(E.idx{k}) = true;
end
C = struct('E', E, 'x', x, 'y', y, 'w', w, 'expand', expand, ...
    'live', live, 'liveIdx', liveIdx, 'Gs', Gs, 'nFree', nFree, ...
    'ub', model.upper(), 'bgParam', bgParam, 'pen', pen, 'mon', mon);
end

function J = jacobianOf(c)
%JACOBIANOF  A component's own derivative function, if it has one. A model
%   saved before derivatives existed still gets them for the built-ins.
J = [];
try
    if ~isempty(c.Jac)
        J = c.Jac;
    elseif c.Source == "builtin"
        b = raman.model.get(c.Name);
        if ~isempty(b.Jac) && isequal(b.paramNames, c.paramNames), J = b.Jac; end
    end
catch
    J = [];
end
end

function Yt = evalTermsFast(E, p, x)
nT = numel(E.fcn);
Yt = zeros(numel(x), nT);
for k = 1:nT
    Yt(:,k) = reshape(E.fcn{k}(p(E.idx{k}), x), [], 1);
end
end

function Jp = termJacobian(C, p, Yt)
%TERMJACOBIAN  d(term)/dp for every parameter that moves. Each term is
%   differentiated on its own, analytically when it can be, otherwise by a
%   forward difference of that term alone.
E = C.E; x = C.x;
Jp = zeros(numel(x), numel(p));
for k = 1:numel(E.fcn)
    ii = E.idx{k};
    lv = C.live(ii);
    if ~any(lv), continue, end
    pk = p(ii);
    if ~isempty(E.jac{k})
        try
            Jk = E.jac{k}(pk, x);
            if isequal(size(Jk), [numel(x) numel(ii)]) && all(isfinite(Jk), "all")
                Jp(:, ii) = Jk;
                continue
            end
        catch
            % fall through to the finite differences
        end
    end
    for a = find(lv)
        j = ii(a);
        h = sqrt(eps) * max(abs(pk(a)), 1);
        if pk(a) + h > C.ub(j), h = -h; end
        v = pk; v(a) = v(a) + h;
        Jp(:, j) = (reshape(E.fcn{k}(v, x), [], 1) - Yt(:,k)) / h;
    end
end
end

function [r, J] = objective(q, C, stiff)
%OBJECTIVE  The weighted residual, then the penalty rows of the background
%   condition, and their Jacobian with respect to the free parameters.
p = C.expand(q);
Yt = evalTermsFast(C.E, p, C.x);
r = C.w .* (sum(Yt, 2) - C.y);
P = C.pen;
if P.on
    wp = stiff * P.wPen;
    b = sum(Yt(:, P.isBg), 2);
    rows = {r};
    if P.upper, rows{end+1} = wp .* max(0, b - (C.y - P.margin)); end
    if isfinite(P.floorAt), rows{end+1} = wp .* max(0, P.floorAt - b); end
    if P.each
        for k = find(P.isBg), rows{end+1} = wp .* max(0, -Yt(:,k)); end %#ok<AGROW>
    end
    r = vertcat(rows{:});
end
if ~isempty(C.mon), C.mon.poll(sum(r.^2)); end
if nargout < 2, return, end

Jp = termJacobian(C, p, Yt);
toQ = @(M) full(M(:, C.liveIdx) * C.Gs);
J = C.w .* toQ(Jp);
if P.on
    JpB = Jp; JpB(:, ~C.bgParam) = 0;
    JqB = toQ(JpB);
    Js = {J};
    if P.upper
        Js{end+1} = (wp .* (b - (C.y - P.margin) > 0)) .* JqB;
    end
    if isfinite(P.floorAt)
        Js{end+1} = -(wp .* (P.floorAt - b > 0)) .* JqB;
    end
    if P.each
        for k = find(P.isBg)
            Jk = zeros(size(Jp));
            Jk(:, C.E.idx{k}) = Jp(:, C.E.idx{k});
            Js{end+1} = -(wp .* (Yt(:,k) < 0)) .* toQ(Jk); %#ok<AGROW>
        end
    end
    J = vertcat(Js{:});
end
end

function nb = breaches(C, q)
%BREACHES  How many points break the background condition: above the data,
%   below the floor, or a background term below zero. A point counts only
%   when it is past its limit by more than TOL, so the solver landing exactly
%   on a limit is not reported as a breach.
P = C.pen;
Yt = evalTermsFast(C.E, C.expand(q), C.x);
b = sum(Yt(:, P.isBg), 2);
bad = false(size(b));
if P.upper, bad = bad | b > C.y - P.margin + P.tol; end
if isfinite(P.floorAt), bad = bad | b < P.floorAt - P.tol; end
if P.each, bad = bad | any(Yt(:, P.isBg) < -P.tol, 2); end
nb = nnz(bad);
end

% -------------------------------------------------------------------------
function w = resolveWeights(spec, y, keep)
if isnumeric(spec)
    v = spec(:);
    if numel(v) == numel(keep)
        v = v(keep);
    elseif numel(v) ~= numel(y)
        error("raman:fit:badWeights", ...
            "A numeric Weights vector must have one entry per point " + ...
            "(%d in range, %d in the spectrum); got %d.", ...
            numel(y), numel(keep), numel(v));
    end
    if any(v < 0) || ~all(isfinite(v))
        error("raman:fit:badWeights", "Weights must be finite and non-negative.");
    end
    w = v;
    return
end
switch lower(string(spec))
    case "none",    w = ones(size(y));
    case "poisson", w = 1 ./ sqrt(max(y, 1));
    case "inverse", w = 1 ./ max(abs(y), eps);
    otherwise
        error("raman:fit:badWeights", ...
            "Weights must be ""none"", ""poisson"", ""inverse"" or a vector; " + ...
            "got ""%s"".", spec);
end
end

% -------------------------------------------------------------------------
function solver = chooseSolver(want)
hasOpt = exist("lsqnonlin", "file") == 2 || exist("lsqnonlin", "builtin") == 5;
switch lower(want)
    case "auto"
        if hasOpt, solver = "lsqnonlin"; else, solver = "fminsearch"; end
    case {"lsqnonlin", "lsqcurvefit"}
        if ~hasOpt
            error("raman:fit:noOptimToolbox", ...
                "%s needs the Optimization Toolbox, which is not installed. " + ...
                "Use Solver=""fminsearch"" (bounded, slower, no Jacobian) or " + ...
                "Solver=""auto"".", want);
        end
        solver = "lsqnonlin";   % lsqcurvefit is the same algorithm on this residual
    case "fminsearch"
        solver = "fminsearch";
    otherwise
        error("raman:fit:badSolver", ...
            "Solver must be ""auto"", ""lsqnonlin"", ""lsqcurvefit"" or " + ...
            """fminsearch""; got ""%s"".", want);
end
end

% -------------------------------------------------------------------------
function [q, flag, msg] = runSolver(solver, resid, q0, ql, qu, opts)
if solver == "lsqnonlin"
    o = solverOptions(opts);
    [q, ~, ~, flag, out] = lsqnonlin(resid, q0, ql, qu, o);
    msg = string(out.message);
    q = reshape(q, 1, []);
else
    [q, flag, msg] = fminsearchBounded(@(v) sum(resid(v).^2), q0, ql, qu, opts);
end
end

% -------------------------------------------------------------------------
function [q, flag, msg] = fminsearchBounded(cost, q0, ql, qu, opts)
%FMINSEARCHBOUNDED  Nelder-Mead with the bounds folded into a transform.
%   The usual sin/sqrt change of variables (as in fminsearchbnd), so the
%   suite still fits without the Optimization Toolbox. Slower and with no
%   Jacobian, so errors come from a finite-difference one afterwards.
z0 = toFree(q0, ql, qu);
o = optimset(Display=char(opts.Display), ...
    MaxIter=opts.MaxIterations*20, ...
    MaxFunEvals=opts.MaxFunctionEvaluations, ...
    TolFun=opts.FunctionTolerance, TolX=opts.StepTolerance);
[z, ~, flag, out] = fminsearch(@(v) cost(toBounded(v, ql, qu)), z0, o);
q = toBounded(z, ql, qu);
msg = string(out.message);
end

function z = toFree(q, ql, qu)
z = q;
for i = 1:numel(q)
    lo = ql(i); hi = qu(i);
    if isfinite(lo) && isfinite(hi)
        t = 2*(q(i) - lo)/max(hi - lo, eps) - 1;
        z(i) = asin(max(-1, min(1, t)));
    elseif isfinite(lo)
        z(i) = sqrt(max(q(i) - lo, 0));
    elseif isfinite(hi)
        z(i) = sqrt(max(hi - q(i), 0));
    end
end
end

function q = toBounded(z, ql, qu)
q = z;
for i = 1:numel(z)
    lo = ql(i); hi = qu(i);
    if isfinite(lo) && isfinite(hi)
        q(i) = lo + (hi - lo) * (sin(z(i)) + 1) / 2;
    elseif isfinite(lo)
        q(i) = lo + z(i)^2;
    elseif isfinite(hi)
        q(i) = hi - z(i)^2;
    end
end
end

% -------------------------------------------------------------------------
function S = jitterStarts(q0, ql, qu, n, rel)
S = zeros(n, numel(q0));
S(1,:) = q0;
scale = abs(q0);
scale(scale == 0) = 1;
span = qu - ql;
finite = isfinite(span);
scale(finite) = min(scale(finite), span(finite));
rng0 = rng; rng(0, "twister");            % repeatable restarts
for k = 2:n
    S(k,:) = min(max(q0 + rel * scale .* randn(1, numel(q0)), ql), qu);
end
rng(rng0);
end

% -------------------------------------------------------------------------
function b = boundFlags(q, ql, qu)
tol = 1e-6;
b = false(1, numel(q));
for i = 1:numel(q)
    sc = max(1, abs(q(i)));
    if isfinite(ql(i)) && abs(q(i) - ql(i)) <= tol * sc, b(i) = true; end
    if isfinite(qu(i)) && abs(q(i) - qu(i)) <= tol * sc, b(i) = true; end
end
end

% -------------------------------------------------------------------------
function r = uniqueFreeRoots(model)
n = model.nParams;
[~, ~, ~, ~, root] = model.reduce();
fx = model.fixed();
fx = fx(root);
r = find((root == (1:n)) & ~fx);
end

% -------------------------------------------------------------------------
function t = tMultiplier(conf, dof)
%TMULTIPLIER  Student-t quantile, with a normal fallback when Statistics
%   is not installed. The difference matters only for very short fits.
if exist("tinv", "file") == 2
    t = tinv(1 - (1 - conf)/2, dof);
    return
end
if abs(conf - 0.95) < 1e-9
    t = 1.959964;
elseif abs(conf - 0.68) < 0.01
    t = 1.0;
elseif abs(conf - 0.99) < 1e-9
    t = 2.575829;
else
    t = sqrt(2) * erfinv(conf);
end
if dof < 30, t = t * (1 + 1.5/dof); end   % crude small-sample widening
end

% -------------------------------------------------------------------------
function o = solverOptions(opts)
%SOLVEROPTIONS  The lsqnonlin options, built once and reused.
%   optimoptions is slow (most of a second the first time, tens of ms after),
%   and a batch fit asks for the same options hundreds of times, so they are
%   kept by their settings and only built when the settings change. The
%   residual function returns its own Jacobian, so lsqnonlin is told so.
persistent CACHE
if isempty(CACHE), CACHE = containers.Map(); end
key = sprintf("%s|%g|%g|%g|%g|J", opts.Display, opts.MaxIterations, ...
    opts.MaxFunctionEvaluations, opts.FunctionTolerance, opts.StepTolerance);
if isKey(CACHE, key)
    o = CACHE(key);
    return
end
o = optimoptions("lsqnonlin", ...
    Display = char(opts.Display), ...
    MaxIterations = opts.MaxIterations, ...
    MaxFunctionEvaluations = opts.MaxFunctionEvaluations, ...
    FunctionTolerance = opts.FunctionTolerance, ...
    StepTolerance = opts.StepTolerance, ...
    SpecifyObjectiveGradient = true);
CACHE(key) = o;
end
