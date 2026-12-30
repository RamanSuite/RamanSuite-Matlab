function out = studio(spec, parent)
%STUDIO  Draw a figure from its description, into any container.
%
%   out = raman.figures.studio(SPEC, PARENT)
%
%   PARENT is a figure or a panel; its contents are replaced. The same SPEC
%   drawn into the preview panel and into an export figure gives the same
%   picture, the Figures stage uses this for both.
%
%   SPEC.kind and SPEC.layout say what is drawn and how:
%     "spectra"  data: struct array x y name value
%                layout "overlay"  all on one plot
%                       "stack"    each lifted above the one before
%                       "subplots" one panel each
%                       "heatmap"  intensity as colour, shift against the variable
%     "peaks"    data: struct array x y e name
%                layout "overlay" | "stack" | "subplots"
%     "fit"      data: a raman.fit.Result; the data, the fit, each component
%                and the residual underneath
%     "copy"     data: axes on screen, copied as they are and then restyled
%     "script"   data: struct with Code (MATLAB code) and Vars (a struct whose
%                fields become variables the code can use). The code draws into
%                AX, or calls PANELS(rows, cols) for a grid of axes.
%
%   SPEC.style and SPEC.labels hold everything else (see DEFAULTS at the
%   end): font, sizes, colours, transparency, ticks, grid, box, legend,
%   colour bar, limits, log axes, the stack offset and the subplot columns.
%   Fields left out take the defaults.
%
%   out.axes  the axes drawn;  out.data  the numbers behind them (a table).
%
%   Example
%       s.kind = "peaks"; s.layout = "subplots";
%       s.data = struct('x', {T, T}, 'y', {w1, w2}, 'e', {e1, e2}, 'name', {"P1", "P2"});
%       s.style.Font = "Times New Roman"; s.labels.XLabel = "Temperature (K)";
%       raman.figures.studio(s, figure(Color="w"));
%
%   See also raman.app.FiguresStage, raman.figures.export

if nargin < 2 || isempty(parent), parent = figure(Color="w"); raman.app.ui.Theme.claim(parent, "light"); end
st = withDefaults(spec);
st = withLabels(st);
s = st.style; L = st.labels;
delete(allchild(parent));
if isprop(parent, "BackgroundColor"), parent.BackgroundColor = s.Background;
elseif isprop(parent, "Color"), parent.Color = s.Background;
end

switch st.kind
    case "spectra", out = drawSpectra(st, parent);
    case "peaks",   out = drawPeaks(st, parent);
    case "fit",     out = drawFit(st, parent);
    case "copy",    out = drawCopy(st, parent);
    case "script",  out = drawScript(st, parent);
    case "combine", out = drawCombine(st, parent);
    otherwise, error("raman:figures:badKind", "Unknown figure kind '%s'.", st.kind);
end

% ---- how every axes looks -------------------------------------------------
txt = {"FontName", s.Font, "Color", s.FontColor, "Interpreter", L.Interpreter};
for ax = reshape(out.axes, 1, [])
    styleAxes(ax, s);
    ax.TickLabelInterpreter = L.Interpreter;
    ax.YLabel.Interpreter = L.Interpreter; ax.XLabel.Interpreter = L.Interpreter;
    if all(isfinite(L.XLim)) && L.XLim(2) > L.XLim(1), xlim(ax, L.XLim); end
    if L.ReverseX, ax.XDir = "reverse"; end
    if L.LogX, ax.XScale = "log"; end
    % An inset reads at three quarters of the figure's text size.
    if startsWith(string(ax.Tag), "rs:inset"), ax.FontSize = s.FontSize * 0.75; end
end
for ax = reshape(out.main, 1, [])
    if all(isfinite(L.YLim)) && L.YLim(2) > L.YLim(1), ylim(ax, L.YLim); end
    if L.LogY, ax.YScale = "log"; end
end

% ---- labels: on the axes, or once for the whole grid of panels ------------
if out.shared && ~isempty(out.layout)
    if strlength(L.XLabel) > 0, xlabel(out.layout, L.XLabel, txt{:}, FontSize=s.FontSize); end
    if strlength(L.YLabel) > 0, ylabel(out.layout, L.YLabel, txt{:}, FontSize=s.FontSize); end
elseif ~isempty(out.main)
    if strlength(L.XLabel) > 0, xlabel(out.bottom, L.XLabel, txt{:}); end
    if strlength(L.YLabel) > 0, ylabel(out.main(1), L.YLabel, txt{:}); end
end
if strlength(L.Title) > 0
    w = "normal"; if s.TitleBold, w = "bold"; end
    holder = out.layout; if isempty(holder), holder = out.main(1); end
    title(holder, L.Title, txt{:}, FontSize=s.FontSize + 2, FontWeight=w);
end

