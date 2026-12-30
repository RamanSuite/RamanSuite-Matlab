function results = test_feedback(opts)
%TEST_FEEDBACK  The fixes and additions of 1.2.4, each checked.
%
%   results = test_feedback()
%
%   Units shown as cm⁻¹; the background range dialog and Pick on the data
%   plot; colour by a variable's value; names that say what was done
%   (11K_BoseCorrected); the Si window's shading; the filter window's own
%   scale and its response-fit view; the fit engine's speed, Stop, positive
%   backgrounds and bounds read from the data; the instrument resolution in
%   every Voigt; and the background-modelling window.
%
%   See also test_fit_engine, test_fit_app, test_data

arguments
    opts.Verbose (1,1) logical = true
    opts.KeepOpen (1,1) logical = false
end

results = struct('name', {}, 'pass', {}, 'detail', {});

% ======================================================================
%  Library
% ======================================================================
results(end+1) = check("an axis says cm^{-1}, a label says cm⁻¹", ...
    raman.figures.xLabel("cm^-1") == "Raman shift (cm^{-1})" && ...
    raman.figures.xLabel("cm^-1", Text=true) == "cm⁻¹", ...
    raman.figures.xLabel("cm^-1") + " | " + raman.figures.xLabel("cm^-1", Text=true));

% --- icons: one icon, one meaning ---------------------------------------
m = raman.app.ui.Theme.buttonIcons();
used = string(values(m));
stageIcons = ["data" "correct" "fit" "peaks" "physics" "figures" "report"];
meanings = ["run" "batch" "save" "check" "reset" "import" "project" "export" ...
    "copy" "table" "info" "history" "add-peak" "plus" "search" "seed" ...
    "baseline" "delete" "zoom" "range" "link" "calibrate" "scan" "settings"];
results(end+1) = check("no button wears a stage's icon, every icon has one meaning", ...
    ~any(ismember(used, stageIcons)) && all(ismember(used, meanings)) && ...
    all(arrayfun(@(u) strlength(raman.app.ui.Theme.icon(u)) > 0, unique(used))), ...
    strjoin(unique(used(~ismember(used, meanings))), ", "));

% --- temperature from the file name -----------------------------------
% "_1200_100K" is a 1200 grating and 100 K, not 1200.1 K.
Rm = raman.io.MetaRules.default();
cases = ["RuO2_4_240 s_633 nm_1200_100K.txt" "RuO2_4_240 s_633 nm_1200_15K.txt" ...
         "TFO_6_120 s_1200_633nm_3_Filter_11_6K.txt" "s_11p6K.txt" "x_1200_5K.txt" ...
         "TbFeO3_T=150.txt"];
want = [100 15 11.6 11.6 5 150];
got = arrayfun(@(n) Rm.apply(n).Temperature, cases);
results(end+1) = check("a temperature after a grating is read as itself", ...
    all(abs(got - want) < 1e-9), mat2str(got));

% --- colour by value ---------------------------------------------------
x = (100:2:300)';
sp = cell(1, 4);
T = [300 11 150 50];
for k = 1:4
    s = raman.Spectrum(x, 100 ./ (1 + ((x - 200)/10).^2) + k);
    s.name = sprintf("%dK", T(k));
    s.meta = struct('Temperature', T(k), 'Laser', 633);
    sp{k} = s;
end
S = raman.SpectrumSet(sp);
[cols, bar] = S.lineColours("Temperature");
[~, hot] = max(T); [~, cold] = min(T);
results(end+1) = check("colour follows the value, not the row", ...
    ~isempty(bar) && isequal(bar.lim, [11 300]) && ...
    norm(cols(cold,:) - bar.map(1,:)) < 1e-12 && ...
    norm(cols(hot,:) - bar.map(end,:)) < 1e-12, ...
    "11 K gets the first colour, 300 K the last");
[cols, bar] = S.lineColours("Laser");
results(end+1) = check("a variable with one value gives one colour and no bar", ...
    isempty(bar) && size(unique(cols, "rows"), 1) == 1, ...
    sprintf("%d colours", size(unique(cols, "rows"), 1)));
f = figure(Visible="off"); ax = axes(f);
S.plotAll(Axes=ax, ColorBy="Temperature");
had = ~isempty(ax.Colorbar);
cla(ax); S.plotAll(Axes=ax, ColorBy="Laser");
results(end+1) = check("switching to such a variable takes the colour bar away", ...
    had && (isempty(ax.Colorbar) || ~isvalid(ax.Colorbar)), "");
close(f);

