function [ax, data] = fitPanel(R, opts)
%FITPANEL  One spectral fit as a publication panel: data, components, residual.
%
%   [ax, data] = raman.figures.fitPanel(R) draws the fit above its residual,
%   styled like the rest of the figures, and returns the numbers plotted.
%
%   Options
%     Components  true (default) draws each term as a dashed line
%     OnBackground true (default) stands each peak on the background terms
%                 rather than on zero. Display only: the CSV in DATA keeps
%                 every term as fitted, one column each
%     Residual    true (default) puts the residual in a strip underneath
%     Range       [lo hi] to show (default: what was fitted)
%     Fill        true shades under each peak, which reads better in print
%                 when the components overlap heavily
%     Title       "<auto>" writes the name and R^2; "" leaves it blank
%     Figure      an existing figure to draw into
%
%   Example
%       [ax, d] = raman.figures.fitPanel(F.get(1), Fill=true);
%       raman.figures.export(ax(1), "out/Fit_11K", Data=d, Resolution=1200);
%
%   See also raman.fit.Result, raman.figures.export, raman.figures.style

arguments
    R (1,1) raman.fit.Result
    opts.Components (1,1) logical = true
    opts.OnBackground (1,1) logical = true
    opts.Residual (1,1) logical = true
    opts.Range (1,2) double = [NaN NaN]
    opts.Fill (1,1) logical = false
    opts.Title (1,1) string = "<auto>"
    opts.Figure = []
    opts.Axes = []
    opts.Colormap (1,1) string = "lines"
    opts.Oversample (1,1) double = 6
end

if ~isempty(opts.Axes)
    % Drawn into axes someone else owns, a preview pane, or a panel of a
    % larger layout. One axes means no room for the residual strip.
    ax = opts.Axes;
    if numel(ax) < 2, opts.Residual = false; end
    cla(ax(1));
    if numel(ax) > 1, cla(ax(2)); end
else
    fig = opts.Figure;
    if isempty(fig) || ~isgraphics(fig)
        fig = figure(Color="w", Units="inches", Position=[1 1 5.4 4.4]);
        raman.app.ui.Theme.claim(fig, "light");
    else
        clf(fig);
    end
    if opts.Residual
        tl = tiledlayout(fig, 4, 1, TileSpacing="tight", Padding="compact");
        ax = [nexttile(tl, 1, [3 1]), nexttile(tl, 4)];
    else
        ax = axes(fig); %#ok<LAXES>
    end
end

rng = opts.Range;
if any(isnan(rng)), rng = R.Range; end
xf = linspace(rng(1), rng(2), max(600, opts.Oversample*numel(R.x)))';
Yt = R.Model.evalTerms(R.P, xf);
yt = sum(Yt, 2);
floors = zeros(size(Yt));
if opts.OnBackground, [Yt, ~, floors] = R.Model.displayTerms(Yt, xf); end
isBg = R.Model.kindMask("background");

a = ax(1);
hold(a, "on")
if opts.Components && size(Yt,2) > 1
    cmap = raman.figures.colours(opts.Colormap, size(Yt,2));
    for k = 1:size(Yt,2)
        if opts.Fill
            floorY = floors(:,k);
            if isBg(k), floorY = zeros(size(xf)); end
            kk = isfinite(Yt(:,k)) & isfinite(floorY);   % a peak's own extent
            fill(a, [xf(kk); flipud(xf(kk))], [Yt(kk,k); flipud(floorY(kk))], cmap(k,:), ...
                FaceAlpha=0.18, EdgeColor="none", HandleVisibility="off");
        end
        plot(a, xf, Yt(:,k), "--", LineWidth=1.0, Color=cmap(k,:));
    end
end
plot(a, R.x, R.y, "o", MarkerSize=3.2, MarkerEdgeColor=[0.35 0.35 0.4], ...
    LineWidth=0.5);
plot(a, xf, yt, "-", LineWidth=1.8, Color=[0.85 0.15 0.15]);
hold(a, "off")
ylabel(a, R.YName);
xlim(a, rng);
ttl = opts.Title;
if ttl == "<auto>"
    ttl = sprintf("%s   R^2 = %.5f", R.Name, R.GOF.R2);
end
if strlength(ttl) > 0, title(a, ttl, Interpreter="none"); end

if opts.Residual
    b = ax(2);
    hold(b, "on")
    plot(b, R.x, R.Residual, "-", LineWidth=0.9, Color=[0.2 0.4 0.7]);
    yline(b, 0, Color=[0.6 0.6 0.6]);
    hold(b, "off")
    ylabel(b, "residual");
    xlabel(b, R.XName);
    xlim(b, rng);
    a.XTickLabel = [];
    linkaxes(ax, "x");
else
    xlabel(a, R.XName);
end

raman.figures.style(ax);

% ---- numbers behind the panel ------------------------------------------
D = table(R.x, R.y, R.yFit, R.Residual, ...
    VariableNames=["x" "y" "y_fit" "residual"]);
labels = R.Model.labels;
Tx = R.Model.evalTerms(R.P, R.x);
for k = 1:numel(labels)
    D.(matlab.lang.makeValidName(labels(k))) = Tx(:,k);
end
data = struct("curve", D, "parameters", R.paramTable(), "peaks", R.peakTable());
end