% ---- legend and colour bar -------------------------------------------------
for ia = 1:numel(out.main)
    ax = out.main(ia);
    named = findobj(ax, "-property", "DisplayName", "HandleVisibility", "on");
    named = named(arrayfun(@(h) strlength(string(h.DisplayName)) > 0, named));
    if L.Legend ~= "off" && ~isempty(named) && ~out.shared
        lg = legend(ax, Location=L.Legend, Interpreter=L.Interpreter, Box=onOff(L.LegendBox));
        lg.Tag = "rs:legend:" + ia;
        lg.TextColor = s.FontColor; lg.FontName = s.Font; lg.FontSize = s.FontSize * 0.9;
        lg.Color = s.PlotBackground;
    elseif st.kind ~= "script"
        legend(ax, "off");
    end
end
if ~isempty(out.cbar)
    out.cbar.Color = s.FontColor; out.cbar.FontName = s.Font;
    out.cbar.FontSize = s.FontSize * 0.9; out.cbar.LineWidth = s.AxesWidth;
    out.cbar.TickLabelInterpreter = L.Interpreter;
    out.cbar.Label.Interpreter = L.Interpreter;
end

% ---- notes, then labels and legends where they were dragged ----------------
if isfield(L, "Notes"), drawNotes(L.Notes, out.axes, s); end
if isfield(L, "Shapes"), drawShapes(L.Shapes, out.axes, s); end
placeMoved(L.Moved, parent);
fig = ancestor(parent, "figure");
if ~isempty(fig), raman.figures.draggable(fig); end

% ---- anything else, by MATLAB property name ---------------------------------
out.problems = applyExtra(st.extra, parent, out);
end

function placeMoved(moved, parent)
%PLACEMOVED  Put each label and legend that was dragged where it was left:
%   a label at its [x y] in data units, a legend at its normalized position.
for m = reshape(moved, 1, [])
    h = findobj(parent, "Tag", m.tag);
    if isempty(h) || isempty(m.pos), continue, end
    h = h(1);
    if isa(h, "matlab.graphics.illustration.Legend")
        h.Units = "normalized"; h.Position = m.pos;
    else
        h.Position(1:2) = m.pos(1:2);
    end
end
end

% =========================================================================
%  What is drawn
% =========================================================================
function out = drawSpectra(st, parent)
T = st.data; s = st.style; L = st.labels;
n = numel(T);
if n == 0, error("raman:figures:nothing", "Choose at least one spectrum to plot."); end
cols = traceColours(s, [T.value], n);
out = blank();
switch st.layout
    case "subplots"
        [tl, axs] = tiles(parent, n, L.Cols);
        for k = 1:n
            line1(axs(k), T(k).x, T(k).y, cols(k,:), s, T(k).label);
            title(axs(k), T(k).label, Interpreter=L.Interpreter, FontWeight="normal", ...
                FontName=s.Font, Color=s.FontColor);
        end
        link(axs, L.SameY);
        out.axes = axs; out.main = axs; out.layout = tl; out.shared = n > 1;
        out.bottom = axs(end);
    case "heatmap"
        tl = tiledlayout(parent, 1, 1, Padding="compact");
        ax = nexttile(tl);
        x0 = T(1).x(:);
        v = [T.value]; if all(isnan(v)), v = 1:n; end
        [v, o] = sort(v); T = T(o);
        Z = nan(n, numel(x0));
        for k = 1:n, Z(k,:) = interp1(T(k).x, T(k).y, x0, "linear", NaN); end
        if n == 1, Z = [Z; Z]; v = [v v + 1]; end
        surface(ax, x0, v, zeros(size(Z)), Z, EdgeColor="none", FaceColor="interp", ...
            FaceAlpha=s.Alpha);
        colormap(ax, cmapOf(s.Colormap, 256));
        axis(ax, "tight"); view(ax, 2);
        out.cbar = colorbar(ax); out.cbar.Label.String = L.ColorbarLabel;
        out.axes = ax; out.main = ax; out.layout = tl; out.bottom = ax;
    otherwise                                     % overlay, stack
        tl = tiledlayout(parent, 1, 1, Padding="compact");
        ax = nexttile(tl); hold(ax, "on");
        off = 0;
        if st.layout == "stack"
            off = L.StackOffset;
            if ~isfinite(off)
                off = 0.6 * median(arrayfun(@(t) max(t.y) - min(t.y), T), "omitnan");
            end
        end
        for k = 1:n
            y = T(k).y(:) + (k-1) * off; x = T(k).x(:);
            if s.Fill
                fill(ax, [x; flipud(x)], [y; repmat(min(y), numel(y), 1)], fillColour(cols(k,:), s), ...
                    FaceAlpha=s.FillAlpha, EdgeColor="none", HandleVisibility="off");
            end
            line1(ax, x, y, cols(k,:), s, T(k).label);
            if st.layout == "stack" && L.StackLabels
                [~, i] = max(x);
                text(ax, x(i), y(i), " " + T(k).label, Color=cols(k,:), ...
                    FontName=s.Font, FontSize=s.FontSize * 0.85, ...
                    VerticalAlignment="middle", Interpreter=L.Interpreter, ...
                    Tag="rs:stack:" + T(k).label);   % the tag remembers where it is dragged
            end
        end
        hold(ax, "off");
        axis(ax, "tight");
        yl = ylim(ax); ylim(ax, yl + [-0.04 0.04] * diff(yl));
        if st.layout == "stack" && L.StackLabels
            % Room on the right for the names, inside the axes.
            xl = xlim(ax); xlim(ax, [xl(1), xl(2) + 0.14 * diff(xl)]);
        end
        if st.layout == "stack" && off ~= 0 && ~L.StackTicks, ax.YTick = []; end
        out.axes = ax; out.main = ax; out.layout = tl; out.bottom = ax;
        % A colour scale says what the colours mean better than a legend
        % of thirty names.
        v = [T.value];
        if s.ColorMode == "colormap" && L.Colorbar && any(isfinite(v)) && min(v) < max(v)
            colormap(ax, cmapOf(s.Colormap, 256)); clim(ax, [min(v) max(v)]);
            out.cbar = colorbar(ax); out.cbar.Label.String = L.ColorbarLabel;
        end