% --- a polynomial background starts from the data ----------------------
xp = (50:5:850)';
Mq = raman.fit.Model().add("quadratic", SeedX=xp, SeedY=900 + 0.8*xp - 4e-4*xp.^2);
results(end+1) = check("a quadratic starts from a least-squares fit to the data", ...
    norm(Mq.start() - [900 0.8 -4e-4]) < 1e-6, mat2str(Mq.start(), 4));

% --- background bounds and starts -------------------------------------
% A cubic in raw x needs large, cancelling coefficients: bounds set on
% each coefficient alone used to pin a2 and a3 to them.
yc = 1200 - 1.35*xp + 0.0042*xp.^2 - 3.6e-6*xp.^3;
Mc = raman.fit.Model().add("cubic", SeedX=xp, SeedY=yc);
Mc = raman.fit.autoBounds(Mc, xp, yc);
Rc = raman.fit.fitSpectrum(raman.Spectrum(xp, yc), Mc);
results(end+1) = check("a cubic's bounds leave room for a curved background", ...
    Rc.GOF.R2 > 0.999999 && ~any(Rc.AtBound), sprintf("R² %.8f", Rc.GOF.R2));
Mh = raman.fit.Model().add("gaussianHump", SeedX=xp, SeedY=yc);
Mh = raman.fit.autoBounds(Mh, xp, yc);
results(end+1) = check("a background's position gets finite bounds", ...
    all(isfinite([Mh.lower() Mh.upper()])), mat2str(Mh.upper(), 4));
% Noisy points that are background: "<= data" within the noise, not under it.
rs = RandStream("mt19937ar", Seed=3);
yn = 1000 - 0.2*xp + 15*randn(rs, size(xp));
Ml = raman.fit.Model().add("linear", SeedX=xp, SeedY=yn);
Rl0 = raman.fit.fitSpectrum(raman.Spectrum(xp, yn), Ml, Background="le0");
Rl1 = raman.fit.fitSpectrum(raman.Spectrum(xp, yn), Ml, Background="le0", ...
    BackgroundSlack=30);
results(end+1) = check("BackgroundSlack lets '<= data' sit on noisy points", ...
    Rl1.GOF.R2 > 0.8 && Rl1.GOF.R2 > Rl0.GOF.R2 + 0.3, ...
    sprintf("R² %.3f without, %.3f with", Rl0.GOF.R2, Rl1.GOF.R2));
% A shape with no guess of its own is started where it fits.
ye = 900 + 400 ./ (1 + exp((xp - 520)/25));
Ms = raman.fit.Model().add("sigmoidEdge").add("constant", P0=900);
Ms = raman.fit.autoBounds(Ms, xp, ye);
Ms = raman.fit.seedShape(Ms, Ms.labels(1), xp, ye);
ps = Ms.start();
results(end+1) = check("seedShape starts an edge near the data's edge", ...
    abs(ps(2) - 520) < 120, sprintf("x0 %.0f (edge at 520)", ps(2)));

% --- peaks drawn on the background, but apart from it -----------------
Md = raman.fit.Model().add("lorentzian", P0=[300 100 10]) ...
    .add("linear", P0=[500 -0.5]).add("quadratic", P0=[0 0 2e-3]);
xd = (50:0.5:500)';
Ytd = Md.evalTerms(Md.start(), xd);
[Yd, based, fl] = Md.displayTerms(Ytd, xd);
in = isfinite(Yd(:,1));
d2 = diff(fl(in,1), 2);
results(end+1) = check("on the background, a peak keeps its own shape", ...
    max(abs(Yd(in,1) - fl(in,1) - Ytd(in,1))) < 1e-9 && max(abs(d2)) < 1e-9 && ...
    abs(fl(find(in,1),1) - based(find(in,1))) < 1e-9 && ...
    abs(fl(find(in,1,"last"),1) - based(find(in,1,"last"))) < 1e-9, ...
    "peak + a straight line that meets the background at its two ends");
results(end+1) = check("and is not drawn far from itself, nor copies the background", ...
    ~in(xd == 100) && in(xd == 300) && nnz(in) < numel(xd), ...
    sprintf("drawn over %g to %g", xd(find(in,1)), xd(find(in,1,"last"))));
Ys = Md.displayTerms(Ytd, xd, Mode="stacked");
results(end+1) = check("the stacked form is still there for copying", ...
    max(abs(Ys(:,1) - (Ytd(:,1) + based))) < 1e-9, "");

