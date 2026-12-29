function v = defaultVar(S)
%DEFAULTVAR  The variable a set is most likely a series in.
%
%   Prefers the physical variables in the order a Raman experiment usually
%   sweeps them, then falls back to any numeric column that actually varies.
%
%   See also raman.figures.waterfall

v = "";
if isa(S, "raman.SpectrumSet")
    if isempty(S.meta), return, end
    T = S.meta;
elseif istable(S)
    T = S;
else
    return
end
names = string(T.Properties.VariableNames);
for cand = ["Temperature" "Position" "Time" "Pressure" "Field" "Z"]
    if ismember(cand, names) && isnumeric(T.(cand)) && ...
            numel(unique(T.(cand)(isfinite(T.(cand))))) > 1
        v = cand; return
    end
end
for c = names
    if c == "Index", continue, end
    col = T.(c);
    if isnumeric(col) && numel(unique(col(isfinite(col)))) > 1
        v = c; return
    end
end
end
