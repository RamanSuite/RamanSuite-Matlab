function draggable(fig)
%DRAGGABLE  Let every label and legend in a window be dragged with the mouse.
%
%   raman.figures.draggable(FIG) makes any text label placed in a plot (the
%   names beside stacked spectra, the values beside a waterfall, equations,
%   notes) and any legend in window FIG movable: press on it, drag, release.
%   Axis titles and axis labels stay where MATLAB puts them. It works for every
%   plot the window draws now or later, because it listens to the window, not
%   to the objects; calling it again on the same window does nothing.
%
%   Double-click a label to put it back where it was drawn.
%
%   KEEPING A MOVE.  A plot that is redrawn from a description (the Figures
%   stage) remembers moves: label it with a Tag starting "rs:", and give one of
%   its containers an application-data callback
%
%       setappdata(panel, "rsOnLabelMoved", @(tag, pos) ...)
%
%   which is called on release with the object's Tag and its new position;
%   [x y] in data units for a label, the normalized [x y w h] for a legend,
%   or with [] after a double-click, to forget the move.
%
%   See also raman.figures.studio, raman.app.FiguresStage

if isempty(fig) || ~isgraphics(fig) || isappdata(fig, "rsDraggable"), return, end
L = addlistener(fig, "WindowMousePress", @(src, ev) press(src, ev));
setappdata(fig, "rsDraggable", L);
end

% =========================================================================
function press(fig, ev)
h = [];
try, h = ev.HitObject; catch, end
if isempty(h) || ~isgraphics(h), h = fig.CurrentObject; end
if isempty(h) || ~isgraphics(h), return, end
% A label's text may be hit as its primitive; climb to the text or legend.
t = ancestor(h, ["text" "legend"]);
if isempty(t), return, end
if isa(t, "matlab.graphics.primitive.Text")
    ax = ancestor(t, "axes");
    if isempty(ax) || isAxisLabel(t, ax), return, end
end

if fig.SelectionType == "open"         % double-click: back where it was drawn
    putBack(t); return
end

d = struct('obj', t, 'fig', fig, 'motion', {fig.WindowButtonMotionFcn}, ...
    'up', {fig.WindowButtonUpFcn}, 'ax', [], 'interactions', []);
if isa(t, "matlab.graphics.primitive.Text")
    d.ax = ancestor(t, "axes");
    d.interactions = d.ax.Interactions;
    d.ax.Interactions = [];            % pan must not fight the drag
    if ~isappdata(t, "rsHome"), setappdata(t, "rsHome", t.Position); end
    t.Units = "data";
    d.start = t.Position;
    d.cp = d.ax.CurrentPoint(1, 1:2);
else
    if ~isappdata(t, "rsHome"), setappdata(t, "rsHome", {t.Location, t.Position}); end
    t.Units = fig.Units;                % so a move of the mouse is a move of the legend
    d.start = t.Position;
    d.cp = fig.CurrentPoint;
end
fig.WindowButtonMotionFcn = @(~,~) move(d);
fig.WindowButtonUpFcn = @(~,~) release(d);
end

function move(d)
t = d.obj;
if ~isgraphics(t), return, end
if isa(t, "matlab.graphics.primitive.Text")
    cp = d.ax.CurrentPoint(1, 1:2);
    p = d.start;
    p(1) = along(d.ax.XScale, d.start(1), d.cp(1), cp(1));
    p(2) = along(d.ax.YScale, d.start(2), d.cp(2), cp(2));
    t.Position = p;
else
    p = d.start;
    p(1:2) = d.start(1:2) + (d.fig.CurrentPoint - d.cp);
    t.Position = p;
end
drawnow limitrate
end

function v = along(scale, v0, c0, c)
% Linear axes move by the difference; log axes by the ratio.
if scale == "log" && v0 > 0 && c0 > 0 && c > 0, v = v0 * c / c0;
else, v = v0 + (c - c0);
end
end

function release(d)
fig = d.fig;
fig.WindowButtonMotionFcn = d.motion;
fig.WindowButtonUpFcn = d.up;
t = d.obj;
if ~isempty(d.ax) && isgraphics(d.ax), d.ax.Interactions = d.interactions; end
if ~isgraphics(t), return, end
if isa(t, "matlab.graphics.primitive.Text")
    pos = t.Position(1:2);
else
    t.Units = "normalized";
    pos = t.Position;
end
tellOwner(t, pos);
end

function putBack(t)
if isappdata(t, "rsHome")
    home = getappdata(t, "rsHome");
    if iscell(home)                     % a legend: its own placement again
        if home{1} == "none", t.Position = home{2}; else, t.Location = home{1}; end
    else
        t.Position = home;
    end
    rmappdata(t, "rsHome");
end
tellOwner(t, []);
end

function tellOwner(t, pos)
% Tell whoever redraws this plot from a description, if anyone does.
tag = string(t.Tag);
if ~startsWith(tag, "rs:"), return, end
p = t.Parent;
while ~isempty(p) && isgraphics(p)
    if isappdata(p, "rsOnLabelMoved")
        f = getappdata(p, "rsOnLabelMoved");
        f(tag, pos);
        return
    end
    p = p.Parent;
end
end

function tf = isAxisLabel(t, ax)
tf = false;
for n = ["Title" "Subtitle" "XLabel" "YLabel" "ZLabel"]
    if isprop(ax, n) && isequal(ax.(n), t), tf = true; return, end
end
end