% --- names that say what was done -------------------------------------
D = raman.SpectrumSet(sp);
D = D.addHistory("darkSubtract");
tag1 = raman.app.ProjectIO.chainTag(D, "corrected.dark");
D = D.addHistory("calibrateAxis");
tag2 = raman.app.ProjectIO.chainTag(D, "corrected.si");
D = D.addHistory("applyResponse");
tag3 = raman.app.ProjectIO.chainTag(D, "corrected.filter");
D = D.addHistory("boseCorrect");
tag4 = raman.app.ProjectIO.chainTag(D, "corrected.bose");
results(end+1) = check("each step's name carries the steps before it", ...
    tag1 == "DarkSubtracted" && tag2 == "Dark_Si_Corrected" && ...
    tag3 == "Dark_Si_Filter_Corrected" && tag4 == "BoseCorrected", ...
    strjoin([tag1 tag2 tag3 tag4], ", "));
nm = raman.app.ProjectIO.displayNames(D, "corrected.bose");
results(end+1) = check("a spectrum is shown as 11K_BoseCorrected", ...
    any(nm == "11K_BoseCorrected"), strjoin(nm, ", "));
results(end+1) = check("read back, the new names lose their suffix again", ...
    all(raman.app.ProjectIO.stripSuffix(["11K_Dark_Si_Filter_Corrected" ...
        "11K_BoseCorrected" "11K_DarkSubtracted"]) == "11K"), "");

% --- the engine ------------------------------------------------------
xx = (40:1:840)';
pos = [110 158 260 335 430 490 625];
amp = [900 5000 2000 6000 2500 6000 8000];
yy = 300 + 0.2*xx;
for k = 1:numel(pos)
    yy = yy + amp(k) * voigtv(xx, pos(k), 2.5, 7);
end
rng(3); yy = yy + 20*randn(size(xx));
sv = raman.Spectrum(xx, yy);
M = raman.fit.Model();
for k = 1:numel(pos)
    % As a click places it: a little off centre, as tall as the data there.
    h = interp1(xx, yy, pos(k) + 1.5) - (300 + 0.2*pos(k));
    [p0, lb, ub] = raman.fit.seedPeak("voigt", pos(k) + 1.5, h, 10);
    M = M.add("voigt", P0=p0, Lower=lb, Upper=ub);
end
M = M.add("linear");
t = tic; R = raman.fit.fitSpectrum(sv, M); el = toc(t);
areas = R.P(2:4:4*numel(pos));
results(end+1) = check("seven Voigts and a line fit fast, down to the noise", ...
    R.GOF.RMSE < 1.2 * 20 && el < 15 && all(abs(areas(2:end) ./ amp(2:end) - 1) < 0.3), ...
    sprintf("%.2f s, RMSE %.3g (noise 20)", el, R.GOF.RMSE));

c = raman.model.get("voigt");
p = [205 1500 4 7]; xs = (150:0.5:260)';
Ja = c.Jac(p, xs); Jn = zeros(size(Ja));
for j = 1:4
    h = 1e-6*max(abs(p(j)), 1); a = p; b = p; a(j) = a(j) + h; b(j) = b(j) - h;
    Jn(:,j) = (c.eval(a, xs) - c.eval(b, xs)) / (2*h);
end
results(end+1) = check("the Voigt's derivatives are right", ...
    max(abs(Ja(:) - Jn(:))) / max(abs(Jn(:))) < 1e-6, ...
    sprintf("%.2e", max(abs(Ja(:) - Jn(:))) / max(abs(Jn(:)))));

stopped = false;
try
    raman.fit.fitSpectrum(sv, M, Monitor=raman.fit.Monitor(@(info) true, Period=0));
catch ME
    stopped = ME.identifier == "raman:fit:cancelled";
end
results(end+1) = check("Stop ends a fit with raman:fit:cancelled", stopped, "");

% A background that would rather dip below zero.
yb = 50 ./ (1 + ((xx - 400)/30).^2) + 20 - 0.03*xx;  % goes negative at high x
Mb = raman.fit.Model(["lorentzian" "linear"]);
Mb = Mb.setParam("lorentzian1.xc", Value=400);
Rb = raman.fit.fitSpectrum(raman.Spectrum(xx, yb), Mb, Background="pos");
bg = Rb.Terms(:, 2);
results(end+1) = check("each term >= 0 keeps the background positive", ...
    min(bg) > -1e-3 * max(abs(yb)), sprintf("lowest %.4g", min(bg)));

% Bounds from the data.
Ma = raman.fit.Model();
Ma = Ma.add("lorentzian", P0=[159 4000 8]);
Ma = Ma.add("voigt", P0=[626 3000 4 4]);
Ma = Ma.add("linear");
Ma = raman.fit.autoBounds(Ma, xx, yy);
lo = Ma.lower(); hi = Ma.upper();
results(end+1) = check("no bound is left infinite", all(isfinite([lo hi])), "");
w = hi(1) - lo(1);
results(end+1) = check("a sharp peak's centre is held close", ...
    w < 15 && lo(1) < 158 && hi(1) > 158, sprintf("[%.4g %.4g]", lo(1), hi(1)));