end
parts = cell(n, 1);
for k = 1:n
    parts{k} = table(repmat(string(T(k).name), numel(T(k).x), 1), T(k).x(:), T(k).y(:), ...
        VariableNames=["Spectrum" "x" "y"]);
end
out.data = vertcat(parts{:});
end

function out = drawPeaks(st, parent)
S = st.data; s = st.style; L = st.labels;
n = numel(S);
if n == 0, error("raman:figures:nothing", "Choose at least one peak to plot."); end
cols = traceColours(s, 1:n, n);
out = blank();
if st.layout == "subplots"
    [tl, axs] = tiles(parent, n, L.Cols);
    for k = 1:n
        series1(axs(k), S(k), cols(k,:), s);
        title(axs(k), S(k).label, Interpreter=L.Interpreter, FontWeight="normal", ...
            FontName=s.Font, Color=s.FontColor);
    end
    link(axs, L.SameY);
    out.axes = axs; out.main = axs; out.layout = tl; out.shared = n > 1;
    out.bottom = axs(end);
else
    tl = tiledlayout(parent, 1, 1, Padding="compact");
    ax = nexttile(tl); hold(ax, "on");
    off = 0;
    if st.layout == "stack"
        off = L.StackOffset;
        if ~isfinite(off)
            off = 1.2 * max(arrayfun(@(q) max(q.y) - min(q.y), S), [], "omitnan");
        end
    end
    for k = 1:n
        q = S(k); q.y = q.y + (k-1) * off;
        series1(ax, q, cols(k,:), s);
    end
    hold(ax, "off");
    out.axes = ax; out.main = ax; out.layout = tl; out.bottom = ax;
end
parts = cell(n, 1);
for k = 1:n
    parts{k} = table(repmat(string(S(k).name), numel(S(k).x), 1), S(k).x(:), ...
        S(k).y(:), S(k).e(:), VariableNames=["Peak" "x" "y" "error"]);
end
out.data = vertcat(parts{:});
end

function out = drawFit(st, parent)
R = st.data; s = st.style; L = st.labels;
out = blank();
if L.Residual
    tl = tiledlayout(parent, 4, 1, TileSpacing="tight", Padding="compact");
    ax = nexttile(tl, 1, [3 1]);
else
    tl = tiledlayout(parent, 1, 1, Padding="compact");
    ax = nexttile(tl);
end
rng = R.Range; if any(~isfinite(rng)), rng = [min(R.x) max(R.x)]; end
xf = linspace(rng(1), rng(2), max(600, 6 * numel(R.x)))';
Yt = R.Model.evalTerms(R.P, xf);
yt = sum(Yt, 2);
[Yd, ~, floors] = R.Model.displayTerms(Yt, xf);   % peaks stand on the background
isBg = R.Model.kindMask("background");
names = string(R.Model.labels);
if isfield(st, "termNames") && numel(st.termNames) == numel(names)
    names = string(st.termNames);
end
names = arrayfun(@(n) shownName(n, L), names);
L.DataName = shownName(L.DataName, L); L.FitName = shownName(L.FitName, L);
cols = traceColours(s, 1:size(Yd,2), size(Yd,2));
hold(ax, "on");
if L.Components
    for k = 1:size(Yd, 2)
        if s.Fill
            floorY = floors(:,k); if isBg(k), floorY = zeros(size(xf)); end
            kk = isfinite(Yd(:,k)) & isfinite(floorY);   % a peak's own extent
            fill(ax, [xf(kk); flipud(xf(kk))], [Yd(kk,k); flipud(floorY(kk))], fillColour(cols(k,:), s), ...
                FaceAlpha=s.FillAlpha, EdgeColor="none", HandleVisibility="off");
        end
        plot(ax, xf, Yd(:,k), LineStyle=s.ComponentStyle, LineWidth=s.LineWidth * 0.8, ...
            Color=[cols(k,:) s.Alpha], DisplayName=names(k));
    end
