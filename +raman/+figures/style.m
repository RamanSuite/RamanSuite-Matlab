function style(ax, opts)
%STYLE  Apply the journal axis style used throughout this project.
%
%   raman.figures.style(ax) sets the font, tick direction, minor ticks, box
%   and line widths that the PRB-style figures in this project use, so every
%   recipe produces the same-looking axes and a one-off plot can be brought
%   into line with one call.
%
%   Options (all with the project defaults)
%     Font        "Times New Roman"
%     FontSize    11
%     LabelSize   12
%     LineWidth   1.0      the axis box
%     TickDir     "in"
%     MinorTicks  true
%     TickLength  0.022
%     Box         true
%     Grid        false       off, as in the published figures
%     Bold        false       bold axis numbers, as in some of the panels here
%
%   It also makes the figure's labels and legend draggable with the mouse
%   (raman.figures.draggable).
%
%   Fonts are not guaranteed present on every machine; a missing one silently
%   falls back to the default, which is MATLAB's behaviour and not worth
%   fighting.
%
%   See also raman.figures.export, raman.figures.waterfall

arguments
    ax = gca
    opts.Font (1,1) string = "Times New Roman"
    opts.FontSize (1,1) double = 11
    opts.LabelSize (1,1) double = 12
    opts.LineWidth (1,1) double = 1.0
    opts.TickDir (1,1) string = "in"
    opts.MinorTicks (1,1) logical = true
    opts.TickLength (1,1) double = 0.022
    opts.Box (1,1) logical = true
    opts.Grid (1,1) logical = false
    opts.Bold (1,1) logical = false
end

for a = reshape(ax, 1, [])
    if ~isgraphics(a), continue, end
    a.FontName = opts.Font;
    a.FontSize = opts.FontSize;
    a.LineWidth = opts.LineWidth;
    a.TickDir = char(opts.TickDir);
    a.TickLength = [opts.TickLength opts.TickLength];
    a.Box = onOff(opts.Box);
    a.Layer = "top";
    a.XMinorTick = onOff(opts.MinorTicks);
    a.YMinorTick = onOff(opts.MinorTicks);
    a.XGrid = onOff(opts.Grid);
    a.YGrid = onOff(opts.Grid);
    if opts.Bold
        a.FontWeight = "bold";
    end
    for lab = [a.XLabel a.YLabel a.Title]
        if isgraphics(lab)
            lab.FontName = opts.Font;
            lab.FontSize = opts.LabelSize;
        end
    end
    lg = get(a, "Legend");
    if ~isempty(lg) && isgraphics(lg)
        lg.FontName = opts.Font;
        lg.FontSize = max(opts.FontSize - 1, 6);
        lg.Box = "off";
    end
    % Its labels and legend can be dragged with the mouse (once per window)
    raman.figures.draggable(ancestor(a, "figure"));
end
end

function s = onOff(tf)
if tf, s = "on"; else, s = "off"; end
end
