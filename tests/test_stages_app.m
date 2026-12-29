function results = test_stages_app(opts)
%TEST_STAGES_APP  Drive stages 4, 5 and 6 of the window from the command line.
%
%   results = test_stages_app()
%
%   Continues where test_fit_app stops: a synthetic temperature series is
%   loaded, fitted, tracked, put through the physics models and drawn by every
%   figure recipe; each step through the same call the button makes, so a
%   button that has come unwired fails here rather than in front of a user.
%
%   The series is generated from a real Klemens dependence, so the physics
%   stage has a right answer to be judged against rather than merely running.
%
%   See also RamanApp, test_fit_app, test_physics

arguments
    opts.Verbose (1,1) logical = true
    opts.KeepOpen (1,1) logical = false
end

results = struct('name', {}, 'pass', {}, 'detail', {});

HCK = 1.4387768775039337;
nB3 = @(w0, T) 1 + 2 ./ (exp(HCK*w0 ./ (2*T)) - 1);

folder = fullfile(tempdir, "ramansuite_stage_test");
if isfolder(folder), rmdir(folder, "s"); end
mkdir(folder);
cleanupFolder = onCleanup(@() rmdir(folder, "s"));

% --- a series with a genuine Klemens softening and an area that collapses ---
rng(3, "twister");
x = (150:0.5:420)';
temps = [11 25 50 75 100 150 200 250 300];
w0True = 350; Ctrue = 2.2; G0true = 2.0; Atrue = 2.8;
for T = temps
    c1 = w0True - Ctrue*nB3(w0True, T);
    g1 = G0true + Atrue*nB3(w0True, T);
    amp = 1200 * max(1 - T/320, 0.05);
    y = amp ./ (1 + 4*((x - c1)/g1).^2) + ...
        500 ./ (1 + 4*((x - 220)/16).^2) + 60 + 6*randn(size(x));
    writematrix([x y], fullfile(folder, sprintf("sample_%dK.txt", T)), ...
        Delimiter="tab", FileType="text");
end

app = RamanApp;
closeApp = onCleanup(@() closeIfOpen(app, opts.KeepOpen));

% --- stages 1 to 3 --------------------------------------------------------
app.Ctrl.folder.Value = folder;
app.doScan();
app.Ctrl.fitLo.Value = 170;
app.Ctrl.fitHi.Value = 410;
app.addTerm("constant");
app.addTerm("lorentzian");
app.Model = app.Model.setParam("lorentzian1.xc", Value=348, ...
    Lower=335, Upper=360);
shape = raman.model.get("lorentzian");
[p0, lb, ub] = raman.fit.seedPeak(shape, 220, 500, 16);
app.Model = app.Model.add(shape, Label="ref", P0=p0, Lower=lb, Upper=ub);
app.refreshParamTable();
app.doFitAll();
results(end+1) = check("series fitted before tracking", ...
    ~isempty(app.Fits) && app.Fits.nFitted == numel(temps), ...
    sprintf("%d of %d", nFitted(app.Fits), numel(temps)));

% =====================================================================
%  Stage 4 : peaks
% =====================================================================
app.Stages.fit.doFinalFit(Confirm=false);
results(end+1) = check("Final fit gathers every spectrum's fit", ...
    ~isempty(app.FinalFits) && app.FinalFits.nFitted == numel(temps), ...
    sprintf("%d fitted", nFitted(app.FinalFits)));
app.doTrack();
results(end+1) = check("the peak parameters come from the final fits", ...
    ~isempty(app.Tracks) && app.Tracks.nRows == 2*numel(temps), ...
    sprintf("%d rows", nRows(app.Tracks)));
results(end+1) = check("peak, quantity and x pickers filled", ...
    numel(app.Ctrl.trackTerm.Items) == 3 && ...           % two peaks, and both together
    string(app.Ctrl.trackTerm.ItemsData{end}) == "__all__" && ...
    ismember('Centre', app.Ctrl.trackQty.ItemsData) && ...
    string(app.Ctrl.trackX.Value) == "Temperature", ...
    strjoin(string(app.Ctrl.trackTerm.Items), " "));
% The numbers beside the plot: one row per point of the peak on show.
results(end+1) = check("the table lists the plotted points", ...
    height(app.Ctrl.trackTable.Data) == numel(temps) && ...
    string(app.Ctrl.trackTable.Data.Properties.VariableNames{1}) == "Use", ...
    sprintf("%d rows", height(app.Ctrl.trackTable.Data)));