end
dm = s.Marker; if dm == "none", dm = "o"; end
hd = plot(ax, R.x, R.y, LineStyle="none", Marker=dm, MarkerSize=s.MarkerSize * 0.7, ...
    MarkerEdgeColor=s.DataColor, DisplayName=L.DataName);
% The data points are hollow in the data colour unless a fill or an edge
% colour of their own is chosen (Marker fill / Marker edge).
markerColours(hd, s.DataColor, s, true);
plot(ax, xf, yt, "-", LineWidth=s.LineWidth * 1.5, Color=[s.FitColor s.Alpha], DisplayName=L.FitName);
hold(ax, "off");
xlim(ax, rng);
out.axes = ax; out.main = ax; out.layout = tl; out.bottom = ax;
if L.Residual
    b = nexttile(tl);
    rc = s.ResidualColor;
    switch s.ResidualStyle
        case "points"
            plot(b, R.x, R.Residual, "o", MarkerSize=s.MarkerSize * 0.5, ...
                MarkerEdgeColor=rc, MarkerFaceColor=rc);
        case "stems"
            stem(b, R.x, R.Residual, Marker="none", Color=rc, LineWidth=s.LineWidth * 0.6);
        case "area"
            area(b, R.x, R.Residual, FaceColor=rc, FaceAlpha=s.FillAlpha, EdgeColor=rc);
        otherwise
            plot(b, R.x, R.Residual, "-", LineWidth=s.LineWidth * 0.8, Color=[rc s.Alpha]);
    end
    yline(b, 0, Color=[0.6 0.6 0.6]);
    ylabel(b, L.ResidualLabel, FontName=s.Font, Color=s.FontColor, Interpreter=L.Interpreter);
    ax.XTickLabel = [];
    linkaxes([ax b], "x");
    xlim(b, rng);
    out.axes = [ax b]; out.bottom = b;
end
D = table(R.x, R.y, R.yFit, R.Residual, VariableNames=["x" "data" "fit" "residual"]);
Tx = R.Model.evalTerms(R.P, R.x);
for k = 1:numel(names)
    D.(matlab.lang.makeValidName(names(k))) = Tx(:,k);
end
out.data = D;
end

function out = drawCopy(st, parent)
src = st.data;
out = blank();
tl = tiledlayout(parent, 1, 1, Padding="compact");
ax = nexttile(tl);
copyobj(allchild(src), ax);
ax.XLim = src.XLim; ax.YLim = src.YLim;
ax.XScale = src.XScale; ax.YScale = src.YScale;
s = st.style;
for h = reshape(findobj(ax, Type="line"), 1, [])
    h.LineWidth = s.LineWidth;
    if h.Marker ~= "none"
        h.MarkerSize = s.MarkerSize;
        markerColours(h, h.Color, s, false);
    end
end
for h = reshape(findobj(ax, Type="errorbar"), 1, [])
    h.LineWidth = s.LineWidth; h.MarkerSize = s.MarkerSize;
end
out.axes = ax; out.main = ax; out.layout = tl; out.bottom = ax;
out.data = linesTable(ax);
end

function out = drawScript(st, parent)
%DRAWSCRIPT  Run the user's own code, with the data as named variables.
out = blank();
tl = tiledlayout(parent, 1, 1, Padding="compact");
ax = nexttile(tl);
made = struct('layout', tl);
    function a = panels(rows, cols)
        % A fresh grid of axes: a = panels(2, 1); plot(a(1), ...)
        if nargin < 2, cols = 1; end
        delete(made.layout);
        made.layout = tiledlayout(parent, rows, cols, TileSpacing="compact", ...
            Padding="compact");
        a = gobjects(1, rows * cols);
        for i = 1:rows * cols, a(i) = nexttile(made.layout); end
    end
runUserCode(char(st.data.Code), st.data.Vars, ax, parent, @panels);
axs = findobj(parent, Type="axes");
axs = flipud(axs(:))';
out.axes = axs; out.main = axs; out.layout = made.layout;
out.shared = false;
if ~isempty(axs), out.bottom = axs(end); end
parts = arrayfun(@linesTable, axs, UniformOutput=false);
out.data = vertcat(linesTable([]), parts{:});
end

function runUserCode(code__, vars__, ax, fig, panels) %#ok<INUSD>
%RUNUSERCODE  A workspace of its own: the data, AX, FIG and PANELS.
for f__ = string(fieldnames(vars__))'
    eval(f__ + " = vars__.(f__);");
end
clear f__
hold(ax, "on");
try
    eval(code__);
catch ME
    error("raman:figures:script", "Your script stopped: %s", ME.message);
end
end

function D = linesTable(ax)
D = table(string.empty(0,1), zeros(0,1), zeros(0,1), VariableNames=["Series" "x" "y"]);
if isempty(ax), return, end
parts = {};
for h = reshape(findobj(ax, "-isa", "matlab.graphics.chart.primitive.Line", ...
        "-or", "-isa", "matlab.graphics.chart.primitive.ErrorBar", ...
        "-or", "-isa", "matlab.graphics.chart.primitive.Scatter"), 1, [])
    if numel(h.XData) < 2, continue, end
    parts{end+1} = table(repmat(string(h.DisplayName), numel(h.XData), 1), ...
        double(h.XData(:)), double(h.YData(:)), VariableNames=["Series" "x" "y"]); %#ok<AGROW>
