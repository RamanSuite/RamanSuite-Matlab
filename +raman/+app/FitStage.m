classdef FitStage < raman.app.Stage
%FITSTAGE  Stage 3: build a model, fit one spectrum, fit the series.
%
%   Part of the RamanApp window. The application object owns the data
%   and the shell; this owns one piece of the behaviour and reaches the
%   rest through App.
%
%   See also RamanApp, raman.app.Stage

    properties
        % What the last refine pass widened, so SAYFITOUTCOME can mention it.
        RefineNote (1,1) string = ""
        % Each spectrum's own single fit, keyed by spectrum name: a hash map,
        % so switching spectra finds its fit in constant time however many
        % have been fitted. Filled by Fit this spectrum; the batch keeps its
        % own results in App.Fits.
        SingleFits      % containers.Map, made per window in the constructor
        % The grid as it stood when a fit was adopted under "keep nothing".
        % While the model still equals it the plot shows the fit; once a cell
        % is edited the plot shows the edited start again.
        KeptSeed = []
        % Handles of the open New component dialog, for scripts and tests.
        CustomDlg = struct()
        % The spectra a custom batch fits, in the order it fits them.
        CustomOrder (1,:) double = []
        % What Auto-model was last set to, so it opens where you left it.
        AutoOpts struct = struct('Sigma', 3, 'Shoulders', true, ...
            'MaxPeaks', Inf, 'Shape', "lorentzian", 'Background', "linear")
        % The parameter tables' place in the panel, and their own window
        % while they are undocked.
        ParamSplit
        ParamWin
        % Saved versions of the fit: name, time, spectrum, the model (shapes,
        % values, bounds, fixes), peak names, range, background rule,
        % weights, and the fit result when there was one.
        Snapshots struct = struct('Name', {}, 'When', {}, 'Spectrum', {}, ...
            'Model', {}, 'PeakNames', {}, 'Range', {}, 'Bg', {}, 'Weights', {}, ...
            'Result', {})
        SnapWin                 % raman.app.ui.SnapshotWindow, while open
        % The fit tree: the final fit as its root, each snapshot fitted over
        % the same spectra as a branch of it (see fitBranch). Each branch is
        % on its own (its fits, the components it uses, its physics) and
        % lives in its own folder, 03 Fitting/final/branches/<name>.
        Branches struct = struct('Name', {}, 'When', {}, 'Model', {}, ...
            'Range', {}, 'Bg', {}, 'Weights', {}, 'Series', {}, 'Tracks', {}, ...
            'Use', {}, 'Physics', {})
        % The final fit's own choice of components and physics.
        RootChoice = struct('Use', strings(1,0), 'Physics', [])
        TreeWin                 % raman.app.ui.FitTree, while open
        MenuTerm (1,1) string = ""   % the term a right-click on a grid row named
        % The Model tab's information block (raman.app.ui.InfoPanel), and
        % its two sections as last drawn.
        ModelInfo = []
        BatchInfo = []          % the Batch tab's: what Fit all will do
        InfoSel = []
        InfoRun = []
        BgWin                   % raman.app.ui.BackgroundWindow, while open
        % The fit in progress: its dialog, what it is fitting, where a batch
        % has got to, what the progress line is written from.
        Prog = struct('dlg', [], 'what', "", 'k', 0, 'n', 0, 'batchT0', [], ...
            'stage', "")
        % How long the last single fit took, for "about N s" next time.
        LastFitSeconds (1,1) double = NaN
        % Whether the resolution has been asked for this session.
        AskedResolution (1,1) logical = false
        % The workspace's grids, for folding the parameters away and for
        % Focus plot; and whether the parameters are shown.
        FitGrid
        TopGrid
        ParamsShown (1,1) logical = true
        Focused (1,1) logical = false
        PlotBar = []            % the row of controls over the fit plot
        PlotTools = []          % its buttons: undo/redo, arrows, Focus plot, Copy, Pop out
        PlotMenu = []           % the fit plot's right-click menu (FILLPLOTMENU)
        TermColors = []         % colours chosen for terms, by label (containers.Map)
        Pan = []                % a pan of the fit plot in progress
        % The fit plot's limits as drawn (x, y, and which spectrum and
        % range): a zoom is anything else, and a redraw keeps it.
        HomeLim = []
    end

    methods
        function obj = FitStage(app)
            obj@raman.app.Stage(app);
            obj.SingleFits = containers.Map("KeyType", "char", "ValueType", "any");
        end

        function build(obj)
            %BUILD  The Fit workspace (GUI/UX redesign v2):
            %
            %     Source  [....] Folder...   Spectrum [....]   Range [ ][ ] Pick Full
            %   +-------------------------+-------------------------------------+
            %   | Model | Fit options |   |  Spectrum and residual              |
            %   | Batch | Results | Snap. |  (the plot, its tools above it)     |
            %   +-------------------------+-------------------------------------+
            %   | Parameters:  Peaks                | Background and continuum   |
            %   +-------------------------------------+---------------------------+
            %   Fit spectrum  Fit all  Save progress  Final save...   R²  Details
            %
            %   What is fitted (source, spectrum, range) stays on top; the run's
            %   settings live in named tabs, not hidden menus; the parameter
            %   grids have the full width, so all nine columns are in view; and
            %   the actions that run or keep a fit are pinned at the bottom.
            th = raman.app.ui.Theme.colors();
            g = uigridlayout(obj.App.Panels.fit, [4 1], Padding=[0 0 0 0], RowSpacing=6);
            % The plot gets most of the height; the parameters fold away to
            % their header (Hide), and Focus plot gives the plot everything.
            g.RowHeight = {38, '2.2x', '1x', 40};
            obj.FitGrid = g;

            % ---- what is fitted ----------------------------------------
            % Which data is being fitted is a decision, not a side effect of
            % whichever button was pressed last: stage 1 and stage 2 each leave
            % a folder behind and this says which of them the fit uses. The
            % Bose-corrected one is chosen by default.
            src = uipanel(g, BackgroundColor=th.Card, BorderType="line");
            sg = uigridlayout(src, [1 10], Padding=[10 4 10 4], ColumnSpacing=6);
            sg.ColumnWidth = {'fit', '1.4x', 'fit', 12, 'fit', '1.2x', 12, 'fit', '1.1x', 'fit'};
            uilabel(sg, Text="Source", FontWeight="bold", FontColor=th.Muted);
            obj.App.Ctrl.fitSource = uidropdown(sg, Items={'(no data)'}, ...
                ValueChangedFcn=@(~,~) obj.onFitSourceChanged());
            uibutton(sg, Text="Folder...", ...
                Tooltip="Fit a folder of spectra that is not one of this " + ...
                        "project's own stages", ...
                ButtonPushedFcn=@(~,~) obj.pickSourceFolder());
            uilabel(sg, Text="");
            uilabel(sg, Text="Spectrum", FontWeight="bold", FontColor=th.Muted);
            obj.App.Ctrl.fitSpectrum = uidropdown(sg, Items={'(no data)'}, ...
                ValueChangedFcn=@(~,~) obj.onFitSpectrumChanged());
            uilabel(sg, Text="");
            uilabel(sg, Text="Range (cm⁻¹)", FontWeight="bold", FontColor=th.Muted);
            rr = uigridlayout(sg, [1 2], Padding=[0 0 0 0], ColumnSpacing=4);
            obj.App.Ctrl.fitLo = uieditfield(rr, "numeric", Value=0, ...
                ValueChangedFcn=@(~,~) obj.refreshFitPlot());
            obj.App.Ctrl.fitHi = uieditfield(rr, "numeric", Value=0, ...
                ValueChangedFcn=@(~,~) obj.refreshFitPlot());
            pf = uigridlayout(sg, [1 2], Padding=[0 0 0 0], ColumnSpacing=4, ...
                ColumnWidth={46, 42});
            obj.App.Ctrl.fitPick = uibutton(pf, "state", Text="Pick", ...
                Tooltip="Then drag across the plot to set the range the fit " + ...
                        "will use", ...
                ValueChangedFcn=@(src,~) obj.App.armRangePick("fit", src.Value));
            uibutton(pf, Text="Full", Tooltip="The whole spectrum", ...
                ButtonPushedFcn=@(~,~) obj.fitFullRange());

            % ---- the inspector and the plot ------------------------------
            top = uigridlayout(g, [1 2], Padding=[0 0 0 0], ColumnSpacing=8);
            obj.TopGrid = top;
            obj.App.split(top, 380);       % gives way on a small screen
            % The gaps drag: the inspector against the plot, and the plot
            % against the parameter tables below it.
            raman.app.ui.Splitter.attach(top, "cols");
            raman.app.ui.Splitter.attach(g, "rows");

            insp = uipanel(top, BackgroundColor=th.Card, BorderType="line");
            ig = uigridlayout(insp, [1 1], Padding=[0 0 0 0]);
            tabs = uitabgroup(ig);
            obj.App.Ctrl.fitTabs = tabs;
            tM = uitab(tabs, Title="Model");
            tO = uitab(tabs, Title="Fit options");
            tB = uitab(tabs, Title="Batch");
            tR = uitab(tabs, Title="Results");
            tS = uitab(tabs, Title="Snapshots");

            % Model: what the model is made of
            mg = uigridlayout(tM, [9 3], RowSpacing=6, Padding=[10 10 10 8]);
            mg.RowHeight = {26, 26, 26, 30, 30, 0, 0, '1x', 28};
            mg.ColumnWidth = {78, '1x', 104};
            % A lineshape and a baseline are different decisions, so they get
            % a picker each rather than one list you have to read the "(peak)"
            % off. Whatever you write yourself lands in the right one.
            uilabel(mg, Text="Peak");
            obj.App.Ctrl.peakList = uidropdown(mg, Items={'lorentzian'}, ...
                Tooltip="The lineshape Add peak uses, and the one a click " + ...
                        "on the plot places", ...
                ValueChangedFcn=@(~,~) obj.syncPeakShape("panel"));
            uibutton(mg, Text="Add peak", FontWeight="bold", ...
                ButtonPushedFcn=@(~,~) obj.addTerm(string(obj.App.Ctrl.peakList.Value)));
            % For a shape with a Gaussian width (the Voigt): the instrument
            % resolution, given to every such peak and held there unless the
            % tick is cleared, or a peak's own Fix is, in the grid.
            rs = uigridlayout(mg, [1 4], Padding=[0 0 0 0], ColumnSpacing=4);
            rs.ColumnWidth = {'fit', 70, 'fit', 'fit'};
            rs.Layout.Row = 2; rs.Layout.Column = [2 3];
            obj.App.Ctrl.resGrid = rs;
            uilabel(rs, Text="wG", Tooltip="Instrument resolution: the " + ...
                "Gaussian FWHM every Voigt is given");
            obj.App.Ctrl.resWG = uieditfield(rs, "numeric", Value=0, ...
                Limits=[0 Inf], ValueDisplayFormat="%.3g", ...
                Tooltip="Instrument resolution (Gaussian FWHM, cm⁻¹). Every " + ...
                        "Voigt's wG is set to it; 0 leaves wG free. Kept with " + ...
                        "the measurement conditions.", ...
                ValueChangedFcn=@(src,~) obj.onResolution(src.Value));
            uilabel(rs, Text="cm⁻¹", FontColor=[0.4 0.4 0.45]);
            obj.App.Ctrl.resFix = uicheckbox(rs, Text="fix", Value=true, ...
                Tooltip="Hold wG at the resolution during the fit. Untick it " + ...
                        "to let wG start there and move; untick one peak's Fix " + ...
                        "in the grid to free just that one.", ...
                ValueChangedFcn=@(~,~) obj.onResolution(obj.App.Ctrl.resWG.Value));
            l = uilabel(mg, Text="Background"); l.Layout.Row = 3; l.Layout.Column = 1;
            obj.App.Ctrl.bgList = uidropdown(mg, Items={'linear'});
            obj.App.Ctrl.bgList.Layout.Row = 3; obj.App.Ctrl.bgList.Layout.Column = 2;
            b = uibutton(mg, Text="Add background", ...
                ButtonPushedFcn=@(~,~) obj.addTerm(string(obj.App.Ctrl.bgList.Value)));
            b.Layout.Row = 3; b.Layout.Column = 3;
            sub = uigridlayout(mg, [1 2], Padding=[0 0 0 0], ColumnSpacing=6);
            sub.Layout.Row = 4; sub.Layout.Column = [1 3];
            uibutton(sub, Text="Auto-model", ...
                Tooltip="Find the peaks in the spectrum and build a model of them", ...
                ButtonPushedFcn=@(~,~) obj.doAutoModel());
            uibutton(sub, Text="Seed from data", ...
                Tooltip="Restart every peak's values from the spectrum on screen", ...
                ButtonPushedFcn=@(~,~) obj.seedFromData());
            b = uibutton(mg, Text="New component...", ...
                Tooltip="Your own lineshape or background, written as a formula", ...
                ButtonPushedFcn=@(~,~) obj.showCustomComponent());
            b.Layout.Row = 5; b.Layout.Column = [1 3];
            % Which term the plot and the bound handles are on, and the run's
            % settings at a glance; each is changed in its own tab.
            obj.App.Ctrl.selTermNote = uilabel(mg, Text="Selected: none", ...
                FontWeight="bold", FontColor=th.Text, WordWrap="on");
            obj.App.Ctrl.selTermNote.Layout.Row = 6; obj.App.Ctrl.selTermNote.Layout.Column = [1 3];
            obj.App.Ctrl.runSummary = uilabel(mg, Text="", FontSize=11, ...
                FontColor=th.Muted, WordWrap="on");
            obj.App.Ctrl.runSummary.Layout.Row = 7; obj.App.Ctrl.runSummary.Layout.Column = [1 3];
            % The two lines above are the plain-text record (scripts, tests
            % read them); what is shown is the same, laid out as tiles.
            obj.App.Ctrl.selTermNote.Visible = "off";
            obj.App.Ctrl.runSummary.Visible = "off";
            obj.ModelInfo = raman.app.ui.InfoPanel(mg, OnAction=@(k) obj.onInfoAction(k));
            obj.ModelInfo.Html.Layout.Row = 8; obj.ModelInfo.Html.Layout.Column = [1 3];
            sub = uigridlayout(mg, [1 2], Padding=[0 0 0 0], ColumnSpacing=6);
            sub.Layout.Row = 9; sub.Layout.Column = [1 3];
            uibutton(sub, Text="Remove term", ...
                Tooltip="Remove the term whose row is selected", ...
                ButtonPushedFcn=@(~,~) obj.removeTerm());
            uibutton(sub, Text="Clear model", ...
                Tooltip="Remove every term", ...
                ButtonPushedFcn=@(~,~) obj.clearModel());

            % Fit options: how one fit runs
            og = uigridlayout(tO, [10 2], RowSpacing=6, Padding=[10 10 10 8]);
            og.RowHeight = {26, 26, 26, 26, 26, 24, 24, 'fit', '1x', 28};
            og.ColumnWidth = {90, '1x'};
            uilabel(og, Text="Weights");
            obj.App.Ctrl.fitWeights = uidropdown(og, ...
                Items={'none','poisson','inverse'}, Value='none', ...
                Tooltip="none; poisson: each point by 1/sqrt(counts); " + ...
                        "inverse: by 1/|counts|", ...
                ValueChangedFcn=@(~,~) obj.updateRunSummary());
            uilabel(og, Text="Solver");
            obj.App.Ctrl.fitSolver = uidropdown(og, ...
                Items={'auto','lsqnonlin','fminsearch'}, Value='auto', ...
                ValueChangedFcn=@(~,~) obj.updateRunSummary());
            uilabel(og, Text="Restarts");
            obj.App.Ctrl.fitStarts = uispinner(og, Value=1, Limits=[1 50], Step=1, ...
                Tooltip="Fit again from perturbed starts and keep the best", ...
                ValueChangedFcn=@(~,~) obj.updateRunSummary());
            % Bounds as you type them, or worked out from the data before
            % every fit (raman.fit.autoBounds). Either way none is left
            % infinite, and a parameter whose bounds are fixed is left alone.
            uilabel(og, Text="Bounds");
            obj.App.Ctrl.fitBounds = uidropdown(og, ...
                Items={'manual', 'auto (data)'}, ItemsData={'manual', 'data'}, ...
                Value='manual', ...
                Tooltip="manual: the bounds in the grid, as you set them (any " + ...
                        "left infinite are given finite ones when a peak is added)." + ...
                        newline + "auto (data): before every fit each peak's " + ...
                        "centre, width and amplitude bounds are read from the " + ...
                        "data: tight for a sharp peak, wider for a broad one. " + ...
                        "Tick Fix bounds to keep a parameter's own.", ...
                ValueChangedFcn=@(~,~) obj.onBoundsSetting());
            % Whether the background may rise above the measured spectrum.
            uilabel(og, Text="Background", Tooltip="Background condition while fitting");
            obj.App.Ctrl.fitBgRule = uidropdown(og, ...
                Items={'each term ≥ 0', 'free', 'bg ≤ raw', 'bg < raw', ...
                       '0 ≤ bg ≤ raw', '0 < bg < raw'}, ...
                ItemsData={'pos', 'free', 'le', 'lt', 'le0', 'lt0'}, Value='pos', ...
                Tooltip="each term ≥ 0: every background and continuum term " + ...
                    "stays positive at every point (the default)." + newline + ...
                    "free: no condition." + newline + ...
                    "bg <= raw: the background (every term that is not a " + ...
                    "peak) is held at or below the data at every point." + ...
                    newline + "bg < raw: held strictly below it." + newline + ...
                    "0 ≤ bg ≤ raw, 0 < bg < raw: the same, never below zero, " + ...
                    "and every term positive." + newline + ...
                    "Applies to Fit this spectrum, Fit all and refine.", ...
                ValueChangedFcn=@(~,~) obj.updateRunSummary());
            % The grid always shows the fitted values of the spectrum on
            % screen. Whether refine may ease a bound open is the refine tick.
            obj.App.Ctrl.autoRefine = uicheckbox(og, Text="Refine bounds after the fit", ...
                Value=true, ...
                Tooltip="After the fit, up to three more passes: any parameter " + ...
                        "resting on a bound has that bound eased out by a tenth " + ...
                        "of its range (never past the component's own limit), and " + ...
                        "the fit is run again from where it stopped. A pass is " + ...
                        "kept only if chi^2 improves." + newline + ...
                        "Turn this off to hold a peak exactly where you " + ...
                        "bounded it, and for the quickest fit.", ...
                ValueChangedFcn=@(~,~) obj.updateRunSummary());
            obj.App.Ctrl.autoRefine.Layout.Column = [1 2];
            % Selecting a spectrum that has no fit of its own fits it there
            % and then, seeded from the one before, so what is drawn over a
            % spectrum is always that spectrum's fit, never another's.
            obj.App.Ctrl.fitOnSelect = uicheckbox(og, Text="Fit on spectrum selection", ...
                Value=true, ...
                Tooltip="Selecting a spectrum that has not been fitted fits " + ...
                        "it straight away, starting from the current solution", ...
                ValueChangedFcn=@(~,~) obj.updateRunSummary());
            obj.App.Ctrl.fitOnSelect.Layout.Column = [1 2];
            % How far Sliding fit moves its window each time (0: to the next peak).
            l = uilabel(og, Text="Sliding step");
            l.Layout.Row = 8; l.Layout.Column = 1;
            obj.App.Ctrl.slideStep = uieditfield(og, "numeric", Value=0, Limits=[0 Inf], ...
                ValueDisplayFormat="%.4g cm⁻¹", ...
                Tooltip="Sliding fit: how far the window's right edge moves each " + ...
                        "time. 0 moves it to just past the next peak.");
            obj.App.Ctrl.slideStep.Layout.Row = 8; obj.App.Ctrl.slideStep.Layout.Column = 2;
            tO.Tooltip = "How a fit runs: these apply to Fit spectrum, Fit all, " + ...
                "refine and Fit this peak.";
            b = uibutton(og, Text="Reset to start", ...
                Tooltip="Put the model back as it was before the last fit", ...
                ButtonPushedFcn=@(~,~) obj.resetModelValues());
            b.Layout.Row = 10; b.Layout.Column = [1 2];

            % Batch: the whole series
            bg = uigridlayout(tB, [6 2], RowSpacing=6, Padding=[10 10 10 8]);
            bg.RowHeight = {26, 26, 0, '1x', 30, 30};
            bg.ColumnWidth = {90, '1x'};
            uilabel(bg, Text="Order");
            % Consecutively through the series (by temperature, when there
            % is one), either way, or exactly the spectra you choose, in
            % the order you choose.
            obj.App.Ctrl.fitOrder = uidropdown(bg, ...
                Items={'low → high', 'high → low', 'custom...'}, ...
                ItemsData={'ascending', 'descending', 'custom'}, Value='ascending', ...
                Tooltip="low → high / high → low: every spectrum, in order of " + ...
                        "the series variable (Temperature, ...)." + newline + ...
                        "custom: choose which spectra to fit, and in what order.", ...
                ValueChangedFcn=@(src,~) obj.onOrderSetting(string(src.Value)));
            uilabel(bg, Text="Seed", Tooltip="Where each spectrum's fit starts");
            obj.App.Ctrl.fitSeed = uidropdown(bg, ...
                Items={'previous','model','data'}, Value='previous', ...
                Tooltip="previous: the neighbour's solution (best for a smooth " + ...
                        "series); model: the values in the table; data: measured " + ...
                        "from each spectrum", ...
                ValueChangedFcn=@(~,~) obj.updateRunSummary());
            obj.App.Ctrl.batchSummary = uilabel(bg, Text="", WordWrap="on", ...
                FontColor=th.Text);
            obj.App.Ctrl.batchSummary.Layout.Column = [1 2];
            obj.App.Ctrl.batchSummary.Visible = "off";      % the record; shown as tiles
            obj.BatchInfo = raman.app.ui.InfoPanel(bg, OnAction=@(k) obj.onInfoAction(k));
            obj.BatchInfo.Html.Layout.Row = 4; obj.BatchInfo.Html.Layout.Column = [1 2];
            b = uibutton(bg, Text="Choose custom order...", ...
                Tooltip="Tick the spectra to fit and put them in order", ...
                ButtonPushedFcn=@(~,~) obj.onOrderSetting("custom"));
            b.Layout.Row = 5; b.Layout.Column = [1 2];
            b = uibutton(bg, Text="Fit all", FontWeight="bold", ...
                Tooltip="Fit every spectrum of the source, in this order (Shift+F5)", ...
                ButtonPushedFcn=@(~,~) obj.doFitAll());
            b.Layout.Row = 6; b.Layout.Column = [1 2];

            % Results: what the fits came to
            rg = uigridlayout(tR, [4 1], RowSpacing=6, Padding=[10 10 10 8]);
            rg.RowHeight = {30, 30, 30, '1x'};
            tR.Tooltip = "Every fit so far, single and batch, for the source on screen";
            uibutton(rg, Text="Results...", ...
                Tooltip="The results tables: goodness of fit, parameters and peaks, per spectrum", ...
                ButtonPushedFcn=@(~,~) obj.showFitResults());
            uibutton(rg, Text="Export CSV...", ...
                Tooltip="Write the parameter, peak and goodness-of-fit tables as CSV", ...
                ButtonPushedFcn=@(~,~) obj.exportFits());
            uibutton(rg, Text="Copy the plot's data", ...
                Tooltip="x, the data, every component, the fit and the residual, " + ...
                        "tab-separated, for Origin or Excel", ...
                ButtonPushedFcn=@(~,~) obj.copyFitData());

            % Snapshots: saved versions of the fit
            ng = uigridlayout(tS, [4 1], RowSpacing=6, Padding=[10 10 10 8]);
            ng.RowHeight = {30, 30, 30, '1x'};
            tS.Tooltip = "A snapshot keeps the model as it is (shapes, values, bounds, " + ...
                "names, range, background rule and weights) to restore, undo or compare";
            uibutton(ng, Text="Save a snapshot now", ...
                ButtonPushedFcn=@(~,~) obj.snapshotNow());
            uibutton(ng, Text="Snapshots...", FontWeight="bold", ...
                Tooltip="Save this fit (shapes, values, bounds, background) as a " + ...
                        "snapshot; restore, undo or compare snapshots", ...
                ButtonPushedFcn=@(~,~) obj.showSnapshots());
            uibutton(ng, Text="Fit tree", Icon=raman.app.ui.Theme.icon("tree", "ink"), ...
                Tooltip="The final fit as the root, each snapshot fitted over the " + ...
                        "same spectra as a branch", ...
                ButtonPushedFcn=@(~,~) obj.showFitTree());

            % ---- the plot ------------------------------------------------
            right = uipanel(top, Title="Spectrum and residual", BackgroundColor=[1 1 1]);
            pg = uigridlayout(right, [3 1]);
            pg.RowHeight = {28, '1x', 88};
            pg.Padding = [4 4 4 4];

            % Every control at its natural width, so none is cut off: what is
            % drawn first, then the click mode, then the buttons pushed to
            % the right by the flexible gap.
            % Two rows: the buttons drop under the tick boxes when the plot
            % is too narrow for one (FITPLOTBAR), rather than off its edge.
            ptop = uigridlayout(pg, [2 8], Padding=[0 0 0 0], ColumnSpacing=10, RowSpacing=4);
            ptop.ColumnWidth = {'fit', 'fit', 'fit', 'fit', 'fit', 0, '1x', 'fit'};
            ptop.RowHeight = {28, 0};
            obj.PlotBar = ptop;
            right.AutoResizeChildren = "off";
            right.SizeChangedFcn = @(~,~) obj.fitPlotBar();
            % Undo / redo the model, and the spectrum before / after this
            % one (the Spectrum picker above stays): beside Focus plot, so
            % stepping through a series is a click, or Ctrl+Left / Right.
            % They sit in one group: the last column of the one-line bar, or
            % the whole second row (right-aligned) when it wraps.
            nav = uigridlayout(ptop, [1 9], Padding=[0 0 0 0], ColumnSpacing=4, ...
                ColumnWidth={0, 30, 30, 4, 30, 30, 'fit', 30, 30});
            nav.Layout.Row = 1; nav.Layout.Column = 8;
            obj.PlotTools = nav;
            uilabel(nav, Text="");
            uibutton(nav, Text="↶", FontSize=14, ...
                Tooltip="Undo the last change to the model (Ctrl+Z)", ...
                ButtonPushedFcn=@(~,~) obj.App.undo());
            uibutton(nav, Text="↷", FontSize=14, ...
                Tooltip="Redo what Undo took back (Ctrl+Y)", ...
                ButtonPushedFcn=@(~,~) obj.App.redo());
            uilabel(nav, Text="");
            obj.App.Ctrl.fitPrev = uibutton(nav, Text="◀", ...
                Tooltip="Previous spectrum (Left arrow)", ...
                ButtonPushedFcn=@(~,~) obj.stepSpectrum(-1));
            obj.App.Ctrl.fitNext = uibutton(nav, Text="▶", ...
                Tooltip="Next spectrum (Right arrow)", ...
                ButtonPushedFcn=@(~,~) obj.stepSpectrum(+1));
            obj.App.Ctrl.focusPlot = uibutton(nav, "state", Text="⤢ Focus plot", ...
                Tooltip="Give the plot the whole stage: the settings tabs and the " + ...
                        "parameters step aside. Press again to bring them back.", ...
                ValueChangedFcn=@(src,~) obj.focusPlot(src.Value));
            obj.App.Ctrl.focusPlot.Layout.Column = 7;
            obj.App.Ctrl.showComponents = uicheckbox(ptop, Text="components", ...
                Value=true, ValueChangedFcn=@(~,~) obj.refreshFitPlot());
            obj.App.Ctrl.showComponents.Layout.Row = 1; obj.App.Ctrl.showComponents.Layout.Column = 1;
            obj.App.Ctrl.componentsOnBg = uicheckbox(ptop, Text="on background", ...
                Value=true, ValueChangedFcn=@(~,~) obj.refreshFitPlot(), ...
                Tooltip="Draw each peak standing on the background terms " + ...
                        "instead of on zero. Display only: the fit is the same");
            obj.App.Ctrl.componentsOnBg.Layout.Row = 1; obj.App.Ctrl.componentsOnBg.Layout.Column = 2;
            obj.App.Ctrl.dragPeaks = uicheckbox(ptop, Text="drag peaks", ...
                Value=true, ValueChangedFcn=@(~,~) obj.onDragMode("drag"), ...
                Tooltip="A hand over the plot: press on or near a peak or a " + ...
                        "background and drag it. Sideways moves its centre, " + ...
                        "up and down its height (a background slides up and " + ...
                        "down); the table follows as you drag. A centre " + ...
                        "dragged past its bounds takes them with it, unless " + ...
                        "Fix bounds is ticked; Fix holds a value still");
            obj.App.Ctrl.dragPeaks.Layout.Row = 1; obj.App.Ctrl.dragPeaks.Layout.Column = 3;
            obj.App.Ctrl.showBounds = uicheckbox(ptop, Text="drag bounds", ...
                Value=true, ValueChangedFcn=@(~,~) obj.refreshFitPlot(), ...
                Tooltip="Show the selected parameter's Lower and Upper as " + ...
                        "handles you can drag on the plot");
            obj.App.Ctrl.showBounds.Layout.Row = 1; obj.App.Ctrl.showBounds.Layout.Column = 4;
            obj.App.Ctrl.clickSeed = uicheckbox(ptop, Text="click adds a peak", ...
                Value=false, ValueChangedFcn=@(~,~) obj.onDragMode("seed"), ...
                Tooltip="While this is on a press places a new peak of the " + ...
                        "shape chosen under Peak on the left, so the curves " + ...
                        "already there cannot be dragged");
            obj.App.Ctrl.clickSeed.Layout.Row = 1; obj.App.Ctrl.clickSeed.Layout.Column = 5;
            % Kept in step with the Peak picker on the left, which is where the
            % shape is chosen; not shown twice.
            obj.App.Ctrl.clickShape = uidropdown(ptop, Items={'lorentzian'}, ...
                Visible="off", ValueChangedFcn=@(~,~) obj.syncPeakShape("plot"));
            obj.App.Ctrl.clickShape.Layout.Row = 1; obj.App.Ctrl.clickShape.Layout.Column = 6;
            % The grid on every plot of the app, on or off (kept between sessions).
            obj.App.Ctrl.plotGrid = uicheckbox(ptop, Text="grid", ...
                Value=logical(raman.app.Prefs.cached("PlotGrid", true)), ...
                Tooltip="Grid lines on the plots: this one and every other", ...
                ValueChangedFcn=@(src,~) obj.setPlotGrid(src.Value));
            obj.App.Ctrl.plotGrid.Layout.Row = 1; obj.App.Ctrl.plotGrid.Layout.Column = 7;
            % Copy and Pop out as icons (their names in the tooltips), so the
            % bar fits a small window.
            b = uibutton(nav, Text="", Icon=raman.app.ui.Theme.icon("copy", "ink"), ...
                Tooltip="Copy" + newline + "x, the data, every component, the fit and " + ...
                        "the residual to the clipboard as tab-separated columns, " + ...
                        "ready to paste into Origin or Excel", ...
                ButtonPushedFcn=@(~,~) obj.copyFitData());
            b.Layout.Column = 8;
            b = uibutton(nav, Text="", Icon=raman.app.ui.Theme.icon("undock", "ink"), ...
                Tooltip="Pop out" + newline + "The fit in its own resizable window", ...
                ButtonPushedFcn=@(~,~) obj.popOutFit());
            b.Layout.Column = 9;

            obj.App.Ax.fit = uiaxes(pg);
            obj.App.Ax.fit.Layout.Row = 2;
            obj.App.Ax.fitResid = uiaxes(pg);
            obj.App.Ax.fitResid.Layout.Row = 3;
            title(obj.App.Ax.fit, "No data loaded");
            ylabel(obj.App.Ax.fitResid, "Residual");
            obj.App.Ax.fit.ButtonDownFcn = @(src,ev) obj.onFitAxesClick(ev);
            % The mouse on the fit plot is the app's: the wheel zooms; a drag
            % on a curve moves it, a drag on empty space pans, a double-click
            % on empty space goes back to the whole range; the right button
            % opens a menu (add a peak here; on a peak: remove, fix / free,
            % colour). MATLAB's own double-click restore is left out; it
            % zoomed out when a peak was clicked twice to select and drag it.
            obj.App.Ax.fit.Interactions = zoomInteraction;
            obj.PlotMenu = uicontextmenu(ancestor(obj.App.Ax.fit, "figure"), ...
                ContextMenuOpeningFcn=@(src,~) obj.fillPlotMenu(src));
            obj.App.Ax.fit.ContextMenu = obj.PlotMenu;

            % ---- the parameters, full width ------------------------------
            % Peaks and backgrounds are different animals (a centre and a
            % width belong to a mode, a polynomial coefficient belongs to the
            % instrument) so they get a grid each, side by side.
            par = uipanel(g, BackgroundColor=th.Card, BorderType="line");
            pp = uigridlayout(par, [2 1], Padding=[8 4 8 6], RowSpacing=4);
            pp.RowHeight = {28, '1x'};
            hd = uigridlayout(pp, [1 9], Padding=[0 0 0 0], ColumnSpacing=6);
            hd.ColumnWidth = {'fit', '1x', 'fit', 'fit', 'fit', 'fit', 'fit', 'fit', 'fit'};
            uilabel(hd, Text="Parameters", FontWeight="bold", FontSize=13, ...
                FontColor=[0.20 0.28 0.42]);
            obj.App.Ctrl.paramNote = uilabel(hd, Text="", FontSize=11, FontColor=th.Muted);
            obj.peakFitButtons(hd);
            uibutton(hd, Text="Copy", ...
                Tooltip="Copy every parameter to the clipboard, as a table to paste " + ...
                        "into a spreadsheet: term, name, parameter, value, its " + ...
                        "standard error once fitted, bounds and fixed", ...
                ButtonPushedFcn=@(~,~) obj.copyParams());
            uibutton(hd, Text="Background tool...", ...
                Tooltip="Model the background on its own: the spectrum with " + ...
                        "its peaks masked, any number of background models " + ...
                        "tried and compared, the best sent to this fit", ...
                ButtonPushedFcn=@(~,~) obj.showBackgroundModel());
            obj.App.Ctrl.undockBtn = uibutton(hd, Text="⧉ Undock", ...
                Tooltip="Open the parameter tables in a window of their own, " + ...
                        "large enough for many peaks", ...
                ButtonPushedFcn=@(~,~) obj.undockParams());
            obj.App.Ctrl.paramFold = uibutton(hd, Text="▾ Hide", ...
                Tooltip="Fold the parameter tables away to give the plot the room; " + ...
                        "press again to bring them back", ...
                ButtonPushedFcn=@(~,~) obj.showParams(~obj.ParamsShown));
            split = uigridlayout(pp, [2 2], Padding=[0 0 0 0], RowSpacing=2, ColumnSpacing=8);
            split.RowHeight = {17, '1x'};
            split.ColumnWidth = {'3x', '2x'};
            obj.ParamSplit = split;
            uilabel(split, Text="Peaks", FontWeight="bold", FontColor=[0.20 0.28 0.42]);
            uilabel(split, Text="Background and continuum", FontWeight="bold", ...
                FontColor=[0.20 0.28 0.42]);
            obj.App.Ctrl.paramTable = obj.App.makeParamGrid(split, "peak");
            obj.App.Ctrl.paramTable.Layout.Row = 2; obj.App.Ctrl.paramTable.Layout.Column = 1;
            obj.App.Ctrl.bgTable = obj.App.makeParamGrid(split, "bg");
            obj.App.Ctrl.bgTable.Layout.Row = 2; obj.App.Ctrl.bgTable.Layout.Column = 2;
            obj.fitGridWidths();
            % The parameters are as tall as the longer table, and the plot
            % takes the rest: refitted whenever either table changes.
            addlistener(obj.App.Ctrl.paramTable, "Data", "PostSet", @(~,~) obj.fitParamsHeight());
            addlistener(obj.App.Ctrl.bgTable, "Data", "PostSet", @(~,~) obj.fitParamsHeight());
            obj.attachRemoveMenus();            % right-click a row: Remove that term

            % ---- what runs and what keeps it, pinned ---------------------
            act = uipanel(g, BackgroundColor=th.Card, BorderType="line");
            ag = uigridlayout(act, [1 9], Padding=[8 5 8 5], ColumnSpacing=8);
            ag.ColumnWidth = {150, 110, 120, 120, 110, '1x', 'fit', 'fit', 'fit'};
            uibutton(ag, Text="Fit spectrum   F5", FontWeight="bold", ...
                Tooltip="Fit the model to the spectrum on screen (F5)", ...
                ButtonPushedFcn=@(~,~) obj.doFit());
            uibutton(ag, Text="Fit all", ...
                Tooltip="Fit every spectrum of the source (Shift+F5); order and " + ...
                        "seed are in the Batch tab", ...
                ButtonPushedFcn=@(~,~) obj.doFitAll());
            uibutton(ag, Text="Save progress", ...
                Tooltip="Save where you are (every fit so far, the model " + ...
                        "and the settings) to carry on later. Partial is " + ...
                        "fine; the final set is not touched.", ...
                ButtonPushedFcn=@(~,~) obj.saveProgress());
            uibutton(ag, Text="Final save...", ...
                Tooltip="Save the parameters of every fitted spectrum to " + ...
                        "03 Fitting/final, the set stages 4 and 5 use. " + ...
                        "Asks first.", ...
                ButtonPushedFcn=@(~,~) obj.doFinalFit());
            uibutton(ag, Text="Fit tree", Icon=raman.app.ui.Theme.icon("tree", "ink"), ...
                Tooltip="The final fit and every snapshot fitted over the same " + ...
                        "spectra, side by side: parameters, components and physics", ...
                ButtonPushedFcn=@(~,~) obj.showFitTree());
            uilabel(ag, Text="");
            % The one number worth reading at a glance, large; a short red
            % note only when something needs a look; everything else one
            % click away behind Details.
            obj.App.Ctrl.fitSummary = uilabel(ag, Text="Not fitted yet", ...
                FontSize=13, FontColor=[0.45 0.45 0.5]);
            obj.App.Ctrl.fitFlag = uilabel(ag, Text="", FontSize=11, ...
                FontColor=[0.75 0.2 0.15]);
            obj.App.Ctrl.fitDetails = uibutton(ag, Text="Details...", ...
                Enable="off", ...
                Tooltip="Adjusted R^2, RMSE, chi^2, AIC/BIC, points, free " + ...
                        "parameters, solver, and anything held at a bound", ...
                ButtonPushedFcn=@(~,~) obj.showFitDetails());

            obj.App.attachRange("fit", obj.App.Ax.fit, obj.App.Ctrl.fitLo, obj.App.Ctrl.fitHi, ...
                obj.App.Ctrl.fitPick, @() obj.refreshFitPlot());

            obj.refreshComponentList();
            obj.updateRunSummary();
            obj.App.PeakUI.idle();          % the hand over the plot
        end

        function fitPlotBar(obj)
            %FITPLOTBAR  The row over the fit plot on one line when the plot
            %   is wide enough for it, on two (tick boxes, then the buttons
            %   on the right) when it is not, so no button is ever cut off.
            bar = obj.PlotBar;
            if isempty(bar) || ~isvalid(bar), return, end
            pg = bar.Parent; right = pg.Parent;
            s = raman.app.ui.Theme.scaleOf(bar);
            w = getpixelposition(right);
            % What the one-line bar needs, in design pixels: the six tick
            % boxes, undo/redo and the arrows, Focus plot, Copy, Pop out.
            narrow = w(3) / s < 820;        % measured: the line takes ~805
            % One line: the buttons in the last column. Two: they take the
            % whole second row, pushed right, and their column closes, so
            % the tick boxes get the width back.
            T = obj.PlotTools;
            if narrow, pos = {2, [1 8]}; col8 = 0; lead = '1x';
            else,      pos = {1, 8};     col8 = 'fit'; lead = 0; end
            if ~isequal(T.Layout.Row, pos{1}) || ~isequal(T.Layout.Column, pos{2})
                T.Layout.Row = pos{1}; T.Layout.Column = pos{2};
                raman.app.ui.Theme.setCol(bar, 8, col8);
                raman.app.ui.Theme.setCol(T, 1, lead);
                raman.app.ui.Theme.setRow(bar, 2, 28 * narrow);
                raman.app.ui.Theme.setRow(pg, 1, 28 + 32 * narrow);
            end
        end

        function fitParamsHeight(obj)
            %FITPARAMSHEIGHT  The parameters strip, as tall as the longer of
            %   its two tables (3 to 12 rows, then they scroll); the plot
            %   takes the rest. Not while folded, focused, undocked, or after
            %   the gap above it was dragged by hand.
            g = obj.FitGrid;
            if isempty(g) || ~isvalid(g) || ~obj.ParamsShown || obj.Focused, return, end
            if ~isempty(obj.ParamWin) && isgraphics(obj.ParamWin), return, end
            if isappdata(g, "UserSized") && getappdata(g, "UserSized"), return, end
            C = obj.App.Ctrl;
            if ~isfield(C, "paramTable") || ~isgraphics(C.paramTable), return, end
            n = max(size(C.paramTable.Data, 1), size(C.bgTable.Data, 1));
            n = min(max(n, 3), 12);
            % header row, the two table titles, the tables' header and rows
            px = 34 + 19 + raman.app.ui.TableFit.HEAD + n * raman.app.ui.TableFit.ROW + ...
                raman.app.ui.TableFit.SCROLL + 22;
            raman.app.ui.Theme.setRow(g, 3, px);
        end

        function showParams(obj, show)
            %SHOWPARAMS  Fold the parameter tables away to their header (the
            %   plot takes the room), or bring them back.
            g = obj.FitGrid;
            if isempty(g) || ~isvalid(g), return, end
            obj.ParamsShown = logical(show);
            C = obj.App.Ctrl;
            if show
                obj.ParamsShown = true;
                obj.fitParamsHeight();
                C.paramFold.Text = "▾ Hide";
                C.paramNote.Text = "";
            else
                raman.app.ui.Theme.setRow(g, 3, 40);
                C.paramFold.Text = "▴ Show";
                M = obj.App.Model;
                nP = nnz(M.kindMask("peak")); nB = M.nTerms - nP;
                P = @raman.app.ui.Theme.plural;
                C.paramNote.Text = sprintf("%d %s  ·  %d %s", nP, P(nP, "peak", "peaks"), ...
                    nB, P(nB, "background term", "background terms"));
            end
        end

        function focusPlot(obj, on)
            %FOCUSPLOT  The plot alone: the settings tabs and the parameters
            %   step aside, and come back as they were.
            obj.Focused = logical(on);
            top = obj.TopGrid;
            if isempty(top) || ~isvalid(top), return, end
            persistent wasShown
            if on
                wasShown = obj.ParamsShown;
                raman.app.ui.Theme.setCol(top, 1, 0);
                obj.showParams(false);
            else
                obj.App.relayout();
                if isempty(wasShown) || wasShown, obj.showParams(true); end
            end
            obj.App.Ctrl.focusPlot.Value = logical(on);
        end

        function fitGridWidths(obj)
            %FITGRIDWIDTHS  The nine columns share the width they are given,
            %   so every one is in view without scrolling sideways; the tick
            %   boxes stay narrow and the numbers get the room.
            C = obj.App.Ctrl;
            for t = [C.paramTable C.bgTable]
                t.ColumnWidth = {'6x', '5x', '5x', '7x', 36, '6x', '6x', 62, '5x'};
            end
        end

        function updateRunSummary(obj)
            %UPDATERUNSUMMARY  The run's settings, in words, beside the model
            %   and in the Batch tab; each is changed in its own tab, and
            %   none of them should be a surprise when Fit is pressed.
            C = obj.App.Ctrl;
            if ~isfield(C, "runSummary") || ~isgraphics(C.runSummary), return, end
            onoff = ["off" "on"];
            bnd = shown(C.fitBounds);
            C.runSummary.Text = sprintf("Weights: %s  ·  Solver: %s  ·  Restarts: %d\n" + ...
                "Bounds: %s  ·  Background: %s\nRefine: %s  ·  Fit on select: %s", ...
                shown(C.fitWeights), shown(C.fitSolver), round(C.fitStarts.Value), bnd, ...
                shown(C.fitBgRule), onoff(1 + C.autoRefine.Value), onoff(1 + C.fitOnSelect.Value));
            I = @raman.app.ui.InfoPanel.item;
            onk = @(v) ifelse(v, "good", "muted");
            obj.InfoRun = raman.app.ui.InfoPanel.section("Run settings", [ ...
                I("Weights", shown(C.fitWeights)), I("Solver", shown(C.fitSolver)), ...
                I("Restarts", round(C.fitStarts.Value)), I("Bounds", bnd), ...
                I("Background", shown(C.fitBgRule)), ...
                I("Refine", onoff(1 + C.autoRefine.Value), onk(C.autoRefine.Value)), ...
                I("Fit on select", onoff(1 + C.fitOnSelect.Value), onk(C.fitOnSelect.Value))], ...
                Action="Change...", Key="options", Cols=3);
            obj.drawModelInfo();
            if isfield(C, "batchSummary") && isgraphics(C.batchSummary)
                n = NaN;
                try
                    W = obj.sourceSet();
                    if ~isempty(W), n = W.nSpectra; end
                catch
                end
                order = string(C.fitOrder.Value);
                if order == "custom"
                    k = numel(obj.CustomOrder);
                    what = sprintf("%d chosen, your order", k);
                    if k == 0, what = "none chosen yet"; end
                elseif isfinite(n)
                    what = sprintf("%d spectra  ·  %s", n, shown(C.fitOrder));
                else
                    what = shown(C.fitOrder);
                end
                C.batchSummary.Text = strjoin([what, ...
                    "Seed: " + shown(C.fitSeed), "Bounds: " + bnd], "  ·  ");
                C.batchSummary.Tooltip = "Each fit starts from the seed. A spectrum " + ...
                    "that fails is named and skipped; the fits already done are kept.";
                if ~isempty(obj.BatchInfo) && isvalid(obj.BatchInfo)
                    I = @raman.app.ui.InfoPanel.item;
                    if order == "custom"
                        k = numel(obj.CustomOrder);
                        sp = I("Spectra", ifelse(k == 0, "none chosen", k + " chosen"), ...
                            ifelse(k == 0, "warn", ""));
                        od = I("Order", "yours");
                    else
                        sp = I("Spectra", ifelse(isfinite(n), string(n), "all"));
                        od = I("Order", shown(C.fitOrder));
                    end
                    obj.BatchInfo.update([raman.app.ui.InfoPanel.section("Fit all will fit", ...
                        [sp, od, I("Seed", shown(C.fitSeed)), I("Bounds", bnd), ...
                         I("Source", shown(C.fitSource))], Cols=2, ...
                        Note="A spectrum that fails is named and skipped; the fits already done are kept."), ...
                        obj.InfoRun]);
                end
            end
            function t = shown(dd)
                % What a dropdown shows, rather than the value it carries.
                t = string(dd.Value);
                if ~isempty(dd.ItemsData)
                    k = find(strcmp(cellstr(string(dd.ItemsData)), char(t)), 1);
                    if ~isempty(k), t = string(dd.Items{k}); end
                end
            end
        end

        function onBoundsSetting(obj)
            obj.onBoundsMode();
            obj.updateRunSummary();
        end

        function onOrderSetting(obj, v)
            %ONORDERSETTING  The batch order changed, or "Choose custom
            %   order..." was pressed.
            if v == "custom", obj.App.Ctrl.fitOrder.Value = 'custom'; end
            obj.onBatchOrder(v);
            obj.updateRunSummary();
        end

        function snapshotNow(obj)
            %SNAPSHOTNOW  Keep the fit as it stands, under the next free name.
            try
                obj.captureSnapshot("");
            catch ME
                uialert(obj.App.Fig, ME.message, "Nothing to keep");
                return
            end
            if ~isempty(obj.SnapWin) && isvalid(obj.SnapWin) && ismethod(obj.SnapWin, "refresh")
                obj.SnapWin.refresh();
            end
        end

        function updateSelTermNote(obj, t)
            %UPDATESELTERMNOTE  Which term the plot and the bound handles are
            %   on, by its label, the name given to it, and its shape.
            C = obj.App.Ctrl;
            if ~isfield(C, "selTermNote") || ~isgraphics(C.selTermNote), return, end
            M = obj.App.Model;
            I = @raman.app.ui.InfoPanel.item;
            if t < 1 || t > M.nTerms
                C.selTermNote.Text = "Selected: none";
                obj.InfoSel = raman.app.ui.InfoPanel.section("Selected term", [], ...
                    Note="None: click a row of the parameters, or a curve on the plot");
                obj.drawModelInfo();
                return
            end
            lab = M.labels(t); nm = obj.App.peakName(lab);
            txt = "Selected: " + lab;
            if nm ~= lab, txt = txt + "  /  " + nm; end
            C.selTermNote.Text = txt + "   (" + M.Terms(t).Comp.Name + ")";
            pk = M.kindMask("peak");
            kind = ifelse(pk(t), "peak", "background");
            items = [I("Term", lab, "accent"), I("Shape", M.Terms(t).Comp.Name), ...
                I("Kind", kind)];
            if nm ~= lab, items(end+1) = I("Name", nm); end
            obj.InfoSel = raman.app.ui.InfoPanel.section("Selected term", items, ...
                Action="Fit this peak", Key="fitpeak", Cols=numel(items));
            obj.drawModelInfo();
        end

        function drawModelInfo(obj)
            %DRAWMODELINFO  The Model tab's block: the term selected, then
            %   the settings the next fit runs with.
            if isempty(obj.ModelInfo) || ~isvalid(obj.ModelInfo), return, end
            S = [obj.InfoSel, obj.InfoRun];
            if isempty(S), return, end
            obj.ModelInfo.update(S);
        end

        function onInfoAction(obj, key)
            %ONINFOACTION  A link in the Model tab's block.
            switch key
                case "options"
                    tabs = obj.App.Ctrl.fitTabs;
                    tabs.SelectedTab = tabs.Children(2);
                case "fitpeak"
                    obj.fitPeaksAlone("selected");
            end
        end

        function setPlotGrid(obj, on)
            %SETPLOTGRID  Grid lines on the app's plots, or not: this one at
            %   once, the others as they are drawn.
            raman.app.Prefs.set("PlotGrid", logical(on));
            ax = struct2cell(obj.App.Ax);
            raman.app.ui.Theme.plotGrid(ax{:});
        end

        function onDragMode(obj, which)
            %ONDRAGMODE  "drag peaks" and "click adds a peak" both want the
            %   press on the plot; ticking one takes it from the other.
            c = obj.App.Ctrl;
            if which == "drag" && c.dragPeaks.Value, c.clickSeed.Value = false; end
            if which == "seed" && c.clickSeed.Value
                c.dragPeaks.Value = false;
                % The toolbar's zoom or pan would take the press: hand it
                % back to the plot, keeping the view it zoomed to.
                try, zoom(obj.App.Ax.fit, "off"); pan(obj.App.Ax.fit, "off"); catch, end
            end
            obj.App.PeakUI.idle();
            obj.refreshFitPlot();
        end

        % -----------------------------------------------------------------
        %  Stage 4 : Peaks
        % -----------------------------------------------------------------

        function onShow(obj)
            %ONSHOW  The resolution box shows the measurement conditions'
            %   value, which may have been set in stage 1 since.
            obj.syncResolution();
        end

        function refreshComponentList(obj)
            %REFRESHCOMPONENTLIST  Reload the component dropdowns from the library.
            T = raman.model.library(AsTable=true, Refresh=true, ...
                Kind=raman.model.Component.SPECTRAL_KINDS);
            % Peaks in the peak picker; backgrounds and continua in the other,
            % since both are things you put under a peak rather than beside it.
            obj.fillPicker("peakList", T(T.Kind == "peak", :), "lorentzian");
            obj.fillPicker("bgList", ...
                T(ismember(T.Kind, ["background" "continuum"]), :), "linear");

            peaks = T.Name(T.Kind == "peak");
            if isempty(peaks), peaks = T.Name; end
            obj.App.Ctrl.clickShape.Items = cellstr(peaks);
            % The plot's shape follows the panel's, so the two never disagree.
            obj.syncPeakShape("panel");
        end

        function syncPeakShape(obj, from)
            %SYNCPEAKSHAPE  Keep the two peak pickers showing one choice.
            %
            %   The Peak dropdown on the left and the shape beside "click adds
            %   a peak" are the same decision offered in two places, so a peak
            %   placed by clicking is the shape the panel says it is, and
            %   changing either moves the other. Setting Value in code does not
            %   fire ValueChangedFcn, so this cannot bounce between them.
            arguments
                obj
                from (1,1) string   % "panel" or "plot": which one was changed
            end
            C = obj.App.Ctrl;
            if ~isfield(C, "peakList") || ~isfield(C, "clickShape"), return, end
            if ~isvalid(C.peakList) || ~isvalid(C.clickShape), return, end
            if from == "panel"
                to = C.clickShape; v = C.peakList.Value;
            else
                to = C.peakList;   v = C.clickShape.Value;
            end
            if any(strcmp(to.Items, v)), to.Value = v; end
            obj.syncResolution();       % the wG box, beside a Voigt only
        end

        function fillPicker(obj, ctrl, T, preferred)
            %FILLPICKER  One of the two component pickers, keeping whatever it
            %   was pointing at if that component is still there.
            c = obj.App.Ctrl.(ctrl);
            if isempty(T)
                c.Items = {'(none)'}; c.ItemsData = []; return
            end
            old = string(c.Value);
            items = T.Name;
            % A continuum sits in the background picker but is not a
            % background, so it says which it is; so does anything you wrote.
            for k = 1:height(T)
                tags = string.empty(1,0);
                if T.Kind(k) == "continuum", tags(end+1) = "continuum"; end %#ok<AGROW>
                if T.Source(k) ~= "builtin", tags(end+1) = "yours"; end     %#ok<AGROW>
                if ~isempty(tags)
                    items(k) = items(k) + "   (" + strjoin(tags, ", ") + ")";
                end
            end
            c.Items = cellstr(items);
            c.ItemsData = cellstr(T.Name);
            if ismember(old, T.Name)
                c.Value = char(old);
            elseif ismember(preferred, T.Name)
                c.Value = char(preferred);
            end
        end

        function name = pickerFor(~, kind)
            %PICKERFOR  Which picker a newly written component belongs in.
            if kind == "peak", name = "peakList"; else, name = "bgList"; end
        end

        function S = sourceSet(obj)
            %SOURCESET  The dataset the fit works on: whichever source is picked.
            %   Falls back to whatever the pipeline last produced, so driving
            %   the app from a script by setting App.Working still works.
            S = [];
            if ~isempty(obj.App.Sources)
                S = obj.App.Sources.current();
            end
            if isempty(S), S = obj.App.Working; end
        end

        function refreshFitSources(obj)
            %REFRESHFITSOURCES  Repopulate the Source picker from the registry.
            if ~isfield(obj.App.Ctrl, "fitSource") || ...
                    ~isgraphics(obj.App.Ctrl.fitSource)
                return
            end
            d = obj.App.Ctrl.fitSource;
            labels = obj.App.Sources.labels();
            if isempty(labels)
                d.Items = {'(no data)'};
                d.Value = '(no data)';
                d.Tooltip = "Scan a folder in stage 1; each stage then adds " + ...
                    "the data it produced to this list.";
                obj.refreshFitSpectra();
                return
            end
            key = obj.App.Sources.ensureSelection();
            d.Items = cellstr(labels);
            d.Value = char(obj.App.Sources.labelOf(key));
            d.Tooltip = obj.App.Sources.describe(key);
            obj.refreshFitSpectra();
        end

        function onFitSourceChanged(obj)
            %ONFITSOURCECHANGED  Fit a different stage's output.
            key = obj.App.Sources.keyForLabel(string(obj.App.Ctrl.fitSource.Value));
            if strlength(key) == 0, return, end
            dlg = [];
            if isempty(obj.App.Sources.get(key))
                dlg = uiprogressdlg(obj.App.Fig, Title="Reading", ...
                    Message="Reading that folder...", Indeterminate="on");
            end
            ok = obj.App.Sources.select(key);
            if ~isempty(dlg), close(dlg); end
            if ~ok
                uialert(obj.App.Fig, sprintf( ...
                    "Nothing could be read for '%s'. The folder it was written " + ...
                    "to may have been moved or emptied.", ...
                    obj.App.Sources.labelOf(key)), "That source is not there");
                obj.refreshFitSources();
                return
            end
            S = obj.App.Sources.current();
            obj.App.say("Fitting %s · %d spectra.  %s", ...
                obj.App.Sources.labelOf(key), S.nSpectra, ...
                obj.App.Sources.folderOf(key));
            obj.App.updateFigureControls();
        end

        function pickSourceFolder(obj)
            %PICKSOURCEFOLDER  Fit a folder that is not one of the project's.
            start = string(obj.App.Ctrl.folder.Value);
            if ~isempty(obj.App.Project), start = obj.App.Project.Root; end
            if strlength(start) == 0 || ~isfolder(start), start = pwd; end
            d = uigetdir(start, "Folder of spectra to fit");
            figure(obj.App.Fig);
            if isequal(d, 0), return, end
            dlg = uiprogressdlg(obj.App.Fig, Title="Reading", ...
                Message="Reading " + string(d), Indeterminate="on");
            % Read with the pattern stage 1 is using: a folder chosen by hand
            % is as likely to hold .dat or .asc as the .txt a project writes.
            key = obj.App.Sources.addFolder(string(d), ...
                Pattern=string(obj.App.Ctrl.pattern.Value));
            close(dlg);
            if strlength(key) == 0
                uialert(obj.App.Fig, sprintf( ...
                    "No spectra could be read from %s.", string(d)), ...
                    "Nothing to fit");
                return
            end
            S = obj.App.Sources.current();
            obj.App.say("Fitting the folder %s · %d spectra.", ...
                string(d), S.nSpectra);
            obj.App.updateFigureControls();
        end

        function refreshFitSpectra(obj)
            %REFRESHFITSPECTRA  Repopulate the spectrum selector after a load.
            W = obj.sourceSet();
            if isempty(W) || W.nSpectra == 0
                obj.App.Ctrl.fitSpectrum.Items = {'(no data)'};
                obj.App.Ctrl.fitSpectrum.ItemsData = [];
                obj.syncSpectrumArrows();
                return
            end
            n = W.nSpectra;
            % Each spectrum by what it is and what has been done to it:
            % 11K_BoseCorrected, 11K_Dark_Si_Filter_Corrected, ...
            key = "";
            if ~isempty(obj.App.Sources), key = obj.App.Sources.Selected; end
            shown = raman.app.ProjectIO.displayNames(W, key);
            names = strings(1, n);
            for k = 1:n
                names(k) = sprintf("%d.  %s", k, shown(k));
            end
            old = obj.App.Ctrl.fitSpectrum.Value;
            obj.App.Ctrl.fitSpectrum.Items = cellstr(names);
            obj.App.Ctrl.fitSpectrum.ItemsData = 1:n;
            if isnumeric(old) && isscalar(old) && old >= 1 && old <= n
                obj.App.Ctrl.fitSpectrum.Value = old;
            else
                obj.App.Ctrl.fitSpectrum.Value = 1;
            end
            obj.syncSpectrumArrows();
            if obj.App.Ctrl.fitHi.Value <= obj.App.Ctrl.fitLo.Value
                obj.fitFullRange();
            else
                obj.refreshFitPlot();
            end
        end

        function k = fitIndex(obj)
            %FITINDEX  Which spectrum the Fit stage is looking at.
            v = obj.App.Ctrl.fitSpectrum.Value;
            if isnumeric(v) && isscalar(v)
                k = v;
            else
                k = 1;
            end
            W = obj.sourceSet();
            if ~isempty(W)
                k = min(max(k, 1), W.nSpectra);
            end
        end

        function stepSpectrum(obj, d)
            %STEPSPECTRUM  The spectrum D places on in the picker (-1 the one
            %   before, +1 the one after), as if chosen there: its own fit
            %   is shown, or it is fitted (Fit on spectrum selection).
            C = obj.App.Ctrl;
            if ~isfield(C, "fitSpectrum") || ~isgraphics(C.fitSpectrum), return, end
            n = numel(C.fitSpectrum.ItemsData);
            if n == 0, return, end
            k = min(max(obj.fitIndex() + d, 1), n);
            if k == C.fitSpectrum.Value, obj.syncSpectrumArrows(); return, end
            C.fitSpectrum.Value = k;
            obj.onFitSpectrumChanged();
        end

        function syncSpectrumArrows(obj)
            %SYNCSPECTRUMARROWS  Previous / next greyed at either end of the
            %   series; their tooltips name where they go.
            C = obj.App.Ctrl;
            if ~isfield(C, "fitPrev") || ~isgraphics(C.fitPrev), return, end
            items = string(C.fitSpectrum.Items);
            n = numel(C.fitSpectrum.ItemsData);
            k = obj.fitIndex();
            C.fitPrev.Enable = matlab.lang.OnOffSwitchState(n > 0 && k > 1);
            C.fitNext.Enable = matlab.lang.OnOffSwitchState(n > 0 && k < n);
            % Built as strings throughout: a tooltip reads back as char, and
            % char + newline is arithmetic on the character codes.
            prev = "Previous spectrum (Left arrow)";
            next = "Next spectrum (Right arrow)";
            if n > 0 && k > 1, prev = prev + newline + items(k - 1); end
            if n > 0 && k < n, next = next + newline + items(k + 1); end
            C.fitPrev.Tooltip = prev;
            C.fitNext.Tooltip = next;
        end

        function s = fitSpectrumNow(obj)
            %FITSPECTRUMNOW  The spectrum currently selected, or empty.
            s = [];
            W = obj.sourceSet();
            if isempty(W) || W.nSpectra == 0, return, end
            s = W.get(obj.fitIndex());
        end

        function b = backgroundRule(obj)
            %BACKGROUNDRULE  "free", "le" or "lt", for fitSpectrum's Background.
            b = "free";
            if isfield(obj.App.Ctrl, "fitBgRule") && isgraphics(obj.App.Ctrl.fitBgRule)
                b = string(obj.App.Ctrl.fitBgRule.Value);
            end
        end

        function r = fitRange(obj)
            r = [obj.App.Ctrl.fitLo.Value obj.App.Ctrl.fitHi.Value];
            if r(2) <= r(1), r = [-Inf Inf]; end
        end

        function fitFullRange(obj)
            s = obj.fitSpectrumNow();
            if isempty(s), return, end
            obj.App.Ctrl.fitLo.Value = floor(s.xRange(1));
            obj.App.Ctrl.fitHi.Value = ceil(s.xRange(2));
            obj.refreshFitPlot();
        end

        function onFitSpectrumChanged(obj)
            % This spectrum's own answer, if it has one: from Fit all first,
            % then from its last Fit this spectrum. Only with neither is the
            % shared model drawn over it.
            obj.syncSpectrumArrows();
            if obj.loadFittedFor(obj.fitIndex()) || obj.loadSingleFit()
                obj.refreshFitPlot();
                return
            end
            % No fit of its own yet: fit it now, from the current solution,
            % unless that has been switched off.
            C = obj.App.Ctrl;
            if isfield(C, "fitOnSelect") && C.fitOnSelect.Value && ...
                    obj.App.Model.nTerms > 0 && ~isempty(obj.fitSpectrumNow())
                obj.doFit();
                return
            end
            obj.noteCarriedModel();
            obj.clearFitSummary();
            obj.refreshFitPlot();
        end

        function k = specKey(~, name, meta)
            %SPECKEY  Which measurement a spectrum is, however it is named.
            %   The temperature when there is one: a spectrum read back from
            %   the project's saved folder is called 11K where it was loaded
            %   as S_11K, and it is still the same measurement. The name
            %   otherwise.
            k = "name:" + string(name);
            if isstruct(meta) && isfield(meta, "Temperature")
                t = meta.Temperature;
                if isnumeric(t) && isscalar(t) && isfinite(t)
                    k = sprintf("T:%g", t);
                end
            end
        end

        function tf = sameSpectrum(obj, R, s)
            %SAMESPECTRUM  Was result R fitted to spectrum s?
            tf = obj.specKey(R.Name, R.Meta) == obj.specKey(s.name, s.meta);
        end

        function tf = loadSingleFit(obj)
            %LOADSINGLEFIT  Bring back this spectrum's own Fit this spectrum.
            tf = false;
            s = obj.fitSpectrumNow();
            if isempty(s) || ~isKey(obj.SingleFits, char(obj.specKey(s.name, s.meta))), return, end
            R = obj.SingleFits(char(obj.specKey(s.name, s.meta)));
            % Only while it is still the same model: after peaks are added or
            % removed, an old answer would bring the old model back with it.
            M = obj.App.Model;
            if ~isempty(M) && M.nTerms > 0 && ...
                    ~isequal(sort(M.labels), sort(R.Model.labels))
                return
            end
            obj.adoptFit(R);
            obj.App.refreshParamTable();
            obj.updateFitSummary(R);
            obj.App.say("Showing the fit for %s.", s.name);
            tf = true;
        end

        function noteCarriedModel(obj)
            %NOTECARRIEDMODEL  Say when the model shown came from another spectrum.
            %
            %   There is one model, and every spectrum shares it. Fitting
            %   replaces its values with the solution, so selecting a different
            %   spectrum draws the last spectrum's answer over this spectrum's
            %   data. Between neighbouring temperatures that is exactly what
            %   you want, it is the same idea as the batch Seed=previous,
            %   but between distant ones it is a starting point tens of
            %   wavenumbers away, and the fit it leads to can be worse than
            %   the one a fresh seed would have found.
            %
            %   Nothing is changed here: the values and any bounds set by hand
            %   are left alone. It only says so, because the remedy is one
            %   button away.
            R = obj.App.FitResult;
            if isempty(R) || obj.App.Model.nTerms == 0, return, end
            s = obj.fitSpectrumNow();
            if isempty(s) || strlength(R.Name) == 0, return, end
            if obj.sameSpectrum(R, s)
                % Going quiet here would leave the warning from the spectrum
                % before this one on screen, still pointing at the wrong name.
                obj.App.say("Showing the fit for %s.", s.name);
                return
            end
            obj.App.say("Showing the fit from %s over %s · one model is " + ...
                "shared by every spectrum. Seed from data restarts it from " + ...
                "this one.", R.Name, s.name);
        end

        function tf = loadFittedFor(obj, k)
            %LOADFITTEDFOR  Put the batch fit's answer for this spectrum back
            %   into the parameter grid.
            %
            %   After Fit all, every spectrum has a solution of its own, its
            %   own centres, widths and heights. Selecting a spectrum brings
            %   that solution back into the boxes, so fine-tuning one spectrum
            %   starts from what the batch actually found for it rather than
            %   from the model's start values, and pressing Fit this spectrum
            %   refines it instead of fitting it again from scratch.
            %
            %   It gets out of the way in every case where loading would be
            %   wrong: no batch fit yet, a spectrum the batch could not fit, a
            %   model the user has since changed, or a selection that no
            %   longer lines up with what was fitted.
            tf = false;
            F = obj.App.Fits;
            if isempty(F) || k < 1 || k > F.nSpectra, return, end
            if ~F.OK(k), return, end
            R = F.get(k);
            if isempty(R) || isempty(R.Model) || R.Model.nTerms == 0, return, end

            % The model on screen is no longer the one that was fitted: the
            % user is building something else, so leave it alone.
            M = obj.App.Model;
            if ~isempty(M) && M.nTerms > 0 && ...
                    ~isequal(sort(M.labels), sort(F.Template.labels))
                return
            end

            % The picker and the batch must be talking about the same
            % spectrum. They are not, if the source changed since the run.
            s = obj.fitSpectrumNow();
            if ~isempty(s) && strlength(s.name) > 0 && strlength(R.Name) > 0 ...
                    && ~obj.sameSpectrum(R, s)
                return
            end

            obj.App.ModelBefore = obj.App.Model;
            obj.adoptFit(R);
            obj.App.refreshParamTable();
            obj.updateFitSummary(R);
            obj.App.say("Loaded the fit for %s from the batch run · " + ...
                "adjust it and press Fit this spectrum to refine it.", R.Name);
            tf = true;
        end

        % -----------------------------------------------------------------

        function addTerm(obj, name)
            %ADDTERM  Append the selected component to the model.
            if nargin < 2 || strlength(string(name)) == 0
                name = string(obj.App.Ctrl.peakList.Value);
            end
            % A sloppy-Gaussian background is a set, placed where you say.
            if name == "sloppyGauss", obj.addSloppyGauss(); return, end
            if obj.wantsResolution(name)
                obj.askResolution(@() obj.addTerm(name)); return
            end
            s = obj.fitSpectrumNow();
            try
                if isempty(s)
                    obj.App.Model = obj.App.Model.add(name);
                else
                    [x, y] = obj.fitData(s);
                    [x, y] = obj.seedData(name, x, y);
                    obj.App.Model = obj.App.Model.add(name, SeedX=x, SeedY=y);
                end
                obj.App.Model = obj.finishNewTerms(obj.App.Model, obj.App.Model.labels(end));
            catch ME
                % No window to say it in (a script): the error itself.
                if isempty(obj.App.Fig) || ~isgraphics(obj.App.Fig), rethrow(ME), end
                uialert(obj.App.Fig, ME.message, "Could not add that component");
                return
            end
            obj.App.FitResult = [];
            obj.App.refreshParamTable();
            obj.refreshFitPlot();
            obj.App.say("Added %s; the model now has %d terms, %d parameters.", ...
                name, obj.App.Model.nTerms, obj.App.Model.nParams);
        end

        function [x, y] = seedData(obj, name, x, y)
            %SEEDDATA  What a new peak is guessed from: the part of the plot
            %   on screen (zoomed in on a shoulder, the peak goes there), and
            %   what the model does not yet explain, so a second Add peak
            %   finds the next bump instead of landing on the first.
            try
                comp = raman.model.get(string(name));
            catch
                return
            end
            if comp.Kind ~= "peak", return, end
            ax = obj.App.Ax.fit;
            if obj.isZoomed()
                k = x >= ax.XLim(1) & x <= ax.XLim(2);
                if nnz(k) >= 5, x = x(k); y = y(k); end
            end
            if obj.App.Model.nTerms > 0
                r = y - obj.App.Model.eval(obj.App.Model.start(), x);
                if any(isfinite(r)) && max(r) > 0, y = r; end
            end
        end

        function tf = isZoomed(obj)
            %ISZOOMED  Has the person zoomed or panned the fit plot away from
            %   where it was drawn?
            tf = false;
            ax = obj.App.Ax.fit; H = obj.HomeLim;
            if isempty(H) || ~isgraphics(ax), return, end
            tol = 1e-6 * max(1, abs(diff(H.x)));
            tf = any(abs(ax.XLim - H.x) > tol) || ...
                any(abs(ax.YLim - H.y) > 1e-6 * max(1, abs(diff(H.y))));
        end

        function tf = wantsResolution(obj, name)
            %WANTSRESOLUTION  Should adding NAME ask for the resolution first?
            %   Once a session, for a shape with a Gaussian width, when a
            %   person is at the window and none has been given.
            tf = false;
            if ~obj.App.Interactive || obj.AskedResolution || ...
                    isfinite(obj.App.resolution())
                return
            end
            try
                tf = any(string(raman.model.get(string(name)).paramNames) == "wG");
            catch
            end
        end

        function addSloppyGauss(obj)
            %ADDSLOPPYGAUSS  Ask how many broad Gaussians make the background,
            %   and where they sit, then add them (and an offset, if asked).
            s = obj.fitSpectrumNow();
            if isempty(s)
                uialert(obj.App.Fig, "Load and correct some data first.", "No data");
                return
            end
            [x, y] = obj.fitData(s);
            obj.askSloppyGauss(x, y, obj.App.Model, @done);

            function done(M, xc)
                obj.App.Model = obj.prepareModel(M, x, y);
                obj.App.FitResult = [];
                obj.App.refreshParamTable();
                obj.refreshFitPlot();
                obj.App.say("Added %d sloppy Gaussian(s) at %s cm⁻¹.", numel(xc), ...
                    strjoin(compose("%.0f", xc), ", "));
            end
        end

        function askSloppyGauss(obj, x, y, M0, onDone)
            %ASKSLOPPYGAUSS  The dialog behind a sloppy-Gaussian background:
            %   how many, where, how wide, how far each may move. The Gaussians
            %   (and an offset, if asked) are added to M0 and handed to
            %   onDone(M, centres). Used by the Fit stage and by the
            %   background window alike.
            span = max(x) - min(x);

            f = obj.App.own(raman.app.ui.window(Name="Sloppy Gaussian background", ...
                Position=RamanApp.fitToScreen([440 330]), WindowStyle="modal"));
            movegui(f, "center");
            g = uigridlayout(f, [3 1], RowSpacing=10, Padding=[14 12 14 12]);
            g.RowHeight = {'fit', '1x', 32};
            p = uipanel(g, Title="Gaussians", FontWeight="bold", BackgroundColor=[1 1 1]);
            d = uigridlayout(p, [5 3], RowSpacing=6, ColumnSpacing=8);
            d.RowHeight = repmat({26}, 1, 5); d.ColumnWidth = {'fit', '1x', 'fit'};
            uilabel(d, Text="Number");
            nF = uispinner(d, Value=2, Limits=[1 10], Step=1, ...
                ValueChangedFcn=@(~,~) spread());
            uilabel(d, Text="");
            uilabel(d, Text="Centres");
            cF = uieditfield(d, Value="", ...
                Tooltip="Where each Gaussian sits, separated by commas");
            uilabel(d, Text="cm⁻¹", FontColor=[0.35 0.35 0.4]);
            uilabel(d, Text="Width (FWHM)");
            wF = uieditfield(d, "numeric", Value=round(span/2), Limits=[eps Inf], ...
                Tooltip="Starting width of each Gaussian; the fit refines it");
            uilabel(d, Text="cm⁻¹", FontColor=[0.35 0.35 0.4]);
            uilabel(d, Text="Centres may move");
            mvF = uieditfield(d, "numeric", Value=round(span/4), Limits=[0 Inf], ...
                Tooltip="How far the fit may move each centre; 0 holds it fixed");
            uilabel(d, Text="± cm⁻¹", FontColor=[0.35 0.35 0.4]);
            offF = uicheckbox(d, Text="Add a constant offset too", ...
                Value=M0.nTerms == 0 || ~any(M0.kindMask("background")));
            offF.Layout.Column = [1 3];
            offF.Tooltip = "Each Gaussian has height ≥ 0, so the sum " + ...
                "can bend but never dips below the offset.";
            msg = uilabel(g, Text="", WordWrap="on", ...       % a complaint, when there is one
                VerticalAlignment="top", FontColor=[0.35 0.38 0.45]);
            b = uigridlayout(g, [1 2], Padding=[0 0 0 0], ColumnSpacing=8);
            uibutton(b, Text="Add", FontWeight="bold", ButtonPushedFcn=@(~,~) add());
            uibutton(b, Text="Cancel", ButtonPushedFcn=@(~,~) delete(f));
            spread();

            function spread()
                % Evenly over the fit range, a half-step in from each end.
                n = nF.Value;
                xc = min(x) + span * ((1:n) - 0.5) / n;
                cF.Value = strjoin(compose("%.0f", xc), ", ");
                wF.Value = round(span / n);
                mvF.Value = round(span / (2*n));
            end
            function add()
                xc = str2double(strsplit(strrep(cF.Value, ";", ","), ","));
                xc = xc(isfinite(xc));
                if isempty(xc)
                    msg.Text = "Give at least one centre, e.g. 650, 750.";
                    msg.FontColor = [0.75 0.25 0.15]; return
                end
                w = wF.Value; mv = mvF.Value;
                M = M0;
                if offF.Value
                    M = M.add("constant", P0=max(min(y), 0));
                end
                for c = xc
                    near = abs(x - c) <= w/2;
                    if ~any(near), near = true(size(x)); end
                    h = max(0.3 * (min(y(near)) - max(min(y), 0)), 0);
                    M = M.add("sloppyGauss", P0=[h c w], ...
                        Lower=[0 c - mv max(w/20, eps)], Upper=[Inf c + mv 4*span], ...
                        Fixed=[false mv == 0 false]);
                end
                delete(f);
                onDone(M, xc);
            end
        end

        function removeTerm(obj, label)
            %REMOVETERM  Drop a term: LABEL, or the one the parameter grid
            %   is pointing at.
            if obj.App.Model.nTerms == 0, return, end
            if nargin < 2, label = obj.selectedTerm(); end
            if strlength(label) == 0
                label = obj.App.Model.labels(end);
            end
            obj.App.Model = obj.App.Model.remove(label);
            obj.App.FitResult = [];
            obj.App.refreshParamTable();
            obj.refreshFitPlot();
            obj.App.say("Removed term '%s'.", label);
        end

        function label = selectedTerm(obj)
            label = "";
            name = obj.App.SelParam;
            if strlength(name) == 0, name = obj.App.selectedParamName(); end
            if strlength(name) == 0, return, end
            parts = split(name, ".");
            label = parts(1);
        end

        function clearModel(obj)
            %CLEARMODEL  Every term gone, and the fits made with them. The
            %   names given to the terms removed go too, so a new peak
            %   (labelled lorentzian1 again) does not inherit one; once peaks
            %   have been followed (stage 4) the names are theirs, and kept.
            %   Ctrl+Z brings the terms back, and once more, their names.
            app = obj.App;
            named = intersect(string(fieldnames(app.PeakNames))', app.Model.labels);
            if ~isempty(named) && isempty(app.Tracks)
                app.remember("peak names", @() app.PeakNames, @(S) obj.putPeakNames(S));
                app.PeakNames = rmfield(app.PeakNames, cellstr(named));
                app.IO.savePeakNames();
            end
            obj.App.Model = raman.fit.Model();
            obj.App.FitResult = [];
            obj.App.Fits = [];
            obj.SingleFits = containers.Map("KeyType", "char", "ValueType", "any");
            obj.App.refreshParamTable();
            obj.refreshFitPlot();
            obj.App.say("Model cleared.");
        end

        function putPeakNames(obj, S)
            %PUTPEAKNAMES  The terms' names as they were (Ctrl+Z after Clear model).
            obj.App.PeakNames = S;
            obj.App.IO.savePeakNames();
            obj.App.refreshParamTable();
        end

        function resetModelValues(obj)
            %RESETMODELVALUES  Undo a fit: put the start values back.
            if isempty(obj.App.ModelBefore)
                obj.App.say("Nothing to reset to: no fit has been run yet.");
                return
            end
            obj.App.Model = obj.App.ModelBefore;
            obj.App.FitResult = [];
            obj.App.refreshParamTable();
            obj.refreshFitPlot();
            obj.App.say("Parameters reset to the values before the last fit.");
        end

        % -----------------------------------------------------------------
        %  The parameter tables in a window of their own
        % -----------------------------------------------------------------
        function undockParams(obj)
            %UNDOCKPARAMS  Move both parameter tables into their own window,
            %   resizable and as tall as the screen; closing it (or Dock)
            %   puts them back. The tables themselves move, so there is only
            %   ever one copy and nothing to keep in step.
            if ~isempty(obj.ParamWin) && isvalid(obj.ParamWin)
                figure(obj.ParamWin); return
            end
            C = obj.App.Ctrl;
            % As tall as the two tables' rows (no empty window under them),
            % up to the screen; any spare height is shared by row count.
            np = max(size(C.paramTable.Data, 1), 3); nb = max(size(C.bgTable.Data, 1), 2);
            bgPx = round(28 + nb * 23.5 + 18);
            h = 8 + 28 + 4 + (28 + np * 23.5 + 16) + 4 + 26 + 4 + bgPx + 10;
            f = obj.App.own(raman.app.ui.window(Name="Fit parameters", ...
                Position=RamanApp.fitToScreen([900 round(h)])));
            movegui(f, "center");
            f.CloseRequestFcn = @(~,~) obj.dockParams();
            f.AutoResizeChildren = "on";
            g = uigridlayout(f, [4 1], RowSpacing=4, Padding=[10 8 10 10]);
            g.RowHeight = {28, '1x', 26, bgPx};
            % Sized here, not by raman.app.ui.TableFit (which would pin each
            % table's row and leave the rest of the window empty).
            setappdata(g, "UserSized", true);
            tc = [0.20 0.28 0.42];
            % fold, title, the three peak-fit buttons, Snapshots, Dock back
            hd = uigridlayout(g, [1 7], Padding=[0 0 0 0], ColumnSpacing=6);
            hd.ColumnWidth = {26, '1x', 'fit', 'fit', 'fit', 'fit', 'fit'};
            foldPk = uibutton(hd, Text="", Icon=raman.app.ui.Theme.icon("chevron-down", "tool"), ...
                Tooltip="Hide the peaks", ButtonPushedFcn=@(~,~) fold("peak"));
            uilabel(hd, Text="Peaks", FontWeight="bold", FontColor=tc);
            obj.peakFitButtons(hd);
            uibutton(hd, Text="Snapshots...", ButtonPushedFcn=@(~,~) obj.showSnapshots());
            uibutton(hd, Text="Dock back", FontWeight="bold", ...
                ButtonPushedFcn=@(~,~) obj.dockParams());
            obj.clearRemoveMenus();
            C.paramTable.Parent = g;
            C.paramTable.Layout.Row = 2; C.paramTable.Layout.Column = 1;
            bh = uigridlayout(g, [1 2], Padding=[0 0 0 0], ColumnSpacing=6);
            bh.Layout.Row = 3; bh.Layout.Column = 1; bh.ColumnWidth = {26, '1x'};
            foldBg = uibutton(bh, Text="", Icon=raman.app.ui.Theme.icon("chevron-down", "tool"), ...
                Tooltip="Hide the background", ButtonPushedFcn=@(~,~) fold("bg"));
            uilabel(bh, Text="Background and continuum", FontWeight="bold", FontColor=tc);
            C.bgTable.Parent = g;
            C.bgTable.Layout.Row = 4; C.bgTable.Layout.Column = 1;
            shown = struct('peak', true, 'bg', true);
            obj.attachRemoveMenus();
            % The columns share the window's whole width, however wide it is
            % made: the numbers get the room, the tick boxes stay narrow.
            for t = [C.paramTable C.bgTable]
                t.ColumnWidth = {'6x', '6x', '5x', '7x', 44, '6x', '6x', 84, '5x'};
            end
            obj.ParamWin = f;
            % In the panel, a note where the tables were.
            obj.ParamSplit.RowHeight = {17, 30};
            obj.App.Ctrl.undockedNote = uibutton(obj.ParamSplit, ...
                Text="Parameters are in their own window. Click to bring them back here", ...
                ButtonPushedFcn=@(~,~) obj.dockParams());
            obj.App.Ctrl.undockedNote.Layout.Row = 2;
            obj.App.Ctrl.undockedNote.Layout.Column = [1 2];
            obj.App.Ctrl.undockBtn.Enable = "off";
            obj.App.say("Parameter tables undocked");

            function fold(which)
                % Each table folds to its header on its own; what is still
                % shown takes the room.
                shown.(which) = ~shown.(which);
                pk = 0; if shown.peak, pk = '1x'; end
                bg = 0;
                if shown.bg
                    bg = bgPx; if ~shown.peak, bg = '1x'; end
                end
                g.RowHeight = {28, pk, 26, bg};
                C.paramTable.Visible = shown.peak; C.bgTable.Visible = shown.bg;
                % The window follows: as tall as what is shown, its top kept.
                nP = max(size(C.paramTable.Data, 1), 3); nB = max(size(C.bgTable.Data, 1), 2);
                want = 8 + 28 + 4 + shown.peak * (28 + nP * 23.5 + 16) + 4 + 26 + 4 + ...
                    shown.bg * (28 + nB * 23.5 + 18) + 10;
                scr = get(groot, "ScreenSize");
                want = round(min(want, scr(4) - 80));
                p = f.Position; top = p(2) + p(4);
                f.Position = [p(1) top - want p(3) want];
                set(foldPk, Icon=raman.app.ui.Theme.icon( ...
                    ifelse(shown.peak, "chevron-down", "chevron-right"), "tool"), ...
                    Tooltip=ifelse(shown.peak, "Hide the peaks", "Show the peaks"));
                set(foldBg, Icon=raman.app.ui.Theme.icon( ...
                    ifelse(shown.bg, "chevron-down", "chevron-right"), "tool"), ...
                    Tooltip=ifelse(shown.bg, "Hide the background", "Show the background"));
            end
        end

        function attachRemoveMenus(obj)
            %ATTACHREMOVEMENUS  Right-click a row of either parameter grid:
            %   Remove that term. Made again whenever the grids move window
            %   (undock, dock), since a menu belongs to one window.
            C = obj.App.Ctrl;
            grids = {"peak", "paramTable"; "bg", "bgTable"};
            for i = 1:2
                if ~isfield(C, grids{i, 2}) || ~isgraphics(C.(grids{i, 2})), continue, end
                t = C.(grids{i, 2});
                old = t.ContextMenu; t.ContextMenu = [];
                if ~isempty(old) && isvalid(old), delete(old); end
                cm = uicontextmenu(ancestor(t, "figure"));
                m = uimenu(cm, Text="Remove term", MenuSelectedFcn=@(~,~) obj.removeMenuTerm());
                kind = grids{i, 1};
                cm.ContextMenuOpeningFcn = @(~, ev) obj.onParamMenu(ev, kind, m);
                t.ContextMenu = cm;
            end
        end

        function onParamMenu(obj, ev, kind, m)
            %ONPARAMMENU  Name the term under the pointer in the menu.
            obj.MenuTerm = "";
            r = [];
            try, r = ev.InteractionInformation.Row; catch, end
            idx = obj.App.ParamRows.(kind);
            if isempty(r) || r < 1 || r > numel(idx)
                m.Text = "Remove term (right-click its row)"; m.Enable = "off";
                return
            end
            names = obj.App.Model.paramNames;
            lab = extractBefore(names(idx(r)) + ".", ".");
            obj.MenuTerm = lab;
            m.Enable = "on";
            m.Text = "Remove " + obj.App.peakName(lab);
        end

        function removeMenuTerm(obj)
            if strlength(obj.MenuTerm) == 0, return, end
            obj.removeTerm(obj.MenuTerm);
            obj.MenuTerm = "";
        end

        function dockParams(obj)
            %DOCKPARAMS  The tables back into the Fit panel.
            C = obj.App.Ctrl;
            if isfield(C, "undockedNote") && isvalid(C.undockedNote), delete(C.undockedNote); end
            obj.clearRemoveMenus();
            C.paramTable.Parent = obj.ParamSplit;
            C.paramTable.Layout.Row = 2; C.paramTable.Layout.Column = 1;
            C.bgTable.Parent = obj.ParamSplit;
            C.bgTable.Layout.Row = 2; C.bgTable.Layout.Column = 2;
            C.paramTable.Visible = "on"; C.bgTable.Visible = "on";   % unfolded, if folded there
            obj.fitGridWidths();
            obj.ParamSplit.RowHeight = {17, '1x'};
            if ~isempty(obj.ParamWin) && isvalid(obj.ParamWin), delete(obj.ParamWin); end
            obj.ParamWin = [];
            obj.App.Ctrl.undockBtn.Enable = "on";
            obj.attachRemoveMenus();
        end

        function clearRemoveMenus(obj)
            %CLEARREMOVEMENUS  Before a grid moves window: its menu stays behind.
            C = obj.App.Ctrl;
            for nm = ["paramTable" "bgTable"]
                if ~isfield(C, nm) || ~isgraphics(C.(nm)), continue, end
                old = C.(nm).ContextMenu; C.(nm).ContextMenu = [];
                if ~isempty(old) && isvalid(old), delete(old); end
            end
        end

        % -----------------------------------------------------------------
        %  Snapshots: saved versions of the fit, to restore and compare
        % -----------------------------------------------------------------
        function showSnapshots(obj)
            if ~isempty(obj.SnapWin) && isvalid(obj.SnapWin) && isvalid(obj.SnapWin.Fig)
                figure(obj.SnapWin.Fig); return
            end
            obj.SnapWin = raman.app.ui.SnapshotWindow(obj.App, obj);
        end

        % -----------------------------------------------------------------
        %  The fit tree: the final fit, and each snapshot as a branch
        % -----------------------------------------------------------------
        function showFitTree(obj)
            if ~isempty(obj.TreeWin) && isvalid(obj.TreeWin) && isgraphics(obj.TreeWin.Fig)
                figure(obj.TreeWin.Fig); return
            end
            obj.TreeWin = raman.app.ui.FitTree(obj.App, obj);
        end

        function f = branchFolder(obj, name, opts)
            %BRANCHFOLDER  Where a branch keeps its files: "" is the root,
            %   the final fit's own folder; a branch is a child of it.
            arguments
                obj
                name (1,1) string = ""
                opts.Create (1,1) logical = true
            end
            f = "";
            if isempty(obj.App.Project), return, end
            root = string(obj.App.Project.folder("fit.final", Create=opts.Create));
            if strlength(name) == 0, f = root; return, end
            safe = regexprep(name, '[\\/:*?"<>|]', "_");
            f = fullfile(root, "branches", safe);
            if opts.Create && ~isfolder(f), mkdir(f); end
        end

        function i = branchIndex(obj, name)
            i = [];
            if isempty(obj.Branches), return, end
            i = find(string({obj.Branches.Name}) == string(name), 1);
        end

        function B = fitBranch(obj, name)
            %FITBRANCH  Fit snapshot NAME over the spectra of the final fit,
            %   each seeded from the one before, and keep it as a branch: its
            %   own series, peak tracks, choice of components and physics.
            k = find(string({obj.Snapshots.Name}) == string(name), 1);
            if isempty(k)
                error("raman:app:noSnapshot", "There is no snapshot called '%s'.", name);
            end
            S = obj.Snapshots(k);
            W = obj.sourceSet();
            if isempty(W) || W.nSpectra == 0
                error("raman:app:noData", "Load the spectra first.");
            end
            % The same spectra as the final fit, in the series' order.
            idx = 1:W.nSpectra;
            F0 = obj.App.FinalFits;
            if ~isempty(F0) && numel(F0.OK) == W.nSpectra && any(F0.OK)
                idx = find(F0.OK);
            end
            vars = string(W.meta.Properties.VariableNames);
            for v = ["Temperature" "Pressure" "Field" "Time"]
                if ismember(v, vars)
                    [~, o] = sort(W.meta.(v)(idx)); idx = idx(o); break
                end
            end
            [dlg, mon] = obj.startProgress("Fitting the branch '" + S.Name + "'", S.Name);
            cleanup = onCleanup(@() obj.endProgress(dlg));
            obj.Prog.batchT0 = tic;
            prep = [];
            if obj.boundsMode() == "data", prep = @(M, x, y) obj.prepareModel(M, x, y); end
            F = raman.fit.fitSet(W, S.Model, ...
                Range      = S.Range, ...
                Weights    = S.Weights, ...
                Solver     = string(obj.App.Ctrl.fitSolver.Value), ...
                MultiStart = obj.App.Ctrl.fitStarts.Value, ...
                Background = S.Bg, ...
                Order      = idx, ...
                Seed       = "previous", ...
                Monitor    = mon, Prepare = prep, ...
                Progress   = @(kk, tot, nm) obj.batchProgress(dlg, kk, tot, nm), ...
                Verbose    = false);
            clear cleanup
            K = raman.peaks.track(F);
            B = struct('Name', S.Name, 'When', datetime("now"), 'Model', S.Model, ...
                'Range', S.Range, 'Bg', S.Bg, 'Weights', S.Weights, 'Series', F, ...
                'Tracks', K, 'Use', reshape(K.terms, 1, []), 'Physics', []);
            i = obj.branchIndex(S.Name);
            if isempty(i), obj.Branches(end+1) = B; else, obj.Branches(i) = B; end
            obj.saveBranch(S.Name);
            obj.App.say("Branch '%s': %d of %d spectra fitted.", S.Name, F.nFitted, numel(idx));
        end

        function saveBranch(obj, name)
            %SAVEBRANCH  A branch into its folder: branch.mat (to reopen),
            %   its peaks as CSV, and settings.json saying how it was made
            %   and which components it uses. "" saves the root's choice.
            f = obj.branchFolder(name);
            if strlength(f) == 0, return, end
            if strlength(name) == 0
                C = obj.RootChoice; %#ok<NASGU>
                save(fullfile(f, "tree_choice.mat"), "C");
                return
            end
            i = obj.branchIndex(name);
            if isempty(i), return, end
            B = obj.Branches(i);
            Branch = rmfield(B, "Tracks"); %#ok<NASGU>
            save(fullfile(f, "branch.mat"), "Branch", "-v7");
            try
                K = B.Tracks; K.Names = obj.App.PeakNames;
                K.write(f, Prefix="branch", Flags=false);
                old = fullfile(f, "branch_tracks.csv");
                if isfile(old), movefile(old, fullfile(f, "branch_peaks.csv"), "f"); end
            catch
            end
            s = struct('Snapshot', B.Name, 'Terms', strjoin(B.Model.labels, ", "), ...
                'Use', strjoin(B.Use, ", "), 'Range', B.Range, 'Background', B.Bg, ...
                'Weights', B.Weights, 'nFitted', B.Series.nFitted, ...
                'nSpectra', numel(B.Series.Order), ...
                'Saved', string(datetime("now", Format="yyyy-MM-dd HH:mm")));
            fid = fopen(fullfile(f, "settings.json"), "w");
            if fid > 0
                fprintf(fid, "%s", jsonencode(s, PrettyPrint=true)); fclose(fid);
            end
        end

        function loadBranches(obj)
            %LOADBRANCHES  The branches saved in the project, read back.
            if ~isempty(obj.Branches) || isempty(obj.App.Project), return, end
            root = obj.branchFolder("", Create=false);
            if strlength(root) == 0, return, end
            c = fullfile(root, "tree_choice.mat");
            if isfile(c)
                try, d = load(c, "C"); obj.RootChoice = d.C; catch, end
            end
            d = dir(fullfile(root, "branches", "*", "branch.mat"));
            for k = 1:numel(d)
                try
                    s = load(fullfile(d(k).folder, d(k).name), "Branch");
                    B = s.Branch;
                    B.Tracks = raman.peaks.track(B.Series);
                    B = orderfields(B, fieldnames(obj.Branches));
                    obj.Branches(end+1) = B;
                catch
                end
            end
        end

        function [T, curves] = branchPhysics(obj, K, terms, quantity, model)
            %BRANCHPHYSICS  The anharmonic fit of each chosen component of
            %   one branch: a row of constants per component, and the points
            %   and curve to draw.
            T = table(); curves = struct('term', {}, 'x', {}, 'y', {}, 'e', {}, ...
                'xf', {}, 'yf', {}, 'ok', {}, 'msg', {});
            rows = {};
            for t = reshape(string(terms), 1, [])
                c = struct('term', t, 'x', [], 'y', [], 'e', [], 'xf', [], 'yf', [], ...
                    'ok', false, 'msg', "");
                try
                    [c.x, c.y, c.e] = K.curve(t, quantity);
                    [R, p] = raman.physics.anharmonic(K, t, quantity, Model=model);
                    xf = linspace(min(c.x), max(c.x), 200)';
                    c.xf = xf; c.yf = R.eval(xf); c.ok = true;
                    r = struct('Peak', t, 'Name', obj.App.peakName(t), 'Quantity', ...
                        string(quantity), 'Model', string(model));
                    for fn = string(fieldnames(p))'
                        if fn == "Range", continue, end
                        v = p.(fn); if isnumeric(v) && isscalar(v), r.(fn) = v; end
                    end
                    rows{end+1} = r; %#ok<AGROW>
                catch ME
                    c.msg = string(ME.message);
                end
                curves(end+1) = c; %#ok<AGROW>
            end
            if ~isempty(rows)
                % Components may differ in fields (a failed one has none):
                % one table with the union of the columns.
                names = cellfun(@(r) string(fieldnames(r)), rows, UniformOutput=false);
                names = unique(vertcat(names{:}), "stable");
                for i = 1:numel(rows)
                    for fn = names'
                        if ~isfield(rows{i}, fn), rows{i}.(fn) = NaN; end
                    end
                    rows{i} = orderfields(rows{i}, cellstr(names));
                end
                T = struct2table(vertcat(rows{:}));
            end
        end

        function f = savePhysics(obj, name, T, ax, settings)
            %SAVEPHYSICS  A branch's physics into <its folder>/physics:
            %   the constants (CSV), the figure (PNG) and the settings.
            f = obj.branchFolder(name);
            if strlength(f) == 0, return, end
            f = fullfile(f, "physics");
            if ~isfolder(f), mkdir(f); end
            if ~isempty(T), writetable(T, fullfile(f, "anharmonic.csv")); end
            try, exportgraphics(ax, fullfile(f, "anharmonic.png"), Resolution=200); catch, end
            fid = fopen(fullfile(f, "settings.json"), "w");
            if fid > 0
                fprintf(fid, "%s", jsonencode(settings, PrettyPrint=true)); fclose(fid);
            end
        end

        function k = captureSnapshot(obj, name)
            %CAPTURESNAPSHOT  Keep the fit as it stands under NAME: peak
            %   shapes, values, bounds and fixes, names, background, range,
            %   weights, and the fit result if this spectrum has one.
            arguments, obj, name (1,1) string = "", end
            if obj.App.Model.nTerms == 0
                error("raman:app:emptyModel", "The model is empty; there is nothing to keep.");
            end
            if strlength(name) == 0, name = "Snapshot " + (numel(obj.Snapshots) + 1); end
            s = obj.fitSpectrumNow();
            spec = ""; if ~isempty(s), spec = string(s.name); end
            R = [];
            if ~isempty(obj.App.FitResult) && ~isempty(s) && obj.sameSpectrum(obj.App.FitResult, s)
                R = obj.App.FitResult;
            end
            obj.Snapshots(end+1) = struct('Name', name, 'When', datetime("now"), ...
                'Spectrum', spec, 'Model', obj.App.Model, 'PeakNames', obj.App.PeakNames, ...
                'Range', obj.fitRange(), 'Bg', obj.backgroundRule(), ...
                'Weights', string(obj.App.Ctrl.fitWeights.Value), 'Result', R);
            k = numel(obj.Snapshots);
            obj.App.IO.saveSnapshots();
            obj.App.say("Snapshot '%s' saved: %d terms, %d parameters.", name, ...
                obj.App.Model.nTerms, obj.App.Model.nParams);
        end

        function restoreSnapshot(obj, k)
            %RESTORESNAPSHOT  Put snapshot K back: model, names, range and
            %   settings. What was there before can be had back with Undo.
            S = obj.Snapshots(k);
            obj.App.ModelBefore = obj.App.Model;
            obj.App.Model = S.Model;
            for f = string(fieldnames(S.PeakNames))'
                obj.App.PeakNames.(f) = S.PeakNames.(f);
            end
            if all(isfinite(S.Range))
                obj.App.Ctrl.fitLo.Value = S.Range(1); obj.App.Ctrl.fitHi.Value = S.Range(2);
            end
            if isfield(obj.App.Ctrl, "fitBgRule") && any(strcmp(obj.App.Ctrl.fitBgRule.ItemsData, S.Bg))
                obj.App.Ctrl.fitBgRule.Value = char(S.Bg);
            end
            if any(strcmp(obj.App.Ctrl.fitWeights.Items, S.Weights))
                obj.App.Ctrl.fitWeights.Value = char(S.Weights);
            end
            s = obj.fitSpectrumNow();
            obj.App.FitResult = [];
            if ~isempty(S.Result) && ~isempty(s) && obj.sameSpectrum(S.Result, s)
                obj.App.FitResult = S.Result;
            end
            obj.App.refreshParamTable();
            obj.refreshFitPlot();
            obj.App.say("Snapshot '%s' restored. Undo in the Snapshots window " + ...
                "goes back to what was there.", S.Name);
        end

        function T = snapshotStats(obj, ks)
            %SNAPSHOTSTATS  How well each snapshot fits the spectrum on screen,
            %   measured the same way for all: R^2, RMSE and AIC over its own
            %   fit range, with its own free parameters counted.
            s = obj.fitSpectrumNow();
            n = numel(ks);
            names = strings(n, 1); R2 = nan(n, 1); RMSE = R2; AIC = R2; nFree = R2;
            for i = 1:n
                S = obj.Snapshots(ks(i));
                names(i) = S.Name;
                if isempty(s), continue, end
                k = s.x >= S.Range(1) & s.x <= S.Range(2) & isfinite(s.y);
                if nnz(k) < 3, continue, end
                x = s.x(k); y = s.y(k);
                yf = S.Model.eval(S.Model.start(), x);
                sse = sum((y - yf).^2); m = numel(y);
                nFree(i) = nnz(~S.Model.fixed());
                R2(i) = 1 - sse / sum((y - mean(y)).^2);
                RMSE(i) = sqrt(sse / m);
                % AIC from the weighted residuals, with the snapshot's own
                % weighting, as raman.fit.fitSpectrum computes it.
                wv = ones(size(y));
                if isfield(S, "Weights") && ~isempty(S.Weights)
                    switch lower(string(S.Weights))
                        case "poisson", wv = 1 ./ sqrt(max(y, 1));
                        case "inverse", wv = 1 ./ max(abs(y), eps);
                    end
                end
                wsse = sum((wv .* (y - yf)).^2);
                AIC(i) = m * log(wsse / m) + 2 * nFree(i);
            end
            T = table(names, R2, RMSE, AIC, nFree, ...
                VariableNames=["Snapshot" "R2" "RMSE" "AIC" "FreeParams"]);
        end

        function doAutoModel(obj)
            %DOAUTOMODEL  Ask what to look for, then build a model from the data.
            s = obj.fitSpectrumNow();
            if isempty(s)
                uialert(obj.App.Fig, "Load and correct some data first.", "No data");
                return
            end
            L = raman.model.library(AsTable=true);
            peaks = cellstr(L.Name(L.Kind == "peak"));
            bgs = ["(none)"; L.Name(L.Kind ~= "peak")];
            a = obj.AutoOpts;

            f = obj.App.own(raman.app.ui.window(Name="Auto-model", ...
                Position=RamanApp.fitToScreen([480 600]), WindowStyle="normal"));
            movegui(f, "center");
            f.CloseRequestFcn = @(~,~) closeIt();
            th = raman.app.ui.Theme.colors();
            g = uigridlayout(f, [4 1], RowSpacing=8, Padding=[10 10 10 10], ...
                BackgroundColor=th.Workspace);
            g.RowHeight = {150, 112, '1x', 34};

            % ---- what counts as a peak ----
            p1 = raman.app.ui.Card(g, "Detection", Fold="none", Undock=false).Body;
            d = uigridlayout(p1, [3 3], RowSpacing=6, ColumnSpacing=8);
            d.RowHeight = {26, 26, 26};
            d.ColumnWidth = {'fit', 90, '1x'};
            uilabel(d, Text="Threshold");
            sigF = uispinner(d, Value=a.Sigma, Limits=[0.5 100], Step=0.5, ...
                ValueDisplayFormat="%.1f", ...
                Tooltip="A peak must stand this many times the noise above " + ...
                        "the valleys either side of it",  ...
                ValueChangedFcn=@(~,~) preview());
            uilabel(d, Text="× noise σ", FontColor=[0.35 0.35 0.4]);
            shF = uicheckbox(d, Text="Include shoulders", Value=a.Shoulders, ...
                Tooltip="Overlapping peaks that make no maximum of their own, " + ...
                        "found where the curvature dips", ...
                ValueChangedFcn=@(~,~) preview());
            shF.Layout.Column = [1 3];
            limF = uicheckbox(d, Text="Keep only the strongest", ...
                Value=isfinite(a.MaxPeaks), ValueChangedFcn=@(~,~) preview());
            nF = uispinner(d, Value=min(max(a.MaxPeaks, 1), 30), ...
                Limits=[1 30], Step=1, Enable=matlab.lang.OnOffSwitchState(isfinite(a.MaxPeaks)), ...
                ValueChangedFcn=@(~,~) preview());
            uilabel(d, Text="peaks", FontColor=[0.35 0.35 0.4]);

            % ---- what to build ----
            p2 = raman.app.ui.Card(g, "Model", Fold="none", Undock=false).Body;
            m = uigridlayout(p2, [2 2], RowSpacing=6, ColumnSpacing=8);
            m.RowHeight = {26, 26}; m.ColumnWidth = {'fit', '1x'};
            uilabel(m, Text="Peak shape");
            shapeF = uidropdown(m, Items=peaks, Value=pickOr(a.Shape, peaks));
            uilabel(m, Text="Background");
            bgF = uidropdown(m, Items=cellstr(bgs), Value=pickOr(a.Background, cellstr(bgs)));

            % ---- what these settings find, live ----
            fc = raman.app.ui.Card(g, "Found", Fold="none", Undock=false);
            found = raman.app.ui.InfoPanel(uigridlayout(fc.Body, [1 1], Padding=[0 0 0 0]));

            b = uigridlayout(g, [1 3], Padding=[0 0 0 0], ColumnSpacing=8, ...
                BackgroundColor=th.Workspace);
            b.ColumnWidth = {'1x', 110, 90};
            uilabel(b, Text="");
            uibutton(b, Text="Build", FontWeight="bold", BackgroundColor=th.Accent, ...
                FontColor=[1 1 1], Icon=raman.app.ui.Theme.icon("run", "on"), ...
                Tooltip="Replace the model with these peaks on this background", ...
                ButtonPushedFcn=@(~,~) build());
            uibutton(b, Text="Cancel", ButtonPushedFcn=@(~,~) closeIt());
            raman.app.ui.Theme.apply(f);
            preview();

            function o = current()
                o = struct('Sigma', sigF.Value, 'Shoulders', shF.Value, ...
                    'MaxPeaks', Inf, 'Shape', string(shapeF.Value), ...
                    'Background', string(bgF.Value));
                if limF.Value, o.MaxPeaks = nF.Value; end
            end
            function preview()
                nF.Enable = matlab.lang.OnOffSwitchState(limF.Value);
                o = current();
                [x, y] = obj.fitData(s);
                T = raman.fit.detectPeaks(x, y, Sigma=o.Sigma, ...
                    Shoulders=o.Shoulders, MaxPeaks=o.MaxPeaks);
                u = T.Properties.UserData;
                I = @raman.app.ui.InfoPanel.item;
                n = height(T); nsh = 0;
                if n > 0, nsh = nnz(T.Kind == "shoulder"); end
                kind = "good"; if n == 0, kind = "bad"; end
                head = [I("Noise σ", sprintf("%.3g", u.Sigma), "muted", ...
                        "Estimated from the point-to-point scatter") ...
                    I("Peaks", string(n - nsh), kind, ...
                        sprintf("Standing %.1f σ above the valleys either side", o.Sigma)) ...
                    I("Shoulders", string(nsh), ifelse(nsh > 0, "warn", "muted"))];
                S = raman.app.ui.InfoPanel.section("Detected", head);
                if n == 0
                    S(2) = raman.app.ui.InfoPanel.section("Positions", [], ...
                        Note=sprintf("Nothing above %.1f σ; lower the threshold", o.Sigma));
                else
                    its = I("", "", "");
                    its(1) = [];
                    for i = 1:n
                        sh = T.Kind(i) == "shoulder";
                        its(end+1) = I(ifelse(sh, "Shoulder", "Peak " + i), ...
                            sprintf("%.1f", T.Position(i)), ifelse(sh, "warn", "accent"), ...
                            "cm⁻¹"); %#ok<AGROW>
                    end
                    S(2) = raman.app.ui.InfoPanel.section("Positions (cm⁻¹)", its, Cols=4);
                end
                found.update(S);
                obj.markCandidates(T);
            end
            function build()
                o = current();
                obj.AutoOpts = o;
                obj.markCandidates([]);
                delete(f);
                obj.applyAutoModel(o);
            end
            function closeIt()
                obj.AutoOpts = current();
                obj.markCandidates([]);
                delete(f);
            end
            function v = pickOr(want, items)
                % The remembered choice, or the first one if it has gone.
                if ismember(char(want), items), v = char(want); else, v = items{1}; end
            end
        end

        function markCandidates(obj, T)
            %MARKCANDIDATES  Show on the fit plot what Auto-model would use.
            ax = obj.App.Ax.fit;
            delete(findobj(ax, "Tag", "autoCandidate"));
            if isempty(T) || height(T) == 0, return, end
            hold(ax, "on");
            for i = 1:height(T)
                c = [0.10 0.45 0.20];
                if T.Kind(i) == "shoulder", c = [0.80 0.45 0.05]; end
                h = xline(ax, T.Position(i), "--", sprintf("%.1f", T.Position(i)), ...
                    Color=c, LineWidth=1.2, Tag="autoCandidate", ...
                    LabelOrientation="horizontal", LabelVerticalAlignment="top");
                h.HitTest = "off";
            end
            hold(ax, "off");
        end

        function applyAutoModel(obj, o)
            %APPLYAUTOMODEL  Build the model Auto-model's settings describe.
            %   O has Sigma, Shoulders, MaxPeaks, Shape and Background.
            s = obj.fitSpectrumNow();
            if isempty(s), return, end
            bg = string(o.Background);
            if bg == "(none)", bg = ""; end
            try
                [M, seeds] = raman.fit.autoModel(s, Range=obj.fitRange(), ...
                    Peaks=o.MaxPeaks, Sigma=o.Sigma, Shoulders=o.Shoulders, ...
                    Shape=string(o.Shape), Background=bg);
            catch ME
                uialert(obj.App.Fig, ME.message, "Auto-model failed");
                return
            end
            M = obj.finishNewTerms(M, string.empty(1,0));
            obj.App.Model = M;
            obj.App.ModelBefore = M;
            obj.App.FitResult = [];
            obj.App.refreshParamTable();
            obj.refreshFitPlot();
            if isempty(seeds)
                obj.App.say("Auto-model: nothing stood %.1f sigma above the " + ...
                    "noise, so only a background was built.", o.Sigma);
            else
                obj.App.say("Auto-model: %d peaks at %s cm^-1 (%.1f sigma). " + ...
                    "Check them before fitting.", height(seeds), ...
                    strjoin(compose("%.1f", seeds.Position'), ", "), o.Sigma);
            end
        end

        function seedFromData(obj)
            %SEEDFROMDATA  Re-seed every term from its component's own Guess.
            s = obj.fitSpectrumNow();
            if isempty(s) || obj.App.Model.nTerms == 0, return, end
            [x, y] = obj.fitData(s);
            obj.App.ModelBefore = obj.App.Model;
            M = obj.App.Model.autoSeed(x, y);
            % Seeded widths are guesses, so a Voigt goes back to the
            % resolution; and the bounds follow the data.
            obj.App.Model = obj.finishNewTerms(M, string.empty(1,0));
            obj.App.FitResult = [];
            obj.App.refreshParamTable();
            obj.refreshFitPlot();
            obj.App.say("Re-seeded from the data.");
        end

        function [x, y] = fitData(obj, s)
            if nargin < 2, s = obj.fitSpectrumNow(); end
            r = obj.fitRange();
            k = s.x >= r(1) & s.x <= r(2) & isfinite(s.y);
            if nnz(k) < 3, k = isfinite(s.y); end
            x = s.x(k); y = s.y(k);
        end

        % -----------------------------------------------------------------

        function doFit(obj)
            %DOFIT  Fit the model to the spectrum on screen.
            s = obj.fitSpectrumNow();
            if isempty(s)
                uialert(obj.App.Fig, "Load and correct some data first (stages 1-2).", ...
                    "No data");
                return
            end
            if obj.App.Model.nTerms == 0
                uialert(obj.App.Fig, "The model is empty. Add a component, or press " + ...
                    "Auto-model to have one built from the data.", "No model");
                return
            end
            obj.App.ModelBefore = obj.App.Model;
            [dlg, mon] = obj.startProgress("Fitting", s.name);
            cleanup = onCleanup(@() obj.endProgress(dlg));
            try
                [x, y] = obj.fitData(s);
                M0 = obj.prepareModel(obj.App.Model, x, y);
                obj.Prog.stage = "fitting";
                R = raman.fit.fitSpectrum(s, M0, ...
                    Range      = obj.fitRange(), ...
                    Weights    = string(obj.App.Ctrl.fitWeights.Value), ...
                    Solver     = string(obj.App.Ctrl.fitSolver.Value), ...
                    MultiStart = obj.App.Ctrl.fitStarts.Value, ...
                    Background = obj.backgroundRule(), ...
                    Monitor    = mon);
                obj.Prog.stage = "refining";
                M = R.Model;
                [R, M, refineNote] = obj.refineFit(s, R, M, mon);
            catch ME
                clear cleanup
                if obj.isStop(ME)
                    % An emergency stop: nothing from this run is kept.
                    obj.App.Model = obj.App.ModelBefore;
                    obj.App.refreshParamTable();
                    obj.refreshFitPlot();
                    obj.App.say("Fit stopped after %.1f s. Nothing was changed: the " + ...
                        "parameters are as they were.", mon.elapsed());
                else
                    uialert(obj.App.Fig, ME.message, "Fit failed");
                end
                return
            end
            obj.LastFitSeconds = mon.elapsed();
            clear cleanup
            R.Model = M;
            obj.adoptFit(R);                    % the solution becomes the next seed, unless told otherwise
            obj.SingleFits(char(obj.specKey(s.name, s.meta))) = R;   % and this spectrum keeps its own
            % A spectrum refitted on its own after Fit all: the batch now
            % holds this, its latest fit, too, so the batch, the plot and
            % the final set never disagree about what this spectrum's fit is.
            B = obj.App.Fits;
            k = obj.fitIndex();
            if ~isempty(B) && k <= B.nSpectra && ...
                    (isempty(B.Results{k}) || obj.sameSpectrum(B.Results{k}, s))
                B.Results{k} = R; B.OK(k) = true; B.Errors(k) = "";
                obj.App.Fits = B;
            end
            obj.RefineNote = refineNote;
            obj.showAllComponents();
            obj.App.refreshParamTable();
            obj.refreshFitPlot();
            obj.updateFitSummary(R);
            obj.sayFitOutcome(R);
            % Keep the fitted model with the project, so closing the window
            % does not lose the peaks and the values they were fitted to.
            if obj.App.AutoSave, obj.App.IO.saveModelToProject(); end
        end

        function peakFitButtons(obj, parent)
            %PEAKFITBUTTONS  "Fit this peak" and "Each peak", for a heading row.
            uibutton(parent, Text="Fit this peak", ...
                Tooltip="Fit only the selected peak, over its own stretch of " + ...
                        "the spectrum (about 3 FWHM either side), with every " + ...
                        "other peak and the background held as they are. The " + ...
                        "result becomes its start values for Fit spectrum.", ...
                ButtonPushedFcn=@(~,~) obj.fitPeaksAlone("selected"));
            uibutton(parent, Text="Each peak", ...
                Tooltip="Fit every peak on its own in turn, strongest first, " + ...
                        "each with the others held: a good start for the " + ...
                        "full fit. Nothing else changes.", ...
                ButtonPushedFcn=@(~,~) obj.fitPeaksAlone("each"));
            uibutton(parent, Text="Sliding fit", ...
                Tooltip="Fit the spectrum on screen in a window growing from " + ...
                        "left to right: the first peak, then each next peak the " + ...
                        "window reaches (or every Sliding step, Fit options), " + ...
                        "each fit starting from the last, then Fit spectrum " + ...
                        "over the whole range. Not for the batch.", ...
                ButtonPushedFcn=@(~,~) obj.fitSliding());
        end

        function fitPeaksAlone(obj, which)
            %FITPEAKSALONE  Fit one peak by itself, or each in turn, as a start
            %   for the full fit.
            %
            %   The peak is fitted over its own stretch of the spectrum: its
            %   centre +/- 3 FWHM, inside the fit range, with every other
            %   term (the other peaks and the background) held at its present
            %   values, so it is fitted to what they leave of the data. Its
            %   fitted values are written in as start values; nothing else in
            %   the model changes. "each" does every peak in turn, strongest
            %   first, so a big peak's tails are in place before a small peak
            %   beside it is fitted. Stop keeps nothing from the run.
            arguments
                obj
                which (1,1) string {mustBeMember(which, ["selected" "each"])} = "selected"
            end
            app = obj.App;
            s = obj.fitSpectrumNow();
            if isempty(s)
                uialert(app.Fig, "Load and correct some data first (stages 1-2).", "No data");
                return
            end
            M = app.Model;
            peaks = find(M.kindMask("peak"));
            if isempty(peaks)
                uialert(app.Fig, "The model has no peaks to fit. Add one first.", "No peaks");
                return
            end
            if which == "selected"
                t = app.selectedTermIndex();
                if ~ismember(t, peaks)
                    uialert(app.Fig, "Select the peak first: click one of its rows in " + ...
                        "the Peaks table. (Each peak fits them all, one at a time.)", ...
                        "Which peak?");
                    return
                end
                order = t;
            else
                h = arrayfun(@(k) heightOf(M, k), peaks);
                [~, i] = sort(h, "descend");
                order = peaks(i);
            end

            [x, y] = obj.fitData(s);
            rng = obj.fitRange();
            if ~all(isfinite(rng)), rng = [min(x) max(x)]; end
            app.ModelBefore = M;
            [dlg, mon] = obj.startProgress("Fitting", "peaks one at a time");
            cleanup = onCleanup(@() obj.endProgress(dlg));
            done = strings(1,0);
            try
                for n = 1:numel(order)
                    t = order(n);
                    obj.Prog.k = n; obj.Prog.n = numel(order) * (numel(order) > 1);
                    obj.Prog.what = M.labels(t) + " on its own";
                    obj.Prog.stage = "fitting";
                    if isempty(obj.Prog.batchT0), obj.Prog.batchT0 = tic; end
                    T = M.Terms(t);
                    free = ~T.Fixed & strlength(T.Tie) == 0;
                    if ~any(free), continue, end
                    % Its own stretch of the spectrum.
                    [xp, fw] = raman.fit.termShape(T.Comp, T.P0);
                    if ~(fw > 0), fw = diff(rng) / 20; end
                    lo = max(rng(1), xp - 3*fw); hi = min(rng(2), xp + 3*fw);
                    if nnz(x >= lo & x <= hi) < nnz(free) + 3
                        lo = rng(1); hi = rng(2);
                    end
                    % Everything else held where it is.
                    Ml = obj.prepareModel(M, x, y, M.labels(t));
                    for k = 1:Ml.nTerms
                        if k == t, continue, end
                        Ml.Terms(k).Fixed(:) = true;
                        Ml.Terms(k).Tie(:) = "";
                    end
                    R = raman.fit.fitSpectrum(s, Ml, Range=[lo hi], ...
                        Weights = string(app.Ctrl.fitWeights.Value), ...
                        Solver  = string(app.Ctrl.fitSolver.Value), ...
                        Monitor = mon);
                    i0 = sum(arrayfun(@(k) numel(M.Terms(k).P0), 1:t-1));
                    p = reshape(R.P(i0 + (1:numel(T.P0))), 1, []);
                    Tn = Ml.Terms(t);                 % with the bounds it was fitted in
                    Tn.P0 = min(max(p, Tn.Lower), Tn.Upper);
                    M.Terms(t) = Tn;
                    done(end+1) = sprintf("%s over %.4g-%.4g", M.labels(t), lo, hi); %#ok<AGROW>
                end
            catch ME
                clear cleanup
                app.Model = app.ModelBefore;
                app.refreshParamTable(); obj.refreshFitPlot();
                if obj.isStop(ME)
                    app.say("Stopped. Nothing was changed: the parameters are as they were.");
                else
                    uialert(app.Fig, ME.message, "Could not fit the peak");
                end
                return
            end
            clear cleanup
            app.Model = M;
            % The values are start values now, not a fit of the whole
            % spectrum: the plot and the residual show the model as it stands.
            app.FitResult = [];
            obj.clearFitSummary("Peaks fitted one at a time");
            app.refreshParamTable();          % the selected row stays selected
            obj.refreshFitPlot();
            if isempty(done)
                app.say("Nothing to fit: every parameter of that peak is fixed or tied.");
            else
                app.say("Fitted on its own, the rest held: %s. These are the start values " + ...
                    "now; press Fit spectrum to fit everything from here.", strjoin(done, "; "));
            end

            function h = heightOf(M, k)
                [~, ~, h] = raman.fit.termShape(M.Terms(k).Comp, M.Terms(k).P0);
            end
        end

        function fitSliding(obj)
            %FITSLIDING  Fit the spectrum on screen in a window that grows
            %   from left to right. The window starts at the left end of the
            %   fit range and first reaches just past the leftmost peak (3
            %   FWHM); that is fitted with the background. Then its right edge
            %   moves on: to the next peak (Sliding step 0) or by the step
            %   set under Fit options, and every peak it has reached is
            %   fitted again together, each starting from where the last fit
            %   left it. Each fit therefore starts close to its minimum. The
            %   last fit covers the whole range; Fit spectrum then runs from
            %   there, with refine and every other setting. The spectrum on
            %   screen only, not the batch.
            app = obj.App;
            s = obj.fitSpectrumNow();
            if isempty(s)
                uialert(app.Fig, "Load and correct some data first (stages 1-2).", "No data");
                return
            end
            M = app.Model;
            peaks = find(M.kindMask("peak"));
            if isempty(peaks)
                uialert(app.Fig, "The model has no peaks. Add some first.", "No peaks");
                return
            end
            [x, y] = obj.fitData(s);
            rng = obj.fitRange();
            if ~all(isfinite(rng)), rng = [min(x) max(x)]; end
            % The peaks from left to right, each with its FWHM.
            xc = zeros(size(peaks)); fw = xc;
            for i = 1:numel(peaks)
                T = M.Terms(peaks(i));
                [xc(i), fw(i)] = raman.fit.termShape(T.Comp, T.P0);
                if ~(fw(i) > 0), fw(i) = diff(rng) / 20; end
            end
            [xc, o] = sort(xc); peaks = peaks(o); fw = fw(o);
            % Where the window's right edge stops.
            dx = obj.slidingStep();
            first = min(rng(2), xc(1) + 3*fw(1));
            if dx > 0
                edges = first:dx:rng(2);
            else
                edges = min(rng(2), xc + 3*fw);
            end
            edges = unique([edges(:)' rng(2)]);
            edges = edges(edges > rng(1) + 4*median(diff(x)));
            others = M.labels(~M.kindMask("peak"));
            app.ModelBefore = M;
            [dlg, mon] = obj.startProgress("Fitting", "a window sliding left to right");
            cleanup = onCleanup(@() obj.endProgress(dlg));
            nFits = 0;
            try
                for n = 1:numel(edges)
                    e = edges(n);
                    % Every peak whose left flank the window has reached.
                    inside = peaks(xc - 1.5*fw < e);
                    if isempty(inside), continue, end
                    k = x >= rng(1) & x <= e;
                    keep = [M.labels(inside), others];
                    if nnz(k) < 5, continue, end
                    Ml = M;
                    for lab = setdiff(M.labels, keep, "stable"), Ml = Ml.remove(lab); end
                    Ml = obj.prepareModel(Ml, x(k), y(k));
                    if sum(arrayfun(@(j) nnz(~Ml.Terms(j).Fixed), 1:Ml.nTerms)) >= nnz(k)
                        continue
                    end
                    obj.Prog.k = n; obj.Prog.n = numel(edges);
                    obj.Prog.what = sprintf("%.4g to %.4g: %s", rng(1), e, strjoin(M.labels(inside), ", "));
                    obj.Prog.stage = "fitting";
                    if isempty(obj.Prog.batchT0), obj.Prog.batchT0 = tic; end
                    R = raman.fit.fitSpectrum(s, Ml, Range=[rng(1) e], ...
                        Weights    = string(app.Ctrl.fitWeights.Value), ...
                        Solver     = string(app.Ctrl.fitSolver.Value), ...
                        Background = obj.backgroundRule(), ...
                        Monitor    = mon);
                    % The fitted values back into the whole model, by label,
                    % with the bounds they were fitted in.
                    i0 = 0;
                    for j = 1:Ml.nTerms
                        Tn = Ml.Terms(j); np = numel(Tn.P0);
                        p = reshape(R.P(i0 + (1:np)), 1, []); i0 = i0 + np;
                        Tn.P0 = min(max(p, Tn.Lower), Tn.Upper);
                        M.Terms(M.labels == Tn.Label) = Tn;
                    end
                    nFits = nFits + 1;
                end
            catch ME
                clear cleanup
                app.Model = app.ModelBefore;
                app.refreshParamTable(); obj.refreshFitPlot();
                if obj.isStop(ME)
                    app.say("Stopped. Nothing was changed: the parameters are as they were.");
                else
                    uialert(app.Fig, ME.message, "Sliding fit failed");
                end
                return
            end
            clear cleanup
            app.Model = M;
            app.FitResult = [];
            app.refreshParamTable();
            app.say("Sliding window: %d fit(s), left to right over %.4g-%.4g; now the " + ...
                "whole spectrum from there.", nFits, rng(1), rng(2));
            obj.doFit();
        end

        function dx = slidingStep(obj)
            %SLIDINGSTEP  How far the sliding window moves each time, in the
            %   x units; 0 means one peak at a time.
            dx = 0;
            C = obj.App.Ctrl;
            if isfield(C, "slideStep") && isgraphics(C.slideStep), dx = max(C.slideStep.Value, 0); end
        end

        function adoptFit(obj, R)
            %ADOPTFIT  Show fit R, and write into the grid what the
            %   "After a fit, keep" choice allows.
            %
            %     all    the fitted model: values, and bounds as refine left them
            %     value  the fitted values in the grid's own bounds
            %     none   the grid untouched; the fit is drawn and tabulated only
            %
            %   Every path that brings a fit on screen; a single fit, a batch,
            %   a stored fit brought back by selecting its spectrum, comes
            %   through here, so the choice means the same thing on all of them.
            M0 = obj.App.Model;
            mode = obj.writeBackMode();
            same = ~isempty(M0) && M0.nParams == numel(R.P) && ...
                isequal(M0.paramNames, R.Model.paramNames);
            obj.KeptSeed = [];
            if mode == "none" && same
                M = M0;
                obj.KeptSeed = M0;
            elseif mode == "value" && same
                % Clamped, because a result made before the choice changed
                % may have been fitted inside bounds refine had widened.
                lo = reshape(M0.lower(), 1, []); up = reshape(M0.upper(), 1, []);
                M = M0.setValues(min(max(reshape(R.P, 1, []), lo), up));
            else
                M = R.Model;    % "all", or a model the grid no longer matches
            end
            obj.App.Model = M;
            obj.App.FitResult = R;
        end

        function m = writeBackMode(obj)
            %WRITEBACKMODE  "all" | "value" | "none".
            %   The window no longer offers the choice, the grid always
            %   shows the fitted values, so this is "all" unless a script
            %   has put a fitWriteBack control back.
            m = "all";
            if isfield(obj.App.Ctrl, "fitWriteBack") && isvalid(obj.App.Ctrl.fitWriteBack)
                m = string(obj.App.Ctrl.fitWriteBack.Value);
            end
        end

        function tf = showingKeptFit(obj)
            %SHOWINGKEPTFIT  Under "keep nothing", is the fit still what the
            %   plot should draw? Only until the grid is edited.
            R = obj.App.FitResult;
            tf = ~isempty(obj.KeptSeed) && ~isempty(R) && ...
                obj.writeBackMode() == "none" && ...
                isequal(obj.App.Model, obj.KeptSeed) && ...
                numel(R.P) == obj.App.Model.nParams;
        end

        function F = refineSeries(obj, F, mon)
            %REFINESERIES  Refine every spectrum in a batch, not just one.
            %
            %   The batch fits each spectrum once, seeded from its neighbour.
            %   This carries each of them on until its own chi^2 stops
            %   improving, easing open any bound it came to rest against, so
            %   a series is not left with some spectra held at a bound that
            %   was only ever a starting guess. With MON, the same Stop that
            %   stops the batch stops this.
            if nargin < 3, mon = []; end
            if ~obj.App.Ctrl.autoRefine.Value || isempty(F), return, end
            S = obj.sourceSet();
            if isempty(S), return, end
            n = min(F.nSpectra, S.nSpectra);
            own = isempty(mon);
            if own
                [dlg, mon] = obj.startProgress("Refining", "the batch fit");
                cleanup = onCleanup(@() obj.endProgress(dlg)); %#ok<NASGU>
            end
            obj.Prog.n = n; obj.Prog.batchT0 = tic;
            nBetter = 0;
            for k = 1:n
                R = F.Results{k};
                if isempty(R) || ~F.OK(k), continue, end
                obj.Prog.k = k; obj.Prog.what = string(R.Name);
                obj.Prog.stage = "refining";
                try
                    [R2, ~] = obj.refineFit(S.get(k), R, R.Model, mon);
                catch ME
                    if obj.isStop(ME), rethrow(ME); end
                    continue        % this one keeps the fit the batch gave it
                end
                if obj.better(R2, R)
                    F.Results{k} = R2;
                    nBetter = nBetter + 1;
                end
            end
            if nBetter > 0
                obj.App.note(sprintf("refined %d of %d spectra further", ...
                    nBetter, n), "");
            end
        end

        % -----------------------------------------------------------------
        %  Progress, the clock, and the Stop button
        % -----------------------------------------------------------------

        function [dlg, mon] = startProgress(obj, ttl, what)
            %STARTPROGRESS  The progress window every fit runs under: what is
            %   being fitted, how long it has taken, about how long is left,
            %   and Stop, which ends the run and keeps nothing from it.
            dlg = uiprogressdlg(obj.App.Fig, Title=ttl, ...
                Message="Starting " + what + "...", Indeterminate="on", ...
                Cancelable="on", CancelText="Stop");
            obj.Prog = struct('dlg', dlg, 'what', string(what), 'k', 0, 'n', 0, ...
                'batchT0', [], 'stage', "");
            mon = raman.fit.Monitor(@(info) obj.fitTick(info));
            drawnow limitrate
        end

        function endProgress(obj, dlg)
            if ~isempty(dlg) && isvalid(dlg), close(dlg); end
            obj.Prog.dlg = [];
        end

        function stop = fitTick(obj, info)
            %FITTICK  A few times a second while a fit runs: the clock, and
            %   whether Stop has been pressed. The drawnow also lets the
            %   window be resized or moved while the fit works.
            p = obj.Prog;
            dlg = p.dlg;
            stop = false;
            if isempty(dlg) || ~isvalid(dlg), return, end
            stop = dlg.CancelRequested;
            if stop
                dlg.Message = "Stopping. Nothing from this run will be kept...";
                drawnow limitrate
                return
            end
            lines = string.empty(1,0);
            if p.n > 0
                head = sprintf("%s %d of %d:  %s", capital(p.stage), p.k, p.n, p.what);
            else
                head = sprintf("%s %s", capital(p.stage), p.what);
            end
            if strlength(info.Stage) > 0, head = head + "  (" + info.Stage + ")"; end
            lines(end+1) = head;
            clock = "Elapsed " + obj.duration(info.Elapsed);
            if p.n > 1 && p.k > 1 && ~isempty(p.batchT0)
                perOne = toc(p.batchT0) / (p.k - 1);
                clock = clock + "   ·   about " + obj.duration(perOne * (p.n - p.k + 1)) + ...
                    " left";
                dlg.Indeterminate = "off";
                dlg.Value = min(1, (p.k - 1) / p.n);
            elseif p.n <= 1 && isfinite(obj.LastFitSeconds)
                clock = clock + "   ·   the last fit took " + obj.duration(obj.LastFitSeconds);
            end
            lines(end+1) = clock;
            lines(end+1) = sprintf("%d evaluations  ·  sum of squares %.4g", ...
                info.Evaluations, info.Cost);
            lines(end+1) = "Stop ends the fit now and keeps nothing from it.";
            dlg.Message = strjoin(lines, newline);
            drawnow limitrate
            function t = capital(t)
                t = string(t);
                if strlength(t) == 0, t = "Fitting"; return, end
                t = upper(extractBefore(t, 2)) + extractAfter(t, 1);
            end
        end

        function t = duration(~, sec)
            %DURATION  12.3 s, or 4 min 05 s.
            if ~isfinite(sec), t = "--"; return, end
            if sec < 60
                t = sprintf("%.1f s", sec);
            else
                t = sprintf("%d min %02d s", floor(sec/60), round(mod(sec, 60)));
            end
        end

        function tf = isStop(~, ME)
            %ISSTOP  Was this the Stop button, rather than a failure?
            tf = ismember(string(ME.identifier), ["raman:fit:cancelled" "raman:app:cancelled"]);
        end

        % -----------------------------------------------------------------
        %  Bounds from the data, and the instrument resolution
        % -----------------------------------------------------------------

        function m = boundsMode(obj)
            %BOUNDSMODE  "manual" or "data".
            m = "manual";
            if isfield(obj.App.Ctrl, "fitBounds") && isgraphics(obj.App.Ctrl.fitBounds)
                m = string(obj.App.Ctrl.fitBounds.Value);
            end
        end

        function M = prepareModel(obj, M, x, y, labels)
            %PREPAREMODEL  The bounds a model is fitted with. Under "auto"
            %   every bound not fixed by the user is read from the data now;
            %   under "manual" only the ones still infinite are given values.
            if nargin < 5, labels = string.empty(1,0); end
            if isempty(M) || M.nTerms == 0 || numel(x) < 5, return, end
            mode = "fill";
            if obj.boundsMode() == "data", mode = "data"; end
            try
                M = raman.fit.autoBounds(M, x, y, Mode=mode, Only=labels);
            catch ME
                obj.App.note("Bounds could not be read from the data: " + ME.message, "");
            end
        end

        function onBoundsMode(obj)
            %ONBOUNDSMODE  Switching to auto shows what the data give at once.
            if obj.boundsMode() ~= "data" || obj.App.Model.nTerms == 0, return, end
            s = obj.fitSpectrumNow();
            if isempty(s), return, end
            [x, y] = obj.fitData(s);
            obj.App.Model = obj.prepareModel(obj.App.Model, x, y);
            obj.App.refreshParamTable();
            obj.refreshFitPlot();
            obj.App.say("Bounds read from the data: each peak's centre, width and " + ...
                "amplitude. They are read again before every fit; tick Fix bounds " + ...
                "to keep your own for a parameter.");
        end

        function M = finishNewTerms(obj, M, labels)
            %FINISHNEWTERMS  What every newly added term gets: finite bounds
            %   from the data, and the instrument resolution if it is a Voigt.
            s = obj.fitSpectrumNow();
            if ~isempty(s)
                [x, y] = obj.fitData(s);
                M = obj.prepareModel(M, x, y, labels);
            end
            r = obj.App.resolution();
            if isfinite(r) && obj.hasGaussianWidth(M, labels)
                M = raman.fit.setResolution(M, r, Fix=obj.App.Ctrl.resFix.Value, ...
                    Labels=labels);
            end
        end

        function tf = hasGaussianWidth(~, M, labels)
            tf = false;
            for t = 1:M.nTerms
                if ~isempty(labels) && ~ismember(M.Terms(t).Label, labels), continue, end
                if any(string(M.Terms(t).Comp.paramNames) == "wG"), tf = true; return, end
            end
        end

        function syncResolution(obj)
            %SYNCRESOLUTION  The resolution box shows the measurement
            %   conditions' value, beside a shape that has a Gaussian width.
            C = obj.App.Ctrl;
            if ~isfield(C, "resWG") || ~isgraphics(C.resWG), return, end
            r = obj.App.resolution();
            if isfinite(r), C.resWG.Value = r; else, C.resWG.Value = 0; end
            shape = string(C.peakList.Value);
            show = false;
            try
                show = any(string(raman.model.get(shape).paramNames) == "wG");
            catch
            end
            C.resGrid.Visible = matlab.lang.OnOffSwitchState(show);
            % Its row closes up when the shape has no Gaussian width.
            pg = C.resGrid.Parent;
            if isa(pg, "matlab.ui.container.GridLayout") && C.resGrid.Layout.Row == 2
                raman.app.ui.Theme.setRow(pg, 2, 26 * show);
            end
        end

        function onResolution(obj, r)
            %ONRESOLUTION  A new resolution: recorded with the measurement
            %   conditions, and given to every Voigt in the model.
            obj.App.setResolution(r);
            if ~(r > 0)
                obj.App.say("No instrument resolution: Voigt widths are left free.");
                return
            end
            M = obj.App.Model;
            if obj.hasGaussianWidth(M, string.empty(1,0))
                obj.App.ModelBefore = M;
                obj.App.Model = raman.fit.setResolution(M, r, Fix=obj.App.Ctrl.resFix.Value);
                obj.App.FitResult = [];
                obj.App.refreshParamTable();
                obj.refreshFitPlot();
            end
            how = "held at it"; if ~obj.App.Ctrl.resFix.Value, how = "started at it"; end
            obj.App.say("Instrument resolution %.3g cm⁻¹: every Voigt's wG is %s, " + ...
                "its wL set to keep the peak's width and its area its height.", r, how);
        end

        function askResolution(obj, onDone)
            %ASKRESOLUTION  The first Voigt of a session, with no resolution
            %   known: ask for it once. ONDONE runs either way.
            obj.AskedResolution = true;
            f = obj.App.own(raman.app.ui.window(Name="Instrument resolution", ...
                Position=RamanApp.fitToScreen([420 210]), WindowStyle="modal"));
            movegui(f, "center");
            g = uigridlayout(f, [4 3], RowSpacing=8, Padding=[14 12 14 12]);
            g.RowHeight = {'fit', 26, 26, 32}; g.ColumnWidth = {'fit', 90, '1x'};
            l = uilabel(g, WordWrap="on", FontColor=[0.35 0.38 0.45], Text= ...
                "A Voigt is the spectrometer's Gaussian response convolved with " + ...
                "the line's own Lorentzian. Give the instrument resolution (the " + ...
                "Gaussian FWHM) and every Voigt's wG is set to it.");
            l.Layout.Column = [1 3];
            uilabel(g, Text="Resolution");
            e = uieditfield(g, "numeric", Value=2.5, Limits=[0 Inf]);
            raman.app.ui.Theme.quiet(l, e);
            uilabel(g, Text="cm⁻¹ (Gaussian FWHM)", FontColor=[0.4 0.4 0.45]);
            fx = uicheckbox(g, Text="Hold wG there during the fit", Value=true);
            fx.Layout.Column = [1 3];
            b = uigridlayout(g, [1 2], Padding=[0 0 0 0], ColumnSpacing=8);
            b.Layout.Column = [1 3];
            uibutton(b, Text="Use it", FontWeight="bold", ButtonPushedFcn=@(~,~) use());
            uibutton(b, Text="Leave wG free", ButtonPushedFcn=@(~,~) skip());
            raman.app.ui.Theme.fitWindow(f, g);        % no empty band under the buttons
            function use()
                obj.App.Ctrl.resFix.Value = fx.Value;
                v = e.Value;
                delete(f);
                obj.App.setResolution(v);
                obj.syncResolution();
                onDone();
            end
            function skip()
                delete(f);
                onDone();
            end
        end

        function showBackgroundModel(obj)
            %SHOWBACKGROUNDMODEL  The background-modelling window.
            s = obj.fitSpectrumNow();
            if isempty(s)
                uialert(obj.App.Fig, "Load some spectra first.", "No data");
                return
            end
            if ~isempty(obj.BgWin) && isvalid(obj.BgWin) && isgraphics(obj.BgWin.Fig)
                figure(obj.BgWin.Fig); obj.BgWin.reload(); return
            end
            obj.BgWin = raman.app.ui.BackgroundWindow(obj.App, obj);
        end

        function [R, M, note] = refineFit(obj, s, R, M, mon)
            %REFINEFIT  Fit again until chi^2 stops improving, easing open any
            %   bound the solution has come to rest against.
            %
            %   Two things stop a fit short of the best it could do. The
            %   solver stops when its own tolerance is met, which from a poor
            %   start can be well before the best chi^2; and a parameter that
            %   lands exactly on a bound is being held there by the bound, not
            %   by the data, so the number reported is the bound's and not the
            %   measurement's.
            %
            %   Each pass widens every bound the solution sits on: by a
            %   tenth of the interval, and never past the bound the component
            %   itself declares, so an amplitude with a floor of zero is not
            %   walked negative, then fits again from where it got to. A
            %   pass that does not improve chi^2 is discarded, so refining
            %   can only leave the fit as good or better than it found it.
            if nargin < 5, mon = []; end
            note = "";
            if ~obj.App.Ctrl.autoRefine.Value, return, end
            best = R; bestM = M; widened = string.empty(1,0);
            % Bounds the user asked to keep are not eased: refine then only
            % carries the solver on from where it stopped.
            ease = obj.writeBackMode() == "all";
            for pass = 1:3
                if ease
                    [M2, moved] = obj.easeBounds(bestM, best);
                else
                    M2 = bestM; moved = string.empty(1,0);
                end
                if isempty(moved) && pass > 1, break, end
                if ~isempty(mon), mon.reset(sprintf("refine pass %d of up to 3", pass)); end
                try
                    R2 = raman.fit.fitSpectrum(s, M2, ...
                        Range      = obj.fitRange(), ...
                        Weights    = string(obj.App.Ctrl.fitWeights.Value), ...
                        Solver     = string(obj.App.Ctrl.fitSolver.Value), ...
                        MultiStart = obj.App.Ctrl.fitStarts.Value, ...
                        Background = obj.backgroundRule(), ...
                        Monitor    = mon);
                catch ME
                    if obj.isStop(ME), rethrow(ME); end
                    break       % a widened bound the solver dislikes: keep what we have
                end
                if ~obj.better(R2, best), break, end
                best = R2; bestM = R2.Model;
                widened = [widened, moved]; %#ok<AGROW>
            end
            R = best; M = bestM;
            if ~isempty(widened)
                note = "  Eased: " + strjoin(unique(widened, "stable"), ", ") + ".";
            end
        end

        function tf = better(~, A, B)
            %BETTER  Is fit A a real improvement on B?
            %   Compared on reduced chi^2 where both have it, on the sum of
            %   squares otherwise, and only past a relative tolerance so that
            %   solver noise does not read as progress.
            tf = false;
            if isempty(A) || ~A.Converged, return, end
            a = obj_gof(A); b = obj_gof(B);
            if ~isfinite(a) || ~isfinite(b), return, end
            tf = a < b * (1 - 1e-6);
            function v = obj_gof(R)
                v = Inf;
                if isfield(R.GOF, "chi2red") && isfinite(R.GOF.chi2red)
                    v = R.GOF.chi2red;
                elseif isfield(R.GOF, "SSE")
                    v = R.GOF.SSE;
                end
            end
        end

        function [M, moved] = easeBounds(~, M, R)
            %EASEBOUNDS  Widen every bound the solution is resting on.
            %   Returns the model and the names of the parameters whose bounds
            %   moved. A fixed parameter, or one already at the bound its own
            %   component declares, is left alone.
            moved = string.empty(1,0);
            if isempty(R) || M.nTerms == 0, return, end
            names = M.paramNames;
            lo = M.lower(); up = M.upper(); fx = M.fixed();
            lk = M.boundsLocked();          % bounds the user has fixed
            atb = R.AtBound;
            if numel(atb) ~= numel(names), return, end
            for i = find(atb(:)')
                if fx(i) || lk(i), continue, end
                try
                    [t, p] = M.paramIndex(names(i));
                    [dlo, dup] = M.Terms(t).Comp.bounds();
                catch
                    continue
                end
                v = R.P(i);
                span = up(i) - lo(i);
                if ~isfinite(span) || span <= 0, span = max(abs(v), 1); end
                step = 0.1 * span;
                atLo = isfinite(lo(i)) && abs(v - lo(i)) <= abs(v - up(i));
                try
                    if atLo
                        want = lo(i) - step;
                        if p <= numel(dlo), want = max(want, dlo(p)); end
                        if want < lo(i) - eps(lo(i))
                            M = M.setParam(names(i), Lower=want);
                            moved(end+1) = names(i); %#ok<AGROW>
                        end
                    elseif isfinite(up(i))
                        want = up(i) + step;
                        if p <= numel(dup), want = min(want, dup(p)); end
                        if want > up(i) + eps(up(i))
                            M = M.setParam(names(i), Upper=want);
                            moved(end+1) = names(i); %#ok<AGROW>
                        end
                    end
                catch
                    % a bound this component will not take: leave it be
                end
            end
        end

        function sayFitOutcome(obj, R)
            %SAYFITOUTCOME  Report a single fit on the status line.
            %
            %   Pressing Fit this spectrum and seeing nothing change reads as a
            %   button that did nothing. It usually means the model was already
            %   at a minimum, refitting from a solution lands back on it, and
            %   tightening a bound that still contains the answer changes
            %   nothing either. Both are correct, and neither is visible, so
            %   the fit says what it did whether or not anything moved.
            moved = "";
            if ~isempty(obj.App.ModelBefore) && ...
                    obj.App.ModelBefore.nParams == numel(R.P)
                p0 = obj.App.ModelBefore.start();
                step = abs(R.P(:) - p0(:)) ./ max(abs(p0(:)), 1e-12);
                if all(step < 1e-6)
                    moved = "  Nothing moved: it was already at a minimum.";
                end
            end
            atBound = "";
            if any(R.AtBound)
                nm = R.paramNames;
                atBound = "  Held at a bound: " + ...
                    strjoin(nm(R.AtBound), ", ") + ".";
            end
            bad = "";
            if ~R.Converged, bad = "  DID NOT CONVERGE."; end
            obj.App.say("Fitted %s · R^2 %.5f, RMSE %.4g.%s%s%s%s", ...
                R.Name, R.GOF.R2, R.GOF.RMSE, bad, atBound, moved, obj.RefineNote);
        end

        function showAllComponents(obj)
            %SHOWALLCOMPONENTS  Put the individual peaks on after a fit.
            %
            %   Once a model has been fitted the interesting question is how
            %   the peaks add up to the total, so the components come on by
            %   themselves rather than waiting to be asked for. Only for a
            %   model with more than one term: a single peak plus a baseline
            %   is already the total, drawn twice.
            if obj.App.Model.nTerms > 1
                obj.App.Ctrl.showComponents.Value = true;
            end
        end

        function doFitAll(obj)
            %DOFITALL  Fit every spectrum, seeding each from the last.
            W = obj.sourceSet();
            if isempty(W) || W.nSpectra == 0
                uialert(obj.App.Fig, "Load and correct some data first (stages 1-2).", ...
                    "No data");
                return
            end
            if obj.App.Model.nTerms == 0
                uialert(obj.App.Fig, "The model is empty.", "No model");
                return
            end
            n = W.nSpectra;
            order = obj.batchOrder(W);
            if isempty(order), return, end          % custom, and nothing chosen
            obj.App.ModelBefore = obj.App.Model;
            [dlg, mon] = obj.startProgress("Fitting the series", "");
            cleanup = onCleanup(@() obj.endProgress(dlg));
            obj.Prog.batchT0 = tic;
            prog = @(k, tot, name) obj.batchProgress(dlg, k, tot, name);
            % Bounds: read from each spectrum's own data under "auto"; under
            % "manual" the model's, with any infinite ones filled in once.
            M0 = obj.App.Model;
            prep = [];
            if obj.boundsMode() == "data"
                prep = @(M, x, y) obj.prepareModel(M, x, y);
            else
                s1 = obj.fitSpectrumNow();
                if ~isempty(s1)
                    [x1, y1] = obj.fitData(s1);
                    M0 = obj.prepareModel(M0, x1, y1);
                end
            end
            try
                F = raman.fit.fitSet(W, M0, ...
                    Range      = obj.fitRange(), ...
                    Weights    = string(obj.App.Ctrl.fitWeights.Value), ...
                    Solver     = string(obj.App.Ctrl.fitSolver.Value), ...
                    MultiStart = obj.App.Ctrl.fitStarts.Value, ...
                    Background = obj.backgroundRule(), ...
                    Order      = order, ...
                    Seed       = string(obj.App.Ctrl.fitSeed.Value), ...
                    Monitor    = mon, Prepare = prep, ...
                    Progress   = prog, Verbose = false);
                F = obj.refineSeries(F, mon);
            catch ME
                clear cleanup
                if obj.isStop(ME)
                    % Stopped: the run is thrown away whole. The fits from
                    % before it, and the parameters, are as they were.
                    obj.App.Model = obj.App.ModelBefore;
                    obj.App.refreshParamTable();
                    obj.refreshFitPlot();
                    obj.App.say("Batch fit stopped after %s. Nothing from it was " + ...
                        "kept; the fits and parameters are as they were.", ...
                        obj.duration(mon.elapsed()));
                else
                    uialert(obj.App.Fig, ME.message, "Batch fit failed");
                end
                return
            end
            clear cleanup
            obj.App.Fits = F;

            % Show the currently selected spectrum's fit, if it has one.
            k = obj.fitIndex();
            if ~isempty(F.Results{k})
                obj.adoptFit(F.Results{k});
                obj.showAllComponents();
                obj.App.refreshParamTable();
                obj.updateFitSummary(F.Results{k});
            end
            obj.refreshFitPlot();
            if obj.App.AutoSave, obj.App.saveFitsToProject(); end

            G = F.gofTable();
            worst = min(G.R2, [], "omitnan");
            asked = numel(F.Order);                 % a custom order fits fewer
            failed = asked - F.nFitted;
            bad = failed + nnz(G.Converged == false & F.OK(:));
            msg = sprintf("Fitted %d of %d spectra in %.1f s.  worst R^2 = %.5f", ...
                F.nFitted, asked, F.Elapsed, worst);
            if bad > 0
                msg = msg + sprintf("   %d need looking at (see the Results tables).", bad);
            end
            obj.App.say("%s", msg);
            if failed > 0
                uialert(obj.App.Fig, sprintf( ...
                    "%d of %d spectra did not fit. Their rows are kept in the " + ...
                    "results with the reason, so nothing disappears silently.", ...
                    failed, asked), "Some fits failed", Icon="warning");
            end
        end

        function F = finalSeries(obj)
            %FINALSERIES  Each spectrum's latest fit, gathered into one series.
            %   The batch result where there is one (Fit spectrum on a
            %   spectrum updates it), its own single fit where there is not.
            F = [];
            W = obj.sourceSet();
            if isempty(W) || W.nSpectra == 0, return, end
            n = W.nSpectra;
            res = cell(1, n); ok = false(1, n); err = repmat("not fitted", 1, n);
            B = obj.App.Fits;
            tmpl = [];
            for k = 1:n
                s = W.get(k);
                R = [];
                if ~isempty(B) && k <= B.nSpectra && B.OK(k) && ...
                        obj.sameSpectrum(B.Results{k}, s)
                    R = B.Results{k};
                else
                    key = char(obj.specKey(s.name, s.meta));
                    if isKey(obj.SingleFits, key), R = obj.SingleFits(key); end
                end
                if ~isempty(R)
                    res{k} = R; ok(k) = true; err(k) = "";
                    if isempty(tmpl), tmpl = R.Model; end
                end
            end
            if ~any(ok), return, end
            F = raman.fit.Series();
            F.Results = res; F.OK = ok; F.Errors = err;
            F.Template = tmpl; F.Meta = W.meta; F.Name = W.name;
            F.Range = obj.fitRange(); F.Order = find(ok);
        end

        function saveProgress(obj)
            %SAVEPROGRESS  Save where you are, to carry on later.
            %   Every fit so far (03 Fitting/fits.mat), the model, the peak
            %   names and the window's settings. Partial is fine, and the
            %   final set is left alone; reopening the project resumes here.
            if isempty(obj.App.Project)
                uialert(obj.App.Fig, "There is no project to save into. File > " + ...
                    "New project chooses one.", "No project");
                return
            end
            % The spectra too, if the project does not hold them yet:
            % without them there is nothing to carry on with.
            if obj.App.Project.countFiles("raw.data") == 0 && ~isempty(obj.App.Raw)
                obj.App.IO.saveRawVariant("data");
            end
            obj.App.IO.saveModelToProject();      % the model, and fits.mat
            obj.App.IO.saveSession();
            n = numel(keys(obj.SingleFits));
            if ~isempty(obj.App.Fits), n = max(n, obj.App.Fits.nFitted); end
            W = obj.sourceSet(); m = 0;
            if ~isempty(W), m = W.nSpectra; end
            obj.App.wrote(obj.App.Project.folder("fit"), ...
                "Progress saved: %d of %d spectra fitted. Reopen the project " + ...
                "to carry on from here.", n, m);
        end

        function doFinalFit(obj, opts)
            %DOFINALFIT  Accept the fits, save them, and hand them to stage 4.
            %   Asks first: this is the set every later stage uses.
            arguments
                obj
                opts.Confirm (1,1) logical = true
            end
            F = obj.finalSeries();
            if isempty(F)
                uialert(obj.App.Fig, "Nothing has been fitted yet. Fit the " + ...
                    "spectra first (Fit spectrum, or Fit all).", "No fits");
                return
            end
            if opts.Confirm
                % What will happen, in full, before it does: how many, where
                % to, which are left out, and whether an accepted set is
                % about to be replaced.
                txt = "Peaks and Physics will use this accepted set." + newline + ...
                    "Destination: 03 Fitting / final";
                if F.nFitted < F.nSpectra
                    txt = txt + newline + sprintf("%d of %d spectra have no fit " + ...
                        "and will be left out", F.nSpectra - F.nFitted, F.nSpectra);
                    try
                        miss = string(F.Meta.Name(~F.OK));
                        if ~isempty(miss)
                            txt = txt + ": " + strjoin(miss(1:min(6, end)), ", ");
                            if numel(miss) > 6, txt = txt + ", ..."; end
                        end
                    catch
                    end
                    txt = txt + ".";
                end
                if ~isempty(obj.App.FinalFits)
                    txt = txt + newline + "The final set already saved will be replaced.";
                end
                pick = uiconfirm(obj.App.Fig, txt, ...
                    sprintf("Save %d fitted %s as final?", F.nFitted, ...
                        raman.app.ui.Theme.plural(F.nFitted, "spectrum", "spectra")), ...
                    Options=["Save as final", "Cancel"], DefaultOption=1, ...
                    CancelOption=2, Icon="question");
                if pick ~= "Save as final", return, end
            end
            obj.App.FinalFits = F;
            obj.App.Stages.peaks.useFinalFits(Quiet=true);
            f = obj.App.IO.saveFinalFits();
            msg = sprintf("Final save: %d of %d spectra", F.nFitted, F.nSpectra);
            if F.nFitted < F.nSpectra
                msg = msg + sprintf(" (%d without a fit are left out)", ...
                    F.nSpectra - F.nFitted);
            end
            if strlength(f) > 0
                obj.App.wrote(f, "%s, saved to 03 Fitting/final. Stage 4 plots " + ...
                    "their parameters.", msg);
            else
                obj.App.say("%s", msg);
            end
            % The handoff: offered, never forced, the set is already there
            % for Peaks whichever is chosen.
            if opts.Confirm
                go = uiconfirm(obj.App.Fig, sprintf("Final set saved: %d / %d.", ...
                    F.nFitted, F.nSpectra), "Saved as final", ...
                    Options=["Open Peaks", "Stay here"], DefaultOption=1, ...
                    CancelOption=2, Icon="success");
                if go == "Open Peaks", obj.App.showStage("peaks"); end
            end
        end

        function order = batchOrder(obj, W)
            %BATCHORDER  What Fit all is given as its Order: a mode, or the
            %   indices chosen for a custom run (asking for them if needed).
            v = string(obj.App.Ctrl.fitOrder.Value);
            if v ~= "custom", order = v; return, end
            order = obj.CustomOrder;
            order = order(order >= 1 & order <= W.nSpectra);
            if isempty(order)
                obj.chooseCustomOrder();
                order = [];
                obj.App.say("Choose the spectra and their order, then press Fit all.");
            end
        end

        function onBatchOrder(obj, v)
            if v == "custom", obj.chooseCustomOrder(); end
        end

        function chooseCustomOrder(obj)
            %CHOOSECUSTOMORDER  Pick the spectra to fit, and their order.
            %
            %   Tick what to fit; select a row and move it up or down to set
            %   the sequence (each fit starts from the one before it). The
            %   shortcuts put every spectrum in temperature order either way.
            W = obj.sourceSet();
            if isempty(W) || W.nSpectra == 0
                uialert(obj.App.Fig, "Load some spectra first.", "No data"); return
            end
            n = W.nSpectra;
            names = string(W.meta.Name(:));
            T = nan(n,1);
            if ismember("Temperature", W.vars), T = W.meta.Temperature(:); end
            % Start from the last custom choice, or everything low to high.
            prev = obj.CustomOrder(obj.CustomOrder >= 1 & obj.CustomOrder <= n);
            if isempty(prev)
                [~, rows] = sort(T); rows = rows(:)'; ticked = true(1, n);
            else
                rows = [prev, setdiff(1:n, prev, "stable")];
                ticked = ismember(rows, prev);
            end

            f = obj.App.own(raman.app.ui.window(Name="Custom batch order", ...
                Position=RamanApp.fitToScreen([460 520]), WindowStyle="modal"));
            movegui(f, "center");
            g = uigridlayout(f, [4 1], RowSpacing=8, Padding=[12 10 12 10]);
            g.RowHeight = {'fit', '1x', 30, 32};
            intro = uilabel(g, Text="Tick the spectra to fit. They are fitted from the " + ...
                "top down, each starting from the one before it.", ...
                WordWrap="on", FontColor=[0.40 0.42 0.48]);
            tbl = uitable(g, RowName={}, SelectionType="row", ...
                ColumnName={'Fit', '#', 'Spectrum', 'T (K)'}, ...
                ColumnEditable=[true false false false], ...
                ColumnWidth={40, 40, 'auto', 70});
            raman.app.ui.Theme.quiet(intro, tbl);
            mv = uigridlayout(g, [1 5], Padding=[0 0 0 0], ColumnSpacing=6);
            uibutton(mv, Text="▲ Up", ButtonPushedFcn=@(~,~) move(-1));
            uibutton(mv, Text="▼ Down", ButtonPushedFcn=@(~,~) move(+1));
            uibutton(mv, Text="low → high", ButtonPushedFcn=@(~,~) sortBy("ascend"));
            uibutton(mv, Text="high → low", ButtonPushedFcn=@(~,~) sortBy("descend"));
            uibutton(mv, Text="All / none", ButtonPushedFcn=@(~,~) toggleAll());
            b = uigridlayout(g, [1 2], Padding=[0 0 0 0], ColumnSpacing=8);
            uibutton(b, Text="Use this order", FontWeight="bold", ...
                ButtonPushedFcn=@(~,~) accept());
            uibutton(b, Text="Cancel", ButtonPushedFcn=@(~,~) cancel());
            show();

            function show(sel)
                D = table(ticked(:), (1:n)', names(rows), T(rows), ...
                    VariableNames=["Fit" "No" "Spectrum" "T"]);
                tbl.Data = D;
                tbl.CellEditCallback = @(~,ev) setTick(ev);
                if nargin > 0, tbl.Selection = sel; end
            end
            function setTick(ev)
                ticked(ev.Indices(1)) = logical(ev.NewData);
            end
            function move(d)
                s = tbl.Selection;
                if isempty(s), return, end
                i = s(1); j = i + d;
                if j < 1 || j > n, return, end
                rows([i j]) = rows([j i]); ticked([i j]) = ticked([j i]);
                show(j);
            end
            function sortBy(dir)
                [~, o] = sort(T(rows), dir);
                rows = rows(o); ticked = ticked(o);
                show();
            end
            function toggleAll()
                ticked(:) = ~all(ticked); show();
            end
            function accept()
                pick = rows(ticked);
                if isempty(pick)
                    uialert(f, "Tick at least one spectrum.", "Nothing chosen");
                    return
                end
                obj.CustomOrder = pick;
                delete(f);
                obj.App.say("Custom batch order: %d spectra, %s.", numel(pick), ...
                    strjoin(names(pick(1:min(4, end))), ", ") + ...
                    ternary(numel(pick) > 4, ", ...", ""));
            end
            function cancel()
                delete(f);
                % Nothing chosen before either: back to a plain order.
                if isempty(obj.CustomOrder)
                    obj.App.Ctrl.fitOrder.Value = 'ascending';
                end
            end
            function s = ternary(c, a, b)
                if c, s = a; else, s = b; end
            end
        end

        function batchProgress(obj, dlg, k, tot, name)
            %BATCHPROGRESS  Before each spectrum of a batch: where it has got
            %   to, for the progress line and the estimate of what is left.
            if ~isempty(dlg) && isvalid(dlg) && dlg.CancelRequested
                error("raman:app:cancelled", "Cancelled by the user.");
            end
            obj.Prog.k = k; obj.Prog.n = tot; obj.Prog.what = string(name);
            obj.Prog.stage = "fitting";
            if isempty(obj.Prog.batchT0), obj.Prog.batchT0 = tic; end
            if ~isempty(dlg) && isvalid(dlg)
                dlg.Indeterminate = "off";
                dlg.Value = min(1, (k-1)/max(tot,1));
                msg = sprintf("Fitting %d of %d:  %s", k, tot, name);
                if k > 1
                    perOne = toc(obj.Prog.batchT0) / (k - 1);
                    msg = msg + newline + "Elapsed " + obj.duration(toc(obj.Prog.batchT0)) + ...
                        "   ·   about " + obj.duration(perOne * (tot - k + 1)) + " left";
                end
                dlg.Message = msg + newline + "Stop ends the run now and keeps nothing from it.";
            end
            drawnow limitrate
        end

        function updateFitSummary(obj, R)
            %UPDATEFITSUMMARY  R^2, large, and a red word if it needs a look.
            C = obj.App.Ctrl;
            C.fitSummary.Text = sprintf("R²  %.5f", R.GOF.R2);
            C.fitSummary.FontSize = 18;
            C.fitSummary.FontWeight = "bold";
            % Green for a good fit, amber for a middling one, red for poor:
            % the colour is read before the digits are.
            if R.GOF.R2 >= 0.99
                C.fitSummary.FontColor = [0.13 0.50 0.25];
            elseif R.GOF.R2 >= 0.95
                C.fitSummary.FontColor = [0.70 0.48 0.05];
            else
                C.fitSummary.FontColor = [0.75 0.20 0.15];
            end
            flags = strings(1,0);
            if ~R.Converged, flags(end+1) = "did not converge"; end
            if any(R.AtBound), flags(end+1) = nnz(R.AtBound) + " at a bound"; end
            if isfield(R.GOF, "BgAbove") && isfinite(R.GOF.BgAbove) && R.GOF.BgAbove > 0
                flags(end+1) = "background outside its limits";
            end
            C.fitFlag.Text = strjoin(flags, "  ·  ");
            C.fitDetails.Enable = "on";
        end

        function clearFitSummary(obj, text)
            %CLEARFITSUMMARY  No fit for the spectrum on screen.
            if nargin < 2, text = "Not fitted yet"; end
            C = obj.App.Ctrl;
            C.fitSummary.Text = text;
            C.fitSummary.FontSize = 13;
            C.fitSummary.FontWeight = "normal";
            C.fitSummary.FontColor = [0.45 0.45 0.5];
            C.fitFlag.Text = "";
            C.fitDetails.Enable = "off";
        end

        function T = fitDetailsTable(obj, R)
            %FITDETAILSTABLE  Everything about one fit, as Quantity | Value.
            if nargin < 2, R = obj.App.FitResult; end
            g = R.GOF;
            q = ["Spectrum"; "R²"; "Adjusted R²"; "RMSE"; "χ² reduced"; ...
                 "AIC"; "BIC"; "Points"; "Free parameters"; "Solver"; ...
                 "Converged"; "Time (s)"];
            v = [R.Name; sprintf("%.6f", g.R2); sprintf("%.6f", g.adjR2); ...
                 sprintf("%.5g", g.RMSE); sprintf("%.5g", g.chi2red); ...
                 sprintf("%.5g", g.AIC); sprintf("%.5g", g.BIC); ...
                 string(g.nPoints); sprintf("%d of %d", g.nFree, R.Model.nParams); ...
                 R.Solver; string(R.Converged); sprintf("%.2f", R.Elapsed)];
            if any(R.AtBound)
                nm = R.paramNames;
                q(end+1) = "At a bound"; v(end+1) = strjoin(nm(R.AtBound), ", ");
            end
            if isfield(g, "BgAbove") && isfinite(g.BgAbove)
                q(end+1) = "Background outside its limits";
                v(end+1) = sprintf("%d point(s)", g.BgAbove);
            end
            if strlength(obj.RefineNote) > 0
                q(end+1) = "Refine"; v(end+1) = strtrim(obj.RefineNote);
            end
            T = table(q, v, VariableNames=["Quantity" "Value"]);
        end

        function showFitDetails(obj)
            %SHOWFITDETAILS  The full goodness of fit, in its own window.
            R = obj.App.FitResult;
            if isempty(R), return, end
            T = obj.fitDetailsTable(R);
            f = obj.App.own(raman.app.ui.window(Name="Fit details · " + R.Name, ...
                Position=RamanApp.fitToScreen([460 400])));
            movegui(f, "center");
            g = uigridlayout(f, [2 1]);
            g.RowHeight = {'1x', 30};
            t = uitable(g, Data=T, RowName={}, ColumnWidth={150, 'auto'});
            t.FontSize = 12;
            uibutton(g, Text="Close", ButtonPushedFcn=@(~,~) close(f));
        end

        % -----------------------------------------------------------------

        function refreshFitPlot(obj)
            if obj.later("refreshFitPlot"), return, end   % drawn when shown
            obj.syncSpectrumArrows();      % ◀ ▶ follow however the spectra came
            ax = obj.App.Ax.fit; rax = obj.App.Ax.fitResid;
            obj.App.updateFitStats();      % the status bar's chi^2 follows the plot
            % A zoom survives the redraw (a peak added, a fit run) as long as
            % it is the same spectrum over the same range.
            zoomed = obj.isZoomed();
            if zoomed, keep = struct('x', ax.XLim, 'y', ax.YLim, 'key', obj.HomeLim.key); end
            cla(ax); cla(rax);
            % The bound handles pin the limits so they cannot rescale the axes
            % as they are drawn; hand the axes back their automatic limits here.
            ax.XLimMode = "auto"; ax.YLimMode = "auto";
            s = obj.fitSpectrumNow();
            if isempty(s)
                title(ax, "No data loaded"); return
            end
            r = obj.fitRange();
            [x, y] = obj.fitData(s);

            hold(ax, "on")
            h = plot(ax, s.x, s.y, Color=[0.75 0.75 0.8], LineWidth=0.8);
            h.PickableParts = "none";
            h = plot(ax, x, y, "o", MarkerSize=3, ...
                MarkerEdgeColor=[0.35 0.35 0.4], LineWidth=0.5);
            h.PickableParts = "none";

            R = obj.App.FitResult;
            fitted = ~isempty(R) && obj.sameSpectrum(R, s);

            selT = obj.App.selectedTermIndex();
            obj.updateSelTermNote(selT);

            if obj.App.Model.nTerms > 0
                xf = linspace(min(x), max(x), max(600, numel(x)))';
                p = obj.App.Model.start();
                % Under "keep nothing" the grid still holds the start values,
                % but what was fitted is the thing to look at.
                if fitted && obj.showingKeptFit(), p = reshape(R.P, 1, []); end
                Yt = obj.App.Model.evalTerms(p, xf);
                total = sum(Yt, 2);
                % Peaks drawn on the background read against the data; drawn
                % on zero they sit at the foot of the axes, far from it. Each
                % peak keeps its own shape (see Model.displayTerms), and the
                % background is drawn once, as its own line.
                base = zeros(size(xf)); floors = zeros(size(Yt));
                onBg = obj.App.Ctrl.componentsOnBg.Value;
                if onBg
                    [Yt, base, floors] = obj.App.Model.displayTerms(Yt, xf);
                end
                isBg = obj.App.Model.kindMask("background");
                cmap = obj.termColours();
                % Click-to-seed is a mode: while it is on, a press anywhere on
                % the axes is meant to place a new peak, so the existing curves
                % must not intercept it by offering themselves for dragging.
                grabbable = obj.App.PeakUI.handOn();
                if selT > 0 && selT <= size(Yt,2)
                    % The selected term, filled and heavy, so the eye finds it
                    % straight away when its bounds are being moved.
                    c = cmap(selT,:);
                    if isBg(selT)
                        floorY = min(0, min(Yt(:,selT))) * ones(size(xf));
                    else
                        floorY = floors(:,selT);   % fill the peak, not the baseline
                    end
                    kk = isfinite(Yt(:,selT)) & isfinite(floorY);
                    % Nothing finite to fill (a term whose values are not
                    % numbers over this range): no fill, rather than an
                    % empty one that cannot be set up.
                    if nnz(kk) >= 2
                        h = fill(ax, [xf(kk); flipud(xf(kk))], ...
                            [Yt(kk,selT); flipud(floorY(kk))], c, ...
                            FaceAlpha=0.13, EdgeColor="none", Tag="termHighlight");
                        if ~isempty(h)
                            h.PickableParts = "none";
                            h.UserData = struct('term', selT);
                        end
                    end
                    h = plot(ax, xf, Yt(:,selT), LineWidth=2.4, Color=c, ...
                        Tag="termCurve");
                    if ~isempty(h)
                        h.PickableParts = "none";
                        h.UserData = struct('term', selT);
                        h.ContextMenu = obj.PlotMenu;
                        if grabbable, obj.App.attachPeakDrag(h, selT); end
                    end
                end
                if obj.App.Ctrl.showComponents.Value && size(Yt,2) > 1
                    for k = 1:size(Yt,2)
                        if k == selT, continue, end     % already drawn, heavy
                        % Every peak keeps its own colour, so the curves can
                        % be told apart and matched to the coloured term name
                        % in the table. Selecting a row emphasises that one by
                        % weight and fill, not by draining the colour out of
                        % all the others.
                        c = cmap(k,:); lw = 1.3; ls = "--";
                        if selT > 0, lw = 1.1; end
                        h = plot(ax, xf, Yt(:,k), LineStyle=ls, ...
                            LineWidth=lw, Color=c, Tag="termCurve");
                        h.PickableParts = "none";
                        h.UserData = struct('term', k);
                        h.ContextMenu = obj.PlotMenu;
                        if grabbable, obj.App.attachPeakDrag(h, k); end
                    end
                end
                if onBg && nnz(isBg) > 1
                    % The whole background, once: what the peaks stand on.
                    % (With a single background term it is that term's own
                    % curve, already drawn.)
                    h = plot(ax, xf, base, "-.", LineWidth=1.6, ...
                        Color=[0.30 0.30 0.36], Tag="bgTotal", ...
                        DisplayName="background (sum)");
                    h.PickableParts = "none";
                end
                col = [0.85 0.15 0.15];
                if ~fitted, col = [0.45 0.45 0.5]; end
                h = plot(ax, xf, total, LineWidth=1.8, Color=col, ...
                    Tag="modelTotal");
                h.PickableParts = "none";
            end
            hold(ax, "off")
            raman.app.ui.Theme.plotGrid(ax); box(ax, "on")
            ylabel(ax, raman.figures.yLabel(s.yUnit));
            % A little air either side of the fit range: the excluded data is
            % then visible as a shaded margin, and the two range edges sit
            % inside the axes where they can be grabbed rather than on the
            % border where they cannot.
            if all(isfinite(r))
                pad = max(0.10*diff(r), 0.03*(max(s.x) - min(s.x)));
                xlim(ax, r + [-pad pad]);
            end
            obj.App.drawRangeEdges("fit");
            obj.App.drawBoundHandles();
            key = obj.plotLabel(s) + "|" + strjoin(string(r), ",");
            obj.HomeLim = struct('x', ax.XLim, 'y', ax.YLim, 'key', key);
            if zoomed && keep.key == key
                ax.XLim = keep.x; ax.YLim = keep.y;
            end

            if fitted
                % The name and R^2 are already on the panel beside the plot;
                % the title only has to say which spectrum this is.
                title(ax, obj.plotLabel(s), Interpreter="none");
                hold(rax, "on")
                plot(rax, R.x, R.Residual, LineWidth=0.9, Color=[0.2 0.4 0.7]);
                yline(rax, 0, Color=[0.6 0.6 0.6]);
                hold(rax, "off")
            else
                title(ax, obj.plotLabel(s), Interpreter="none");
            end
            rlabel = "Residual";
            if ~fitted && obj.App.Model.nTerms > 0
                % Not fitted yet, but the panel still says something: how far
                % the model as it stands is from this spectrum. Dashed and
                % grey, so it is not mistaken for a fit residual.
                hold(rax, "on")
                plot(rax, x, y - obj.App.Model.eval(p, x), "--", ...
                    LineWidth=0.9, Color=[0.5 0.5 0.55]);
                yline(rax, 0, Color=[0.6 0.6 0.6]);
                hold(rax, "off")
                % Still a residual (of the start values, until there is a
                % fit) and it says so in the label like any other.
            end
            raman.app.ui.Theme.plotGrid(rax); box(rax, "on")
            ylabel(rax, rlabel);
            xlabel(rax, raman.figures.xLabel(s.xUnit));
            xlim(rax, xlim(ax));       % the two axes stay in step
        end

        function onFitAxesClick(obj, ev)
            %ONFITAXESCLICK  A press on the fit axes background: the start of
            %   a range drag, click-to-seed, picking up the curve nearest the
            %   press, or else a pan of the view. A double-click on empty
            %   space goes back to the whole range; the right button is the
            %   menu's (FILLPLOTMENU).
            sel = string(obj.App.Fig.SelectionType);
            if sel == "alt", return, end
            if obj.App.rangePickArmed("fit")
                obj.App.beginRangePick("fit", ev); return
            end
            if sel == "open"
                obj.homeView(); return
            end
            if ~obj.App.Ctrl.clickSeed.Value
                % Near a curve, not quite on it: pick that one up; otherwise
                % the press drags the view along.
                if obj.App.PeakUI.handOn() && obj.App.PeakUI.grabNearest(ev), return, end
                obj.beginPan();
                return
            end
            obj.addPeakAt(ev.IntersectionPoint(1), string(obj.App.Ctrl.clickShape.Value), ev);
        end

        function addPeakAt(obj, pos, shapeName, ev)
            %ADDPEAKAT  A new peak of SHAPENAME centred at POS, as tall as the
            %   data stands above what the model already accounts for there,
            %   as wide as fits the view (narrower when zoomed in).
            if nargin < 4, ev = []; end
            s = obj.fitSpectrumNow();
            if isempty(s), return, end
            [x, y] = obj.fitData(s);
            if pos < min(x) || pos > max(x), return, end

            % Height above whatever the model already accounts for, so a peak
            % added on top of a background is not seeded with the background.
            yHere = interp1(x, y, pos, "linear", "extrap");
            base = 0;
            if obj.App.Model.nTerms > 0
                base = obj.App.Model.eval(obj.App.Model.start(), pos);
            end
            height = yHere - base;
            span = max(x) - min(x);
            if obj.isZoomed(), span = min(span, diff(obj.App.Ax.fit.XLim)); end
            width = max(span/40, 4*median(abs(diff(x))));

            shape = raman.model.get(string(shapeName));
            if obj.wantsResolution(shape.Name)
                obj.askResolution(@() obj.addPeakAt(pos, shapeName, ev)); return
            end
            [p0, lb, ub] = raman.fit.seedPeak(shape, pos, height, width);
            try
                M = obj.App.Model.add(shape, P0=p0, Lower=lb, Upper=ub);
                obj.App.Model = obj.finishNewTerms(M, M.labels(end));
            catch ME
                uialert(obj.App.Fig, ME.message, "Could not add that peak");
                return
            end
            obj.App.FitResult = [];
            obj.App.refreshParamTable();
            obj.refreshFitPlot();
            obj.App.say("Added a %s at %.1f %s (height %.4g).", ...
                shape.Name, pos, s.xUnit, height);
        end

        % -----------------------------------------------------------------
        %  The mouse on the fit plot: pan, home, the right-click menu
        % -----------------------------------------------------------------
        function beginPan(obj)
            %BEGINPAN  A press on empty space: the view follows the mouse
            %   until it comes up. The residual plot follows sideways.
            ax = obj.App.Ax.fit; f = obj.App.Fig;
            pix = getpixelposition(ax, true);
            obj.Pan = struct('p0', f.CurrentPoint, 'x0', ax.XLim, 'y0', ax.YLim, ...
                'w', max(pix(3), 1), 'h', max(pix(4), 1), 'moved', false);
            f.WindowButtonMotionFcn = @(~,~) obj.movePan();
            f.WindowButtonUpFcn = @(~,~) obj.endPan();
        end

        function movePan(obj)
            P = obj.Pan;
            if isempty(P), return, end
            ax = obj.App.Ax.fit; f = obj.App.Fig;
            d = f.CurrentPoint - P.p0;                     % pixels
            if ~P.moved && hypot(d(1), d(2)) < 3, return, end
            obj.Pan.moved = true;
            if f.Pointer ~= "fleur", f.Pointer = "fleur"; end
            dx = -d(1) / P.w * diff(P.x0); dy = -d(2) / P.h * diff(P.y0);
            ax.XLim = P.x0 + dx; ax.YLim = P.y0 + dy;
            rax = obj.App.Ax.fitResid;
            if isgraphics(rax), rax.XLim = ax.XLim; end
            drawnow limitrate
        end

        function endPan(obj)
            f = obj.App.Fig;
            f.WindowButtonUpFcn = [];
            obj.Pan = [];
            f.Pointer = "arrow";
            obj.App.PeakUI.idle();          % the hand back over the plot
            if obj.App.PeakUI.handOn() && obj.App.PeakUI.overFitAxes(), f.Pointer = "hand"; end
        end

        function keepViewSoon(obj)
            %KEEPVIEWSOON  The zoomed view as it is now, put back a moment from
            %   now if something has reset it to the whole range meanwhile
            %   (MATLAB's double-click restore, on a peak clicked twice).
            if ~obj.isZoomed(), return, end
            ax = obj.App.Ax.fit; xl = ax.XLim; yl = ax.YLim;
            t = timer(StartDelay=0.35, ExecutionMode="singleShot", ...
                TimerFcn=@(~,~) back(), StopFcn=@(src,~) delete(src));
            start(t);
            function back()
                if ~isvalid(obj) || ~isgraphics(ax) || obj.isZoomed(), return, end
                ax.XLim = xl; ax.YLim = yl;
                rax = obj.App.Ax.fitResid;
                if isgraphics(rax), rax.XLim = xl; end
            end
        end

        function homeView(obj)
            %HOMEVIEW  The whole fit range again, as the plot was drawn.
            ax = obj.App.Ax.fit; H = obj.HomeLim;
            if isempty(H) || ~isgraphics(ax), return, end
            ax.XLim = H.x; ax.YLim = H.y;
            rax = obj.App.Ax.fitResid;
            if isgraphics(rax), rax.XLim = H.x; end
        end

        function C = termColours(obj)
            %TERMCOLOURS  One colour per term: the default sequence, with
            %   any chosen from the plot's menu (Colour...) in their place.
            M = obj.App.Model;
            C = lines(max(M.nTerms, 1));
            if isempty(obj.TermColors) || ~isa(obj.TermColors, "containers.Map"), return, end
            labs = M.labels;
            for k = 1:M.nTerms
                if isKey(obj.TermColors, char(labs(k))), C(k,:) = obj.TermColors(char(labs(k))); end
            end
        end

        function t = termAt(obj, x, y)
            %TERMAT  The term whose curve passes nearest (X, Y) on the fit
            %   plot, within about 30 pixels; 0 if none.
            t = 0;
            ax = obj.App.Ax.fit;
            pix = getpixelposition(ax);
            perPix = diff(ax.YLim) / max(pix(4), 1);
            best = Inf;
            for h = reshape(findobj(ax, Tag="termCurve"), 1, [])
                xd = h.XData; yd = h.YData;
                if isempty(xd) || x < min(xd) || x > max(xd), continue, end
                d = abs(interp1(xd, yd, x) - y) / perPix;
                if d < best, best = d; t = h.UserData.term; end
            end
            if best > 30, t = 0; end
        end

        function fillPlotMenu(obj, cm, cp)
            %FILLPLOTMENU  The right-click menu, for where it was opened: on
            %   a peak (or a background), that term; remove it, fix or free
            %   each of its parameters, its colour; anywhere, add a peak here.
            delete(cm.Children);
            ax = obj.App.Ax.fit;
            if nargin < 3, cp = ax.CurrentPoint(1, 1:2); end     % where it was opened
            M = obj.App.Model;
            t = obj.termAt(cp(1), cp(2));
            if t > 0
                lab = M.labels(t); T = M.Terms(t);
                uimenu(cm, Text=lab + ", a " + T.Comp.Name, Enable="off");
                uimenu(cm, Text="Remove " + lab, MenuSelectedFcn=@(~,~) obj.removeTerm(lab));
                % One line per parameter, what it is, its symbol and value;
                % ticked when it is held fixed, a click switches it.
                fx = uimenu(cm, Text="Fix (ticked) or free");
                names = T.Comp.paramNames;
                vars = string(T.Comp.Params.Properties.VariableNames);
                for p = 1:numel(names)
                    what = "";
                    if ismember("Description", vars)
                        what = strtrim(string(T.Comp.Params.Description(p)));
                        what = regexprep(what, "\s*[\(\[].*$", "");      % no unit notes
                        if strlength(what) > 30, what = extractBefore(what, 28) + "..."; end
                        if strlength(what) > 0
                            what = upper(extractBefore(what, 2)) + extractAfter(what, 1);
                        end
                    end
                    sym = raman.app.ui.Theme.paramLabel(names(p));
                    txt = sprintf("%s = %.5g", sym, T.P0(p));
                    if strlength(what) > 0, txt = what + "     " + txt; end
                    uimenu(fx, Text=txt, Checked=matlab.lang.OnOffSwitchState(T.Fixed(p)), ...
                        MenuSelectedFcn=@(~,~) obj.setFixed(lab, names(p), ~T.Fixed(p)));
                end
                uimenu(fx, Text="Fix all", Separator="on", ...
                    MenuSelectedFcn=@(~,~) obj.setFixed(lab, names, true));
                uimenu(fx, Text="Free all", MenuSelectedFcn=@(~,~) obj.setFixed(lab, names, false));
                uimenu(cm, Text="Colour...", MenuSelectedFcn=@(~,~) obj.chooseColour(lab));
            end
            if ~isempty(obj.fitSpectrumNow())
                % One entry: the shape chosen under Peak first (ticked), then
                % the others.
                shape = string(obj.App.Ctrl.peakList.Value);
                sub = uimenu(cm, Text=sprintf("Add a peak here (at %.4g)", cp(1)), ...
                    Separator=matlab.lang.OnOffSwitchState(t > 0));
                shapes = string(obj.App.Ctrl.peakList.Items);
                shapes = [shape, shapes(shapes ~= shape)];
                for nm = reshape(shapes, 1, [])
                    uimenu(sub, Text=nm, Checked=matlab.lang.OnOffSwitchState(nm == shape), ...
                        MenuSelectedFcn=@(~,~) obj.addPeakAt(cp(1), nm));
                end
            end
            if obj.isZoomed()
                uimenu(cm, Text="Whole range", Separator="on", ...
                    MenuSelectedFcn=@(~,~) obj.homeView());
            end
        end

        function setFixed(obj, label, names, tf)
            %SETFIXED  Fix (TF true) or free parameters NAMES of term LABEL.
            M = obj.App.Model;
            for nm = reshape(string(names), 1, [])
                M = M.setParam(label + "." + nm, Fixed=tf);
            end
            obj.App.Model = M;
            obj.App.refreshParamTable();
            obj.refreshFitPlot();
            what = "Fixed"; if ~tf, what = "Freed"; end
            obj.App.say("%s %s: %s.", what, label, strjoin(string(names), ", "));
        end

        function chooseColour(obj, label)
            %CHOOSECOLOUR  The colour term LABEL is drawn in on the fit plot.
            C = obj.termColours();
            k = find(obj.App.Model.labels == label, 1);
            c0 = [0 0.45 0.74]; if ~isempty(k), c0 = C(k,:); end
            c = uisetcolor(c0, "Colour of " + label);
            figure(obj.App.Fig);
            if isequal(c, 0), return, end
            if isempty(obj.TermColors) || ~isa(obj.TermColors, "containers.Map")
                obj.TermColors = containers.Map("KeyType", "char", "ValueType", "any");
            end
            obj.TermColors(char(label)) = c;
            obj.refreshFitPlot();
        end

        % -----------------------------------------------------------------
        %  Bounds on the plot
        %
        %  The parameter grid says which parameter is in focus; these draw its
        %  Lower and Upper on the fit axes as two markers you can drag, and
        %  write the dragged value back into the model when the mouse is let
        %  go. What a bound *looks* like depends on what the parameter means:
        %  a centre is a vertical line at the bound itself, a width is a
        %  vertical line at the half-maximum edge it would allow, and a height
        %  is a horizontal line at the top of the peak it would allow. That
        %  mapping is read off the component's own parameter table, so a
        %  component you wrote yourself gets the same handles.
        % -----------------------------------------------------------------

        function s = plotLabel(~, s)
            %PLOTLABEL  What the fit plot is titled: the value the series runs
            %   in; "11 K", "4.2 GPa", or the spectrum's name without one.
            for v = ["Temperature" "Pressure" "Field" "Position" "Time"]
                val = s.getMeta(v, NaN);
                if isnumeric(val) && isscalar(val) && isfinite(val)
                    unit = struct('Temperature', "K", 'Pressure', "GPa", ...
                        'Field', "T", 'Position', "um", 'Time', "s").(v);
                    s = string(sprintf("%g %s", val, unit));
                    return
                end
            end
            s = string(s.name);
        end

        function [T, txt] = fitDataTable(obj)
            %FITDATATABLE  The fit plot as columns: x, data, one column per
            %   component, the total and the residual, on the measured points
            %   of the fit range so every column lines up row for row.
            %
            %   The components are what the plot shows: standing on the
            %   background when "on background" is ticked, from zero when it
            %   is not. TXT is the same table as tab-separated text with a
            %   header row.
            T = table(); txt = "";
            s = obj.fitSpectrumNow();
            M = obj.App.Model;
            if isempty(s), return, end
            R = obj.App.FitResult;
            fitted = ~isempty(R) && obj.sameSpectrum(R, s);
            if fitted
                x = R.x(:); y = R.y(:); p = reshape(R.P, 1, []);
                if numel(p) ~= M.nParams, M = R.Model; end
            else
                [x, y] = obj.fitData(s); x = x(:); y = y(:);
                p = M.start();
            end

            T.x = x;
            T.data = y;
            if M.nTerms > 0
                Yt = M.evalTerms(p, x);
                total = sum(Yt, 2);
                % Copied for pasting into Origin or Excel: every column at
                % every x, so the stacked form, not the drawn one.
                if obj.App.Ctrl.componentsOnBg.Value
                    Yt = M.displayTerms(Yt, x, Mode="stacked");
                end
                names = obj.App.peakName(M.labels);
                for k = 1:M.nTerms
                    T.(sprintf("c%d", k)) = Yt(:,k);
                end
                T.fit = total;
                T.residual = y - total;
                T.Properties.VariableNames = ["x" "data" ...
                    matlab.lang.makeUniqueStrings(cellstr(names), {'x','data','fit','residual'}) ...
                    "fit" "residual"];
            end

            head = strjoin(string(T.Properties.VariableNames), char(9));
            body = compose(strjoin(repmat("%.10g", 1, width(T)), char(9)), T{:,:});
            txt = strjoin([head; body], newline);
        end

        function copyParams(obj)
            %COPYPARAMS  Every parameter on the clipboard, tab separated with
            %   a header row: Term, Name, Parameter, Value, Std error (when
            %   this spectrum has been fitted with this model), Lower, Upper,
            %   Fixed.
            M = obj.App.Model;
            if M.nTerms == 0
                uialert(obj.App.Fig, "Add a peak or a background first.", "Nothing to copy");
                return
            end
            R = obj.App.FitResult;
            se = [];
            if ~isempty(R) && obj.sameSpectrum(R, obj.fitSpectrumNow()) && ...
                    isequal(R.Model.paramNames, M.paramNames) && numel(R.SE) == numel(M.paramNames)
                se = R.SE;
            end
            g = @(v) string(sprintf("%.10g", v));
            head = ["Term" "Name" "Parameter" "Value"];
            if ~isempty(se), head(end+1) = "Std error"; end
            lines = strjoin([head "Lower" "Upper" "Fixed"], char(9));
            k = 0;
            for t = 1:M.nTerms
                T = M.Terms(t);
                pn = reshape(string(T.Comp.paramNames), 1, []);
                for p = 1:numel(pn)
                    k = k + 1;
                    r = [string(T.Label), obj.App.peakName(T.Label), pn(p), g(T.P0(p))];
                    if ~isempty(se), r(end+1) = g(se(k)); end %#ok<AGROW>
                    fx = "no"; if T.Fixed(p), fx = "yes"; end
                    r = [r, g(T.Lower(p)), g(T.Upper(p)), fx]; %#ok<AGROW>
                    lines(end+1) = strjoin(r, char(9)); %#ok<AGROW>
                end
            end
            clipboard("copy", char(strjoin(lines, newline)));
            extra = "";
            if ~isempty(se), extra = " with their standard errors"; end
            obj.App.say("Copied %d parameters of %d terms%s to the clipboard.", k, M.nTerms, extra);
        end

        function copyFitData(obj)
            %COPYFITDATA  Put the fit plot's numbers on the clipboard.
            [T, txt] = obj.fitDataTable();
            if isempty(T) || height(T) == 0
                uialert(obj.App.Fig, "Load a spectrum first.", "Nothing to copy");
                return
            end
            clipboard("copy", char(txt));
            what = "start values";
            R = obj.App.FitResult;
            s = obj.fitSpectrumNow();
            if ~isempty(R) && obj.sameSpectrum(R, s), what = "fit"; end
            obj.App.say("Copied %d rows x %d columns (%s, %s) to the clipboard.", ...
                height(T), width(T), obj.plotLabel(s), what);
        end

        function popOutFit(obj)
            %POPOUTFIT  The current fit in an ordinary figure, for saving.
            if isempty(obj.App.FitResult)
                uialert(obj.App.Fig, "Fit a spectrum first.", "No fit");
                return
            end
            % A RamanSuite window (its icon on it), closed with the app.
            f = obj.App.own(raman.app.ui.window(Name="Fit · " + string(obj.App.FitResult.Name), ...
                Position=RamanApp.fitToScreen([900 620]), Color="w"));
            movegui(f, "center");
            tl = tiledlayout(f, 4, 1, TileSpacing="tight", Padding="compact");
            obj.App.FitResult.plot(Axes=nexttile(tl, 1, [3 1]), ResidualAxes=nexttile(tl, 4));
        end

        % -----------------------------------------------------------------

        function showCustomComponent(obj, kind)
            %SHOWCUSTOMCOMPONENT  The custom function builder: a component of
            %   your own, from a formula. Its name and kind; the expression,
            %   shown as mathematics as it is typed and checked; one row per
            %   parameter it uses (value and bounds) with a slider each; and
            %   the curve it draws, live. Add to library makes it one of the
            %   components.
            %
            %   With no argument the three spectral kinds are offered, so a
            %   background of your own is written here exactly as a peak is.
            %   The Physics stage calls it with "trend" to write a temperature
            %   dependence; the kind is then fixed.
            arguments
                obj
                kind (1,1) string = ""
            end
            th = raman.app.ui.Theme.colors();
            f = obj.App.own(raman.app.ui.window(Name="Custom function builder", ...
                Position=RamanApp.fitToScreen([1020 720]), Color=th.Workspace));
            movegui(f, "center");
            g = uigridlayout(f, [4 1], Padding=[12 10 12 12], RowSpacing=8, ...
                BackgroundColor=th.Workspace);
            g.RowHeight = {50, 156, '1x', 34};

            % ---- its name and kind ----
            top = uigridlayout(g, [2 2], Padding=[0 0 0 0], RowSpacing=3, ColumnSpacing=12, ...
                BackgroundColor=th.Workspace);
            top.RowHeight = {18, 28}; top.ColumnWidth = {'1x', '1x'};
            uilabel(top, Text="Function name", FontWeight="bold");
            uilabel(top, Text="Category", FontWeight="bold");
            nameF = uieditfield(top, Value="myBackground");
            kindF = uidropdown(top, Items={'Background', 'Peak', 'Continuum', 'Trend'}, ...
                ItemsData={'background', 'peak', 'continuum', 'trend'});

            % ---- the expression, as typed and as mathematics ----
            ec = raman.app.ui.Card(g, "Mathematical expression", App=obj.App, Undock=false, Fold="none");
            ec.addTool("Syntax help", @() obj.builderSyntax(f), Icon="help", ...
                Tooltip="How to write the expression");
            eg = uigridlayout(ec.Body, [3 1], Padding=[10 8 10 6], RowSpacing=4);
            eg.RowHeight = {30, '1x', 18};
            exprF = uieditfield(eg, Value="A*exp(-x/tau) + c0", FontName="Consolas", FontSize=14);
            texL = uilabel(eg, Text="", Interpreter="latex", FontSize=17, ...
                HorizontalAlignment="center");
            msg = uilabel(eg, Text="", FontSize=11);

            % ---- its parameters, and the curve it draws ----
            mid = uigridlayout(g, [1 2], Padding=[0 0 0 0], ColumnSpacing=8, ...
                BackgroundColor=th.Workspace);
            mid.ColumnWidth = {'1x', '1.15x'};
            pc = raman.app.ui.Card(mid, "Parameters", App=obj.App, Undock=false, Fold="none");
            pg = uigridlayout(pc.Body, [2 1], Padding=[8 6 8 8], RowSpacing=6);
            pg.RowHeight = {132, '1x'};
            tbl = uitable(pg, ColumnName={'Parameter', 'Initial', 'Min', 'Max'}, ...
                ColumnEditable=[false true true true], RowName={}, ...
                ColumnWidth={'1x', '1x', '1x', '1x'}, Data=cell(0, 4));
            tuner = raman.app.ui.ParamTuner(pg, ShowLock=false);
            vc = raman.app.ui.Card(mid, "Live preview", App=obj.App, Undock=false, Fold="none");
            vg = uigridlayout(vc.Body, [2 1], Padding=[6 4 8 6], RowSpacing=4);
            vg.RowHeight = {'1x', 26};
            ax = uiaxes(vg);
            xr = uigridlayout(vg, [1 5], Padding=[0 0 0 0], ColumnSpacing=6);
            xr.ColumnWidth = {'fit', 90, 'fit', 90, '1x'};
            uilabel(xr, Text="Range");
            x0 = [0 1000];
            s = obj.fitSpectrumNow();
            if ~isempty(s), x0 = [floor(s.xRange(1)) ceil(s.xRange(2))]; end
            loF = uieditfield(xr, "numeric", Value=x0(1));
            uilabel(xr, Text="to");
            hiF = uieditfield(xr, "numeric", Value=x0(2));

            % ---- add it ----
            b = uigridlayout(g, [1 3], Padding=[0 0 0 0], ColumnSpacing=8, ...
                BackgroundColor=th.Workspace);
            b.ColumnWidth = {'1x', 96, 140};
            uilabel(b, Text="");
            uibutton(b, Text="Cancel", ButtonPushedFcn=@(~,~) close(f));
            D = struct('fig', f, 'name', nameF, 'kind', kindF, 'formula', exprF, ...
                'table', tbl, 'msg', msg, 'tex', texL, 'ax', ax, 'tuner', tuner, ...
                'lo', loF, 'hi', hiF);
            uibutton(b, Text="Add to library", FontWeight="bold", Icon=raman.app.ui.Theme.icon("plus", "on"), ...
                BackgroundColor=th.Accent, FontColor=[1 1 1], ...
                ButtonPushedFcn=@(~,~) obj.customComponent(D, true));

            start = {'A', 500, 0, Inf; 'tau', 150, 1, Inf; 'c0', 20, -Inf, Inf};
            if strlength(kind) > 0
                kindF.Value = char(kind);
                kindF.Enable = "off";
            end
            if kind == "trend"
                f.Name = "New trend model";
                nameF.Value = "myTrend";
                exprF.Value = "w0 - A*exp(-Ea/(8.617e-5*x))";
                start = {'w0', 500, 0, Inf; 'A', 20, 0, Inf; 'Ea', 0.05, 0, 5};
                loF.Value = 1; hiF.Value = 300;
            end
            tbl.Data = start;

            % Everything follows the formula and the values as they change:
            % the table gains or loses rows, the mathematics and the check
            % are rewritten, the curve redrawn.
            exprF.ValueChangingFcn = @(~, ev) obj.builderChanged(D, ev.Value, true);
            exprF.ValueChangedFcn  = @(src, ~) obj.builderChanged(D, src.Value, true);
            tbl.CellEditCallback = @(~,~) obj.builderChanged(D, exprF.Value, false);
            loF.ValueChangedFcn = @(~,~) obj.builderChanged(D, exprF.Value, false);
            hiF.ValueChangedFcn = @(~,~) obj.builderChanged(D, exprF.Value, false);
            kindF.ValueChangedFcn = @(~,~) obj.builderChanged(D, exprF.Value, false);
            tuner.OnChange = @(name, field, v, final) obj.builderTuned(D, name, field, v, final);
            obj.builderChanged(D, exprF.Value, true);
            obj.CustomDlg = D;
        end

        function builderChanged(obj, D, formula, retable)
            %BUILDERCHANGED  The formula or a value changed: the table (when
            %   the formula did), the mathematics, the check, the cards and
            %   the curve.
            if ~isgraphics(D.fig), return, end
            if retable, obj.syncParamTable(D, formula); end
            obj.builderPreview(D, formula, true);
        end

        function builderTuned(obj, D, name, field, v, final)
            %BUILDERTUNED  A parameter's slider or box moved: into the table,
            %   and the curve follows (the cards are left alone while a slider
            %   is held, or the drag would be lost).
            data = D.table.Data;
            k = find(string(data(:, 1)) == name, 1);
            if isempty(k), return, end
            switch field
                case {"Slide", "Value"}, data{k, 2} = v;
                case "Lower", data{k, 3} = v;
                case "Upper", data{k, 4} = v;
                otherwise, return
            end
            D.table.Data = data;
            obj.builderPreview(D, string(D.formula.Value), field ~= "Slide" || final);
        end

        function builderPreview(obj, D, formula, cards)
            %BUILDERPREVIEW  The expression as mathematics, whether it works,
            %   and the curve it draws over the range.
            data = D.table.Data;
            names = string(data(:, 1))';
            D.tex.Text = raman.app.ui.Formula.ofExpression(formula, names, "f(x)");
            vals = zeros(size(data, 1), 3);
            for i = 1:size(data, 1)
                vals(i, :) = [obj.cellNumber(data{i, 2}) obj.cellNumber(data{i, 3}) obj.cellNumber(data{i, 4})];
            end
            ok = ~isempty(names) && all(isfinite(vals(:, 1)));
            y = []; x = [];
            if ok
                try
                    c = raman.model.fromExpression(string(D.kind.Value), "preview", string(formula), ...
                        Params=names, Defaults=vals(:, 1)', ...
                        Lower=min(vals(:, 2), vals(:, 1))', Upper=max(vals(:, 3), vals(:, 1))');
                    lo = D.lo.Value; hi = D.hi.Value; if ~(hi > lo), hi = lo + 1; end
                    x = linspace(lo, hi, 600)';
                    y = c.eval(vals(:, 1)', x);
                    if ~all(isfinite(y)), error("raman:app:notFinite", "The expression is not finite everywhere on this range."); end
                catch ME
                    ok = false; err = string(ME.message);
                end
            elseif isempty(names)
                err = "The expression has no parameters yet.";
            else
                err = "Every initial value must be a number.";
            end
            if ok
                D.msg.Text = sprintf("✓  Valid expression,  %d %s", numel(names), ...
                    raman.app.ui.Theme.plural(numel(names), "parameter", "parameters"));
                D.msg.FontColor = [0.16 0.55 0.30];
                h = findobj(D.ax, Tag="builderCurve");
                if isempty(h)
                    cla(D.ax);
                    plot(D.ax, x, y, LineWidth=2, Color=raman.app.ui.Theme.colors().Accent, Tag="builderCurve");
                    xlabel(D.ax, raman.figures.xLabel("cm^-1")); ylabel(D.ax, "Intensity (a.u.)");
                    raman.app.ui.Theme.plotGrid(D.ax); box(D.ax, "on");
                else
                    set(h(1), XData=x, YData=y);
                end
            else
                D.msg.Text = "✗  " + err;
                D.msg.FontColor = [0.75 0.20 0.15];
            end
            if cards
                C = struct('name', {}, 'symbol', {}, 'what', {}, 'value', {}, 'lower', {}, ...
                    'upper', {}, 'fixed', {}, 'tmin', {}, 'tmax', {});
                for i = 1:numel(names)
                    v = vals(i, 1); if ~isfinite(v), continue, end
                    sp = 0.5 * abs(v); if sp == 0, sp = 1; end
                    a = v - 2*sp; bb = v + 2*sp;
                    if isfinite(vals(i, 2)) && vals(i, 2) > a, a = vals(i, 2); end
                    if isfinite(vals(i, 3)) && vals(i, 3) < bb, bb = vals(i, 3); end
                    if ~(bb > a), a = v - 1; bb = v + 1; end
                    C(end+1) = struct('name', char(names(i)), 'symbol', char(names(i)), 'what', '', ...
                        'value', v, 'lower', vals(i, 2), 'upper', vals(i, 3), 'fixed', false, ...
                        'tmin', a, 'tmax', bb); %#ok<AGROW>
                end
                D.tuner.update(C);
            end
        end

        function builderSyntax(~, f)
            %BUILDERSYNTAX  How to write an expression, briefly.
            uialert(f, sprintf(['Write f(x) in MATLAB syntax with x as the variable:\n\n' ...
                '   A*exp(-x/tau) + c0\n   A./(1 + ((x - xc)/w).^2)\n   a0 + a1*x + a2*x^2\n\n' ...
                'Every other name is a parameter (a row of the table). ' ...
                'Functions: exp, log, sqrt, sin, cos, tanh, abs, ... ' ...
                '* / ^ work element by element. Greek names (tau, Gamma, ...) are shown as letters.']), ...
                "Syntax", Icon="info");
        end

        function syncParamTable(~, D, formula)
            %SYNCPARAMTABLE  One row per parameter of FORMULA, in the order the
            %   symbols first appear, keeping the values of rows that survive.
            try
                p = raman.model.symbolsIn(string(formula));
            catch ME
                D.msg.Text = ME.message;
                return
            end
            % Every row ever shown is remembered by name, so typing through a
            % symbol on the way to another (t, ta, tau) cannot cost the
            % values already entered for tau.
            seen = D.table.UserData;
            if ~isa(seen, "containers.Map")
                seen = containers.Map("KeyType", "char", "ValueType", "any");
                D.table.UserData = seen;
            end
            old = D.table.Data;
            for k = 1:size(old, 1), seen(char(old{k, 1})) = old(k, :); end
            rows = cell(numel(p), 4);
            for k = 1:numel(p)
                key = char(p(k));
                if isKey(seen, key)
                    rows(k, :) = seen(key);
                else
                    rows(k, :) = {key, 1, -Inf, Inf};
                end
            end
            D.table.Data = rows;
            if isempty(p)
                D.msg.Text = "The formula has no parameters yet.";
            else
                D.msg.Text = "";
            end
        end

        function v = cellNumber(~, c)
            %CELLNUMBER  A table cell as a number: "inf", "-Inf" and "1e3"
            %   typed as text all work; anything else is NaN.
            if isnumeric(c) && isscalar(c), v = double(c);
            elseif ischar(c) || isstring(c), v = str2double(strtrim(string(c)));
            else, v = NaN;
            end
        end

        function customComponent(obj, D, register)
            %CUSTOMCOMPONENT  Build the component the dialog describes, then
            %   preview it or add it to the library.
            msg = D.msg;
            msg.Text = "";              % last time's complaint is not this time's
            data = D.table.Data;
            if isempty(data)
                msg.Text = "The formula has no parameters yet.";
                return
            end
            names = string(data(:, 1));
            vals = cellfun(@obj.cellNumber, data(:, 2:4));
            [r, c] = find(isnan(vals), 1);
            if ~isempty(r)
                cols = ["Value" "Lower" "Upper"];
                msg.Text = sprintf("%s of %s is not a number.", cols(c), names(r));
                return
            end
            bad = find(vals(:,2) > vals(:,3), 1);
            if ~isempty(bad)
                msg.Text = sprintf("Lower is above Upper for %s.", names(bad));
                return
            end
            bad = find(vals(:,1) < vals(:,2) | vals(:,1) > vals(:,3), 1);
            if ~isempty(bad)
                msg.Text = sprintf("The value of %s lies outside its bounds.", names(bad));
                return
            end
            f = D.fig;
            try
                c = raman.model.fromExpression(string(D.kind.Value), ...
                    string(D.name.Value), string(D.formula.Value), ...
                    Defaults = vals(:,1)', Lower = vals(:,2)', Upper = vals(:,3)');
            catch ME
                msg.Text = ME.message;
                return
            end
            if ~register
                fh = obj.App.own(raman.app.ui.window(Color="w", Name="Component preview", ...
                    Position=RamanApp.fitToScreen([640 440])));
                movegui(fh, "center");
                x = linspace(1, 1000, 800)';
                s = obj.fitSpectrumNow();
                if ~isempty(s), x = linspace(s.xRange(1), s.xRange(2), 800)'; end
                pa = uiaxes(uigridlayout(fh, [1 1]));
                plot(pa, x, c.eval(c.initial(), x), LineWidth=1.4);
                xlabel(pa, "Raman shift (cm^{-1})"); ylabel(pa, "Intensity (a.u.)");
                title(pa, sprintf("%s [%s]", c.Name, c.Kind), Interpreter="none");
                grid(pa, "on"); box(pa, "on");
                return
            end
            raman.model.register(c);
            close(f);
            if c.Kind == "trend"
                obj.App.refreshTrendList();
                obj.App.Ctrl.phTrend.Value = char(c.Name);
            else
                obj.refreshComponentList();
                obj.App.Ctrl.(obj.pickerFor(c.Kind)).Value = char(c.Name);
            end
            obj.App.say("Registered '%s' (%s) with parameters %s. It is available " + ...
                "for this session; raman.model.exportPlugin makes it permanent.", ...
                c.Name, c.Kind, strjoin(c.paramNames, ", "));
        end

        % -----------------------------------------------------------------

        function showFitResults(obj)
            %SHOWFITRESULTS  The batch results as tables, plus a trend plot.
            if isempty(obj.App.Fits)
                if isempty(obj.App.FitResult)
                    uialert(obj.App.Fig, "Run a fit first.", "No results");
                    return
                end
                f = obj.App.own(raman.app.ui.window(Name="Fit result", Position=[220 220 900 480]));
                g = uigridlayout(f, [2 1]);
                g.RowHeight = {'1x', '1x'};
                raman.app.ui.HtmlTable(g, Data=shownParams(obj.App.FitResult.paramTable()), ...
                    Title="Parameters", App=obj.App);
                raman.app.ui.HtmlTable(g, Data=obj.App.FitResult.peakTable(), ...
                    Title="Peaks", App=obj.App);
                return
            end

            F = obj.App.Fits;
            f = obj.App.own(raman.app.ui.window(Name="Fit results · " + F.Name, ...
                Position=[180 160 1060 620]));
            g = uigridlayout(f, [2 1]);
            g.RowHeight = {'1x', 34};
            tg = uitabgroup(g);

            t1 = uitab(tg, Title="Goodness of fit");
            g1 = uigridlayout(t1, [1 1]);
            raman.app.ui.HtmlTable(g1, Data=F.gofTable(), ...
                Title="Goodness of fit", App=obj.App);

            t2 = uitab(tg, Title="Peaks");
            g2 = uigridlayout(t2, [1 1]);
            raman.app.ui.HtmlTable(g2, Data=F.peakTable(), ...
                Title="Peaks", App=obj.App);

            t3 = uitab(tg, Title="All parameters");
            g3 = uigridlayout(t3, [1 1]);
            raman.app.ui.HtmlTable(g3, Data=shownParams(F.paramTable()), ...
                Title="All parameters", App=obj.App);

            t4 = uitab(tg, Title="Trend");
            g4 = uigridlayout(t4, [2 1]);
            g4.RowHeight = {30, '1x'};
            top = uigridlayout(g4, [1 6], Padding=[0 0 0 0]);
            top.ColumnWidth = {44, '1x', 62, '1x', 62, '1x'};
            uilabel(top, Text="Term");
            terms = F.Template.labels(F.Template.kindMask("peak"));
            if isempty(terms), terms = F.Template.labels; end
            obj.App.Ctrl.trendTerm = uidropdown(top, Items=cellstr(terms), ...
                ValueChangedFcn=@(~,~) obj.updateTrendPlot());
            uilabel(top, Text="Quantity");
            obj.App.Ctrl.trendQty = uidropdown(top, ...
                Items={'Centre','FWHM','Height','Area'}, ...
                ValueChangedFcn=@(~,~) obj.updateTrendPlot());
            uilabel(top, Text="Against");
            numVars = string.empty(1,0);
            G = F.gofTable();
            for v = string(G.Properties.VariableNames)
                if isnumeric(G.(v)) && numel(unique(G.(v)(isfinite(G.(v))))) > 1 && ...
                        ~ismember(v, ["R2" "adjR2" "RMSE" "chi2red" "AIC" "BIC" ...
                                      "nFree" "AtBound" "Seconds"])
                    numVars(end+1) = v; %#ok<AGROW>
                end
            end
            if isempty(numVars), numVars = "Index"; end
            obj.App.Ctrl.trendVar = uidropdown(top, Items=cellstr(numVars), ...
                ValueChangedFcn=@(~,~) obj.updateTrendPlot());
            obj.App.Ax.trend = uiaxes(g4);
            obj.App.Ax.trend.Layout.Row = 2;
            obj.updateTrendPlot();

            b = uigridlayout(g, [1 3], Padding=[0 0 0 0], ColumnSpacing=6);
            b.Layout.Row = 2;
            uibutton(b, Text="Save CSVs...", ButtonPushedFcn=@(~,~) obj.exportFits());
            uibutton(b, Text="Send tables to workspace", ...
                ButtonPushedFcn=@(~,~) obj.fitsToWorkspace());
            uibutton(b, Text="Close", ButtonPushedFcn=@(~,~) close(f));
        end

        function updateTrendPlot(obj)
            if isempty(obj.App.Fits) || ~isfield(obj.App.Ax, "trend") || ...
                    ~isgraphics(obj.App.Ax.trend)
                return
            end
            ax = obj.App.Ax.trend;
            cla(ax);
            try
                obj.App.Fits.trend(string(obj.App.Ctrl.trendTerm.Value), ...
                    string(obj.App.Ctrl.trendQty.Value), ...
                    Against=string(obj.App.Ctrl.trendVar.Value), Axes=ax);
            catch ME
                title(ax, ME.message, Interpreter="none");
            end
        end

        function exportFits(obj)
            %EXPORTFITS  Write the result tables beside the data.
            if isempty(obj.App.Fits) && isempty(obj.App.FitResult)
                uialert(obj.App.Fig, "Run a fit first.", "Nothing to export");
                return
            end
            start = obj.App.Ctrl.folder.Value;
            if strlength(start) == 0 || ~isfolder(start), start = pwd; end
            d = uigetdir(start, "Where should the fit results go?");
            figure(obj.App.Fig);
            if isequal(d, 0), return, end
            try
                if ~isempty(obj.App.Fits)
                    files = obj.App.Fits.write(string(d));
                else
                    files = string(fullfile(d, "fit_params.csv"));
                    writetable(obj.App.FitResult.paramTable(), files(1));
                    f2 = string(fullfile(d, "fit_peaks.csv"));
                    writetable(obj.App.FitResult.peakTable(), f2);
                    files(end+1) = f2;
                end
            catch ME
                uialert(obj.App.Fig, ME.message, "Export failed");
                return
            end
            obj.App.say("Wrote %d file(s) to %s", numel(files), d);
        end

        function fitsToWorkspace(obj)
            %FITSTOWORKSPACE  Hand the tables to the command line to work on.
            if isempty(obj.App.Fits), return, end
            assignin("base", "fitSeries", obj.App.Fits);
            assignin("base", "fitPeaks", obj.App.Fits.peakTable());
            assignin("base", "fitGOF", obj.App.Fits.gofTable());
            obj.App.say("Workspace: fitSeries, fitPeaks, fitGOF.");
        end

        % =================================================================
        %  Stage 4 : Peaks, actions
        % =================================================================
    end
end

function v = ifelse(c, a, b)
if c, v = a; else, v = b; end
end

function T = shownParams(T)
%SHOWNPARAMS  A parameter table as read on screen: xc is x_c.
v = string(T.Properties.VariableNames);
if ismember("Parameter", v)
    T.Parameter = raman.app.ui.Theme.paramLabel(T.Parameter);
end
T.Properties.VariableNames = cellstr(regexprep(v, "(^|_)xc$", "$1x_c"));
end
