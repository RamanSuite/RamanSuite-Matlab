function k = selectSpectra(S, sel, var)
%SELECTSPECTRA  Turn a Select option into spectrum indices.
%
%   Accepts [] (everything), indices, a logical mask, or values of VAR, so a
%   recipe can be asked for "the 11, 25 and 100 K spectra" without the caller
%   first having to look up where they are in the set.
%
%   See also raman.figures.waterfall, raman.figures.overlay

arguments
    S
    sel = []
    var (1,1) string = ""
end

n = S.nSpectra;
if isempty(sel)
    k = 1:n;
    return
end
if islogical(sel)
    k = find(sel(:)');
    return
end
sel = sel(:)';

% Plain indices when they all land inside the set and no variable was named.
looksLikeIndex = all(sel == round(sel)) && all(sel >= 1) && all(sel <= n);
if strlength(var) == 0 || ~ismember(var, S.vars)
    if ~looksLikeIndex
        error("raman:figures:badSelect", ...
            "Select values %s are not valid indices (1..%d) and no numeric " + ...
            "variable was given to match them against.", mat2str(sel), n);
    end
    k = sel;
    return
end

% Otherwise match against the variable, nearest value wins.
v = S.meta.(var);
if ~isnumeric(v)
    k = find(ismember(string(v), string(sel)))';
    return
end
k = zeros(1, numel(sel));
for i = 1:numel(sel)
    [d, j] = min(abs(v - sel(i)));
    k(i) = j;
    if d > 0.02 * max(abs(sel(i)), 1)
        warning("raman:figures:nearestMatch", ...
            "No spectrum at %s = %g; using the nearest, %g.", ...
            var, sel(i), v(j));
    end
end
k = unique(k, "stable");
end