% unticking Use takes a point out of the curve the physics stage fits
term = string(app.Ctrl.trackTerm.Value);
before = numel(app.Tracks.curve(term(1), "Centre"));
app.onTrackEdit(struct('Indices', [1 1], 'NewData', false, 'PreviousData', true));
after = numel(app.Tracks.curve(term(1), "Centre"));
results(end+1) = check("unticking Use leaves a point out", after == before - 1, ...
    sprintf("%d -> %d", before, after));
app.includeAll();

% =====================================================================
%  Stage 5 : physics
% =====================================================================
soft = softTerm(app.Tracks);
ph = app.Stages.physics;
app.Ctrl.phTerm.Value = char(soft);
app.Ctrl.phQty.Value = 'Centre';
app.Ctrl.phModel.Value = 'klemens';
app.updatePhysicsControls();
app.physicsFullRange();
ph.fitKlemens();
results(end+1) = check("Klemens shift fit ran in the app", ...
    ~isempty(app.Physics), classOf(app.Physics));
if ~isempty(app.Physics)
    p = raman.physics.paramStruct(app.Physics);
    results(end+1) = check("app recovers the planted w0", ...
        abs(p.w0 - w0True) < 0.8, sprintf("w0 %.3f (350)", p.w0));
    results(end+1) = check("app recovers the planted C", ...
        abs(p.C - Ctrue) < 0.5, sprintf("C %.3f (2.2)", p.C));
    results(end+1) = check("the report was written", ...
        contains(app.Stages.physics.ReportPlain, "R^2"), ...
        app.Stages.physics.ReportPlain);
end

% --- 3-phonon and 3 + 4-phonon, compared ---------------------------------
app.Ctrl.phModel.Value = 'both';
ph.fitKlemens();
results(end+1) = check("both decay models are fitted and compared", ...
    numel(ph.KlemensFits) == 2 && ...
    contains(app.Stages.physics.Reports.klemens, "AIC"), ...
    sprintf("%d fits", numel(ph.KlemensFits)));
ph.copyResult();
clip = string(clipboard("paste"));
results(end+1) = check("Copy puts the data, both fits and their parameters on the clipboard", ...
    contains(clip, "fit 3-phonon") && contains(clip, "fit 3+4-phonon") && ...
    contains(clip, "StdErr"), extractBefore(clip + newline, newline));
app.Stages.peaks.copyTable();
clip = string(clipboard("paste"));
results(end+1) = check("the Peaks table copies too", ...
    startsWith(clip, "Peak" + char(9)), extractBefore(clip + newline, newline));
app.Ctrl.phModel.Value = 'klemens';

% --- your own model, the pipeline's data ---------------------------------
% Written from a formula, as New model... would, then fitted in the Your
% analysis tab to the peak parameters.
c = raman.model.fromExpression("trend", "myTrend", "w0 - a*x - b*x^2", ...
    Defaults=[350 0.002 1e-6], Lower=[0 -1 -1], Upper=[1e4 1 1]);
