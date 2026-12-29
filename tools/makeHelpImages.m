function files = makeHelpImages(outDir)
%MAKEHELPIMAGES  The screenshots in the help, made afresh from a demo series.
%
%   makeHelpImages()            writes help/images/*.png
%
%   A temperature series with a softening phonon is written to a temporary
%   folder, a project is made for it, and the window is driven through every
%   stage (load, fit, peaks, Klemens fit, figure, report) with a picture
%   taken at each. Run it again after changing the interface, and the help
%   shows the program as it is.
%
%   See also makeIcon, buildApp

root = fileparts(fileparts(mfilename("fullpath")));
if nargin < 1, outDir = fullfile(root, "help", "images"); end
if ~isfolder(outDir), mkdir(outDir); end
addpath(root);
files = strings(1,0);

% ---- a series: an Ag mode softening by anharmonic decay, a reference band -
work = fullfile(tempdir, "ramansuite_help_demo");
if isfolder(work), rmdir(work, "s"); end
data = fullfile(work, "data"); mkdir(data);
rng(7);
x = (120:0.5:520)'; HCK = 1.4387768775039337;
nB3 = @(w0, T) 1 + 2 ./ (exp(HCK*w0 ./ (2*T)) - 1);
for T = [11 25 50 75 100 125 150 200 250 300]
    c1 = 350 - 2.2*nB3(350, T); g1 = 2 + 2.8*nB3(350, T);
    c2 = 452 - 1.1*nB3(452, T); g2 = 4 + 2.0*nB3(452, T);
    y = 1200*max(1 - T/340, 0.08) ./ (1 + 4*((x - c1)/g1).^2) + ...
        650 ./ (1 + 4*((x - 220)/16).^2) + 380 ./ (1 + 4*((x - c2)/g2).^2) + ...
        60 + 0.05*x + 6*randn(size(x));
    writematrix([x y], fullfile(data, sprintf("TFO_%dK.txt", T)), Delimiter="tab", FileType="text");
end

app = RamanApp;
c = onCleanup(@() delete(app));
app.Fig.Position = [40 40 1440 880];
proj = fullfile(work, "TbFeO3 demo");
raman.project.Project(proj, Create=true, Name="TbFeO3 demo");
app.OverwritePolicy = "replace";
app.openProject(string(proj), LoadSession="false");

% 1 Data
app.showStage("data");
app.Ctrl.folder.Value = data; app.doScan();
shot("stage_data");
app.Conditions = table(raman.app.ProjectIO.REPORT_FIELDS', ["TbFeO3 single crystal" ...
    "a LabRAM HR Evolution" "532" "1" "1800" "50x long-working-distance" "30" "2" ...
    "a closed-cycle helium cryostat"]', VariableNames=["Field" "Value"]);
app.Stages.data.showConditions(); shotWin("Measurement conditions", "conditions");

% 2 Correct
app.showStage("correct"); shot("stage_correct");

% 3 Fit
app.showStage("fit");
app.Ctrl.fitLo.Value = 150; app.Ctrl.fitHi.Value = 500;
app.addTerm("linear");
shape = raman.model.get("lorentzian");
for c0 = [220 348 450]
    [p0, lb, ub] = raman.fit.seedPeak(shape, c0, 500, 8);
    app.Model = app.Model.add(shape, P0=p0, Lower=lb, Upper=ub);
end
app.refreshParamTable(); app.doFitAll(); app.doFit();
shot("stage_fit");
app.Stages.fit.doFinalFit(Confirm=false);

% 4 Peaks
app.doTrack(); app.showStage("peaks");
app.Ctrl.trackTerm.Value = '__all__';          % every peak on one plot
app.Stages.peaks.refreshTrackPlot(); shot("stage_peaks");

% 5 Physics
app.showStage("physics");
app.Ctrl.phTerm.Value = char(t(2)); app.Ctrl.phQty.Value = 'Centre';
app.Ctrl.phModel.Value = 'both';
app.updatePhysicsControls(); app.physicsFullRange(); app.Stages.physics.fitKlemens();
shot("stage_physics");
tg = findall(app.Panels.physics, Type="uitabgroup");
if ~isempty(tg)
    tg(1).SelectedTab = tg(1).Children(2); drawnow; shot("physics_weight");
    tg(1).SelectedTab = tg(1).Children(3); drawnow; shot("physics_analysis");
    tg(1).SelectedTab = tg(1).Children(1);
end

% 6 Figures
app.showStage("figures");
app.Ctrl.figKind.Value = 'spectra'; app.Stages.figures.onKind();
app.Ctrl.figLayout.Value = 'stack'; app.Stages.figures.onLayout();
app.Ctrl.figCaption.Value = "Raman spectra of TbFeO3 from 11 to 300 K, offset vertically.";
app.Stages.figures.exportFigure(Name="Fig1_spectra", Replace=true);
app.drawFigure(); shot("stage_figures");
app.Ctrl.figTabs.SelectedTab = app.Ctrl.figTabs.Children(3); drawnow; shot("figures_style");
app.Ctrl.figKind.Value = 'peaks'; app.Stages.figures.onKind();
app.Ctrl.figLayout.Value = 'subplots'; app.Stages.figures.onLayout();
app.Ctrl.figTabs.SelectedTab = app.Ctrl.figTabs.Children(1); app.drawFigure(); shot("figures_peaks");
app.Ctrl.figKind.Value = 'script'; app.Stages.figures.onKind(); app.drawFigure(); shot("figures_script");
app.Ctrl.figTabs.SelectedTab = app.Ctrl.figTabs.Children(6);
app.Ctrl.figKind.Value = 'fit'; app.Stages.figures.onKind(); app.drawFigure();
app.Stages.figures.listProperties(); drawnow; shot("figures_more");

% 7 Report
app.showStage("report");
R = app.Stages.report;
R.Doc.Authors = "Shubham Farswan, Kaushik Sen";
R.Doc.Affiliation = "Q$^2$ Lab, Department of Physics, IIT Delhi";
R.writeDraft(Confirm=false); pause(2); shot("stage_report");
R.setMeta("Style", "magazine"); pause(2); shot("report_magazine");
R.setMeta("Style", "article");
app.Ctrl.repTabs.SelectedTab = app.Ctrl.repTabs.Children(3); drawnow; pause(1); shot("report_latex");
app.Ctrl.repTabs.SelectedTab = app.Ctrl.repTabs.Children(1);

% Data cleaning, hardware
app.Clean.open("delete"); W = app.Clean.Window; drawnow; pause(1);
shotFig(W.Fig, "cleaning");  delete(W.Fig);
app.showPerformance(); shotWin("Hardware", "hardware");

app.showStage("fit"); shot("overview");

    function shot(name)
        drawnow; pause(0.6);
        save1(@(f) exportapp(app.Fig, f), name);
    end
    function shotWin(title, name)
        drawnow; pause(0.6);
        f = findall(groot, Type="figure");
        f = f(contains(string({f.Name}), title));
        if isempty(f), return, end
        shotFig(f(1), name); delete(f(1));
    end
    function shotFig(f, name)
        drawnow; pause(0.6);
        save1(@(p) exportapp(f, p), name);
    end
    function save1(grab, name)
        tmp = fullfile(tempdir, name + "_raw.png");
        grab(tmp);
        im = imread(tmp);
        w = size(im, 2);
        if w > 1100, im = imresize(im, 1100 / w, "bilinear"); end
        out = fullfile(outDir, name + ".png");
        imwrite(im, out);
        files(end+1) = string(out);
        fprintf("  %s\n", out);
    end
end
