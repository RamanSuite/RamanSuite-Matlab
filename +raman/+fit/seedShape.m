function M = seedShape(M, label, x, y)
%SEEDSHAPE  Start one term where it fits the data best, by a coarse search.
%
%   M = raman.fit.seedShape(M, label, x, y)
%
%   For a term whose component has no Guess of its own: a plateau, a
%   power law, a Drude tail, the defaults can sit far from the data, and a
%   fit from there may settle somewhere poor. This tries the term's free
%   nonlinear parameters (positions, widths, exponents) over a grid inside
%   their bounds; for each, the parameters the term is linear in (its
%   amplitude, an offset) are solved by least squares; the start kept is the
%   one that fits y minus the other terms (at their start values) best. A
%   start that does no better than the term's present one is not taken.
%
%   The bounds should be finite first (raman.fit.autoBounds); a parameter
%   with an infinite bound is left where it is. Fixed and tied parameters
%   are not moved.
%
%   See also raman.fit.autoBounds, raman.fit.Model

x = x(:); y = y(:);
t = find(M.labels == string(label), 1);
if isempty(t) || numel(x) < 3, return, end
T = M.Terms(t);
c = T.Comp;
p = T.P0(:)';
lb = T.Lower(:)'; ub = T.Upper(:)';
np = numel(p);
movable = ~T.Fixed(:)' & strlength(T.Tie(:)') == 0;

% What this term has to account for: the data less every other term.
others = M.eval(M.start(), x) - safeEval(c, p, x);
target = y - others;

% Which parameters the term is linear in, and which are searched.
lin = false(1, np);
for a = 1:np, lin(a) = movable(a) && isLinear(c, p, a, x); end
srch = find(movable & ~lin & isfinite(lb) & isfinite(ub) & ub > lb);
linIdx = find(lin);
if isempty(linIdx) && isempty(srch), return, end

% The grid: seven values in each searched parameter's range (log-spaced
% for a positive range spanning decades), plus the value it has now.
vals = cell(1, numel(srch));
for k = 1:numel(srch)
    a = srch(k);
    if lb(a) > 0 && ub(a) / lb(a) > 30
        v = logspace(log10(lb(a)), log10(ub(a)), 9); v = v(2:end-1);
    else
        v = linspace(lb(a), ub(a), 9); v = v(2:end-1);
    end
    vals{k} = unique([v p(a)]);
end
n = cellfun(@numel, vals);
total = prod(n);
cap = 800;
if total > cap
    rs = RandStream("mt19937ar", Seed=1);
    pick = randi(rs, total, cap, 1);
else
    pick = (1:total)';
end

best = p;
bestSSE = sum((target - safeEval(c, p, x)).^2);
for i = reshape(pick, 1, [])
    q = p;
    if ~isempty(srch)
        sub = cell(1, numel(srch));
        [sub{:}] = ind2sub([n 1], i);
        for k = 1:numel(srch), q(srch(k)) = vals{k}(sub{k}); end
    end
    [q, sse] = solveLinear(c, q, linIdx, lb, ub, x, target);
    if sse < bestSSE
        bestSSE = sse; best = q;
    end
end
if ~isequal(best, p)
    for a = 1:np
        if movable(a) && best(a) ~= p(a)
            M = M.setParam(M.labels(t) + "." + string(c.paramNames(a)), Value=best(a));
        end
    end
end
end

% ------------------------------------------------------------------------
function [q, sse] = solveLinear(c, q, linIdx, lb, ub, x, target)
% The linear parameters by least squares, held inside their bounds.
sse = Inf;
f0 = safeEval(c, q, x);
if ~all(isfinite(f0)), return, end
if ~isempty(linIdx)
    G = zeros(numel(x), numel(linIdx));
    base = q; base(linIdx) = 0;
    g0 = safeEval(c, base, x);
    for k = 1:numel(linIdx)
        e = base; e(linIdx(k)) = 1;
        G(:, k) = safeEval(c, e, x) - g0;
    end
    if all(isfinite(G(:))) && all(isfinite(g0))
        coef = lsqminnorm(G, target - g0);
        coef = min(max(coef(:)', lb(linIdx)), ub(linIdx));
        q(linIdx) = coef;
        f0 = safeEval(c, q, x);
    end
end
if all(isfinite(f0))
    sse = sum((target - f0).^2);
end
end

function tf = isLinear(c, p, a, x)
% Affine in parameter A, and it changes the curve at all.
h = max(abs(p(a)), 1);
q = p;
q(a) = p(a) - h; f0 = safeEval(c, q, x);
q(a) = p(a);     f1 = safeEval(c, q, x);
q(a) = p(a) + h; f2 = safeEval(c, q, x);
q(a) = p(a) + 3*h; f3 = safeEval(c, q, x);
F = [f0; f1; f2; f3];
if ~all(isfinite(F)), tf = false; return, end
sc = max([abs(F); eps]);
tf = max(abs(f2 - f0)) > 1e-9 * sc && ...
    max(abs(f2 - 2*f1 + f0)) <= 1e-8 * sc && ...
    max(abs((f3 - f2)/2 - (f2 - f0)/2)) <= 1e-8 * sc;
end

function f = safeEval(c, p, x)
try
    f = c.eval(p, x);
    f = f(:);
catch
    f = nan(size(x));
end
end
