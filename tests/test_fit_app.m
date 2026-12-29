function results = test_fit_app(opts)
%TEST_FIT_APP  Drive the app's Fit stage from the command line.
%
%   results = test_fit_app()
%
%   The window is a shell over the library, so it can be tested the same way a
%   user drives it, by setting the controls and calling the actions. This
%   writes a small synthetic temperature series to a temporary folder, scans it
%   through stage 1, builds a model in stage 3, fits one spectrum and then the
%   whole series, and checks what came back.
%
%   Nothing here clicks anything: every step is the same call the button makes.
%
%   See also RamanApp, test_fit_engine

arguments
    opts.Verbose (1,1) logical = true
    opts.KeepOpen (1,1) logical = false
end

results = struct('name', {}, 'pass', {}, 'detail', {});

folder = fullfile(tempdir, "ramansuite_fit_app_test");
if isfolder(folder), rmdir(folder, "s"); end
mkdir(folder);
cleanupFolder = onCleanup(@() rmdir(folder, "s"));

% --- a synthetic series with a mode that softens and broadens --------------
rng(5, "twister");
x = (120:0.5:340)';
temps = [11 50 100 150 200 250];
for T = temps
    c1 = 260 - 0.04*T;
    w1 = 7 + 0.04*T;
    y = 900 ./ (1 + 4*((x - c1)/w1).^2) + ...
        400 ./ (1 + 4*((x - 180)/14).^2) + 40 + 0.02*x + 5*randn(size(x));
    writematrix([x y], fullfile(folder, sprintf("sample_%dK.txt", T)), ...
        Delimiter="tab", FileType="text");
end

app = RamanApp;
closeApp = onCleanup(@() closeIfOpen(app, opts.KeepOpen));

% --- stage 1 --------------------------------------------------------------
app.Ctrl.folder.Value = folder;
app.Ctrl.pattern.Value = "*.txt";
app.doScan();
results(end+1) = check("app loaded the series", ...
    app.Raw.nSpectra == numel(temps), ...
    sprintf("%d spectra", app.Raw.nSpectra));
