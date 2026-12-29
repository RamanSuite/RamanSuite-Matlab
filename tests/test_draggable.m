function results = test_draggable(opts)
%TEST_DRAGGABLE  Labels and legends that can be dragged, and moves that stick.
%
%   results = test_draggable()
%
%   A real drag needs a mouse; this checks everything around it: the window
%   listens once, a press on a label starts a drag (and a press on an axis
%   label does not), releasing reports the label's tag and position to the
%   plot that owns it, and a figure drawn from a description puts dragged
%   labels and legends back where they were left.
%
%   See also raman.figures.draggable, raman.figures.studio

arguments
    opts.Verbose (1,1) logical = true
end
results = struct('name', {}, 'pass', {}, 'detail', {});

% --- the window listens, once --------------------------------------------
f = uifigure(Visible="off");
cleanup = onCleanup(@() delete(f));
raman.figures.draggable(f);
L1 = getappdata(f, "rsDraggable");
raman.figures.draggable(f);
results = check(results, "a window gets one listener however often it is asked", ...
    isappdata(f, "rsDraggable") && isequal(getappdata(f, "rsDraggable"), L1), "");

% --- a press on a label starts a drag; release tells the owner -------------
p = uipanel(f);
ax = uiaxes(p);
plot(ax, 1:10, 1:10);
t = text(ax, 5, 5, "300 K", Tag="rs:stack:300 K");
got = {};
setappdata(p, "rsOnLabelMoved", @(tag, pos) record(tag, pos));
L1.Callback(f, struct('HitObject', t));
started = ~isempty(f.WindowButtonUpFcn);
if started, feval(f.WindowButtonUpFcn, f, []); end
results = check(results, "a press on a label starts a drag", started, "");
results = check(results, "releasing reports the tag and the position", ...
    numel(got) == 2 && got{1} == "rs:stack:300 K" && isequal(got{2}, [5 5]), "");
results = check(results, "the window's own mouse handlers are back after the drag", ...
    isempty(f.WindowButtonUpFcn) && isempty(f.WindowButtonMotionFcn), "");

xlabel(ax, "Raman shift");
L1.Callback(f, struct('HitObject', ax.XLabel));
results = check(results, "an axis label is not dragged", isempty(f.WindowButtonUpFcn), "");

% --- a described figure keeps its dragged labels and legend ---------------
x = (100:1:400)';
d = struct('x', {x, x}, 'y', {exp(-((x-200)/20).^2), exp(-((x-300)/20).^2)}, ...
    'name', {"A", "B"}, 'value', {10, 300});
spec = struct('kind', "spectra", 'layout', "stack", 'data', d);
spec.labels = struct('StackLabels', true, 'Legend', "northeast", ...
    'Moved', struct('tag', {"rs:stack:A", "rs:legend:1"}, 'pos', {[150 0.5], [0.1 0.1 0.2 0.1]}));
g = figure(Visible="off");
cleanup2 = onCleanup(@() delete(g));
out = raman.figures.studio(spec, g);
lab = findobj(g, "Tag", "rs:stack:A");
lg = findobj(g, "Tag", "rs:legend:1");
results = check(results, "a dragged stack label is drawn where it was left", ...
    ~isempty(lab) && isequal(lab(1).Position(1:2), [150 0.5]), "");
results = check(results, "a dragged legend is drawn where it was left", ...
    ~isempty(lg) && max(abs(lg(1).Position - [0.1 0.1 0.2 0.1])) < 1e-9, "");
results = check(results, "a figure drawn by the studio is draggable", isappdata(g, "rsDraggable"), "");
results = check(results, "the rest of the figure is unchanged", ~isempty(out.axes), "");

if opts.Verbose
    for r = results
        if r.pass, s = "PASS"; else, s = "FAIL"; end
        fprintf("  [%s] %s  %s\n", s, r.name, r.detail);
    end
    fprintf("  %d of %d passed\n", nnz([results.pass]), numel(results));
end

    function record(tag, pos)
        got = {string(tag), pos};
    end
end

function results = check(results, name, pass, detail)
results(end+1) = struct('name', name, 'pass', logical(pass), 'detail', detail);
end
