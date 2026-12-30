classdef DataStage < raman.app.Stage
%DATASTAGE  Stage 1: find the files, read them, and say what came back.
%
%   Part of the RamanApp window. The application object owns the data
%   and the shell; this owns one piece of the behaviour and reaches the
%   rest through App.
%
%   See also RamanApp, raman.app.Stage

    properties
        NormGrid                            % the Spectra card's grid (row 3: the background interval)
        LoadGrid                            % the Load and inspect card's grid (row 9: the load report)
        MetaTools = []                      % the metadata table's toolbar
        % Every column, or just the name and what varies (Temperature): what
        % is the same for every spectrum (laser, exposure, sample) is taken
        % into the measurement conditions at import, so the table is short
        % from the start. The table header's Columns shows them all.
        MetaAll (1,1) logical = false
        MetaChosen (1,1) logical = false    % the person picked, so it stays
        LoadedOnce (1,1) logical = false
        ReportTools = []                    % the load report's toolbar
        NormPrevious (1,1) string = "none"  % what to go back to on Cancel
    end

    methods
        function obj = DataStage(app)
            obj@raman.app.Stage(app);
        end

        function build(obj)
            %BUILD  The Data workspace (GUI/UX redesign v2):
            %
            %   +- Load and inspect ------------+  +- Spectra --------------------------+
            %   | Folder [.......] Browse       |  | Show [..]        Colour by [..]    |
            %   | Pattern [..]   [ ] Recursive  |  | Offset [..]      Normalise [..]    |
            %   | Sort by [..]   [ ] Regrid     |  | Background interval  lo  hi  Pick  |
            %   | [        Scan folder        ] |  |                                    |
            %   | Spectra / editable metadata   |  |          the spectra               |
            %   | [ the metadata table        ] |  |                                    |
            %   | Load report: 2 issues         |  | Save offset  Save normalised  Save |
            %   | Metadata rules  Conditions    |  |                       all variants |
            %   +-------------------------------+  +------------------------------------+
            %
            %   Editing the metadata and presenting the spectra are separate
            %   jobs, side by side; offset and normalisation are previews until
            %   one of the Saves writes them to a folder of their own.
            th = raman.app.ui.Theme.colors();
            g = uigridlayout(obj.App.Panels.data, [1 2]);
            g.ColumnWidth = {440, '1x'};
            obj.App.split(g, 440);       % gives way on a small screen
            g.Padding = [0 0 0 0];
            g.ColumnSpacing = 8;

            % ---- left: three cards, each as tall as what it holds ----
            %   Load (the folder and the scan), Spectra and metadata (as tall
            %   as the spectra imported), Load report (opened from Load's
            %   header, as tall as its rows), and below them, nothing.
            lc = uigridlayout(g, [4 1], Padding=[0 0 0 0], RowSpacing=8, ...
                BackgroundColor=th.Workspace);
            lc.RowHeight = {188, 200, 0, '1x'};
            obj.LoadGrid = lc;            % row 3: the load report, 0 while closed
            loadCard = raman.app.ui.Card(lc, "Load", App=obj.App, Fold="rows");
            lg = uigridlayout(loadCard.Body, [4 3], RowSpacing=6, Padding=[10 8 10 8]);
            lg.RowHeight = {28 28 28 30};
            lg.ColumnWidth = {70, '1x', 96};

            uilabel(lg, Text="Folder");
            obj.App.Ctrl.folder = uieditfield(lg, Value="", ...
                Placeholder="the folder the spectra are in");
            uibutton(lg, Text="Browse", ButtonPushedFcn=@(~,~) obj.pickFolder());

            uilabel(lg, Text="Pattern");
            obj.App.Ctrl.pattern = uieditfield(lg, Value="*.txt");
            obj.App.Ctrl.recursive = uicheckbox(lg, Text="Recursive", ...
                Tooltip="Look in the folders inside it too");

            uilabel(lg, Text="Sort by");
            obj.App.Ctrl.sortby = uidropdown(lg, Items={'(none)'}, Value='(none)');
            obj.App.Ctrl.regrid = uicheckbox(lg, Text="Regrid", ...
                Tooltip="Put every spectrum on one common x axis");

            b = uibutton(lg, Text="Scan folder", FontWeight="bold", ...
                ButtonPushedFcn=@(~,~) obj.doScan());
            b.Layout.Row = 4; b.Layout.Column = [1 3];

            % A rule that misread a filename must be repairable here and now:
            % retyping the temperature is the difference between an afternoon
            % of analysis and a rescan with a new regular expression. The
            % table's own bar carries the two bulk actions on Include:
            % unticking nineteen boxes to look at one spectrum is not a thing
            % anyone should have to do by hand.
            metaCard = raman.app.ui.Card(lc, "Spectra and metadata", App=obj.App, Fold="rows");
            mg = uigridlayout(metaCard.Body, [1 1], Padding=[0 0 0 0]);     % edge to edge
            obj.App.Ctrl.metaTable = uitable(mg, Data=table(), ...
                SelectionType="row", ...
                Tooltip="Read from the file names; every cell can be edited. " + ...
                        "Include decides which spectra take part.", ...
                SelectionChangedFcn=@(src,ev) obj.onSelectSpectrum(ev), ...
                CellEditCallback=@(src,ev) obj.onMetaEdit(src, ev));
            obj.MetaTools = raman.app.ui.TableTools(obj.App.Ctrl.metaTable, ...
                App=obj.App, PopOut=false, Card=metaCard, Buttons={ ...
                "Tick all", @() obj.tickAll(true), "Include every spectrum again", "check-all"; ...
                "Untick all", @() obj.tickAll(false), ...
                "Clear every tick, then tick just the ones you want to look at", "uncheck-all"; ...
                "Columns", @() obj.toggleColumns(), ...
                "Every column, or just the name and the series variable", "table"});
            % As tall as the spectra imported: 3 rows at least, 18 at most.
            raman.app.ui.TableFit.attach(obj.App.Ctrl.metaTable, MinRows=3, MaxRows=18);

            % The card's own actions sit in its header, compact: what the
            % scan made of each file (counted on the button), the rules that
            % read the file names, and the measurement conditions.
            obj.App.Ctrl.reportBtn = loadCard.addTool("Report", @() obj.toggleReport(), ...
                Icon="file-text", ...
                Tooltip="What was read from each file, and what was skipped and why");
            loadCard.addTool("", @() obj.showRules(), Icon="settings", ...
                Tooltip="Metadata rules..." + newline + ...
                        "How each variable is read from the file names");
            obj.App.Ctrl.condBtn = loadCard.addTool("Conditions", ...
                @() obj.showConditions(), Icon="clipboard-list", ...
                Tooltip="Measurement conditions: laser, grating, filter, acquisition");
            try obj.refreshConditionsButton(); catch, end
            repCard = raman.app.ui.Card(lc, "Load report", App=obj.App, Fold="rows");
            rpg = uigridlayout(repCard.Body, [1 1], Padding=[0 0 0 0]);
            obj.App.Ctrl.reportTable = raman.app.ui.HtmlTable(rpg, Card=repCard, ...
                App=obj.App, Data=table(), Empty="Scan a folder to see what was read");
            raman.app.ui.TableFit.attach(obj.App.Ctrl.reportTable, MinRows=2, MaxRows=10);

            % ---- right: the spectra ----
            specCard = raman.app.ui.Card(g, "Spectra", App=obj.App);
            right = specCard.Body;
            raman.app.ui.Splitter.attach(g, "cols");
            rg = uigridlayout(right, [5 1], RowSpacing=6, Padding=[10 8 10 8]);
            rg.RowHeight = {28, 28, 0, '1x', 0};      % row 5: the saves, now in the header
            obj.NormGrid = rg;

            t1 = uigridlayout(rg, [1 4], Padding=[0 0 0 0], ColumnSpacing=8);
            t1.ColumnWidth = {80, '1x', 80, '1x'};
            uilabel(t1, Text="Show", FontWeight="bold", FontColor=th.Muted);
            % Ticked is the default: everything starts ticked, so the first
            % view is the whole set, and unticking a row takes it off the plot
            % straight away. "all" is the override for looking at everything
            % without disturbing a selection you have built up.
            obj.App.Ctrl.showWhich = uidropdown(t1, ...
                Items={'ticked only','all'}, Value='ticked only', ...
                Tooltip="Draw every spectrum, or only the rows still ticked " + ...
                        "in the metadata table", ...
                ValueChangedFcn=@(~,~) obj.refreshDataPlot());
            uilabel(t1, Text="Colour by", FontWeight="bold", FontColor=th.Muted);
            % Every variable the spectra have, then the ones they could have:
            % choosing one of those asks for its value spectrum by spectrum.
            obj.App.Ctrl.colorby = uidropdown(t1, Items={'(none)'}, Value='(none)', ...
                Tooltip="Colour each spectrum by the value of a variable. " + ...
                        "Choose Pressure, a field or your own to type its values in.", ...
                ValueChangedFcn=@(src,ev) obj.onColourBy(ev));

            t2 = uigridlayout(rg, [1 4], Padding=[0 0 0 0], ColumnSpacing=8);
            t2.ColumnWidth = {80, '1x', 80, '1x'};
            uilabel(t2, Text="Offset", FontWeight="bold", FontColor=th.Muted);
            obj.App.Ctrl.offset = uispinner(t2, Value=0, Limits=[0 Inf], Step=50, ...
                Tooltip="Lift each spectrum above the last, to see them apart (a preview)", ...
                ValueChangedFcn=@(~,~) obj.refreshDataPlot());
            uilabel(t2, Text="Normalise", FontWeight="bold", FontColor=th.Muted);
            % Three conventions. "background level" divides every spectrum
            % by its mean over a featureless stretch: that stands for the
            % throughput of the measurement, so dividing by it takes out
            % drift in laser power or focus and leaves the peaks comparable.
            obj.App.Ctrl.normalize = uidropdown(t2, ...
                Items={'none', 'max', 'background level'}, ...
                ItemsData={'none', 'max', 'region'}, Value='none', ...
                Tooltip="none: as measured." + newline + ...
                        "max: divide each spectrum by its own maximum." + newline + ...
                        "background level: divide by the mean over a " + ...
                        "background range you choose.", ...
                ValueChangedFcn=@(src,ev) obj.onNormalizeChanged(ev));

            % The background interval, shown while background level is the
            % normalisation: typed, picked on the plot, or chosen in a window.
            t3 = uigridlayout(rg, [1 6], Padding=[0 0 0 0], ColumnSpacing=6);
            t3.ColumnWidth = {'fit', '1x', '1x', 'fit', 56, 84};
            uilabel(t3, Text="Background interval (cm⁻¹)", FontColor=th.Muted);
            obj.App.Ctrl.bgLo = uieditfield(t3, "numeric", Value=0, ...
                Tooltip="Low end of the background range, in the abscissa's " + ...
                        "own units", ...
                ValueChangedFcn=@(~,~) obj.refreshDataPlot());
            obj.App.Ctrl.bgHi = uieditfield(t3, "numeric", Value=0, ...
                Tooltip="High end of the background range", ...
                ValueChangedFcn=@(~,~) obj.refreshDataPlot());
            uilabel(t3, Text="");
            obj.App.Ctrl.bgPick = uibutton(t3, "state", Text="Pick", ...
                Tooltip="Then drag across a featureless stretch of the plot " + ...
                        "to set the background range", ...
                ValueChangedFcn=@(src,~) obj.App.armRangePick("bg", src.Value));
            obj.App.Ctrl.bgRange = uibutton(t3, Text="Range...", ...
                Tooltip="Choose the background range", ...
                ButtonPushedFcn=@(~,~) obj.chooseBackgroundRange());

            % The plot in a frame of its own: with a colour bar, MATLAB can
            % leave an axes larger than its row after a resize; the frame
            % keeps it inside, clear of the controls above.
            holder = uipanel(rg, BorderType="none", BackgroundColor=th.Card, Tag="plotFrame");
            holder.Layout.Row = 4;
            obj.App.Ax.data = uiaxes(uigridlayout(holder, [1 1], Padding=[0 0 0 4], ...
                BackgroundColor=th.Card));
            title(obj.App.Ax.data, "No data loaded");
            % A press on the plot starts the background-range drag while
            % Pick is down; otherwise it does what the axes normally do.
            obj.App.Ax.data.ButtonDownFcn = @(~,ev) obj.onDataAxesClick(ev);

            % The previews become folders only here: each Save writes its
            % own, and Save all variants writes the data and every one.
            specCard.addTool("Offset", @() obj.App.saveRawVariant("offset"), Icon="save", ...
                Tooltip="Save offset" + newline + ...
                        "Write the offset spectra to 01 Raw Data/data offset");
            specCard.addTool("Normalised", @() obj.App.saveRawVariant("norm"), Icon="save", ...
                Tooltip="Save normalised" + newline + ...
                        "Write the normalised spectra to 01 Raw Data/" + ...
                        "normalized/<max or background>, with an offset " + ...
                        "subfolder when an offset is set");
            specCard.addTool("Save all variants", @() obj.App.saveRawToProject(), ...
                Icon="save", Primary=true, ...
                Tooltip="The data folder, and every variant the controls " + ...
                        "above describe");
            obj.updateNormControls();

            % Drag the background range straight onto the spectra, the same
            % way the fit range is picked in stage 3.
            obj.App.attachRange("bg", obj.App.Ax.data, ...
                obj.App.Ctrl.bgLo, obj.App.Ctrl.bgHi, obj.App.Ctrl.bgPick, ...
                @() obj.refreshDataPlot());
        end

        function toggleReport(obj)
            %TOGGLEREPORT  Open the load report's card (as tall as its rows),
            %   or close it.
            lc = obj.LoadGrid;
            if isempty(lc) || ~isvalid(lc), return, end
            open = isequal(raman.app.ui.Theme.cell(lc, "RowHeight", 3), 0);
            if open
                raman.app.ui.Theme.setRow(lc, 3, 1);           % open, then fitted
                raman.app.ui.TableFit.fit(obj.App.Ctrl.reportTable);
            else
                raman.app.ui.Theme.setRow(lc, 3, 0);
            end
            obj.refreshReportButton();
        end

        function refreshReportButton(obj)
            %REFRESHREPORTBUTTON  "Load report: 2 issues", amber while any
            %   file was skipped or misread; plain when every file was read.
            C = obj.App.Ctrl;
            if ~isfield(C, "reportBtn") || ~isgraphics(C.reportBtn), return, end
            th = raman.app.ui.Theme.colors();
            T = C.reportTable.Data;
            if ~isempty(obj.MetaTools) && isvalid(obj.MetaTools), obj.MetaTools.refresh(); end
            n = 0;
            if istable(T) && ismember("Status", string(T.Properties.VariableNames))
                n = nnz(string(T.Status) ~= "ok");
            end
            open = ~isequal(raman.app.ui.Theme.cell(obj.LoadGrid, "RowHeight", 3), 0);
            what = ifelse(open, "Hide", "Show");
            if ~istable(T) || height(T) == 0
                C.reportBtn.Text = "Report";
                C.reportBtn.Tooltip = what + " the load report";
                C.reportBtn.FontColor = th.Text;
            elseif n == 0
                C.reportBtn.Text = "Report ✓";
                C.reportBtn.Tooltip = sprintf("%s the load report: all %d files read", what, height(T));
                C.reportBtn.FontColor = th.Text;
            else
                C.reportBtn.Text = sprintf("Report · %d", n);
                C.reportBtn.Tooltip = sprintf("%s the load report: %d issue%s", what, n, ...
                    repmat('s', 1, n ~= 1));
                C.reportBtn.FontColor = [0.62 0.36 0.02];
            end
        end

        function updateNormControls(obj)
            %UPDATENORMCONTROLS  The background range is shown only when it is
            %   used: for "background level", and for nothing else.
            if isempty(obj.NormGrid) || ~isvalid(obj.NormGrid), return, end
            on = string(obj.App.Ctrl.normalize.Value) == "region";
            raman.app.ui.Theme.setRow(obj.NormGrid, 3, 28 * on);       % the background interval row
            vis = matlab.lang.OnOffSwitchState(on);
            for c = ["bgLo" "bgHi" "bgPick" "bgRange"]
                obj.App.Ctrl.(c).Visible = vis;
            end
            % Normalised spectra are of order 1, so an offset step of 50
            % counts would throw them off the plot in one click.
            if string(obj.App.Ctrl.normalize.Value) == "none"
                obj.App.Ctrl.offset.Step = 50;
            else
                obj.App.Ctrl.offset.Step = 0.1;
            end
        end

        function onNormalizeChanged(obj, ev)
            %ONNORMALIZECHANGED  Picking "background level" asks for the range
            %   straight away, since it means nothing without one.
            obj.NormPrevious = string(ev.PreviousValue);
            obj.updateNormControls();
            if string(ev.Value) == "region"
                obj.chooseBackgroundRange();
            end
            obj.refreshDataPlot();
        end

        function chooseBackgroundRange(obj)
            %CHOOSEBACKGROUNDRANGE  A small window for the background range.
            %
            %   Type the two ends, or press Pick on the plot and drag across a
            %   stretch with no peaks in it. Cancelling without a range goes
            %   back to the normalisation that was set before.
            C = obj.App.Ctrl;
            lo = C.bgLo.Value; hi = C.bgHi.Value;
            span = obj.dataSpan();
            if hi <= lo && all(isfinite(span))
                % A starting suggestion: the first tenth of the axis, where a
                % Raman spectrum is most often featureless. Edit it freely.
                lo = span(1); hi = lo + 0.1*diff(span);
            end
            f = obj.App.own(raman.app.ui.window(Name="Background range", ...
                Position=RamanApp.fitToScreen([420 200]), WindowStyle="modal"));
            movegui(f, "center");
            gg = uigridlayout(f, [4 5]);
            gg.RowHeight = {'fit', 26, 'fit', 30};
            gg.ColumnWidth = {40, '1x', 22, '1x', 40};
            l = uilabel(gg, WordWrap="on", FontColor=[0.35 0.35 0.4], Text= ...
                "Each spectrum is divided by its mean over this range. " + ...
                "Choose a stretch with no peaks.");
            l.Layout.Column = [1 5];
            raman.app.ui.Theme.quiet(l);
            unit = "cm^-1";
            if ~isempty(obj.App.Raw) && obj.App.Raw.nSpectra > 0
                unit = obj.App.Raw.xUnit;
            end
            unit = raman.figures.xLabel(unit, Text=true);
            uilabel(gg, Text="from");
            eLo = uieditfield(gg, "numeric", Value=lo);
            uilabel(gg, Text="to", HorizontalAlignment="center");
            eHi = uieditfield(gg, "numeric", Value=hi);
            uilabel(gg, Text=unit, FontColor=[0.4 0.4 0.45]);
            % Where there is data to choose from at all.
            have = "";
            if all(isfinite(span))
                have = sprintf("The data run from %.4g to %.4g %s.", span(1), span(2), unit);
            end
            l = uilabel(gg, Text=have, FontColor=[0.4 0.4 0.45]);
            l.Layout.Column = [1 5];
            b = uigridlayout(gg, [1 3], Padding=[0 0 0 0], ColumnSpacing=6);
            b.Layout.Column = [1 5];
            uibutton(b, Text="Use this range", FontWeight="bold", ...
                ButtonPushedFcn=@(~,~) useIt());
            uibutton(b, Text="Pick on the plot", ...
                Tooltip="Close this and drag across the spectra behind it", ...
                ButtonPushedFcn=@(~,~) pickIt());
            uibutton(b, Text="Cancel", ButtonPushedFcn=@(~,~) cancelIt());
            raman.app.ui.Theme.fitWindow(f, gg);       % no empty band under the buttons

            function useIt()
                if eHi.Value <= eLo.Value
                    uialert(f, "The range needs from < to.", "Range");
                    return
                end
                C.bgLo.Value = eLo.Value; C.bgHi.Value = eHi.Value;
                close(f);
                obj.refreshDataPlot();
            end
            function pickIt()
                close(f);
                % The spectra as measured are on the plot while no range is
                % set, so there is something to drag across.
                obj.refreshDataPlot();
                C.bgPick.Value = true;
                obj.App.armRangePick("bg", true);
                obj.App.say("Drag across a featureless stretch of the plot " + ...
                    "to set the background range.");
            end
            function cancelIt()
                close(f);
                if C.bgHi.Value <= C.bgLo.Value
                    % No range at all: background level cannot be applied, so
                    % put back what was there rather than leave an error up.
                    prev = obj.NormPrevious;
                    if ~ismember(prev, ["none" "max"]), prev = "none"; end
                    C.normalize.Value = char(prev);
                    obj.updateNormControls();
                    obj.refreshDataPlot();
                end
            end
        end

        % -----------------------------------------------------------------
        %  Stage 2 : Correct
        % -----------------------------------------------------------------

        function pickFolder(obj)
            start = obj.App.Ctrl.folder.Value;
            if strlength(start) == 0 || ~isfolder(start), start = pwd; end
            d = uigetdir(start, "Folder of spectra");
            figure(obj.App.Fig);
            if isequal(d, 0), return, end
            d = string(d);
            obj.App.Ctrl.folder.Value = d;

            % Looking inside the folder is not free: a network share, or one
            % holding thousands of files, takes a noticeable moment. A window
            % that sits there apparently doing nothing invites a second click
            % on Browse, so hold the user off while it looks, then say what is
            % in there, pressing Scan is then not a guess.
            dlg = uiprogressdlg(obj.App.Fig, Title="Reading the folder", ...
                Message="Looking in " + d + " ...", Indeterminate="on");
            cleanup = onCleanup(@() close(dlg));
            try
                n = obj.countMatching(d);
            catch
                n = -1;     % unreadable, or gone between choosing and looking
            end
            clear cleanup

            pat = string(obj.App.Ctrl.pattern.Value);
            if n < 0
                obj.App.say("Could not read %s.", d);
            elseif n == 0
                obj.App.say("No files matching %s in %s · check the " + ...
                    "pattern, or tick Recursive.", pat, d);
            else
                obj.App.say("%d file(s) matching %s in %s. Press Scan folder " + ...
                    "to read them.", n, pat, d);
            end
        end

        function n = countMatching(obj, folder)
            %COUNTMATCHING  How many files the current pattern would pick up.
            %   The same pattern and Recursive tick that SCANFOLDER will use,
            %   so the count is what pressing Scan is about to read.
            pat = string(obj.App.Ctrl.pattern.Value);
            if strlength(pat) == 0, pat = "*.txt"; end
            if obj.App.Ctrl.recursive.Value
                L = dir(fullfile(folder, "**", pat));
            else
                L = dir(fullfile(folder, pat));
            end
            if isempty(L), n = 0; else, n = nnz(~[L.isdir]); end
        end

        function pickRef(obj, which)
            [f, p] = uigetfile({'*.txt;*.csv;*.dat;*.asc', 'Spectra'; '*.*', 'All'}, ...
                sprintf("Choose the %s reference", which));
            figure(obj.App.Fig);
            if isequal(f, 0), return, end
            file = string(fullfile(p, f));
            % Reading the reference happens here, not on Apply, so the wait is
            % now rather than in the middle of the correction. Say so.
            dlg = uiprogressdlg(obj.App.Fig, Title="Reading", ...
                Message="Reading " + string(f) + " ...", Indeterminate="on");
            cleanup = onCleanup(@() close(dlg));
            try
                s = raman.io.read(file);
                if iscell(s), s = s{1}; end
            catch ME
                clear cleanup
                uialert(obj.App.Fig, ME.message, "Could not read that file");
                return
            end
            clear cleanup
            obj.App.Refs.(which) = s;
            switch which
                case "dark",  obj.App.Ctrl.darkFile.Value = string(f);
                case "si",    obj.App.Ctrl.siFile.Value = string(f);
            end
            % Into the project straight away (01 Raw Data/references), so
            % reopening it brings the reference back without asking again.
            obj.App.saveReferencesToProject(which);
            obj.App.say("Loaded %s reference: %s (%d points)", which, f, s.n);
        end

        function doScan(obj)
            obj.App.ensureBuilt();          % loading fills every stage's pickers
            folder = obj.App.Ctrl.folder.Value;
            if strlength(folder) == 0 || ~isfolder(folder)
                uialert(obj.App.Fig, "Pick a folder first.", "No folder");
                return
            end
            dlg = uiprogressdlg(obj.App.Fig, Title="Scanning", ...
                Message="Reading spectra...", Indeterminate="on");
            cleanup = onCleanup(@() close(dlg));
            try
                [S, rep] = raman.io.scanFolder(folder, ...
                    Pattern   = obj.App.Ctrl.pattern.Value, ...
                    Recursive = obj.App.Ctrl.recursive.Value, ...
                    Rules     = obj.App.Rules, ...
                    Regrid    = obj.App.Ctrl.regrid.Value, ...
                    Verbose   = false);
            catch ME
                clear cleanup
                uialert(obj.App.Fig, ME.message, "Scan failed");
                return
            end
            % A new folder makes everything the last one produced meaningless,
            % so the source list starts again from the data just read.
            obj.App.Sources.reset();
            obj.adoptRaw(S, rep, dlg);
            obj.App.Sources.select("raw.data");

            % Loaded, and on screen. Anything past here either asks the user
            % something or reports, so the dialog comes down first.
            clear cleanup

            nSkip = sum(rep.Status ~= "ok");
            note = "";
            if nSkip > 0
                note = sprintf(" · %d file(s) skipped, see the load report", nSkip);
            end
            obj.App.say("Loaded %d spectra from %s%s", obj.App.Raw.nSpectra, folder, note);
            obj.askConditions();
            % Saved straight away into the project (01 Raw Data/data, named by
            % temperature: 11K.txt, 12K.txt, ...). With no project yet there
            % is nowhere to save, which is said, not alerted.
            if ~obj.App.AutoSave, return, end
            if isempty(obj.App.Project)
                obj.App.hint("Loaded %d spectra, not saved yet: File > New " + ...
                    "project picks the folder they are kept in.", obj.App.Raw.nSpectra);
            else
                obj.App.saveRawToProject();
            end
        end

        function adoptRaw(obj, S, rep, dlg, opts)
            %ADOPTRAW  Make S the loaded data: sort it, fill the table, draw it.
            %
            %   Everything a Scan does once the files are read, and what
            %   opening a saved project does with the spectra it finds in
            %   01 Raw Data/data, so a project comes back on screen without
            %   being scanned again.
            arguments
                obj
                S
                rep = table()
                dlg = []
                opts.Folder (1,1) string = ""
            end
            say = @(m) setMsg(dlg, m);
            % Sorting, building the metadata table and drawing every spectrum
            % all take time on a large folder, and a window that goes quiet
            % the moment the dialog disappears looks hung. The dialog stays
            % up, and says which part of the load it is on.
            say(sprintf("Sorting %d spectra...", S.nSpectra));
            obj.App.Raw = S;
            obj.App.Working = S;

            numericVars = string.empty;
            for v = S.vars
                if isnumeric(S.meta.(v)) && any(isfinite(S.meta.(v)))
                    numericVars(end+1) = v; %#ok<AGROW>
                end
            end
            items = ["(none)", numericVars];
            obj.App.Ctrl.sortby.Items = cellstr(items);
            obj.refreshColourItems();
            if ismember("Temperature", numericVars)
                obj.App.Ctrl.sortby.Value = 'Temperature';
                obj.App.Ctrl.colorby.Value = 'Temperature';
                obj.App.Raw = obj.App.Raw.sortBy("Temperature");
                obj.App.Working = obj.App.Raw;
            end
            obj.App.Sources.register("raw.data", obj.App.Raw, Folder=opts.Folder);

            say("Building the metadata table...");
            % What every file shares (laser, exposure, sample) becomes the
            % measurement conditions; the table keeps what varies.
            obj.settleConstants();
            obj.LoadedOnce = true;
            obj.showMetaTable();
            if isempty(rep)
                % Read back from the project: one line per spectrum, so the
                % report still says what is loaded.
                n = obj.App.Raw.nSpectra;
                rep = table(obj.App.Raw.meta.Name(:), repmat("ok", n, 1), ...
                    VariableNames=["File" "Status"]);
            end
            obj.App.Ctrl.reportTable.Data = rep;
            obj.refreshReportButton();

            say(sprintf("Drawing %d spectra...", obj.App.Raw.nSpectra));
            obj.refreshDataPlot();
            obj.App.refreshFitSpectra();
            obj.App.updateFigureControls();
            obj.refreshConditionsButton();
            miss = obj.missingConditions();
            if ~isempty(miss)
                obj.App.say("Measurement conditions: %d to fill", numel(miss));
            end

            function setMsg(d, m)
                % The message only: a drawnow here made the whole window lay
                % itself out again at every step of the load.
                if ~isempty(d) && isvalid(d), d.Message = m; end
            end
        end

        function n = loadFromProject(obj, dlg)
            %LOADFROMPROJECT  Put a reopened project's spectra back on screen.
            %
            %   The raw data saved in 01 Raw Data/data is read straight back,
            %   with the metadata saved beside it, and the stage-1 folder box
            %   is set to where it originally came from, so nothing has to
            %   be scanned again. Returns how many spectra were loaded.
            n = 0;
            P = obj.App.Project;
            if isempty(P) || ~obj.App.Sources.has("raw.data"), return, end
            folder = obj.App.Sources.folderOf("raw.data");
            S = obj.App.Sources.get("raw.data");
            if isempty(S) || S.nSpectra == 0, return, end
            % The folder box names the project's own copy (01 Raw Data/data,
            % files named 11K.txt, 12K.txt, ...), which is what was just read
            % and what a Scan would read again; where the files first came
            % from is kept, and shown on hovering.
            obj.App.Ctrl.folder.Value = char(folder);
            obj.App.Ctrl.folder.Tooltip = "The project's copy of the raw data";
            try
                s = P.loadSettings("raw");
                if isstruct(s) && isfield(s, "Folder") && strlength(string(s.Folder)) > 0
                    obj.App.Ctrl.folder.Tooltip = ...
                        "The project's copy of the raw data. Originally read from " + ...
                        string(s.Folder);
                end
            catch
            end
            obj.App.Ctrl.pattern.Value = '*.txt';
            obj.LoadedOnce = true;          % read in an earlier session: the short table
            obj.adoptRaw(S, table(), dlg, Folder=folder);
            n = obj.App.Raw.nSpectra;
        end

        function showMetaTable(obj)
            %SHOWMETATABLE  Metadata with a leading, editable Include column.
            T = obj.App.Raw.meta;
            inc = true(height(T), 1);
            if ~isempty(obj.App.Ctrl.metaTable.Data) && ...
                    ismember("Include", string(obj.App.Ctrl.metaTable.Data.Properties.VariableNames)) && ...
                    height(obj.App.Ctrl.metaTable.Data) == height(T)
                inc = obj.App.Ctrl.metaTable.Data.Include;   % keep the user's choices
            end
            % Put the experiment variables next to the name and push Source to
            % the end: the full path is the least interesting column and would
            % otherwise shove Temperature off the visible width.
            v = string(T.Properties.VariableNames);
            tail = intersect("Source", v, "stable");
            head = intersect("Name", v, "stable");
            T = T(:, [head, setdiff(v, [head tail], "stable"), tail]);
            % Short form: the name and what changes from spectrum to spectrum
            % (the temperature, normally), what is the same for all of
            % them is in the measurement conditions.
            if ~obj.MetaAll
                keep = head;
                for c = setdiff(string(T.Properties.VariableNames), [head tail], "stable")
                    if obj.varies(T.(c)), keep(end+1) = c; end %#ok<AGROW>
                end
                sv = raman.app.ProjectIO.seriesVar(obj.App.Raw);
                if strlength(sv) > 0 && ~ismember(sv, keep), keep(end+1) = sv; end
                T = T(:, intersect(keep, string(T.Properties.VariableNames), "stable"));
            end

            T = addvars(T, inc, Before=1, NewVariableNames="Include");
            % Everything is editable except where the file came from, which is
            % a fact about the disk rather than about the measurement.
            editable = true(1, width(T));
            v = string(T.Properties.VariableNames);
            editable(v == "Source") = false;
            obj.App.Ctrl.metaTable.Data = T;
            obj.App.Ctrl.metaTable.ColumnEditable = editable;
            w = repmat({'auto'}, 1, width(T));
            w{1} = 55;
            % Short form: the name takes the room, each value a fixed width,
            % the temperature is never cut off in a narrow column.
            if ~obj.MetaAll && width(T) >= 3
                w = [{55}, {'1x'}, repmat({90}, 1, width(T) - 2)];
            end
            obj.App.Ctrl.metaTable.ColumnWidth = w;
        end

        function tf = varies(~, v)
            %VARIES  Does this metadata column differ between spectra?
            v = v(:);
            if isnumeric(v) || islogical(v)
                v = v(~isnan(double(v)));
            else
                v = string(v); v = v(~ismissing(v) & strlength(v) > 0);
            end
            tf = numel(unique(v)) > 1;
        end

        function settleConstants(obj)
            %SETTLECONSTANTS  At import: what is the same in every file name
            %   (laser line, exposure, sample) is a measurement condition,
            %   written once, not a column repeated on every row. A field
            %   already filled in is left as it is.
            M = obj.App.Raw.meta;
            if height(M) < 2, return, end
            map = struct('Laser', "Laser wavelength (nm)", 'Wavelength', "Laser wavelength (nm)", ...
                'Sample', "Sample", 'Exposure', "Acquisition time (s)", ...
                'Acquisition', "Acquisition time (s)", 'Accumulations', "Accumulations", ...
                'Accu', "Accumulations", 'Grating', "Grating (lines/mm)", ...
                'Power', "Laser power (mW)", 'Objective', "Objective");
            T = obj.App.IO.conditionsTable();
            changed = false;
            for c = string(M.Properties.VariableNames)
                if ~isfield(map, c) || obj.varies(M.(c)), continue, end
                v = string(M.(c)(1));
                if ismissing(v) || strlength(v) == 0, continue, end
                k = find(T.Field == map.(c), 1);
                if isempty(k) || strlength(strtrim(T.Value(k))) > 0, continue, end
                T.Value(k) = v; changed = true;
            end
            if ~changed, return, end
            obj.App.Conditions = T(strlength(T.Value) > 0, ["Field" "Value"]);
            obj.refreshConditionsButton();
            if ~isempty(obj.App.Project)
                try, obj.App.IO.saveConditionsToProject(); catch, end
            end
        end

        function toggleColumns(obj)
            %TOGGLECOLUMNS  Every column, or just the name and the series
            %   variable. The choice is kept for later loads.
            obj.MetaAll = ~obj.MetaAll; obj.MetaChosen = true;
            if isempty(obj.App.Raw), return, end
            obj.showMetaTable();
            if obj.MetaAll, obj.App.say("Metadata: every column.");
            else, obj.App.say("Metadata: name and series variable."); end
        end

        function onMetaEdit(obj, src, ev)
            %ONMETAEDIT  A metadata cell was typed into.
            %
            %   The rules read filenames, and filenames lie: a temperature
            %   written 11_6K in one file and 11.6K in the next, a stray token
            %   that looks like a wavelength. Rather than making the user go
            %   back and write a better regular expression for one bad file,
            %   the parsed value is editable and this writes it into the set.
            if isempty(obj.App.Raw) || isempty(ev.Indices), return, end
            row = ev.Indices(1); col = ev.Indices(2);
            names = string(src.Data.Properties.VariableNames);
            if col < 1 || col > numel(names), return, end
            var = names(col);
            if var == "Include"
                % Not metadata, but it decides what the plot draws when Show
                % is set to the ticked rows, so the plot follows the tick.
                if string(obj.App.Ctrl.showWhich.Value) == "ticked only"
                    obj.refreshDataPlot();
                end
                return
            end
            if row < 1 || row > obj.App.Raw.nSpectra, return, end

            % A numeric column takes a number. Typing text into one is a
            % mistake to be shown, not something to be stored as a silent NaN
            % that later reads as "this spectrum has no temperature".
            val = ev.NewData;
            if isnumeric(obj.App.Raw.meta.(var)) && ~isnumeric(val)
                txt = strtrim(string(val));
                val = str2double(txt);
                if isnan(val) && ~strcmpi(txt, "nan")
                    obj.revertCell(src, var, row, ev.PreviousData);
                    uialert(obj.App.Fig, sprintf( ...
                        "%s is a number, and '%s' is not one.", var, txt), ...
                        "Could not set it");
                    return
                end
            end
            try
                obj.App.Raw.meta.(var)(row) = val;
            catch ME
                obj.revertCell(src, var, row, ev.PreviousData);
                uialert(obj.App.Fig, sprintf("%s does not take that value: %s", ...
                    var, ME.message), "Could not set it");
                return
            end

            % The raw set is a source in its own right, and stages 2 and 3 read
            % it from there, so the registry has to see the change too.
            obj.App.Sources.register("raw.data", obj.App.Raw);
            if var == "Temperature" || var == string(obj.App.Ctrl.colorby.Value)
                obj.refreshDataPlot();
            end
            shown = string(obj.App.Raw.meta.(var)(row));
            if ismissing(shown), shown = "(blank)"; end
            obj.App.say("%s of spectrum %d is now %s. Anything already " + ...
                "corrected or fitted was made with the old value; run it " + ...
                "again to use this one.", var, row, shown);
        end

        function revertCell(~, src, var, row, previous)
            %REVERTCELL  Put a rejected edit back, so the table and the data
            %   never disagree about what a spectrum says.
            try
                src.Data.(var)(row) = previous;
            catch
                % a table that has moved on since the edit keeps what it has
            end
        end

        function showConditions(obj, opts)
            %SHOWCONDITIONS  The master file: what was the same for every spectrum.
            %
            %   Laser, grating, objective, acquisition, cryostat. None of it is
            %   in the data and none of it varies between spectra, so it is
            %   recorded once, at the root of the project. The report's
            %   Experimental section is written from it: the fields marked
            %   "needed for the report" must be filled before a draft is
            %   written. Required=true refuses to save until they are; OnSaved
            %   runs after a save.
            arguments
                obj
                opts.Required (1,1) logical = false
                opts.OnSaved = []
                opts.Intro (1,1) logical = false
            end
            T = obj.App.IO.conditionsTable();
            need = ismember(T.Field, raman.app.ProjectIO.REPORT_FIELDS);
            T.Report = repmat("", height(T), 1);
            T.Report(need) = "needed for the report";
            % The ones the report needs first.
            T = [T(need, :); T(~need, :)];
            f = obj.App.own(raman.app.ui.window(Name="Measurement conditions", Position=[260 160 640 600]));
            g = uigridlayout(f, [3 1]);
            g.RowHeight = {'fit', '1x', 34};
            % Only a required fill says anything: what is missing.
            msg = "";
            if opts.Required
                msg = "Fill every field marked 'needed for the report' ('none' where it does not apply).";
            end
            l = uilabel(g, Text=msg, WordWrap="on", FontColor=[0.35 0.38 0.45]);
            if ~opts.Required, raman.app.ui.Theme.quiet(l); end
            tbl = uitable(g, Data=T, ColumnEditable=[false true false], RowName={});
            tbl.ColumnName = {'Field', 'Value', ''};
            tbl.ColumnWidth = {200, '1x', 150};
            obj.markConditions(tbl);
            tbl.CellEditCallback = @(src,~) obj.markConditions(src);
            b = uigridlayout(g, [1 3], Padding=[0 0 0 0], ColumnSpacing=6);
            uibutton(b, Text="Save", FontWeight="bold", ...
                ButtonPushedFcn=@(~,~) obj.applyConditions(tbl.Data, f, opts.Required, opts.OnSaved));
            uibutton(b, Text="Add a field", ...
                Tooltip="Appends a blank line: type the name of anything the " + ...
                        "list does not already have", ...
                ButtonPushedFcn=@(~,~) obj.addConditionField(tbl));
            uibutton(b, Text="Cancel", ButtonPushedFcn=@(~,~) close(f));
        end

        function markConditions(~, tbl)
            %MARKCONDITIONS  Colour what the report still needs.
            removeStyle(tbl);
            T = tbl.Data;
            miss = find(T.Report ~= "" & strlength(strtrim(T.Value)) == 0);
            if ~isempty(miss)
                addStyle(tbl, uistyle(BackgroundColor=[1 0.93 0.82]), "row", miss);
            end
        end

        function addConditionField(~, tbl)
            %ADDCONDITIONFIELD  One more line in the master file, to type into.
            tbl.ColumnEditable = [true true false];
            tbl.Data = [tbl.Data; {"", "", ""}];
        end

        function applyConditions(obj, T, f, required, onSaved)
            if nargin < 4, required = false; end
            if nargin < 5, onSaved = []; end
            T = T(strlength(strtrim(string(T.Field))) > 0, :);
            if ismember("Report", string(T.Properties.VariableNames))
                miss = T.Field(T.Report ~= "" & strlength(strtrim(T.Value)) == 0);
                if required && ~isempty(miss)
                    uialert(f, "Still needed for the report:" + newline + ...
                        strjoin("  " + miss, newline), "Not complete");
                    return
                end
                T = T(:, ["Field" "Value"]);
            end
            obj.App.Conditions = T;
            close(f);
            obj.refreshConditionsButton();
            obj.refreshDataPlot();          % the title is the sample's name
            obj.App.Stages.fit.syncResolution();
            if isempty(obj.App.Project)
                obj.App.say("Conditions noted. They are written into the " + ...
                    "project as soon as there is one.");
            else
                obj.App.IO.saveConditionsToProject();
                obj.App.wrote(obj.App.Project.Root, "Measurement conditions saved (%d field(s)).", ...
                    nnz(strlength(T.Value) > 0));
            end
            if ~isempty(onSaved), onSaved(); end
        end

        function askConditions(obj)
            %ASKCONDITIONS  After a folder is loaded, ask what was measured,
            %   when a person is at the window and something is still blank.
            if ~obj.App.Interactive || isempty(obj.missingConditions()), return, end
            obj.showConditions(Intro=true);
        end

        function miss = missingConditions(obj)
            %MISSINGCONDITIONS  The fields the report needs that are empty.
            T = obj.App.IO.conditionsTable();
            need = raman.app.ProjectIO.REPORT_FIELDS;
            have = T.Field(strlength(strtrim(T.Value)) > 0);
            miss = setdiff(need, have, "stable");
        end

        function refreshConditionsButton(obj)
            %REFRESHCONDITIONSBUTTON  Say on the button whether they are done.
            if ~isfield(obj.App.Ctrl, "condBtn") || ~isgraphics(obj.App.Ctrl.condBtn), return, end
            n = numel(obj.missingConditions());
            b = obj.App.Ctrl.condBtn;
            if n == 0
                b.Text = "Conditions";
                b.FontColor = [0.1 0.1 0.1];
            else
                b.Text = sprintf("Conditions · %d", n);
                b.FontColor = [0.75 0.35 0];
            end
            b.Tooltip = "Measurement conditions: laser, grating, filter, acquisition" + ...
                ifelse(n > 0, sprintf(" (%d to fill)", n), "");
        end

        function tickAll(obj, tf)
            %TICKALL  Include, or exclude, every spectrum at once.
            arguments
                obj
                tf (1,1) logical
            end
            t = obj.App.Ctrl.metaTable;
            D = t.Data;
            if isempty(D) || ~ismember("Include", string(D.Properties.VariableNames))
                return
            end
            D.Include(:) = tf;
            t.Data = D;
            obj.refreshDataPlot();
            if tf
                obj.App.say("All %d spectra ticked.", height(D));
            else
                obj.App.say("All spectra unticked · tick the ones you " + ...
                    "want on the plot.");
            end
        end

        function k = includedIndices(obj)
            %INCLUDEDINDICES  Rows the user has left ticked.
            D = obj.App.Ctrl.metaTable.Data;
            if isempty(D) || ~ismember("Include", string(D.Properties.VariableNames))
                k = 1:obj.App.Raw.nSpectra;
            else
                k = find(D.Include(:)');
            end
        end

        function refreshDataPlot(obj)
            ax = obj.App.Ax.data;
            cla(ax);
            % Limits follow the data: a range picked on the plot pins them
            % while it is dragged, and normalised spectra (0 to 1) would
            % otherwise be drawn far outside the old counts axis.
            ax.XLimMode = "auto"; ax.YLimMode = "auto";
            obj.updateNormControls();     % a restored session sets it silently
            if isempty(obj.App.Raw) || obj.App.Raw.nSpectra == 0
                title(ax, "No data loaded"); return
            end
            cb = string(obj.App.Ctrl.colorby.Value);
            if cb == "(none)", cb = ""; end
            norm = string(obj.App.Ctrl.normalize.Value);
            S = obj.App.Raw;

            % Draw everything, or only what is still ticked. Narrowing the
            % plot is a display choice: Raw is left whole, so nothing
            % downstream sees a smaller set because of what is on screen.
            shown = 1:S.nSpectra;
            if string(obj.App.Ctrl.showWhich.Value) == "ticked only"
                shown = obj.includedIndices();
                if isempty(shown)
                    cla(ax);
                    title(ax, "Nothing ticked");
                    return
                end
            end

            % Background level with no range yet: the spectra are drawn as
            % measured, so there is something to drag a range across.
            waiting = norm == "region" && isempty(obj.App.IO.backgroundRegion());
            if norm ~= "none" && ~waiting
                try
                    S = obj.App.normalizedSet(S, norm);
                catch ME
                    obj.App.say("Could not normalise: %s", ME.message);
                    waiting = true;
                end
            end
            if norm ~= "none" && ~waiting
                % Normalised raw data is a thing you may want to fit, so it is
                % offered as a source as soon as it exists on screen.
                obj.App.Sources.register("raw.norm", S, ...
                    Note="normalised: " + norm);
            else
                obj.App.Sources.forget("raw.norm");
            end
            V = S;
            if numel(shown) < S.nSpectra, V = S.subset(shown); end
            h = V.plotAll(Axes=ax, ColorBy=cb, Offset=obj.App.Ctrl.offset.Value);
            % The lines let a press through to the axes, where Pick hears it.
            set(h(isgraphics(h)), HitTest="off");
            obj.drawBackgroundRange(ax, norm);
            obj.noteColours(V, cb);

            nm = obj.App.sampleName();
            ttl = string(nm);
            if numel(shown) < obj.App.Raw.nSpectra
                ttl = ttl + sprintf("  ·  %d of %d shown", numel(shown), obj.App.Raw.nSpectra);
            end
            if waiting
                ttl = ttl + "  ·  choose a background range";
            end
            title(ax, ttl, Interpreter="none");
        end

        function drawBackgroundRange(obj, ax, norm)
            %DRAWBACKGROUNDRANGE  The background range, shaded on the plot,
            %   while background level is the normalisation in use.
            if norm ~= "region", return, end
            r = obj.App.IO.backgroundRegion();
            if isempty(r), return, end
            try
                h = xregion(ax, r(1), r(2), FaceColor=[0.20 0.45 0.80], ...
                    FaceAlpha=0.10, DisplayName="background range");
                h.HitTest = "off";
            catch
                % an older MATLAB without xregion: the range is in the boxes
            end
        end

        function noteColours(obj, V, cb)
            %NOTECOLOURS  Say so when the colour cannot tell spectra apart.
            if strlength(cb) == 0 || ~ismember(cb, V.vars), return, end
            v = V.meta.(cb);
            if ~isnumeric(v), return, end
            v = v(isfinite(v));
            if isempty(v)
                obj.App.hint("No spectrum has a value for %s, so they are all grey. " + ...
                    "Type the values into the table.", cb);
            elseif min(v) == max(v)
                obj.App.hint("Every spectrum has %s = %g, so they share one colour.", ...
                    cb, v(1));
            end
        end

        function onDataAxesClick(obj, ev)
            %ONDATAAXESCLICK  With Pick down, a press starts the range drag.
            if obj.App.rangePickArmed("bg")
                obj.App.beginRangePick("bg", ev);
            end
        end

        function s = dataSpan(obj)
            %DATASPAN  [lowest highest] Raman shift of the loaded spectra.
            s = [NaN NaN];
            S = obj.App.Raw;
            if isempty(S) || S.nSpectra == 0, return, end
            if S.isShared
                s = [min(S.x) max(S.x)];
            else
                lo = cellfun(@(q) min(q.x), S.ragged);
                hi = cellfun(@(q) max(q.x), S.ragged);
                s = [min(lo) max(hi)];
            end
        end

        % -----------------------------------------------------------------
        %  Colour by
        % -----------------------------------------------------------------

        function refreshColourItems(obj)
            %REFRESHCOLOURITEMS  What the spectra can be coloured by.
            %
            %   First every numeric variable they have; then the measured
            %   variables they do not have yet: pressure, magnetic and
            %   electric field, and one of your own. Choosing one of those
            %   asks for its value for each spectrum, then colours by it.
            d = obj.App.Ctrl.colorby;
            old = string(d.Value);
            items = "(none)"; data = "(none)";
            have = string.empty(1,0);
            S = obj.App.Raw;
            if ~isempty(S) && ~isempty(S.meta)
                for v = S.vars
                    if isnumeric(S.meta.(v)) && any(isfinite(S.meta.(v)))
                        have(end+1) = v; %#ok<AGROW>
                    end
                end
            end
            for v = have
                items(end+1) = raman.util.Variables.label(v, obj.App.CustomVars); %#ok<AGROW>
                data(end+1) = v; %#ok<AGROW>
            end
            K = raman.util.Variables.known();
            for k = 1:numel(K)
                if ismember(string(K(k).Var), have), continue, end
                items(end+1) = K(k).Label + " (" + K(k).Unit + "): add values..."; %#ok<AGROW>
                data(end+1) = "add:" + K(k).Var; %#ok<AGROW>
            end
            items(end+1) = "Your own variable..."; data(end+1) = "add:";
            d.Items = cellstr(items); d.ItemsData = cellstr(data);
            if ismember(old, have), d.Value = char(old); else, d.Value = '(none)'; end
        end

        function onColourBy(obj, ev)
            %ONCOLOURBY  Colour by a variable, asking for its values first
            %   when the spectra do not have it yet.
            v = string(ev.Value);
            if ~startsWith(v, "add:")
                obj.refreshDataPlot();
                return
            end
            % Back to what it was until the values are in.
            obj.App.Ctrl.colorby.Value = ev.PreviousValue;
            if isempty(obj.App.Raw)
                uialert(obj.App.Fig, "Load some spectra first.", "No spectra");
                return
            end
            obj.App.defineVariable(extractAfter(v, "add:"), ...
                @(var) obj.colourByNew(var));
        end

        function colourByNew(obj, var)
            %COLOURBYNEW  A variable has just been given its values: show it
            %   in the table and colour by it.
            obj.App.Sources.register("raw.data", obj.App.Raw);
            obj.showMetaTable();
            obj.refreshColourItems();
            if any(strcmp(obj.App.Ctrl.colorby.ItemsData, var))
                obj.App.Ctrl.colorby.Value = char(var);
            end
            obj.refreshDataPlot();
        end

        function onSelectSpectrum(obj, ev)
            if isempty(obj.App.Raw) || isempty(ev.Selection), return, end
            k = ev.Selection(1);
            if k < 1 || k > obj.App.Raw.nSpectra, return, end
            s = obj.App.Raw.get(k);
            obj.App.say("%s · %d points, %.4g to %.4g %s", ...
                s.name, s.n, s.xRange(1), s.xRange(2), s.xUnit);
            obj.App.plotBeforeAfter(k);
        end

        function showRules(obj)
            %SHOWRULES  Edit, add and test the rules that read the filenames.
            %
            %   Every lab names its files differently, so the rules are data
            %   rather than code. This is where you write your own: a variable
            %   name and a regular expression with one capturing group, tested
            %   against the files actually in the folder before you commit to
            %   a rescan.
            th = raman.app.ui.Theme.colors();
            muted = [0.38 0.41 0.48]; head = [0.20 0.28 0.42];
            f = obj.App.own(raman.app.ui.window(Name="Metadata rules", ...
                Position=RamanApp.fitToScreen([1080 760]), Color=th.Workspace));
            movegui(f, "center");
            % Three cards (add a variable, the rules, what they read) and
            % the one decision at the foot. The gaps between cards drag.
            g = uigridlayout(f, [4 1], RowSpacing=8, Padding=[10 10 10 10], ...
                BackgroundColor=th.Workspace);
            g.RowHeight = {150, '1.4x', '1x', 34};

            % ---- add a variable: the easy way ----------------------------
            files = obj.folderFiles();
            addCard = raman.app.ui.Card(g, "Add a variable", App=obj.App, Undock=false, Fold="rows");
            q = uigridlayout(addCard.Body, [3 8], RowSpacing=6, ColumnSpacing=8, ...
                Padding=[10 8 10 8], BackgroundColor=[1 1 1]);
            q.RowHeight = {26, 26, 'fit'};
            q.ColumnWidth = {70, 190, 50, 110, 40, 70, '1x', 110};
            K = raman.util.Variables.known();
            uilabel(q, Text="Measured");
            qv = uidropdown(q, ...
                Items=cellstr([arrayfun(@(d) d.Label + " (" + d.Unit + ")", K), ...
                    "Your own..."]), ...
                ItemsData=cellstr([string({K.Var}), "custom"]));
            uilabel(q, Text="name");
            qn = uieditfield(q, Value="", Placeholder="e.g. Angle");
            uilabel(q, Text="unit");
            qu = uieditfield(q, Value="", Placeholder="deg");
            l = uilabel(q, Text=""); l.Layout.Column = 7;
            qadd = uibutton(q, Text="Add this rule", FontWeight="bold", ...
                BackgroundColor=th.Accent, FontColor=[1 1 1]);
            uilabel(q, Text="Number");
            qw = uidropdown(q, Items={'comes before the text', 'comes after the text'}, ...
                ItemsData={'before', 'after'});
            qt = uieditfield(q, Value="K", Placeholder="K, GPa, T, kV/cm, %, x=");
            qt.Layout.Column = [3 4];
            qr = uilabel(q, Text="", FontName="Consolas", FontColor=muted);
            qr.Layout.Column = [5 8];
            qe = uilabel(q, Text="", WordWrap="on", FontColor=head);
            qe.Layout.Column = [1 8];

            % ---- every rule in force ------------------------------------
            rulesCard = raman.app.ui.Card(g, "Rules", App=obj.App, Fold="rows");
            rg = uigridlayout(rulesCard.Body, [1 1], Padding=[0 0 0 0]);
            tbl = raman.app.ui.HtmlTable(rg, App=obj.App, Title="", Card=rulesCard, ...
                Data=obj.rulesDisplay(obj.rulesTable()), ...
                ColumnName={'On', 'Measures', 'Variable', 'Read from', 'Type', ...
                    'Pattern (one ( ) group = the number kept)'}, ...
                ColumnEditable=[true false true true true true], ...
                ColumnFormat={[], [], [], {'name', 'path', 'header'}, {'double', 'string'}, []}, ...
                ColumnWidth={52, 'auto', 'auto', 'auto', 'auto', '1x'}, Mono=6, PopOut=false, ...
                Tooltip="Read from:  name = the file name,  path = the folders " + ...
                        "above it,  header = the first lines inside the file");
            rulesCard.addTool("", @() obj.addRuleRow(tbl), Icon="plus", ...
                Tooltip="Add a blank rule");
            rulesCard.addTool("", @() obj.removeRuleRow(tbl), Icon="delete", ...
                Tooltip="Remove selected" + newline + "The rule whose row is selected");
            rulesCard.addTool("", @() obj.loadRules(tbl), Icon="import", ...
                Tooltip="Load..." + newline + "A rule set saved earlier");
            rulesCard.addTool("", @() obj.saveRules(obj.rulesOf(tbl.Data)), Icon="save", ...
                Tooltip="Save as..." + newline + "This rule set, to use again");
            rulesCard.addTool("Test", @() obj.testRules(obj.rulesOf(tbl.Data), preview), ...
                Icon="run", Tooltip="What these rules read from the files in the folder");

            % ---- what the rules read ------------------------------------
            prevCard = raman.app.ui.Card(g, "What the rules read from your files", ...
                App=obj.App, Fold="rows");
            pg = uigridlayout(prevCard.Body, [1 1], Padding=[0 0 0 0]);
            preview = raman.app.ui.HtmlTable(pg, App=obj.App, Data=table(), Card=prevCard, ...
                Empty="Press Test to see what the rules read");
            raman.app.ui.Splitter.attach(g, "rows");

            b = uigridlayout(g, [1 3], Padding=[0 0 0 0], ColumnSpacing=8, ...
                BackgroundColor=th.Workspace);
            b.ColumnWidth = {'1x', 100, 170};
            uilabel(b, Text="");
            uibutton(b, Text="Close", ButtonPushedFcn=@(~,~) close(f));
            uibutton(b, Text="Apply and rescan", FontWeight="bold", ...
                BackgroundColor=th.Accent, FontColor=[1 1 1], ...
                ButtonPushedFcn=@(~,~) obj.applyRules(obj.rulesOf(tbl.Data), f));

            qv.ValueChangedFcn = @(~,~) quick();
            qw.ValueChangedFcn = @(~,~) quick();
            qt.ValueChangedFcn = @(~,~) quick();
            qt.ValueChangingFcn = @(~,ev) quick(ev.Value);
            qadd.ButtonPushedFcn = @(~,~) addQuick();
            tbl.CellEditCallback = @(~,~) obj.testRules(obj.rulesOf(tbl.Data), preview);
            quick();
            obj.testRules(obj.rulesOf(tbl.Data), preview);

            function quick(typing)
                % The rule the boxes describe, and what it reads from the
                % first file, before anything is added.
                v = string(qv.Value);
                own = v == "custom";
                qn.Enable = matlab.lang.OnOffSwitchState(own);
                qu.Enable = matlab.lang.OnOffSwitchState(own);
                if nargin == 0
                    if ~own
                        d = K(string({K.Var}) == v);
                        qn.Value = d.Label; qu.Value = d.Unit;
                    end
                    txt = string(qt.Value);
                else
                    txt = string(typing);
                end
                if strlength(strtrim(txt)) == 0
                    qr.Text = ""; qe.Text = "Type the text that sits next to the number.";
                    return
                end
                pat = raman.util.Variables.pattern(txt, string(qw.Value));
                qr.Text = "pattern  " + pat;
                if isempty(files)
                    qe.Text = "Choose a folder in stage 1 to see what this reads.";
                    return
                end
                [~, nm] = fileparts(files);
                vals = raman.util.Variables.parse(nm, pat);
                n = nnz(isfinite(vals));
                k = find(isfinite(vals), 1);
                if isempty(k)
                    qe.Text = sprintf("Reads nothing from %s (or any of the %d files).", ...
                        nm(1), numel(nm));
                else
                    qe.Text = sprintf("%s   →   %g          (%d of %d files have a value)", ...
                        nm(k), vals(k), n, numel(nm));
                end
            end

            function addQuick()
                v = string(qv.Value);
                if v == "custom"
                    lab = strtrim(string(qn.Value));
                    if strlength(lab) == 0
                        uialert(f, "Give the variable a name.", "No name"); return
                    end
                    v = string(matlab.lang.makeValidName(lab));
                    if isempty(raman.util.Variables.find(v))
                        C = obj.App.CustomVars;
                        if ~isempty(C), C = C(string({C.Var}) ~= v); end
                        C(end+1) = struct('Var', v, 'Label', lab, 'Unit', string(qu.Value));
                        obj.App.CustomVars = C;
                        if ~isempty(obj.App.Project), obj.App.IO.saveVariables(); end
                    end
                end
                if strlength(strtrim(string(qt.Value))) == 0, return, end
                pat = raman.util.Variables.pattern(string(qt.Value), string(qw.Value));
                T = obj.rulesOf(tbl.Data);
                % First match wins, so a new rule for a variable that already
                % has some goes above them.
                at = find(T.Var == v, 1);
                if isempty(at), at = height(T) + 1; end
                row = table(v, "name", "double", true, pat, ...
                    VariableNames=["Var" "Source" "Type" "Enabled" "Pattern"]);
                T = [T(1:at-1, :); row; T(at:end, :)];
                tbl.Data = obj.rulesDisplay(T);
                tbl.Selection = at;
                scroll(tbl, "row", at);
                obj.testRules(T, preview);
            end
        end

        function files = folderFiles(obj)
            %FOLDERFILES  The files stage 1 would read, for the live example.
            files = string.empty(0,1);
            folder = string(obj.App.Ctrl.folder.Value);
            if strlength(folder) == 0 || ~isfolder(folder), return, end
            L = dir(fullfile(folder, string(obj.App.Ctrl.pattern.Value)));
            L = L(~[L.isdir]);
            files = string(fullfile({L.folder}, {L.name}))';
        end

        function D = rulesDisplay(obj, T)
            %RULESDISPLAY  The rules as the window shows them: on/off first,
            %   then what each one measures in words.
            what = arrayfun(@(v) raman.util.Variables.label(v, obj.App.CustomVars), ...
                string(T.Var));
            if isempty(what), what = string.empty(0,1); end
            D = table(logical(T.Enabled), what(:), string(T.Var), string(T.Source), ...
                string(T.Type), string(T.Pattern), ...
                VariableNames=["On" "Measures" "Var" "Source" "Type" "Pattern"]);
        end

        function T = rulesOf(~, D)
            %RULESOF  Back from the window's table to the rule table.
            T = table(string(D.Var), string(D.Source), string(D.Type), ...
                logical(D.On), string(D.Pattern), ...
                VariableNames=["Var" "Source" "Type" "Enabled" "Pattern"]);
        end

        function T = rulesTable(obj)
            %RULESTABLE  The rule set as the editor shows it.
            r = obj.App.Rules.rules;
            if isempty(r)
                T = table(string.empty(0,1), string.empty(0,1), string.empty(0,1), ...
                    false(0,1), string.empty(0,1), ...
                    VariableNames=["Var" "Source" "Type" "Enabled" "Pattern"]);
                return
            end
            T = table(string({r.Var})', string({r.Source})', string({r.Type})', ...
                logical([r.Enabled])', string({r.Pattern})', ...
                VariableNames=["Var" "Source" "Type" "Enabled" "Pattern"]);
        end

        function addRuleRow(~, tbl)
            T = tbl.Data;
            T = [T; {true, "MyVariable", "MyVariable", "name", "double", ...
                "(\d+(?:\.\d+)?)\s*unit"}];
            tbl.Data = T;
            tbl.Selection = height(T);
        end

        function removeRuleRow(obj, tbl)
            sel = tbl.Selection;
            if isempty(sel)
                uialert(obj.App.Fig, "Select the row to remove first.", ...
                    "Nothing selected");
                return
            end
            T = tbl.Data;
            T(sel(1), :) = [];
            tbl.Data = T;
        end

        function R = rulesFrom(obj, T)
            %RULESFROM  Build a rule set from the editor's table.
            %   A transform that came with a rule is kept as long as the rule
            %   still says the same thing; editing the pattern drops it, since
            %   a conversion written for one expression cannot be assumed to
            %   suit another.
            R = raman.io.MetaRules.minimal();
            old = obj.App.Rules.rules;
            for k = 1:height(T)
                var = strtrim(string(T.Var(k)));
                pat = string(T.Pattern(k));
                if strlength(var) == 0 || strlength(pat) == 0, continue, end
                tf = [];
                for j = 1:numel(old)
                    if string(old(j).Var) == var && string(old(j).Pattern) == pat
                        tf = old(j).Transform; break
                    end
                end
                R = R.add(var, pat, ...
                    Source = string(T.Source(k)), ...
                    Type = string(T.Type(k)), ...
                    Enabled = logical(T.Enabled(k)), ...
                    Transform = tf);
            end
        end

        function testRules(obj, T, preview)
            %TESTRULES  What this rule set makes of the files in the folder.
            folder = string(obj.App.Ctrl.folder.Value);
            if strlength(folder) == 0 || ~isfolder(folder)
                preview.Data = table("Choose a folder in stage 1 first.", ...
                    VariableNames="Test");
                return
            end
            try
                R = obj.rulesFrom(T);
            catch ME
                preview.Data = table(string(ME.message), VariableNames="Problem");
                return
            end
            try
                P = R.preview(folder, ...
                    Pattern = string(obj.App.Ctrl.pattern.Value), ...
                    Recursive = logical(obj.App.Ctrl.recursive.Value));
            catch ME
                preview.Data = table(string(ME.message), VariableNames="Problem");
                return
            end
            if height(P) > 40, P = P(1:40, :); end
            preview.Data = P;
        end

        function loadRules(obj, tbl)
            [file, path] = uigetfile({'*.json', 'Rule sets'}, "Open a rule set");
            figure(obj.App.Fig);
            if isequal(file, 0), return, end
            try
                R = raman.io.MetaRules.load(string(fullfile(path, file)));
            catch ME
                uialert(obj.App.Fig, ME.message, "Could not read that file");
                return
            end
            obj.App.Rules = R;
            tbl.Data = obj.rulesDisplay(obj.rulesTable());
            obj.App.say("Loaded %d rule(s) from %s.", numel(R.rules), file);
        end

        function saveRules(obj, T)
            [file, path] = uiputfile({'*.json', 'Rule sets'}, "Save the rules as", ...
                "metadata rules.json");
            figure(obj.App.Fig);
            if isequal(file, 0), return, end
            try
                R = obj.rulesFrom(T);
                R.save(string(fullfile(path, file)));
            catch ME
                uialert(obj.App.Fig, ME.message, "Could not save the rules");
                return
            end
            obj.App.wrote(string(path), "Rules saved as %s.", file);
        end

        function applyRules(obj, T, f, opts)
            %APPLYRULES  Put the edited rules in force, and offer a rescan.
            %   Rescan is "ask" from the button; a script says what it wants
            %   rather than stopping at a dialog.
            arguments
                obj
                T table
                f = []
                opts.Rescan (1,1) string = "ask"
            end
            try
                R = obj.rulesFrom(T);
            catch ME
                uialert(obj.App.Fig, ME.message, "That rule cannot be used");
                return
            end
            obj.App.Rules = R;
            if ~isempty(f) && isgraphics(f), close(f); end
            obj.App.say("%d rule(s) in force.", numel(R.rules));
            if isempty(obj.App.Raw) || opts.Rescan == "false", return, end
            if opts.Rescan == "ask"
                choice = uiconfirm(obj.App.Fig, ...
                    "Rules only take effect when the files are read again. " + ...
                    "Rescan the folder now?", "Rescan", ...
                    Options=["Rescan now", "Later"], DefaultOption=1, Icon="question");
                if choice ~= "Rescan now", return, end
            end
            obj.doScan();
        end

        % =================================================================
        %  Stage 3 : Fit, actions
        % =================================================================
    end
end

function v = ifelse(c, a, b)
if c, v = a; else, v = b; end
end