raman.model.register(c);
app.refreshTrendList();
results(end+1) = check("a model written this session joins the trend list", ...
    ismember("myTrend", string(app.Ctrl.phTrend.ItemsData)), ...
    strjoin(string(app.Ctrl.phTrend.ItemsData)', " "));

app.Ctrl.anSet.Value = 'peaks';
ph.refreshAnalysis();
app.Ctrl.anTerm.Value = char(soft);
app.Ctrl.anX.Value = 'Temperature';
app.Ctrl.anY.Value = 'Centre';
ph.onAnalysisY();
app.Ctrl.phTrend.Value = 'myTrend';
ph.fitAnalysis();
results(end+1) = check("the app fits a model the user wrote", ...
    ~isempty(app.Physics) && contains(app.Physics.Name, "Centre"), ...
    classOf(app.Physics));
if ~isempty(app.Physics)
    results(end+1) = check("a user model is fitted as well as a built-in one", ...
        app.Physics.GOF.R2 > 0.95, sprintf("R^2 = %.5f", app.Physics.GOF.R2));
    results(end+1) = check("its parameters come back named", ...
        all(isfield(raman.physics.paramStruct(app.Physics), ["w0" "a" "b"])), ...
        strjoin(app.Physics.Model.paramNames, " "));
end
app.Ctrl.anExpr.Value = "soft = Centre - 300";
ph.addColumn();
T = ph.analysisTable("peaks");
results(end+1) = check("a column made from a formula", ...
    ismember("soft", string(T.Properties.VariableNames)) && ...
    max(abs(T.soft - (T.Centre - 300))) < 1e-12, "soft = Centre - 300");

% The same thing straight from the library, with no window involved.
Rlib = raman.physics.trendFit(app.Tracks, soft, "Centre", Component="myTrend");
results(end+1) = check("the same fit runs without the app", ...
    ~isempty(Rlib) && Rlib.GOF.R2 > 0.95, ...
    sprintf("raman.physics.trendFit R^2 = %.5f", Rlib.GOF.R2));
threw = false;
try
    raman.physics.trendFit(app.Tracks, soft, "Centre", Component="lorentzian");
catch ME
    threw = ME.identifier == "raman:physics:notATrend";
end
results(end+1) = check("a lineshape is refused as a trend model", threw, ...
    "kind is checked, not assumed");

app.Ctrl.phModel.Value = 'klemens';
app.Ctrl.phQty.Value = 'Centre';
app.updatePhysicsControls();
ph.fitKlemens();

% w0 carried into the linewidth fit by the button
app.omega0FromShift();
w0Used = app.Ctrl.phOmega0.Value;
app.Ctrl.phQty.Value = 'FWHM';
ph.fitKlemens();
results(end+1) = check("'from fit' carries w0 into the width fit", ...
    abs(w0Used - w0True) < 0.8 && ~isempty(app.Physics), ...
    sprintf("w0 = %.3f", w0Used));
if ~isempty(app.Physics)
    pw = raman.physics.paramStruct(app.Physics);
    results(end+1) = check("app recovers the linewidth constants", ...
        abs(pw.G0 - G0true) < 0.7 && abs(pw.A - Atrue) < 0.7, ...
        sprintf("G0 %.3f (2.0)  A %.3f (2.8)", pw.G0, pw.A));
end

% spectral weight over two regions, then models fitted to every region
base = categorical(["linear"; "linear"], ["none" "linear" "endpoints"]);
app.Ctrl.swRegions.Data = table([true; true], ["mode"; "wing"], [320; 250], ...
    [380; 300], base, VariableNames=["Use" "Name" "From" "To" "Baseline"]);
app.Ctrl.phRefT.Value = 300;
ph.refreshWeightVars();
app.Ctrl.swVar.Value = 'Temperature';
ph.integrateRegions();
results(end+1) = check("spectral weight computed for every region", ...
    numel(ph.Regions) == 2 && height(app.Weight) == numel(temps), ...
    sprintf("%d regions, %d rows", numel(ph.Regions), heightOf(app.Weight)));
results(end+1) = check("reference subtraction produced Delta", ...
    ~isempty(app.Weight) && ...
    ismember("Delta", string(app.Weight.Properties.VariableNames)), ...
    "Delta present");
% each spectrum less the one at 300 K: the reference itself integrates to 0
app.Ctrl.swMode.Value = 'difference';
ph.integrateRegions();
W = ph.Regions(1).W;
[~, i300] = min(abs(W.Temperature - 300));
results(end+1) = check("difference from the reference spectrum is integrated", ...
    abs(W.Area(i300)) < 1e-9 && any(abs(W.Area) > 0), ...
    sprintf("area at 300 K = %.3g", W.Area(i300)));
app.Ctrl.swMode.Value = 'plain';
ph.integrateRegions();
app.Ctrl.swModel.Value = 'powerLawT';
app.Ctrl.swQty.Value = 'Area';
ph.fitRegions();
results(end+1) = check("a power law is fitted to every region", ...
    all(~cellfun(@isempty, {ph.Regions.Fit})), ...
    sprintf("%d of %d fitted", nnz(~cellfun(@isempty, {ph.Regions.Fit})), numel(ph.Regions)));

app.Ctrl.swModel.Value = 'landauOP';
app.Ctrl.swQty.Value = 'Delta';
warnState = warning("off", "raman:physics:TcNotBracketed");
warning("off", "raman:physics:TcAtBound");
ph.fitRegions();
warning(warnState);
results(end+1) = check("order parameter fitted to the spectral weight", ...
    ~isempty(app.Physics) && contains(app.Physics.Model.Name, "landauOP"), ...
    charOf(app.Physics));

% --- a variable of your own, against which the peaks are plotted ---------
names = unique(string(app.Tracks.Data.Name), "stable");
V = table(names, (1:numel(names))' * 0.5, VariableNames=["Name" "Strain"]);
app.setVariable(struct('Var', "Strain", 'Label', "Strain", 'Unit', "%"), V);
app.Stages.peaks.fillAgainst();
results(end+1) = check("a variable you define joins the peaks' against list", ...
    ismember("Strain", string(app.Ctrl.trackX.ItemsData)) && ...
    ismember("Strain", string(app.Tracks.Data.Properties.VariableNames)) && ...
    ~ismember("Index", string(app.Ctrl.trackX.ItemsData)), ...
    strjoin(string(app.Ctrl.trackX.Items), " | "));
% =====================================================================
%  Stage 6 : figures
% =====================================================================
% an external file to compare against, as the button would load
Tchi = (5:5:320)';
chiFile = fullfile(folder, "chi.txt");
writematrix([Tchi, 0.02 + 0.5./(Tchi+40)], chiFile, Delimiter="tab", ...
    FileType="text");
app.External = raman.physics.external(chiFile, ...
    Onto=app.Weight.Temperature, RefValue=0.0472);

app.showStage("figures");
app.Ctrl.figLo.Value = 170;
app.Ctrl.figHi.Value = 410;
cases = {"spectra" "overlay"; "spectra" "stack"; "spectra" "subplots"; ...
         "spectra" "heatmap"; "peaks" "overlay"; "peaks" "subplots"; ...
         "fit" "fit"; "physics" "copy"; "script" "script"};
for i = 1:size(cases, 1)
    app.Ctrl.figKind.Value = char(cases{i,1});
    app.Stages.figures.onKind();
    app.Ctrl.figLayout.Value = char(cases{i,2});
    if cases{i,1} == "spectra", app.Ctrl.figSpectra.Value = {1, 3, 5}; end
    app.FigData = [];
    app.drawFigure();
    ok = istable(app.FigData) && height(app.FigData) > 0;
    detail = "no data returned";
    if istable(app.FigData), detail = sprintf("%d rows", height(app.FigData)); end
    if ~ok, detail = detail + " " + app.Status.Text; end
    results(end+1) = check(sprintf("figure: %s, %s", cases{i,1}, cases{i,2}), ...
        ok, detail); %#ok<AGROW>
end

% the style reaches the drawing
app.Ctrl.figKind.Value = 'spectra'; app.Stages.figures.onKind();
app.Ctrl.figLayout.Value = 'stack';
app.Ctrl.figFont.Value = 'Times New Roman'; app.Ctrl.figFontSize.Value = 14;
app.Ctrl.figAlpha.Value = 0.5; app.Ctrl.figTickDir.Value = 'out';
app.Ctrl.figTitle.Value = "My series";
app.drawFigure();
ax = findobj(app.Ax.figures, Type="axes");
ln = findobj(ax, Type="line");
results(end+1) = check("font, size and ticks are applied", ...
    ~isempty(ax) && string(ax(1).FontName) == "Times New Roman" && ...
    ax(1).FontSize == 14 && string(ax(1).TickDir) == "out" && ...
    ~isempty(ln), ...
    sprintf("%d axes, %d lines", numel(ax), numel(ln)));

% LaTeX text, a renamed trace and any MATLAB property
app.Ctrl.figInterp.Value = 'latex';
app.drawFigure();
nm = app.Ctrl.figNames.Data;
nm{1,2} = '$T_\mathrm{low}$';
app.Ctrl.figNames.Data = nm;
app.Ctrl.figExtra.Data = {'axes', 'XColor', '[1 0 0]'; 'lines', 'LineWidth', '3'};
app.drawFigure();
ax = findobj(app.Ax.figures, Type="axes");
tx = findobj(ax, Type="text");
results(end+1) = check("LaTeX, renaming and any property are applied", ...
    string(ax(1).XLabel.Interpreter) == "latex" && ...
    any(string({tx.String}) == " $T_\mathrm{low}$") && ...
    isequal(ax(1).XColor, [1 0 0]) && all([findobj(ax, Type="line").LineWidth] == 3) && ...
    strlength(app.Ctrl.figProblems.Text) == 0, ...
    string(ax(1).XLabel.String) + " | " + app.Ctrl.figProblems.Text);
app.Ctrl.figExtra.Data = cell(0, 3);
app.Ctrl.figInterp.Value = 'tex';
app.Ctrl.figNames.Data = cell(0, 2);

% a script sees the data under plain names
app.Ctrl.figKind.Value = 'script'; app.Stages.figures.onKind();
app.Ctrl.figCode.Value = {'plot(ax, shift, intensity(:, 1), DisplayName=names(1));'
                          'plot(ax, temperature, max(intensity), "o");'};
app.drawFigure();
results(end+1) = check("a script draws with shift, intensity, names, temperature", ...
    istable(app.FigData) && height(app.FigData) > 0 && ...
    contains(strjoin(string(app.Ctrl.figVars.Value), " "), "temperature"), ...
    app.Status.Text);

% export writes image, data and provenance, without any dialog
app.Ctrl.figKind.Value = 'spectra'; app.Stages.figures.onKind();
app.Ctrl.figLayout.Value = 'stack';
[ax, data] = app.popOutFigure();
outBase = fullfile(folder, "figs", "waterfall");
files = raman.figures.export(app.LastFigure, outBase, Data=data, ...
    Formats="png", Resolution=120, Size=[5 4], Notes=app.figureNotes());
close(app.LastFigure);
results(end+1) = check("export wrote image, data and a note", ...
    isfile(outBase + ".png") && isfile(outBase + "_data.csv") && ...
    isfile(outBase + "_about.txt"), sprintf("%d files", numel(files)));
about = string(fileread(outBase + "_about.txt"));
results(end+1) = check("the note records how the data were made", ...
    contains(about, "plot: spectra, stack") && contains(about, "spectra"), ...
    extractBefore(about + newline, newline));

% =====================================================================
%  Stage 7 : report
% =====================================================================
% a project, so figures and the report have a home
proot = fullfile(folder, "proj");
raman.project.Project(proot, Create=true, Name="Test sample");
app.OverwritePolicy = "replace";
app.openProject(string(proot), LoadSession="false");

% a figure saved by name, with its caption, into 05 Figures
app.showStage("figures");
app.Ctrl.figKind.Value = 'spectra'; app.Stages.figures.onKind();
app.Ctrl.figLayout.Value = 'stack';
app.Ctrl.figCaption.Value = "Spectra, stacked.";
t = app.Stages.figures.exportFigure(Name="Fig1 spectra", Replace=true);
FT = raman.figures.saved(app.Project.folder("figures", Create=false));
results(end+1) = check("a figure is saved in the project, named, with its caption", ...
    isfile(t + ".png") && endsWith(t, "Fig1_spectra") && height(FT) >= 1 && ...
    FT.Caption(1) == "Spectra, stacked." && contains(app.Ctrl.figWhere.Text, "05 Figures") && ...
    any(contains(string(app.Ctrl.figSaved.Items), "Fig1_spectra")), app.Ctrl.figWhere.Text);

app.showStage("report");
R = app.Stages.report;
% no draft without the measurement conditions
app.Conditions = table(string.empty(0,1), string.empty(0,1), VariableNames=["Field" "Value"]);
try
    R.writeDraft(Confirm=false); refused = false;
catch ME
    refused = ME.identifier == "raman:report:conditions";
end
results(end+1) = check("the draft needs the measurement conditions", refused, "");
app.Conditions = table(raman.app.ProjectIO.REPORT_FIELDS', ["TbFeO3 single crystal" ...
    "a LabRAM HR Evolution" "532" "1" "1800" "50x long-working-distance" "30" "2" ...
    "a closed-cycle helium cryostat"]', VariableNames=["Field" "Value"]);
R.writeDraft(Confirm=false);
expText = R.Doc.Blocks(find(contains(string({R.Doc.Blocks.Text}), "were recorded"), 1)).Text;
src = string({R.Doc.Blocks.Source});
results(end+1) = check("the Experimental section and the figures come from the project", ...
    contains(expText, "532 nm") && contains(expText, "LabRAM") && contains(expText, "helium cryostat") && ...
    contains(R.Doc.Abstract, "TbFeO3") && any(contains(src, "Fig1_spectra")) && ...
    any(string({R.Doc.Blocks.Caption}) == "Spectra, stacked."), expText);
n0 = numel(R.Doc.Blocks);
R.addSavedFigure(FT.Image(1));
results(end+1) = check("a saved figure is added to the report with its caption", ...
    numel(R.Doc.Blocks) == n0 + 1 && R.Doc.Blocks(end).Type == "figure" && ...
    R.Doc.Blocks(end).Caption == "Spectra, stacked." && ...
    isfile(fullfile(R.Folder, R.Doc.Blocks(end).File)), R.Doc.Blocks(end).Source);
types = string({R.Doc.Blocks.Type});
results(end+1) = check("the draft has sections, figures, equations and a table", ...
    nnz(types == "heading") >= 4 && nnz(types == "figure") >= 3 && ...
    any(types == "equation") && any(types == "table") && any(types == "references") && ...
    contains(R.Doc.Abstract, "softens") && ...
    all(arrayfun(@(b) b.Type ~= "figure" || isfile(fullfile(R.Folder, b.File)), R.Doc.Blocks)), ...
    strjoin(unique(types), " ") + sprintf(" (%d blocks)", numel(types)));

% edit: a paragraph with maths, moved up, then a table
R.addBlock("text");
R.setField("Text", "The mode at $\omega_0 = 350$ cm$^{-1}$ softens by 50% & more.");
R.moveBlock(-1);
R.addBlock("table");
R.setField("Table", {'Mode', '$\Gamma$'; 'A_g', '2.1(1)'});
html = R.Doc.toHTML(); tex = R.Doc.toLaTeX();
results(end+1) = check("edits reach the page and the LaTeX, escaped", ...
    contains(html, "$\omega_0 = 350$") && contains(tex, "50\% \& more") && ...
    contains(tex, "\begin{tabular}") && contains(tex, "A\_g") && ...
    isfile(fullfile(R.Folder, "report.json")), "");

% a hand edit of the LaTeX is what gets published
R.setTex(R.texSource() + newline + "% edited by hand");
R.Doc.Title = "Phonons in the test sample";
files = R.publish(["pdf" "tex"], true);
texOut = files(endsWith(files, ".tex"));
results(end+1) = check("publish writes the PDF and the edited LaTeX", ...
    any(endsWith(files, ".pdf")) && ~isempty(texOut) && ...
    contains(string(fileread(texOut(1))), "% edited by hand"), strjoin(files, " | "));
R2 = raman.report.Document.load(fullfile(R.Folder, "report.json"));
results(end+1) = check("the report is kept and read back", ...
    numel(R2.Blocks) == numel(R.Doc.Blocks) && R2.Title == R.Doc.Title && ...
    isequal(R2.Blocks(end).Table, R.Doc.Blocks(end).Table) || ...
    isequal(string(R2.outline()), string(R.Doc.outline())), sprintf("%d blocks", numel(R2.Blocks)));

if opts.Verbose
    fprintf("\n  test_stages_app\n");
    fprintf("  %s\n", repmat('-', 1, 72));
    for k = 1:numel(results)
        if results(k).pass, mark = "pass"; else, mark = "FAIL"; end
        fprintf("  %-4s  %-42s %s\n", mark, results(k).name, results(k).detail);
    end
    np = sum([results.pass]);
    fprintf("  %s\n  %d of %d passed\n\n", repmat('-', 1, 72), np, numel(results));
end
end

% =========================================================================
function r = check(name, pass, detail)
r = struct('name', string(name), 'pass', logical(pass), 'detail', string(detail));
end

function n = nFitted(F), if isempty(F), n = 0; else, n = F.nFitted; end, end
function n = nRows(K),   if isempty(K), n = 0; else, n = K.nRows; end, end
function n = heightOf(T), if isempty(T), n = 0; else, n = height(T); end, end
function s = classOf(v), if isempty(v), s = "empty"; else, s = string(class(v)); end, end
function s = charOf(R),  if isempty(R), s = "empty"; else, s = R.Name; end, end

function t = softTerm(K)
%SOFTTERM  Whichever track sits near 350 cm^-1, the planted soft mode.
t = K.terms(1);
best = Inf;
for c = K.terms
    T = K.get(c);
    d = abs(median(T.Centre, "omitnan") - 348);
    if d < best, best = d; t = c; end
end
end

function closeIfOpen(app, keep)
if keep, return, end
try, delete(app); catch, end
end
