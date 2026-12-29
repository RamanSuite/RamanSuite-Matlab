function D = traceTable(X, Y, labels, vals, varName, offsets)
%TRACETABLE  The numbers behind a multi-trace figure, in long form.
%
%   One row per plotted point: which trace, its variable value, x, the plotted
%   y (offset included) and the underlying y. Long rather than wide because
%   the traces may sit on different grids, and because it reads straight into
%   any plotting program without a key.
%
%   See also raman.figures.export, raman.figures.waterfall

arguments
    X cell
    Y cell
    labels (1,:) string
    vals (1,:) double
    varName (1,1) string = ""
    offsets (1,:) double = []
end

n = numel(X);
if isempty(offsets), offsets = zeros(1,n); end
total = sum(cellfun(@numel, X));
trace = strings(total,1);
value = nan(total,1);
xs = nan(total,1); ys = nan(total,1); yp = nan(total,1);
i = 0;
for t = 1:n
    m = numel(X{t});
    if m == 0, continue, end
    trace(i+(1:m)) = labels(t);
    value(i+(1:m)) = vals(t);
    xs(i+(1:m)) = X{t};
    ys(i+(1:m)) = Y{t};
    yp(i+(1:m)) = Y{t} + offsets(t);
    i = i + m;
end
D = table(trace, value, xs, ys, yp, ...
    VariableNames=["Trace" "Value" "x" "y" "y_plotted"]);
if strlength(varName) > 0
    D.Properties.VariableNames{2} = char(varName);
end
if all(D.y == D.y_plotted)
    D.y_plotted = [];
end
end
