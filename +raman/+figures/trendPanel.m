function [ax, data] = trendPanel(source, term, quantity, opts)
%TRENDPANEL  A fitted quantity against temperature, with its physics fit.
%
%   [ax, data] = raman.figures.trendPanel(K, "p1", "Centre", Fit=R)
%
%   Draws the tracked points with their error bars and, when a physics fit is
%   supplied, its curve: SOLID over the range that was actually fitted and
%   DOTTED outside it. That distinction is the whole point of the panel, an
%   anharmonic fit made above 175 K and drawn as one continuous line down to
%   10 K silently claims a measurement that was never made.
%
%   Accepts a raman.peaks.Tracks, a table, or plain vectors, exactly as the
%   raman.physics functions do.
%
%   Options
%     Fit         a raman.fit.Result from raman.physics.* to draw over the data
%     Band        true (default) shades the data +/- their error, as in the
%                 earlier shift and linewidth figures
%     Extrapolate true (default) continues the fit curve dotted beyond its range
%     ShowFlagged true (default) marks rows raman.peaks.track distrusted
%     Colour      marker colour
%     Axes, Marker, MarkerSize
%
%   Example
%       R = raman.physics.anharmonic(K, "p1", "Centre", Range=[175 300]);
%       [ax, d] = raman.figures.trendPanel(K, "p1", "Centre", Fit=R);
%       raman.figures.export(ax, "out/P1_shift", Data=d);
%
%   See also raman.physics.anharmonic, raman.figures.export

arguments
    source
    term = ""
    quantity (1,1) string = "Centre"
    opts.Fit = []
    % Off by default: a shaded envelope reads as a confidence band on a
    % model, and this is measured scatter. The error bars say it, and the
    % line joins the points, which is how a measured series is usually drawn.
    opts.Band (1,1) logical = false
    opts.Join (1,1) string = "-"        % how the points are joined; "none" to separate them
    opts.Extrapolate (1,1) logical = true
    opts.ShowFlagged (1,1) logical = true
    opts.Colour (1,3) double = [0.10 0.35 0.75]
    opts.FitColour (1,3) double = [0 0 0]
    opts.Marker (1,1) string = "o"
    opts.MarkerSize (1,1) double = 6
    opts.Axes = []
    opts.Errors (:,1) double = []
    opts.DropFlagged (1,1) logical = false
end

[x, y, e, label] = raman.physics.pullCurve(source, term, quantity, ...
    Errors=opts.Errors, DropFlagged=opts.DropFlagged);

ax = opts.Axes;
if isempty(ax)
    f = figure(Color="w", Units="inches", Position=[1 1 5.0 3.9]);
    raman.app.ui.Theme.claim(f, "light");
    ax = axes(f); %#ok<LAXES>
end
% Not cla: the band and the extrapolations below are drawn with their handles
% hidden so they stay out of the legend, and cla deletes only children whose
% handles are visible. Drawing twice into one axes would otherwise leave the
% first attempt's band and dotted tails underneath the second.
delete(allchild(ax));
ax.XLimMode = "auto"; ax.YLimMode = "auto";
hold(ax, "on")

% ---- error band ---------------------------------------------------------
if opts.Band && any(isfinite(e) & e > 0)
    ee = e; ee(~isfinite(ee)) = 0;
    fx = [x; flipud(x)];
    fy = [y + ee; flipud(y - ee)];
    fill(ax, fx, fy, opts.Colour, FaceAlpha=0.18, EdgeColor="none", ...
        HandleVisibility="off");
end

% ---- the points ---------------------------------------------------------
% Markers, error bars, and a light line joining them: the way a measured
% series is conventionally drawn. The line is there to lead the eye along
% the sequence, so it is thinner than the fitted curve and cannot be
% mistaken for one.
if any(isfinite(e) & e > 0)
    hData = errorbar(ax, x, y, e, LineStyle=char(opts.Join), ...
        Marker=char(opts.Marker), ...
        MarkerSize=opts.MarkerSize, Color=opts.Colour*0.6, ...
        MarkerFaceColor=opts.Colour, LineWidth=1.0, CapSize=4);
else
    hData = plot(ax, x, y, LineStyle=char(opts.Join), Marker=char(opts.Marker), ...
        MarkerSize=opts.MarkerSize, Color=opts.Colour*0.6, ...
        MarkerFaceColor=opts.Colour, LineWidth=1.0);
end

% ---- flagged points -----------------------------------------------------
if opts.ShowFlagged && isa(source, "raman.peaks.Tracks")
    K = source;
    t = string(term);
    if strlength(t) == 0, t = K.terms(1); end
    bad = K.Data.Term == t & (K.Data.Flag | K.Excluded);
    if any(bad) && strlength(K.Var) > 0
        plot(ax, K.Data.(K.Var)(bad), K.Data.(quantity)(bad), "x", ...
            MarkerSize=10, LineWidth=1.4, Color=[0.85 0.2 0.2], ...
            DisplayName="flagged");
    end
end

% ---- the fit ------------------------------------------------------------
data = table(x, y, e, VariableNames=["x" "y" "y_err"]);
if ~isempty(opts.Fit)
    R = opts.Fit;
    if ~isa(R, "raman.fit.Result")
        error("raman:figures:badFit", ...
            "Fit must be a raman.fit.Result from raman.physics.*; got a %s.", ...
            class(R));
    end
    lo = R.Range(1); hi = R.Range(2);
    xin = linspace(lo, hi, 400)';
    plot(ax, xin, R.eval(xin), "-", LineWidth=1.8, Color=opts.FitColour, ...
        DisplayName="fit");
    if opts.Extrapolate
        if min(x) < lo
            xe = linspace(min(x), lo, 200)';
            plot(ax, xe, R.eval(xe), ":", LineWidth=1.8, ...
                Color=opts.FitColour, HandleVisibility="off");
        end
        if max(x) > hi
            xe = linspace(hi, max(x), 200)';
            plot(ax, xe, R.eval(xe), ":", LineWidth=1.8, ...
                Color=opts.FitColour, HandleVisibility="off");
        end
    end
    data.y_fit = R.eval(x);
    data.InFitRange = x >= lo & x <= hi;
end
hold(ax, "off")

xv = "Temperature (K)";
if isa(source, "raman.peaks.Tracks") && strlength(source.Var) > 0
    xv = source.Var;
    if xv == "Temperature", xv = "Temperature (K)"; end
end
xlabel(ax, xv);
ylabel(ax, raman.physics.axisLabel(quantity, raman.physics.targetFor(quantity)));
if strlength(label) > 0
    title(ax, label, Interpreter="none");
end
raman.figures.style(ax);
uistack(hData, "top");

if ~isempty(opts.Fit)
    p = raman.physics.paramStruct(opts.Fit);
    data.Properties.UserData = p;
end
end