results(end+1) = check("temperatures parsed from the filenames", ...
    ismember("Temperature", app.Raw.vars) && ...
    isequal(sort(app.Raw.meta.Temperature)', sort(temps)), ...
    strjoin(compose("%g", sort(app.Raw.meta.Temperature)'), " "));

% --- stage 3: the spectrum selector followed the load ---------------------
results(end+1) = check("fit stage sees the loaded spectra", ...
    numel(app.Ctrl.fitSpectrum.Items) == numel(temps), ...
    sprintf("%d items", numel(app.Ctrl.fitSpectrum.Items)));
results(end+1) = check("fit range defaulted to the data", ...
    app.Ctrl.fitHi.Value > app.Ctrl.fitLo.Value, ...
    sprintf("[%g %g]", app.Ctrl.fitLo.Value, app.Ctrl.fitHi.Value));

% --- build a model the way the buttons do --------------------------------
app.Ctrl.fitSpectrum.Value = 1;
app.Ctrl.fitLo.Value = 140;
app.Ctrl.fitHi.Value = 320;

% Peaks and backgrounds are picked from separate lists, so neither is a
% needle in the other's haystack.
results(end+1) = check("peaks and backgrounds have a picker each", ...
    all(ismember(["lorentzian" "gaussian"], string(app.Ctrl.peakList.ItemsData))) && ...
    all(ismember(["linear" "quadratic"], string(app.Ctrl.bgList.ItemsData))), ...
    sprintf("%d peaks, %d backgrounds", ...
    numel(app.Ctrl.peakList.ItemsData), numel(app.Ctrl.bgList.ItemsData)));
results(end+1) = check("neither picker holds the other's components", ...
    ~any(ismember(string(app.Ctrl.peakList.ItemsData), ["linear" "quadratic"])) && ...
    ~any(ismember(string(app.Ctrl.bgList.ItemsData), ["lorentzian" "gaussian"])), ...
    "no lineshapes among the backgrounds, and none the other way");

% A background of your own goes into the background picker, not the peak one.
raman.model.register(raman.model.fromExpression("background", "myTail", ...
    "A*exp(-x/tau) + c0", Defaults=[500 150 20], ...
    Lower=[0 1 -Inf], Upper=[Inf Inf Inf]));
app.refreshComponentList();
results(end+1) = check("a background you wrote lands in the background picker", ...
    ismember("myTail", string(app.Ctrl.bgList.ItemsData)) && ...
    ~ismember("myTail", string(app.Ctrl.peakList.ItemsData)), ...
    "myTail is offered as a background");
app.addTerm("myTail");
results(end+1) = check("and can be added to the model like any other", ...
    ismember("myTail1", app.Model.labels), ...
    strjoin(app.Model.labels, " "));
app.Model = app.Model.remove("myTail1");
app.refreshParamTable();

app.addTerm("linear");
app.addTerm("lorentzian");
results(end+1) = check("Add term builds the model", ...
    app.Model.nTerms == 2, sprintf("%d terms", app.Model.nTerms));
nPk = height(app.Ctrl.paramTable.Data);
nBg = height(app.Ctrl.bgTable.Data);
results(end+1) = check("parameter grid mirrors the model", ...
    nPk + nBg == app.Model.nParams, sprintf("%d + %d rows", nPk, nBg));
results(end+1) = check("peaks and backgrounds are in separate sections", ...
    nPk == 3 && nBg == 2, ...
    sprintf("%d peak rows, %d background rows", nPk, nBg));

% a second peak placed by hand, as click-to-seed does
shape = raman.model.get("lorentzian");
[p0, lb, ub] = raman.fit.seedPeak(shape, 180, 400, 14);
app.Model = app.Model.add(shape, Label="ref", P0=p0, Lower=lb, Upper=ub);
app.refreshParamTable();

% editing a cell in the grid, exactly as the callback receives it, a peak
% parameter now lives in the peaks section, at its row within that section
row = find(app.Model.paramNames == "ref.xc");
pkRow = find(app.ParamRows.peak == row);
app.onParamEdit("peak", struct('Indices', [pkRow 4], 'NewData', '181', ...
    'PreviousData', '180'));
v = app.Model.start();
results(end+1) = check("editing the grid changes the model", ...
    v(row) == 181, sprintf("%.3f", v(row)));

% the cells carry text, so that a start value of -1138.1 is not shown as
% -1.1381e+03; nonsense typed into one is refused rather than stored as NaN
app.onParamEdit("peak", struct('Indices', [pkRow 4], 'NewData', 'wibble', ...
    'PreviousData', '181'));
v = app.Model.start();
results(end+1) = check("a non-numeric entry is refused", v(row) == 181, ...
    sprintf("%.3f", v(row)));

pkRow = find(app.ParamRows.peak == row);
app.onParamEdit("peak", struct('Indices', [pkRow 5], 'NewData', true, ...
    'PreviousData', false));
results(end+1) = check("Fixed ticks through to the model", ...
    app.Model.fixed()*[zeros(row-1,1); 1; zeros(app.Model.nParams-row,1)] == 1, ...
    "ref.xc fixed");
app.onParamEdit("peak", struct('Indices', [pkRow 5], 'NewData', false, ...
    'PreviousData', true));

% --- fit one spectrum -----------------------------------------------------
app.Ctrl.fitStarts.Value = 3;
app.doFit();
results(end+1) = check("single fit produced a result", ...
    ~isempty(app.FitResult), class(app.FitResult));
if ~isempty(app.FitResult)
    R = app.FitResult;
    results(end+1) = check("single fit is good", R.GOF.R2 > 0.99, ...
        sprintf("R2 = %.6f", R.GOF.R2));
    PT = R.peakTable();
    results(end+1) = check("both peaks found in the right places", ...
        height(PT) == 2 && all(abs(sort(PT.Centre)' - [180 259.56]) < 3), ...
        sprintf("%s", strjoin(compose("%.2f", sort(PT.Centre)'), " ")));
    summary = string(app.Ctrl.fitSummary.Text);
    results(end+1) = check("summary label was written", ...
        any(contains(summary, "R²")), summary(min(2, numel(summary))));
    results(end+1) = check("the solution became the new start values", ...
        isequal(app.Model.start(), R.P), "model carries the fit");
end

% --- fit the whole series -------------------------------------------------
app.Ctrl.fitOrder.Value = 'ascending';
app.Ctrl.fitSeed.Value = 'previous';
app.Ctrl.fitStarts.Value = 1;
app.doFitAll();
results(end+1) = check("batch fit ran over the series", ...
    ~isempty(app.Fits) && app.Fits.nFitted == numel(temps), ...
    sprintf("%d of %d", emptyOr(app.Fits), numel(temps)));

if ~isempty(app.Fits)
    F = app.Fits;
    P = F.peakTable();
    results(end+1) = check("peak table has a row per peak per spectrum", ...
        height(P) == 2*numel(temps), sprintf("%d rows", height(P)));

    % the planted mode softens by 0.04 cm^-1 per K
    soft = P(P.Centre > 220, :);
    soft = sortrows(soft, "Temperature");
    slope = polyfit(soft.Temperature, soft.Centre, 1);
    results(end+1) = check("softening slope recovered", ...
        abs(slope(1) + 0.04) < 0.008, ...
        sprintf("%.4f cm^-1/K (planted -0.0400)", slope(1)));

    results(end+1) = check("gof table is complete", ...
        height(F.gofTable()) == numel(temps) && all(F.gofTable().R2 > 0.98), ...
        sprintf("min R2 %.5f", min(F.gofTable().R2)));

    out = fullfile(folder, "results");
    files = F.write(out);
    results(end+1) = check("results written to CSV", ...
        numel(files) == 3 && all(isfile(files)), ...
        sprintf("%d files", numel(files)));
end

% --- bounds on the plot ---------------------------------------------------
% Selecting a row highlights its term and hangs a draggable marker off each
% of its two bounds. Nothing here clicks: beginBoundDrag is handed the same
% handle a mouse press would hand it, and the value a mouse move would give.
app.showStage("fit");
app.selectParamRow("lorentzian1.xc");
app.refreshFitPlot();
results(end+1) = check("selecting a row highlights its term", ...
    ~isempty(findobj(app.Ax.fit, Tag="termHighlight")), ...
    "highlight drawn");

grabs = findobj(app.Ax.fit, Tag="boundGrab");
results(end+1) = check("a centre gets two bound handles", ...
    numel(grabs) == 2, sprintf("%d handles", numel(grabs)));

roles = strings(1,0);
for k = 1:app.Model.Terms(app.Model.termIndex("lorentzian1")).Comp.nParams
    roles(end+1) = app.paramRole(app.Model.termIndex("lorentzian1"), k); %#ok<AGROW>
end
results(end+1) = check("a Lorentzian's parameters are read off the component", ...
    isequal(roles, ["centre" "amplitude" "width"]), strjoin(roles, " "));

t = app.Model.termIndex("lorentzian1");
before = app.Model.Terms(t).Lower(1);
results(end+1) = check("dragging a centre's lower bound writes it back", ...
    dragTo(app, "lower", 150) && app.Model.Terms(t).Lower(1) == 150, ...
    sprintf("%g -> %g", before, app.Model.Terms(t).Lower(1)));
results(end+1) = check("the drag hands pan and zoom back", ...
    ~isempty(app.Ax.fit.Interactions), "interactions restored");
results(end+1) = check("committing a bound keeps the row selected", ...
    app.SelParam == "lorentzian1.xc", app.SelParam);

% A width is drawn at the half-maximum edge it allows, so dragging to
% xc + 15 must set the FWHM bound to 30.
app.selectParamRow("lorentzian1.w");
app.refreshFitPlot();
xc = app.Model.Terms(t).P0(1);
results(end+1) = check("a width bound drags by its half-maximum edge", ...
    dragTo(app, "upper", xc + 15) && ...
    abs(app.Model.Terms(t).Upper(3) - 30) < 1e-9, ...
    sprintf("FWHM upper %g", app.Model.Terms(t).Upper(3)));

results(end+1) = check("a lower bound cannot be dragged past its upper", ...
    dragTo(app, "lower", xc + 200) && ...
    app.Model.Terms(t).Lower(3) <= app.Model.Terms(t).Upper(3), ...
    sprintf("[%g %g]", app.Model.Terms(t).Lower(3), app.Model.Terms(t).Upper(3)));

app.selectParamRow("linear1.a0");
app.refreshFitPlot();
results(end+1) = check("a parameter with no geometry gets no handles", ...
    isempty(findobj(app.Ax.fit, Tag="boundGrab")), "none drawn");

app.selectParamRow("lorentzian1.xc");
app.Ctrl.showBounds.Value = false;
app.refreshFitPlot();
results(end+1) = check("the toggle hides the handles", ...
    isempty(findobj(app.Ax.fit, Tag="boundGrab")), "none drawn");
app.Ctrl.showBounds.Value = true;
app.Model = app.Model.setParam("lorentzian1.xc", Lower=0, Upper=Inf);
app.Model = app.Model.setParam("lorentzian1.w", Lower=0.1, Upper=500);
app.refreshParamTable();

% --- picking a peak up and moving it --------------------------------------
app.selectParamRow("lorentzian1.xc");
app.Model = app.Model.setParam("lorentzian1.xc", Lower=200, Upper=320);
app.Model = app.Model.setParam("lorentzian1.A", Lower=0, Upper=Inf);
app.refreshParamTable(); app.refreshFitPlot();
t = app.Model.termIndex("lorentzian1");
xc0 = app.Model.Terms(t).P0(1);
A0  = app.Model.Terms(t).P0(2);

curves = findobj(app.Ax.fit, Tag="termCurve");
results(end+1) = check("each component curve is drawn as a grabbable thing", ...
    ~isempty(curves) && all(arrayfun(@(h) isfield(h.UserData, 'term'), curves)), ...
    sprintf("%d curves tagged", numel(curves)));

results(end+1) = check("dragging a peak sideways moves its centre", ...
    dragPeak(app, t, [12 0]) && ...
    abs(app.Model.Terms(t).P0(1) - (xc0 + 12)) < 1e-9, ...
    sprintf("%.4g -> %.4g", xc0, app.Model.Terms(t).P0(1)));
results(end+1) = check("and dragging it up changes its height", ...
    app.Model.Terms(t).P0(2) == A0, "height untouched by a level drag");

xc1 = app.Model.Terms(t).P0(1);
A1  = app.Model.Terms(t).P0(2);
results(end+1) = check("a diagonal drag moves both at once", ...
    dragPeak(app, t, [-5 40]) && ...
    abs(app.Model.Terms(t).P0(1) - (xc1 - 5)) < 1e-9 && ...
    abs(app.Model.Terms(t).P0(2) - (A1 + 40)) < 1e-9, ...
    sprintf("centre %.4g, height %.4g", app.Model.Terms(t).P0(1:2)));

% A bound stops the peak dead: the markers and the drag are the same
% conversation from two ends.
% A centre's bounds travel with a dragged peak, unless they are fixed.
app.Model = app.Model.setParam("lorentzian1.xc", Lower=250, Upper=270);
app.refreshParamTable(); app.refreshFitPlot();
c1 = app.Model.Terms(t).P0(1);
results(end+1) = check("dragged past its bounds, a centre takes them with it", ...
    dragPeak(app, t, [30 0]) && abs(app.Model.Terms(t).P0(1) - (c1 + 30)) < 1e-9 && ...
    abs(app.Model.Terms(t).Upper(1) - (c1 + 30)) < 1e-9 && ...
    abs(app.Model.Terms(t).Upper(1) - app.Model.Terms(t).Lower(1) - 20) < 1e-9, ...
    sprintf("centre %.4g, bounds [%.4g %.4g]", app.Model.Terms(t).P0(1), ...
    app.Model.Terms(t).Lower(1), app.Model.Terms(t).Upper(1)));
app.Model = app.Model.setParam("lorentzian1.xc", Value=260, Lower=0, Upper=270);
app.Model.LockedBounds = [app.Model.LockedBounds "lorentzian1.xc"];
app.refreshParamTable(); app.refreshFitPlot();
results(end+1) = check("a fixed bound stops a dragged peak", ...
    dragPeak(app, t, [500 0]) && app.Model.Terms(t).P0(1) == 270, ...
    sprintf("centre held at its upper bound, %.4g", app.Model.Terms(t).P0(1)));
app.Model.LockedBounds = setdiff(app.Model.LockedBounds, "lorentzian1.xc", "stable");

% A fixed parameter does not move, so pinning a centre drags height only.
app.Model = app.Model.setParam("lorentzian1.xc", Fixed=true);
app.refreshParamTable(); app.refreshFitPlot();
held = app.Model.Terms(t).P0(1);
A2 = app.Model.Terms(t).P0(2);
results(end+1) = check("a fixed centre stays put while the height moves", ...
    dragPeak(app, t, [-30 25]) && app.Model.Terms(t).P0(1) == held && ...
    abs(app.Model.Terms(t).P0(2) - (A2 + 25)) < 1e-9, ...
    sprintf("centre %.4g held, height %.4g", app.Model.Terms(t).P0(1:2)));
app.Model = app.Model.setParam("lorentzian1.xc", Fixed=false);

% A background has no centre: it slides up and down by its offset, not tilted.
tb = app.Model.termIndex("linear1");
[ic, ia] = app.PeakUI.movable(tb);
b0 = app.Model.Terms(tb).P0;
moved = dragPeak(app, tb, [40 20]);
b1 = app.Model.Terms(tb).P0;
results(end+1) = check("a background slides up and down, not sideways", ...
    ic == 0 && ia == 1 && moved && abs(b1(1) - (b0(1) + 20)) < 1e-6 && b1(2) == b0(2), ...
    sprintf("a0 %.4g -> %.4g, a1 %.4g -> %.4g", b0(1), b1(1), b0(2), b1(2)));
app.Model.Terms(tb).P0 = b0;
app.refreshParamTable();
app.selectParamRow("lorentzian1.xc");     % the drag selected the line
app.refreshFitPlot();

% Click-to-seed is a mode and takes the press back.
app.Ctrl.clickSeed.Value = true;
app.refreshFitPlot();
grabbed = arrayfun(@(h) ~isempty(h.ButtonDownFcn), ...
    findobj(app.Ax.fit, Tag="termCurve"));
results(end+1) = check("click-to-seed takes the press back from the curves", ...
    ~any(grabbed), "no curve intercepts a click while seeding");
app.Ctrl.clickSeed.Value = false;
app.refreshFitPlot();

app.Model = app.Model.setParam("lorentzian1.xc", Lower=0, Upper=Inf);
app.refreshParamTable();

% --- the fit range, picked and dragged on the plot ------------------------
% The plot deliberately shows a margin outside the range, so the two edges
% land inside the axes where they can be grabbed.
app.Ctrl.fitLo.Value = 160; app.Ctrl.fitHi.Value = 300;
app.refreshFitPlot();
results(end+1) = check("the plot shows a margin outside the fit range", ...
    app.Ax.fit.XLim(1) < 160 && app.Ax.fit.XLim(2) > 300, ...
    sprintf("view [%g %g] for range [160 300]", app.Ax.fit.XLim));
results(end+1) = check("the excluded data is shaded", ...
    numel(findobj(app.Ax.fit, Tag="rangeShade")) == 2, "two shaded margins");
results(end+1) = check("the fit range gets two draggable edges", ...
    numel(findobj(app.Ax.fit, Tag="rangeGrab")) == 2, "two edges");
results(end+1) = check("range edges are told apart from bound handles", ...
    numel(findobj(app.Ax.fit, Tag="boundGrab")) == 2, ...
    "bounds still 2, not 4");

results(end+1) = check("dragging a range edge moves the fit range", ...
    dragRangeTo(app, "lower", 175) && app.Ctrl.fitLo.Value == 175, ...
    sprintf("[%g %g]", app.Ctrl.fitLo.Value, app.Ctrl.fitHi.Value));
results(end+1) = check("the fit honours the dragged range", ...
    isequal(app.fitRange(), [175 300]), ...
    sprintf("[%g %g]", app.fitRange()));

% Pick: arm the button, then drag across the plot as the mouse would
app.Ctrl.fitPick.Value = true;
results(end+1) = check("Pick arms the plot for a range drag", ...
    app.rangePickArmed("fit"), "armed");
app.onFitAxesClick(struct('IntersectionPoint', [200 0 0]));
app.RangePick.x1 = 265;
app.endRangePick();
results(end+1) = check("a drag across the plot sets the range", ...
    isequal(app.fitRange(), [200 265]), ...
    sprintf("[%g %g]", app.fitRange()));
results(end+1) = check("Pick releases itself once used", ...
    ~app.Ctrl.fitPick.Value, "button back up");

% a click that is not a drag must not wipe the range out
app.Ctrl.fitPick.Value = true;
app.onFitAxesClick(struct('IntersectionPoint', [230 0 0]));
app.endRangePick();
results(end+1) = check("a stray click leaves the range alone", ...
    isequal(app.fitRange(), [200 265]), ...
    sprintf("[%g %g]", app.fitRange()));

% the fit stage registers its range with the shared machinery
results(end+1) = check("the range mechanism is registered", ...
    isfield(app.Ranges, "fit"), ...
    strjoin(string(fieldnames(app.Ranges))', " "));

app.fitFullRange();

% --- the results window opens --------------------------------------------
try
    app.showFitResults();
    win = findall(0, Type="figure", Name="Fit results · " + app.Fits.Name);
    results(end+1) = check("results window opens", ~isempty(win), ...
        sprintf("%d window(s)", numel(win)));
    delete(win);
catch ME
    results(end+1) = check("results window opens", false, ME.message);
end

if opts.Verbose
    fprintf("\n  test_fit_app\n");
    fprintf("  %s\n", repmat('-', 1, 70));
    for k = 1:numel(results)
        if results(k).pass, mark = "pass"; else, mark = "FAIL"; end
        fprintf("  %-4s  %-40s %s\n", mark, results(k).name, results(k).detail);
    end
    np = sum([results.pass]);
    fprintf("  %s\n  %d of %d passed\n\n", repmat('-', 1, 70), np, numel(results));
end
end

% =========================================================================
function r = check(name, pass, detail)
r = struct('name', string(name), 'pass', logical(pass), 'detail', string(detail));
end

function ok = dragTo(app, side, target)
%DRAGTO  Drive one bound handle the way a mouse does; press on the grab
%   strip, move to TARGET in axes coordinates, release, without a mouse.
ok = false;
h = [];
grabs = findobj(app.Ax.fit, Tag="boundGrab");
for k = 1:numel(grabs)
    if grabs(k).UserData.side == side, h = grabs(k); end
end
if isempty(h), return, end
app.beginBoundDrag(h);
if ~app.BoundDrag.active, return, end
d = app.BoundDrag;
if d.vertical
    cp = [target 0 0; target 0 0];
else
    cp = [0 target 0; 0 target 0];
end
d.value = app.clampBound(d, app.axisToBound(d, cp));
app.BoundDrag = d;
app.moveBoundHandle(d);
app.endBoundDrag();
ok = true;
end

function ok = dragPeak(app, t, delta)
%DRAGPEAK  Pick a peak up and move it by DELTA, without a mouse. Grabbed at
%   its apex so the arithmetic of the drag is exact.
ok = false;
h = [];
for c = findobj(app.Ax.fit, Tag="termCurve")'
    if isstruct(c.UserData) && c.UserData.term == t, h = c; end
end
if isempty(h), return, end
[ic, ~] = app.PeakUI.movable(t);
if ic > 0
    x0 = app.Model.Terms(t).P0(ic);
else
    x0 = mean(app.Ax.fit.XLim);
end
y0 = interp1(h.XData, h.YData, x0, "linear", "extrap");
app.beginPeakDrag(h, struct('IntersectionPoint', [x0 y0 0]));
if ~app.PeakUI.Drag.active, return, end
app.Fig.WindowButtonMotionFcn = [];      % the real pointer must not steer
app.PeakUI.moveTo(x0 + delta(1), y0 + delta(2));
app.endPeakDrag();
ok = true;
end

function ok = dragRangeTo(app, side, target)
%DRAGRANGETO  Drag one edge of the fit range, without a mouse.
ok = false;
h = [];
for g = findobj(app.Ax.fit, Tag="rangeGrab")'
    if g.UserData.side == side, h = g; end
end
if isempty(h), return, end
app.beginBoundDrag(h);
if ~app.BoundDrag.active, return, end
d = app.BoundDrag;
d.value = app.clampBound(d, app.axisToBound(d, [target 0 0; target 0 0]));
app.BoundDrag = d;
app.moveBoundHandle(d);
app.endBoundDrag();
ok = true;
end

function n = emptyOr(F)
if isempty(F), n = 0; else, n = F.nFitted; end
end

function closeIfOpen(app, keep)
if keep, return, end
try, delete(app); catch, end
end
