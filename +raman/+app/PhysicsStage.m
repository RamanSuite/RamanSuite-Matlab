classdef PhysicsStage < raman.app.Stage
%PHYSICSSTAGE  Stage 5: what the fitted numbers say about the physics.
%
%   Three tabs on the left, one result (plot, report) on the right:
%
%     Klemens          a phonon's shift or width against temperature, by
%                      three-phonon decay, three plus four, or both compared
%     Spectral weight  the area of any number of regions of the spectra
%                      (trapezoidal integration), each fitted with a power
%                      law or any model, and all of them saved
%     Your analysis    every table the suite has made; peak parameters,
%                      spectral weights, fit quality, the variables, to
%                      plot, combine into new columns and fit with any model
%                      you write
%
%   See also RamanApp, raman.physics.anharmonic, raman.physics.spectralWeight,
%            raman.physics.trendFit

    properties
        % w0 from the last successful shift fit, and the peak it came from;
        % a width fit of the same peak needs it.
        ShiftOmega0 (1,1) double = NaN
        ShiftOmega0Term (1,1) string = ""
        Grid                    % the Klemens tab's grid (rows shown/hidden)
        RowH0 = {}
        LeftGrid                % inputs card above, fitted numbers below
        RowOf struct = struct()
        Tabs                    % the uitabgroup
        KlemensFits = {}        % one or two raman.fit.Result
        % Spectral weight, one element per region: its name, window and
        % baseline, the table of areas, and the fit of it (if any).
        Regions struct = struct('Name', {}, 'Lo', {}, 'Hi', {}, ...
            'Baseline', {}, 'W', {}, 'Fit', {})
        FolderSet               % spectra read from a folder for the weight
        FolderName (1,1) string = ""
        % Your analysis: columns made from expressions, by data set, so they
        % are made again whenever the data set is rebuilt.
        Derived = containers.Map()
        AnalysisFit             % raman.fit.Result of the last fit there
        % What each tab last reported (HTML), so switching tab shows that
        % tab's own result; and the last one as plain text, for scripts.
        Reports = struct('klemens', "", 'weight', "", 'analysis', "")
        ReportPlain (1,1) string = ""
    end

    properties (Constant)
        DATASETS = ["peaks" "weight" "quality" "variables" "external"]
        DATASET_LABELS = ["Peak parameters (one row per peak per spectrum)", ...
            "Spectral weight (every region)", "Fit quality (per spectrum)", ...
            "Variables of each spectrum", "File loaded for comparison"]
    end

    methods
        function obj = PhysicsStage(app)
            obj@raman.app.Stage(app);
        end

        function build(obj)
            %BUILD  The Physics workspace (GUI/UX redesign v2): the three
            %   analyses as pills across the top; the chosen one's inputs on
            %   the left, its own result on the right.
            outer = uigridlayout(obj.App.Panels.physics, [2 1], Padding=[0 0 0 0], RowSpacing=6);
            outer.RowHeight = {40, '1x'};
            g = uigridlayout(outer, [1 2]);
            g.Layout.Row = 2;
            g.ColumnWidth = {480, '1x'};
            obj.App.split(g, 480);
            g.Padding = [0 0 0 0];
            g.ColumnSpacing = 8;

            % Left: the chosen analysis's inputs, as tall as they are, and
            % its fitted numbers right under them. Right: the plot, the
            % whole height.
            lc = uigridlayout(g, [2 1], Padding=[0 0 0 0], RowSpacing=8);
            lc.RowHeight = {'1x', 240};
            obj.LeftGrid = lc;
            inputs = raman.app.ui.Card(lc, "Model inputs", App=obj.App, Fold="none");
            left = inputs.Body;
            obj.App.Ctrl.phInputs = inputs;         % its Title follows the tab
            obj.Tabs = raman.app.ui.PillTabs(outer, left);
            obj.Tabs.Bar.Html.Layout.Row = 1;
            obj.Tabs.SelectionChangedFcn = @(~,~) obj.onTab();
            obj.buildKlemens(obj.Tabs.addTab("  Klemens  "));
            obj.buildWeight(obj.Tabs.addTab("  Spectral weight  "));
            obj.buildAnalysis(obj.Tabs.addTab("  Your analysis  "));

            % ---- the result, whichever tab produced it -------------------
            % The fitted numbers under the inputs; the plot to the right.
            fitCard = raman.app.ui.Card(lc, "Fitted parameters", App=obj.App, Fold="none");
            fc = uigridlayout(fitCard.Body, [1 1], Padding=[8 6 8 8]);
            obj.App.Ctrl.phReport = uihtml(fc, HTMLSource=reportPage("<p class=muted>No fit yet.</p>"));
            pc = uigridlayout(raman.app.ui.Card(g, "Result for this analysis", App=obj.App).Body, ...
                [1 1], Padding=[6 6 6 6]);
            obj.App.Ax.physics = uiaxes(pc);
            title(obj.App.Ax.physics, "Nothing fitted yet");
            raman.app.ui.Splitter.attach(g, "cols");
            raman.app.ui.Splitter.attach(lc, "rows");
            % What to do with the result: square tools in the card's header.
            fitCard.addTool("", @() obj.copyResult(), Icon="copy", ...
                Tooltip="Copy" + newline + "The points on the plot, the fitted " + ...
                        "curve beside them, and the fitted parameters, " + ...
                        "tab-separated, to paste into Excel or Origin");
            fitCard.addTool("", @() obj.exportPhysics(), Icon="export", ...
                Tooltip="Export...");
            fitCard.addTool("", @() obj.physicsToWorkspace(), Icon="workspace", ...
                Tooltip="Send to MATLAB" + newline + ...
                        "Every table and fit of this stage into the MATLAB workspace");
            fitCard.addTool("", @() obj.showCorrelation(), Icon="correlation", ...
                Tooltip="Correlations" + newline + "How closely the fitted parameters depend on each other");
            fitCard.addTool("", @() obj.loadExternal(), Icon="compare", ...
                Tooltip="Compare with file..." + newline + ...
                        "Read a bulk measurement (susceptibility, resistivity, ...)");

            obj.refreshTrendList();
            obj.updatePhysicsControls();
        end

        % =================================================================
        %  Tab 1: Klemens
        % =================================================================
        function buildKlemens(obj, tab)
            lg = uigridlayout(tab, [9 4], RowSpacing=6, BackgroundColor=[1 1 1]);
            lg.RowHeight = {26 26 26 26 26 26 34 132 '1x'};
            lg.ColumnWidth = {100, '1x', 70, '1x'};
            obj.Grid = lg; obj.RowH0 = lg.RowHeight;
            C = struct();

            r = 1;
            lab(lg, r, 1, "Peak");
            C.phTerm = uidropdown(lg, Items={'(none)'}, ...
                Tooltip="A peak followed across the series in stage 4", ...
                ValueChangedFcn=@(~,~) obj.onTermChanged());
            place(C.phTerm, r, 2);
            lab(lg, r, 3, "quantity");
            C.phQty = uidropdown(lg, Items={'Centre (shift)', 'FWHM (width)'}, ...
                ItemsData={'Centre', 'FWHM'}, ...
                Tooltip="Centre: the shift (softening). FWHM: the width (damping).", ...
                ValueChangedFcn=@(~,~) obj.onQuantityChanged());
            place(C.phQty, r, 4);

            r = r + 1;
            lab(lg, r, 1, "Phonon decay");
            C.phModel = uidropdown(lg, ...
                Items={'3-phonon (Klemens)', '3 + 4-phonon (Balkanski)', ...
                       'both, compared'}, ...
                ItemsData={'klemens', 'balkanski', 'both'}, ...
                Tooltip="3-phonon: one optical phonon decays into two acoustic. " + ...
                        "3 + 4: adds decay into three. Both: fits each and " + ...
                        "says whether the extra term is justified.", ...
                ValueChangedFcn=@(~,~) obj.drawFormula());
            place(C.phModel, r, [2 4]);

            r = r + 1;
            lab(lg, r, 1, "Temperature");
            C.phTmin = uieditfield(lg, "numeric", Value=0); place(C.phTmin, r, 2);
            lab(lg, r, 3, "to (K)");
            C.phTmax = uieditfield(lg, "numeric", Value=0); place(C.phTmax, r, 4);

            r = r + 1;
            obj.RowOf.omega0 = r;
            lab(lg, r, 1, "ω₀ (cm⁻¹)");
            C.phOmega0 = uieditfield(lg, "numeric", Value=0); place(C.phOmega0, r, 2);
            C.phOmega0Btn = uibutton(lg, Text="from the shift fit", ...
                Tooltip="The width model needs the bare frequency; the Centre " + ...
                        "fit of the same peak determines it", ...
                ButtonPushedFcn=@(~,~) obj.omega0FromShift());
            place(C.phOmega0Btn, r, [3 4]);

            r = r + 1;
            lab(lg, r, 1, "Weights");
            C.phWeights = uidropdown(lg, Items={'errors', 'none'}, ...
                Tooltip="errors: each point weighted by its error bar");
            place(C.phWeights, r, 2);
            C.phExtrap = uicheckbox(lg, Text="extrapolate", Value=true, ...
                Tooltip="Continue the fitted curve, dotted, beyond the fitted range", ...
                ValueChangedFcn=@(~,~) obj.plotKlemens());
            place(C.phExtrap, r, [3 4]);

            r = r + 1;
            b = uibutton(lg, Text="Full range", ButtonPushedFcn=@(~,~) obj.physicsFullRange());
            place(b, r, 1);
            r = r + 1;
            b = uibutton(lg, Text="Fit", FontWeight="bold", ...
                ButtonPushedFcn=@(~,~) obj.fitKlemens());
            place(b, r, [1 4]);

            % The model being fitted, typeset: it follows the quantity and the
            % decay chosen above.
            r = r + 1;
            % Its toolbar hidden, not removed: with Toolbar=[] MATLAB's own
            % toolbar upkeep fails on every resize ("setPosition" for a
            % GraphicsPlaceholder), in R2024b when a project opens.
            ax = uiaxes(lg, Visible="off", HitTest="off", ...
                XLim=[0 1], YLim=[0 1]);
            if ~isempty(ax.Toolbar), ax.Toolbar.Visible = "off"; end
            ax.Interactions = [];
            disableDefaultInteractivity(ax);
            place(ax, r, [1 4]);
            obj.App.Ax.phFormula = ax;

            fn = string(fieldnames(C))';
            for f = fn, obj.App.Ctrl.(f) = C.(f); end
        end

        function fitKlemens(obj)
            %FITKLEMENS  The anharmonic fit(s) of the chosen peak.
            [source, term, quantity] = obj.physicsSource();
            if isempty(source), return, end
            which = string(obj.App.Ctrl.phModel.Value);
            models = which; if which == "both", models = ["klemens" "balkanski"]; end
            rng = [obj.App.Ctrl.phTmin.Value obj.App.Ctrl.phTmax.Value];
            if rng(2) <= rng(1), rng = [-Inf Inf]; end
            w0 = obj.App.Ctrl.phOmega0.Value; if w0 == 0, w0 = NaN; end
            dlg = uiprogressdlg(obj.App.Fig, Title="Fitting", ...
                Message="Fitting the temperature dependence...", Indeterminate="on");
            cleanup = onCleanup(@() close(dlg));
            ws = warning("off", "raman:physics:sparseErrors");
            fits = cell(1, numel(models));
            try
                for k = 1:numel(models)
                    fits{k} = raman.physics.anharmonic(source, term, quantity, ...
                        Model=models(k), Range=rng, ...
                        Weights=string(obj.App.Ctrl.phWeights.Value), Omega0=w0);
                end
            catch ME
                warning(ws); clear cleanup
                uialert(obj.App.Fig, ME.message, "Fit failed"); return
            end
            warning(ws); clear cleanup
            obj.KlemensFits = fits;
            obj.drawFormula();          % the formula shown is the one fitted
            R = fits{1};
            obj.App.Physics = R;
            obj.App.PhysicsSource = struct('source', {source}, 'term', term, ...
                'quantity', quantity, 'model', which);
            % A shift fit determines w0: remember it for the width fit.
            try
                i = find(R.paramNames == "an.w0", 1);
                fx = R.Model.fixed();
                if ~isempty(i) && ~fx(i) && isfinite(R.P(i))
                    obj.ShiftOmega0 = R.P(i);
                    obj.ShiftOmega0Term = string(term);
                end
            catch
            end
            obj.plotKlemens();
            names = ["3-phonon (Klemens)", "3 + 4-phonon (Balkanski)"];
            if which == "balkanski", names = names(2); end
            verdict = "";
            if numel(fits) == 2, verdict = obj.compareNote(fits); end
            obj.reportFits(fits, names, "klemens", verdict);
            if obj.App.AutoSave, obj.App.savePhysicsToProject(); end
        end

        function plotKlemens(obj)
            ax = obj.App.Ax.physics;
            obj.clearPhysicsAxes();
            if isempty(obj.KlemensFits), return, end
            s = obj.App.PhysicsSource;
            [x, y, e] = s.source.curve(s.term, s.quantity);
            obj.drawData(ax, x, y, e, obj.App.peakName(s.term), [0.15 0.15 0.18]);
            cols = [0.85 0.20 0.20; 0.15 0.45 0.85];
            names = ["3-phonon", "3 + 4-phonon"];
            if s.model == "balkanski", names = "3 + 4-phonon"; cols = cols(2,:); end
            for k = 1:numel(obj.KlemensFits)
                obj.drawFit(ax, obj.KlemensFits{k}, x, names(k), cols(k,:), ...
                    obj.App.Ctrl.phExtrap.Value);
            end
            % Compared, the 3 + 4 curve is dashed: when the four-phonon term
            % comes out at zero the two coincide, and both should still show.
            if numel(obj.KlemensFits) == 2
                h = findobj(ax, Type="line", DisplayName="3 + 4-phonon");
                set(h, LineStyle="--", LineWidth=2.2);
            end
            xlabel(ax, raman.util.Variables.label(obj.trackVar(), obj.App.CustomVars));
            ylabel(ax, quantityLabel(s.quantity));
            title(ax, obj.App.peakName(s.term) + ": " + ...
                extractBefore(quantityLabel(s.quantity) + " (", " ("), Interpreter="none");
            legend(ax, Location="best", Box="off");
            obj.App.PhysicsData = table(x(:), y(:), e(:), VariableNames=["x" "y" "err"]);
        end

        function html = compareNote(~, fits)
            %COMPARENOTE  Is the four-phonon term worth its parameter?
            a3 = fits{1}.GOF.AIC; a4 = fits{2}.GOF.AIC;
            d = a3 - a4;
            if d > 2
                t = sprintf("AIC falls by %.1f with the 4-phonon term: it is justified.", d);
            elseif d > -2
                t = sprintf("AIC changes by %.1f: the data cannot tell the two apart; " + ...
                    "the simpler 3-phonon fit is the safer reading.", d);
            else
                t = sprintf("AIC rises by %.1f: the 4-phonon term is not supported.", -d);
            end
            html = "<div class=verdict>" + t + "</div>";
        end

        function v = trackVar(obj)
            v = "Temperature";
            if ~isempty(obj.App.Tracks) && strlength(obj.App.Tracks.Var) > 0
                v = obj.App.Tracks.Var;
            end
        end

        % =================================================================
        %  Tab 2: Spectral weight
        % =================================================================
        function buildWeight(obj, tab)
            lg = uigridlayout(tab, [12 4], RowSpacing=6, BackgroundColor=[1 1 1]);
            lg.RowHeight = {26 26 22 140 26 26 26 30 26 26 34 '1x'};
            lg.ColumnWidth = {100, '1x', 80, '1x'};
            C = struct();

            r = 1;
            lab(lg, r, 1, "Spectra");
            C.phWeightSrc = uidropdown(lg, Items={'(no data)'}, ...
                Tooltip="Which spectra are integrated. Bose-corrected is usually " + ...
                        "what you want when comparing temperatures.");
            place(C.phWeightSrc, r, [2 3]);
            b = uibutton(lg, Text="Folder...", ...
                Tooltip="Integrate the spectra of any folder instead", ...
                ButtonPushedFcn=@(~,~) obj.pickWeightFolder());
            place(b, r, 4);

            r = r + 1;
            lab(lg, r, 1, "Against");
            C.swVar = uidropdown(lg, Items={'Temperature (K)'}, ItemsData={'Temperature'}, ...
                ValueChangedFcn=@(src,ev) obj.onWeightVar(ev));
            place(C.swVar, r, [2 4]);

            r = r + 1;
            l = uilabel(lg, Text="Regions", FontWeight="bold", FontColor=[0.20 0.28 0.42]);
            place(l, r, 1);
            sub = uigridlayout(lg, [1 3], Padding=[0 0 0 0], ColumnSpacing=6);
            sub.ColumnWidth = {'1x', 70, 70};
            place(sub, r, [2 4]);
            uilabel(sub, Text="area by trapezoidal integration", ...
                FontColor=[0.38 0.41 0.48]);
            uibutton(sub, Text="Add", ButtonPushedFcn=@(~,~) obj.addRegion());
            uibutton(sub, Text="Remove", ButtonPushedFcn=@(~,~) obj.removeRegion());

            r = r + 1;
            base = categorical("linear", ["none" "linear" "endpoints"]);
            C.swRegions = uitable(lg, Data=table(true, "band 1", 0, 0, base, ...
                VariableNames=["Use" "Name" "From" "To" "Baseline"]), ...
                ColumnEditable=true, ColumnWidth={40, 'auto', 70, 70, 90}, ...
                RowName={}, SelectionType="row", ...
                Tooltip="One row per region, in cm⁻¹. Baseline: what is subtracted " + ...
                        "under the band before integrating.");
            place(C.swRegions, r, [1 4]);

            r = r + 1;
            lab(lg, r, 1, "Point error");
            C.phRelErr = uieditfield(lg, "numeric", Value=0.01, Limits=[0 1], ...
                Tooltip="Fractional intensity error assumed per point (0.01 = 1%)");
            place(C.phRelErr, r, 2);
            lab(lg, r, 3, "reference");
            C.phRefT = uieditfield(lg, "numeric", Value=0, ...
                Tooltip="The value of the variable (e.g. 300 for 300 K) whose " + ...
                        "spectrum or area is the reference; 0 for none");
            place(C.phRefT, r, 4);

            % Integrate the spectra as they are, or what changed: each
            % spectrum less the one measured at the reference value.
            r = r + 1;
            lab(lg, r, 1, "Integrate");
            C.swMode = uidropdown(lg, ...
                Items={'each spectrum as it is', ...
                       'each spectrum − the spectrum at the reference'}, ...
                ItemsData={'plain', 'difference'}, ...
                Tooltip="Difference: I(ω, T) − I(ω, T_ref) is integrated, so the " + ...
                        "area is the weight gained or lost relative to the reference");
            place(C.swMode, r, [2 4]);

            r = r + 1;
            lab(lg, r, 1, "Fit");
            C.swQty = uidropdown(lg, Items={'Area', '|A − A(ref)|', ...
                'Change from ref. (%)'}, ItemsData={'Area', 'Delta', 'RelPct'}, ...
                Tooltip="What is fitted and plotted. The last two need a ref. value.");
            place(C.swQty, r, 2);
            C.swNorm = uicheckbox(lg, Text="plot each ÷ its max", Value=false, ...
                Tooltip="Display only: puts regions of different size on one scale", ...
                ValueChangedFcn=@(~,~) obj.plotWeight());
            place(C.swNorm, r, [3 4]);

            r = r + 1;
            b = uibutton(lg, Text="Integrate", FontWeight="bold", ...
                ButtonPushedFcn=@(~,~) obj.integrateRegions());
            place(b, r, [1 4]);

            r = r + 1;
            lab(lg, r, 1, "Model");
            C.swModel = uidropdown(lg, Items={'powerLawT'});
            place(C.swModel, r, [2 3]);
            b = uibutton(lg, Text="New model...", ButtonPushedFcn=@(~,~) obj.showCustomTrend());
            place(b, r, 4);

            r = r + 1;
            lab(lg, r, 1, "Fit over");
            C.swLo = uieditfield(lg, "numeric", Value=0); place(C.swLo, r, 2);
            lab(lg, r, 3, "to");
            C.swHi = uieditfield(lg, "numeric", Value=0); place(C.swHi, r, 4);

            r = r + 1;
            sub = uigridlayout(lg, [1 2], Padding=[0 0 0 0], ColumnSpacing=6);
            place(sub, r, [1 4]);
            uibutton(sub, Text="Fit every region", FontWeight="bold", ...
                ButtonPushedFcn=@(~,~) obj.fitRegions());
            uibutton(sub, Text="Save every region", ...
                Tooltip="Areas, fits and curves of every region into 04 Physics/" + ...
                        "spectral weight, a folder per region", ...
                ButtonPushedFcn=@(~,~) obj.saveRegions(true));

            fn = string(fieldnames(C))';
            for f = fn, obj.App.Ctrl.(f) = C.(f); end
        end

        function addRegion(obj)
            T = obj.App.Ctrl.swRegions.Data;
            n = height(T) + 1;
            lo = 0; hi = 0;
            if n > 1, lo = T.To(end); hi = lo + max(T.To(end) - T.From(end), 20); end
            T(end+1, :) = {true, "band " + n, lo, hi, ...
                categorical("linear", ["none" "linear" "endpoints"])};
            obj.App.Ctrl.swRegions.Data = T;
        end

        function removeRegion(obj)
            t = obj.App.Ctrl.swRegions;
            T = t.Data;
            k = t.Selection;
            if isempty(k), k = height(T); end
            T(k, :) = [];
            t.Data = T;
        end

        function pickWeightFolder(obj)
            d = uigetdir("", "A folder of spectra to integrate");
            figure(obj.App.Fig);
            if isequal(d, 0), return, end
            try
                S = raman.io.scanFolder(string(d), Rules=obj.App.Rules, Verbose=false);
                if ismember("Temperature", S.vars), S = S.sortBy("Temperature"); end
            catch ME
                uialert(obj.App.Fig, ME.message, "Could not read that folder"); return
            end
            obj.FolderSet = S;
            [~, obj.FolderName] = fileparts(string(d));
            obj.refreshWeightSources();
            obj.App.Ctrl.phWeightSrc.Value = '__folder__';
            obj.refreshWeightVars();
            obj.App.say("%d spectra read from %s for the spectral weight.", ...
                S.nSpectra, d);
        end

        function refreshWeightSources(obj)
            %REFRESHWEIGHTSOURCES  The datasets an area can be measured on.
            c = obj.App.Ctrl.phWeightSrc;
            if isempty(obj.App.Sources), return, end
            keys = obj.App.Sources.keys();
            labels = string.empty(1,0);
            if ~isempty(keys), labels = obj.App.Sources.labels(); end
            if ~isempty(obj.FolderSet)
                keys = [reshape(keys, 1, []), "__folder__"];
                labels = [reshape(labels, 1, []), "Folder: " + obj.FolderName];
            end
            if isempty(keys)
                c.Items = {'(no data)'}; c.ItemsData = {}; return
            end
            old = "";
            if ~isempty(c.ItemsData) && ~isempty(c.Value), old = string(c.Value); end
            c.Items = cellstr(labels); c.ItemsData = cellstr(keys);
            if strlength(old) > 0 && any(keys == old)
                c.Value = char(old);
            elseif ~isempty(obj.App.Sources.keys())
                c.Value = char(obj.App.Sources.default());
            end
        end

        function S = weightSet(obj)
            %WEIGHTSET  The spectra the areas are measured on, with every
            %   variable's values attached.
            S = [];
            try
                k = string(obj.App.Ctrl.phWeightSrc.Value);
                if k == "__folder__"
                    S = obj.FolderSet;
                elseif strlength(k) > 0 && obj.App.Sources.has(k)
                    S = obj.App.Sources.get(k);
                end
            catch
            end
            if isempty(S), S = obj.App.Working; end
            if ~isempty(S) && ~isempty(S.meta) && ~isempty(obj.App.VarValues)
                S.meta = raman.util.Variables.attach(S.meta, obj.App.VarValues);
            end
        end

        function refreshWeightVars(obj)
            %REFRESHWEIGHTVARS  The against list for the spectral weight.
            S = obj.weightSet();
            V = raman.util.Variables.known();
            xs = string({V.Var});
            if ~isempty(obj.App.CustomVars), xs = [xs, string({obj.App.CustomVars.Var})]; end
            have = false(size(xs));
            if ~isempty(S) && ~isempty(S.meta)
                vn = S.vars;
                for i = 1:numel(xs)
                    if ismember(xs(i), vn) && isnumeric(S.meta.(xs(i)))
                        have(i) = any(isfinite(S.meta.(xs(i))));
                    end
                end
            end
            labels = arrayfun(@(v) raman.util.Variables.label(v, obj.App.CustomVars), xs);
            labels(~have) = labels(~have) + " (not set)";
            c = obj.App.Ctrl.swVar;
            old = string(c.Value);
            c.Items = cellstr([labels, "Your own variable..."]);
            c.ItemsData = cellstr([xs, "__new__"]);
            if any(xs == old) && have(xs == old), c.Value = char(old);
            elseif any(have), c.Value = char(xs(find(have, 1)));
            end
        end

        function onWeightVar(obj, ev)
            v = string(ev.Value);
            S = obj.weightSet();
            if v ~= "__new__" && ~isempty(S) && ismember(v, S.vars) && ...
                    any(isfinite(S.meta.(v)))
                return
            end
            obj.App.Ctrl.swVar.Value = ev.PreviousValue;
            want = v; if v == "__new__", want = "custom"; end
            obj.App.defineVariable(want, @(var) obj.afterWeightVar(var));
        end

        function afterWeightVar(obj, var)
            obj.refreshWeightVars();
            if any(string(obj.App.Ctrl.swVar.ItemsData) == var)
                obj.App.Ctrl.swVar.Value = char(var);
            end
        end

        function integrateRegions(obj)
            %INTEGRATEREGIONS  The area of every ticked region, every spectrum.
            S = obj.weightSet();
            if isempty(S)
                uialert(obj.App.Fig, "Load and correct some data first.", "No data");
                return
            end
            T = obj.App.Ctrl.swRegions.Data;
            T = T(T.Use, :);
            if isempty(T)
                uialert(obj.App.Fig, "Add a region and tick Use.", "No region"); return
            end
            bad = T.To <= T.From;
            if any(bad)
                uialert(obj.App.Fig, sprintf("Region '%s' has To <= From.", ...
                    T.Name(find(bad, 1))), "Region"); return
            end
            var = string(obj.App.Ctrl.swVar.Value);
            ref = obj.App.Ctrl.phRefT.Value; if ref == 0, ref = NaN; end
            if string(obj.App.Ctrl.swMode.Value) == "difference"
                if isnan(ref)
                    uialert(obj.App.Fig, "Type the reference value (e.g. 300 for " + ...
                        "300 K): its spectrum is what every other is compared with.", ...
                        "No reference"); return
                end
                try
                    S = differenceSet(S, var, ref);
                catch ME
                    uialert(obj.App.Fig, ME.message, "Difference"); return
                end
                ref = NaN;          % the areas are already differences
            end
            R = obj.Regions([]);
            try
                for k = 1:height(T)
                    W = raman.physics.spectralWeight(S, Region=[T.From(k) T.To(k)], ...
                        Baseline=string(T.Baseline(k)), RelError=obj.App.Ctrl.phRelErr.Value, ...
                        Reference=ref, Var=var);
                    R(end+1) = struct('Name', string(T.Name(k)), 'Lo', T.From(k), ...
                        'Hi', T.To(k), 'Baseline', string(T.Baseline(k)), 'W', W, ...
                        'Fit', []); %#ok<AGROW>
                end
            catch ME
                uialert(obj.App.Fig, ME.message, "Spectral weight failed"); return
            end
            obj.Regions = R;
            obj.App.Weight = R(1).W;            % what the rest of the app reads
            obj.plotWeight();
            obj.reportWeight();
            if obj.App.AutoSave, obj.saveRegions(false); end
        end

        function fitRegions(obj)
            %FITREGIONS  Fit the chosen model to every region's curve.
            if isempty(obj.Regions), obj.integrateRegions(); end
            if isempty(obj.Regions), return, end
            c = string(obj.App.Ctrl.swModel.Value);
            qty = string(obj.App.Ctrl.swQty.Value);
            var = string(obj.App.Ctrl.swVar.Value);
            rng = [obj.App.Ctrl.swLo.Value obj.App.Ctrl.swHi.Value];
            if rng(2) <= rng(1), rng = [-Inf Inf]; end
            d = raman.util.Variables.find(var, obj.App.CustomVars);
            unit = ""; if ~isempty(d), unit = d.Unit; end
            fails = strings(0,1);
            for k = 1:numel(obj.Regions)
                W = obj.Regions(k).W;
                if ~ismember(qty, string(W.Properties.VariableNames))
                    uialert(obj.App.Fig, "Set a ref. value and press Integrate to " + ...
                        "fit a change from it.", "No reference"); return
                end
                try
                    obj.Regions(k).Fit = raman.physics.trendFit(W.(var), W.(qty), "", ...
                        Component=c, Errors=W.(qty + "_err"), Range=rng, ...
                        Label=obj.Regions(k).Name, ...
                        XName=raman.util.Variables.label(var, obj.App.CustomVars), ...
                        YName=weightLabel(qty), XUnit=unit);
                catch ME
                    obj.Regions(k).Fit = [];
                    fails(end+1) = obj.Regions(k).Name + ": " + ME.message; %#ok<AGROW>
                end
            end
            fits = {obj.Regions.Fit};
            ok = ~cellfun(@isempty, fits);
            if any(ok)
                obj.App.Physics = fits{find(ok, 1)};
            end
            obj.plotWeight();
            extra = "";
            if ~isempty(fails)
                extra = "<div class=verdict><b>Not fitted</b><br>" + ...
                    strjoin(fails, "<br>") + "</div>";
            end
            obj.reportFits(fits(ok), [obj.Regions(ok).Name], "weight", extra);
            if obj.App.AutoSave, obj.saveRegions(false); end
        end

        function plotWeight(obj)
            ax = obj.App.Ax.physics;
            obj.clearPhysicsAxes();
            if isempty(obj.Regions), return, end
            var = string(obj.App.Ctrl.swVar.Value);
            qty = string(obj.App.Ctrl.swQty.Value);
            if ~ismember(qty, string(obj.Regions(1).W.Properties.VariableNames))
                qty = "Area";
            end
            norm = obj.App.Ctrl.swNorm.Value;
            cols = lines(numel(obj.Regions));
            for k = 1:numel(obj.Regions)
                W = obj.Regions(k).W;
                x = W.(var); y = W.(qty); e = W.(qty + "_err");
                s = 1; if norm, s = max(abs(y), [], "omitnan"); end
                nm = sprintf("%s  (%g to %g cm⁻¹)", obj.Regions(k).Name, ...
                    obj.Regions(k).Lo, obj.Regions(k).Hi);
                obj.drawData(ax, x, y / s, e / s, nm, cols(k,:));
                if ~isempty(obj.Regions(k).Fit)
                    obj.drawFit(ax, obj.Regions(k).Fit, x, "", cols(k,:), true, s);
                end
            end
            xlabel(ax, raman.util.Variables.label(var, obj.App.CustomVars));
            yl = weightLabel(qty); if norm, yl = yl + " ÷ max"; end
            ylabel(ax, yl);
            title(ax, "Spectral weight");
            legend(ax, Location="best", Box="off");
            obj.App.PhysicsData = obj.weightTable();
        end

        function T = weightTable(obj)
            %WEIGHTTABLE  Every region side by side: one row per spectrum.
            T = table();
            if isempty(obj.Regions), return, end
            W = obj.Regions(1).W;
            keep = setdiff(string(W.Properties.VariableNames), ...
                ["Area" "Area_err" "nPoints" "Delta" "Delta_err" "RelPct" "RelPct_err"], ...
                "stable");
            T = W(:, keep);
            for k = 1:numel(obj.Regions)
                n = matlab.lang.makeValidName(obj.Regions(k).Name);
                R = obj.Regions(k).W;
                for c = ["Area" "Area_err" "Delta" "Delta_err" "RelPct" "RelPct_err"]
                    if ismember(c, string(R.Properties.VariableNames))
                        T.(n + "_" + c) = R.(c);
                    end
                end
            end
        end

        function reportWeight(obj)
            rows = "";
            for k = 1:numel(obj.Regions)
                g = obj.Regions(k);
                rows = rows + sprintf("<tr><td>%s</td><td class=v>%g to %g</td>" + ...
                    "<td class=u>cm⁻¹</td><td>%s</td><td class=v>%s to %s</td></tr>", ...
                    g.Name, g.Lo, g.Hi, g.Baseline, num(min(g.W.Area)), num(max(g.W.Area)));
            end
            how = "the spectra";
            if obj.App.Ctrl.swMode.Value == "difference"
                how = sprintf("spectrum − spectrum at %g", obj.App.Ctrl.phRefT.Value);
            end
            html = "<div class=wide><div class=h>Spectral weight</div>" + ...
                "<p class=muted>Trapezoidal integration of " + how + ", on " + ...
                obj.weightSourceLabel() + ".</p><table><tr class=th><td>Region</td>" + ...
                "<td>window</td><td></td><td>baseline</td><td>area, min to max</td></tr>" + ...
                rows + "</table><p class=muted>Choose a model and press " + ...
                "<b>Fit every region</b>.</p></div>";
            obj.setReport("weight", html, "Spectral weight of " + numel(obj.Regions) + " regions");
            obj.App.say("Spectral weight of %d region(s) computed.", numel(obj.Regions));
        end

        function t = weightSourceLabel(obj)
            k = string(obj.App.Ctrl.phWeightSrc.Value);
            if k == "__folder__", t = "folder " + obj.FolderName; return, end
            try, t = string(obj.App.Sources.labelOf(k)); catch, t = k; end
        end

        function saveRegions(obj, loud)
            %SAVEREGIONS  Every region into 04 Physics/spectral weight/<name>:
            %   its areas, its fit's parameters and its fitted curve; and all
            %   regions side by side in one table above them.
            if isempty(obj.Regions), return, end
            P = obj.App.Project;
            if isempty(P)
                if loud
                    uialert(obj.App.Fig, "File > New project chooses where it is saved.", ...
                        "No project");
                end
                return
            end
            for k = 1:numel(obj.Regions)
                g = obj.Regions(k);
                sub = raman.project.Project.safeName(g.Name);
                P.saveTable(g.W, "physics.weight", g.Name + " spectral weight", Sub=sub);
                s = struct('Region', [g.Lo g.Hi], 'Baseline', g.Baseline, ...
                    'MeasuredOn', obj.weightSourceLabel(), ...
                    'RelError', obj.App.Ctrl.phRelErr.Value, ...
                    'Against', string(obj.App.Ctrl.swVar.Value));
                if ~isempty(g.Fit)
                    P.saveTable(g.Fit.paramTable(), "physics.weight", ...
                        g.Name + " fit parameters", Sub=sub);
                    x = g.W.(string(obj.App.Ctrl.swVar.Value));
                    xx = linspace(min(x), max(x), 300)';
                    P.saveTable(table(xx, g.Fit.Model.eval(g.Fit.P, xx), ...
                        VariableNames=["x" "fit"]), "physics.weight", ...
                        g.Name + " fit curve", Sub=sub);
                    s.Model = string(obj.App.Ctrl.swModel.Value);
                    s.Fitted = string(obj.App.Ctrl.swQty.Value);
                    s.R2 = g.Fit.GOF.R2;
                end
                P.saveSettings("physics.weight", s, Sub=sub);
            end
            P.saveTable(obj.weightTable(), "physics.weight", "all regions");
            obj.App.wrote(P.folder("physics.weight"), ...
                "Spectral weight of %d region(s) saved.", numel(obj.Regions));
        end

        % =================================================================
        %  Tab 3: your analysis
        % =================================================================
        function buildAnalysis(obj, tab)
            lg = uigridlayout(tab, [10 4], RowSpacing=6, BackgroundColor=[1 1 1]);
            lg.RowHeight = {26 26 26 26 26 26 26 34 'fit' '1x'};
            lg.ColumnWidth = {100, '1x', 60, '1x'};
            C = struct();

            r = 1;
            lab(lg, r, 1, "Data");
            C.anSet = uidropdown(lg, Items=cellstr(obj.DATASET_LABELS), ...
                ItemsData=cellstr(obj.DATASETS), ...
                ValueChangedFcn=@(~,~) obj.refreshAnalysis());
            place(C.anSet, r, [2 3]);
            b = uibutton(lg, Text="Variables...", Icon=raman.app.ui.Theme.icon("workspace", "ink"), ...
                Tooltip="What the fits give, by name (lorentzian1.xc, ...), as " + ...
                        "column vectors over the series, and into the MATLAB workspace", ...
                ButtonPushedFcn=@(~,~) obj.showVariables());
            place(b, r, 4);

            r = r + 1;
            lab(lg, r, 1, "Peak");
            C.anTerm = uidropdown(lg, Items={'(all)'}, ...
                Tooltip="Peak parameters only: which peak's rows", ...
                ValueChangedFcn=@(~,~) obj.plotAnalysisData());
            place(C.anTerm, r, 2);
            lab(lg, r, 3, "relative to");
            C.anRel = uidropdown(lg, Items={'nothing'}, ItemsData={'none'}, ...
                Tooltip="Divide y by the same quantity of the strongest peak in " + ...
                        "each spectrum, or of a chosen peak", ...
                ValueChangedFcn=@(~,~) obj.onAnalysisY());
            place(C.anRel, r, 4);

            r = r + 1;
            lab(lg, r, 1, "x");
            C.anX = uidropdown(lg, Items={'-'}, ValueChangedFcn=@(~,~) obj.plotAnalysisData());
            place(C.anX, r, 2);
            lab(lg, r, 3, "y");
            C.anY = uidropdown(lg, Items={'-'}, ValueChangedFcn=@(~,~) obj.onAnalysisY());
            place(C.anY, r, 4);

            r = r + 1;
            lab(lg, r, 1, "error bars");
            C.anE = uidropdown(lg, Items={'(none)'}, ...
                ValueChangedFcn=@(~,~) obj.plotAnalysisData());
            place(C.anE, r, [2 4]);

            r = r + 1;
            lab(lg, r, 1, "New column");
            C.anExpr = uieditfield(lg, Value="", FontName="Consolas", ...
                Placeholder="ratio = Area ./ Height", ...
                Tooltip="name = any MATLAB expression of the columns, element by " + ...
                        "element (.* ./ .^), e.g.  shift = Centre - 690");
            place(C.anExpr, r, [2 3]);
            b = uibutton(lg, Text="Add", ButtonPushedFcn=@(~,~) obj.addColumn());
            place(b, r, 4);

            r = r + 1;
            lab(lg, r, 1, "Model");
            C.phTrend = uidropdown(lg, Items={'(none)'}, ...
                Tooltip="Any model: Klemens, Landau, power law, ... or yours");
            place(C.phTrend, r, [2 3]);
            b = uibutton(lg, Text="New model...", ButtonPushedFcn=@(~,~) obj.showCustomTrend());
            place(b, r, 4);

            r = r + 1;
            lab(lg, r, 1, "Fit over");
            C.anLo = uieditfield(lg, "numeric", Value=0); place(C.anLo, r, 2);
            lab(lg, r, 3, "to");
            C.anHi = uieditfield(lg, "numeric", Value=0); place(C.anHi, r, 4);

            r = r + 1;
            sub = uigridlayout(lg, [1 3], Padding=[0 0 0 0], ColumnSpacing=6);
            place(sub, r, [1 4]);
            uibutton(sub, Text="Plot", ButtonPushedFcn=@(~,~) obj.plotAnalysisData());
            uibutton(sub, Text="Fit", FontWeight="bold", ...
                ButtonPushedFcn=@(~,~) obj.fitAnalysis());
            uibutton(sub, Text="Save", Tooltip="Into 04 Physics/your analysis", ...
                ButtonPushedFcn=@(~,~) obj.saveAnalysis());

            % (What this tab is for (every table, any column against any
            % other, new columns from formulas, any model) is in Help.)
            fn = string(fieldnames(C))';
            for f = fn, obj.App.Ctrl.(f) = C.(f); end
        end

        function T = analysisTable(obj, which)
            %ANALYSISTABLE  One of the suite's tables, with the variables of
            %   each spectrum attached and your own columns added.
            if nargin < 2, which = string(obj.App.Ctrl.anSet.Value); end
            T = table();
            try
                switch which
                    case "peaks"
                        if ~isempty(obj.App.Tracks), T = obj.cleanPeaks(obj.App.Tracks.Data); end
                    case "weight"
                        T = obj.weightTable();
                    case "quality"
                        F = obj.App.FinalFits;
                        if isempty(F), F = obj.App.Fits; end
                        if ~isempty(F), T = F.gofTable(); end
                    case "variables"
                        if ~isempty(obj.App.Working), T = obj.App.Working.meta;
                        elseif ~isempty(obj.App.Raw), T = obj.App.Raw.meta;
                        end
                    case "external"
                        if ~isempty(obj.App.External), T = obj.App.External; end
                end
            catch
                T = table();
            end
            if isempty(T), return, end
            T = raman.util.Variables.attach(T, obj.App.VarValues);
            if isKey(obj.Derived, which)
                for ex = obj.Derived(which)
                    try, T = addDerived(T, ex); catch, end
                end
            end
        end

        function refreshAnalysis(obj)
            %REFRESHANALYSIS  The column pickers for the chosen data set.
            T = obj.analysisTable();
            C = obj.App.Ctrl;
            if isempty(T)
                C.anX.Items = {'-'}; C.anY.Items = {'-'}; C.anE.Items = {'(none)'};
                C.anTerm.Items = {'(all)'};
                obj.setReport("analysis", "<p class=muted>This data set is empty so far.</p>", "");
                return
            end
            vn = string(T.Properties.VariableNames);
            num = vn(arrayfun(@(c) isnumeric(T.(c)) || islogical(T.(c)), vn));
            num = num(~endsWith(num, "_err"));
            setItems(C.anX, num, intersect(["Temperature" obj.trackVar()], num, "stable"));
            setItems(C.anY, num, intersect(["Centre" "Area"], num, "stable"));
            C.anE.Items = cellstr(["(none)", vn(endsWith(vn, "_err"))]);
            if ismember("Term", vn)
                t = reshape(unique(string(T.Term), "stable"), 1, []);
                C.anTerm.Items = cellstr(["(all)", reshape(obj.App.peakName(t), 1, [])]);
                C.anTerm.ItemsData = cellstr(["(all)", t]);
                if numel(t) >= 1, C.anTerm.Value = char(t(1)); end
            else
                C.anTerm.Items = {'(all)'}; C.anTerm.ItemsData = {'(all)'};
            end
            C.anTerm.Enable = matlab.lang.OnOffSwitchState(ismember("Term", vn));
            % "relative to": the strongest peak in each spectrum, or any peak.
            old = string(C.anRel.Value);
            items = "nothing"; data = "none";
            if all(ismember(["Term" "Index"], vn))
                t = reshape(unique(string(T.Term), "stable"), 1, []);
                items = [items, "strongest peak", "peak " + reshape(obj.App.peakName(t), 1, [])];
                data = [data, "strongest", t];
            end
            C.anRel.Items = cellstr(items); C.anRel.ItemsData = cellstr(data);
            if any(data == old), C.anRel.Value = char(old); end
            C.anRel.Enable = matlab.lang.OnOffSwitchState(numel(data) > 1);
            obj.onAnalysisY();
        end

        function r = analysisRef(obj)
            r = "none";
            if isfield(obj.App.Ctrl, "anRel") && isgraphics(obj.App.Ctrl.anRel) && ...
                    obj.App.Ctrl.anRel.Enable == "on"
                r = string(obj.App.Ctrl.anRel.Value);
            end
        end

        function onAnalysisY(obj)
            % The y column's own error, when it has one.
            C = obj.App.Ctrl;
            want = string(C.anY.Value) + "_err";
            if any(string(C.anE.Items) == want), C.anE.Value = char(want);
            else, C.anE.Value = '(none)';
            end
            obj.plotAnalysisData();
        end

        function [x, y, e, xn, yn] = analysisXY(obj)
            T = obj.analysisTable();
            x = []; y = []; e = []; xn = ""; yn = "";
            if isempty(T), return, end
            C = obj.App.Ctrl;
            xn = string(C.anX.Value); yn = string(C.anY.Value);
            vn = string(T.Properties.VariableNames);
            if ~ismember(xn, vn) || ~ismember(yn, vn), return, end
            % Relative to a reference peak in each spectrum, before choosing
            % the peak (the reference is another row of the same spectrum).
            ref = obj.analysisRef();
            relE = [];
            if ref ~= "none" && all(ismember(["Term" "Index"], vn))
                [T.(yn), relE] = raman.peaks.relativeTo(T, yn, ref);
            end
            if ismember("Term", vn) && string(C.anTerm.Value) ~= "(all)"
                keep = string(T.Term) == string(C.anTerm.Value);
                T = T(keep, :);
                if ~isempty(relE), relE = relE(keep); end
            end
            x = double(T.(xn)); y = double(T.(yn));
            en = string(C.anE.Value);
            if ~isempty(relE), e = relE;
            elseif en ~= "(none)" && ismember(en, vn), e = double(T.(en));
            else, e = nan(size(y));
            end
            [x, o] = sort(x); y = y(o); e = e(o);
        end

        function plotAnalysisData(obj, R)
            if nargin < 2, R = []; end
            ax = obj.App.Ax.physics;
            obj.clearPhysicsAxes();
            [x, y, e, xn, yn] = obj.analysisXY();
            if isempty(x), title(ax, "Pick x and y"); return, end
            yl = niceName(yn);           % readable names, not raw column names
            ref = obj.analysisRef();
            if ref == "strongest", yl = yl + " ÷ strongest peak";
            elseif ref ~= "none", yl = yl + " ÷ " + obj.App.peakName(ref);
            end
            obj.drawData(ax, x, y, e, yl, [0.15 0.15 0.18]);
            if ~isempty(R), obj.drawFit(ax, R, x, R.Name, [0.85 0.20 0.20], true); end
            xlabel(ax, raman.util.Variables.label(xn, obj.App.CustomVars), Interpreter="none");
            ylabel(ax, yl, Interpreter="none");
            % The axes say what is plotted; the title only names the peak,
            % and a legend appears only when there is a fit to tell apart.
            t = "";
            if string(obj.App.Ctrl.anTerm.Value) ~= "(all)" && obj.App.Ctrl.anTerm.Enable == "on"
                t = obj.App.peakName(string(obj.App.Ctrl.anTerm.Value));
            end
            title(ax, t, Interpreter="none");
            if ~isempty(R), legend(ax, Location="best", Box="off"); else, legend(ax, "off"); end
            obj.App.PhysicsData = table(x, y, e, VariableNames=["x" "y" "err"]);
        end

        function fitAnalysis(obj)
            [x, y, e, xn, yn] = obj.analysisXY();
            if isempty(x)
                uialert(obj.App.Fig, "Pick a data set, x and y first.", "No data"); return
            end
            c = string(obj.App.Ctrl.phTrend.Value);
            if strlength(c) == 0 || c == "(none)"
                uialert(obj.App.Fig, "Pick a model, or press New model... to write one.", ...
                    "No model"); return
            end
            rng = [obj.App.Ctrl.anLo.Value obj.App.Ctrl.anHi.Value];
            if rng(2) <= rng(1), rng = [-Inf Inf]; end
            d = raman.util.Variables.find(xn, obj.App.CustomVars);
            unit = ""; if ~isempty(d), unit = d.Unit; end
            w = "none"; if any(isfinite(e) & e > 0), w = "errors"; end
            try
                R = raman.physics.trendFit(x, y, "", Component=c, Errors=e, ...
                    Weights=w, Range=rng, Label=yn, XName=xn, YName=yn, XUnit=unit);
            catch ME
                uialert(obj.App.Fig, ME.message, "Fit failed"); return
            end
            obj.AnalysisFit = R;
            obj.App.Physics = R;
            obj.App.PhysicsSource = struct('source', {x}, 'term', {y}, ...
                'quantity', "", 'model', "custom");
            obj.plotAnalysisData(R);
            obj.reportFits({R}, yn + " against " + xn + ": " + c, "analysis");
            if obj.App.AutoSave, obj.saveAnalysis(false); end
        end

        function addColumn(obj)
            ex = strtrim(string(obj.App.Ctrl.anExpr.Value));
            which = string(obj.App.Ctrl.anSet.Value);
            T = obj.analysisTable();
            if isempty(T), uialert(obj.App.Fig, "This data set is empty.", "No data"); return, end
            try
                T2 = addDerived(T, ex);
            catch ME
                uialert(obj.App.Fig, ME.message, "Could not make that column"); return
            end
            list = string.empty(1,0);
            if isKey(obj.Derived, which), list = obj.Derived(which); end
            obj.Derived(which) = [list, ex];
            name = setdiff(string(T2.Properties.VariableNames), ...
                string(T.Properties.VariableNames));
            obj.refreshAnalysis();
            if ~isempty(name), obj.App.Ctrl.anY.Value = char(name(1)); obj.onAnalysisY(); end
            obj.App.say("New column: %s", ex);
        end

        function T = cleanPeaks(obj, T)
            %CLEANPEAKS  The peak table as the analysis needs it. The final
            %   fit is accepted, so its quality flags (R², converged, at
            %   bound, ...) are stage 3's business, not data; and what every
            %   spectrum shares (laser, sample, exposure) is a measurement
            %   condition, not a column.
            if isempty(T), return, end
            vn = string(T.Properties.VariableNames);
            drop = ["Fraction" "R2" "Converged" "AtBound" "Fitted" "Flag" "Reason" ...
                "Jump" "Source" "Component"];
            meta = strings(1, 0);
            try, meta = string(obj.App.FinalFits.Meta.Properties.VariableNames); catch, end
            for c = setdiff(meta, ["Name" obj.trackVar()])
                if ismember(c, vn) && ~variesCol(T.(c)), drop(end+1) = c; end %#ok<AGROW>
            end
            T = T(:, ~ismember(vn, drop));
        end

        function [V, S] = fittedVariables(obj)
            %FITTEDVARIABLES  Every quantity of every peak as a column vector
            %   over the series: V lists them (name, size, range, the first
            %   values), S holds them as peaks.<peak>.<quantity>, with the
            %   series variable beside each.
            V = table(); S = struct();
            T = obj.cleanPeaks(obj.analysisTable("peaks"));
            if isempty(T) || ~ismember("Term", string(T.Properties.VariableNames)), return, end
            xv = obj.trackVar();
            vn = string(T.Properties.VariableNames);
            qty = vn(arrayfun(@(c) isnumeric(T.(c)), vn));
            qty = setdiff(qty, ["Index" xv], "stable");
            names = strings(0, 1); n = zeros(0, 1); rng = strings(0, 1); first = strings(0, 1);
            for t = reshape(unique(string(T.Term), "stable"), 1, [])
                R = T(string(T.Term) == t, :);
                if ismember(xv, vn), [~, o] = sort(R.(xv)); R = R(o, :); end
                p = matlab.lang.makeValidName(obj.App.peakName(t));
                if ismember(xv, vn), S.(p).(matlab.lang.makeValidName(xv)) = R.(xv); end
                for q = qty
                    v = double(R.(q));
                    S.(p).(q) = v;
                    names(end+1, 1) = p + "." + q; %#ok<AGROW>
                    n(end+1, 1) = numel(v); %#ok<AGROW>
                    rng(end+1, 1) = sprintf("%.4g … %.4g", min(v), max(v)); %#ok<AGROW>
                    first(end+1, 1) = strjoin(compose("%.4g", v(1:min(3, end))'), ", ") + ...
                        ifelse(numel(v) > 3, ", …", ""); %#ok<AGROW>
                end
            end
            V = table(names, n, rng, first, VariableNames=["Variable" "n" "Range" "Values"]);
        end

        function showVariables(obj)
            %SHOWVARIABLES  The fitted variables by name, to use in your own
            %   analysis, and to send to the MATLAB workspace.
            [V, S] = obj.fittedVariables();
            if isempty(V)
                uialert(obj.App.Fig, "There are no final fits yet: save them in " + ...
                    "stage 3 (Final save).", "No variables"); return
            end
            th = raman.app.ui.Theme.colors();
            f = obj.App.own(raman.app.ui.window(Name="Variables", Position=RamanApp.fitToScreen([780 560])));
            movegui(f, "center");
            g = uigridlayout(f, [2 1], Padding=[10 10 10 10], RowSpacing=8, ...
                BackgroundColor=th.Workspace);
            g.RowHeight = {'1x', 34};
            c = raman.app.ui.Card(g, "Fitted variables", Fold="none", Undock=false);
            t = raman.app.ui.HtmlTable(uigridlayout(c.Body, [1 1], Padding=[0 0 0 0]), ...
                Data=V, Card=c, App=obj.App, Multiselect=true, Mono=1, ...
                ColumnWidth={'auto', 'auto', 'auto', '1x'}, ...
                Tooltip="peaks.<peak>.<quantity>: a column vector, one value per " + ...
                        "spectrum, in the order of " + obj.trackVar());
            t.FitHook = @() [];
            c.addTool("Selected", @() send(true), Icon="workspace", ...
                Tooltip="Send the selected variables to the MATLAB workspace (in peaks)");
            c.addTool("Send all", @() send(false), Icon="workspace", Primary=true, ...
                Tooltip="Send every variable to the MATLAB workspace, as the struct peaks");
            b = uigridlayout(g, [1 2], Padding=[0 0 0 0], BackgroundColor=th.Workspace);
            b.ColumnWidth = {'1x', 90};
            uilabel(b, Text="In MATLAB:  peaks." + V.Variable(1), FontName="Consolas", ...
                FontColor=th.Muted);
            uibutton(b, Text="Close", ButtonPushedFcn=@(~,~) delete(f));
            raman.app.ui.Theme.apply(f);

            function send(selected)
                P = S;
                if selected
                    k = t.Selection;
                    if isempty(k), uialert(f, "Select the rows to send.", "Nothing selected"); return, end
                    P = struct();
                    for nm = V.Variable(k)'
                        parts = split(nm, ".");
                        P.(parts(1)).(parts(2)) = S.(parts(1)).(parts(2));
                    end
                    % each peak keeps its series variable beside it
                    xv = matlab.lang.makeValidName(obj.trackVar());
                    for p = string(fieldnames(P))'
                        if isfield(S.(p), xv), P.(p).(xv) = S.(p).(xv); end
                    end
                end
                assignin("base", "peaks", P);
                obj.App.say("Sent to the MATLAB workspace as peaks (e.g. peaks.%s).", V.Variable(1));
            end
        end

        function viewAnalysisTable(obj)
            T = obj.analysisTable();
            f = obj.App.own(raman.app.ui.window(Name="Data: " + ...
                obj.DATASET_LABELS(obj.DATASETS == string(obj.App.Ctrl.anSet.Value)), ...
                Position=RamanApp.fitToScreen([900 520])));
            g = uigridlayout(f, [1 1]);
            uitable(g, Data=T, RowName={});
        end

        function saveAnalysis(obj, loud)
            if nargin < 2, loud = true; end
            P = obj.App.Project;
            if isempty(P)
                if loud, uialert(obj.App.Fig, "File > New project first.", "No project"); end
                return
            end
            which = string(obj.App.Ctrl.anSet.Value);
            T = obj.analysisTable();
            if ~isempty(T), P.saveTable(T, "physics.custom", which + " table"); end
            R = obj.AnalysisFit;
            if ~isempty(R)
                base = raman.project.Project.safeName(R.Name);
                P.saveTable(R.paramTable(), "physics.custom", base + " parameters");
                if ~isempty(obj.App.PhysicsData)
                    P.saveTable(obj.App.PhysicsData, "physics.custom", base + " data");
                end
                s = raman.physics.paramStruct(R);
                s.Model = string(obj.App.Ctrl.phTrend.Value);
                s.X = string(obj.App.Ctrl.anX.Value); s.Y = string(obj.App.Ctrl.anY.Value);
                if isKey(obj.Derived, which), s.NewColumns = obj.Derived(which); end
                P.saveSettings("physics.custom", s, Name=base + ".json");
            end
            obj.App.wrote(P.folder("physics.custom"), "Your analysis saved.");
        end

        % =================================================================
        %  Shared
        % =================================================================
        function onTab(obj)
            %ONTAB  Each tab shows its own result.
            t = obj.currentTab();
            page = obj.Reports.(t);
            if strlength(page) == 0, page = "<p class=muted>Nothing fitted on this tab yet.</p>"; end
            obj.App.Ctrl.phReport.HTMLSource = reportPage(page);
            % The card is named for what the analysis asks for.
            card = obj.App.Ctrl.phInputs;
            switch obj.Tabs.SelectedTab.Title
                case "  Klemens  "
                    card.Title = "Model inputs";
                    obj.plotKlemens();
                case "  Spectral weight  "
                    card.Title = "Regions and integration";
                    obj.refreshWeightSources(); obj.refreshWeightVars(); obj.plotWeight();
                otherwise
                    card.Title = "Choose, derive and fit";
                    obj.refreshAnalysis();
            end
            obj.fitInputs();
        end

        function fitInputs(obj)
            %FITINPUTS  The inputs card as tall as the tab's controls; the
            %   fitted numbers under it take the rest of the column.
            if isempty(obj.LeftGrid) || ~isgraphics(obj.LeftGrid) || isempty(obj.Tabs), return, end
            t = obj.Tabs.SelectedTab;
            if isempty(t), return, end
            gl = findobj(t.Panel.Children, "flat", "Type", "uigridlayout");
            if isempty(gl), return, end
            rh = gl(1).RowHeight; s = 0; n = 0;
            for i = 1:numel(rh)
                v = rh{i};
                if isnumeric(v), s = s + v; if v > 0, n = n + 1; end
                elseif strcmp(v, 'fit'), s = s + 40; n = n + 1;
                end
            end
            s = s + gl(1).RowSpacing * max(n - 1, 0) + gl(1).Padding(2) + gl(1).Padding(4) + 34 + 8;
            obj.LeftGrid.RowHeight = {round(s), '1x'};
        end

        function onShow(obj)
            obj.refreshWeightSources();
            obj.refreshWeightVars();
        end

        function doPhysics(obj)
            %DOPHYSICS  The Fit of whichever tab is on show.
            switch obj.Tabs.SelectedTab.Title
                case "  Klemens  ", obj.fitKlemens();
                case "  Spectral weight  ", obj.fitRegions();
                otherwise, obj.fitAnalysis();
            end
        end

        function updatePhysicsControls(obj)
            %UPDATEPHYSICSCONTROLS  w0 is shown only for a width fit.
            isWidth = raman.physics.targetFor(string(obj.App.Ctrl.phQty.Value)) == "width";
            obj.showRow("omega0", isWidth);
            obj.drawFormula();
            obj.refreshWeightSources();
            obj.fitInputs();
        end

        function refreshTrendList(obj)
            %REFRESHTRENDLIST  Every trend model, built in or yours.
            T = raman.model.library(AsTable=true, Refresh=true, Kind="trend");
            if isempty(T), return, end
            items = T.Name;
            yours = T.Source ~= "builtin";
            items(yours) = items(yours) + "   (yours)";
            for c = ["phTrend" "swModel"]
                if ~isfield(obj.App.Ctrl, c), continue, end
                d = obj.App.Ctrl.(c);
                old = string(d.Value);
                d.Items = cellstr(items); d.ItemsData = cellstr(T.Name);
                if ismember(old, T.Name), d.Value = char(old);
                elseif c == "swModel" && ismember("powerLawT", T.Name), d.Value = 'powerLawT';
                end
            end
        end

        function showCustomTrend(obj)
            %SHOWCUSTOMTREND  Type a model in: x is the variable, every other
            %   symbol a parameter to fit.
            obj.App.showCustomComponent("trend");
            obj.refreshTrendList();
        end

        function physicsFullRange(obj)
            v = [];
            if ~isempty(obj.App.Tracks) && strlength(obj.App.Tracks.Var) > 0
                v = obj.App.Tracks.Data.(obj.App.Tracks.Var);
            elseif ~isempty(obj.App.Working) && ismember("Temperature", obj.App.Working.vars)
                v = obj.App.Working.meta.Temperature;
            end
            v = v(isfinite(v));
            if isempty(v), return, end
            obj.App.Ctrl.phTmin.Value = floor(min(v));
            obj.App.Ctrl.phTmax.Value = ceil(max(v));
        end

        function showRow(obj, name, tf)
            if isempty(obj.Grid) || ~isgraphics(obj.Grid) || ~isfield(obj.RowOf, name), return, end
            row = obj.RowOf.(name);
            on = matlab.lang.OnOffSwitchState(tf);
            for c = reshape(obj.Grid.Children, 1, [])
                try, lr = c.Layout.Row; catch, continue, end
                if any(lr(1):lr(end) == row) && isprop(c, "Visible"), c.Visible = on; end
            end
            h = obj.Grid.RowHeight;
            if tf, h{row} = obj.RowH0{row}; else, h{row} = 0; end
            obj.Grid.RowHeight = h;
        end

        function onQuantityChanged(obj)
            obj.updatePhysicsControls();
            obj.fillOmega0();
        end

        function onTermChanged(obj)
            obj.fillOmega0();
        end

        function fillOmega0(obj)
            if raman.physics.targetFor(string(obj.App.Ctrl.phQty.Value)) ~= "width", return, end
            obj.omega0FromShift();
        end

        function omega0FromShift(obj)
            %OMEGA0FROMSHIFT  w0 from the shift fit of this peak, or else the
            %   coldest measured centre, a start that can be typed over.
            if strlength(obj.ShiftOmega0Term) > 0 && ...
                    obj.ShiftOmega0Term == string(obj.App.Ctrl.phTerm.Value) && ...
                    isfinite(obj.ShiftOmega0)
                obj.App.Ctrl.phOmega0.Value = obj.ShiftOmega0;
                obj.App.say("w0 = %.4f cm^-1, from the shift fit of %s.", ...
                    obj.ShiftOmega0, obj.ShiftOmega0Term);
                return
            end
            if isempty(obj.App.Tracks), return, end
            try
                [x, c] = obj.App.Tracks.curve(string(obj.App.Ctrl.phTerm.Value), "Centre");
                good = isfinite(x) & isfinite(c);
                if ~any(good), return, end
                x = x(good); c = c(good);
                obj.App.Ctrl.phOmega0.Value = c(find(x == min(x), 1));
                obj.App.say("w0 = %.4f cm^-1, the coldest measured centre of %s. " + ...
                    "Fit its Centre for a better one, or type your own.", ...
                    obj.App.Ctrl.phOmega0.Value, string(obj.App.Ctrl.phTerm.Value));
            catch ME
                obj.App.say("%s", ME.message);
            end
        end

        function [source, term, quantity] = physicsSource(obj)
            source = []; term = ""; quantity = "";
            if isempty(obj.App.Tracks)
                uialert(obj.App.Fig, "Build the peak parameters first (stage 4).", ...
                    "No peak parameters");
                return
            end
            source = obj.App.Tracks;
            term = string(obj.App.Ctrl.phTerm.Value);
            quantity = string(obj.App.Ctrl.phQty.Value);
        end

        function plotPhysics(obj)
            %PLOTPHYSICS  Redraw whichever result is current.
            obj.onTab();
        end

        function drawData(~, ax, x, y, e, name, col)
            hold(ax, "on");
            ok = isfinite(x) & isfinite(y);
            if any(isfinite(e(ok)) & e(ok) > 0)
                ee = e(ok); ee(~isfinite(ee)) = 0;
                errorbar(ax, x(ok), y(ok), ee, "o", Color=col, MarkerFaceColor=col, ...
                    MarkerSize=5, CapSize=3, LineWidth=1, DisplayName=name);
            else
                plot(ax, x(ok), y(ok), "o", Color=col, MarkerFaceColor=col, ...
                    MarkerSize=5, DisplayName=name);
            end
            hold(ax, "off"); box(ax, "on");
        end

        function drawFit(~, ax, R, x, name, col, extrap, scale)
            %DRAWFIT  The fitted curve: solid over the fitted range, dotted
            %   beyond it when EXTRAP.
            if nargin < 8, scale = 1; end
            x = x(isfinite(x));
            if isempty(x), return, end
            lo = max(min(x), R.Range(1)); hi = min(max(x), R.Range(2));
            hold(ax, "on");
            xi = linspace(lo, hi, 300)';
            nm = name; if strlength(nm) == 0, nm = "fit"; end
            vis = "on"; if strlength(name) == 0, vis = "off"; end
            plot(ax, xi, R.Model.eval(R.P, xi) / scale, "-", Color=col, LineWidth=1.8, ...
                DisplayName=nm, HandleVisibility=vis);
            if extrap
                for seg = {linspace(min(x), lo, 60)', linspace(hi, max(x), 60)'}
                    s = seg{1};
                    if numel(unique(s)) < 2, continue, end
                    plot(ax, s, R.Model.eval(R.P, s) / scale, ":", Color=col, ...
                        LineWidth=1.4, HandleVisibility="off");
                end
            end
            hold(ax, "off");
        end

        function clearPhysicsAxes(obj)
            ax = obj.App.Ax.physics;
            delete(allchild(ax));
            legend(ax, "off");
            ax.XLimMode = "auto"; ax.YLimMode = "auto";
            title(ax, "");
        end

        function reportFits(obj, fits, names, tab, extra)
            %REPORTFITS  Each fit as a table: parameter, value ± error, unit,
            %   with R², RMSE, AIC and the number of points under it. Fits
            %   of one model side by side when they share their parameters.
            arguments
                obj
                fits cell
                names (1,:) string
                tab (1,1) string = obj.currentTab()
                extra (1,1) string = ""
            end
            html = ""; plain = strings(0,1);
            for k = 1:numel(fits)
                R = fits{k};
                nm = names(min(k, numel(names)));
                T = R.paramTable();
                rows = "";
                for i = 1:height(T)
                    st = "";
                    if strlength(T.Status(i)) > 0
                        st = "<span class=tag>" + T.Status(i) + "</span>";
                    end
                    err = "";
                    if isfinite(T.StdErr(i)) && T.StdErr(i) > 0
                        err = "± " + num(T.StdErr(i));
                    end
                    rows = rows + "<tr><td class=p>" + symbolOf(T.Parameter(i)) + ...
                        "</td><td class=v>" + num(T.Value(i)) + "</td><td class=e>" + ...
                        err + "</td><td class=u>" + unitOf(T.Unit(i)) + "</td><td>" + ...
                        st + "</td></tr>";
                    plain(end+1) = sprintf("%s %s +- %s", T.Parameter(i), ...
                        num(T.Value(i)), num(T.StdErr(i))); %#ok<AGROW>
                end
                q = sprintf("R² = %.4f &nbsp;·&nbsp; RMSE %s &nbsp;·&nbsp; AIC %.1f " + ...
                    "&nbsp;·&nbsp; %d points", R.GOF.R2, num(R.GOF.RMSE), R.GOF.AIC, ...
                    R.GOF.nPoints);
                if ~R.Converged, q = q + " &nbsp;<span class=warn>did not converge</span>"; end
                html = html + "<div class=fit><div class=h>" + nm + ...
                    "</div><table>" + rows + "</table><div class=q>" + q + "</div></div>";
                plain(end+1) = sprintf("%s: R^2 %.6f  AIC %.2f", nm, R.GOF.R2, R.GOF.AIC); %#ok<AGROW>
            end
            if strlength(extra) > 0, html = html + extra; end
            obj.setReport(tab, html, strjoin(plain, newline));
            if ~isempty(fits)
                obj.App.say("%s: R^2 = %.6f", names(1), fits{1}.GOF.R2);
            end
        end

        function setReport(obj, tab, html, plain)
            %SETREPORT  Keep a tab's result; show it if that tab is on screen.
            obj.Reports.(tab) = html;
            obj.ReportPlain = plain;
            if obj.currentTab() == tab
                obj.App.Ctrl.phReport.HTMLSource = reportPage(html);
            end
        end

        function t = currentTab(obj)
            t = "klemens";
            if isempty(obj.Tabs) || ~isvalid(obj.Tabs), return, end
            switch obj.Tabs.SelectedTab.Title
                case "  Spectral weight  ", t = "weight";
                case "  Your analysis  ",   t = "analysis";
            end
        end

        function drawFormula(obj)
            %DRAWFORMULA  The model being fitted, typeset, for the quantity
            %   and decay chosen.
            if ~isfield(obj.App.Ax, "phFormula") || ~isgraphics(obj.App.Ax.phFormula), return, end
            ax = obj.App.Ax.phFormula;
            delete(allchild(ax));
            width = raman.physics.targetFor(string(obj.App.Ctrl.phQty.Value)) == "width";
            m = string(obj.App.Ctrl.phModel.Value);
            n3 = "\left[1+\frac{2}{e^{x}-1}\right]";
            n4 = "\left[1+\frac{3}{e^{y}-1}+\frac{3}{(e^{y}-1)^{2}}\right]";
            % The four-phonon bracket goes on a line of its own: one line
            % holding both is wider than the panel.
            if width
                three = "$\Gamma(T)=\Gamma_0+A\," + n3 + "$";
                more  = "$\qquad\quad+\;B\," + n4 + "$";
            else
                three = "$\omega(T)=\omega_0-C\," + n3 + "$";
                more  = "$\qquad\quad-\;D\," + n4 + "$";
            end
            xdef = "$x=\frac{\hbar\omega_0}{2k_BT}$";
            ydef = "$x=\frac{\hbar\omega_0}{2k_BT},\qquad y=\frac{\hbar\omega_0}{3k_BT}$";
            % One entry per line: the label in the margin, the formula.
            switch m
                case "klemens",   L = {"3-phonon", three; "", xdef};
                case "balkanski", L = {"3 + 4", three; "", more; "", ydef};
                otherwise,        L = {"3-phonon", three; "3 + 4", three; ...
                                       "", more; "", ydef};
            end
            col = [0.20 0.28 0.42]; muted = [0.45 0.47 0.53];
            n = size(L, 1);
            ys = 0.92 - (0:n-1) * min(0.26, 0.84 / max(n - 1, 1));
            for k = 1:n
                if strlength(L{k,1}) > 0
                    text(ax, 0, ys(k), L{k,1}, FontSize=10, Color=muted, ...
                        VerticalAlignment="middle");
                end
                fs = 14; if k == n, fs = 12; end
                text(ax, 0.17, ys(k), L{k,2}, Interpreter="latex", FontSize=fs, ...
                    Color=col, VerticalAlignment="middle");
            end
            if width
                text(ax, 0.17, ys(end) - 0.16, ...
                    "ω₀ is held at the value from the shift fit.", ...
                    FontSize=10, Color=muted);
            end
        end

        function reportPhysics(obj, R, varargin)
            obj.reportFits({R}, R.Name);
        end

        function showCorrelation(obj)
            if isempty(obj.App.Physics)
                uialert(obj.App.Fig, "Run a fit first.", "No fit"); return
            end
            C = obj.App.Physics.correlation();
            f = obj.App.own(raman.app.ui.window(Name="Parameter correlations", Position=[260 260 560 300]));
            g = uigridlayout(f, [2 1]);
            g.RowHeight = {'fit', '1x'};
            l = uilabel(g, Text="Above about 0.95, two parameters are close to one " + ...
                "measurement and their separate error bars are optimistic.", ...
                FontColor=[0.4 0.4 0.45], WordWrap="on");
            raman.app.ui.Theme.quiet(l, uitable(g, Data=C));
        end

        function loadExternal(obj)
            [f, p] = uigetfile({'*.txt;*.csv;*.dat', 'Two-column data'; '*.*', 'All'}, ...
                "Susceptibility, magnetisation, resistivity...");
            figure(obj.App.Fig);
            if isequal(f, 0), return, end
            ws = warning("off", "raman:physics:outsideRange");
            try
                obj.App.External = raman.physics.external(string(fullfile(p, f)));
            catch ME
                warning(ws);
                uialert(obj.App.Fig, ME.message, "Could not read that file"); return
            end
            warning(ws);
            obj.App.say("Loaded %s: it is in Your analysis, data 'File loaded for " + ...
                "comparison', and in the Figures stage.", f);
        end

        function exportPhysics(obj)
            d = obj.App.pickFolderFor("Where should the analysis go?");
            if strlength(d) == 0, return, end
            try
                for k = 1:numel(obj.KlemensFits)
                    R = obj.KlemensFits{k};
                    writetable(R.paramTable(), fullfile(d, ...
                        matlab.lang.makeValidName(R.Name) + "_parameters.csv"));
                end
                if ~isempty(obj.Regions)
                    writetable(obj.weightTable(), fullfile(d, "spectral_weight_all_regions.csv"));
                    for k = 1:numel(obj.Regions)
                        if isempty(obj.Regions(k).Fit), continue, end
                        writetable(obj.Regions(k).Fit.paramTable(), fullfile(d, ...
                            matlab.lang.makeValidName(obj.Regions(k).Name) + "_fit.csv"));
                    end
                end
                if ~isempty(obj.AnalysisFit)
                    writetable(obj.AnalysisFit.paramTable(), fullfile(d, "your_analysis_fit.csv"));
                end
                if ~isempty(obj.App.PhysicsData)
                    writetable(obj.App.PhysicsData, fullfile(d, "plotted_data.csv"));
                end
            catch ME
                uialert(obj.App.Fig, ME.message, "Export failed"); return
            end
            obj.App.say("Analysis written to %s", d);
        end

        function copyResult(obj)
            %COPYRESULT  What this tab shows, on the clipboard: the data with
            %   each fit evaluated at its points, then each fit's parameters.
            switch obj.currentTab()
                case "klemens"
                    fits = obj.KlemensFits;
                    names = ["3-phonon" "3+4-phonon"];
                    if ~isempty(obj.App.PhysicsSource) && isfield(obj.App.PhysicsSource, "model") ...
                            && obj.App.PhysicsSource.model == "balkanski"
                        names = "3+4-phonon";
                    end
                    D = obj.App.PhysicsData;
                    if isempty(fits) || isempty(D), D = table(); end
                    xn = obj.trackVar(); yn = string(obj.App.Ctrl.phQty.Value);
                    if ~isempty(D)
                        D.Properties.VariableNames = [xn, yn, yn + "_err"];
                        for k = 1:numel(fits)
                            D.("fit " + names(k)) = fits{k}.Model.eval(fits{k}.P, D.(xn));
                        end
                    end
                case "weight"
                    D = obj.weightTable();
                    fits = {}; names = string.empty(1,0);
                    var = string(obj.App.Ctrl.swVar.Value);
                    for k = 1:numel(obj.Regions)
                        R = obj.Regions(k).Fit;
                        if isempty(R) || ~ismember(var, string(D.Properties.VariableNames))
                            continue
                        end
                        D.("fit " + obj.Regions(k).Name) = R.Model.eval(R.P, D.(var));
                        fits{end+1} = R; names(end+1) = obj.Regions(k).Name; %#ok<AGROW>
                    end
                otherwise
                    [x, y, e, xn, yn] = obj.analysisXY();
                    D = table();
                    if ~isempty(x)
                        D = table(x, y, e, VariableNames=[xn, yn, yn + "_err"]);
                    end
                    fits = {}; names = string.empty(1,0);
                    R = obj.AnalysisFit;
                    if ~isempty(R) && ~isempty(D)
                        D.fit = R.Model.eval(R.P, x);
                        fits = {R}; names = string(obj.App.Ctrl.phTrend.Value);
                    end
            end
            if isempty(D) || height(D) == 0
                obj.App.say("Nothing on this tab to copy yet.");
                return
            end
            P = cell(1, numel(fits));
            for k = 1:numel(fits)
                T = fits{k}.paramTable();
                T = T(:, ["Parameter" "Value" "StdErr" "Unit" "Status"]);
                T = addvars(T, repmat(names(k), height(T), 1), Before=1, ...
                    NewVariableNames="Fit");
                T.R2 = repmat(fits{k}.GOF.R2, height(T), 1);
                P{k} = T;
            end
            n = raman.util.copyTable(D, P{:});
            obj.App.say("Copied %d rows and %d fit(s) to the clipboard.", n - ...
                sum(cellfun(@height, P)), numel(fits));
        end

        function physicsToWorkspace(obj)
            %PHYSICSTOWORKSPACE  Everything, as one struct, into the workspace.
            s = struct();
            for k = obj.DATASETS
                T = obj.analysisTable(k);
                if ~isempty(T), s.(k) = T; end
            end
            s.klemensFits = obj.KlemensFits;
            if ~isempty(obj.Regions), s.regions = obj.Regions; end
            if ~isempty(obj.AnalysisFit), s.analysisFit = obj.AnalysisFit; end
            if ~isempty(obj.App.Physics)
                s.lastFitParams = raman.physics.paramStruct(obj.App.Physics);
            end
            assignin("base", "raman", s);
            assignin("base", "physicsFit", obj.App.Physics);
            if ~isempty(obj.App.Weight), assignin("base", "spectralWeight", obj.App.Weight); end
            obj.App.say("Workspace: 'raman' holds every table (%s) and fit; " + ...
                "physicsFit is the last fit.", strjoin(string(fieldnames(s))', ", "));
        end

        function saveToProject(obj)
            %SAVETOPROJECT  The Klemens fits; the other tabs save their own.
            P = obj.App.Project;
            if isempty(P) || isempty(obj.KlemensFits), return, end
            names = ["3-phonon" "3+4-phonon"];
            if obj.App.PhysicsSource.model == "balkanski", names = "3+4-phonon"; end
            for k = 1:numel(obj.KlemensFits)
                R = obj.KlemensFits{k};
                base = raman.project.Project.safeName(obj.App.peakName( ...
                    obj.App.PhysicsSource.term) + " " + obj.App.PhysicsSource.quantity + ...
                    " " + names(k));
                P.saveTable(R.paramTable(), "physics.anharmonic", base + " parameters");
                s = raman.physics.paramStruct(R);
                s.Track = obj.App.PhysicsSource.term;
                s.Quantity = obj.App.PhysicsSource.quantity;
                s.FitRange = [obj.App.Ctrl.phTmin.Value obj.App.Ctrl.phTmax.Value];
                P.saveSettings("physics.anharmonic", s, Name=base + ".json");
            end
            if ~isempty(obj.App.PhysicsData)
                P.saveTable(obj.App.PhysicsData, "physics.anharmonic", ...
                    raman.project.Project.safeName(obj.App.peakName( ...
                    obj.App.PhysicsSource.term) + " " + obj.App.PhysicsSource.quantity) + " data");
            end
        end
    end
end

% =========================================================================
function v = ifelse(c, a, b)
if c, v = a; else, v = b; end
end

function tf = variesCol(v)
%VARIESCOL  Does a column differ from row to row?
v = v(:);
if isnumeric(v) || islogical(v), v = v(~isnan(double(v)));
else, v = string(v); v = v(~ismissing(v) & strlength(v) > 0);
end
tf = numel(unique(v)) > 1;
end

function l = lab(g, r, c, text)
l = uilabel(g, Text=text);
l.Layout.Row = r; l.Layout.Column = c;
end

function place(h, r, c)
h.Layout.Row = r; h.Layout.Column = c;
end

function setItems(d, items, prefer)
old = string(d.Value);
d.Items = cellstr(items);
if any(items == old), d.Value = char(old);
elseif ~isempty(prefer), d.Value = char(prefer(1));
end
end

function s = quantityLabel(q)
switch string(q)
    case "Centre", s = "Raman shift (cm⁻¹)";
    case "FWHM",   s = "FWHM (cm⁻¹)";
    case "Height", s = "Height";
    case "Area",   s = "Integrated area";
    otherwise,     s = string(q);
end
end

function s = weightLabel(q)
switch string(q)
    case "Delta",  s = "|A − A(ref)|";
    case "RelPct", s = "Change from reference (%)";
    otherwise,     s = "Spectral weight (area)";
end
end

function page = reportPage(body)
% The result panel's page: the body, in the window's font and colours.
th = raman.app.ui.Theme.colors();
hex = @(c) sprintf("#%02x%02x%02x", round(255 * c));
css = "body{font-family:'Segoe UI',Helvetica,Arial,sans-serif;font-size:12.5px;" + ...
    "color:" + hex(th.Text) + ";margin:6px 8px;background:" + hex(th.Card) + "}" + ...
    ".fits{display:flex;flex-wrap:wrap;gap:18px}" + ...
    ".fit{min-width:260px;margin-bottom:8px}.wide{flex:1 1 100%}" + ...
    ".fits>p{flex:1 1 100%}" + ...
    "p{margin:2px 0 6px 0}" + ...
    ".h{font-weight:600;color:" + hex(th.Accent) + ";margin-bottom:3px}" + ...
    "table{border-collapse:collapse}" + ...
    "td{padding:2px 10px 2px 0;white-space:nowrap}" + ...
    "tr.th td{color:#6b7280;font-size:11.5px;border-bottom:1px solid #e3e6ec}" + ...
    "td.p{font-style:italic;min-width:34px}td.v{text-align:right;font-variant-numeric:tabular-nums}" + ...
    "td.e{color:#4b5563;font-variant-numeric:tabular-nums}td.u{color:#6b7280}" + ...
    ".q{color:#4b5563;font-size:11.5px;margin-top:3px}" + ...
    ".tag{font-size:10.5px;color:#92400e;background:#fef3c7;border-radius:3px;padding:0 4px}" + ...
    ".warn{color:#b91c1c}.muted{color:#6b7280}" + ...
    ".verdict{margin-top:6px;padding:5px 8px;background:#eef4ff;border-left:3px solid " + ...
    hex(th.Accent) + ";border-radius:2px}";
css = raman.app.ui.Theme.retint(css);
page = "<html><head><meta charset='utf-8'><style>" + css + "</style></head><body>" + ...
    "<div class=fits>" + body + "</div></body></html>";
% The verdict and notes span the whole width, below the fits.
page = replace(page, "<div class=verdict>", "</div><div class=verdict>");
end

function s = num(v)
% Four significant figures, no exponent where it is not needed.
if ~isfinite(v), s = "n/a"; return, end
s = string(sprintf("%.4g", v));
end

function s = symbolOf(p)
% A parameter by its physics symbol.
map = struct('w0', "ω₀", 'C', "C", 'D', "D", 'G0', "Γ₀", 'A', "A", 'B', "B", ...
    'Tc', "T<sub>c</sub>", 'beta', "β", 'c0', "c₀", 'n', "n", 'a0', "a₀", 'a1', "a₁");
p = string(p);
if isfield(map, p), s = map.(p); else, s = p; end
end

function s = unitOf(u)
s = replace(string(u), ["cm^-1" "^-1"], ["cm⁻¹" "⁻¹"]);
end

function D = differenceSet(S, var, ref)
% Each spectrum less the one measured nearest REF (in VAR), on that
% spectrum's own wavenumbers: I(w, T) - I(w, T_ref).
if ~ismember(var, S.vars) || ~any(isfinite(S.meta.(var)))
    error("raman:app:noVariable", "The spectra carry no %s to find the " + ...
        "reference by.", var);
end
v = double(S.meta.(var));
[gap, k0] = min(abs(v - ref));
if ~isfinite(gap)
    error("raman:app:noReference", "No spectrum at %s = %g.", var, ref);
end
r = S.get(k0);
D = S.apply(@(s) s.withY(s.y - interp1(r.x, r.y, s.x, "linear", NaN), ...
    "minusReference", struct('var', var, 'ref', v(k0))), Label="minusReference");
end

function T = addDerived(T, ex)
% "name = expression" in the table's columns, element by element.
tok = regexp(ex, "^\s*([A-Za-z]\w*)\s*=\s*(.+)$", "tokens", "once");
if isempty(tok)
    error("raman:app:badColumn", "Write it as  name = expression,  e.g.  ratio = Area ./ Height");
end
name = string(tok{1}); body = string(tok{2});
vn = string(T.Properties.VariableNames);
% Longest names first, so "Area_err" is not read as "Area" + "_err".
[~, o] = sort(strlength(vn), "descend");
for c = vn(o)
    body = regexprep(body, "(?<![\w.'""])" + c + "(?!\w)", "T.('" + c + "')");
end
f = str2func("@(T) " + body);
v = f(T);
if ~isnumeric(v) && ~islogical(v), error("raman:app:badColumn", "The result is not a number."); end
if isscalar(v), v = repmat(v, height(T), 1); end
if numel(v) ~= height(T)
    error("raman:app:badColumn", "The result has %d values; the table has %d rows.", ...
        numel(v), height(T));
end
T.(name) = v(:);
end

function s = niceName(col)
% A column by the name the Peaks stage gives it (with its unit), else as is.
L = raman.app.PeaksStage.LABELS;
s = string(col);
if isfield(L, col)
    s = L.(col)(1);
    if strlength(L.(col)(2)) > 0, s = s + " (" + L.(col)(2) + ")"; end
end
end
