function [ax, data] = dualAxis(x, y1, opts)
%DUALAXIS  Two quantities against one abscissa, on left and right axes.
%
%   [ax, data] = raman.figures.dualAxis(T, area, Err1=areaErr, Y2=deltaChi)
%
%   The comparison figure: an integrated Raman area on the left, a bulk
%   measurement (susceptibility, magnetisation, resistivity) on the right,
%   sharing a temperature axis.
%
%   Two axes invite a claim the data may not support, so this recipe keeps the
%   comparison honest in two ways: the exported data table holds both series as
%   they were plotted, and neither is rescaled to make them overlap. If they
%   have to be normalised to look alike, do it yourself and say so in the
%   caption.
%
%   Options
%     Y2         the right-hand series (required)
%     Err1, Err2 error bars for either side
%     Label1, Label2, XLabel
%     Name1, Name2   legend entries
%     Colour1, Colour2
%     Style1     "errorbar" (default) | "line" | "marker"
%     Style2     "line" (default) | "errorbar" | "marker"
%     YFromZero  true (default) starts the left axis at zero
%     ZeroLine   true (default) draws a dashed line at y = 0
%     Legend     "on" (default)
%     Axes
%
%   See also raman.physics.external, raman.figures.export

arguments
    x (:,1) double
    y1 (:,1) double
    opts.Y2 (:,1) double
    opts.Err1 (:,1) double = []
    opts.Err2 (:,1) double = []
    opts.Label1 (1,1) string = "Integrated Raman area (arb. units)"
    opts.Label2 (1,1) string = ""
    opts.XLabel (1,1) string = "Temperature (K)"
    opts.Name1 (1,1) string = "Raman"
    opts.Name2 (1,1) string = "external"
    opts.Colour1 (1,3) double = [0.85 0.10 0.10]
    opts.Colour2 (1,3) double = [0.10 0.20 0.80]
    opts.Style1 (1,1) string = "errorbar"
    opts.Style2 (1,1) string = "line"
    opts.YFromZero (1,1) logical = true
    opts.ZeroLine (1,1) logical = true
    opts.Legend (1,1) string = "on"
    opts.Axes = []
end

y2 = opts.Y2;
if numel(y2) ~= numel(x)
    error("raman:figures:sizeMismatch", ...
        "Y2 has %d points but x has %d.", numel(y2), numel(x));
end
if numel(y1) ~= numel(x)
    error("raman:figures:sizeMismatch", ...
        "y1 has %d points but x has %d.", numel(y1), numel(x));
end

ax = opts.Axes;
if isempty(ax)
    f = figure(Color="w", Units="inches", Position=[1 1 4.8 3.8]);
    raman.app.ui.Theme.claim(f, "light");
    ax = axes(f); %#ok<LAXES>
end
cla(ax);
hold(ax, "on")

yyaxis(ax, "left");
ax.YColor = [0 0 0];
h1 = drawSeries(ax, x, y1, opts.Err1, opts.Style1, opts.Colour1);
ylabel(ax, opts.Label1);
if opts.ZeroLine, yline(ax, 0, "--", Color=[0.35 0.35 0.35], LineWidth=0.9); end
if opts.YFromZero && min(y1) >= 0
    top = max(y1 + zeroIfEmpty(opts.Err1, y1));
    if isfinite(top) && top > 0, ylim(ax, [0 1.10*top]); end
end

yyaxis(ax, "right");
ax.YColor = opts.Colour2;
h2 = drawSeries(ax, x, y2, opts.Err2, opts.Style2, opts.Colour2);
lab2 = opts.Label2;
if strlength(lab2) == 0, lab2 = opts.Name2; end
ylabel(ax, lab2, Color=opts.Colour2);

hold(ax, "off")
xlabel(ax, opts.XLabel);
raman.figures.style(ax);
ax.YAxis(1).Color = [0 0 0];
ax.YAxis(2).Color = opts.Colour2;

if opts.Legend == "on"
    lg = legend(ax, [h1 h2], cellstr([opts.Name1 opts.Name2]), ...
        Location="northoutside", Orientation="horizontal", Box="off");
    lg.AutoUpdate = "off";
end

e1 = padTo(opts.Err1, numel(x));
e2 = padTo(opts.Err2, numel(x));
data = table(x, y1, e1, y2, e2, ...
    VariableNames=["x" "y_left" "y_left_err" "y_right" "y_right_err"]);
end

% =========================================================================
function h = drawSeries(ax, x, y, e, style, colour)
switch lower(style)
    case "errorbar"
        if isempty(e) || ~any(isfinite(e))
            h = plot(ax, x, y, "o", MarkerSize=5.5, LineWidth=1.4, ...
                Color=colour*0.5, MarkerFaceColor=colour);
        else
            h = errorbar(ax, x, y, e, "o", MarkerSize=5.5, LineWidth=1.4, ...
                Color=colour*0.5, MarkerFaceColor=colour, CapSize=5, ...
                LineStyle="none");
        end
    case "line"
        h = plot(ax, x, y, "-", LineWidth=1.6, Color=colour);
    case "marker"
        h = plot(ax, x, y, "o", MarkerSize=5, LineWidth=1.2, ...
            Color=colour*0.5, MarkerFaceColor=colour, LineStyle="none");
    otherwise
        error("raman:figures:badStyle", ...
            "Style must be ""errorbar"", ""line"" or ""marker""; got ""%s"".", ...
            style);
end
end

function v = zeroIfEmpty(e, y)
if isempty(e), v = zeros(size(y)); else, v = e; end
end

function v = padTo(e, n)
v = nan(n,1);
if ~isempty(e), v(1:min(n,numel(e))) = e(1:min(n,numel(e))); end
end
