function c = fromExpression(kind, name, expr, opts)
%FROMEXPRESSION  Build a model component from a formula typed as text.
%
%   This is the no-coding route to your own background, peak or continuum, and
%   the one the app's "Custom component" dialog uses. Write the formula in terms
%   of x; every other symbol becomes a fitted parameter, in the order it first
%   appears in the expression.
%
%   c = raman.model.fromExpression(KIND, NAME, EXPR) with KIND one of
%   "peak", "background", "continuum".
%
%   Name-value options:
%       Params       explicit parameter order, if you do not want first-appearance
%       Defaults     starting values      (default 1 for each)
%       Lower/Upper  bounds               (default -Inf / +Inf)
%       Unit, Description, Fixed          passed through to raman.model.params
%       Register     true to add it to the session library immediately
%
%   Example
%       c = raman.model.fromExpression("background", "expTail", ...
%               "A*exp(-x/tau) + c0", ...
%               Defaults=[500 150 20], Lower=[0 1 0], Upper=[1e5 1e4 1e4]);
%       c.preview(linspace(0,800,500)');
%
%   The expression is vectorised automatically, so you may write * / ^ and they
%   are converted to .* ./ .^, writing them element-wise yourself is fine too.
%
%   Only mathematical syntax is accepted. Statement separators and assignment
%   are rejected, so a formula typed into the UI cannot run arbitrary code.
%
%   See also raman.model.Component, raman.model.params, raman.model.register

arguments
    kind (1,1) string
    name (1,1) string
    expr (1,1) string
    opts.Params      (1,:) string  = string.empty(1,0)
    opts.Defaults    (1,:) double  = []
    opts.Lower       (1,:) double  = []
    opts.Upper       (1,:) double  = []
    opts.Unit        (1,:) string  = string.empty(1,0)
    opts.Description (1,:) string  = string.empty(1,0)
    opts.Fixed       (1,:) logical = logical.empty(1,0)
    opts.Label       (1,1) string  = ""
    opts.Register    (1,1) logical = false
end

expr = strtrim(expr);
if strlength(expr) == 0
    error("raman:model:emptyExpression", "The expression is empty.");
end

% --- Reject anything that is not a single mathematical expression ----------
% A formula box in a GUI must not become an eval() console.
if contains(expr, [";" "=" "@" "!" "`"])
    error("raman:model:unsafeExpression", ...
        "The expression may only be a single formula: no ';', '=', '@' or shell " + ...
        "characters. Received: %s", expr);
end

% --- Find symbols -----------------------------------------------------------
% Everything that is not x, a constant, or a function being called.
symbols = raman.model.symbolsIn(expr);

if isempty(opts.Params)
    pnames = symbols;
else
    pnames = opts.Params;
    unknown = setdiff(symbols, pnames);
    if ~isempty(unknown)
        error("raman:model:unknownSymbol", ...
            "The expression uses '%s', which is not in the declared parameter " + ...
            "list (%s) and is not a known function or 'x'.", ...
            strjoin(unknown, "', '"), strjoin(pnames, ", "));
    end
end

if isempty(pnames)
    error("raman:model:noParameters", ...
        "The expression '%s' has no free parameters: it depends only on x, " + ...
        "so there is nothing to fit.", expr);
end

n = numel(pnames);
defaults = fillOr(opts.Defaults, ones(1,n),   n, "Defaults");
lower    = fillOr(opts.Lower,    -inf(1,n),   n, "Lower");
upper    = fillOr(opts.Upper,     inf(1,n),   n, "Upper");
unitv    = fillOrStr(opts.Unit,        n);
descv    = fillOrStr(opts.Description, n);
fixedv   = opts.Fixed; if isempty(fixedv), fixedv = false(1,n); end

% Defaults of 1 can sit outside user-supplied bounds; nudge them inside rather
% than failing, since the bounds are the deliberate statement of intent.
if isempty(opts.Defaults)
    defaults = min(max(defaults, lower), upper);
    defaults(~isfinite(defaults)) = 1;
end

% --- Build the function ------------------------------------------------------
body = vectorise(expr);
for k = 1:n
    % Whole-word replace of each parameter name by its slot in p.
    body = regexprep(body, "(?<![\w.])" + pnames(k) + "(?![\w])", ...
        sprintf("p(%d)", k));
end

try
    fcn = str2func("@(p,x) " + body);
catch ME
    error("raman:model:parseFailed", ...
        "Could not parse the expression '%s': %s", expr, ME.message);
end

% Smoke-test it before handing it to the fitter.
try
    probe = fcn(defaults, linspace(1, 100, 7)');
catch ME
    error("raman:model:evalFailed", ...
        "The expression '%s' does not evaluate: %s", expr, ME.message);
end
if numel(probe) ~= 7
    error("raman:model:notVectorised", ...
        "The expression '%s' returned %d values for 7 x points; it must be " + ...
        "elementwise in x.", expr, numel(probe));
end

label = opts.Label;
if strlength(label) == 0, label = expr; end

c = raman.model.Component( ...
    Name        = name, ...
    Kind        = kind, ...
    Fcn         = fcn, ...
    Params      = raman.model.params(pnames, defaults, lower, upper, ...
                     Fixed=fixedv, Unit=unitv, Description=descv), ...
    Description = label, ...
    Source      = "expression");

if opts.Register
    raman.model.register(c);
end
end

% ---------------------------------------------------------------------------
function s = vectorise(s)
% Turn * / ^ into their elementwise forms, leaving existing .* ./ .^ alone.
s = regexprep(s, "(?<!\.)\*", ".*");
s = regexprep(s, "(?<!\.)/",  "./");
s = regexprep(s, "(?<!\.)\^", ".^");
end

function v = fillOr(v, dflt, n, what)
if isempty(v), v = dflt; return, end
if numel(v) == 1, v = repmat(v, 1, n); return, end
if numel(v) ~= n
    error("raman:model:sizeMismatch", ...
        "%s has %d entries but the expression has %d parameter(s). Give one " + ...
        "value per parameter, one value for all of them, or none at all.", ...
        what, numel(v), n);
end
end

function v = fillOrStr(v, n)
if isempty(v), v = strings(1,n); return, end
if numel(v) == 1, v = repmat(v, 1, n); return, end
v = reshape(v, 1, []);
end