results(end+1) = check("every value lies inside its bounds", ...
    all(Ma.start() >= lo & Ma.start() <= hi), "");
results(end+1) = check("and the model still fits inside them", ...
    raman.fit.fitSpectrum(sv, Ma, Range=[120 700]).Converged, "");

% The resolution in a Voigt, and the height kept.
Mv = raman.fit.Model().add("voigt", P0=[300 1000 8 8]);
[~, F0, H0] = raman.fit.termShape(Mv.Terms(1).Comp, Mv.Terms(1).P0);
Mv = raman.fit.setResolution(Mv, 2.5);
[~, F1, H1] = raman.fit.termShape(Mv.Terms(1).Comp, Mv.Terms(1).P0);
results(end+1) = check("resolution: wG held at it, width and height unchanged", ...
    Mv.Terms(1).P0(3) == 2.5 && Mv.Terms(1).Fixed(3) && ...
    abs(F1 - F0) / F0 < 0.03 && abs(H1 - H0) / H0 < 1e-6, ...
    sprintf("FWHM %.3g -> %.3g, height %.4g -> %.4g", F0, F1, H0, H1));
Mk = Mv.setParam("voigt1.wL", Value=1);
Mk = raman.fit.keepHeight(Mk, "voigt1", H1);
[~, ~, H2] = raman.fit.termShape(Mk.Terms(1).Comp, Mk.Terms(1).P0);
results(end+1) = check("a narrower Voigt keeps its height, not its area", ...
    abs(H2 - H1) / H1 < 1e-6, sprintf("%.4g vs %.4g", H2, H1));
g = c.initial(xx(560:640), yy(560:640));
[~, ~, Hg] = raman.fit.termShape(c, g);
results(end+1) = check("a Voigt seeded from data is about as tall as the data", ...
    abs(Hg - (max(yy(560:640)) - min(yy(560:640)))) < 0.05 * max(yy), ...
    sprintf("%.4g", Hg));

% ======================================================================
%  The window
% ======================================================================
folder = fullfile(tempdir, "ramansuite_feedback_test");
if isfolder(folder), rmdir(folder, "s"); end
mkdir(folder);
cleanFolder = onCleanup(@() rmdir(folder, "s"));
temps = [11 100 200 300];
xg = (40:1:840)';
for Tk = temps
    y = 300 + 0.1*xg;
    for k = 1:numel(pos)
        y = y + amp(k) * voigtv(xg, pos(k) - 0.01*Tk, 2.5, 6 + 0.01*Tk);
    end
    y = y + 15*randn(size(xg));
    writematrix([xg y], fullfile(folder, sprintf("TFO_633nm_%dK.txt", Tk)), ...
        Delimiter="tab", FileType="text");
end
app = RamanApp;
closeApp = onCleanup(@() closeIfOpen(app, opts.KeepOpen));
app.AutoSave = false;
app.Ctrl.folder.Value = folder;
app.doScan();

% --- stage 1 -------------------------------------------------------
ax = app.Ax.data;
results(end+1) = check("the data plot listens for Pick", ...
    ~isempty(ax.ButtonDownFcn), "");
app.Ctrl.normalize.Value = 'region';
app.Ctrl.bgLo.Value = 0; app.Ctrl.bgHi.Value = 0;
app.refreshDataPlot();
ttl = string(ax.Title.String);
lines = findobj(ax, Type="line");
results(end+1) = check("background level with no range: spectra drawn, a short title", ...
    numel(lines) >= 1 && contains(ttl, "choose a background range") && ...
    ~contains(ttl, "spectra"), ttl);
results(end+1) = check("the lines let a press through to the axes", ...
    all(string(get(lines, "HitTest")) == "off"), "");
app.Ctrl.bgPick.Value = true;
app.armRangePick("bg", true);
app.beginRangePick("bg", struct('IntersectionPoint', [700 1 0]));
rp = app.RangePick; rp.x1 = 800; app.RangePick = rp;
app.RangeUI.endRangePick();
results(end+1) = check("dragging on the data plot sets the background range", ...
    app.Ctrl.bgLo.Value == 700 && app.Ctrl.bgHi.Value == 800 && ...
    ~contains(string(ax.Title.String), "choose"), ...
    sprintf("[%g %g] %s", app.Ctrl.bgLo.Value, app.Ctrl.bgHi.Value, string(ax.Title.String)));