end
D = vertcat(D, parts{:});
end

% =========================================================================
%  Pieces
% =========================================================================
function out = blank()
out = struct('axes', gobjects(0), 'main', gobjects(0), 'bottom', gobjects(0), ...
    'layout', [], 'shared', false, 'cbar', [], 'data', table());
end

function [tl, axs] = tiles(parent, n, cols)
nc = round(cols);
if ~isfinite(nc) || nc < 1, nc = ceil(sqrt(n)); end
nc = min(nc, n);
tl = tiledlayout(parent, ceil(n / nc), nc, TileSpacing="compact", Padding="compact");
axs = gobjects(1, n);
for k = 1:n, axs(k) = nexttile(tl); end
end

function link(axs, sameY)
if numel(axs) < 2, return, end
if sameY, linkaxes(axs, "xy"); else, linkaxes(axs, "x"); end
end

function h = line1(ax, x, y, col, s, name)
h = plot(ax, x, y, LineStyle=s.LineStyle, LineWidth=s.LineWidth, ...
    Marker=s.Marker, MarkerSize=s.MarkerSize, Color=[col s.Alpha], DisplayName=name);
if s.Marker ~= "none", markerColours(h, col, s, false); end
end

function markerColours(h, col, s, hollow)
%MARKERCOLOURS  A marker's fill and rim, as the style says: as the line
%   (COL), hollow, or one colour. HOLLOW: "as the line" means no fill (the
%   data points of a fit).
face = "line"; edge = "line";
if isfield(s, "MarkerFace"), face = string(s.MarkerFace); end
if isfield(s, "MarkerEdge"), edge = string(s.MarkerEdge); end
switch face
    case "none",  h.MarkerFaceColor = "none";
    case "color", h.MarkerFaceColor = s.MarkerFaceColor;
    otherwise
        if hollow, h.MarkerFaceColor = "none"; else, h.MarkerFaceColor = col; end
end
if edge == "color", h.MarkerEdgeColor = s.MarkerEdgeColor; else, h.MarkerEdgeColor = col; end
end

function series1(ax, q, col, s)
hold(ax, "on");
mk = s.Marker; if mk == "none" && s.LineStyle == "none", mk = "o"; end
if s.ErrorBars && any(isfinite(q.e) & q.e > 0)
    e = q.e; e(~isfinite(e)) = 0;
    h = errorbar(ax, q.x, q.y, e, LineStyle=s.LineStyle, LineWidth=s.LineWidth, ...
        Marker=mk, MarkerSize=s.MarkerSize, Color=col, CapSize=s.CapSize);
else
    h = plot(ax, q.x, q.y, LineStyle=s.LineStyle, LineWidth=s.LineWidth, ...
        Marker=mk, MarkerSize=s.MarkerSize, Color=[col s.Alpha]);
end
if mk ~= "none", markerColours(h, col, s, false); end
h.DisplayName = q.label;
hold(ax, "off");
end

function styleAxes(ax, s)
set(ax, FontName=s.Font, FontSize=s.FontSize, LineWidth=s.AxesWidth, ...
    XColor=s.FontColor, YColor=s.FontColor, Color=s.PlotBackground, ...
    TickDir=s.TickDir, TickLength=[s.TickLength s.TickLength * 2.5], ...
    Box=onOff(s.Box), Layer="top");
ax.Title.Color = s.FontColor;
if isprop(ax, "Toolbar") && ~isempty(ax.Toolbar), ax.Toolbar.Visible = "off"; end
ax.XGrid = "off"; ax.YGrid = "off"; ax.XMinorGrid = "off"; ax.YMinorGrid = "off";
switch s.Grid
    case "major", ax.XGrid = "on"; ax.YGrid = "on";
    case "minor", ax.XGrid = "on"; ax.YGrid = "on"; ax.XMinorGrid = "on"; ax.YMinorGrid = "on";
end
ax.XMinorTick = onOff(s.MinorTicks); ax.YMinorTick = onOff(s.MinorTicks);
ax.FontWeight = "normal";
if s.BoldNumbers, ax.FontWeight = "bold"; end
end

function cols = traceColours(s, v, n)
switch s.ColorMode
    case "single", cols = repmat(s.SingleColor, n, 1); return
    case "order",  cols = lines(n); return
end
c = cmapOf(s.Colormap, 256);
v = double(v(:));
if all(~isfinite(v)) || min(v) == max(v), v = (1:n)'; end
t = (v - min(v)) / max(max(v) - min(v), eps);
t(~isfinite(t)) = 0;
% The very ends of most maps are too pale or too dark to read as lines.
if n > 1, t = 0.04 + 0.88 * t; end
cols = interp1(linspace(0, 1, 256), c, t);
end

