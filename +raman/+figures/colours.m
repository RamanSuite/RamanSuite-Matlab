function C = colours(name, n)
%COLOURS  A colour map of N rows, falling back when a map is unavailable.
%
%   Keeps the recipes from failing on a MATLAB without a particular colormap,
%   and guarantees at least two rows so indexing never surprises.
%
%   See also raman.figures.waterfall

arguments
    name (1,1) string = "turbo"
    n (1,1) double = 8
end

n = max(round(n), 1);
try
    C = feval(char(name), max(n, 2));
catch
    C = parula(max(n, 2));
end
C = C(1:max(n,1), :);
end