app.Conditions = table("Sample", "TbFeO3", VariableNames=["Field" "Value"]);
app.refreshDataPlot();
results(end+1) = check("the plot is titled by the sample", ...
    startsWith(string(ax.Title.String), "TbFeO3"), string(ax.Title.String));

items = string(app.Ctrl.colorby.Items);
results(end+1) = check("colour by offers pressure, the fields and your own", ...
    any(contains(items, "Pressure")) && any(contains(items, "Magnetic field")) && ...
    any(contains(items, "Electric field")) && any(contains(items, "Your own")), ...
    strjoin(items, " | "));
app.Ctrl.normalize.Value = 'none';
app.Ctrl.colorby.Value = 'Temperature';
app.refreshDataPlot();
results(end+1) = check("coloured by temperature, with its bar", ...
    ~isempty(ax.Colorbar) && isvalid(ax.Colorbar), "");

% --- stage 2: names, Si window, filter window -----------------------
app.Refs.dark = raman.Spectrum(xg, 5 + 0*xg);
app.Stages.correct.applyStep("dark");
app.Ctrl.calOffset.Value = 0.4;
app.Stages.correct.applyStep("si");
app.Sources.select("corrected.si");
app.refreshFitSpectra();
it = string(app.Ctrl.fitSpectrum.Items);
results(end+1) = check("the fit's spectra are named for what was done", ...
    any(contains(it, "11K_Dark_Si_Corrected")), strjoin(it, " | "));

si = raman.Spectrum((480:0.5:560)', 5000 ./ (1 + 4*(((480:0.5:560)' - 521.3)/3).^2) + 100);
si.name = "si";
app.Refs.si = si; app.Ctrl.siFile.Value = "si";
app.Stages.correct.showCalibration();
d = app.Stages.correct.CalDialog;
d.Ctrl.lo.Value = 505; d.Ctrl.hi.Value = 540; d.onRange();
d.Ctrl.lo.Value = 490; d.Ctrl.hi.Value = 500; d.onRange();     % no line here
d.Ctrl.lo.Value = 510; d.Ctrl.hi.Value = 530; d.onRange();
nShade = numel(findall(d.Ax, Tag="calShade"));
results(end+1) = check("the Si window shades only the range now chosen", ...
    nShade <= 2 && all(abs(xlim(d.Ax) - [508 532]) < 1e-6), ...
    sprintf("%d shades, x [%g %g]", nShade, xlim(d.Ax)));
d.Ctrl.lo.Value = 485; d.Ctrl.hi.Value = 495; d.onRange();
results(end+1) = check("a range with no line in it still zooms to that range", ...
    all(abs(xlim(d.Ax) - [484 496]) < 1e-6) && ...
    numel(findall(d.Ax, Tag="calShade")) <= 2, string(d.Ax.Title.String));
d.close();

app.Refs.white = raman.Spectrum(xg, 2000 ./ (1 + exp(-(xg - 90)/10)) + 1000 - 0.5*xg);
app.Stages.correct.showFilterFit();
D2 = app.Stages.correct.FilterFit;
% Redrawn again and again, the limits must follow the data, not grow.
for i = 1:4
    D2.Spectrum.Value = 1 + mod(i, 4); app.Stages.correct.refreshFilterFit();
end
L = findobj(D2.Ax3, Type="line");
top = max(cellfun(@max, get(L, "YData")));
results(end+1) = check("the filter window's scale follows the spectrum shown", ...
    D2.Ax3.YLim(2) >= top && D2.Ax3.YLim(2) <= 1.35 * top, ...
    sprintf("data to %.4g, axis to %.4g", top, D2.Ax3.YLim(2)));
D2.View.Value = 'fit'; app.Stages.correct.refreshFilterFit();
results(end+1) = check("response-fit view: one table row per polynomial order", ...
    height(D2.Compare.Data) == 12 && D2.Ax1.Visible == "off", ...
    sprintf("%d rows", height(D2.Compare.Data)));
delete(D2.Fig);

% --- stage 3 ---------------------------------------------------------
app.Sources.select("raw.data");
app.refreshFitSpectra();
app.Ctrl.fitLo.Value = 80; app.Ctrl.fitHi.Value = 700;
results(end+1) = check("the background rule starts as each term >= 0", ...
    string(app.Ctrl.fitBgRule.Value) == "pos", string(app.Ctrl.fitBgRule.Value));
app.setResolution(2.5);
app.Stages.fit.syncResolution();
app.addTerm("voigt");
k = find(app.Model.paramNames == app.Model.labels(end) + ".wG");
pv = app.Model.start(); fv = app.Model.fixed();
results(end+1) = check("a Voigt added is given the resolution, fixed", ...
    pv(k) == 2.5 && fv(k), sprintf("wG %g", pv(k)));