function c = cmapOf(name, n)
switch string(name)
    case "viridis"
        base = [0.267 0.005 0.329; 0.229 0.322 0.546; 0.128 0.567 0.551; ...
                0.369 0.789 0.383; 0.993 0.906 0.144];
        c = interp1(linspace(0, 1, 5), base, linspace(0, 1, n));
    case "blue-red"
        c = interp1([0 0.5 1], [0.15 0.3 0.75; 0.8 0.8 0.8; 0.75 0.15 0.15], ...
            linspace(0, 1, n));
    otherwise, c = feval(char(name), n);
end
end

function v = onOff(tf)
v = "off"; if tf, v = "on"; end
end

function st = withDefaults(spec)
st = defaults();
for f = string(fieldnames(spec))'
    if ismember(f, ["style" "labels"]) && isstruct(spec.(f))
        for g = string(fieldnames(spec.(f)))', st.(f).(g) = spec.(f).(g); end
    else
        st.(f) = spec.(f);
    end
end
st.kind = string(st.kind); st.layout = string(st.layout);
st.labels.Interpreter = string(st.labels.Interpreter);
end

function d = defaults()
d.kind = "spectra"; d.layout = "overlay"; d.data = [];
d.style = struct( ...
    'Font', "Arial", 'FontSize', 11, 'FontColor', [0 0 0], 'TitleBold', true, ...
    'BoldNumbers', false, ...
    'LineWidth', 1.2, 'LineStyle', "-", 'Marker', "none", 'MarkerSize', 6, ...
    'CapSize', 3, 'Alpha', 1, 'ErrorBars', true, ...
    'ColorMode', "colormap", 'Colormap', "turbo", 'SingleColor', [0 0.45 0.74], ...
    'DataColor', [0.35 0.37 0.42], 'FitColor', [0.85 0.12 0.12], ...
    'Fill', false, 'FillAlpha', 0.2, 'FillColorMode', "same", 'FillColor', [0.6 0.7 0.9], ...
    'ComponentStyle', "--", 'ResidualStyle', "line", 'ResidualColor', [0.35 0.37 0.42], ...
    'Background', [1 1 1], 'PlotBackground', [1 1 1], ...
    'AxesWidth', 1, 'Box', true, 'Grid', "off", 'MinorTicks', false, ...
    'TickDir', "in", 'TickLength', 0.015);
d.labels = struct( ...
    'Title', "", 'XLabel', "", 'YLabel', "", ...
    'Legend', "off", 'LegendBox', false, 'Colorbar', true, 'ColorbarLabel', "", ...
    'XLim', [NaN NaN], 'YLim', [NaN NaN], 'LogX', false, 'LogY', false, ...
    'ReverseX', false, 'StackOffset', NaN, 'StackLabels', true, 'StackTicks', false, ...
    'Cols', NaN, 'SameY', false, 'Components', true, 'Residual', true, ...
    'Interpreter', "tex", 'Rename', {cell(0, 2)}, 'ResidualLabel', "Residual", ...
    'DataName', "data", 'FitName', "fit", ...
    'Moved', {struct('tag', {}, 'pos', {})}, ...  % labels and legends dragged by hand
    'Notes', {struct('text', {}, 'pos', {}, 'box', {}, 'angle', {})}, ...   % text added for annotation
    'Shapes', {struct('type', {}, 'x1', {}, 'y1', {}, 'x2', {}, 'y2', {}, 'color', {}, ...
        'width', {}, 'style', {}, 'fill', {})});   % arrows, lines, boxes drawn on it
d.extra = [];
end

function drawNotes(notes, axs, s)
%DRAWNOTES  The annotation text boxes, on the main plot, in data units;
%   each one draggable (Tag rs:note<k>), in the figure's own font.
if isempty(notes) || isempty(axs), return, end
ax = axs(1);                           % the first drawn: the main plot
if ~isgraphics(ax), return, end
for k = 1:numel(notes)
    n = notes(k);
    t = text(ax, n.pos(1), n.pos(2), n.text, Tag="rs:note" + k, Units="data", ...
        FontName=s.Font, FontSize=s.FontSize, Color=s.FontColor, ...
        Interpreter="tex", Clipping="on");
    % Plain text unless a box was asked for.
    if isfield(n, "box") && ~isempty(n.box) && n.box
        t.BackgroundColor = [1 1 1]; t.EdgeColor = [0.55 0.57 0.62]; t.Margin = 4;
    end
    % Turned, if it was (degrees, anticlockwise).
    if isfield(n, "angle") && ~isempty(n.angle) && isfinite(n.angle) && n.angle ~= 0
        t.Rotation = n.angle;
    end
end
end

function drawShapes(shapes, axs, s)
%DRAWSHAPES  The shapes added on the figure (arrows, lines, rectangles,
%   ellipses), on the main plot, in data units (raman.figures.drawShape).
if isempty(shapes) || isempty(axs), return, end
ax = axs(1);
if ~isgraphics(ax), return, end
ax.XLimMode = "manual"; ax.YLimMode = "manual";     % a shape does not stretch the axes
hold(ax, "on");
for k = 1:numel(shapes)
    raman.figures.drawShape(ax, shapes(k), k, s.FontColor, s.LineWidth);
