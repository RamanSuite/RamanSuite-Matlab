function [ax, data] = waterfall(S, opts)
%WATERFALL  A stack of spectra offset up the page, coloured by a variable.
%
%   [ax, data] = raman.figures.waterfall(S) draws the whole set with each
%   spectrum offset above the last, and returns the axes together with the
%   exact numbers plotted, so raman.figures.export can write the figure and
%   its data side by side.
%
%   Options
%     Range       [lo hi] to show
%     Offset      vertical step between spectra. 0 overlays them; "auto"
%                 (default) picks a step from the data so the traces separate
%                 without wasting the panel
%     ColorBy     metadata variable driving the colour (default: auto)
%     Colormap    "turbo" (default), "jet", "parula", ...
%     Normalize   "none" (default) | "max" | "area", within Range
%     Label       "none" (default) | "right" writes each spectrum's variable
%                 value at the right-hand end of its trace
%     Colorbar    true (default when ColorBy is numeric)
%     Select      indices, or values of ColorBy, to draw instead of everything
%     Axes        draw into these axes
%
%   Example
%       [ax, d] = raman.figures.waterfall(S, Range=[240 450], Offset=600, ...
%                                         ColorBy="Temperature");
%       raman.figures.export(ax, "out/waterfall", Data=d);
%
%   See also raman.figures.overlay, raman.figures.export, raman.figures.style

arguments
    S
    opts.Range (1,2) double = [-Inf Inf]
    opts.Offset = "auto"
    opts.ColorBy (1,1) string = ""
    opts.Colormap (1,1) string = "turbo"
    opts.Normalize (1,1) string = "none"
    opts.Label (1,1) string = "none"
    opts.Colorbar (1,1) logical = true
    opts.Select = []
    opts.Axes = []
    opts.LineWidth (1,1) double = 1.2
end

if ~isa(S, "raman.SpectrumSet")
    error("raman:figures:notASet", ...
        "waterfall works on a raman.SpectrumSet; got a %s.", class(S));
end

k = raman.figures.selectSpectra(S, opts.Select, opts.ColorBy);
cb = opts.ColorBy;
if strlength(cb) == 0, cb = raman.figures.defaultVar(S); end

n = numel(k);
if n == 0
    error("raman:figures:noSpectra", "The selection is empty.");
end

% ---- gather the traces --------------------------------------------------
X = cell(1,n); Y = cell(1,n); labels = strings(1,n); vals = nan(1,n);
for i = 1:n
    s = S.get(k(i));
    m = s.x >= opts.Range(1) & s.x <= opts.Range(2) & isfinite(s.y);
    X{i} = s.x(m); Y{i} = s.y(m);
    Y{i} = raman.figures.normalizeTrace(X{i}, Y{i}, opts.Normalize);
    labels(i) = s.name;
    if strlength(cb) > 0 && ismember(cb, S.vars) && isnumeric(S.meta.(cb))
        vals(i) = S.meta.(cb)(k(i));
    end
end

off = opts.Offset;
if (isstring(off) || ischar(off)) && string(off) == "auto"
    spans = cellfun(@(y) max(y) - min(y), Y);
    off = 0.55 * median(spans(isfinite(spans) & spans > 0));
    if ~isfinite(off), off = 0; end
elseif ~isnumeric(off)
    error("raman:figures:badOffset", "Offset must be a number or ""auto"".");
end

% ---- draw ---------------------------------------------------------------
ax = opts.Axes;
if isempty(ax)
    f = figure(Color="w", Units="inches", Position=[1 1 6.0 4.6]);
    raman.app.ui.Theme.claim(f, "light");
    ax = axes(f); %#ok<LAXES>
end
cla(ax);
cmap = raman.figures.colours(opts.Colormap, n);
hold(ax, "on")
for i = 1:n
    plot(ax, X{i}, Y{i} + (i-1)*off, LineWidth=opts.LineWidth, Color=cmap(i,:));
end
if opts.Label == "right"
    for i = 1:n
        if isempty(X{i}), continue, end
        txt = labels(i);
        if isfinite(vals(i)), txt = sprintf("%g", vals(i)); end
        text(ax, X{i}(end), Y{i}(end) + (i-1)*off, "  " + txt, ...
            VerticalAlignment="middle", FontSize=8, Color=cmap(i,:));
    end
end
hold(ax, "off")

xlabel(ax, raman.figures.xLabel(S.xUnit));
if off == 0
    ylabel(ax, "Intensity (arb. units)");
else
    ylabel(ax, "Intensity (arb. units, offset)");
end
if all(isfinite(opts.Range)), xlim(ax, opts.Range); end
raman.figures.style(ax);

if opts.Colorbar && any(isfinite(vals)) && min(vals) < max(vals)
    colormap(ax, cmap);
    clim(ax, [min(vals) max(vals)]);
    c = colorbar(ax);
    c.Label.String = cb;
    c.Label.FontName = ax.FontName;
end

% ---- the numbers behind it ---------------------------------------------
data = raman.figures.traceTable(X, Y, labels, vals, cb, (0:n-1)*off);
end