results(end+1) = check("and its bounds are finite", ...
    all(isfinite([app.Model.lower() app.Model.upper()])), "");
app.Ctrl.fitBounds.Value = 'data';
app.Stages.fit.onBoundsMode();
app.addTerm("linear");
app.doFit();
results(end+1) = check("auto bounds: the fit runs and every bound is finite", ...
    ~isempty(app.FitResult) && all(isfinite([app.Model.lower() app.Model.upper()])), "");

app.Stages.fit.showBackgroundModel();
W = app.Stages.fit.BgWin;
results(end+1) = check("background window: peaks masked, background points left", ...
    nnz(W.Use) > 20 && nnz(~W.Use) > 20, sprintf("%d used, %d masked", ...
    nnz(W.Use), nnz(~W.Use)));
W.fitBackground();
results(end+1) = check("background window: the background alone fits", ...
    ~isempty(W.Result) && W.Result.GOF.R2 > 0.5, "");
W.Ctrl.comp.Value = 'constant'; W.addTerm();
W.sendToFit();
bgTerms = app.Model.labels(~app.Model.kindMask("peak"));
results(end+1) = check("Send to the fit puts these in place of the old background", ...
    numel(bgTerms) == 2, strjoin(bgTerms, ", "));

W.reload();
W.compare();
T = W.Ctrl.compare.Data;
results(end+1) = check("Compare models ranks every model in one table", ...
    istable(T) && height(T) > 3 && issorted(T.AIC), sprintf("%d models", height(T)));

W.Ctrl.place.Value = true; W.onPlace();
xb = W.x; yb = W.y;
level = quantile(yb, 0.3);
xq = quantile(xb, [0.05 0.5 0.95]);
for q = xq, W.placeAnchor(q, level); end
results(end+1) = check("placed points: the fit is to the curve through them", ...
    W.mode() == "curve" && size(W.Anchors, 1) == 3, ...
    sprintf("%s, %d points", W.mode(), size(W.Anchors, 1)));
W.setModel(raman.fit.Model().add("constant", P0=0));
W.fitBackground();
results(end+1) = check("a constant fitted to a flat line of points sits on it", ...
    ~isempty(W.Result) && abs(W.Model.start() - level) < 1e-3 * (max(yb) - min(yb)), ...
    sprintf("%.6g vs %.6g", W.Model.start(), level));
W.placeAnchor(xq(2), level);
results(end+1) = check("a click on a point keeps it (it is dragged, not removed)", ...
    size(W.Anchors, 1) == 3 && W.anchorAt(xq(2), level) > 0, ...
    sprintf("%d left", size(W.Anchors, 1)));
W.removeAnchor(W.anchorAt(xq(2), level));
results(end+1) = check("a right-click on a point removes it", size(W.Anchors, 1) == 2, ...
    sprintf("%d left", size(W.Anchors, 1)));
W.Ctrl.mode.Value = 'under'; W.onMode();
results(end+1) = check("'under my curve': only the data under the line are fitted", ...
    nnz(W.Use) > 5 && all(W.y(W.Use) <= level + 2 * W.noise() + 1e-9), ...
    sprintf("%d points", nnz(W.Use)));
W.Ctrl.hold.Value = true;
W.sendToFit();
P = app.Model.paramTable();
isBg = ~ismember(P.Term, app.Model.labels(app.Model.kindMask("peak")));
results(end+1) = check("'hold it fixed' sends the background fixed", ...
    any(isBg) && all(P.Fixed(isBg)), "");
W.clearAnchors();
results(end+1) = check("Clear points takes them all away", isempty(W.Anchors), "");
delete(W.Fig);

