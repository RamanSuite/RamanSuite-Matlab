classdef RamanApp < handle
%RAMANAPP  The RamanSuite application window.
%
%   Launch with:
%       >> RamanSuite           % sets the path, then opens the window
%   or, with the path already set:
%       >> startup
%       >> RamanApp
%
%   A pipeline rail on the left selects a stage; each stage puts its controls
%   on the left of the workspace and a live plot on the right.
%
%   STRUCTURE.  This class is the application object: it owns the window, the
%   rail, the status line, and the data every stage works on. It owns almost
%   no behaviour. Each stage of the pipeline is a class of its own under
%   raman.app, and the pieces of direct manipulation that more than one stage
%   wants are classes again under raman.app.ui:
%
%       raman.app.Stage             what every stage has in common
%       raman.app.DataStage         1  find and read the files
%       raman.app.CorrectStage      2  the correction pipeline
%       raman.app.FitStage          3  build a model and fit it
%       raman.app.PeaksStage        4  follow peaks across the series
%       raman.app.PhysicsStage      5  temperature dependence
%       raman.app.FiguresStage      6  the figure recipes
%       raman.app.ProjectIO            where output is written
%       raman.app.Sources              which stage's data a fit runs on
%       raman.app.ui.ParamGrid         peaks and backgrounds, side by side
%       raman.app.ui.BoundHandles      bounds you can drag on the plot
%       raman.app.ui.RangePicker       a lo/hi pair picked by dragging
%       raman.app.ui.PeakDrag          pick a peak up and move it
%
%   The methods at the bottom of this file are a facade over those modules.
%   They exist so that everything the window, the tests and your own scripts
%   already call still lands in one obvious place:
%
%       app = RamanApp;
%       app.Ctrl.folder.Value = "D:\data";
%       app.doScan();           % -> app.Stages.data.doScan()
%       app.doFit();            % -> app.Stages.fit.doFit()
%
%   The app stays a thin shell over the raman.* library: every button calls
%   the same function you would call from the command line, and the result is
%   always a raman.SpectrumSet you can pull back out:
%
%       S = app.Working;          % whatever the pipeline has produced
%
%   Stages 1 and 2 each leave their output behind under its own name, and the
%   Fit stage picks which of them to work on, the Bose-corrected one by
%   default, since intensities compared between temperatures need the thermal
%   population divided out first:
%
%       app.Sources.labels()                     % what is on offer
%       app.Sources.select("corrected.norm");    % fit the normalised data
%
%   Written programmatically rather than as a .mlapp so it diffs, merges and
%   version-controls like ordinary source.
%
%   See also raman.app.Stage, raman.io.scanFolder, raman.correct, raman.model

    properties
        Fig                     matlab.ui.Figure
        Raw                     % raman.SpectrumSet as loaded
        Working                 % raman.SpectrumSet after corrections
        Refs = struct('dark', [], 'white', [], 'whiteDark', [], 'si', [])
        Rules                   % raman.io.MetaRules
        Response                % raman.Spectrum, the instrument response
        Model                   % raman.fit.Model, the model being built
        ModelBefore             % the model as it was before the last fit
        % Ctrl+Z / Ctrl+Y: earlier and undone models. Changes made within a
        % moment of each other (one action that sets the model twice) are
        % one step.
        Recovery = []           % raman.app.Recovery: the crash backup
        LastPaint = uint64(0)   % when the status line was last painted (paintSoon)
        UndoStack = {}
        RedoStack = {}
        Restoring (1,1) logical = false
        LastPush = uint64(0)
        FitResult               % raman.fit.Result, the last single fit
        Fits                    % raman.fit.Series, the last batch fit
        Tracks                  % raman.peaks.Tracks, peaks across the series
        % What each spectrum was measured at, beyond what its file name gave:
        % a Name column and one column per variable (see raman.util.Variables),
        % and the definitions of any variable you named yourself.
        VarValues table = table()
        CustomVars struct = struct('Var', {}, 'Label', {}, 'Unit', {})
        FinalFits               % raman.fit.Series, the fits accepted with Final fit
        Physics                 % raman.fit.Result, the last physics fit
        PhysicsSource struct = struct()   % what that fit was run on
        PhysicsData             % the table behind the physics plot
        Weight                  % spectral-weight table
        External                % a bulk measurement to compare against
        FigData                 % the numbers behind the last drawn figure
        LastFigure              % the figure the Figures stage last popped out
        Project                 % raman.project.Project, where output is saved
        Conditions table = table(string.empty(0,1), string.empty(0,1), ...
                                 VariableNames=["Field" "Value"])
        Stage (1,1) string = "data"

        % What has happened, newest last: every status line, and every folder
        % anything was written to. The footer shows the last one; its Log link
        % shows all of them. Saving that leaves no trace is how output goes
        % missing, so nothing here saves quietly.
        Events struct = struct('When', {}, 'Text', {}, 'Folder', {})
    end

    properties
        % What to do when a save would land on output from an earlier run.
        % "ask" puts the choice to the user; the other two exist so a script
        % can run the whole pipeline without stopping at a dialog.
        OverwritePolicy (1,1) string = "ask"     % "ask" | "archive" | "replace"
        AutoSave (1,1) logical = true            % write each stage as it finishes
    end

    properties (Hidden)
        % Hidden rather than private: the app is meant to be drivable from the
        % command line as well as by clicking, which also makes it testable.
        %     app.Ctrl.folder.Value = "D:\data";  app.doScan();
        Panels    = struct()    % one uipanel per stage
        Rail                    % raman.app.ui.HtmlList: the stage rail
        ProjTree                % raman.app.ui.ProjectTree, in the rail
        RailFolded (1,1) logical = false   % the rail folded to its stage icons (Ctrl+B)
        RailParts  = struct()   % the rail's grids and the parts folding hides
        HelpWin                 % raman.app.ui.HelpWindow, while it is open
        Unbuilt (1,:) string = string.empty(1,0)  % stages still to build
        BuildTimer              % builds them, one per tick, after launch
        HabitsStarted (1,1) logical = false
        % Each stage's controls|plot split, and the width its controls want.
        % RELAYOUT narrows the controls on a small screen, never past usable.
        Splits    = struct('Grid', {}, 'Width', {})
        % Names the user gives the peaks ("Ag (1)"), by term label. Kept on
        % the app, not the model, because the model on screen is replaced by
        % each spectrum's own fit as spectra are selected.
        PeakNames = struct()
        % Windows the app opened besides the main one: pop-outs, dialogs,
        % previews. Closing the app closes all of them; see OWN and DELETE.
        Owned     = gobjects(1,0)
        % True while the title card is up: the window is assembled behind it
        % and only shown once the card comes down, so the launch reads as
        % card then application rather than both at once.
        Booting (1,1) logical = false
        % True when a person launched the window (RamanSuite does). Only then
        % does the app stop to ask something unprompted (the measurement
        % conditions after a load, the resolution for a first Voigt) so a
        % script or a test is never left waiting on a dialog.
        Interactive (1,1) logical = false
        Status    matlab.ui.control.Label
        Ctrl      = struct()    % handles to the interactive controls
        Ax        = struct()    % axes per stage
        StageOrder = ["data" "correct" "fit" "peaks" "physics" "figures" "report"]
        StageLabel = ["1  Data" "2  Correct" "3  Fit" "4  Peaks" ...
                      "5  Physics" "6  Figures" "7  Report"]
        % One line per stage, shown as the rail button's tooltip. The stage
        % shortcuts are already bound in Commands.table; saying so here is
        % the only place they are visible besides Help > Keyboard shortcuts.
        StageHint  = ["Find and read the files, and check the metadata"
                      "Dark, calibration, instrument response, Bose, normalise"
                      "Build a model, fit one spectrum, then fit them all"
                      "Follow each peak across the series and flag jumps"
                      "Fit the temperature dependence, with errors and R^2"
                      "Draw a figure and export it with the numbers behind it"
                      "Write it up as a paper, edit it, publish it"]
        % A paragraph per stage, shown by the ? button on the rail. Longer
        % than a tooltip and shorter than the guide: what this stage is for,
        % what it needs before it can work, and what it leaves behind.
        StageHelp = [ ...
            "Point at a folder and press Scan folder. Every file matching the pattern is read, and the rules pull variables such as temperature out of the file names." + newline + newline + ...
            "Check the metadata table afterwards: every cell is editable, so a temperature written 11_6K in one file and 11.6K in the next is repaired here rather than by rewriting a regular expression." + newline + newline + ...
            "Untick a row to leave that spectrum out. Show controls whether the plot plots everything or only what is ticked." + newline + newline + ...
            "Leaves behind: the spectra as loaded, in 01 Raw Data."
            ...
            "Five corrections, in the order they belong: dark subtraction, wavenumber calibration against a standard, instrument response, the Bose thermal factor, and normalisation." + newline + newline + ...
            "Each is optional, each has its own Apply and Save, and each writes its own folder recording the settings that produced it. Tick what this measurement needs and skip the rest." + newline + newline + ...
            "The Bose correction needs a temperature for every spectrum: comparing intensities between temperatures without dividing out the thermal population compares the population as much as the physics." + newline + newline + ...
            "Leaves behind: one folder per step in 02 Data Corrected."
            ...
            "Build a model and fit it. Auto-model proposes one from the data, or pick a lineshape and press Add peak, then a background." + newline + newline + ...
            "One model is shared by every spectrum. Fitting replaces its values with the solution, so selecting another spectrum starts from the last answer: helpful between neighbouring temperatures, misleading between distant ones. Seed from data restarts it from the spectrum on screen." + newline + newline + ...
            "Refine keeps fitting until chi^2 stops improving and eases open any bound the answer is resting against. Untick it to hold a peak exactly where you bounded it." + newline + newline + ...
            "Leaves behind: the model, the parameters and a curve per spectrum in 03 Fitting."
            ...
            "Turns the batch fit into one row per peak per spectrum, and follows each peak across the series." + newline + newline + ...
            "Flags mark jumps in centre, implausible errors and fits that went bad. A flag never drops a point: it marks it, and you decide whether to exclude it." + newline + newline + ...
            "Needs a Fit all first: there is nothing to follow until every spectrum has been fitted." + newline + newline + ...
            "Leaves behind: the tracks and a quality report in 03 Fitting/peaks."
            ...
            "Fits how a fitted quantity changes with temperature: Klemens anharmonic decay, an order parameter, integrated spectral weight, or a trend you write yourself." + newline + newline + ...
            "Fit what chooses between one peak followed across the series by stage 4, and the area under a region, which needs no fit at all." + newline + newline + ...
            "Read the correlations before believing two numbers. A shift fit whose w0 and anharmonic coefficient correlate at 0.999 has determined one number, not two." + newline + newline + ...
            "Leaves behind: the fit, its errors and the curve in 04 Physics."
            ...
            "Pick a recipe, press Draw, then Export." + newline + newline + ...
            "The image, the CSV of the numbers behind it and a note of what produced it are written together, so a figure can always be traced back to the data and the settings that made it." + newline + newline + ...
            "Leaves behind: the figures in 05 Figures."
            ...
            "Write the draft turns the analysis into a paper: abstract, experimental details, results with figures, tables and equations, and references. Gaps only you can fill are highlighted." + newline + newline + ...
            "Edit it block by block (maths in LaTeX), or edit the LaTeX source itself. Choose the look: scientific article, magazine feature or thesis chapter. Double-click anything in the preview to edit it." + newline + newline + ...
            "Publish writes a PDF exactly as previewed, a PDF typeset by LaTeX, the LaTeX source for a journal or Overleaf, or a web page." + newline + newline + ...
            "Leaves behind: the report, its figures and its source in 06 Report."]

        % The modules. Stages is keyed by StageOrder, so the shell can walk
        % them without naming each one.
        Stages   = struct()     % raman.app.*Stage, one per stage
        Sources                 % raman.app.Sources, the datasets a fit may use
        Habits                  % raman.app.Habits, what this user usually picks
        Consoles = {}           % raman.app.ui.Console, one per stage that shows one
        Grid                    % raman.app.ui.ParamGrid
        Bounds                  % raman.app.ui.BoundHandles
        RangeUI                 % raman.app.ui.RangePicker
        PeakUI                  % raman.app.ui.PeakDrag
        IO                      % raman.app.ProjectIO
        Cmd                     % raman.app.Commands, menus and shortcuts
        Clean                   % raman.app.Cleaning, the Data cleaning menu
    end

    methods (Static, Hidden)
        function pos = fitToScreen(want)
            %FITTOSCREEN  A window position of WANT [w h], shrunk to fit the
            %   screen it opens on and centred there.
            scr = get(groot, "ScreenSize");
            if numel(scr) < 4 || scr(3) < 200, scr = [1 1 1366 768]; end
            w = min(want(1), scr(3) - 40);
            h = min(want(2), scr(4) - 90);      % room for the taskbar and title
            pos = [scr(1) + max(0, round((scr(3) - w)/2)), ...
                   scr(2) + max(40, round((scr(4) - h)/2)), w, h];
        end

        function t = tidyLine(t)
            %TIDYLINE  One status or log line, written as a sentence.
            %
            %   Messages come from many places, so they are made consistent
            %   here and not at every call: a capital to start, a full stop
            %   to end, an en dash for "--", and R² for R^2. The first word is
            %   only capitalised when it is a plain word, so a parameter
            %   (ph1.xc), a file name or a path keeps its spelling.
            t = strtrim(string(t));
            if strlength(t) == 0, return, end
            % A dash left between words reads as a comma (no dashes in the text).
            t = replace(t, [" -- ", " " + char(8211) + " ", " " + char(8212) + " "], ", ");
            t = replace(t, "R^2", "R" + char(178));
            first = extractBefore(t + " ", " ");
            if ~isempty(regexp(first, "^[a-z]+[,:;]?$", "once"))
                t = upper(extractBefore(t, 2)) + extractAfter(t, 1);
            end
            % No full stop after a path, where it would read as part of it.
            last = regexp(t, "\S+$", "match", "once");
            if ~endsWith(t, [".", "!", "?", ":", "…"]) && ~contains(last, ["\" "/"])
                t = t + ".";
            end
        end
    end

    properties (Constant)
        Version = "0.1.1"
    end

    properties (Dependent, Hidden)
        % State that belongs to a widget, surfaced here because scripts and
        % tests reach for it on the app.
        SelParam                % raman.app.ui.ParamGrid
        ParamRows               %   "
        BoundDrag               % raman.app.ui.BoundHandles
        Ranges                  % raman.app.ui.RangePicker
        RangePick               %   "
    end

    methods
        function app = RamanApp(opts)
            %RAMANAPP  Open the window.
            %
            %   RamanApp(Splash=true) shows the title card while the window is
            %   assembled. RAMANSUITE, the launcher, asks for it; building one
            %   by hand or in a test does not, so nothing flashes up during a
            %   test run.
            arguments
                opts.Splash (1,1) logical = false
                % The project the start screen chose before the window was
                % built (RamanSuite asks first): opened as soon as the window
                % is up. With Create, a new project is made there.
                opts.Project (1,1) string = ""
                opts.Create (1,1) logical = false
                % Ask for a project once the window is up. Off when the
                % launcher has already asked.
                opts.AskProject (1,1) string {mustBeMember(opts.AskProject, ["auto" "true" "false"])} = "auto"
                % A card already on screen to stand for the splash: the start
                % screen, left up saying "Opening ..." (StartDialog.ask with
                % KeepOpen). No second window is made just to say we are coming.
                opts.Card = []
            end
            askLater = opts.AskProject == "true" || (opts.AskProject == "auto" && opts.Splash);
            card = [];
            if ~isempty(opts.Card) && isvalid(opts.Card)
                card = opts.Card;
            elseif opts.Splash
                card = raman.app.ui.Splash();
            end
            % If building throws, the card still goes rather than being left
            % on screen with no window behind it.
            cleanupCard = onCleanup(@() delete(card)); %#ok<NASGU>
            app.Booting = ~isempty(card);
            app.Interactive = opts.Splash;

            % The machine settings first: they decide how many threads all of
            % what follows may use (see raman.util.Perf).
            raman.util.Perf.apply();
            app.Rules = raman.io.MetaRules.default();
            app.Model = raman.fit.Model();
            app.buildModules();
            app.Cmd.applyPreferences();
            % Launched by a person, only the first stage is built before the
            % window shows; the other six follow in the background a moment
            % later (see buildRest). A script or test gets them all at once.
            staged = ~isempty(card);
            if staged, app.build(Stages="data"); else, app.build(); end
            % The window starts on what this user usually picks, and then
            % watches what they pick instead. A project opened later restores
            % its own settings over the top, which is the right way round.
            if ~staged, app.Habits.start(); end
            app.refreshProjectBar();
            app.selectStage("data");

            % The window is ready behind the card. Hold the card up until it
            % has been on screen long enough to read, then take it down and
            % show the window.
            if ~isempty(card) && isvalid(card)
                % The window is shown and styled while the card is still up,
                % so it never appears in MATLAB's plain look first: the
                % stylesheet goes in at once, not from a timer that the
                % background build could hold back.
                app.Fig.Visible = "on";
                drawnow
                if ~raman.app.ui.Theme.css(app.Fig)
                    raman.app.ui.Theme.cssSoon(app.Fig, 0.3);   % the page was not ready
                end
                card.finish(1.2);
                app.Booting = false;
                figure(app.Fig);
                % Scaled to the screen it opened on (a laptop, a large
                % monitor); from then on, to every resize.
                raman.app.ui.Theme.refitSoon(app.Fig, Scale=true, Delay=0.05);
                % The other stages, one at a time while the user looks at
                % the first; then the warm-up of the first fit and read.
                app.BuildTimer = timer(StartDelay=0.3, Period=0.05, ...
                    ExecutionMode="fixedSpacing", TimerFcn=@(~,~) buildLater(app));
                start(app.BuildTimer);
                % The project: the one the start screen chose, opened now;
                % or, launched some other way, the question asked now. From
                % a timer, so the launcher returns and the window has
                % painted first.
                % The safety net: a backup every few minutes, and the last
                % session's offered back if it ended in a crash.
                app.Recovery = raman.app.Recovery(app);
                % The very first time: the quick tour, once the window has
                % settled (Help > Quick tour gives it again any time).
                if ~logical(raman.app.Prefs.get("TourSeen", false))
                    t = timer(StartDelay=2.5, ExecutionMode="singleShot", ...
                        TimerFcn=@(~,~) firstTour(app), StopFcn=@(src,~) delete(src));
                    start(t);
                end
                if strlength(opts.Project) > 0
                    t = timer(StartDelay=0.2, ExecutionMode="singleShot", ...
                        TimerFcn=@(tm,~) openChosen(app, tm, opts.Project, opts.Create));
                    start(t);
                elseif askLater
                    t = timer(StartDelay=0.5, ExecutionMode="singleShot", ...
                        TimerFcn=@(tm,~) askProject(app, tm));
                    start(t);
                else
                    t = timer(StartDelay=1.0, ExecutionMode="singleShot", ...
                        TimerFcn=@(tm,~) offerRecovery(app, tm));
                    start(t);
                end
            elseif strlength(opts.Project) > 0
                if opts.Create, app.newProject(opts.Project); else, app.openProject(opts.Project); end
            end
        end

        function buildNext(app)
            %BUILDNEXT  One more stage, in the background. The last one done,
            %   the window is finished off and the warm-up starts.
            if ~isvalid(app) || isempty(app.Fig) || ~isvalid(app.Fig), return, end
            if isempty(app.Unbuilt)
                app.finishBuild(); return
            end
            st = app.Unbuilt(1);
            app.Unbuilt(1) = [];
            app.Stages.(st).build();
            raman.app.ui.Theme.apply(app.Panels.(st));
            app.scaleStage(st);
            if isempty(app.Unbuilt), app.finishBuild(); end
        end

        function scaleStage(app, st)
            %SCALESTAGE  A stage at the window's scale: one built after the
            %   window was scaled, or given new controls since it was.
            s = raman.app.ui.Theme.scaleOf(app.Fig);
            st = char(st);
            if ~isfield(app.Panels, st) || ~isgraphics(app.Panels.(st)), return, end
            p = app.Panels.(st);
            % Already at this scale: nothing to do (a stage switch stays instant).
            done = [s raman.app.ui.Theme.fontScaleOf(app.Fig)];
            if isappdata(p, "ScaledAt") && isequal(getappdata(p, "ScaledAt"), done), return, end
            if isequal(done, [1 1]) && ~isappdata(p, "ScaledAt"), return, end   % never scaled, none needed
            try, raman.app.ui.Theme.scaleTo(p, s); catch, end
            setappdata(p, "ScaledAt", done);
        end

        function ensureBuilt(app)
            %ENSUREBUILT  Every stage, now. Called before anything that may
            %   touch another stage's controls, so a click made while the
            %   window is still being finished never finds one missing.
            if isempty(app.Unbuilt), return, end
            if ~isempty(app.BuildTimer) && isvalid(app.BuildTimer), stop(app.BuildTimer); end
            while ~isempty(app.Unbuilt), app.buildNext(); end
        end

        function finishBuild(app)
            if ~isempty(app.BuildTimer) && isvalid(app.BuildTimer)
                stop(app.BuildTimer); delete(app.BuildTimer);
            end
            app.BuildTimer = [];
            if app.HabitsStarted, return, end
            app.HabitsStarted = true;
            app.relayout();
            app.Habits.start();
            app.Cmd.refresh();
            % While the user picks a folder, run the slow first-time parts
            % once, so their first load and fit are quick.
            t = timer(StartDelay=1.0, ExecutionMode="singleShot", ...
                TimerFcn=@(tm,~) warm(app, tm));
            start(t);
        end

        function delete(app)
            % Every window the app opened goes with it. A popped-out figure
            % or a dialog left behind after the main window closes looks like
            % the application is still running when it is not.
            if ~isempty(app.ProjTree) && isvalid(app.ProjTree), delete(app.ProjTree); end
            % A clean close: the backup timer stops and the lock goes, so the
            % next start does not take this for a crash.
            if ~isempty(app.Recovery) && isvalid(app.Recovery), delete(app.Recovery); end
            if ~isempty(app.BuildTimer) && isvalid(app.BuildTimer)
                stop(app.BuildTimer); delete(app.BuildTimer);
            end
            for h = app.Owned
                if isgraphics(h), delete(h); end
            end
            app.Owned = gobjects(1,0);
            if isvalid(app.Fig), delete(app.Fig); end
        end

        function warmUp(app) %#ok<MANU>
            %WARMUP  Pay MATLAB's first-call costs now rather than later.
            %
            %   The first fit of a session spends about a second building the
            %   optimiser's options, and the first file read compiles the
            %   reader. Both are done here on a small made-up spectrum, so the
            %   user's own first load and first fit run at full speed.
            x = (100:2:400)';
            y = 100 ./ (1 + ((x - 250)/8).^2) + 5;
            f = [tempname '.txt'];
            c = onCleanup(@() delete(f));
            writematrix([x y], f, Delimiter="tab");
            s = raman.io.read(f);
            M = raman.fit.Model(); M = M.add("lorentzian", P0=[250 90 15]);
            M = M.add("constant", P0=4);
            raman.fit.fitSpectrum(s, M);
        end

        function f = own(app, f)
            %OWN  Record a window the app opened, so DELETE can close it.
            %
            %   Returns its argument, so a creating call can be wrapped:
            %       f = app.own(raman.app.ui.window(Name="Preferences"));
            app.Owned = [app.Owned(isgraphics(app.Owned)), f];
            % Every window the app opens gets the same look, once built, and
            % movable labels and legends in its plots.
            if isa(f, "matlab.ui.Figure")
                % RamanSuite's mark on the window, not MATLAB's (a window
                % that can carry one: the app's own kind, a uifigure).
                try
                    if isprop(f, "Icon") && (isempty(f.Icon) || isequal(f.Icon, ""))
                        ic = fullfile(fileparts(mfilename("fullpath")), "resources", "RamanSuite_48.png");
                        if isfile(ic), f.Icon = ic; end
                    end
                catch
                end
                raman.app.ui.Theme.applySoon(f);
                raman.figures.draggable(f);
                % Undo and redo are global: Ctrl+Z / Ctrl+Y in any window
                % the app opens step through the one history (REMEMBER).
                if isempty(f.WindowKeyPressFcn) && ~isempty(app.Cmd)
                    f.WindowKeyPressFcn = @(src, ev) app.Cmd.onKeyAnywhere(ev, src);
                end
            end
        end

        % --- widget state, surfaced on the app ---------------------------
        function v = get.SelParam(app),   v = app.Grid.SelParam;     end
        function set.SelParam(app, v),    app.Grid.SelParam = v;     end
        function v = get.ParamRows(app),  v = app.Grid.ParamRows;    end
        function set.ParamRows(app, v),   app.Grid.ParamRows = v;    end

        function set.Model(app, M)
            %SET.MODEL  Every change to the model is a step Ctrl+Z can undo.
            old = app.Model;
            if ~app.Restoring && ~isempty(old) && isa(old, "raman.fit.Model") %#ok<MCSUP>
                fresh = app.LastPush == 0 || toc(app.LastPush) > 0.4; %#ok<MCSUP>
                if fresh && ~isequal(old, M)
                    app.UndoStack{end+1} = old; %#ok<MCSUP>
                    if numel(app.UndoStack) > 50, app.UndoStack(1) = []; end %#ok<MCSUP>
                    app.RedoStack = {}; %#ok<MCSUP>
                end
                app.LastPush = tic; %#ok<MCSUP>
            end
            app.Model = M;
        end
        function v = get.BoundDrag(app),  v = app.Bounds.BoundDrag;  end
        function set.BoundDrag(app, v),   app.Bounds.BoundDrag = v;  end
        function v = get.Ranges(app),     v = app.RangeUI.Ranges;    end
        function set.Ranges(app, v),      app.RangeUI.Ranges = v;    end
        function v = get.RangePick(app),  v = app.RangeUI.RangePick; end
        function set.RangePick(app, v),   app.RangeUI.RangePick = v; end
    end

    % =====================================================================
    %  The shell: the window, the rail, the status line
    % =====================================================================
    methods (Access = private)
        function buildModules(app)
            %BUILDMODULES  Create the pieces the shell delegates to.
            app.Sources = raman.app.Sources(app);
            app.Habits  = raman.app.Habits(app);
            app.Grid    = raman.app.ui.ParamGrid(app);
            app.Bounds  = raman.app.ui.BoundHandles(app);
            app.RangeUI = raman.app.ui.RangePicker(app);
            app.PeakUI  = raman.app.ui.PeakDrag(app);
            app.IO      = raman.app.ProjectIO(app);
            app.Stages.data    = raman.app.DataStage(app);
            app.Stages.correct = raman.app.CorrectStage(app);
            app.Stages.fit     = raman.app.FitStage(app);
            app.Stages.peaks   = raman.app.PeaksStage(app);
            app.Stages.physics = raman.app.PhysicsStage(app);
            app.Stages.figures = raman.app.FiguresStage(app);
            app.Stages.report  = raman.app.ReportStage(app);
            app.Cmd     = raman.app.Commands(app);
            app.Clean   = raman.app.Cleaning(app);
        end

        function build(app, opts)
            arguments
                app
                opts.Stages (1,:) string = string.empty(1,0)    % empty: all
            end
            app.Fig = raman.app.ui.window(Name="RamanSuite " + app.Version, ...
                Position=RamanApp.fitToScreen([1360 830]), ...
                Color=[0.96 0.96 0.97], ...
                Visible=matlab.lang.OnOffSwitchState(~app.Booting));
            raman.app.ui.Theme.claim(app.Fig);
            app.Fig.CloseRequestFcn = @(~,~) delete(app);
            raman.figures.draggable(app.Fig);   % every label and legend can be moved
            ic = fullfile(fileparts(mfilename("fullpath")), "resources", "RamanSuite_48.png");
            if isfile(ic), app.Fig.Icon = ic; end
            % The grids resize themselves; this only re-balances how much of
            % the width each stage's controls take, as the window changes.
            app.Fig.AutoResizeChildren = "off";
            app.Fig.SizeChangedFcn = @(~,~) app.onResize();

            % The sidebar runs the full height on the left; the workspace and
            % the status strip share the rest.
            th = raman.app.ui.Theme.colors();
            outer = uigridlayout(app.Fig, [2 2], BackgroundColor=th.Workspace);
            outer.RowHeight    = {'1x', 30};
            outer.ColumnWidth  = {196, '1x'};
            outer.RowSpacing   = 0;
            outer.ColumnSpacing = 0;
            outer.Padding      = [0 0 0 0];

            app.buildRail(outer);

            holder = uipanel(outer, BorderType="none", BackgroundColor=th.Workspace);
            holder.Layout.Row = 1; holder.Layout.Column = 2;
            hg = uigridlayout(holder, [2 1], Padding=[0 0 0 0], RowSpacing=0, ...
                BackgroundColor=th.Workspace);
            hg.RowHeight = {40, '1x'};

            % The stage's name, and only that. What it is working on (the
            % sample, how many spectra, the series) is status, and lives in
            % the status bar with the rest of it.
            head = uipanel(hg, BorderType="none", BackgroundColor=th.Card, Tag="themeSkip");
            head.Layout.Row = 1;
            hh = uigridlayout(head, [1 1], Padding=[16 4 16 4], BackgroundColor=th.Card);
            app.Ctrl.stageTitle = uilabel(hh, Text="", FontName=raman.app.ui.Theme.font(), ...
                FontSize=18, FontWeight="bold", FontColor=th.Text);

            body = uigridlayout(hg, [1 1], Padding=[10 10 10 6], BackgroundColor=th.Workspace);
            body.Layout.Row = 2;
            for k = 1:numel(app.StageOrder)
                st = app.StageOrder(k);
                p = uipanel(body, BorderType="none", Visible="off");
                p.Layout.Row = 1; p.Layout.Column = 1;
                app.Panels.(st) = p;
            end
            % A hidden stage's fonts follow a resize in the background, not
            % while the person waits (Theme.rescale).
            setappdata(app.Fig, "UIScaleDefer", ...
                cellfun(@(st) app.Panels.(st), cellstr(app.StageOrder)));

            app.buildStatusBar(outer);

            % Each stage fills the panel the shell just made for it, all of
            % them, or the ones asked for now with the rest left to buildNext.
            buildNow = app.StageOrder;
            if ~isempty(opts.Stages), buildNow = intersect(app.StageOrder, opts.Stages, "stable"); end
            app.Unbuilt = setdiff(app.StageOrder, buildNow, "stable");
            if isempty(app.Unbuilt), app.HabitsStarted = true; end
            for st = buildNow
                app.Stages.(st).build();
            end

            app.Cmd.build();            % menu bar and keyboard shortcuts
            app.Cmd.refresh();
            % One look across every stage, applied once everything exists.
            raman.app.ui.Theme.apply(app.Fig);
            app.relayout();
        end

        function buildStatusBar(app, parent)
            %BUILDSTATUSBAR  The one strip of chrome: what just happened, what
            %   is loaded, and where output goes.
            %
            %   All three are read-outs. There is no toolbar and no project
            %   bar: every command they carried is either in the menus or on
            %   the stage that owns it, and a button in two places is a button
            %   that has to be kept in step in two places.
            %   Three sections, each with a small caption: where the last save
            %   went, which project output goes to, and the log. Messages are
            %   not shown here any more, every one of them is in the log,
            %   and the stage on screen already says what is selected.
            %   A classic status bar: panes divided by thin rules. The status
            %   on the left in one short line (the full message is its
            %   tooltip, and in the log), where output goes and what was last
            %   written in the middle, and the fit statistics on the right.
            th = raman.app.ui.Theme.colors();
            fn = raman.app.ui.Theme.font();
            %   Ready  |  Output: <the stage's folder>  |  Open folder  |  the
            %   last thing written  |  Log.
            bar = uigridlayout(parent, [1 15], Padding=[8 3 8 3], ColumnSpacing=8, ...
                BackgroundColor=th.StatusBar, Tag="themeSkip");
            bar.Layout.Row = 2; bar.Layout.Column = 2;
            bar.ColumnWidth = {'2x', 1, 'fit', 1, '1x', 1, 'fit', 1, '1x', 1, 'fit', 1, 'fit', 1, 'fit'};
            bar.RowHeight = {'1x'};
            pane = @(t) uilabel(bar, Text=t, FontName=fn, FontSize=11, ...
                FontColor=th.StatusText, VerticalAlignment="center");
            rule = @() uipanel(bar, BorderType="none", BackgroundColor=th.StatusRule);

            app.Status = pane("Ready");
            rule();
            % What is being worked on: "TbFeO3 · 24 spectra · Temperature series".
            app.Ctrl.stageCrumb = pane("");
            app.Ctrl.stageCrumb.FontWeight = "bold";
            rule();
            app.Ctrl.projectPath = pane("");
            rule();
            % The folder the stage on screen writes to, opened.
            app.Ctrl.openOutput = uihyperlink(bar, Text="Open folder", URL="", ...
                FontName=fn, FontSize=11, VisitedColor=th.StatusText, FontColor=th.StatusText, ...
                Tooltip="Open the folder this stage writes to", ...
                HyperlinkClickedFcn=@(~,~) app.openStageFolder());
            rule();
            % The last thing written, as a link to the folder it went to. A
            % save you cannot see is a save you cannot check.
            app.Ctrl.savedLink = uihyperlink(bar, Text="nothing saved yet", URL="", ...
                FontName=fn, FontSize=11, ...
                VisitedColor=th.StatusText, FontColor=th.StatusText, ...
                Tooltip="Open the folder this was written to", ...
                HyperlinkClickedFcn=@(~,~) app.openLastFolder());
            rule();
            % Save, and whether each stage saves itself as it runs.
            app.Ctrl.saveLink = uihyperlink(bar, Text="Save", URL="", ...
                FontName=fn, FontSize=11, FontWeight="bold", ...
                VisitedColor=th.StatusText, FontColor=th.StatusText, ...
                Tooltip="Save everything into the project now (Ctrl+S)", ...
                HyperlinkClickedFcn=@(~,~) app.saveAll());
            rule();
            app.Ctrl.autoLink = uihyperlink(bar, Text="", URL="", ...
                FontName=fn, FontSize=11, VisitedColor=th.StatusText, FontColor=th.StatusText, ...
                HyperlinkClickedFcn=@(~,~) app.setAutoSave(~app.AutoSave));
            app.showAutoSave();
            rule();
            app.Ctrl.eventLog = uihyperlink(bar, Text="Log", URL="", ...
                FontName=fn, FontSize=11, FontColor=th.StatusText, ...
                Tooltip="Every message and everything that has happened " + ...
                        "this session", ...
                HyperlinkClickedFcn=@(~,~) app.showEvents());
            % Hidden, and in row 1: left to place itself it would open a
            % second row and halve the height of every pane.
            app.Ctrl.context = uilabel(bar, Text="", Visible="off");
            app.Ctrl.context.Layout.Row = 1;
            app.Ctrl.context.Layout.Column = 1;
            bar.RowHeight = {'1x'};
            app.Cmd.Context = app.Ctrl.context;
        end

        function buildRail(app, parent)
            th = raman.app.ui.Theme.colors();
            fn = raman.app.ui.Theme.font();
            rail = uipanel(parent, BorderType="none", BackgroundColor=th.Navy, ...
                Tag="themeSkip");
            rail.Layout.Row = [1 2]; rail.Layout.Column = 1;
            n = numel(app.StageOrder);
            % The app's mark and name; the seven stages, each with its icon;
            % the project's output folders; and stage help and hardware.
            g = uigridlayout(rail, [5 1], BackgroundColor=th.Navy);
            g.RowHeight = {40, 14, n*41 + 6, '1x', 24};
            g.Padding = [12 14 12 10]; g.RowSpacing = 6;

            top = uigridlayout(g, [1 3], ColumnWidth={34, '1x', 26}, ColumnSpacing=8, ...
                Padding=[0 0 0 0], BackgroundColor=th.Navy);
            top.Layout.Row = 1;
            logo = uiimage(top, ScaleMethod="fit");
            ic = fullfile(app.iconDir(), "..", "RamanSuite_48.png");
            if isfile(ic), logo.ImageSource = ic; end
            name = uilabel(top, Text="RamanSuite", FontSize=17, FontWeight="bold", ...
                FontName=fn, FontColor=[1 1 1]);
            % A chevron folds the rail to its stage icons and opens it again
            % (Ctrl+B): an icon in the rail's own colour, not a boxed button.
            fold = uiimage(top, ScaleMethod="fit", ImageSource=app.railFoldIcon(false), ...
                ImageClickedFcn=@(~,~) app.toggleRail());
            fold.Layout.Row = 1; fold.Layout.Column = 3;
            v = uilabel(g, Text="v" + app.Version, FontSize=10, ...
                FontName=fn, FontColor=th.NavyText);
            v.Layout.Row = 2;

            % The seven stages: flat rows, each with its icon, the one on
            % screen filled (raman.app.ui.HtmlList draws them).
            app.Rail = raman.app.ui.HtmlList(g, Style="rail", RowHeight=38, ...
                OnSelect=@(st) app.showStage(st));
            app.Rail.Html.Layout.Row = 3;
            app.Rail.update(app.railItems(), "");

            % The project's folders, in the space under the pipeline: what is
            % where, and where you were working last.
            holder = uigridlayout(g, [1 1], Padding=[0 4 0 4], BackgroundColor=th.Navy);
            holder.Layout.Row = 4;
            app.ProjTree = raman.app.ui.ProjectTree(app, holder);

            % What the stage you are on is for, in a paragraph; and how hard
            % the suite drives this machine (threads, worker pool, GPU, plot
            % detail; see raman.app.ui.PerformanceDialog). Two links.
            app.Ctrl.railLinks = raman.app.ui.HtmlList(g, Style="links", ...
                OnSelect=@(k) app.onRailLink(k));
            app.Ctrl.railLinks.Html.Layout.Row = 5;
            app.Ctrl.railLinks.update(struct( ...
                'key', {"help", "settings"}, 'label', {"Stage help", "Settings"}, ...
                'icon', {"", ""}, 'checked', {[], []}, 'note', {"", ""}, ...
                'muted', {false, false}, ...
                'tip', {"What the stage you are on does: what it needs and what it leaves behind", ...
                        "Theme (light, dark, system), saving, this machine's hardware, recent projects"}));

            app.RailParts = struct('outer', parent, 'grid', g, 'top', top, 'fold', fold, ...
                'hide', {{logo, name, v, holder, app.Ctrl.railLinks.Html}}, 'n', n);
            app.toggleRail(logical(raman.app.Prefs.get("RailFolded", false)), false);
        end

        function items = railItems(app)
            %RAILITEMS  The stage rail's rows: icon, number and name, the hint.
            %   Folded, the icons alone, and the name leads the tooltip.
            n = numel(app.StageOrder);
            labels = app.StageLabel; tips = app.StageHint(:)' + "   (Ctrl+" + string(1:n) + ")";
            if app.RailFolded
                tips = regexprep(labels, "\s+", " ") + newline + tips;
                labels = repmat("", 1, n);
            end
            items = struct('key', cellstr(app.StageOrder), ...
                'label', cellstr(labels), 'icon', cellstr(app.StageOrder), ...
                'checked', repmat({[]}, 1, n), 'note', repmat({""}, 1, n), ...
                'muted', repmat({false}, 1, n), 'tip', cellstr(tips));
        end

        function onRailLink(app, key)
            switch string(key)
                case "help",     app.showStageHelp();
                case "hardware", app.showPerformance();
                case "settings", app.showSettings();
            end
        end

        function d = iconDir(~)
            %ICONDIR  Where the interface's icons live (tools/makeStageIcons).
            d = fullfile(fileparts(mfilename("fullpath")), "resources", "icons");
        end

        function f = stageIcon(app, stage, on)
            %STAGEICON  A stage's rail icon: white when it is the stage shown.
            f = fullfile(app.iconDir(), stage + ".svg");
            if on, f = fullfile(app.iconDir(), stage + "_on.svg"); end
            if ~isfile(f), f = ""; end
        end

    end

    methods
        function toggleRail(app, folded, remember)
            %TOGGLERAIL  Fold the sidebar to a strip of stage icons, or open it
            %   again (Ctrl+B, or its << and >> button); the choice is kept
            %   for next time.
            arguments
                app
                folded (1,1) logical = ~app.RailFolded
                remember (1,1) logical = true
            end
            P = app.RailParts;
            if ~isfield(P, "grid") || ~isgraphics(P.grid), return, end
            app.RailFolded = folded;
            vis = matlab.lang.OnOffSwitchState(~folded);
            for k = 1:numel(P.hide)
                if isgraphics(P.hide{k}), P.hide{k}.Visible = vis; end
            end
            if folded
                P.outer.ColumnWidth{1} = 60;
                P.grid.RowHeight = {40, 0, P.n*41 + 6, '1x', 0};
                P.grid.Padding = [8 14 8 10];
                P.top.ColumnWidth = {0, 0, '1x'};
                P.fold.ImageSource = app.railFoldIcon(true); P.fold.Tooltip = "Show the sidebar   (Ctrl+B)";
            else
                P.outer.ColumnWidth{1} = 196;
                P.grid.RowHeight = {40, 14, P.n*41 + 6, '1x', 24};
                P.grid.Padding = [12 14 12 10];
                P.top.ColumnWidth = {34, '1x', 26};
                P.fold.ImageSource = app.railFoldIcon(false); P.fold.Tooltip = "Hide the sidebar   (Ctrl+B)";
            end
            if ~isempty(app.Rail)
                sel = ""; if ~isempty(app.Stage), sel = string(app.Stage); end
                app.Rail.update(app.railItems(), sel);
            end
            if remember
                raman.app.Prefs.set("RailFolded", folded);
                app.relayout();
            end
        end

        function w = railWidth(app)
            %RAILWIDTH  How wide the sidebar is now: folded or open.
            w = 196;
            if app.RailFolded, w = 60; end
        end

        function f = railFoldIcon(~, folded)
            %RAILFOLDICON  The fold chevron (pointing left; right when FOLDED),
            %   drawn in the rail's text colour for the theme in use.
            th = raman.app.ui.Theme.colors();
            hex = sprintf("%02X%02X%02X", round(255 * th.NavyText));
            pts = "15,5 8,12 15,19"; nm = "fold";
            if folded, pts = "9,5 16,12 9,19"; nm = "open"; end
            f = fullfile(tempdir, "ramansuite_rail_" + nm + "_" + hex + ".svg");
            if ~isfile(f)
                fid = fopen(f, "w");
                if fid < 0, f = ""; return, end
                fprintf(fid, ['<svg xmlns="http://www.w3.org/2000/svg" viewBox="-3 -3 30 30" ' ...
                    'fill="none" stroke="#%s" stroke-width="2" stroke-linecap="round" ' ...
                    'stroke-linejoin="round"><polyline points="%s"/></svg>'], hex, pts);
                fclose(fid);
            end
        end

        function showStatus(app, txt)
            %SHOWSTATUS  The status pane: the message's first phrase, whole
            %   message as the tooltip. Every message is in the log too.
            txt = string(txt);
            % Up to the first sentence break or dash, whichever comes first.
            short = regexprep(txt, "(\.\s{2}|\.\s*$|\s+(--|—|–)\s+).*", "");
            if strlength(short) > 90, short = extractBefore(short, 88) + "..."; end
            if strlength(short) == 0, short = "Ready"; end
            app.Status.Text = short;
            app.Status.Tooltip = txt;
            app.updateFitStats();
            app.refreshHeader();
        end

        function refreshHeader(app)
            %REFRESHHEADER  The stage's title and what it is working on
            %   ("TbFeO3  /  24 spectra  /  Temperature series"), the window's
            %   title, and the status bar's Output pane: the folder the stage
            %   on screen writes to.
            if ~isfield(app.Ctrl, "stageTitle") || ~isgraphics(app.Ctrl.stageTitle), return, end
            k = find(app.StageOrder == app.Stage, 1);
            if isempty(k), return, end
            app.Ctrl.stageTitle.Text = strtrim(regexprep(app.StageLabel(k), "^\d+\s*", ""));
            S = app.Raw;
            if ~isempty(S) && S.nSpectra > 0
                nm = app.sampleName();
                parts = [nm, sprintf("%d spectra", S.nSpectra)];
                v = raman.app.ProjectIO.seriesVar(S);
                if strlength(v) > 0, parts(end+1) = v + " series"; end
                app.Fig.Name = "RamanSuite " + app.Version + "  /  " + nm;
            elseif ~isempty(app.Project)
                parts = [string(app.Project.Name), "no spectra yet"];
                app.Fig.Name = "RamanSuite " + app.Version + "  /  " + app.Project.Name;
            else
                parts = "No data";       % the Output pane says there is no project
                app.Fig.Name = "RamanSuite " + app.Version;
            end
            if isfield(app.Ctrl, "stageCrumb") && isgraphics(app.Ctrl.stageCrumb)
                app.Ctrl.stageCrumb.Text = strjoin(parts, "  ·  ");
            end

            % Where this stage's output goes.
            if isfield(app.Ctrl, "projectPath") && isgraphics(app.Ctrl.projectPath)
                th = raman.app.ui.Theme.colors();
                p = app.Ctrl.projectPath;
                if isempty(app.Project)
                    p.Text = "No project";
                    p.FontColor = th.Muted;
                    p.Tooltip = "Output is asked for each time it is saved. " + ...
                        "File > New project to set one.";
                else
                    f = app.stageFolder(app.Stage);
                    p.Text = "Output: " + replace(f, filesep, " / ");
                    p.FontColor = th.StatusText;
                    p.Tooltip = fullfile(string(app.Project.Root), f);
                end
            end
        end

        function f = stageFolder(~, stage)
            %STAGEFOLDER  The project folder a stage writes to, relative to
            %   the project's root.
            switch string(stage)
                case "data",    f = "01 Raw Data";
                case "correct", f = "02 Data Corrected";
                case "fit",     f = "03 Fitting";
                case "peaks",   f = fullfile("03 Fitting", "peaks");
                case "physics", f = "04 Physics";
                case "figures", f = "05 Figures";
                case "report",  f = "06 Report";
                otherwise,      f = "";
            end
            f = string(f);
        end

        function openStageFolder(app)
            %OPENSTAGEFOLDER  Open the folder the stage on screen writes to
            %   (or, before it exists, the project; with no project, the
            %   last folder anything was written to).
            if ~isempty(app.Project)
                root = string(app.Project.Root);
                f = fullfile(root, app.stageFolder(app.Stage));
                if ~isfolder(f), f = root; end
                app.IO.reveal(f);
            else
                app.openLastFolder();
            end
        end

        function updateFitStats(app)
            %UPDATEFITSTATS  χ² of the fit on screen, if a fitStats pane is
            %   shown. The status bar no longer has one (R² and Details... in
            %   the Fit stage say it), so this does nothing unless it is added.
            if ~isfield(app.Ctrl, "fitStats") || ~isgraphics(app.Ctrl.fitStats), return, end
            R = app.FitResult;
            if isempty(R) || ~isstruct(R.GOF) || ~isfield(R.GOF, "chi2red")
                app.Ctrl.fitStats.Text = ""; return
            end
            chi2 = R.GOF.chi2red * R.GOF.dof;
            app.Ctrl.fitStats.Text = sprintf("χ²: %.2G     χ²ᵣ: %.3f", chi2, R.GOF.chi2red);
        end

        function n = sampleName(app)
            %SAMPLENAME  What the plots are titled: the sample named in the
            %   measurement conditions, or the folder's name until there is one.
            n = app.condition("Sample");
            if strlength(n) == 0 && ~isempty(app.Raw), n = string(app.Raw.name); end
            if strlength(n) == 0, n = "Spectra"; end
        end

        function v = condition(app, field)
            %CONDITION  One measurement condition, as typed ("" when unset).
            v = "";
            T = app.Conditions;
            if isempty(T) || height(T) == 0, return, end
            i = find(strtrim(string(T.Field)) == string(field), 1);
            if ~isempty(i), v = strtrim(string(T.Value(i))); end
            if ismissing(v), v = ""; end
        end

        function r = resolution(app)
            %RESOLUTION  The instrument resolution (Gaussian FWHM, cm⁻¹) from
            %   the measurement conditions, or NaN when it has not been given.
            r = str2double(app.condition(raman.app.ProjectIO.RESOLUTION_FIELD));
            if ~(isfinite(r) && r > 0), r = NaN; end
        end

        function setResolution(app, r)
            %SETRESOLUTION  Record the instrument resolution with the other
            %   measurement conditions, and in the project's master file.
            T = app.IO.conditionsTable();
            f = raman.app.ProjectIO.RESOLUTION_FIELD;
            i = find(T.Field == f, 1);
            if isfinite(r) && r > 0, txt = sprintf("%g", r); else, txt = ""; end
            T.Value(i) = txt;
            app.Conditions = T(strlength(T.Value) > 0, :);
            if ~isempty(app.Project), app.IO.saveConditionsToProject(); end
        end

        function n = peakName(app, label)
            %PEAKNAME  What a term is called on screen: the name given to it,
            %   or its label when it has none. Works on arrays of labels.
            label = string(label);
            n = label;
            for i = 1:numel(label)
                f = char(label(i));
                if isvarname(f) && isfield(app.PeakNames, f) && ...
                        strlength(app.PeakNames.(f)) > 0
                    n(i) = app.PeakNames.(f);
                end
            end
        end

        function setPeakName(app, label, name)
            %SETPEAKNAME  Name a term ("" takes the name off again).
            label = char(string(label)); name = strtrim(string(name));
            if strlength(name) == 0
                if isfield(app.PeakNames, label)
                    app.PeakNames = rmfield(app.PeakNames, label);
                end
            else
                app.PeakNames.(label) = name;
            end
            app.IO.savePeakNames();
        end

        function split(app, g, width)
            %SPLIT  Register a stage's [controls | plot] grid for RELAYOUT.
            %   WIDTH is what the controls want on a large screen.
            app.Splits(end+1) = struct('Grid', g, 'Width', width);
            raman.app.ui.Theme.setCol(g, 1, width);
        end

        function onResize(app)
            %ONRESIZE  The window changed size (dragged, maximized, restored):
            %   the stages re-balance their columns now, and every plot is
            %   laid out afresh once the resize settles, so none is left at
            %   its old size (see Theme.refit).
            app.relayout();
            raman.app.ui.Theme.refitSoon(app.Fig, Scale=true);
        end

        function relayout(app)
            %RELAYOUT  Fit every stage to the window as it now is.
            %   On a wide window each stage's controls get the width they
            %   were designed for; on a narrow one they give way to the plot,
            %   down to 42% of the stage, and never below 260 px.
            if isempty(app.Fig) || ~isvalid(app.Fig), return, end
            % In design pixels, like every size the stages ask for: the
            % window's scale (Theme.scaleTo) is applied when they are set.
            s = raman.app.ui.Theme.scaleOf(app.Fig);
            W = app.Fig.Position(3) / s - app.railWidth() - 24;  % less the rail and gaps
            for k = 1:numel(app.Splits)
                g = app.Splits(k).Grid;
                if ~isvalid(g), continue, end
                % A stage whose controls have stepped aside (Focus plot)
                % keeps them aside until it brings them back.
                if isequal(raman.app.ui.Theme.cell(g, "ColumnWidth", 1), 0) && isfield(app.Stages, "fit") && ...
                        app.Stages.fit.Focused && isequal(g, app.Stages.fit.TopGrid)
                    continue
                end
                % Sized by hand (the gap dragged), or its first card folded
                % to a strip: the person's choice stands.
                if isappdata(g, "UserSized") && getappdata(g, "UserSized"), continue, end
                if isequal(raman.app.ui.Theme.cell(g, "ColumnWidth", 1), 34), continue, end
                want = app.Splits(k).Width;
                raman.app.ui.Theme.setCol(g, 1, round(max(min(want, 0.42*W), min(260, want))));
            end
            % The tables sized to their rows are sized to the window too: a
            % smaller window gives them less, so nothing below falls off it.
            if isfield(app.Ctrl, "metaTable") && isgraphics(app.Ctrl.metaTable) && ...
                    ~isempty(app.Ctrl.metaTable.Data)
                try, raman.app.ui.TableFit.fit(app.Ctrl.metaTable); catch, end
            end
        end

        function defineVariable(app, var, onDone)
            %DEFINEVARIABLE  Ask what the series was measured against, and the
            %   value for each spectrum (see raman.app.ui.VariableDialog).
            %   ONDONE(var) is called once the values are in.
            arguments
                app
                var (1,1) string = ""
                onDone = []
            end
            [names, files] = app.spectrumNames();
            if isempty(names)
                uialert(app.Fig, "Load some spectra first.", "No spectra");
                return
            end
            raman.app.ui.VariableDialog(app, names, files, Var=var, ...
                OnDone=@(def, V) finish(def, V));
            function finish(def, V)
                app.setVariable(def, V);
                if ~isempty(onDone), onDone(def.Var); end
            end
        end

        function [names, files] = spectrumNames(app)
            %SPECTRUMNAMES  Every spectrum by name, and the file it came from.
            names = string.empty(0,1); files = names;
            if ~isempty(app.Raw) && ~isempty(app.Raw.meta)
                names = string(app.Raw.meta.Name(:));
                files = names;
                if ismember("Source", app.Raw.vars)
                    files = string(app.Raw.meta.Source(:));
                end
            elseif ~isempty(app.Tracks)
                names = unique(string(app.Tracks.Data.Name), "stable");
                files = names;
            end
        end

        function setVariable(app, def, V)
            %SETVARIABLE  Keep a variable's values and put them everywhere
            %   they are read: the loaded spectra, the peak table, the project.
            % A variable that is not one of the built-in ones is remembered by
            % its own name, label and unit.
            if isempty(raman.util.Variables.find(def.Var))
                C = app.CustomVars;
                if ~isempty(C), C = C(string({C.Var}) ~= def.Var); end
                C(end+1) = struct('Var', def.Var, 'Label', def.Label, 'Unit', def.Unit);
                app.CustomVars = C;
            end
            % Every spectrum ever given a value, each variable a column.
            names = string(V.Name);
            if ~isempty(app.VarValues)
                names = union(string(app.VarValues.Name), names, "stable");
            end
            T = table(names(:), VariableNames="Name");
            T = raman.util.Variables.attach(T, app.VarValues);
            app.VarValues = raman.util.Variables.attach(T, V);
            app.applyVariables();
            if ~isempty(app.Project), app.IO.saveVariables(); end
            app.say("%s set for %d spectra.", raman.util.Variables.label(def.Var, ...
                app.CustomVars), nnz(isfinite(V.(def.Var))));
        end

        function applyVariables(app)
            %APPLYVARIABLES  Put the kept values onto the data that is loaded.
            V = app.VarValues;
            if isempty(V), return, end
            if ~isempty(app.Raw) && ~isempty(app.Raw.meta)
                app.Raw.meta = raman.util.Variables.attach(app.Raw.meta, V);
            end
            if ~isempty(app.Working) && ~isempty(app.Working.meta)
                app.Working.meta = raman.util.Variables.attach(app.Working.meta, V);
            end
            if ~isempty(app.Tracks)
                app.Tracks.Data = raman.util.Variables.attach(app.Tracks.Data, V);
            end
        end

        function showPerformance(app)
            %SHOWPERFORMANCE  The hardware and speed settings for this machine.
            raman.app.ui.PerformanceDialog(app);
        end

        function showSettings(app)
            %SHOWSETTINGS  The application's settings: theme, saving, machine.
            raman.app.ui.SettingsWindow(app);
        end

        function restart(app)
            %RESTART  Close this window and open it again: in a new theme,
            %   say, on the same project.
            %
            %   Called from a button in a window this closes (Settings), so
            %   the new window is not built inside that button's callback;
            %   it would be running in a window that no longer exists. The
            %   old one closes now; the new one opens from a timer a moment
            %   later, once MATLAB has finished tearing the old one down.
            root = "";
            if ~isempty(app.Project), root = string(app.Project.Root); end
            t = timer(StartDelay=0.4, ExecutionMode="singleShot", ...
                TimerFcn=@(~,~) reopen(root), StopFcn=@(src,~) delete(src));
            delete(app);
            start(t);
            function reopen(r)
                if strlength(r) > 0
                    RamanApp(Splash=true, Project=r);
                else
                    RamanApp(Splash=true, AskProject="false");
                end
            end
        end

        function showStageHelp(app)
            %SHOWSTAGEHELP  Explain the stage the window is showing.
            %
            %   Public, like everything else the window can do, so a script
            %   can ask for it too.
            % The help's page for this stage; Figures and Report share one.
            page = app.Stage;
            % Each stage has its own page (help/pages/<stage>.html).
            app.showHelp(page);
        end

        function showHelp(app, page)
            %SHOWHELP  The help viewer, on PAGE (default: Welcome).
            arguments
                app
                page (1,1) string = "welcome"
            end
            % One help window: asked again, it comes forward on the new page.
            h = app.HelpWin;
            if ~isempty(h) && isvalid(h) && isgraphics(h.Fig)
                figure(h.Fig); h.go(page);
            else
                app.HelpWin = raman.app.ui.HelpWindow(app, page);
            end
        end

        function buildPlaceholder(app, stage, title, body)
            g = uigridlayout(app.Panels.(stage), [3 1]);
            g.RowHeight = {40, 'fit', '1x'};
            uilabel(g, Text=title, FontSize=17, FontWeight="bold");
            uilabel(g, Text=body, FontName="Consolas", ...
                FontColor=[0.35 0.35 0.4], VerticalAlignment="top");
        end

        function showStage(app, stage)
            app.ensureBuilt();
            app.selectStage(stage);
        end

        function selectStage(app, stage)
            %SELECTSTAGE  Bring a built stage to the front (showStage first
            %   makes sure every stage exists; launch uses this directly).
            for st = app.StageOrder
                app.Panels.(st).Visible = matlab.lang.OnOffSwitchState(st == stage);
            end
            if ~isempty(app.Rail), app.Rail.select(stage); end
            app.Stage = stage;
            app.scaleStage(stage);      % at the window's scale (quick if it is)
            app.refreshHeader();
            % A console filled while its panel was hidden has to be drawn
            % again now that the panel is on screen.
            app.refreshConsoles();
            stg = app.Stages.(stage);
            % The redraws put off while it was hidden. With a person at the
            % window the stage is shown first and its plots follow a moment
            % later, so a click on the rail answers at once; a script waits
            % for them, as before.
            if app.Interactive && ~isempty(stg.Stale) && ~app.Booting
                t = timer(StartDelay=0.03, ExecutionMode="singleShot", ...
                    TimerFcn=@(~,~) catchUpLater(app, stg), StopFcn=@(src,~) delete(src));
                start(t);
            else
                stg.catchUp();
            end
            stg.onShow();
        end

        function say(app, fmt, varargin)
            txt = RamanApp.tidyLine(sprintf(fmt, varargin{:}));
            app.showStatus(txt);
            app.note(txt, "");
            % Every action ends with a status line, which makes this the one
            % place that reliably sees the pipeline move on. refresh does
            % nothing unless what can be run has actually changed.
            if ~isempty(app.Cmd), app.Cmd.refresh(); end
            app.paintSoon();
        end

        function paintSoon(app)
            %PAINTSOON  Show the status line now, at most once a second.
            %   A drawnow lays out everything pending; several in one action
            %   (a load says three things in a row) did that work three
            %   times over. What is left is painted when the action ends.
            if app.LastPaint == 0 || toc(app.LastPaint) > 1
                drawnow limitrate
                app.LastPaint = tic;
            end
        end

        function note(app, text, folder)
            %NOTE  Add a line to the log, without disturbing the status line.
            arguments
                app
                text (1,1) string
                folder (1,1) string = ""
            end
            app.Events(end+1) = struct('When', datetime("now"), ...
                'Text', RamanApp.tidyLine(text), 'Folder', folder);
            if numel(app.Events) > 2000
                app.Events = app.Events(end-1500:end);
            end
            app.refreshConsoles();
        end

        function hint(app, fmt, varargin)
            %HINT  A status line that is guidance, not an event: it tells the
            %   user what they can do next and is not written to the log.
            app.showStatus(RamanApp.tidyLine(sprintf(fmt, varargin{:})));
            app.paintSoon();
        end

        function addConsole(app, c)
            %ADDCONSOLE  A stage's console asks to be kept up to date.
            app.Consoles{end+1} = c;
        end

        function refreshConsoles(app)
            %REFRESHCONSOLES  Every console in the window shows the same log.
            keep = true(1, numel(app.Consoles));
            for k = 1:numel(app.Consoles)
                c = app.Consoles{k};
                if ~isvalid(c) || ~c.alive()
                    keep(k) = false; continue    % its window has gone
                end
                c.refresh();
            end
            app.Consoles = app.Consoles(keep);
        end

        function wrote(app, folder, fmt, varargin)
            %WROTE  Say that something was written, and where.
            %
            %   The one call every save goes through, so the footer, the log
            %   and the status line can never disagree about what landed on
            %   disk. The folder becomes a link you can open.
            folder = string(folder);
            txt = RamanApp.tidyLine(sprintf(fmt, varargin{:}));
            app.showStatus(txt);
            app.note(txt, folder);
            if isfield(app.Ctrl, "savedLink") && isgraphics(app.Ctrl.savedLink)
                app.Ctrl.savedLink.Text = app.IO.shortPath(folder);
                app.Ctrl.savedLink.Tooltip = folder;
            end
            % The tree in the rail shows what just landed, and lights it.
            if ~isempty(app.ProjTree), app.ProjTree.later(); end
            if ~isempty(app.Cmd), app.Cmd.refresh(); end
            app.paintSoon();
        end

        function openLastFolder(app)
            %OPENLASTFOLDER  Open the folder the last save went to.
            f = app.lastFolder();
            if strlength(f) == 0 || ~isfolder(f)
                uialert(app.Fig, "Nothing has been written yet.", "No folder");
                return
            end
            app.IO.reveal(f);
        end

        function f = lastFolder(app)
            f = "";
            for k = numel(app.Events):-1:1
                if strlength(app.Events(k).Folder) > 0
                    f = app.Events(k).Folder; return
                end
            end
        end

        function showEvents(app)
            %SHOWEVENTS  The whole session, newest first, with its folders.
            T = app.eventTable();
            f = app.own(raman.app.ui.window(Name="Session log", ...
                Position=RamanApp.fitToScreen([900 620])));
            movegui(f, "center");
            g = uigridlayout(f, [3 1], Padding=[0 0 0 0], RowSpacing=0);
            g.RowHeight = {40, '1x', 46};
            head = uigridlayout(g, [1 2], Padding=[16 8 16 0], ColumnSpacing=10);
            head.ColumnWidth = {'1x', 'fit'};
            uilabel(head, Text="Session log", FontSize=15, FontWeight="bold");
            nSaved = nnz(strlength(T.Folder) > 0);
            uilabel(head, Text=sprintf("%d %s  ·  %d %s", height(T), ...
                raman.app.ui.Theme.plural(height(T), "event", "events"), nSaved, ...
                raman.app.ui.Theme.plural(nSaved, "save", "saves")), ...
                FontColor=raman.app.ui.Theme.colors().Muted);

            L = raman.app.ui.Timeline(g, Mode="log", OnOpen=@(d) app.openLogFolder(d));
            L.update(app.logEntries(T));

            b = uigridlayout(g, [1 4], Padding=[16 8 16 10], ColumnSpacing=8);
            b.ColumnWidth = {'1x', 110, 160, 90};
            uilabel(b, Text="");
            uibutton(b, Text="Copy", Tooltip="The log as text, to the clipboard", ...
                ButtonPushedFcn=@(~,~) clipboard("copy", L.text()));
            uibutton(b, Text="Copy to workspace", ...
                Tooltip="The log as a table, as ramanLog in the workspace", ...
                ButtonPushedFcn=@(~,~) assignin("base", "ramanLog", T));
            uibutton(b, Text="Close", ButtonPushedFcn=@(~,~) close(f));
            f.UserData = L;
        end

        function E = logEntries(app, T)
            %LOGENTRIES  The log's rows as Timeline entries: the first sentence
            %   as the title, the rest under it, a save's folder as a link.
            E = struct('time', {}, 'title', {}, 'chips', {}, 'detail', {}, ...
                'folder', {}, 'short', {}, 'kind', {});
            for k = 1:height(T)
                txt = strtrim(regexprep(T.Event(k), "\s{2,}", "  "));
                parts = regexp(txt, "^(.*?[.!?])\s+(\S.*)$", "tokens", "once");
                if isempty(parts), ttl = txt; det = ""; else, ttl = parts{1}; det = parts{2}; end
                ttl = regexprep(ttl, "\.$", "");
                folder = T.Folder(k); short = "";
                kind = "info";
                if strlength(folder) > 0
                    kind = "save"; short = app.IO.shortPath(folder);
                elseif contains(lower(txt), ["failed" "error" "could not" "cannot"])
                    kind = "bad";
                end
                E(end+1) = struct('time', T.Time(k), 'title', ttl, ...
                    'chips', struct('k', {}, 'v', {}, 'tip', {}), 'detail', det, ...
                    'folder', folder, 'short', short, 'kind', kind); %#ok<AGROW>
            end
        end

        function openLogFolder(app, f)
            %OPENLOGFOLDER  Open a folder named in the log.
            if strlength(f) == 0 || ~isfolder(f)
                uialert(app.Fig, "That folder is no longer there.", "No folder");
                return
            end
            app.IO.reveal(f);
        end

        function refreshSourcePickers(app)
            %REFRESHSOURCEPICKERS  Both places a dataset is chosen by name:
            %   the input of stage 2 and the data stage 3 fits.
            app.Stages.correct.refreshInputs();
            app.Stages.fit.refreshFitSources();
        end

        function T = eventTable(app)
            %EVENTTABLE  The log as a table, newest first.
            if isempty(app.Events)
                T = table(string.empty(0,1), string.empty(0,1), string.empty(0,1), ...
                    VariableNames=["Time" "Event" "Folder"]);
                return
            end
            e = app.Events(end:-1:1);
            when = string([e.When], "HH:mm:ss");
            T = table(when(:), string({e.Text})', string({e.Folder})', ...
                VariableNames=["Time" "Event" "Folder"]);
        end

    end

    % =====================================================================
    %  The facade
    %
    %  One line per action, forwarding to the module that implements it. This
    %  is the surface the window's callbacks, the tests and your own scripts
    %  use, and keeping it here means none of them has to know which class
    %  grew which method.
    % =====================================================================
    methods
        function varargout = addTerm(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.addTerm(varargin{:});
        end
        function varargout = applyAutoModel(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.applyAutoModel(varargin{:});
        end
        function varargout = applyRules(app, varargin)
            [varargout{1:nargout}] = app.Stages.data.applyRules(varargin{:});
        end
        function varargout = applySession(app, varargin)
            [varargout{1:nargout}] = app.IO.applySession(varargin{:});
        end
        function varargout = armRangePick(app, varargin)
            [varargout{1:nargout}] = app.RangeUI.armRangePick(varargin{:});
        end
        function varargout = refreshTrendList(app, varargin)
            [varargout{1:nargout}] = app.Stages.physics.refreshTrendList(varargin{:});
        end
        function varargout = showCustomTrend(app, varargin)
            [varargout{1:nargout}] = app.Stages.physics.showCustomTrend(varargin{:});
        end
        function varargout = fillPicker(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.fillPicker(varargin{:});
        end
        function varargout = pickerFor(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.pickerFor(varargin{:});
        end
        function varargout = attachPeakDrag(app, varargin)
            [varargout{1:nargout}] = app.PeakUI.attach(varargin{:});
        end
        function varargout = beginPeakDrag(app, varargin)
            [varargout{1:nargout}] = app.PeakUI.begin(varargin{:});
        end
        function varargout = movePeakDrag(app, varargin)
            [varargout{1:nargout}] = app.PeakUI.move(varargin{:});
        end
        function varargout = endPeakDrag(app, varargin)
            [varargout{1:nargout}] = app.PeakUI.finish(varargin{:});
        end
        function varargout = attachRange(app, varargin)
            [varargout{1:nargout}] = app.RangeUI.attachRange(varargin{:});
        end
        function varargout = axisToBound(app, varargin)
            [varargout{1:nargout}] = app.Bounds.axisToBound(varargin{:});
        end
        function varargout = baselineAt(app, varargin)
            [varargout{1:nargout}] = app.Bounds.baselineAt(varargin{:});
        end
        function varargout = batchProgress(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.batchProgress(varargin{:});
        end
        function varargout = beginBoundDrag(app, varargin)
            [varargout{1:nargout}] = app.Bounds.beginBoundDrag(varargin{:});
        end
        function varargout = beginRangePick(app, varargin)
            [varargout{1:nargout}] = app.RangeUI.beginRangePick(varargin{:});
        end
        function varargout = boundLabel(app, varargin)
            [varargout{1:nargout}] = app.Bounds.boundLabel(varargin{:});
        end
        function varargout = boundToAxis(app, varargin)
            [varargout{1:nargout}] = app.Bounds.boundToAxis(varargin{:});
        end
        function varargout = buildCorrectStage(app, varargin)
            [varargout{1:nargout}] = app.Stages.correct.build(varargin{:});
        end
        function varargout = buildDataStage(app, varargin)
            [varargout{1:nargout}] = app.Stages.data.build(varargin{:});
        end
        function varargout = buildFiguresStage(app, varargin)
            [varargout{1:nargout}] = app.Stages.figures.build(varargin{:});
        end
        function varargout = buildFitStage(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.build(varargin{:});
        end
        function varargout = buildPeaksStage(app, varargin)
            [varargout{1:nargout}] = app.Stages.peaks.build(varargin{:});
        end
        function varargout = buildPhysicsStage(app, varargin)
            [varargout{1:nargout}] = app.Stages.physics.build(varargin{:});
        end
        function varargout = clampBound(app, varargin)
            [varargout{1:nargout}] = app.Bounds.clampBound(varargin{:});
        end
        function varargout = clearModel(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.clearModel(varargin{:});
        end
        function varargout = customComponent(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.customComponent(varargin{:});
        end
        function varargout = doAutoModel(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.doAutoModel(varargin{:});
        end
        function varargout = doCorrect(app, varargin)
            [varargout{1:nargout}] = app.Stages.correct.doCorrect(varargin{:});
        end
        function varargout = doFit(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.doFit(varargin{:});
        end
        function varargout = doFitAll(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.doFitAll(varargin{:});
        end
        function varargout = doPhysics(app, varargin)
            [varargout{1:nargout}] = app.Stages.physics.doPhysics(varargin{:});
        end
        function varargout = doResetCorrections(app, varargin)
            [varargout{1:nargout}] = app.Stages.correct.doResetCorrections(varargin{:});
        end
        function varargout = doScan(app, varargin)
            [varargout{1:nargout}] = app.Stages.data.doScan(varargin{:});
        end
        function varargout = doTrack(app, varargin)
            [varargout{1:nargout}] = app.Stages.peaks.doTrack(varargin{:});
        end
        function varargout = drawBoundHandles(app, varargin)
            [varargout{1:nargout}] = app.Bounds.drawBoundHandles(varargin{:});
        end
        function varargout = drawFigure(app, varargin)
            [varargout{1:nargout}] = app.Stages.figures.drawFigure(varargin{:});
        end
        function varargout = drawRangeEdges(app, varargin)
            [varargout{1:nargout}] = app.RangeUI.drawRangeEdges(varargin{:});
        end
        function varargout = endBoundDrag(app, varargin)
            [varargout{1:nargout}] = app.Bounds.endBoundDrag(varargin{:});
        end
        function varargout = endRangePick(app, varargin)
            [varargout{1:nargout}] = app.RangeUI.endRangePick(varargin{:});
        end
        function varargout = excludeSelected(app, varargin)
            [varargout{1:nargout}] = app.Stages.peaks.excludeSelected(varargin{:});
        end
        function varargout = exportFigure(app, varargin)
            [varargout{1:nargout}] = app.Stages.figures.exportFigure(varargin{:});
        end
        function varargout = exportFigureWindow(app, varargin)
            [varargout{1:nargout}] = app.Stages.figures.exportFigureWindow(varargin{:});
        end
        function varargout = exportFits(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.exportFits(varargin{:});
        end
        function varargout = exportPhysics(app, varargin)
            [varargout{1:nargout}] = app.Stages.physics.exportPhysics(varargin{:});
        end
        function varargout = exportTracks(app, varargin)
            [varargout{1:nargout}] = app.Stages.peaks.exportTracks(varargin{:});
        end
        function varargout = figureNotes(app, varargin)
            [varargout{1:nargout}] = app.Stages.figures.figureNotes(varargin{:});
        end
        function varargout = figureSection(app, varargin)
            [varargout{1:nargout}] = app.Stages.figures.figureSection(varargin{:});
        end
        function varargout = figureSelection(app, varargin)
            [varargout{1:nargout}] = app.Stages.figures.figureSelection(varargin{:});
        end
        function varargout = fillParamGrid(app, varargin)
            [varargout{1:nargout}] = app.Grid.fillParamGrid(varargin{:});
        end
        function varargout = fitData(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.fitData(varargin{:});
        end
        function varargout = fitFullRange(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.fitFullRange(varargin{:});
        end
        function varargout = fitIndex(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.fitIndex(varargin{:});
        end
        function varargout = fitRange(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.fitRange(varargin{:});
        end
        function varargout = fitSpectrumNow(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.fitSpectrumNow(varargin{:});
        end
        function varargout = fitStandard(app, varargin)
            [varargout{1:nargout}] = app.Stages.correct.fitStandard(varargin{:});
        end
        function varargout = fitsToWorkspace(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.fitsToWorkspace(varargin{:});
        end
        function varargout = includeAll(app, varargin)
            [varargout{1:nargout}] = app.Stages.peaks.includeAll(varargin{:});
        end
        function varargout = includedIndices(app, varargin)
            [varargout{1:nargout}] = app.Stages.data.includedIndices(varargin{:});
        end
        function varargout = loadExternal(app, varargin)
            [varargout{1:nargout}] = app.Stages.physics.loadExternal(varargin{:});
        end
        function varargout = makeBoundHandle(app, varargin)
            [varargout{1:nargout}] = app.Bounds.makeBoundHandle(varargin{:});
        end
        function varargout = makeParamGrid(app, varargin)
            [varargout{1:nargout}] = app.Grid.makeParamGrid(varargin{:});
        end
        function varargout = mergeStruct(app, varargin)
            [varargout{1:nargout}] = app.Bounds.mergeStruct(varargin{:});
        end
        function varargout = moveBoundHandle(app, varargin)
            [varargout{1:nargout}] = app.Bounds.moveBoundHandle(varargin{:});
        end
        function varargout = newProject(app, varargin)
            [varargout{1:nargout}] = app.IO.newProject(varargin{:});
        end
        function varargout = normalizedSet(app, varargin)
            [varargout{1:nargout}] = app.IO.normalizedSet(varargin{:});
        end
        function varargout = numText(app, varargin)
            [varargout{1:nargout}] = app.Grid.numText(varargin{:});
        end
        function varargout = offerSession(app, varargin)
            [varargout{1:nargout}] = app.IO.offerSession(varargin{:});
        end
        function varargout = omega0FromShift(app, varargin)
            [varargout{1:nargout}] = app.Stages.physics.omega0FromShift(varargin{:});
        end
        function varargout = onBoundDragMove(app, varargin)
            [varargout{1:nargout}] = app.Bounds.onBoundDragMove(varargin{:});
        end
        function varargout = onFiguresAxesClick(app, varargin)
            [varargout{1:nargout}] = app.Stages.figures.onFiguresAxesClick(varargin{:});
        end
        function varargout = onFitAxesClick(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.onFitAxesClick(varargin{:});
        end
        function varargout = onFitSourceChanged(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.onFitSourceChanged(varargin{:});
        end
        function varargout = onFitSpectrumChanged(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.onFitSpectrumChanged(varargin{:});
        end
        function varargout = onParamEdit(app, varargin)
            [varargout{1:nargout}] = app.Grid.onParamEdit(varargin{:});
        end
        function varargout = onParamSelect(app, varargin)
            [varargout{1:nargout}] = app.Grid.onParamSelect(varargin{:});
        end
        function varargout = onRangePickMove(app, varargin)
            [varargout{1:nargout}] = app.RangeUI.onRangePickMove(varargin{:});
        end
        function varargout = onSelectSpectrum(app, varargin)
            [varargout{1:nargout}] = app.Stages.data.onSelectSpectrum(varargin{:});
        end
        function varargout = onTrackEdit(app, varargin)
            [varargout{1:nargout}] = app.Stages.peaks.onTrackEdit(varargin{:});
        end
        function varargout = openProject(app, varargin)
            [varargout{1:nargout}] = app.IO.openProject(varargin{:});
        end
        function varargout = paramGrid(app, varargin)
            [varargout{1:nargout}] = app.Grid.paramGrid(varargin{:});
        end
        function varargout = paramRole(app, varargin)
            [varargout{1:nargout}] = app.Bounds.paramRole(varargin{:});
        end
        function varargout = parseNum(app, varargin)
            [varargout{1:nargout}] = app.Grid.parseNum(varargin{:});
        end
        function varargout = physicsFullRange(app, varargin)
            [varargout{1:nargout}] = app.Stages.physics.physicsFullRange(varargin{:});
        end
        function varargout = physicsSource(app, varargin)
            [varargout{1:nargout}] = app.Stages.physics.physicsSource(varargin{:});
        end
        function varargout = physicsToWorkspace(app, varargin)
            [varargout{1:nargout}] = app.Stages.physics.physicsToWorkspace(varargin{:});
        end
        function varargout = pickFolder(app, varargin)
            [varargout{1:nargout}] = app.Stages.data.pickFolder(varargin{:});
        end
        function varargout = pickFolderFor(app, varargin)
            [varargout{1:nargout}] = app.IO.pickFolderFor(varargin{:});
        end
        function varargout = pickSourceFolder(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.pickSourceFolder(varargin{:});
        end
        function varargout = pickRef(app, varargin)
            [varargout{1:nargout}] = app.Stages.data.pickRef(varargin{:});
        end
        function varargout = plotBeforeAfter(app, varargin)
            [varargout{1:nargout}] = app.Stages.correct.plotBeforeAfter(varargin{:});
        end
        function varargout = plotPhysics(app, varargin)
            [varargout{1:nargout}] = app.Stages.physics.plotPhysics(varargin{:});
        end
        function varargout = plotWeight(app, varargin)
            [varargout{1:nargout}] = app.Stages.physics.plotWeight(varargin{:});
        end
        function varargout = popOutFigure(app, varargin)
            [varargout{1:nargout}] = app.Stages.figures.popOutFigure(varargin{:});
        end
        function varargout = popOutFit(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.popOutFit(varargin{:});
        end
        function varargout = rangePickArmed(app, varargin)
            [varargout{1:nargout}] = app.RangeUI.rangePickArmed(varargin{:});
        end
        function varargout = readyToSave(app, varargin)
            [varargout{1:nargout}] = app.IO.readyToSave(varargin{:});
        end
        function varargout = refreshComponentList(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.refreshComponentList(varargin{:});
        end
        function varargout = refreshDataPlot(app, varargin)
            [varargout{1:nargout}] = app.Stages.data.refreshDataPlot(varargin{:});
        end
        function varargout = refreshFitPlot(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.refreshFitPlot(varargin{:});
        end
        function varargout = refreshFitSpectra(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.refreshFitSpectra(varargin{:});
        end
        function varargout = refreshFitSources(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.refreshFitSources(varargin{:});
        end
        function varargout = refreshParamTable(app, varargin)
            [varargout{1:nargout}] = app.Grid.refreshParamTable(varargin{:});
        end
        function varargout = refreshProjectBar(app, varargin)
            [varargout{1:nargout}] = app.IO.refreshProjectBar(varargin{:});
        end
        function varargout = refreshTrackControls(app, varargin)
            [varargout{1:nargout}] = app.Stages.peaks.refreshTrackControls(varargin{:});
        end
        function varargout = refreshTrackPlot(app, varargin)
            [varargout{1:nargout}] = app.Stages.peaks.refreshTrackPlot(varargin{:});
        end
        function varargout = refreshTrackTable(app, varargin)
            [varargout{1:nargout}] = app.Stages.peaks.refreshTrackTable(varargin{:});
        end
        function varargout = removeTerm(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.removeTerm(varargin{:});
        end
        function varargout = reportPhysics(app, varargin)
            [varargout{1:nargout}] = app.Stages.physics.reportPhysics(varargin{:});
        end
        function varargout = reportWeight(app, varargin)
            [varargout{1:nargout}] = app.Stages.physics.reportWeight(varargin{:});
        end
        function varargout = requireWorking(app, varargin)
            [varargout{1:nargout}] = app.Stages.figures.requireWorking(varargin{:});
        end
        function varargout = resetModelValues(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.resetModelValues(varargin{:});
        end
        function varargout = runRecipe(app, varargin)
            [varargout{1:nargout}] = app.Stages.figures.runRecipe(varargin{:});
        end
        function varargout = saveCorrectionStep(app, varargin)
            [varargout{1:nargout}] = app.IO.saveCorrectionStep(varargin{:});
        end
        function varargout = saveCorrectionsToProject(app, varargin)
            [varargout{1:nargout}] = app.IO.saveCorrectionsToProject(varargin{:});
        end
        function varargout = saveFitsToProject(app, varargin)
            [varargout{1:nargout}] = app.IO.saveFitsToProject(varargin{:});
        end
        function varargout = savePhysicsToProject(app, varargin)
            [varargout{1:nargout}] = app.IO.savePhysicsToProject(varargin{:});
        end
        function varargout = saveRawToProject(app, varargin)
            [varargout{1:nargout}] = app.IO.saveRawToProject(varargin{:});
        end
        function varargout = saveRawVariant(app, varargin)
            [varargout{1:nargout}] = app.IO.saveRawVariant(varargin{:});
        end
        function varargout = saveConditionsToProject(app, varargin)
            [varargout{1:nargout}] = app.IO.saveConditionsToProject(varargin{:});
        end
        function varargout = saveReferencesToProject(app, varargin)
            [varargout{1:nargout}] = app.IO.saveReferencesToProject(varargin{:});
        end
        function varargout = saveSession(app, varargin)
            [varargout{1:nargout}] = app.IO.saveSession(varargin{:});
        end
        function varargout = saveTracksToProject(app, varargin)
            [varargout{1:nargout}] = app.IO.saveTracksToProject(varargin{:});
        end
        function varargout = seedFromData(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.seedFromData(varargin{:});
        end
        function varargout = selectParamRow(app, varargin)
            [varargout{1:nargout}] = app.Grid.selectParamRow(varargin{:});
        end
        function varargout = selectedParamName(app, varargin)
            [varargout{1:nargout}] = app.Grid.selectedParamName(varargin{:});
        end
        function varargout = selectedTerm(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.selectedTerm(varargin{:});
        end
        function varargout = selectedTermIndex(app, varargin)
            [varargout{1:nargout}] = app.Grid.selectedTermIndex(varargin{:});
        end
        function varargout = sessionSettings(app, varargin)
            [varargout{1:nargout}] = app.IO.sessionSettings(varargin{:});
        end
        function varargout = setRange(app, varargin)
            [varargout{1:nargout}] = app.RangeUI.setRange(varargin{:});
        end
        function varargout = showArchives(app, varargin)
            [varargout{1:nargout}] = app.IO.showArchives(varargin{:});
        end
        function varargout = showCalibration(app, varargin)
            [varargout{1:nargout}] = app.Stages.correct.showCalibration(varargin{:});
        end
        function varargout = showConditions(app, varargin)
            [varargout{1:nargout}] = app.Stages.data.showConditions(varargin{:});
        end
        function varargout = showCorrelation(app, varargin)
            [varargout{1:nargout}] = app.Stages.physics.showCorrelation(varargin{:});
        end
        function varargout = showCustomComponent(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.showCustomComponent(varargin{:});
        end
        function varargout = showFitResults(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.showFitResults(varargin{:});
        end
        function varargout = showMetaTable(app, varargin)
            [varargout{1:nargout}] = app.Stages.data.showMetaTable(varargin{:});
        end
        function varargout = showProvenance(app, varargin)
            [varargout{1:nargout}] = app.Stages.correct.showProvenance(varargin{:});
        end
        function varargout = showRules(app, varargin)
            [varargout{1:nargout}] = app.Stages.data.showRules(varargin{:});
        end
        function backupNow(app)
            %BACKUPNOW  File > Back up now: the recovery backup, at once.
            if isempty(app.Recovery) || ~isvalid(app.Recovery)
                app.Recovery = raman.app.Recovery(app);
                app.Recovery.useFolder(app.Recovery.folderFor());
            end
            app.Recovery.backupNow();
        end

        function setAutoSave(app, v)
            %SETAUTOSAVE  Each stage writes its output as it runs, or not.
            %   The person's choice, kept between sessions.
            app.AutoSave = logical(v);
            raman.app.Prefs.set("AutoSave", logical(v));
            app.showAutoSave();
            app.say("Auto save %s.", ifelse(app.AutoSave, "on: each stage saves as it runs", ...
                "off: use Save (Ctrl+S) to write into the project"));
        end

        function showAutoSave(app)
            if ~isfield(app.Ctrl, "autoLink") || ~isgraphics(app.Ctrl.autoLink), return, end
            app.Ctrl.autoLink.Text = "Auto save: " + ifelse(app.AutoSave, "on", "off");
            app.Ctrl.autoLink.Tooltip = ifelse(app.AutoSave, ...
                "Each stage writes its output into the project as it runs. Click to turn off.", ...
                "Nothing is written until you Save (Ctrl+S). Click to turn on.") + ...
                " A recovery backup is kept either way.";
        end

        function saveAll(app)
            %SAVEALL  Save: everything into the project now; the spectra,
            %   the corrections, the model and fits, the final set, the
            %   snapshots, the fit tree and the window's settings, and a
            %   recovery backup.
            if isempty(app.Project)
                c = uiconfirm(app.Fig, "There is no project to save into yet.", "Save", ...
                    Options=["New project...", "Cancel"], DefaultOption=1, CancelOption=2);
                if c ~= "New project...", return, end
                app.newProject();
                if isempty(app.Project), return, end
            end
            d = uiprogressdlg(app.Fig, Title="Saving", Indeterminate="on");
            c = onCleanup(@() close(d));
            IO = app.IO;
            steps = {
                "Spectra",      @() ifSome(app.Raw, @() IO.saveRawToProject())
                "Corrections",  @() ifSome(app.Stages.correct.Steps, ...
                                    @() app.saveCorrectionsToProject(app.Stages.correct.Steps, app.Working))
                "Model",        @() IO.saveModelToProject()
                "Fits",         @() ifSome(app.Fits, @() app.saveFitsToProject())
                "Final set",    @() ifSome(app.FinalFits, @() IO.saveFinalFits())
                "Snapshots",    @() IO.saveSnapshots()
                "Fit tree",     @() saveTree()
                "Settings",     @() app.saveSession()};
            failed = strings(1, 0);
            for i = 1:size(steps, 1)
                d.Message = steps{i, 1} + "...";
                try, steps{i, 2}(); catch, failed(end+1) = steps{i, 1}; end %#ok<AGROW>
            end
            if ~isempty(app.Recovery) && isvalid(app.Recovery), app.Recovery.backupNow(Quiet=true); end
            clear c
            if isempty(failed)
                app.wrote(app.Project.Root, "Saved everything into the project.");
            else
                app.say("Saved, except: %s.", strjoin(failed, ", "));
            end
            function saveTree()
                fs = app.Stages.fit;
                for B = reshape(fs.Branches, 1, []), fs.saveBranch(B.Name); end
                fs.saveBranch("");
            end
            function ifSome(x, f)
                if ~isempty(x), f(); end
            end
        end

        function undo(app)
            %UNDO  Ctrl+Z: the model as it was before the last change.
            app.stepHistory(-1);
        end

        function redo(app)
            %REDO  Ctrl+Y: the change Ctrl+Z took back.
            app.stepHistory(+1);
        end

        function remember(app, label, get, set)
            %REMEMBER  One global history for every window: a change about to
            %   be made to something other than the fit model (the background
            %   tool's model, its points, ...) is recorded here, so Ctrl+Z in
            %   any window takes back the last change made in any of them.
            %   GET() returns that thing's state now; SET(state) puts a state
            %   back. Call it just before the change.
            e = struct('label', string(label), 'get', get, 'set', set, 'state', []);
            try, e.state = get(); catch, return, end
            app.UndoStack{end+1} = e;
            if numel(app.UndoStack) > 100, app.UndoStack(1) = []; end
            app.RedoStack = {};
        end

        function stepHistory(app, d)
            if d < 0, from = "UndoStack"; to = "RedoStack"; what = "Undo";
            else, from = "RedoStack"; to = "UndoStack"; what = "Redo"; end
            % Another window's step (REMEMBER): its state back. One whose
            % window has closed since is gone, and the step before it is
            % taken instead.
            while ~isempty(app.(from)) && isstruct(app.(from){end})
                e = app.(from){end}; app.(from)(end) = [];
                try
                    cur = e.get();
                catch
                    continue
                end
                back = e; back.state = cur;
                app.(to){end+1} = back;
                e.set(e.state);
                app.say("%s: %s.", what, e.label);
                return
            end
            if isempty(app.(from))
                app.say("Nothing to %s.", lower(what)); return
            end
            app.(to){end+1} = app.Model;
            M = app.(from){end}; app.(from)(end) = [];
            app.Restoring = true;
            try
                app.Model = M;
            catch ME
                app.Restoring = false; rethrow(ME)
            end
            app.Restoring = false;
            app.FitResult = [];          % a fit belongs to the model it was made with
            app.refreshParamTable();
            try, app.Stages.fit.refreshFitPlot(); catch, end
            app.LastPush = uint64(0);
            app.say("%s: %d terms, %d parameters.", what, M.nTerms, M.nParams);
        end

        function varargout = showStructure(app, varargin)
            [varargout{1:nargout}] = app.IO.showStructure(varargin{:});
        end
        function varargout = sourceSet(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.sourceSet(varargin{:});
        end
        function varargout = splitParams(app, varargin)
            [varargout{1:nargout}] = app.Grid.splitParams(varargin{:});
        end
        function varargout = termCentre(app, varargin)
            [varargout{1:nargout}] = app.Bounds.termCentre(varargin{:});
        end
        function varargout = tracksToWorkspace(app, varargin)
            [varargout{1:nargout}] = app.Stages.peaks.tracksToWorkspace(varargin{:});
        end
        function varargout = updateFigureControls(app, varargin)
            [varargout{1:nargout}] = app.Stages.figures.updateFigureControls(varargin{:});
        end
        function varargout = updateFitSummary(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.updateFitSummary(varargin{:});
        end
        function varargout = updatePhysicsControls(app, varargin)
            [varargout{1:nargout}] = app.Stages.physics.updatePhysicsControls(varargin{:});
        end
        function varargout = updateTrackSummary(app, varargin)
            [varargout{1:nargout}] = app.Stages.peaks.updateTrackSummary(varargin{:});
        end
        function varargout = updateTrendPlot(app, varargin)
            [varargout{1:nargout}] = app.Stages.fit.updateTrendPlot(varargin{:});
        end
    end
end

function warm(app, tm)
% The start-up warm-up, run once by a timer; quiet whatever happens.
stop(tm); delete(tm);
if ~isvalid(app), return, end
try, app.warmUp(); catch, end
end

function openChosen(app, tm, root, create)
% The project the start screen chose, opened once the window is up.
stop(tm); delete(tm);
if ~isvalid(app) || ~isgraphics(app.Fig), return, end
try
    if create, app.newProject(root); else, app.openProject(root); end
catch ME
    uialert(app.Fig, ME.message, "Could not open the project");
end
end

function v = ifelse(c, a, b)
if c, v = a; else, v = b; end
end

function catchUpLater(app, stg)
% A stage's put-off redraws, once it is on screen. Moved on already: they
% stay put off until it is shown again.
if ~isvalid(app) || ~isgraphics(app.Fig) || ~isvalid(stg), return, end
if app.Stage ~= stg.key(), return, end
try, stg.catchUp(); catch ME, app.note("redraw: " + ME.message, ""); end
end

function firstTour(app)
% The quick tour, the first time RamanSuite is opened, and never again
% unless asked for (Help > Quick tour).
if ~isvalid(app) || ~isgraphics(app.Fig), return, end
raman.app.Prefs.set("TourSeen", true);
try, raman.app.ui.QuickTour(app); catch, end
end

function offerRecovery(app, tm)
% Opened without a project: the last no-project session's backup, if it
% ended without closing.
stop(tm); delete(tm);
if ~isvalid(app) || ~isgraphics(app.Fig) || isempty(app.Recovery), return, end
if isempty(app.Project), app.Recovery.offerRestore(); end
end

function askProject(app, tm)
% The start-up project question, once. Skipped if a project is already open.
stop(tm); delete(tm);
if ~isvalid(app) || ~isgraphics(app.Fig) || ~isempty(app.Project), return, end
try
    raman.app.ui.StartDialog(app);
catch ME
    warning("raman:app:startDialog", "Could not ask for a project: %s", ME.message);
end
end

function buildLater(app)
% The background stage build, one tick. A plain function so a window closed
% while it waited is simply skipped (a method call on it would fail first).
if isvalid(app), app.buildNext(); end
end
