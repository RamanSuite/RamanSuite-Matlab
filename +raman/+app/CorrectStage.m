classdef CorrectStage < raman.app.Stage
%CORRECTSTAGE  Stage 2: the correction pipeline, with before and after.
%
%   Part of the RamanApp window. The application object owns the data
%   and the shell; this owns one piece of the behaviour and reaches the
%   rest through App.
%
%   See also RamanApp, raman.app.Stage

    properties
        % What the last run of the pipeline produced, step by step: the key of
        % the folder it belongs in, the spectra, and the settings that made
        % them. Kept so that each step can be written on its own, with exactly
        % the settings that produced it, long after the run.
        % Each step also keeps what it read and what that was called, so its
        % own before and after can be put on screen at any time.
        Steps struct = struct('key', {}, 'set', {}, 'settings', {}, 'what', {}, ...
                              'input', {}, 'inputLabel', {})
        Cal                     % the last calibration fitted from the standard
        CalRange (1,:) double = []   % the range the standard is fitted over
        CalDialog               % raman.app.ui.CalibrationDialog
        % Fixes and bounds set by hand on the standard's line fit, one
        % element per parameter; see raman.correct.calibrateAxis Params.
        CalParams struct = struct('Name', {}, 'Value', {}, 'Fixed', {}, ...
                                  'Lower', {}, 'Upper', {})
        % Which step's before/after is on screen: a step name, or "chain"
        % for the stage input against the end of the chain.
        Showing (1,1) string = "chain"
        % The open dark-fit window: its figure, read-outs and axes.
        DarkFit = []
        % Each step's card: its panel and grid, by step name.
        Cards = struct()
        % The open filter-correction window: figure, read-out and axes.
        FilterFit = []
        % A fingerprint of what the before/after panels show, so arriving
        % at the stage redraws them only when something has changed.
        DrawnSig (1,1) string = ""
        % The sequence list: its grid, each step's row, and the step whose
        % settings are open in the inspector.
        SeqGrid = []            % holds the chain's ticks, out of sight
        SeqList = []            % raman.app.ui.HtmlList: the sequence
        InspCard = []           % the card of the selected step's settings
        Selected (1,1) string = "dark"
        TickOrder string = strings(1, 0)   % the steps in the order they were ticked
    end

    properties (Constant)
        % What a calibration line may be fitted with. The lineshapes are the
        % library's own, so anything you write yourself can be used here too;
        % centroid and max fit nothing at all and are here for comparison.
        CAL_SHAPES = ["lorentzian" "voigt" "gaussian" "pseudoVoigt" ...
                      "centroid" "max"]
    end

    methods (Static)
        function S = stepSpecs()
            %STEPSPECS  The corrections, in the order they belong in.
            %
            %   One row per step: what it is called, the folder it writes, the
            %   tick that includes it in the whole chain, and the picker that
            %   says what it reads. Every part of the stage is generated from
            %   this, so a correction is added by adding a row and a case in
            %   RUNSTEP, and nothing else has to be kept in step with it.
            % Baseline sits after the filter and before normalising: a
            % fluorescence background is removed before the spectra are
            % scaled, and before the Bose factor (it is not thermally populated).
            S = struct( ...
                'Name',   {"dark", "si", "filter", "baseline", "norm", "bose"}, ...
                'Key',    {"corrected.dark", "corrected.si", ...
                           "corrected.filter", "corrected.baseline", "corrected.norm", ...
                           "corrected.bose"}, ...
                'Enable', {"useDark", "useCal", "useResp", "useBaseline", "useNorm", "useBose"}, ...
                'Source', {"srcDark", "srcSi", "srcFilter", "srcBaseline", "srcNorm", "srcBose"}, ...
                'Title',  {"Dark subtraction", "Wavenumber calibration", ...
                           "Filter correction", "Baseline (fluorescence)", "Normalise", ...
                           "Bose thermal factor"}, ...
                'Note',   {"Subtract the dark or background reference", ...
                           "Shift the wavenumber axis onto the standard", ...
                           "Divide out the instrument (filter) response curve", ...
                           "Subtract a smooth baseline found by asymmetric least " + ...
                           "squares: fluorescence, a substrate. Not for a continuum " + ...
                           "that is physics; fit that instead", ...
                           "Scale the spectra by a chosen convention", ...
                           "Remove the thermal population factor, using each " + ...
                           "spectrum's Temperature from the metadata; the result " + ...
                           "is χ″(ω)"}, ...
                'What',   {"The dark-subtracted folder", "The Si-corrected folder", ...
                           "The filter-corrected folder", "The baseline-subtracted folder", ...
                           "The normalised folder", "The Bose-corrected folder"});
        end
    end

    methods
        function obj = CorrectStage(app)
            obj@raman.app.Stage(app);
        end

        function build(obj)
            %BUILD  The Correct workspace (GUI/UX redesign v2):
            %
            %     Chain input [....................]  Reload input
            %   +-------------+------------------+-------------------------+
            %   | Correction  | the selected     |  Before / after         |
            %   | sequence    | step: reads, its |  (selected step, or the |
            %   | [x] Dark    | settings, Apply  |   whole chain)          |
            %   | [x] Si  ... | step, Save step  |                         |
            %   +-------------+------------------+-------------------------+
            %   Apply all ticked   Save all   Reset to raw   Provenance
            %
            %   The six steps stay in their order and in view; selecting one
            %   opens its settings, and its tick decides whether the chain
            %   includes it.
            th = raman.app.ui.Theme.colors();
            g = uigridlayout(obj.App.Panels.correct, [3 1], Padding=[0 0 0 0], RowSpacing=6);
            g.RowHeight = {38, '1x', 40};

            % --- what the chain starts from ---
            % The corrections run on the folder stage 1 wrote, named here, so
            % that what went in is a folder you can point at rather than
            % whatever happened to be in memory.
            p = uipanel(g, BackgroundColor=th.Card, BorderType="line");
            ig = uigridlayout(p, [1 3], Padding=[10 4 10 4], ColumnSpacing=8);
            ig.ColumnWidth = {'fit', '1x', 110};
            uilabel(ig, Text="Chain input", FontWeight="bold", FontColor=th.Muted);
            obj.App.Ctrl.correctSource = uidropdown(ig, Items={'(no data)'}, ...
                ValueChangedFcn=@(~,~) obj.onCorrectSourceChanged());
            uibutton(ig, Text="Reload input", ...
                Tooltip="Read that folder from disk again, discarding the " + ...
                        "copy held in memory", ...
                ButtonPushedFcn=@(~,~) obj.reloadInput());

            % One narrow column (the sequence, and under it the selected
            % step's settings) and the plots take the rest of the width.
            specs = obj.stepSpecs();
            n = numel(specs);
            mid = uigridlayout(g, [1 2], Padding=[0 0 0 0], ColumnSpacing=8);
            mid.ColumnWidth = {390, '1x'};
            lm = uigridlayout(mid, [2 1], Padding=[0 0 0 0], RowSpacing=8);
            lm.RowHeight = {n*36 + 62, '1x'};

            % --- the sequence: every step, in order, with its tick ---
            sp = raman.app.ui.Card(lm, "Correction sequence", App=obj.App, Fold="rows").Body;
            sq = uigridlayout(sp, [3 1], Padding=[6 4 6 4], RowSpacing=2);
            sq.RowHeight = {n*36 + 4, 0, 16};
            % The steps as flat rows (a tick that puts a step in the chain,
            % its name, a mark once applied) with the selected one lit.
            obj.SeqList = raman.app.ui.HtmlList(sq, Style="light", RowHeight=33, ...
                OnSelect=@(k) obj.selectStep(k), ...
                OnToggle=@(k, on) obj.toggleStep(k, on));
            % The ticks themselves are the chain's own controls (useDark,
            % useCal, ...), which the rest of the suite reads and sets; they
            % are kept here, out of sight, and the list mirrors them.
            obj.SeqGrid = uigridlayout(sq, [n 1], Visible="off", Padding=[0 0 0 0]);
            obj.SeqGrid.Layout.Row = 2;
            obj.App.Ctrl.seqCount = uilabel(sq, Text="", FontSize=11, ...
                FontColor=th.Muted, WordWrap="on");
            obj.App.Ctrl.seqCount.Layout.Row = 3;

            % --- the inspector: the selected step's settings ---
            obj.InspCard = raman.app.ui.Card(lm, "Step settings", App=obj.App, Fold="rows");
            insp = obj.InspCard.Body;
            col = uigridlayout(insp, [2 1], Padding=[0 0 0 0], RowSpacing=0, ...
                Scrollable="on");
            % Where a step saves is said once, in the status bar (Output:
            % ...), not again here. Kept, hidden, as a read-out for scripts.
            col.RowHeight = {'1x', 0};
            obj.App.Ctrl.stepWrites = uilabel(col, Text="", FontName="Consolas", ...
                FontSize=11, FontColor=th.Muted, Visible="off");
            obj.App.Ctrl.stepWrites.Layout.Row = 2;
            obj.Cards = struct();

            % --- dark ---
            [lg, r] = obj.stepCard(col, 2, "dark", 3);
            l = uilabel(lg, Text="reference"); l.Layout.Row = r; l.Layout.Column = 2;
            obj.App.Ctrl.darkFile = uieditfield(lg, Value="", Editable="off");
            obj.App.Ctrl.darkFile.Layout.Row = r;
            obj.App.Ctrl.darkFile.Layout.Column = [3 4];
            b = uibutton(lg, Text="Pick", ButtonPushedFcn=@(~,~) obj.App.pickRef("dark"));
            b.Layout.Row = r; b.Layout.Column = 5; r = r + 1;

            % Subtract the dark as measured, or a polynomial fitted to it,
            % its shape without its noise, evaluated at the data's own x.
            l = uilabel(lg, Text="subtract"); l.Layout.Row = r; l.Layout.Column = 2;
            obj.App.Ctrl.darkMethod = uidropdown(lg, ...
                Items={'raw dark', 'polynomial fit'}, ...
                ItemsData={'raw', 'polynomial'}, Value='raw', ...
                Tooltip="raw: the dark counts, point by point." + newline + ...
                        "polynomial: fit a polynomial to the dark, then " + ...
                        "subtract it at every x of the data, so no dark noise " + ...
                        "is added to the spectra.", ...
                ValueChangedFcn=@(~,~) obj.syncDarkOrder());
            obj.App.Ctrl.darkMethod.Layout.Row = r;
            obj.App.Ctrl.darkMethod.Layout.Column = 3;
            obj.App.Ctrl.darkOrderLabel = uilabel(lg, Text="order", ...
                HorizontalAlignment="right");
            obj.App.Ctrl.darkOrderLabel.Layout.Row = r;
            obj.App.Ctrl.darkOrderLabel.Layout.Column = 4;
            obj.App.Ctrl.darkOrder = uispinner(lg, Value=3, Limits=[0 12], Step=1, ...
                Tooltip="Order of the polynomial fitted to the dark", ...
                ValueChangedFcn=@(~,~) obj.refreshDarkFit());
            obj.App.Ctrl.darkOrder.Layout.Row = r;
            obj.App.Ctrl.darkOrder.Layout.Column = 5;
            obj.syncDarkOrder();
            r = r + 1;

            obj.App.Ctrl.clipNeg = uicheckbox(lg, Text="clip negatives (display only)");
            obj.App.Ctrl.clipNeg.Layout.Row = r; obj.App.Ctrl.clipNeg.Layout.Column = [2 3];
            obj.App.Ctrl.darkShowFit = uibutton(lg, Text="Show fit...", ...
                Tooltip="The dark, the polynomial fitted to it, and what is " + ...
                        "left over; it updates as the order changes", ...
                ButtonPushedFcn=@(~,~) obj.showDarkFit());
            obj.App.Ctrl.darkShowFit.Layout.Row = r;
            obj.App.Ctrl.darkShowFit.Layout.Column = [4 5];
            obj.syncDarkOrder();

            % --- calibrate ---
            [lg, r] = obj.stepCard(col, 3, "si", 3);
            l = uilabel(lg, Text="standard"); l.Layout.Row = r; l.Layout.Column = 2;
            obj.App.Ctrl.siFile = uieditfield(lg, Value="", Editable="off");
            obj.App.Ctrl.siFile.Layout.Row = r;
            obj.App.Ctrl.siFile.Layout.Column = [3 4];
            b = uibutton(lg, Text="Pick", ButtonPushedFcn=@(~,~) obj.App.pickRef("si"));
            b.Layout.Row = r; b.Layout.Column = 5; r = r + 1;

            % The standard is fitted, not read off: the line centre comes from
            % a lineshape fitted to the measured Si peak, and the difference
            % between that and the known 520.7 is what moves the axis.
            l = uilabel(lg, Text="line / shape"); l.Layout.Row = r; l.Layout.Column = 2;
            sub = uigridlayout(lg, [1 2], Padding=[0 0 0 0], ColumnSpacing=4);
            sub.Layout.Row = r; sub.Layout.Column = [3 5];
            obj.App.Ctrl.knownLine = uieditfield(sub, "numeric", Value=520.7, ...
                Tooltip="Where the standard's line really is: 520.7 for Si, " + ...
                        "1332.5 for diamond");
            obj.App.Ctrl.calShape = uidropdown(sub, ...
                Items=cellstr(raman.app.CorrectStage.CAL_SHAPES), ...
                Value='lorentzian', ...
                Tooltip="How to find the centre. A Lorentzian is the " + ...
                        "intrinsic line; a Voigt adds the spectrometer's " + ...
                        "Gaussian response.");
            r = r + 1;

            l = uilabel(lg, Text="offset"); l.Layout.Row = r; l.Layout.Column = 2;
            obj.App.Ctrl.calOffset = uieditfield(lg, "numeric", Value=0, ...
                Tooltip="What is added to every wavenumber. Fit the standard " + ...
                        "to measure it, or type one in.");
            obj.App.Ctrl.calOffset.Layout.Row = r;
            obj.App.Ctrl.calOffset.Layout.Column = [3 4];
            b = uibutton(lg, Text="Fit Si...", FontWeight="bold", ...
                Tooltip="Open the standard in a fitting window: drag the range, " + ...
                        "choose the lineshape, and take the shift it implies", ...
                ButtonPushedFcn=@(~,~) obj.showCalibration());
            b.Layout.Row = r; b.Layout.Column = 5;

            % --- filter (white-light) correction ---
            % The white light, its own dark if there is one (raw or fitted),
            % the response it leaves (smoothed or fitted), over a range, with
            % the edge-filter treatment near the laser line. Show fit... draws
            % every curve along the way.
            [lg, r] = obj.stepCard(col, 4, "filter", 7);
            C = obj.App;
            chg = @(~,~) obj.syncFilter();
            l = uilabel(lg, Text="white light"); l.Layout.Row = r; l.Layout.Column = 2;
            C.Ctrl.whiteFile = uieditfield(lg, Value="", Editable="off", ...
                Placeholder="the raw white-light spectrum");
            C.Ctrl.whiteFile.Layout.Row = r; C.Ctrl.whiteFile.Layout.Column = [3 4];
            b = uibutton(lg, Text="Pick", ButtonPushedFcn=@(~,~) obj.pickWhite("white"));
            b.Layout.Row = r; b.Layout.Column = 5; r = r + 1;

            l = uilabel(lg, Text="its dark"); l.Layout.Row = r; l.Layout.Column = 2;
            C.Ctrl.whiteDarkFile = uieditfield(lg, Value="", Editable="off", ...
                Placeholder="optional");
            C.Ctrl.whiteDarkFile.Layout.Row = r; C.Ctrl.whiteDarkFile.Layout.Column = 3;
            b = uibutton(lg, Text="None", Tooltip="Use no dark for the white light", ...
                ButtonPushedFcn=@(~,~) obj.pickWhite("none"));
            b.Layout.Row = r; b.Layout.Column = 4;
            b = uibutton(lg, Text="Pick", ButtonPushedFcn=@(~,~) obj.pickWhite("whiteDark"));
            b.Layout.Row = r; b.Layout.Column = 5; r = r + 1;

            l = uilabel(lg, Text="dark as"); l.Layout.Row = r; l.Layout.Column = 2;
            C.Ctrl.wdMethod = uidropdown(lg, Items={'raw dark', 'polynomial fit'}, ...
                ItemsData={'raw', 'polynomial'}, Value='polynomial', ValueChangedFcn=chg);
            C.Ctrl.wdMethod.Layout.Row = r; C.Ctrl.wdMethod.Layout.Column = 3;
            l = uilabel(lg, Text="order", HorizontalAlignment="right");
            l.Layout.Row = r; l.Layout.Column = 4;
            C.Ctrl.wdOrder = uispinner(lg, Value=4, Limits=[0 12], Step=1, ...
                ValueChangedFcn=chg);
            C.Ctrl.wdOrder.Layout.Row = r; C.Ctrl.wdOrder.Layout.Column = 5; r = r + 1;

            l = uilabel(lg, Text="response"); l.Layout.Row = r; l.Layout.Column = 2;
            C.Ctrl.respFit = uidropdown(lg, ...
                Items={'smooth (loess)', 'polynomial fit', 'as measured'}, ...
                ItemsData={'smooth', 'polynomial', 'none'}, Value='smooth', ...
                Tooltip="How white minus dark is turned into a response curve", ...
                ValueChangedFcn=chg);
            C.Ctrl.respFit.Layout.Row = r; C.Ctrl.respFit.Layout.Column = 3;
            C.Ctrl.respParamLabel = uilabel(lg, Text="span", HorizontalAlignment="right");
            C.Ctrl.respParamLabel.Layout.Row = r; C.Ctrl.respParamLabel.Layout.Column = 4;
            C.Ctrl.respSpan = uieditfield(lg, "numeric", Value=0.04, Limits=[0.001 1], ...
                Tooltip="loess span, as a fraction of the range", ValueChangedFcn=chg);
            C.Ctrl.respSpan.Layout.Row = r; C.Ctrl.respSpan.Layout.Column = 5;
            C.Ctrl.respOrder = uispinner(lg, Value=6, Limits=[1 15], Step=1, ...
                Visible="off", ValueChangedFcn=chg);
            C.Ctrl.respOrder.Layout.Row = r; C.Ctrl.respOrder.Layout.Column = 5;
            r = r + 1;

            l = uilabel(lg, Text="x range"); l.Layout.Row = r; l.Layout.Column = 2;
            sub = uigridlayout(lg, [1 3], Padding=[0 0 0 0], ColumnSpacing=4);
            sub.ColumnWidth = {'1x', '1x', 64};
            sub.Layout.Row = r; sub.Layout.Column = [3 5];
            C.Ctrl.respLo = uieditfield(sub, "numeric", Value=0, ValueChangedFcn=chg, ...
                Tooltip="0 to 0 means the range of the data being corrected");
            C.Ctrl.respHi = uieditfield(sub, "numeric", Value=0, ValueChangedFcn=chg, ...
                Tooltip="0 to 0 means the range of the data being corrected");
            uibutton(sub, Text="Data", Tooltip="Back to the range of the data", ...
                ButtonPushedFcn=@(~,~) obj.filterDataRange());
            r = r + 1;

            l = uilabel(lg, Text="edge"); l.Layout.Row = r; l.Layout.Column = 2;
            sub = uigridlayout(lg, [1 4], Padding=[0 0 0 0], ColumnSpacing=4);
            sub.ColumnWidth = {'fit', '1x', 'fit', '1x'};
            sub.Layout.Row = r; sub.Layout.Column = [3 5];
            C.Ctrl.edgeOn = uicheckbox(sub, Text="flat above", Value=true, ...
                Tooltip="Above this wavenumber the response is 1; below it, " + ...
                        "the edge filter's slope is rescaled into [floor 1]", ...
                ValueChangedFcn=chg);
            C.Ctrl.edgeCut = uieditfield(sub, "numeric", Value=125, ValueChangedFcn=chg);
            uilabel(sub, Text="floor");
            C.Ctrl.edgeFloor = uieditfield(sub, "numeric", Value=0.7, ...
                Limits=[0.01 1], ValueChangedFcn=chg);
            r = r + 1;

            b = uibutton(lg, Text="Show fit...", ...
                Tooltip="Every curve: white light, dark and its fit, the " + ...
                        "response, and a spectrum before and after", ...
                ButtonPushedFcn=@(~,~) obj.showFilterFit());
            b.Layout.Row = r; b.Layout.Column = [3 5];

            % --- baseline (fluorescence) ---
            % Asymmetric least squares: a smooth curve under the lines, along
            % the background, subtracted. Off unless ticked: a broad signal
            % that is physics (an electronic continuum) must not be removed.
            [lg, r] = obj.stepCard(col, 5, "baseline", 3);
            l = uilabel(lg, Text="method"); l.Layout.Row = r; l.Layout.Column = 2;
            obj.App.Ctrl.baseMethod = uidropdown(lg, ...
                Items={'arPLS (automatic)', 'ALS (choose p)'}, ItemsData={'arpls', 'als'}, ...
                Value='arpls', ValueChangedFcn=@(~,~) obj.syncBaseline(), ...
                Tooltip="arPLS: the weights follow the noise below the baseline, so " + ...
                        "only the smoothness is chosen." + newline + ...
                        "ALS: points above the curve get weight p, below 1 - p.");
            obj.App.Ctrl.baseMethod.Layout.Row = r; obj.App.Ctrl.baseMethod.Layout.Column = 3;
            obj.App.Ctrl.baseLabelP = uilabel(lg, Text="p", HorizontalAlignment="right");
            obj.App.Ctrl.baseLabelP.Layout.Row = r; obj.App.Ctrl.baseLabelP.Layout.Column = 4;
            obj.App.Ctrl.baseP = uieditfield(lg, "numeric", Value=0.01, Limits=[1e-5 0.5], ...
                Tooltip="Asymmetry: 0.001-0.05. Smaller hugs the bottom of the noise.");
            obj.App.Ctrl.baseP.Layout.Row = r; obj.App.Ctrl.baseP.Layout.Column = 5;
            r = r + 1;

            l = uilabel(lg, Text="smoothness λ"); l.Layout.Row = r; l.Layout.Column = 2;
            obj.App.Ctrl.baseLambda = uieditfield(lg, "numeric", Value=1e6, Limits=[1 1e12], ...
                ValueDisplayFormat="%.3g", ...
                Tooltip="Larger: a stiffer, broader baseline. About 1e4 for a narrow " + ...
                        "feature over a few hundred points; 1e6-1e8 for a slow " + ...
                        "fluorescence slope over thousands. Check it on the Before plot.");
            obj.App.Ctrl.baseLambda.Layout.Row = r; obj.App.Ctrl.baseLambda.Layout.Column = 3;
            r = r + 1;

            l = uilabel(lg, Text="range"); l.Layout.Row = r; l.Layout.Column = 2;
            sub = uigridlayout(lg, [1 2], Padding=[0 0 0 0], ColumnSpacing=4);
            sub.Layout.Row = r; sub.Layout.Column = [3 5];
            obj.App.Ctrl.baseLo = uieditfield(sub, "numeric", Value=0, ...
                Tooltip="From, cm⁻¹. From = To = 0: the whole spectrum.");
            obj.App.Ctrl.baseHi = uieditfield(sub, "numeric", Value=0, ...
                Tooltip="To, cm⁻¹. Outside the range the data are left as they are.");
            obj.syncBaseline();

            % --- normalise ---
            % Before the Bose factor, in the order dark -> calibration ->
            % filter -> normalise -> Bose. It gets its own folder so a fit can
            % be run on it, or not, without either choice being lost.
            % Three ways: by each spectrum's maximum; by what it has over a
            % range you choose (its max there, its mean, or its area); or by
            % a number you give.
            [lg, r] = obj.stepCard(col, 6, "norm", 2);
            l = uilabel(lg, Text="divide by"); l.Layout.Row = r; l.Layout.Column = 2;
            obj.App.Ctrl.normMethod = uidropdown(lg, ...
                Items={'max', 'in a range', 'user defined'}, ...
                ItemsData={'max', 'range', 'value'}, Value='max', ...
                Tooltip="max: each spectrum's own maximum." + newline + ...
                        "in a range: its max, mean or area over the range you " + ...
                        "give: normalise to one peak, or to a background level." + ...
                        newline + "user defined: a number you type.", ...
                ValueChangedFcn=@(~,~) obj.syncNorm());
            obj.App.Ctrl.normMethod.Layout.Row = r;
            obj.App.Ctrl.normMethod.Layout.Column = [3 5];
            r = r + 1;

            obj.App.Ctrl.normDetailLabel = uilabel(lg, Text="range");
            obj.App.Ctrl.normDetailLabel.Layout.Row = r;
            obj.App.Ctrl.normDetailLabel.Layout.Column = 2;
            sub = uigridlayout(lg, [1 4], Padding=[0 0 0 0], ColumnSpacing=4);
            sub.Layout.Row = r; sub.Layout.Column = [3 5];
            sub.ColumnWidth = {'1x', '1x', 70, 0};
            obj.App.Ctrl.normGrid = sub;
            obj.App.Ctrl.normLo = uieditfield(sub, "numeric", Value=0, ...
                Tooltip="Low end of the range, cm⁻¹");
            obj.App.Ctrl.normHi = uieditfield(sub, "numeric", Value=0, ...
                Tooltip="High end of the range, cm⁻¹");
            obj.App.Ctrl.normStat = uidropdown(sub, Items={'max', 'mean', 'area'}, ...
                ItemsData={'max', 'region', 'area'}, Value='max', ...
                Tooltip="What is taken over the range: the highest point (a " + ...
                        "peak), the mean (a background level), or the area");
            obj.App.Ctrl.normValue = uieditfield(sub, "numeric", Value=1, ...
                Tooltip="Every spectrum is divided by this number");
            obj.syncNorm();

            % --- bose ---
            % Nothing to set: it uses each spectrum's Temperature from the
            % metadata, and the result is χ″(ω), said in its tooltip.
            obj.stepCard(col, 7, "bose", 0);
            obj.refreshCards();
            obj.syncFilter();

            % --- the whole chain at once, pinned at the foot ---
            bar = uipanel(g, BackgroundColor=th.Card, BorderType="line");
            bar.Layout.Row = 3;
            sub = uigridlayout(bar, [1 5], Padding=[8 4 8 4], ColumnSpacing=6);
            sub.ColumnWidth = {'fit', 'fit', 'fit', 'fit', '1x'};
            uibutton(sub, Text="Apply all ticked", FontWeight="bold", ...
                Tooltip="Every ticked step in order, each on the last one's " + ...
                        "output, the same as pressing Apply down the list", ...
                ButtonPushedFcn=@(~,~) obj.doCorrect());
            uibutton(sub, Text="Save all", ...
                Tooltip="Write every step that has been run, and the final " + ...
                        "folder, into 02 Data Corrected", ...
                ButtonPushedFcn=@(~,~) obj.saveAllSteps());
            uibutton(sub, Text="Reset to raw", ...
                ButtonPushedFcn=@(~,~) obj.doResetCorrections());
            uibutton(sub, Text="Provenance", ...
                Tooltip="What was done to the data, step by step, with every setting", ...
                ButtonPushedFcn=@(~,~) obj.showProvenance());
            obj.App.Ctrl.chainNote = uilabel(sub, Text="", FontSize=11, ...
                FontColor=th.Muted, HorizontalAlignment="right");

            % ---- right: before / after the step on show ----
            % What has been done is in the log; this side is only the data.
            right = raman.app.ui.Card(mid, "Before / after", App=obj.App, Fold="cols").Body;
            raman.app.ui.Splitter.attach(mid, "cols");
            raman.app.ui.Splitter.attach(lm, "rows");
            rg = uigridlayout(right, [3 1]);
            % No picker: the plots follow the step chosen in the sequence
            % (its own before and after once applied; the chain's input and
            % end otherwise). The picker stays, hidden, for scripts.
            rg.RowHeight = {0, '1x', '1x'};
            rg.RowSpacing = 4;
            t = uigridlayout(rg, [1 2], Padding=[0 0 0 0], ColumnSpacing=6, Visible="off");
            t.ColumnWidth = {'fit', '1x'};
            uilabel(t, Text="Show");
            obj.App.Ctrl.correctShow = uidropdown(t, ...
                Items={'Whole chain: input -> end'}, ItemsData={'chain'}, ...
                Value='chain', ...
                Tooltip="Which step's before and after to compare. Applying " + ...
                        "a step switches to it.", ...
                ValueChangedFcn=@(src,~) obj.showStep(string(src.Value)));
            % Each plot in a frame of its own, as on the Data stage: with a
            % colour bar MATLAB can leave an axes larger than its row after
            % a resize (a popped-out card maximized), so the top plot ran off
            % the window and a blank band was left under the bottom one.
            obj.App.Ax.correctBefore = uiaxes(plotFrame(rg, 2, th));
            obj.App.Ax.correctAfter  = uiaxes(plotFrame(rg, 3, th));
            title(obj.App.Ax.correctBefore, "Before");
            title(obj.App.Ax.correctAfter, "After");

            % The settings' names read as labels: capitalised and bold.
            for f = string(fieldnames(obj.Cards))'
                for l = reshape(findobj(obj.Cards.(f).Grid, "-depth", 1, Type="uilabel"), 1, [])
                    if isequal(l.Layout.Column, 2) && l.Layout.Row > 1
                        t = string(l.Text);
                        if strlength(t) > 0
                            l.Text = upper(extractBefore(t, 2)) + extractAfter(t, 1);
                        end
                        l.FontWeight = "bold"; l.FontSize = 12;
                        l.FontColor = th.Text;
                    end
                end
            end
            obj.selectStep(obj.Selected);
        end

        function [cg, r] = stepCard(obj, col, ~, name, nBody)
            %STEPCARD  One step's settings: its name and Apply / Save, what it
            %   reads, then its own rows. All six share the inspector; the
            %   one selected in the sequence is the one shown. Returns the
            %   card's grid and the first row free for settings.
            p = uipanel(col, BackgroundColor=[1 1 1], BorderType="none", Visible="off");
            p.Layout.Row = 1;
            n = 2 + nBody;
            cg = uigridlayout(p, [n + 2 5], Padding=[10 8 10 8], RowSpacing=6, ...
                ColumnSpacing=6, BackgroundColor=[1 1 1]);
            % Row 1 (the step's name) is the card's title now; Apply and
            % Save sit straight under the settings, the space after them.
            cg.RowHeight = [{0, 26}, repmat({26}, 1, nBody), {32}, {'1x'}];
            cg.ColumnWidth = {0, 110, '1x', 76, 76};
            r = obj.stepHeader(cg, 1, name);
            obj.Cards.(name) = struct('Panel', p, 'Grid', cg);
            % What the step is for is its title's tooltip (and Stage help).
        end

        function selectStep(obj, name)
            %SELECTSTEP  Open one step's settings in the inspector, and show
            %   its own before and after if it has been applied.
            name = string(name);
            if ~isstruct(obj.Cards) || ~isfield(obj.Cards, name), return, end
            obj.Selected = name;
            for f = string(fieldnames(obj.Cards))'
                c = obj.Cards.(f);
                if isgraphics(c.Panel), c.Panel.Visible = matlab.lang.OnOffSwitchState(f == name); end
            end
            sp = obj.spec(name);
            C = obj.App.Ctrl;
            if ~isempty(obj.InspCard) && isvalid(obj.InspCard)
                k = find([obj.stepSpecs().Name] == sp.Name, 1);
                obj.InspCard.Title = sprintf("%d · %s", k, sp.Title);
            end
            if isfield(C, "stepWrites") && isgraphics(C.stepWrites)
                C.stepWrites.Text = "   Saves to  " + ...
                    strrep(raman.project.Project.relPath(sp.Key), filesep, " / ");
                C.stepWrites.Tooltip = "Registered as " + sp.Key;
            end
            obj.refreshCards();
            if any(string({obj.Steps.key}) == sp.Key)
                if obj.Showing ~= name, obj.showStep(name); end
            elseif obj.Showing ~= "chain"
                obj.showStep("chain");      % not run yet: the chain's input and end
            end
        end

        function toggleStep(obj, name, on)
            %TOGGLESTEP  A tick in the sequence: the step in or out of the chain.
            %   The step settings below follow the ticks: the step just
            %   ticked is the one opened, so its Apply is the one in view.
            %   Unticking the open step opens the last one ticked before it
            %   that is still in the chain.
            name = string(name);
            sp = obj.spec(name);
            obj.App.Ctrl.(sp.Enable).Value = logical(on);
            obj.TickOrder(obj.TickOrder == name) = [];
            if on, obj.TickOrder(end+1) = name; end
            obj.refreshStepInputs();       % what each step reads follows
            if on
                obj.selectStep(name);
            elseif obj.Selected == name
                still = obj.TickOrder(arrayfun(@(n) obj.isTicked(n), obj.TickOrder));
                if ~isempty(still), obj.selectStep(still(end)); end
            end
        end

        function tf = isTicked(obj, name)
            %ISTICKED  Is this step in the chain (its tick on)?
            sp = obj.spec(name);
            tf = isfield(obj.App.Ctrl, sp.Enable) && logical(obj.App.Ctrl.(sp.Enable).Value);
        end

        function refreshCards(obj)
            %REFRESHCARDS  The sequence at a glance: each step ticked or not,
            %   the selected one lit, a ✓ on those applied, and how many the
            %   chain includes.
            if isempty(obj.SeqList) || ~isvalid(obj.SeqList), return, end
            specs = obj.stepSpecs();
            keys = string({obj.Steps.key});
            items = struct('key', {}, 'label', {}, 'icon', {}, 'checked', {}, ...
                'note', {}, 'muted', {}, 'tip', {});
            nOn = 0;
            for s = specs
                if ~isfield(obj.App.Ctrl, s.Enable), continue, end
                on = logical(obj.App.Ctrl.(s.Enable).Value);
                nOn = nOn + on;
                mark = ""; if any(keys == s.Key), mark = "✓ applied"; end
                items(end+1) = struct('key', s.Name, 'label', s.Title, 'icon', "", ...
                    'checked', on, 'note', mark, 'muted', ~on, 'tip', s.Note); %#ok<AGROW>
            end
            obj.SeqList.update(items, obj.Selected);
            if isfield(obj.App.Ctrl, "seqCount") && isgraphics(obj.App.Ctrl.seqCount)
                obj.App.Ctrl.seqCount.Text = sprintf("%d of %d included", nOn, numel(items));
            end
        end

        function showStep(obj, name)
            %SHOWSTEP  Put one step's before and after on screen.
            obj.Showing = string(name);
            obj.refreshShowPicker();
            obj.plotBeforeAfter(1);
        end

        function refreshShowPicker(obj)
            %REFRESHSHOWPICKER  The whole chain, then every step that has run.
            if ~isfield(obj.App.Ctrl, "correctShow") || ...
                    ~isgraphics(obj.App.Ctrl.correctShow)
                return
            end
            items = "Whole chain: input -> end"; data = "chain";
            specs = obj.stepSpecs();
            done = string({obj.Steps.key});
            for k = 1:numel(specs)
                if any(done == specs(k).Key)
                    items(end+1) = specs(k).Title; %#ok<AGROW>
                    data(end+1) = specs(k).Name; %#ok<AGROW>
                end
            end
            if ~any(data == obj.Showing), obj.Showing = "chain"; end
            d = obj.App.Ctrl.correctShow;
            d.Items = cellstr(items); d.ItemsData = cellstr(data);
            d.Value = char(obj.Showing);
        end

        % -----------------------------------------------------------------
        %  The filter (white-light) correction
        % -----------------------------------------------------------------

        function showReferences(obj)
            %SHOWREFERENCES  Name each reference held (one restored from the
            %   project, say) in the box beside its Pick button.
            C = obj.App.Ctrl;
            boxes = struct('dark', "darkFile", 'si', "siFile", ...
                'white', "whiteFile", 'whiteDark', "whiteDarkFile");
            for k = string(fieldnames(boxes))'
                b = boxes.(k);
                if ~isfield(C, b) || ~isgraphics(C.(b)), continue, end
                r = obj.App.Refs.(k);
                if ~isempty(r), C.(b).Value = string(r.name); end
            end
            obj.syncFilter();
        end

        function pickWhite(obj, which)
            %PICKWHITE  The white light, its dark, or no dark ("none").
            if which == "none"
                obj.App.Refs.whiteDark = [];
                obj.App.Ctrl.whiteDarkFile.Value = "(none)";
                obj.App.saveReferencesToProject("whiteDark");
            else
                obj.App.pickRef(which);
                r = obj.App.Refs.(which);
                if isempty(r), return, end
                c = "whiteFile"; if which == "whiteDark", c = "whiteDarkFile"; end
                obj.App.Ctrl.(c).Value = string(r.name);
            end
            obj.syncFilter();
        end

        function syncFilter(obj)
            %SYNCFILTER  Only the settings that apply are live; redraw the
            %   preview if it is open.
            C = obj.App.Ctrl;
            if ~isfield(C, "respFit") || ~isgraphics(C.respFit), return, end
            onOff = @(tf) matlab.lang.OnOffSwitchState(tf);
            hasDark = ~isempty(obj.App.Refs.whiteDark);
            C.wdMethod.Enable = onOff(hasDark);
            C.wdOrder.Enable = onOff(hasDark && string(C.wdMethod.Value) == "polynomial");
            fit = string(C.respFit.Value);
            C.respSpan.Visible = onOff(fit == "smooth");
            C.respOrder.Visible = onOff(fit == "polynomial");
            C.respParamLabel.Visible = onOff(fit ~= "none");
            if fit == "polynomial", C.respParamLabel.Text = "order";
            else, C.respParamLabel.Text = "span"; end
            C.edgeCut.Enable = onOff(C.edgeOn.Value);
            C.edgeFloor.Enable = onOff(C.edgeOn.Value);
            obj.refreshFilterFit();
        end

        function filterDataRange(obj)
            obj.App.Ctrl.respLo.Value = 0; obj.App.Ctrl.respHi.Value = 0;
            obj.syncFilter();
        end

        function [args, settings] = responseOptions(obj, S)
            %RESPONSEOPTIONS  instrumentResponse's options, from the card.
            %   The response is smoothed or fitted after the normalising and
            %   the edge treatment, as the correction has always been done here.
            C = obj.App.Ctrl;
            args = {"SmoothStage", "after", "ResponseFit", string(C.respFit.Value), ...
                    "Smooth", C.respSpan.Value, "PolyOrder", C.respOrder.Value};
            settings = struct('Response', string(C.respFit.Value));
            switch settings.Response
                case "smooth",     settings.Span = C.respSpan.Value;
                case "polynomial", settings.Order = C.respOrder.Value;
            end
            if ~isempty(obj.App.Refs.whiteDark)
                args = [args, {"Dark", obj.App.Refs.whiteDark}];
                settings.DarkAs = string(C.wdMethod.Value);
                if settings.DarkAs == "polynomial"
                    args = [args, {"DarkFit", C.wdOrder.Value}];
                    settings.DarkOrder = C.wdOrder.Value;
                end
            else
                settings.DarkAs = "none";
            end
            % Range: as typed, or the data's own when left at 0 to 0.
            rng = [C.respLo.Value C.respHi.Value];
            if ~(rng(2) > rng(1)) && nargin > 1 && ~isempty(S) && S.nSpectra > 0
                rng = [min(S.x(:)) max(S.x(:))];
            end
            if rng(2) > rng(1)
                args = [args, {"Range", rng}];
                settings.RangeLo = rng(1); settings.RangeHi = rng(2);
            end
            if C.edgeOn.Value
                args = [args, {"PlateauAbove", C.edgeCut.Value, ...
                               "FloorScale", C.edgeFloor.Value}];
                settings.FlatAbove = C.edgeCut.Value;
                settings.Floor = C.edgeFloor.Value;
            end
        end

        function showFilterFit(obj)
            %SHOWFILTERFIT  Every curve of the filter correction, in a window.
            if isempty(obj.App.Refs.white)
                uialert(obj.App.Fig, "Pick the white-light spectrum first.", ...
                    "No white light");
                return
            end
            D = obj.FilterFit;
            if ~isempty(D) && isfield(D, "Fig") && isgraphics(D.Fig)
                figure(D.Fig); obj.refreshFilterFit(); return
            end
            f = obj.App.own(raman.app.ui.window(Name="Filter correction", ...
                Position=RamanApp.fitToScreen([1000 860])));
            movegui(f, "center");
            g = uigridlayout(f, [6 1], RowSpacing=4, Padding=[12 10 12 10]);
            top = uigridlayout(g, [1 6], Padding=[0 0 0 0], ColumnSpacing=8);
            top.ColumnWidth = {'1x', 'fit', 170, 'fit', 'fit', 220};
            info = uilabel(top, Text="", FontColor=[0.35 0.38 0.45]);
            uilabel(top, Text="View");
            % The whole correction, or only the response and the curve fitted
            % to it, the view for choosing the polynomial order.
            vw = uidropdown(top, Items={'All curves', 'Response fit only'}, ...
                ItemsData={'all', 'fit'}, Value='all', ...
                Tooltip="Response fit only: the normalised white light, the " + ...
                        "curve fitted to it, what is left over, and how each " + ...
                        "polynomial order does, to choose the fit first", ...
                ValueChangedFcn=@(~,~) obj.refreshFilterFit());
            dk = uicheckbox(top, Text="Show dark fit", Value=true, ...
                Tooltip="A panel of its own for the white light's dark and its fit", ...
                ValueChangedFcn=@(~,~) obj.refreshFilterFit());
            uilabel(top, Text="Spectrum");
            sp = uidropdown(top, Items={'(none)'}, ...
                ValueChangedFcn=@(~,~) obj.refreshFilterFit());

            % The response fit's own controls (the same ones as on the
            % card, here so the fit can be tried without leaving the plot)
            % and how well each polynomial order fits.
            fp = uipanel(g, Title="Fit to the response", BackgroundColor=[1 1 1]);
            fg = uigridlayout(fp, [1 2], ColumnSpacing=12, Padding=[8 6 8 6], ...
                BackgroundColor=[1 1 1]);
            fg.ColumnWidth = {250, '1x'};
            cg = uigridlayout(fg, [4 2], RowSpacing=6, Padding=[0 0 0 0], ...
                BackgroundColor=[1 1 1]);
            cg.RowHeight = {24, 24, 24, '1x'}; cg.ColumnWidth = {60, '1x'};
            C = obj.App.Ctrl;
            uilabel(cg, Text="fit");
            fitF = uidropdown(cg, Items=C.respFit.Items, ItemsData=C.respFit.ItemsData, ...
                Value=C.respFit.Value, ValueChangedFcn=@(src,~) mirror("respFit", src.Value));
            uilabel(cg, Text="order");
            ordF = uispinner(cg, Value=C.respOrder.Value, Limits=C.respOrder.Limits, ...
                Step=1, ValueChangedFcn=@(src,~) mirror("respOrder", src.Value));
            uilabel(cg, Text="span");
            spnF = uieditfield(cg, "numeric", Value=C.respSpan.Value, ...
                Limits=C.respSpan.Limits, ValueChangedFcn=@(src,~) mirror("respSpan", src.Value));
            hint = uilabel(cg, Text="Click a row of the table to use that order.", ...
                WordWrap="on", FontColor=[0.45 0.47 0.52], FontSize=11);
            hint.Layout.Column = [1 2];
            raman.app.ui.Theme.quiet(hint);
            cmp = uitable(fg, RowName={}, SelectionType="row", ...
                ColumnName={'Order', 'RMS left over', 'AIC', ''}, ...
                ColumnWidth={60, 120, 90, 'auto'}, ...
                SelectionChangedFcn=@(src,~) pickOrder(src));

            D = struct('Fig', f, 'Grid', g, 'Info', info, 'Spectrum', sp, ...
                'DarkOn', dk, 'View', vw, 'Ax0', uiaxes(g), 'Ax1', uiaxes(g), ...
                'Ax2', uiaxes(g), 'Ax3', uiaxes(g), 'FitPanel', fp, ...
                'FitCtl', struct('fit', fitF, 'order', ordF, 'span', spnF), ...
                'Compare', cmp);
            fp.Layout.Row = 6;
            D.Ax0.Layout.Row = 2; D.Ax1.Layout.Row = 3;
            D.Ax2.Layout.Row = 4; D.Ax3.Layout.Row = 5;
            S = obj.stageInput();
            if ~isempty(S) && S.nSpectra > 0
                sp.Items = cellstr(string(S.meta.Name(:)));
                sp.ItemsData = num2cell(1:S.nSpectra);
                sp.Value = 1;
            end
            obj.FilterFit = D;
            obj.refreshFilterFit();

            function mirror(ctrl, v)
                % One setting, two places: the card holds it, this shows it.
                obj.App.Ctrl.(ctrl).Value = v;
                obj.syncFilter();
            end
            function pickOrder(tbl)
                if isempty(tbl.Selection) || isempty(tbl.Data), return, end
                k = tbl.Data.Order(tbl.Selection(1));
                obj.App.Ctrl.respFit.Value = 'polynomial';
                obj.App.Ctrl.respOrder.Value = k;
                obj.syncFilter();
            end
        end

        function refreshFilterFit(obj)
            %REFRESHFILTERFIT  Redraw the filter window, if it is open.
            D = obj.FilterFit;
            if isempty(D) || ~isfield(D, "Fig") || ~isgraphics(D.Fig), return, end
            if isempty(obj.App.Refs.white), return, end
            S = obj.stageInput();
            [args, st] = obj.responseOptions(S);
            ws = warning("off", "raman:correct:noDark");
            try
                [R, in] = raman.correct.instrumentResponse(obj.App.Refs.white, args{:});
            catch ME
                warning(ws);
                title(D.Ax1, ME.message, Interpreter="none"); return
            end
            warning(ws);
            x = in.x;
            hasDark = any(isfinite(in.darkRaw));
            fitted = hasDark && in.darkUsed ~= "direct";
            dkCol = [0.80 0.15 0.15]; grey = [0.62 0.64 0.70];
            % Every panel scales to what it now shows: limits left over from
            % the last spectrum would squash this one into a corner.
            for a = [D.Ax0 D.Ax1 D.Ax2 D.Ax3]
                cla(a); legend(a, "off"); a.YLimMode = "auto"; a.XLimMode = "auto";
            end
            fitOnly = isfield(D, "View") && string(D.View.Value) == "fit";
            if isfield(D, "FitCtl")
                % The window's copy of the fit settings follows the card's.
                D.FitCtl.fit.Value = obj.App.Ctrl.respFit.Value;
                D.FitCtl.order.Value = obj.App.Ctrl.respOrder.Value;
                D.FitCtl.span.Value = obj.App.Ctrl.respSpan.Value;
                fitKind = string(obj.App.Ctrl.respFit.Value);
                D.FitCtl.order.Enable = matlab.lang.OnOffSwitchState(fitKind == "polynomial");
                D.FitCtl.span.Enable = matlab.lang.OnOffSwitchState(fitKind == "smooth");
            end
            if fitOnly
                obj.drawResponseFit(D, in, st, args);
                return
            end
            D.Ax2.Visible = "on"; D.Ax1.Visible = "on"; D.Ax3.Visible = "on";

            % 0: the dark and its fit, on their own scale (if asked for)
            D.DarkOn.Enable = matlab.lang.OnOffSwitchState(hasDark);
            if D.DarkOn.Value && hasDark
                D.Grid.RowHeight = {26, '1x', '1x', '1x', '1x', 0};
                D.Ax0.Visible = "on";
                ax = D.Ax0; cla(ax); hold(ax, "on");
                plot(ax, x, in.darkRaw, ".", MarkerSize=5, Color=grey, DisplayName="dark");
                if fitted
                    plot(ax, x, in.dark, "-", LineWidth=1.8, Color=dkCol, ...
                        DisplayName="dark fit (" + polyName(in.darkUsed) + ")");
                end
                hold(ax, "off");
                tidy(ax, "Dark of the white light", "Counts");
            else
                D.Grid.RowHeight = {26, 0, '1x', '1x', '1x', 0};
                D.Ax0.Visible = "off";
            end

            % 1: the white light, the dark taken off it, and what is left
            ax = D.Ax1; cla(ax); hold(ax, "on");
            plot(ax, x, in.white, "-", Color=[0.15 0.15 0.18], DisplayName="white light");
            if hasDark
                if fitted
                    plot(ax, x, in.dark, "--", LineWidth=1.5, Color=dkCol, ...
                        DisplayName="dark fit");
                else
                    plot(ax, x, in.darkRaw, "-", Color=dkCol, DisplayName="dark");
                end
            end
            plot(ax, x, in.rawResponse, "-", Color=[0.12 0.35 0.80], ...
                DisplayName="white light − dark");
            hold(ax, "off"); yl = ylim(ax); ylim(ax, [min(0, yl(1)) yl(2)]);
            tidy(ax, "White light", "Counts");

            % 2: the normalised response and the curve the spectra are divided by
            ax = D.Ax2; cla(ax); hold(ax, "on");
            plot(ax, x, in.beforeFit, "-", Color=[0.70 0.74 0.88], ...
                DisplayName="normalised white light");
            plot(ax, x, in.response, "-", LineWidth=2, Color=[0.75 0.10 0.60], ...
                DisplayName="response used");
            if isfield(st, "FlatAbove")
                xline(ax, st.FlatAbove, ":", sprintf("flat above %g", st.FlatAbove), ...
                    Color=[0.4 0.4 0.45], LabelOrientation="horizontal", ...
                    LabelVerticalAlignment="bottom", LabelHorizontalAlignment="right", ...
                    HandleVisibility="off");
            end
            hold(ax, "off");
            tidy(ax, "Filter response", "Relative");

            % 3: one spectrum, before and after
            ax = D.Ax3; cla(ax);
            if ~isempty(S) && S.nSpectra > 0
                k = D.Spectrum.Value; if iscell(k), k = k{1}; end
                k = min(max(k, 1), S.nSpectra);
                s = S.get(k);
                c = raman.correct.applyResponse(s, R);
                hold(ax, "on");
                plot(ax, s.x, s.y, "-", LineWidth=2.2, Color=grey, DisplayName="before");
                plot(ax, c.x, c.y, "-", Color=[0.85 0.10 0.10], DisplayName="after");
                hold(ax, "off");
                tidy(ax, "Spectrum " + s.name + ": before and after correction", "Counts");
            else
                tidy(ax, "No spectra loaded to correct", "Counts");
            end
            xlabel(ax, "Raman shift (cm^{-1})");
            for a = [D.Ax0 D.Ax1 D.Ax2 D.Ax3], xlim(a, [min(x) max(x)]); end

            bits = "dark: " + st.DarkAs;
            if isfield(st, "DarkOrder"), bits = bits + " order " + st.DarkOrder; end
            bits = bits + "   ·   response: " + st.Response;
            if isfield(st, "Span"), bits = bits + " span " + st.Span; end
            if isfield(st, "Order"), bits = bits + " order " + st.Order; end
            bits = bits + sprintf("   ·   x %.4g to %.4g", min(x), max(x));
            D.Info.Text = bits;

            function tidy(ax, ttl, yl)
                % One look for every panel: no grid, title on the left, the
                % legend in a row at the top right with headroom above the data.
                grid(ax, "off"); box(ax, "on");
                ax.TitleHorizontalAlignment = "left";
                title(ax, ttl, Interpreter="none", FontWeight="bold");
                ylabel(ax, yl);
                if ~isempty(ax.Children)
                    legend(ax, Location="northeast", Orientation="horizontal", ...
                        Box="off", Color="none");
                    ax.YLim(2) = ax.YLim(2) + 0.18 * diff(ax.YLim);
                end
            end
            function t = polyName(used)
                t = regexprep(used, "^poly(\d+)$", "polynomial, order $1");
            end
        end

        function drawResponseFit(obj, D, in, st, args)
            %DRAWRESPONSEFIT  Only the response and the curve fitted to it,
            %   large, with what is left over beneath and a table of how
            %   well each polynomial order does, the view for choosing it.
            x = in.x;
            D.Grid.RowHeight = {26, 0, 0, '2x', '1x', 190};
            D.Ax0.Visible = "off"; D.Ax1.Visible = "off";
            D.Ax2.Visible = "on"; D.Ax3.Visible = "on";

            ax = D.Ax2; hold(ax, "on");
            plot(ax, x, in.beforeFit, "-", Color=[0.55 0.62 0.85], ...
                DisplayName="normalised white light");
            plot(ax, x, in.response, "-", LineWidth=2, Color=[0.75 0.10 0.60], ...
                DisplayName="fitted response (" + obj.fitName(st) + ")");
            if isfield(st, "FlatAbove")
                xline(ax, st.FlatAbove, ":", sprintf("flat above %g", st.FlatAbove), ...
                    Color=[0.4 0.4 0.45], HandleVisibility="off", ...
                    LabelOrientation="horizontal", LabelVerticalAlignment="bottom");
            end
            hold(ax, "off");
            grid(ax, "off"); box(ax, "on");
            ax.TitleHorizontalAlignment = "left";
            title(ax, "Filter response and the curve fitted to it", FontWeight="bold");
            ylabel(ax, "Relative");
            legend(ax, Location="northeast", Box="off", Color="none");

            r = in.beforeFit(:) - in.response(:);
            ax = D.Ax3; hold(ax, "on");
            plot(ax, x, r, "-", Color=[0.20 0.34 0.60]);
            yline(ax, 0, Color=[0.6 0.6 0.6]);
            hold(ax, "off");
            grid(ax, "off"); box(ax, "on");
            ax.TitleHorizontalAlignment = "left";
            title(ax, "Left over: normalised white light minus the fit", FontWeight="bold");
            ylabel(ax, "Residual");
            xlabel(ax, raman.figures.xLabel("cm^-1"));
            xlim(D.Ax2, [min(x) max(x)]); xlim(D.Ax3, [min(x) max(x)]);

            T = obj.compareOrders(args, st);
            D.Compare.Data = T;
            removeStyle(D.Compare);
            b = find(T.Note == "best AIC", 1);
            if ~isempty(b)
                addStyle(D.Compare, uistyle(BackgroundColor=[0.88 0.96 0.88], ...
                    FontWeight="bold"), "row", b);
            end
            D.Info.Text = sprintf("response: %s   ·   RMS left over %.3g", ...
                obj.fitName(st), sqrt(mean(r(obj.fitMask(x, st)).^2)));
        end

        function T = compareOrders(obj, args, st)
            %COMPAREORDERS  The response fitted with every polynomial order
            %   from 1 to 12: what is left over, and the AIC that weighs it
            %   against the number of coefficients.
            orders = (1:12)';
            rms = nan(size(orders)); aic = rms;
            white = obj.App.Refs.white;
            base = args;
            drop = false(size(base));
            for i = 1:2:numel(base)
                if ismember(string(base{i}), ["ResponseFit" "PolyOrder"])
                    drop([i i+1]) = true;
                end
            end
            base = base(~drop);
            ws = warning("off", "all");
            for i = 1:numel(orders)
                try
                    [~, in] = raman.correct.instrumentResponse(white, base{:}, ...
                        "ResponseFit", "polynomial", "PolyOrder", orders(i));
                catch
                    continue
                end
                k = obj.fitMask(in.x, st);
                r = in.beforeFit(k) - in.response(k);
                n = numel(r);
                rms(i) = sqrt(mean(r.^2));
                aic(i) = n * log(max(sum(r.^2), eps) / n) + 2 * (orders(i) + 1);
            end
            warning(ws);
            note = strings(size(orders));
            [~, b] = min(aic);
            if isfinite(aic(b)), note(b) = "best AIC"; end
            if string(obj.App.Ctrl.respFit.Value) == "polynomial"
                u = orders == obj.App.Ctrl.respOrder.Value;
                note(u) = strtrim(note(u) + "  in use");
            end
            T = table(orders, round(rms, 4, "significant"), round(aic, 1), note, ...
                VariableNames=["Order" "RMS" "AIC" "Note"]);
        end

        function k = fitMask(~, x, st)
            %FITMASK  Where the fit is free to differ from the data: below
            %   the plateau, when the response is held at 1 above it.
            k = true(size(x));
            if isfield(st, "FlatAbove"), k = x < st.FlatAbove; end
            if nnz(k) < 3, k = true(size(x)); end
        end

        function t = fitName(~, st)
            switch st.Response
                case "polynomial", t = "polynomial, order " + st.Order;
                case "smooth",     t = "loess, span " + st.Span;
                otherwise,         t = "as measured";
            end
        end

        function syncNorm(obj)
            %SYNCNORM  The second row shows what the chosen way needs: a range
            %   and what to take over it, or the number to divide by.
            C = obj.App.Ctrl;
            if ~isfield(C, "normGrid") || ~isgraphics(C.normGrid), return, end
            how = string(C.normMethod.Value);
            g = C.normGrid;
            switch how
                case "range"
                    g.ColumnWidth = {'1x', '1x', 70, 0};
                    C.normDetailLabel.Text = "range";
                case "value"
                    g.ColumnWidth = {0, 0, 0, '1x'};
                    C.normDetailLabel.Text = "number";
                otherwise
                    g.ColumnWidth = {0, 0, 0, 0};
                    C.normDetailLabel.Text = "";
            end
            vis = @(tf) matlab.lang.OnOffSwitchState(tf);
            C.normLo.Visible = vis(how == "range");
            C.normHi.Visible = vis(how == "range");
            C.normStat.Visible = vis(how == "range");
            C.normValue.Visible = vis(how == "value");
        end

        function syncBaseline(obj)
            %SYNCBASELINE  The asymmetry p matters only for ALS.
            C = obj.App.Ctrl;
            if ~isfield(C, "baseP") || ~isgraphics(C.baseP), return, end
            on = matlab.lang.OnOffSwitchState(string(C.baseMethod.Value) == "als");
            C.baseP.Visible = on; C.baseLabelP.Visible = on;
        end

        function syncDarkOrder(obj)
            %SYNCDARKORDER  The order matters only for the polynomial dark.
            C = obj.App.Ctrl;
            if ~isfield(C, "darkOrder") || ~isgraphics(C.darkOrder), return, end
            on = matlab.lang.OnOffSwitchState(string(C.darkMethod.Value) == "polynomial");
            C.darkOrder.Enable = on;
            C.darkOrderLabel.Enable = on;
            if isfield(C, "darkShowFit") && isgraphics(C.darkShowFit)
                C.darkShowFit.Enable = on;
            end
            obj.refreshDarkFit();
        end

        function showDarkFit(obj)
            %SHOWDARKFIT  The polynomial fitted to the dark, and how well it fits.
            if isempty(obj.App.Refs.dark)
                uialert(obj.App.Fig, "Pick the dark reference first.", "No dark");
                return
            end
            D = obj.DarkFit;
            if ~isempty(D) && isfield(D, "Fig") && isgraphics(D.Fig)
                figure(D.Fig); obj.refreshDarkFit(); return
            end
            f = obj.App.own(raman.app.ui.window(Name="Dark: polynomial fit", ...
                Position=RamanApp.fitToScreen([760 560])));
            movegui(f, "center");
            g = uigridlayout(f, [3 1], RowSpacing=6, Padding=[12 10 12 10]);
            g.RowHeight = {44, '1x', 120};
            res = uigridlayout(g, [2 3], Padding=[0 0 0 0], RowSpacing=0, ...
                ColumnSpacing=16);
            res.RowHeight = {14, '1x'};
            cap = @(t) uilabel(res, Text=t, FontSize=10, FontWeight="bold", ...
                FontColor=[0.50 0.53 0.60]);
            cap("ORDER"); cap("RMS OF RESIDUAL"); cap("R²");
            big = @() uilabel(res, Text="--", FontSize=16, FontWeight="bold", ...
                FontColor=[0.15 0.25 0.45]);
            D = struct('Fig', f, 'Order', big(), 'RMS', big(), 'R2', big(), ...
                'Ax', uiaxes(g), 'ResAx', uiaxes(g));
            obj.DarkFit = D;
            obj.refreshDarkFit();
        end

        function refreshDarkFit(obj)
            %REFRESHDARKFIT  Redraw the dark fit window, if it is open.
            D = obj.DarkFit;
            if isempty(D) || ~isfield(D, "Fig") || ~isgraphics(D.Fig), return, end
            if isempty(obj.App.Refs.dark), return, end
            order = obj.App.Ctrl.darkOrder.Value;
            try
                [~, info] = raman.correct.darkPolynomial(obj.App.Refs.dark, order);
            catch ME
                title(D.Ax, ME.message, Interpreter="none"); return
            end
            ax = D.Ax; rax = D.ResAx;
            cla(ax); cla(rax);
            hold(ax, "on");
            plot(ax, info.X, info.Y, ".", MarkerSize=5, Color=[0.55 0.58 0.65], ...
                DisplayName="dark (measured)");
            plot(ax, info.X, info.Fit, "-", LineWidth=2, Color=[0.80 0.15 0.15], ...
                DisplayName=sprintf("polynomial, order %d", order));
            hold(ax, "off");
            legend(ax, Location="best");
            raman.app.ui.Theme.plotGrid(ax); box(ax, "on");
            ylabel(ax, "Dark counts");
            title(ax, info.Name, Interpreter="none");
            hold(rax, "on");
            plot(rax, info.X, info.Residual, "-", Color=[0.20 0.34 0.60]);
            yline(rax, 0, Color=[0.6 0.6 0.6]);
            hold(rax, "off");
            raman.app.ui.Theme.plotGrid(rax); box(rax, "on");
            ylabel(rax, "residual");
            xlabel(rax, "Raman shift (cm^{-1})");
            xlim(ax, info.Range); xlim(rax, info.Range);
            D.Order.Text = string(order);
            D.RMS.Text = sprintf("%.3g counts", info.RMS);
            D.R2.Text = sprintf("%.5f", info.R2);
        end

        function r = stepHeader(obj, lg, r, name)
            %STEPHEADER  One step's two fixed rows: what it is, and what it reads.
            %
            %   The tick says whether the whole chain includes it; Apply runs
            %   it on its own; Save writes its folder. The row beneath names
            %   the data it will read: by default the step before it, and
            %   changeable, because a correction that reads something other
            %   than what you think it does is the most expensive kind of
            %   mistake this stage can make.
            spec = obj.spec(name);
            % The tick that puts the step in the chain lives in the sequence,
            % beside the step's name, so the whole chain reads at a glance.
            k = find([obj.stepSpecs().Name] == spec.Name, 1);
            host = lg; row = r; colm = 1;
            if ~isempty(obj.SeqGrid) && isgraphics(obj.SeqGrid)
                host = obj.SeqGrid; row = k; colm = 1;
            end
            c = uicheckbox(host, Text="", ...
                Tooltip="Include " + lower(spec.Title) + " when the whole " + ...
                        "chain is applied", ...
                ValueChangedFcn=@(~,~) obj.refreshStepInputs());
            c.Layout.Row = row; c.Layout.Column = colm;
            obj.App.Ctrl.(spec.Enable) = c;

            % The step's place in the chain, then its name.
            nums = ["①" "②" "③" "④" "⑤" "⑥" "⑦" "⑧"];
            l = uilabel(lg, Text=nums(k) + "  " + spec.Title, FontWeight="bold", ...
                FontSize=14, FontColor=[0.15 0.25 0.45], Tooltip=spec.Note, ...
                Visible="off");                  % the card's title says it
            l.Layout.Row = r; l.Layout.Column = [2 5];

            % Run it, keep it: straight under the step's settings.
            foot = uigridlayout(lg, [1 2], Padding=[0 0 0 0], ColumnSpacing=8);
            foot.Layout.Row = numel(lg.RowHeight) - 1; foot.Layout.Column = [2 5];
            uibutton(foot, Text="Apply step", FontWeight="bold", ...
                Tooltip="Run just this step, on the data it reads", ...
                ButtonPushedFcn=@(~,~) obj.applyStep(spec.Name));
            obj.stepSaveButton(foot, [], spec.Key);
            r = r + 1;

            l = uilabel(lg, Text="reads", FontSize=11, FontColor=[0.50 0.50 0.55]);
            l.Layout.Row = r; l.Layout.Column = 2;
            d = uidropdown(lg, Items={'(previous step)'}, FontSize=11, ...
                FontColor=[0.30 0.30 0.35], ...
                ValueChangedFcn=@(~,~) obj.onStepInputChanged(spec.Name));
            d.Layout.Row = r; d.Layout.Column = [3 5];
            obj.App.Ctrl.(spec.Source) = d;
            r = r + 1;
        end

        function b = stepSaveButton(obj, parent, r, key)
            %STEPSAVEBUTTON  The Save that writes one step into its own folder.
            %   Beside the step it belongs to, as in stage 1, so what is being
            %   written is never in doubt.
            rel = raman.project.Project.relPath(key);
            b = uibutton(parent, Text="Save step", ...
                Tooltip="Write this step's spectra to " + ...
                        strrep(rel, filesep, "/"), ...
                ButtonPushedFcn=@(~,~) obj.saveStep(key));
            if ~isempty(r), b.Layout.Row = r; b.Layout.Column = 5; end
        end

        % -----------------------------------------------------------------
        %  What the steps are, and what each one reads
        % -----------------------------------------------------------------

        function s = spec(obj, name)
            %SPEC  One step of the chain, by name.
            specs = obj.stepSpecs();
            i = find([specs.Name] == string(name), 1);
            if isempty(i)
                error("raman:app:unknownStep", "No correction called '%s'.", name);
            end
            s = specs(i);
        end

        function key = stepInputKey(obj, name)
            %STEPINPUTKEY  The source a step has been pointed at, or "" for
            %   the automatic choice.
            key = "";
            sp = obj.spec(name);
            if ~isfield(obj.App.Ctrl, sp.Source) || ...
                    ~isgraphics(obj.App.Ctrl.(sp.Source))
                return
            end
            v = string(obj.App.Ctrl.(sp.Source).Value);
            if startsWith(v, "("), return, end      % the automatic item
            key = obj.App.Sources.keyForLabel(v);
        end

        function [prev, label] = autoInputOf(obj, name)
            %AUTOINPUTOF  The step this one follows: the nearest one above it
            %   that is ticked and has been run. Nothing above it means the
            %   stage input, which is the folder stage 1 wrote.
            specs = obj.stepSpecs();
            i = find([specs.Name] == string(name), 1);
            done = string({obj.Steps.key});
            prev = "";
            for j = i-1:-1:1
                if obj.App.Ctrl.(specs(j).Enable).Value && ...
                        any(done == specs(j).Key)
                    prev = specs(j).Key; break
                end
            end
            if strlength(prev) > 0
                label = obj.App.Sources.labelOf(prev);
            else
                label = obj.App.Sources.labelOf(obj.inputKey());
            end
        end

        function refreshStepInputs(obj)
            %REFRESHSTEPINPUTS  Each step says what it is about to read.
            %   The automatic entry names the step it currently follows, so
            %   the chain is legible without being fixed: point a step
            %   somewhere else and it stays there.
            specs = obj.stepSpecs();
            labels = obj.App.Sources.labels();
            for k = 1:numel(specs)
                sp = specs(k);
                if ~isfield(obj.App.Ctrl, sp.Source) || ...
                        ~isgraphics(obj.App.Ctrl.(sp.Source))
                    continue
                end
                d = obj.App.Ctrl.(sp.Source);
                old = string(d.Value);
                [~, autoLabel] = obj.autoInputOf(sp.Name);
                if strlength(autoLabel) == 0, autoLabel = "nothing loaded"; end
                auto = "(follows: " + autoLabel + ")";
                d.Items = cellstr([auto, labels]);
                if startsWith(old, "(") || ~ismember(old, labels)
                    d.Value = char(auto);
                else
                    d.Value = char(old);
                end
                d.Tooltip = "What " + lower(sp.Title) + " reads. It follows " + ...
                    "the step above unless you point it somewhere else.";
            end
            obj.refreshCards();
        end

        function onStepInputChanged(obj, name)
            sp = obj.spec(name);
            [~, label] = obj.inputFor(name);
            obj.App.say("%s will read %s.", sp.Title, label);
        end

        % -----------------------------------------------------------------
        %  Stage 3 : Fit
        % -----------------------------------------------------------------

        % -----------------------------------------------------------------
        %  The wavenumber standard
        % -----------------------------------------------------------------

        function cal = fitStandard(obj, opts)
            %FITSTANDARD  Fit the Si line and turn its position into an offset.
            %
            %   The spectrometer says the Si line is somewhere; it is really at
            %   520.7. The difference is what every spectrum's axis is out by,
            %   and this measures it by fitting the line rather than reading
            %   off its highest pixel, which quantises the answer to the
            %   detector's step and is the usual reason a calibration looks
            %   suspiciously round.
            arguments
                obj
                opts.Show (1,1) logical = true
            end
            cal = [];
            if isempty(obj.App.Refs.si)
                uialert(obj.App.Fig, "Pick the measured standard first: the " + ...
                    "Si spectrum from the spectrometer, next to 'standard'.", ...
                    "No standard");
                return
            end
            known = obj.App.Ctrl.knownLine.Value;
            shape = string(obj.App.Ctrl.calShape.Value);
            if ~isfinite(known) || known <= 0
                uialert(obj.App.Fig, "The known line position has to be a " + ...
                    "wavenumber: 520.7 for Si.", "No line to look for");
                return
            end

            % Widen the search only if the narrow one finds nothing, so a line
            % that has drifted a long way is still found without inviting a
            % wide window to lock onto some other peak.
            used = NaN; err = "";
            for w = [15 40 120]
                try
                    [~, c] = raman.correct.calibrateAxis(obj.App.Refs.si, ...
                        Reference=obj.App.Refs.si, Known=known, ...
                        Method=shape, Search=w, Params=obj.CalParams);
                catch ME
                    err = string(ME.message);
                    continue
                end
                cal = c; used = w;
                if shape == "centroid" || shape == "max", break, end
                if ~isempty(cal.fit) && ~isempty(cal.fit{1}), break, end
            end
            if isempty(cal)
                uialert(obj.App.Fig, "The standard could not be fitted. " + err, ...
                    "Calibration failed");
                return
            end
            cal.search = used;
            cal.shape = shape;
            obj.Cal = cal;
            obj.App.Ctrl.calOffset.Value = cal.offset;
            obj.App.Ctrl.useCal.Value = true;

            fitted = ~isempty(cal.fit) && ~isempty(cal.fit{1});
            how = shape;
            if ~fitted && ~ismember(shape, ["centroid" "max"])
                how = shape + " (fit failed; the highest point was used)";
            end
            obj.App.say("Standard: line at %.3f%s cm^-1 by %s, known %.4g, " + ...
                "so every spectrum moves %+.3f cm^-1.", cal.found, ...
                obj.plusMinus(cal.error), how, known, cal.offset);
            if opts.Show, obj.showCalibration(); end
        end

        function s = plusMinus(~, e)
            s = "";
            if ~isempty(e) && isfinite(e), s = sprintf(" +- %.3f", e); end
        end

        function s = calSettings(obj, off)
            %CALSETTINGS  What the Si folder records about its calibration.
            %   Where the line was found, how, and how well, not just the
            %   number that came out. A shift of 0.9 cm^-1 means nothing on its
            %   own; a shift of 0.9 from a line fitted to +-0.001 does.
            s = struct( ...
                'Standard', string(obj.App.Ctrl.siFile.Value), ...
                'KnownLine', obj.App.Ctrl.knownLine.Value, ...
                'Shape', string(obj.App.Ctrl.calShape.Value), ...
                'Offset', off);
            if isempty(obj.Cal), return, end
            s.FoundAt = obj.Cal.found;
            if ~isempty(obj.Cal.error) && isfinite(obj.Cal.error)
                s.FoundError = obj.Cal.error;
            end
            if isfield(obj.Cal, "search"), s.SearchWindow = obj.Cal.search; end
            if isfield(obj.Cal, "range") && numel(obj.Cal.range) == 2
                s.FitRangeLo = obj.Cal.range(1);
                s.FitRangeHi = obj.Cal.range(2);
            end
            if ~isempty(obj.Cal.fit) && ~isempty(obj.Cal.fit{1})
                s.FitR2 = obj.Cal.fit{1}.GOF.R2;
            end
            % What was held or limited by hand is part of how the shift was
            % measured, so it is recorded with it.
            for i = 1:numel(obj.CalParams)
                o = obj.CalParams(i);
                f = matlab.lang.makeValidName("Param_" + o.Name);
                s.(f) = sprintf("fixed=%d value=%g lower=%g upper=%g", ...
                    o.Fixed, o.Value, o.Lower, o.Upper);
            end
        end

        function showCalibration(obj)
            %SHOWCALIBRATION  Open the standard in its own fitting window.
            %   A calibration is a fit, and a fit you cannot see the range of
            %   is a number you have to take on trust.
            if isempty(obj.App.Refs.si)
                uialert(obj.App.Fig, "Pick the measured standard first: the " + ...
                    "Si spectrum from the spectrometer, next to 'standard'.", ...
                    "No standard");
                return
            end
            if isempty(obj.CalDialog) || ~isvalid(obj.CalDialog)
                obj.CalDialog = raman.app.ui.CalibrationDialog(obj.App, obj);
            end
            obj.CalDialog.show();
        end

        % -----------------------------------------------------------------
        %  Saving, step by step
        % -----------------------------------------------------------------

        function f = saveStep(obj, key)
            %SAVESTEP  Write one correction's output into its own folder.
            f = "";
            if isempty(obj.App.Project)
                uialert(obj.App.Fig, "There is no project yet. File > New " + ...
                    "project chooses the folder everything is written to.", ...
                    "No project");
                return
            end
            i = find(string({obj.Steps.key}) == string(key), 1);
            if isempty(i)
                uialert(obj.App.Fig, sprintf( ...
                    "The pipeline has not produced %s. Tick that step and " + ...
                    "press Apply pipeline first.", ...
                    strrep(raman.project.Project.relPath(key), filesep, "/")), ...
                    "Nothing to save");
                return
            end
            s = obj.Steps(i);
            f = obj.App.IO.saveCorrectionStep(s.key, s.set, s.settings, s.what);
            if strlength(f) == 0, return, end       % the overwrite was declined
            [~, leaf] = fileparts(f);
            obj.App.wrote(f, "Wrote %d spectra to %s.", s.set.nSpectra, leaf);
        end

        function saveAllSteps(obj)
            %SAVEALLSTEPS  Every step of the last run, and the final folder.
            if isempty(obj.App.Project)
                uialert(obj.App.Fig, "There is no project yet. File > New " + ...
                    "project chooses the folder everything is written to.", ...
                    "No project");
                return
            end
            if isempty(obj.Steps)
                uialert(obj.App.Fig, "Nothing has been corrected yet. Press " + ...
                    "Apply pipeline first.", "Nothing to save");
                return
            end
            obj.App.IO.saveCorrectionsToProject(obj.Steps, obj.App.Working);
        end

        function onShow(obj)
            %ONSHOW  Arriving at stage 2 shows the folder it will read.
            obj.syncDarkOrder();          % a restored session sets it silently
            obj.syncFilter();
            obj.syncNorm();
            obj.refreshCards();           % ticks set by code show in the list
            if isempty(obj.App.Raw), return, end
            obj.refreshInputs();
            obj.plotBeforeAfter(1);
        end

        function key = inputKey(obj)
            %INPUTKEY  Which stage-1 folder the corrections read.
            key = "raw.data";
            if ~isfield(obj.App.Ctrl, "correctSource") || ...
                    ~isgraphics(obj.App.Ctrl.correctSource)
                return
            end
            k = obj.App.Sources.keyForLabel(string(obj.App.Ctrl.correctSource.Value));
            if strlength(k) > 0, key = k; end
        end

        function S = inputSet(obj)
            %INPUTSET  The spectra the corrections start from.
            S = [];
            if ~isempty(obj.App.Sources), S = obj.App.Sources.get(obj.inputKey()); end
            if isempty(S), S = obj.App.Raw; end
        end

        function refreshInputs(obj)
            %REFRESHINPUTS  Repopulate the input picker with the stage-1 folders.
            if ~isfield(obj.App.Ctrl, "correctSource") || ...
                    ~isgraphics(obj.App.Ctrl.correctSource)
                return
            end
            d = obj.App.Ctrl.correctSource;
            keys = obj.App.Sources.keys();
            keys = keys(startsWith(keys, "raw.") | startsWith(keys, "folder:"));
            if isempty(keys)
                d.Items = {'(no data)'}; d.Value = '(no data)';
                d.Tooltip = "Scan a folder in stage 1 and save it; this then " + ...
                    "names the folder the corrections read.";
                obj.refreshStepInputs();
                return
            end
            labels = arrayfun(@(k) obj.App.Sources.labelOf(k), keys);
            old = string(d.Value);
            d.Items = cellstr(labels);
            if ismember(old, labels)
                d.Value = char(old);
            else
                d.Value = char(labels(1));
            end
            d.Tooltip = obj.App.Sources.describe(obj.inputKey());
            obj.refreshStepInputs();
        end

        function onCorrectSourceChanged(obj)
            S = obj.inputSet();
            if isempty(S)
                obj.App.say("That folder could not be read.");
                return
            end
            obj.App.Ctrl.correctSource.Tooltip = ...
                obj.App.Sources.describe(obj.inputKey());
            obj.plotBeforeAfter(1);
            obj.App.say("Corrections will run on %s · %d spectra.  %s", ...
                obj.App.Sources.labelOf(obj.inputKey()), S.nSpectra, ...
                obj.App.Sources.folderOf(obj.inputKey()));
        end

        function reloadInput(obj)
            %RELOADINPUT  Read the input folder from disk again.
            key = obj.inputKey();
            folder = obj.App.Sources.folderOf(key);
            if strlength(folder) == 0 || ~isfolder(folder)
                uialert(obj.App.Fig, "That source has not been written to a " + ...
                    "folder yet. Save the raw data in stage 1 first.", ...
                    "Nothing on disk");
                return
            end
            dlg = uiprogressdlg(obj.App.Fig, Title="Reading", ...
                Message="Reading " + folder, Indeterminate="on");
            S = obj.App.Sources.reload(key);
            close(dlg);
            if isempty(S)
                uialert(obj.App.Fig, "Nothing could be read from " + folder, ...
                    "Could not reload");
                return
            end
            obj.plotBeforeAfter(1);
            obj.App.say("Reloaded %d spectra from %s.", S.nSpectra, folder);
        end

        % -----------------------------------------------------------------
        %  The steps: each one on its own, or all of them in order
        % -----------------------------------------------------------------

        function S = stageInput(obj)
            %STAGEINPUT  What the first step reads: the chosen folder, with the
            %   spectra the metadata table has unticked left out.
            S = obj.inputSet();
            if isempty(S) || isempty(obj.App.Raw), return, end
            if S.nSpectra == obj.App.Raw.nSpectra
                keep = obj.App.includedIndices();
                if numel(keep) < S.nSpectra, S = S.subset(keep); end
            end
        end

        function [S, label] = inputFor(obj, name)
            %INPUTFOR  What one step reads, and what that is called.
            %
            %   By default the step before it: the corrections are a chain, and
            %   a step that silently read something else would make the chain a
            %   fiction. Which step that is depends on what has actually been
            %   run, so it is worked out rather than assumed, and the picker
            %   beside the step says what it came to, so it can be changed.
            key = obj.stepInputKey(name);
            if strlength(key) > 0
                S = obj.App.Sources.get(key);
                label = obj.App.Sources.labelOf(key);
                return
            end
            [prev, label] = obj.autoInputOf(name);
            if strlength(prev) == 0
                S = obj.stageInput();
                return
            end
            keys = string({obj.Steps.key});
            S = obj.Steps(find(keys == prev, 1)).set;
        end

        function applyStep(obj, name)
            %APPLYSTEP  Run one correction, on whatever it is set to read.
            %
            %   The pipeline is a convenience, not the only way through: data
            %   that needs a dark subtraction and nothing else should not have
            %   to pretend it is running a pipeline to get one.
            if isempty(obj.App.Raw)
                uialert(obj.App.Fig, "Load a folder of spectra first (stage 1).", ...
                    "No data");
                return
            end
            spec = obj.spec(name);
            [S, label] = obj.inputFor(name);
            if isempty(S)
                uialert(obj.App.Fig, sprintf( ...
                    "%s has nothing to read. Load some data, or point it at a " + ...
                    "folder that has some.", spec.Title), "No input");
                return
            end
            if S.nSpectra == 0
                uialert(obj.App.Fig, "Every spectrum is unticked in stage 1, " + ...
                    "so there is nothing to correct. Tick the ones to use.", ...
                    "No spectra ticked");
                return
            end
            dlg = uiprogressdlg(obj.App.Fig, Title=spec.Title, Indeterminate="on");
            cleanup = onCleanup(@() close(dlg));
            try
                [out, settings, ~, notes] = obj.runStep(name, S);
            catch ME
                clear cleanup
                uialert(obj.App.Fig, ME.message, spec.Title + " failed");
                return
            end
            clear cleanup

            obj.recordStep(spec, out, settings, S, label);
            obj.App.Sources.register(spec.Key, out);
            % Steps after it that were already run read the old output: run
            % them again, so what the fit sees (Bose, say) follows the change.
            [redone, redoneKeys, failed] = obj.rerunAfter(spec.Key);
            if ~isempty(redone), out = obj.Steps(end).set; end
            obj.App.Sources.select(spec.Key);
            obj.App.Ctrl.(spec.Enable).Value = true;   % it is part of the chain now
            obj.refreshStepInputs();
            % Before is what this step read, after is what it made.
            obj.showStep(spec.Name);
            obj.App.refreshFitSpectra();

            msg = sprintf("%s:  %s -> %s, %d spectra.", spec.Title, label, ...
                obj.App.Sources.labelOf(spec.Key), out.nSpectra);
            if ~isempty(notes), msg = msg + "   " + strjoin(notes, "; "); end
            if ~isempty(redone)
                msg = msg + "   Redone on it: " + strjoin(redone, ", ") + ".";
            end
            if strlength(failed) > 0, msg = msg + "   Not redone: " + failed; end
            obj.App.say("%s", msg);
            if obj.App.AutoSave
                obj.saveStep(spec.Key);
                for key = redoneKeys, obj.saveStep(key); end
            end
        end

        function [names, keys, failed] = rerunAfter(obj, key)
            %RERUNAFTER  Run again the steps that read KEY's output, in order.
            %   Only steps already run (there is nothing stale otherwise) and
            %   only those that read a set that has just changed, one pointed
            %   at another folder by hand is left alone.
            names = string.empty(1,0); keys = string.empty(1,0); failed = "";
            specs = obj.stepSpecs(); order = [specs.Key];
            i0 = find(order == string(key), 1);
            if isempty(i0), return, end
            changed = string(key);
            for k = i0+1:numel(specs)
                sp = specs(k);
                if ~any(string({obj.Steps.key}) == sp.Key), continue, end
                src = obj.stepInputKey(sp.Name);
                if strlength(src) == 0, src = obj.autoInputOf(sp.Name); end
                if ~ismember(string(src), changed), continue, end
                [S, label] = obj.inputFor(sp.Name);
                if isempty(S) || S.nSpectra == 0, continue, end
                try
                    [out, settings] = obj.runStep(sp.Name, S);
                catch ME
                    failed = sp.Title + ": " + ME.message;
                    return
                end
                obj.recordStep(sp, out, settings, S, label);
                obj.App.Sources.register(sp.Key, out);
                changed(end+1) = sp.Key; %#ok<AGROW>
                names(end+1) = sp.Title; keys(end+1) = sp.Key; %#ok<AGROW>
            end
            if ~isempty(names) && obj.App.Sources.has("corrected.final")
                obj.App.Sources.register("corrected.final", obj.Steps(end).set);
            end
        end

        function [S, settings, text, notes] = runStep(obj, name, S)
            %RUNSTEP  One correction applied to one set.
            %   The only place any of them is actually done, so a step means
            %   the same thing whether it was run on its own or as part of the
            %   pipeline.
            notes = string.empty(1,0);
            switch string(name)
                case "dark"
                    if isempty(obj.App.Refs.dark)
                        error("raman:app:noDark", "Pick a dark reference first.");
                    end
                    obj.syncDarkOrder();
                    method = string(obj.App.Ctrl.darkMethod.Value);
                    order = obj.App.Ctrl.darkOrder.Value;
                    S = raman.correct.darkSubtract(S, obj.App.Refs.dark, ...
                        ClipNegative=obj.App.Ctrl.clipNeg.Value, ...
                        Method=method, Order=order);
                    settings = struct( ...
                        'Reference', string(obj.App.Ctrl.darkFile.Value), ...
                        'Method', method, ...
                        'ClipNegative', logical(obj.App.Ctrl.clipNeg.Value));
                    if method == "polynomial", settings.Order = order; end
                    text = "dark";

                case "si"
                    off = obj.App.Ctrl.calOffset.Value;
                    % An offset in the box is the measurement already made;
                    % otherwise fit the standard now, so that ticking the step
                    % and running it is enough on its own.
                    if ~isempty(obj.App.Refs.si) && off == 0
                        obj.fitStandard(Show=false);
                        off = obj.App.Ctrl.calOffset.Value;
                    end
                    if off == 0
                        error("raman:app:noOffset", ...
                            "There is no shift to apply. Pick the standard and " + ...
                            "fit it, or type an offset in.");
                    end
                    S = raman.correct.calibrateAxis(S, Offset=off);
                    settings = obj.calSettings(off);
                    text = sprintf("calib %+.3f", off);

                case "filter"
                    if isempty(obj.App.Refs.white)
                        error("raman:app:noWhite", ...
                            "Pick a white-light reference first.");
                    end
                    [args, settings] = obj.responseOptions(S);
                    obj.App.Response = raman.correct.instrumentResponse( ...
                        obj.App.Refs.white, args{:});
                    S = raman.correct.applyResponse(S, obj.App.Response);
                    settings.White = refName(obj.App.Refs.white);
                    settings.WhiteDark = refName(obj.App.Refs.whiteDark);
                    text = "response";

                case "bose"
                    S.requireVar("Temperature");
                    % One spectrum without a temperature must not abort the
                    % rest. Drop those, say which, and carry on, app.Raw
                    % still holds everything, so nothing is lost.
                    bad = ~isfinite(S.meta.Temperature);
                    if all(bad)
                        error("raman:app:noTemperatures", ...
                            "No spectrum has a usable Temperature, so the Bose " + ...
                            "correction cannot run. Check the metadata rules, " + ...
                            "or type the temperatures into the table in stage 1.");
                    end
                    if any(bad)
                        nm = S.meta.Name(bad);
                        notes(end+1) = sprintf("%d without Temperature (%s)", ...
                            nnz(bad), strjoin(nm(1:min(3,numel(nm))), ", "));
                        S = S.subset(~bad);
                    end
                    S = raman.correct.boseCorrect(S);
                    settings = struct('Temperature', "from the metadata", ...
                        'HCoverKB', 1.4387768775039337);
                    text = "bose";

                case "baseline"
                    C = obj.App.Ctrl;
                    method = string(C.baseMethod.Value);
                    reg = sort([C.baseLo.Value C.baseHi.Value]);
                    if reg(1) == reg(2), reg = []; end
                    S = raman.correct.baseline(S, Method=method, Lambda=C.baseLambda.Value, ...
                        P=C.baseP.Value, Region=reg);
                    settings = struct('Method', method, 'Lambda', C.baseLambda.Value);
                    if method == "als", settings.P = C.baseP.Value; end
                    if ~isempty(reg), settings.RegionLo = reg(1); settings.RegionHi = reg(2); end
                    text = sprintf("baseline %s, lambda %.3g", method, C.baseLambda.Value);

                case "norm"
                    C = obj.App.Ctrl;
                    how = string(C.normMethod.Value);
                    switch how
                        case "max"
                            S = raman.correct.normalize(S, Method="max");
                            settings = struct('Method', "max");
                        case "range"
                            reg = obj.normRegion();
                            if isempty(reg)
                                error("raman:app:noNormRange", ...
                                    "Give the range to normalise over: from < to.");
                            end
                            stat = string(C.normStat.Value);
                            S = raman.correct.normalize(S, Method=stat, Region=reg);
                            names = struct('max', "max", 'region', "mean", 'area', "area");
                            settings = struct('Method', names.(stat) + " in range", ...
                                'RegionLo', reg(1), 'RegionHi', reg(2));
                        case "value"
                            v = C.normValue.Value;
                            if ~isfinite(v) || v == 0
                                error("raman:app:badNormValue", ...
                                    "Give a non-zero number to divide by.");
                            end
                            S = raman.correct.normalize(S, Method="value", Value=v);
                            settings = struct('Method', "user defined", 'DividedBy', v);
                    end
                    text = "normalise " + settings.Method;

                otherwise
                    error("raman:app:unknownStep", ...
                        "No correction called '%s'.", name);
            end
        end

        function recordStep(obj, spec, S, settings, In, inLabel)
            %RECORDSTEP  Keep what a step produced, in pipeline order.
            %   With the settings that produced it, so saving it an hour later
            %   still records the run it came from, and with what it read, so
            %   its before and after can be shown.
            row = struct('key', spec.Key, 'set', S, 'settings', settings, ...
                'what', spec.What, 'input', In, 'inputLabel', string(inLabel));
            keys = string({obj.Steps.key});
            i = find(keys == spec.Key, 1);
            if isempty(i)
                obj.Steps(end+1) = row;
            else
                obj.Steps(i) = row;
            end
            obj.sortSteps();
            obj.App.Working = S;
            [~, leaf] = fileparts(raman.project.Project.relPath(spec.Key));
            obj.App.note(sprintf("%s: %d spectra", leaf, S.nSpectra));
            obj.refreshCards();        % the step is marked applied
        end

        function sortSteps(obj)
            %SORTSTEPS  The record stays in pipeline order however it was made.
            if numel(obj.Steps) < 2, return, end
            order = [obj.stepSpecs().Key];
            rank = zeros(1, numel(obj.Steps));
            for k = 1:numel(obj.Steps)
                i = find(order == string(obj.Steps(k).key), 1);
                if isempty(i), rank(k) = numel(order) + k; else, rank(k) = i; end
            end
            [~, ord] = sort(rank);
            obj.Steps = obj.Steps(ord);
        end

        function doCorrect(obj)
            %DOCORRECT  Every ticked step, in order, each on the last one's output.
            if isempty(obj.App.Raw)
                uialert(obj.App.Fig, "Load a folder of spectra first (stage 1).", "No data");
                return
            end
            if obj.stageInput().nSpectra == 0
                uialert(obj.App.Fig, "Every spectrum is unticked in stage 1, " + ...
                    "so there is nothing to correct. Tick the ones to use.", ...
                    "No spectra ticked");
                return
            end
            dlg = uiprogressdlg(obj.App.Fig, Title="Correcting", Indeterminate="on");
            cleanup = onCleanup(@() close(dlg));

            nIn = obj.inputSet().nSpectra;
            S = obj.stageInput();
            steps = string.empty;
            notes = string.empty;
            if S.nSpectra < nIn
                notes(end+1) = sprintf("%d excluded by tick box", nIn - S.nSpectra);
            end
            % A fresh run replaces the record: what is offered for saving is
            % what this run produced, not a mixture with an earlier one.
            obj.Steps(:) = [];

            specs = obj.stepSpecs();
            inLabel = obj.App.Sources.labelOf(obj.inputKey());
            for k = 1:numel(specs)
                if ~obj.App.Ctrl.(specs(k).Enable).Value, continue, end
                dlg.Message = specs(k).Title + "...";
                In = S;
                try
                    [S, settings, text, more] = obj.runStep(specs(k).Name, S);
                catch ME
                    clear cleanup
                    uialert(obj.App.Fig, ME.message, "Correction failed");
                    return
                end
                steps(end+1) = text; %#ok<AGROW>
                notes = [notes more]; %#ok<AGROW>
                obj.recordStep(specs(k), S, settings, In, inLabel);
                inLabel = specs(k).Title;
            end
            clear cleanup

            obj.App.Working = S;
            % Every step is offered to the later stages by name, and the fit
            % stage picks up whichever of them it prefers, the Bose-corrected
            % one, normally. Nothing downstream has to guess what "the data"
            % means any more.
            obj.App.Sources.registerStages(obj.Steps);
            % The end of the chain is registered even when no step was
            % enabled: with spectra excluded by tick box it is still not the
            % same set as the raw one.
            obj.App.Sources.register("corrected.final", S);
            obj.App.Sources.select(obj.App.Sources.default());
            obj.refreshStepInputs();

            msg = "No correction steps were enabled.";
            if ~isempty(steps)
                msg = "Applied: " + strjoin(steps, " -> ");
            end
            msg = msg + sprintf("   [%d of %d spectra]", S.nSpectra, nIn);
            if ~isempty(notes)
                msg = msg + "   skipped: " + strjoin(notes, "; ");
            end
            if ~isempty(obj.Steps)
                msg = msg + "   fitting: " + ...
                    obj.App.Sources.labelOf(obj.App.Sources.Selected);
            end
            obj.App.say("%s", msg);
            obj.showStep("chain");
            obj.App.refreshFitSpectra();
            if obj.App.AutoSave
                obj.App.saveCorrectionsToProject(obj.Steps, S);
            end
        end

        function r = normRegion(obj)
            %NORMREGION  The window the normaliser is taken over, [] for all.
            r = [obj.App.Ctrl.normLo.Value obj.App.Ctrl.normHi.Value];
            if r(2) <= r(1), r = []; end
        end

        function doResetCorrections(obj)
            if isempty(obj.App.Raw), return, end
            obj.App.Working = obj.App.Raw;
            obj.App.Sources.select("raw.data");
            obj.App.say("Reset to raw.");
            obj.showStep("chain");
            obj.App.refreshFitSpectra();
        end

        function redrawPlots(obj)
            %REDRAWPLOTS  The before/after panels, put off while hidden.
            obj.plotBeforeAfter(1);
        end

        function sig = plotSignature(obj, k)
            %PLOTSIGNATURE  Everything the before/after panels depend on.
            %   The data enter as a sum over every value: any change to the
            %   spectra changes it, and it costs microseconds.
            fp = @(S) fingerprint(S);
            parts = [obj.Showing, string(obj.App.Ctrl.colorby.Value), ...
                obj.inputKey(), string(k), string(numel(obj.Steps)), ...
                fp(obj.inputSet()), fp(obj.App.Working), ...
                string(raman.util.Perf.settings().PlotPoints)];
            if ~isempty(obj.App.Sources)
                parts(end+1) = obj.App.Sources.Selected;
            end
            for i = 1:numel(obj.Steps)
                parts(end+1) = fp(obj.Steps(i).set); %#ok<AGROW>
            end
            sig = strjoin(parts, "|");
            function t = fingerprint(S)
                if isempty(S), t = "-"; return, end
                if S.isShared
                    v = sum(S.Y, "all");
                else
                    v = sum(cellfun(@(s) sum(s.y), S.ragged));
                end
                t = sprintf("%d:%s:%.17g", S.nSpectra, S.yUnit, v);
            end
        end

        function plotBeforeAfter(obj, k)
            if isempty(obj.App.Raw), return, end
            % Hidden: onShow draws it on arrival. Shown, and what would be
            % drawn is what is already there: nothing to do.
            if obj.later("redrawPlots"), return, end
            sig = obj.plotSignature(k);
            if sig == obj.DrawnSig && ~isempty(obj.App.Ax.correctAfter.Children)
                return
            end
            obj.DrawnSig = sig;
            cla(obj.App.Ax.correctBefore); cla(obj.App.Ax.correctAfter);
            cb = string(obj.App.Ctrl.colorby.Value);
            if cb == "(none)", cb = ""; end
            % One step on show: what it read against what it made.
            if obj.Showing ~= "chain"
                sp = obj.spec(obj.Showing);
                i = find(string({obj.Steps.key}) == sp.Key, 1);
                if ~isempty(i) && ~isempty(obj.Steps(i).input)
                    row = obj.Steps(i);
                    row.input.plotAll(Axes=obj.App.Ax.correctBefore, ColorBy=cb, ...
                        Highlight=min(k, row.input.nSpectra));
                    title(obj.App.Ax.correctBefore, "Before  ·  " + ...
                        row.inputLabel, Interpreter="none");
                    row.set.plotAll(Axes=obj.App.Ax.correctAfter, ColorBy=cb, ...
                        Highlight=min(k, row.set.nSpectra));
                    title(obj.App.Ax.correctAfter, "After  ·  " + sp.Title, ...
                        Interpreter="none");
                    if sp.Name == "baseline", obj.drawBaseline(row, k); end
                    return
                end
            end
            % "Before" is the folder the corrections will actually read, not
            % the last thing scanned, so the two panels are the same run.
            B = obj.inputSet();
            if isempty(B), B = obj.App.Raw; end
            B.plotAll(Axes=obj.App.Ax.correctBefore, ColorBy=cb, ...
                Highlight=min(k, B.nSpectra));
            title(obj.App.Ax.correctBefore, obj.App.Sources.labelOf(obj.inputKey()), ...
                Interpreter="none");
            after = "Corrected";
            if ~isempty(obj.App.Working)
                obj.App.Working.plotAll(Axes=obj.App.Ax.correctAfter, ColorBy=cb, ...
                    Highlight=min(k, obj.App.Working.nSpectra));
                % Say which step is on screen: the panel shows what the
                % pipeline handed on, which is the Bose-corrected set rather
                % than the last step whenever both exist.
                if ~isempty(obj.App.Sources) && ...
                        strlength(obj.App.Sources.Selected) > 0
                    after = obj.App.Sources.labelOf(obj.App.Sources.Selected);
                end
            end
            title(obj.App.Ax.correctAfter, after, Interpreter="none");
        end

        function drawBaseline(obj, row, k)
            %DRAWBASELINE  The curve that was subtracted, dashed over the
            %   highlighted spectrum on Before: the way to judge lambda.
            i = min(k, row.input.nSpectra);
            if i < 1 || i > row.set.nSpectra, return, end
            b = row.input.get(i); a = row.set.get(i);
            if numel(a.y) ~= numel(b.y), return, end
            ax = obj.App.Ax.correctBefore;
            hold(ax, "on");
            plot(ax, b.x, b.y - a.y, "--", Color=[0.85 0.15 0.15], LineWidth=1.6, ...
                DisplayName="baseline subtracted");
            hold(ax, "off");
        end

        function showProvenance(obj)
            if isempty(obj.App.Working)
                uialert(obj.App.Fig, "Nothing has been loaded yet.", "No provenance");
                return
            end
            W = obj.App.Working;
            h = W.history;
            E = struct('time', {}, 'title', {}, 'chips', {}, 'detail', {}, ...
                'folder', {}, 'short', {}, 'kind', {});
            for k = 1:numel(h)
                p = h(k).params;
                folder = ""; short = "";
                % A folder read or written is a link, not a chip.
                if isstruct(p) && isfield(p, "target") && isfolder(string(p.target))
                    folder = string(p.target); short = obj.App.IO.shortPath(folder);
                    p = rmfield(p, "target");
                end
                E(end+1) = struct('time', string(h(k).when, "HH:mm:ss"), ...
                    'title', raman.app.ui.Timeline.opTitle(h(k).op), ...
                    'chips', raman.app.ui.Timeline.chips(p), 'detail', "", ...
                    'folder', folder, 'short', short, 'kind', "step"); %#ok<AGROW>
            end
            f = obj.App.own(raman.app.ui.window(Name="Provenance", ...
                Position=RamanApp.fitToScreen([820 560])));
            movegui(f, "center");
            g = uigridlayout(f, [3 1], Padding=[0 0 0 0], RowSpacing=0);
            g.RowHeight = {44, '1x', 46};
            head = uigridlayout(g, [1 2], Padding=[16 6 16 4], ColumnSpacing=10);
            head.ColumnWidth = {'1x', 'fit'};
            name = "Working data";
            try, name = string(obj.App.Sources.labelOf(obj.App.Sources.Selected)); catch, end
            uilabel(head, Text=name, FontSize=15, FontWeight="bold");
            uilabel(head, Text=sprintf("%d %s  ·  %d %s", W.nSpectra, ...
                raman.app.ui.Theme.plural(W.nSpectra, "spectrum", "spectra"), ...
                numel(E), raman.app.ui.Theme.plural(numel(E), "step", "steps")), ...
                FontColor=raman.app.ui.Theme.colors().Muted);
            T = raman.app.ui.Timeline(g, Mode="steps", ...
                OnOpen=@(d) obj.App.IO.reveal(d));
            T.update(E);
            b = uigridlayout(g, [1 3], Padding=[16 8 16 10], ColumnSpacing=8);
            b.ColumnWidth = {'1x', 110, 90};
            uilabel(b, Text="");
            uibutton(b, Text="Copy", Tooltip="The steps as text, to the clipboard", ...
                ButtonPushedFcn=@(~,~) clipboard("copy", T.text()));
            uibutton(b, Text="Close", ButtonPushedFcn=@(~,~) close(f));
            f.UserData = T;
        end
    end
end

function g = plotFrame(parent, row, th)
% A plot's own frame in row ROW of PARENT: a borderless panel holding a
% one-cell grid, so the axes is sized to the frame and never spills past it.
holder = uipanel(parent, BorderType="none", BackgroundColor=th.Card, Tag="plotFrame");
holder.Layout.Row = row;
g = uigridlayout(holder, [1 1], Padding=[0 0 0 4], BackgroundColor=th.Card);
end