% --- dragging on the plot ------------------------------------------------
app.Model = raman.fit.Model().add("voigt", P0=[300 5000 2.5 8]).add("linear", P0=[300 0.1]);
app.FitResult = [];
app.selectStage("fit");             % drawn only when on screen
app.Ctrl.dragPeaks.Value = true; app.Stages.fit.onDragMode("drag");
app.refreshParamTable(); app.refreshFitPlot();
axf = app.Ax.fit;
hv = findobj(axf, Tag="termCurve");
hv = hv(arrayfun(@(h) h.UserData.term == 1, hv));
[~, ~, Hv0] = raman.fit.termShape(app.Model.Terms(1).Comp, app.Model.Terms(1).P0);
yv = interp1(hv.XData, hv.YData, 300);
app.beginPeakDrag(hv, struct('IntersectionPoint', [300 yv 0]));
% No real mouse: the pointer, wherever it is on the screen, must not steer.
app.Fig.WindowButtonMotionFcn = [];
d0 = app.PeakUI.Drag; d0.shown = uint64(0); app.PeakUI.Drag = d0;   % table due now
app.PeakUI.moveTo(300, yv + 200);
vc = raman.app.ui.ParamGrid.col("Value");
pt = app.Ctrl.paramTable.Data;
live = string(pt{string(pt(:, 3)) == "A", vc});
liveAll = strjoin(string(pt(:, 3)) + "=" + string(pt(:, vc)), " ");
app.endPeakDrag();
[~, ~, Hv1] = raman.fit.termShape(app.Model.Terms(1).Comp, app.Model.Terms(1).P0);
results(end+1) = check("a Voigt dragged up 200 is 200 taller, though A is an area", ...
    abs(Hv1 - (Hv0 + 200)) < 0.01 * Hv0 && app.Model.Terms(1).P0(1) == 300, ...
    sprintf("height %.4g -> %.4g, centre %.4g", Hv0, Hv1, app.Model.Terms(1).P0(1)));
results(end+1) = check("the table shows the value while the drag is on", ...
    live ~= app.numText(5000) && abs(str2double(live) - app.Model.Terms(1).P0(2)) ...
    < 1e-3 * app.Model.Terms(1).P0(2), liveAll);
% Sideways, with the tight centre bounds a peak is given when it is added.
app.Model = app.Model.setParam("voigt1.xc", Lower=297, Upper=303);
app.refreshParamTable(); app.refreshFitPlot();
hv = findobj(axf, Tag="termCurve");
hv = hv(arrayfun(@(h) h.UserData.term == 1, hv));
yv = interp1(hv.XData, hv.YData, 300);
app.beginPeakDrag(hv, struct('IntersectionPoint', [300 yv 0]));
app.Fig.WindowButtonMotionFcn = [];
app.PeakUI.moveTo(340, yv);
app.endPeakDrag();
Tv = app.Model.Terms(1);
results(end+1) = check("a peak drags sideways past tight bounds, which follow it", ...
    abs(Tv.P0(1) - 340) < 1e-9 && abs(Tv.Upper(1) - 340) < 1e-9 && ...
    abs(Tv.Lower(1) - 334) < 1e-9, sprintf("xc %.4g in [%.4g %.4g]", ...
    Tv.P0(1), Tv.Lower(1), Tv.Upper(1)));
app.Model = app.Model.setParam("voigt1.xc", Value=300, Lower=0, Upper=Inf);
app.refreshParamTable(); app.refreshFitPlot();

hv = findobj(axf, Tag="termCurve");
hv = hv(arrayfun(@(h) h.UserData.term == 1, hv));
yv = interp1(hv.XData, hv.YData, 300);
pix = getpixelposition(axf);
app.Stages.fit.onFitAxesClick(struct('IntersectionPoint', ...
    [300, yv + 10 * diff(axf.YLim) / pix(4), 0]));
results(end+1) = check("a press near a curve picks it up", ...
    app.PeakUI.Drag.active && app.PeakUI.Drag.term == 1, "");
app.endPeakDrag();
app.Ctrl.dragPeaks.Value = false; app.Stages.fit.onDragMode("drag");
grab = arrayfun(@(h) ~isempty(h.ButtonDownFcn), findobj(axf, Tag="termCurve"));
results(end+1) = check("drag peaks off: nothing on the plot can be picked up", ...
    ~any(grab) && (isempty(app.Fig.WindowButtonMotionFcn) || ...
    raman.app.ui.Splitter.isOurs(app.Fig.WindowButtonMotionFcn)), "");
app.Ctrl.dragPeaks.Value = true; app.Stages.fit.onDragMode("drag");

app.Model = app.Model.add("constant", P0=50);
app.Ctrl.componentsOnBg.Value = true;
app.refreshParamTable(); app.refreshFitPlot();
results(end+1) = check("two backgrounds or more: their sum is drawn as one line", ...
    numel(findobj(axf, Tag="bgTotal")) == 1, "");

% --- one peak fitted on its own ---------------------------------------
% Start one peak well off, everything else right: fitting it alone puts it
% back, and leaves the rest exactly as it was.
app.Model = raman.fit.Model();
for k = 1:numel(pos)
    app.Model = app.Model.add("voigt", P0=[pos(k) - 0.01*11, amp(k), 2.5, 6.11]);