end
hold(ax, "off");
end

function out = drawCombine(st, parent)
%DRAWCOMBINE  Figures saved earlier, as one: panels side by side, one above
%   the other or in a grid, each labelled (a), (b) ...; others as insets
%   in a corner of a panel. Each part is read from its MATLAB figure file
%   (<name>.fig, which Save figure writes) and copied in: lines, points,
%   limits, labels, colour bar, legend, so the Style tab then dresses
%   every part alike.
out = blank();
C = st.data;
P = C.parts;
if isempty(P), error("raman:figures:nothingToCombine", ...
        "Tick the saved figures to combine (the Data tab)."); end
isPanel = [P.role] == "panel";
panels = P(isPanel); insets = P(~isPanel);
n = numel(panels);
if n == 0, error("raman:figures:noPanel", "Make at least one of the ticked figures a panel."); end
switch st.layout
    case "column", r = n; c = 1;
    case "grid",   c = ceil(sqrt(n)); r = ceil(n / c);
    otherwise,     r = 1; c = n;
end
tl = tiledlayout(parent, r, c, Padding="compact", TileSpacing="compact");
axs = gobjects(1, n);
names = strings(0, 1); roles = strings(0, 1);
for k = 1:n
    ax = nexttile(tl);
    copySaved(panels(k).file, ax);
    axs(k) = ax;
    names(end+1, 1) = panels(k).name; roles(end+1, 1) = "panel " + panelLabel(k, C.labelStyle); %#ok<AGROW>
    lab = panelLabel(k, C.labelStyle);
    if strlength(lab) > 0
        text(ax, 0.03, 0.97, lab, Units="normalized", VerticalAlignment="top", ...
            FontWeight="bold", FontName=st.style.Font, FontSize=st.style.FontSize + 1, ...
            Color=st.style.FontColor, Tag="rs:panel" + k);
    end
end
% Insets: placed once the panels have their size, in a corner of their panel.
iax = gobjects(1, 0);
if ~isempty(insets)
    drawnow
    pp = getpixelposition(parent, true);
    for k = 1:numel(insets)
        q = insets(k);
        h = min(max(round(q.host), 1), n);
        hp = getpixelposition(axs(h), true);
        hp = [(hp(1:2) - pp(1:2)) ./ pp(3:4), hp(3:4) ./ pp(3:4)];     % normalized in PARENT
        sz = min(max(q.size, 0.15), 0.7); m = 0.05;
        w = sz * hp(3); hh = sz * hp(4);
        switch q.corner
            case "top left",     x = hp(1) + m*hp(3) + 0.06*hp(3); y = hp(2) + hp(4)*(1 - m) - hh;
            case "bottom left",  x = hp(1) + m*hp(3) + 0.06*hp(3); y = hp(2) + m*hp(4) + 0.08*hp(4);
            case "bottom right", x = hp(1) + hp(3)*(1 - m) - w;    y = hp(2) + m*hp(4) + 0.08*hp(4);
            otherwise,           x = hp(1) + hp(3)*(1 - m) - w;    y = hp(2) + hp(4)*(1 - m) - hh;
        end
        a = axes(parent, Units="normalized", Position=[x y w hh], Tag="rs:inset" + k);
        copySaved(q.file, a);
        iax(end+1) = a; %#ok<AGROW>
        names(end+1, 1) = q.name; roles(end+1, 1) = "inset in " + panelLabel(h, "(a)"); %#ok<AGROW>
    end
end
out.axes = [axs iax];
out.main = gobjects(0);          % labels and legends are the parts' own
out.layout = tl; out.bottom = axs(end);
out.data = table(names, roles, VariableNames=["Figure" "As"]);
end

function lab = panelLabel(k, style)
%PANELLABEL  "(a)", "a", "A", "(A)" or "" for panel K.
letter = char('a' + k - 1);
switch string(style)
    case "a",   lab = string(letter);
    case "A",   lab = string(upper(letter));
    case "(A)", lab = "(" + upper(letter) + ")";
    case "none", lab = "";
    otherwise,  lab = "(" + letter + ")";
end
end

function copySaved(file, ax)
%COPYSAVED  The main plot of the saved MATLAB figure FILE copied into AX:
%   what is drawn, the limits and scales, the labels, the colour map, a
%   colour bar and a legend if it had them.
if ~isfile(file)
    error("raman:figures:noFig", "%s is missing: save that figure again " + ...
        "(Save figure writes the .fig the combination is made from).", file);
