function p = symbolsIn(expr)
%SYMBOLSIN  The free parameters of a formula, in the order they first appear.
%
%   p = raman.model.symbolsIn("A*exp(-x/tau) + c0")  ->  ["A" "tau" "c0"]
%
%   Every name in the expression is a parameter except x, the constants, and
%   anything that is being called as a function. This is what decides how many
%   values Defaults, Lower and Upper need, so the app's component dialog and
%   raman.model.fromExpression ask the same question of the same code and can
%   never disagree about it.
%
%   See also raman.model.fromExpression, raman.model.Component

arguments
    expr (1,1) string
end

p = string.empty(1,0);
expr = strtrim(expr);
if strlength(expr) == 0, return, end

% A name never starts right after a digit or a point: the e in 1e3 or 2.5e-1
% is part of the number, not a parameter.
tokens = string(regexp(expr, "(?<![\w.])[A-Za-z_]\w*", "match"));
if isempty(tokens), return, end

isCall = false(size(tokens));
for k = 1:numel(tokens)
    % The bracket has to follow the whole name: the 'a' in "gamma(x)" is a
    % parameter, not a call, and must not be dropped from the list.
    pat = "(?<![A-Za-z0-9_.])" + regexptranslate("escape", tokens(k)) + "\s*\(";
    isCall(k) = ~isempty(regexp(expr, pat, "once"));
end

p = unique(tokens(~isCall), "stable");
p = setdiff(p, ["x" "pi" "Inf" "inf" "NaN" "nan" "eps" "i" "j"], "stable");
end