end
app.Model = app.Model.add("linear", P0=[300 0.1]);
app.Model = app.Model.setParam("voigt1.wG", Fixed=true);
for k = 2:numel(pos), app.Model = app.Model.setParam(sprintf("voigt%d.wG", k), Fixed=true); end
app.Ctrl.fitSpectrum.Value = app.Ctrl.fitSpectrum.ItemsData(1);   % 11 K
app.Ctrl.fitLo.Value = 60; app.Ctrl.fitHi.Value = 800;
good = app.Model;
app.Model = app.Model.setParam("voigt6.xc", Value=pos(6) + 6) ...
    .setParam("voigt6.A", Value=0.5*amp(6));
app.refreshParamTable();
app.selectParamRow("voigt6.xc");
app.Stages.fit.fitPeaksAlone("selected");
P6 = app.Model.Terms(6).P0;
others = [1:5 7 8];
same = arrayfun(@(k) isequal(app.Model.Terms(k).P0, good.Terms(k).P0), others);
results(end+1) = check("Fit this peak puts a peak back where the data say", ...
    abs(P6(1) - (pos(6) - 0.11)) < 0.5 && abs(P6(2) / amp(6) - 1) < 0.1 && all(same), ...
    sprintf("xc %.4g (true %.4g), A %.4g (true %g); others untouched: %d", ...
    P6(1), pos(6) - 0.11, P6(2), amp(6), all(same)));
results(end+1) = check("and it is a start value, not a fit of the spectrum", ...
    isempty(app.FitResult), "");
app.Model = app.Model.setParam("voigt2.A", Value=0.6*amp(2)) ...
    .setParam("voigt4.xc", Value=pos(4) - 5);
app.Stages.fit.fitPeaksAlone("each");
P2 = app.Model.Terms(2).P0; P4 = app.Model.Terms(4).P0;
results(end+1) = check("Each peak fits them all, one at a time", ...
    abs(P2(2) / amp(2) - 1) < 0.1 && abs(P4(1) - (pos(4) - 0.11)) < 0.5, ...
    sprintf("A2 %.4g (true %g), xc4 %.4g (true %.4g)", P2(2), amp(2), P4(1), pos(4) - 0.11));

sd = raman.app.ui.StartDialog(app);
src = string(sd.Html.HTMLSource);
results(end+1) = check("the start screen offers open and create", ...
    contains(src, "Open project...") && contains(src, "New project...") && ...
    contains(src, "Not now"), "");
delete(sd.Fig);

% Every spectrum unticked: a step says so instead of failing (the audit's
% one error: the baseline preview asked for spectrum 0).
pressText = @(t) pressButton(app.Panels.data, t);
pressText("Untick all");
nBefore = numel(app.Stages.correct.Steps);
ok = true; msg = "";
try
    app.Stages.correct.applyStep("baseline");   % reads the last step's output
    app.Stages.correct.Steps(:) = [];
    app.Stages.correct.applyStep("baseline");   % now reads the ticked raw: none
    app.Stages.correct.doCorrect();             % refuses, keeps the record
catch ME
    ok = false; msg = ME.message;
end
results(end+1) = check("with nothing ticked, a step says so instead of failing", ...
    ok && isempty(app.Stages.correct.Steps), msg + " " + nBefore);
pressText("Tick all");

app.Stages.fit.undockParams();
cw = app.Ctrl.paramTable.ColumnWidth;
results(end+1) = check("undocked, the tables share the window's width", ...
    any(cellfun(@(v) ischar(v) && endsWith(v, "x"), cw)), "");
app.Stages.fit.dockParams();

if opts.Verbose
    for r = results
        mark = "ok  "; if ~r.pass, mark = "FAIL"; end
        fprintf("  [%s] %s  %s\n", mark, r.name, r.detail);
    end
    fprintf("  %d of %d passed\n", nnz([results.pass]), numel(results));
end
end

% =====================================================================
function r = check(name, pass, detail)
r = struct('name', string(name), 'pass', logical(pass), 'detail', string(detail));
end

function v = voigtv(x, xc, wG, wL)
sigma = wG/(2*sqrt(2*log(2))); g = wL/2;
z = ((x - xc) + 1i*g)/(sigma*sqrt(2));
v = real(raman.util.fadf(z))/(sigma*sqrt(2*pi));
end

function pressButton(root, text)
% Press the button that says TEXT, or, an icon button, whose tooltip does.
B = findall(root, Type="uibutton");
for b = reshape(B, 1, [])
    tip = string(b.Tooltip); if isempty(tip), tip = ""; end
    if string(b.Text) == text || startsWith(tip(1), text)
        feval(b.ButtonPushedFcn, b, []); return
    end
end
error("No button '%s'", text);
end

function closeIfOpen(app, keep)
if keep, return, end
try, delete(app); catch, end
end