end
f = openfig(file, "invisible");
cleanup = onCleanup(@() delete(f));
A = findobj(f, "Type", "axes");
A = A(~strcmp(get(A, "Tag"), "legend") & ~arrayfun(@(a) startsWith(string(a.Tag), "rs:inset"), A));
if isempty(A), error("raman:figures:noAxes", "%s has no plot in it.", file); end
% The largest axes is the main plot.
area = arrayfun(@(a) prod(a.Position(3:4)), A);
[~, i] = max(area); src = A(i);
kids = allchild(src);
kids = kids(~arrayfun(@(h) isa(h, "matlab.graphics.primitive.Text") && ...
    startsWith(string(h.Tag), "rs:panel"), kids));
copyobj(kids, ax);
ax.XLim = src.XLim; ax.YLim = src.YLim;
ax.XScale = src.XScale; ax.YScale = src.YScale; ax.XDir = src.XDir;
ax.Box = src.Box;
xlabel(ax, src.XLabel.String, Interpreter=src.XLabel.Interpreter);
ylabel(ax, src.YLabel.String, Interpreter=src.YLabel.Interpreter);
if ~isempty(src.Title.String), title(ax, src.Title.String, Interpreter=src.Title.Interpreter); end
try, colormap(ax, colormap(src)); clim(ax, clim(src)); catch, end
cb = findobj(f, "Type", "colorbar");
if ~isempty(cb)
    c = colorbar(ax);
    c.Label.String = cb(1).Label.String; c.Title.String = cb(1).Title.String;
end
lg = findobj(f, "Type", "legend");
if ~isempty(lg) && strcmp(lg(1).Visible, "on")
    legend(ax, Location=lg(1).Location, Box=lg(1).Box);
end
end

function st = withLabels(st)
%WITHLABELS  What each trace is called on the figure (see SHOWNNAME).
if ~ismember(st.kind, ["spectra" "peaks"]) || isempty(st.data), return, end
for k = 1:numel(st.data)
    st.data(k).label = shownName(st.data(k).name, st.labels);
end
end

function s = shownName(n, L)
%SHOWNNAME  Your name for a trace if you gave one, exactly as typed;
%   otherwise its own name, with any underscore kept an underscore.
s = rename(n, L.Rename);
if s == string(n) && L.Interpreter ~= "none", s = replace(s, "_", "\_"); end
end

function n = rename(n, R)
n = string(n);
if isempty(R), return, end
i = find(string(R(:,1)) == n, 1);
if ~isempty(i) && strlength(strtrim(string(R{i,2}))) > 0, n = string(R{i,2}); end
end

function c = fillColour(col, s)
c = col;
if s.FillColorMode == "one", c = s.FillColor; end
end

function problems = applyExtra(E, parent, out)
%APPLYEXTRA  Your own settings: any property of any part, as MATLAB names it.
%   E is a cell (or table) of Part, Property, Value. Value is read as MATLAB
%   ([1 0 0], 'none', 0.5, "on"...) and, failing that, taken as text.
problems = strings(1,0);
if isempty(E), return, end
if istable(E), E = table2cell(E); end
for i = 1:size(E, 1)
    part = string(E{i,1}); prop = strtrim(string(E{i,2})); raw = string(E{i,3});
    if strlength(prop) == 0, continue, end
    v = valueOf(raw);
    h = partsOf(part, parent, out);
    if isempty(h)
        problems(end+1) = part + ": there is none on this figure"; %#ok<AGROW>
        continue
    end
    try
        set(h, char(prop), v);
    catch ME
        problems(end+1) = part + " " + prop + ": " + ME.message; %#ok<AGROW>
    end
end
end

function v = valueOf(raw)
%VALUEOF  A value typed as MATLAB would read it, else the text itself.
%   Only literals are read (numbers, vectors, quoted text, true/false)
%   so a typed value can never run code.
t = strtrim(raw);
if t == "true", v = true; return, end
if t == "false", v = false; return, end
if startsWith(t, ["'" '"']) && strlength(t) >= 2
    v = extractBetween(t, 2, strlength(t) - 1); return
end
n = str2num(char(t), Evaluation="restricted"); %#ok<ST2NM>
if ~isempty(n), v = n; else, v = char(t); end
end

function h = partsOf(part, parent, out)
ax = out.axes;
h = [];
if isempty(ax) && ~ismember(part, ["figure" "layout"]), return, end
switch part
    case "axes",        h = ax;
    case "lines",       h = findobj(parent, Type="line");
    case "error bars",  h = findobj(parent, Type="errorbar");
    case "fills",       h = [findobj(parent, Type="patch"); findobj(parent, Type="area")];
    case "text",        h = findobj(parent, Type="text");
    case "legend",      h = findobj(parent, Type="legend");
    case "colour bar",  h = findobj(parent, Type="colorbar");
    case "title"
        h = [ax.Title];
        if ~isempty(out.layout) && isprop(out.layout, "Title"), h = [h out.layout.Title]; end
    case "x label",     h = [ax.XLabel];
    case "y label",     h = [ax.YLabel];
    case "x axis",      h = [ax.XAxis];
    case "y axis",      h = [ax.YAxis];
    case "layout",      h = out.layout;
    case "figure",      h = parent;
end
end
