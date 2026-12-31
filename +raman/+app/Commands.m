classdef Commands < handle
%COMMANDS  The application's command surface: the menu bar and the keyboard.
%
%   Every action the window offers outside a stage's own panel is declared
%   once, in TABLE, and both the menus and the shortcuts are generated from
%   that one declaration. Adding a command means adding a row; it then appears
%   in the right menu, gets its shortcut, and greys itself out until the
%   pipeline has produced whatever it needs.
%
%   There is deliberately no toolbar. Every command here that acts on a stage
%   already has a button on that stage, and a button in two places is a button
%   that has to be kept in step in two places. What the top of the window would
%   have spent on duplicates goes to the work instead.
%
%   A row is:
%
%       Id       short name, unique
%       Menu     which menu it belongs under, "" to keep it off the menu bar
%       Label    what it is called
%       Key      shortcut, e.g. "ctrl+o" or "f5", "" for none
%       Needs    what must exist before it can run; see CANRUN
%       Fcn      what it does
%
%   See also RamanApp, raman.app.Prefs

    properties
        App                     % the RamanApp this belongs to
        Table   struct = struct([])
        Items   = struct()      % uimenu per command id
        Recent                  % the File > Recent projects submenu
        Context                 % the "6 spectra  4 terms" label on the status bar
        LastState = []          % so refresh only touches what changed
    end

    methods
        function obj = Commands(app)
            obj.App = app;
            obj.Table = obj.table();
        end

        % -----------------------------------------------------------------
        function C = table(obj)
            %TABLE  Every command, once.
            app = obj.App;
            row = @(id, menu, label, key, needs, fcn) struct( ...
                'Id', id, 'Menu', menu, 'Label', label, 'Key', key, ...
                'Needs', needs, 'Fcn', fcn);
            C = [ ...
                row("newProject",  "File", "New project...",         "ctrl+n", "",        @() app.newProject()); ...
                row("openProject", "File", "Open project...",        "ctrl+o", "",        @() app.openProject()); ...
                % Back to the start screen: Continue, the recent projects,
                % Open and New. A second project opens in its own window.
                row("startScreen", "File", "Start screen...",        "",       "",        @() raman.app.ui.StartDialog(app)); ...
                row("saveSession", "File", "Save",                   "ctrl+s", "",        @() app.saveAll()); ...
                row("backup",      "File", "Back up now",            "",       "",        @() app.backupNow()); ...
                row("structure",   "File", "Show project structure", "",       "project", @() app.showStructure()); ...
                row("quit",        "File", "Close window",           "ctrl+w", "",        @() delete(app)); ...
                ...
                row("undo",        "Edit", "Undo",                   "ctrl+z", "",        @() app.undo()); ...
                row("redo",        "Edit", "Redo",                   "ctrl+y", "",        @() app.redo()); ...
                row("prefs",       "Edit", "Settings...",            "",       "",        @() obj.showPreferences()); ...
                row("hardware",    "Edit", "Hardware and speed...",  "",       "",        @() app.showPerformance()); ...
                % Under construction: hidden from the menu (Menu "") until finished
                row("habits",      "", "What it has learned...", "",       "",        @() app.Habits.show()); ...
                row("forget",      "Edit", "Forget recent projects", "",       "",        @() obj.forgetRecent()); ...
                row("rail",        "Edit", "Hide or show the sidebar", "ctrl+b", "",      @() app.toggleRail()); ...
                ...
                % The Data cleaning menu is hidden for now (Menu ""): the commands
                % and the cleaning window stay. Put "Data cleaning" back in
                % these five rows to show the menu again.
                row("cosmic",      "", "Remove cosmic rays...", "",   "raw",     @() app.Clean.open("cosmic")); ...
                row("stitch",      "", "Stitch spectra...",     "",   "raw",     @() app.Clean.open("stitch")); ...
                row("deletePts",   "", "Delete points...",      "",   "raw",     @() app.Clean.open("delete")); ...
                row("undoClean",   "", "Undo the last cleaning", "", "raw",   @() app.Clean.undo()); ...
                row("provenance",  "", "What was done to the data...", "", "working", @() app.showProvenance()); ...
                ...
                % Keys only: each stage has these as buttons, so the menu bar
                % does not repeat them.
                row("stageData",    "", "1  Data",         "ctrl+1", "",        @() app.showStage("data")); ...
                row("stageCorrect", "", "2  Correct",      "ctrl+2", "",        @() app.showStage("correct")); ...
                row("stageFit",     "", "3  Fit",          "ctrl+3", "",        @() app.showStage("fit")); ...
                row("stagePeaks",   "", "4  Peaks",        "ctrl+4", "",        @() app.showStage("peaks")); ...
                row("stagePhysics", "", "5  Physics",      "ctrl+5", "",        @() app.showStage("physics")); ...
                row("stageFigures", "", "6  Figures",      "ctrl+6", "",        @() app.showStage("figures")); ...
                row("stageReport",  "", "7  Report",       "ctrl+7", "",        @() app.showStage("report")); ...
                row("fit",          "", "Fit this spectrum", "f5",     "model",   @() app.doFit()); ...
                row("fitAll",       "", "Fit all",           "shift+f5", "model", @() app.doFitAll()); ...
                % Whatever the Fit stage shows, a project's saved folder
                % counts as much as data run through stage 2, so no "Needs".
                row("prevSpectrum", "", "Previous spectrum (Fit)", "leftarrow",  "", @() obj.stepSpectrum(-1)); ...
                row("nextSpectrum", "", "Next spectrum (Fit)",     "rightarrow", "", @() obj.stepSpectrum(+1)); ...
                row("prevSpectrum2", "", "Previous spectrum (Fit)", "ctrl+leftarrow",  "", @() obj.stepSpectrum(-1)); ...
                row("nextSpectrum2", "", "Next spectrum (Fit)",     "ctrl+rightarrow", "", @() obj.stepSpectrum(+1)); ...
                row("deleteTerm",   "", "Remove the selected term (Fit)", "delete", "", @() obj.deleteSelected()); ...
                row("draw",         "", "Draw the figure",   "ctrl+d", "working", @() app.drawFigure()); ...
                row("export",       "", "Save the figure",   "ctrl+e", "figure",  @() app.exportFigure()); ...
                ...
                row("help",     "Help", "Help contents",    "f1", "", @() app.showHelp()); ...
                row("tour",     "Help", "Quick tour",       "", "", @() raman.app.ui.QuickTour(app)); ...
                row("guide",    "Help", "User guide (PDF)", "", "", @() obj.showGuide()); ...
                row("keys",     "Help", "Keyboard shortcuts", "", "", @() obj.showShortcuts()); ...
                row("home",     "Help", "RamanSuite home page", "", "", @() obj.openHome()); ...
                row("report",   "Help", "Report a problem...", "", "", @() obj.reportProblem()); ...
                row("updates",  "Help", "Check for updates...", "", "", @() obj.checkUpdates()); ...
                row("about",    "Help", "About RamanSuite", "", "", @() obj.showAbout())];
        end

        % -----------------------------------------------------------------
        function build(obj)
            %BUILD  The menu bar, from the table.
            app = obj.App;
            menus = unique(string({obj.Table.Menu}), "stable");
            menus = menus(strlength(menus) > 0);
            parent = struct();
            for m = menus
                % Padded, because a menu bar draws its titles hard against
                % each other and File Edit View Analysis reads as one word.
                parent.(matlab.lang.makeValidName(m)) = uimenu(app.Fig, Text="  " + m + "  ");
            end
            for k = 1:numel(obj.Table)
                c = obj.Table(k);
                if strlength(c.Menu) == 0, continue, end
                txt = c.Label;
                if strlength(c.Key) > 0
                    txt = txt + "   (" + obj.keyLabel(c.Key) + ")";
                end
                obj.Items.(c.Id) = uimenu(parent.(matlab.lang.makeValidName(c.Menu)), Text=txt, ...
                    MenuSelectedFcn=obj.run(c));
            end
            % Separators where one group of commands ends and the next begins.
            obj.separate("quit"); obj.separate("undoClean"); obj.separate("prefs");
            obj.separate("provenance"); obj.separate("forget"); obj.separate("rail");
            obj.separate("home"); obj.separate("updates"); obj.separate("about");

            obj.Recent = uimenu(parent.File, Text="Recent projects", ...
                Separator="on");
            obj.refreshRecent();

            app.Fig.WindowKeyPressFcn = @(~,ev) obj.onKey(ev);
        end

        % -----------------------------------------------------------------
        function refresh(obj)
            %REFRESH  Grey out what cannot run yet, and say where we are.
            %   Called after every status message, so it does nothing at all
            %   unless something actually changed.
            state = arrayfun(@(c) obj.canRun(c.Needs), obj.Table);
            if isequal(state, obj.LastState)
                obj.setContext(); return
            end
            obj.LastState = state;
            for k = 1:numel(obj.Table)
                id = obj.Table(k).Id;
                on = matlab.lang.OnOffSwitchState(state(k));
                if isfield(obj.Items, id) && isvalid(obj.Items.(id))
                    obj.Items.(id).Enable = on;
                end
            end
            obj.setContext();
        end

        function s = count(~, n, one, many)
            %COUNT  "1 spectrum", "6 spectra".
            if n == 1, s = sprintf("%d %s", n, one); else, s = sprintf("%d %s", n, many); end
        end

        function tf = canRun(obj, needs)
            %CANRUN  Has the pipeline produced what this command works on?
            app = obj.App;
            switch string(needs)
                case "",        tf = true;
                case "raw",     tf = ~isempty(app.Raw);
                case "working", tf = ~isempty(app.Working);
                case "model",   tf = ~isempty(app.Working) && app.Model.nTerms > 0;
                case "fits",    tf = ~isempty(app.Fits);
                case "tracks",  tf = ~isempty(app.Tracks);
                case "figure",  tf = ~isempty(app.FigData);
                case "project", tf = ~isempty(app.Project);
                otherwise,      tf = true;
            end
        end

        function setContext(obj)
            %SETCONTEXT  The right-hand end of the toolbar: what is loaded.
            %   A readout, and nothing depends on it, so it is never allowed
            %   to take down the analysis step that was reporting progress.
            if isempty(obj.Context) || ~isvalid(obj.Context), return, end
            try
                obj.Context.Text = obj.contextText();
            catch
                obj.Context.Text = "";
            end
        end

        function s = contextText(obj)
            app = obj.App;
            bits = string.empty(1,0);
            if ~isempty(app.Working)
                bits(end+1) = obj.count(app.Working.nSpectra, "spectrum", "spectra");
            elseif ~isempty(app.Raw)
                bits(end+1) = obj.count(app.Raw.nSpectra, "spectrum", "spectra") + " loaded";
            end
            if app.Model.nTerms > 0
                bits(end+1) = obj.count(app.Model.nTerms, "term", "terms");
            end
            if ~isempty(app.FitResult)
                bits(end+1) = sprintf("R^2 %.4f", app.FitResult.GOF.R2);
            end
            if ~isempty(app.Tracks)
                bits(end+1) = obj.count(numel(app.Tracks.terms), "track", "tracks");
            end
            s = strjoin(bits, "     ");
        end

        % -----------------------------------------------------------------
        function refreshRecent(obj)
            %REFRESHRECENT  Rebuild the File > Recent projects submenu.
            if isempty(obj.Recent) || ~isvalid(obj.Recent), return, end
            delete(obj.Recent.Children);
            list = raman.app.Prefs.recent();
            if isempty(list)
                m = uimenu(obj.Recent, Text="(none yet)");
                m.Enable = "off";
                return
            end
            for p = list
                uimenu(obj.Recent, Text=p, ...
                    MenuSelectedFcn=@(~,~) obj.openRecent(p));
            end
        end

        function openRecent(obj, root)
            try
                obj.App.openProject(root);
            catch ME
                uialert(obj.App.Fig, ME.message, "Could not open that project");
            end
            obj.refreshRecent();
        end

        function forgetRecent(obj)
            raman.app.Prefs.forget();
            obj.refreshRecent();
            obj.App.say("Recent projects forgotten.");
        end

        % -----------------------------------------------------------------
        function onKey(obj, ev)
            %ONKEY  Keyboard shortcuts. Ignored while a text field has focus
            %   is not something a uifigure tells us, so shortcuts all carry a
            %   modifier except the function keys.
            key = string(ev.Key);
            mods = string(ev.Modifier);
            if isempty(mods), mods = string.empty(1,0); end
            % MATLAB calls it "control"; the table calls it "ctrl", which is
            % what the menus print and what anyone reading the table expects.
            mods = reshape(replace(mods, "control", "ctrl"), 1, []);
            combo = strjoin([sort(mods), key], "+");
            k = find(arrayfun(@(c) c.Key == combo, obj.Table), 1);
            if isempty(k), return, end
            if ~obj.canRun(obj.Table(k).Needs), return, end
            obj.Table(k).Fcn();
            obj.refresh();
        end

        function onKeyAnywhere(obj, ev, f)
            %ONKEYANYWHERE  The keys every window of the app answers to, not
            %   only the main one: undo and redo (one global history).
            key = string(ev.Key);
            mods = reshape(replace(string(ev.Modifier), "control", "ctrl"), 1, []);
            combo = strjoin([sort(mods), key], "+");
            switch combo
                case "ctrl+z", obj.App.undo();
                case {"ctrl+y", "ctrl+shift+z"}, obj.App.redo();
                case "delete"
                    % A window may say what Delete removes in it (the
                    % background tool: the selected term).
                    if nargin > 2 && isgraphics(f) && isappdata(f, "OnDelete")
                        fn = getappdata(f, "OnDelete"); fn();
                    end
            end
        end

        function stepSpectrum(obj, d)
            %STEPSPECTRUM  Ctrl+Left / Ctrl+Right: the spectrum before or
            %   after, on the Fit stage (elsewhere the keys do nothing).
            app = obj.App;
            if app.Stage ~= "fit" || ~isfield(app.Stages, "fit"), return, end
            if obj.typing(), return, end      % the arrows move the cursor there
            app.Stages.fit.stepSpectrum(d);
        end

        function tf = typing(obj)
            %TYPING  Was the last thing clicked a box text is typed in? Then
            %   the arrows and Delete are that box's.
            tf = false;
            try
                h = obj.App.Fig.CurrentObject;
                tf = ~isempty(h) && isvalid(h) && (isa(h, "matlab.ui.control.EditField") || ...
                    isa(h, "matlab.ui.control.NumericEditField") || ...
                    isa(h, "matlab.ui.control.TextArea") || isa(h, "matlab.ui.control.Spinner"));
            catch
            end
        end

        function deleteSelected(obj)
            %DELETESELECTED  Delete: on the Fit stage, the term whose row is
            %   selected in the parameter tables goes (Ctrl+Z brings it back).
            app = obj.App;
            if app.Stage ~= "fit" || obj.typing(), return, end
            label = app.Stages.fit.selectedTerm();
            if strlength(label) == 0, app.say("Select a term's row first, then press Delete."); return, end
            app.Stages.fit.removeTerm(label);
        end

        function s = keyLabel(~, key)
            %KEYLABEL  "ctrl+o" as a person would write it.
            parts = split(string(key), "+");
            parts = replace(parts, ["leftarrow" "rightarrow" "uparrow" "downarrow"], ...
                ["Left" "Right" "Up" "Down"]);
            for i = 1:numel(parts)
                if strlength(parts(i)) == 1
                    parts(i) = upper(parts(i));
                else
                    parts(i) = upper(extractBefore(parts(i),2)) + extractAfter(parts(i),1);
                end
            end
            s = strjoin(parts, "+");
        end

        % -----------------------------------------------------------------
        function showPreferences(obj)
            %SHOWPREFERENCES  The application's settings (raman.app.ui.SettingsWindow):
            %   the theme, saving, this machine, the recent projects.
            raman.app.ui.SettingsWindow(obj.App);
        end

        function showPreferencesOld(obj)
            %SHOWPREFERENCESOLD  The earlier two-setting window (kept for reference).
            app = obj.App;
            c = raman.app.ui.Theme.colors();
            f = obj.App.own(raman.app.ui.window(Name="Preferences", Position=[300 300 480 196], Resize="off"));
            g = uigridlayout(f, [2 1], Padding=[14 14 14 14], RowSpacing=12);
            g.RowHeight = {112, 32};

            % One white card: the two settings, each a label and its control
            card = uipanel(g, Title="Saving output", BackgroundColor=c.Card);
            cg = uigridlayout(card, [2 2], Padding=[14 12 14 12], RowSpacing=14, ColumnSpacing=12, ...
                BackgroundColor=c.Card);
            cg.RowHeight = {26, 26};
            cg.ColumnWidth = {160, '1x'};
            uilabel(cg, Text="Save each stage", FontSize=13, FontColor=c.Text);
            auto = uicheckbox(cg, Text="Write the output as each stage runs", ...
                FontSize=13, Value=app.AutoSave);
            uilabel(cg, Text="When output exists", FontSize=13, FontColor=c.Text);
            pol = uidropdown(cg, FontSize=13, ...
                Items={'Ask me each time', 'Move the old output to an archive', 'Replace it'}, ...
                ItemsData={'ask', 'archive', 'replace'}, Value=char(app.OverwritePolicy));

            % Cancel and OK on the right, as dialogs have them
            sub = uigridlayout(g, [1 3], Padding=[0 0 0 0], ColumnSpacing=8);
            sub.ColumnWidth = {'1x', 110, 110};
            uilabel(sub, Text="");
            uibutton(sub, Text="Cancel", FontSize=13, ButtonPushedFcn=@(~,~) delete(f));
            uibutton(sub, Text="OK", FontSize=13, FontWeight="bold", ButtonPushedFcn=@(~,~) ok());

            function ok()
                app.AutoSave = auto.Value;
                app.OverwritePolicy = string(pol.Value);
                raman.app.Prefs.set("AutoSave", auto.Value);
                raman.app.Prefs.set("OverwritePolicy", string(pol.Value));
                delete(f);
                app.say("Preferences saved.");
            end
        end

        function applyPreferences(obj)
            %APPLYPREFERENCES  Put remembered settings back on a fresh window.
            obj.App.AutoSave = logical(raman.app.Prefs.get("AutoSave", true));
            obj.App.OverwritePolicy = string(raman.app.Prefs.get("OverwritePolicy", "ask"));
        end

        function showGuide(obj)
            %SHOWGUIDE  Open the user guide as a PDF, in whatever reads PDFs.
            %
            %   The PDF ships with the app. If it is missing, a source tree
            %   that has never been built; it is written on demand, which
            %   takes a few seconds and then behaves the same from then on.
            f = fullfile(raman.app.Prefs.root(), "help", "RamanSuite_User_Guide.pdf");
            % The compiled program ships the PDF and cannot write one (that
            % needs MATLAB's publish), so only a source tree writes it here,
            % called by name, which also keeps publish out of the compiled app.
            if ~isfile(f) && ~isdeployed
                d = uiprogressdlg(obj.App.Fig, Title="RamanSuite", ...
                    Message="Writing the user guide...", Indeterminate="on");
                closer = onCleanup(@() close(d));
                try
                    f = feval("buildGuide");
                catch ME
                    clear closer
                    uialert(obj.App.Fig, ME.message, "Could not write the guide");
                    return
                end
                clear closer
            end
            try
                if ispc
                    winopen(char(f));
                elseif ismac
                    system("open """ + f + """ &");
                else
                    system("xdg-open """ + f + """ &");
                end
                obj.App.say("Opened the user guide.");
            catch
                uialert(obj.App.Fig, "The guide is at" + newline + f, ...
                    "User guide", Icon="info");
            end
        end

        function showAbout(obj)
            %SHOWABOUT  What this is, in a few lines.
            app = obj.App;
            th = raman.app.ui.Theme.colors();
            % Who made it: resources/credits.json, read by the installer too.
            cr = struct('Author', "", 'Supervisor', "", 'Lab', "");
            try
                cr = jsondecode(fileread(fullfile(raman.app.Prefs.root(), ...
                    "resources", "credits.json")));
            catch
            end
            f = app.own(raman.app.ui.window(Name="About RamanSuite", Resize="off", ...
                Position=RamanApp.fitToScreen([430 345]), WindowStyle="modal"));
            movegui(f, "center");
            % One white page, so the logos (white backgrounds) sit in it
            % rather than on top of it.
            page = uipanel(uigridlayout(f, [1 1], Padding=[0 0 0 0]), ...
                BorderType="none", BackgroundColor=[1 1 1]);
            g = uigridlayout(page, [7 2], Padding=[20 18 20 14], RowSpacing=4, ...
                ColumnSpacing=16, BackgroundColor=[1 1 1]);
            g.RowHeight = {'fit', 'fit', 30, 'fit', 130, 'fit', 34};
            g.ColumnWidth = {56, '1x'};
            im = uiimage(g, ImageSource=fullfile(raman.app.Prefs.root(), "resources", ...
                "RamanSuite_48.png"));
            im.Layout.Row = [1 2]; im.Layout.Column = 1;
            l = uilabel(g, Text="RamanSuite", FontSize=20, FontWeight="bold");
            l.Layout.Column = 2; l.Layout.Row = 1;
            l = uilabel(g, Text="Version " + app.Version, FontColor=th.Muted);
            l.Layout.Column = 2; l.Layout.Row = 2;
            l = uilabel(g, Text="Raman analysis tool", VerticalAlignment="bottom");
            l.Layout.Column = [1 2]; l.Layout.Row = 3;
            % The names on one line, as the installer gives them; the lab under.
            names = string.empty(1,0);
            for k = ["Author" "Supervisor"]
                if isfield(cr, k) && strlength(string(cr.(k))) > 0
                    names(end+1) = string(cr.(k)); %#ok<AGROW>
                end
            end
            who = strjoin(names, ", ");
            if isfield(cr, "Lab") && strlength(string(cr.Lab)) > 0
                who = who + newline + string(cr.Lab);
            end
            l = uilabel(g, Text=who, WordWrap="on");
            l.Layout.Column = [1 2]; l.Layout.Row = 4;
            % The institute and the lab: IIT Delhi's crest, and the Q² Lab
            % logo playing (resources/Q2Lab_animated.gif, tools/makeLabAnimation).
            lg = uigridlayout(g, [1 2], Padding=[0 6 0 0], ColumnSpacing=18, BackgroundColor=[1 1 1]);
            lg.Layout.Column = [1 2]; lg.Layout.Row = 5;
            res = fullfile(raman.app.Prefs.root(), "resources");
            for p = [fullfile(res, "logos", "1_IITD.png"), fullfile(res, "Q2Lab_animated.gif")]
                if isfile(p)
                    uiimage(lg, ImageSource=p, ScaleMethod="fit");
                else
                    uilabel(lg, Text="");
                end
            end
            l = uilabel(g, Text="MATLAB " + version("-release"), FontColor=th.Muted, ...
                Tooltip="Installed at " + raman.app.Prefs.root());
            l.Layout.Column = [1 2]; l.Layout.Row = 6;
            b = uigridlayout(g, [1 3], Padding=[0 0 0 0], ColumnSpacing=8, BackgroundColor=[1 1 1]);
            b.Layout.Column = [1 2]; b.ColumnWidth = {'1x', 90, 90};
            b.Layout.Row = 7;
            uilabel(b, Text="");
            uibutton(b, Text="Help", ButtonPushedFcn=@(~,~) helpThenClose());
            uibutton(b, Text="Close", ButtonPushedFcn=@(~,~) delete(f));
            function helpThenClose()
                delete(f); app.showHelp();
            end
        end

        % -----------------------------------------------------------------
        %  Help: shortcuts, home page, problems, updates
        % -----------------------------------------------------------------
        function showShortcuts(obj)
            %SHOWSHORTCUTS  Every key the window answers to, from the table.
            C = obj.Table;
            C = C(arrayfun(@(c) strlength(c.Key) > 0, C));
            keys = string(arrayfun(@(c) char(obj.keyLabel(c.Key)), C, UniformOutput=false));
            what = string(arrayfun(@(c) char(strtrim(regexprep(c.Label, "^\d+\s+", ""))), C, ...
                UniformOutput=false));
            T = table(keys(:), what(:), VariableNames=["Shortcut" "Command"]);
            th = raman.app.ui.Theme.colors();
            f = obj.App.own(raman.app.ui.window(Name="Keyboard shortcuts", ...
                Position=RamanApp.fitToScreen([420 round(26.5 * height(T) + 88)])));
            movegui(f, "center");
            g = uigridlayout(f, [2 1], Padding=[10 10 10 10], RowSpacing=8, BackgroundColor=th.Workspace);
            g.RowHeight = {'1x', 32};
            t = raman.app.ui.HtmlTable(g, Data=T, Toolbar=false, Mono=1, ...
                ColumnWidth={'auto', '1x'});
            t.FitHook = @() [];
            b = uigridlayout(g, [1 2], Padding=[0 0 0 0], BackgroundColor=th.Workspace);
            b.ColumnWidth = {'1x', 90};
            uilabel(b, Text="");
            uibutton(b, Text="Close", ButtonPushedFcn=@(~,~) delete(f));
            raman.app.ui.Theme.apply(f);
        end

        function ok = needRepo(obj)
            %NEEDREPO  The GitHub repository is named, or the user is told
            %   where to name it.
            ok = strlength(raman.app.Links.repo()) > 0;
            if ~ok
                uialert(obj.App.Fig, "No GitHub repository is set yet. Name it in " + ...
                    "resources/credits.json as  ""Repository"": ""owner/RamanSuite"".", ...
                    "No home page yet");
            end
        end

        function openHome(obj)
            if ~obj.needRepo(), return, end
            web(char(raman.app.Links.home()), "-browser");
        end

        function reportProblem(obj)
            %REPORTPROBLEM  A new issue on GitHub, filled in with what helps:
            %   the version, MATLAB, the system and the last things the
            %   window did. It opens in the browser to be read and sent.
            if ~obj.needRepo(), return, end
            app = obj.App;
            ev = app.Events;
            last = strings(0, 1);
            if ~isempty(ev)
                ev = ev(max(1, end - 14):end);
                when = [ev.When];
                last = string(when(:), "HH:mm:ss") + "  " + string({ev.Text})';
            end
            body = "**What happened**" + newline + newline + newline + ...
                "**What you expected**" + newline + newline + newline + ...
                "**Steps to reproduce**" + newline + "1. " + newline + newline + ...
                "---" + newline + ...
                sprintf("RamanSuite %s · MATLAB %s · %s", RamanApp.Version, version("-release"), ...
                    string(computer)) + newline + newline + ...
                "<details><summary>Last messages</summary>" + newline + newline + ...
                "```" + newline + strjoin(last, newline) + newline + "```" + newline + "</details>";
            web(char(raman.app.Links.issue("", body)), "-browser");
            app.say("The problem report opened in your browser: add what happened, then Submit.");
        end

        function checkUpdates(obj)
            %CHECKUPDATES  The newest release on GitHub against this one.
            if ~obj.needRepo(), return, end
            app = obj.App;
            d = uiprogressdlg(app.Fig, Title="Check for updates", ...
                Message="Asking GitHub...", Indeterminate="on");
            try
                [tag, page, asset] = raman.app.Links.latest();
            catch ME
                close(d);
                uialert(app.Fig, "Could not reach GitHub: " + ME.message, "Check for updates");
                return
            end
            close(d);
            have = RamanApp.Version;
            if ~raman.app.Links.isNewer(tag, have)
                uialert(app.Fig, "RamanSuite " + have + " is the latest version.", ...
                    "Up to date", Icon="success");
                return
            end
            opts = ["Download", "Release notes", "Later"];
            if strlength(asset) == 0, opts = ["Release notes", "Later"]; end
            c = uiconfirm(app.Fig, sprintf("RamanSuite %s is available (you have %s).", ...
                regexprep(tag, "^[vV]", ""), have), "Update available", ...
                Options=opts, DefaultOption=1, CancelOption=numel(opts), Icon="info");
            switch c
                case "Release notes"
                    web(char(page), "-browser");
                case "Download"
                    dest = fullfile(char(java.lang.System.getProperty("user.home")), "Downloads");
                    if ~isfolder(dest), dest = tempdir; end
                    [~, nm, ex] = fileparts(asset);
                    f = fullfile(dest, nm + ex);
                    d = uiprogressdlg(app.Fig, Title="Update", Message="Downloading...", ...
                        Indeterminate="on");
                    try
                        websave(f, asset);
                    catch ME
                        close(d);
                        uialert(app.Fig, "The download failed: " + ME.message, "Update");
                        return
                    end
                    close(d);
                    uialert(app.Fig, sprintf("Saved to %s.\n\nClose RamanSuite and MATLAB, " + ...
                        "then double-click it to install the new version.", f), ...
                        "Downloaded", Icon="success");
                    try, winopen(dest); catch, end
            end
        end

        function separate(obj, id)
            %SEPARATE  Put a dividing line above one menu item.
            if isfield(obj.Items, id) && isvalid(obj.Items.(id))
                obj.Items.(id).Separator = "on";
            end
        end

        function f = run(obj, c)
            %RUN  A callback that does the command and then re-checks what is
            %   allowed, so the menus keep up without anything else asking.
            f = @(~,~) doIt();
            function doIt()
                obj.App.ensureBuilt();      % a menu may reach any stage
                try
                    c.Fcn();
                catch ME
                    uialert(obj.App.Fig, ME.message, c.Label);
                end
                obj.refresh();
                obj.refreshRecent();
            end
        end
    end
end
