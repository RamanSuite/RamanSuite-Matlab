function [ax, data] = overlay(S, opts)
%OVERLAY  Selected spectra on one pair of axes, for a zoomed comparison.
%
%   [ax, data] = raman.figures.overlay(S, Range=[470 510], ...
%                    Select=[11 12 15 25 40 75 100], Normalize="max")
%
%   The figure the softening argument is made with: a handful of temperatures
%   over a narrow window, optionally normalised so the shape is compared
%   rather than the intensity.
%
%   Options
%     Range       [lo hi] window shown, normalisation happens inside it
%     Select      indices, or values of ColorBy (default: everything)
%     ColorBy     variable the selection and legend refer to (default: auto)
%     Normalize   "none" (default) | "max" | "area" | "minmax"
%     Colormap    "turbo"
%     Legend      "on" (default) | "off"; entries are the variable values
%     LegendUnit  appended to each entry, e.g. "K"
%     Location    legend location (default "northoutside", horizontal)
%     YFromZero   true (default) starts the y axis at zero, as in the
%                 published panels, unless the data go negative
%     Axes
%
%   See also raman.figures.waterfall, raman.figures.export

arguments
    S
    opts.Range (1,2) double = [-Inf Inf]
    opts.Select = []
    opts.ColorBy (1,1) string = ""
    opts.Normalize (1,1) string = "none"
    opts.Colormap (1,1) string = "turbo"
    opts.Legend (1,1) string = "on"
    opts.LegendUnit (1,1) string = ""
    opts.Location (1,1) string = "northoutside"
    opts.YFromZero (1,1) logical = true
    opts.LineWidth (1,1) double = 1.6
    opts.Axes = []
end

if ~isa(S, "raman.SpectrumSet")
    error("raman:figures:notASet", ...
        "overlay works on a raman.SpectrumSet; got a %s.", class(S));
end

cb = opts.ColorBy;
if strlength(cb) == 0, cb = raman.figures.defaultVar(S); end
k = raman.figures.selectSpectra(S, opts.Select, cb);
n = numel(k);
if n == 0
    error("raman:figures:noSpectra", "The selection is empty.");
end

X = cell(1,n); Y = cell(1,n); labels = strings(1,n); vals = nan(1,n);
entries = strings(1,n);
for i = 1:n
    s = S.get(k(i));
    m = s.x >= opts.Range(1) & s.x <= opts.Range(2) & isfinite(s.y);
    if ~any(m)
        warning("raman:figures:emptyWindow", ...
            "%s has no data in [%g %g] and is left out.", ...
            s.name, opts.Range(1), opts.Range(2));
        X{i} = []; Y{i} = []; labels(i) = s.name; entries(i) = "";
        continue
    end
    X{i} = s.x(m);
    Y{i} = raman.figures.normalizeTrace(s.x(m), s.y(m), opts.Normalize);
    labels(i) = s.name;
    if strlength(cb) > 0 && ismember(cb, S.vars) && isnumeric(S.meta.(cb))
        vals(i) = S.meta.(cb)(k(i));
        entries(i) = sprintf("%g", vals(i));
        if strlength(opts.LegendUnit) > 0
            entries(i) = entries(i) + " " + opts.LegendUnit;
        end
    else
        entries(i) = s.name;
    end
end

ax = opts.Axes;
if isempty(ax)
    f = figure(Color="w", Units="inches", Position=[1 1 5.8 4.2]);
    raman.app.ui.Theme.claim(f, "light");
    ax = axes(f); %#ok<LAXES>
end
cla(ax);
cmap = raman.figures.colours(opts.Colormap, n);
hold(ax, "on")
h = gobjects(1,n);
for i = 1:n
    if isempty(X{i}), continue, end
    h(i) = plot(ax, X{i}, Y{i}, LineWidth=opts.LineWidth, Color=cmap(i,:));
end
hold(ax, "off")

xlabel(ax, raman.figures.xLabel(S.xUnit));
if opts.Normalize == "none"
    ylabel(ax, "Intensity (arb. units)");
else
    ylabel(ax, "Normalised intensity (arb. units)");
end
if all(isfinite(opts.Range)), xlim(ax, opts.Range); end

if opts.YFromZero
    allY = vertcat(Y{:});
    if ~isempty(allY) && min(allY) >= 0
        ylim(ax, [0, 1.05*max(allY)]);
    end
end

drawn = isgraphics(h);
if opts.Legend == "on" && any(drawn)
    lg = legend(ax, h(drawn), cellstr(entries(drawn)), ...
        Location=char(opts.Location), Orientation="horizontal", Box="off");
    lg.AutoUpdate = "off";
end
raman.figures.style(ax);

data = raman.figures.traceTable(X, Y, labels, vals, cb);
end
