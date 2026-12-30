classdef ProjectIO < handle
%PROJECTIO  The project folder: open it, restore a session, write each stage into it.
%
%   Part of the RamanApp window. The application object owns the data
%   and the shell; this owns one piece of the behaviour and reaches the
%   rest through App.
%
%   See also RamanApp, raman.project.Project

    properties
        App                     % the RamanApp this belongs to
        % What the user already decided about overwriting each section, this
        % session: "archive" or "replace". Autosave writes a section every
        % time its stage produces something (every fit, every correction)
        % and asking the same question on every one of those is how a project
        % ends up with a drawer full of archives nobody asked for. Asked once
        % per section, then remembered until the project changes.
        Decided struct = struct()
    end

    properties (Constant)
        % The master file's fields: what was the same for every spectrum and
        % is therefore recorded nowhere in the data itself. Add to this list
        % and the dialog, the file and the report all follow.
        CONDITION_FIELDS = [ ...
            "Sample", "Instrument", "Laser wavelength (nm)", ...
            "Laser power (mW)", "Grating (lines/mm)", "Objective", ...
            "Slit / pinhole (um)", raman.app.ProjectIO.RESOLUTION_FIELD, ...
            "Acquisition time (s)", "Accumulations", ...
            "Cryostat / sample environment", ...
            "Filter", "Polarization", "Geometry", "Detector temperature (C)", ...
            "Operator", "Measured on", "Notes"]
        % The spectrometer's resolution: the Gaussian width every Voigt peak
        % is given (and held at) in the Fit stage.
        RESOLUTION_FIELD = "Instrument resolution (cm⁻¹)"
        % What a report cannot be written without: its Experimental section
        % is built from these, and Write the draft asks for any left empty.
        REPORT_FIELDS = ["Sample", "Instrument", "Laser wavelength (nm)", ...
            "Laser power (mW)", "Grating (lines/mm)", "Objective", ...
            "Acquisition time (s)", "Accumulations", "Cryostat / sample environment"]
        % The reference spectra and the plain names they are kept under in
        % 01 Raw Data/references. Add one here and it is saved and restored.
        REF_FILES = struct('dark', "dark", 'white', "white light", ...
            'whiteDark', "white light dark", 'si', "si standard")
    end

    methods (Static)
        function s = stepSuffix(key)
            %STEPSUFFIX  What a file in this folder has after its 10K stem,
            %   when nothing more is known about the spectra in it. A set
            %   that carries its history is named by CHAINTAG instead.
            t = raman.app.ProjectIO.keyTag(key);
            if strlength(t) > 0, s = "_" + t; else, s = ""; end
        end

        function tag = chainTag(S, key)
            %CHAINTAG  What has been done to a set, as a name: the
            %   corrections in the order they were applied.
            %
            %       dark                    DarkSubtracted
            %       dark, Si                Dark_Si_Corrected
            %       dark, Si, filter        Dark_Si_Filter_Corrected
            %       ... and Bose            BoseCorrected
            %
            %   The Bose-corrected set is only ever made from corrected data,
            %   so its name says that alone. Read from the set's history; a
            %   set read back from disk has none, and is then named by the
            %   folder it is in (KEY).
            arguments
                S
                key (1,1) string = ""
            end
            ops = string.empty(1,0);
            if ~isempty(S) && isprop(S, "history") && ~isempty(S.history)
                ops = string({S.history.op});
            end
            words = struct('darkSubtract', "Dark", 'calibrateAxis', "Si", ...
                'applyResponse', "Filter", 'baseline', "Baseline", ...
                'normalize', "Norm");
            parts = string.empty(1,0);
            for op = ops
                if isfield(words, op) && ~ismember(words.(op), parts)
                    parts(end+1) = words.(op); %#ok<AGROW>
                end
            end
            if any(ops == "boseCorrect")
                tag = "BoseCorrected";
            elseif isempty(parts)
                tag = raman.app.ProjectIO.keyTag(key);
            elseif isequal(parts, "Dark")
                tag = "DarkSubtracted";
            elseif isequal(parts, "Baseline")
                tag = "BaselineSubtracted";
            elseif isequal(parts, "Norm")
                tag = "Normalized";
            else
                tag = strjoin(parts, "_") + "_Corrected";
            end
        end

        function t = keyTag(key)
            %KEYTAG  The name a correction folder's contents go by.
            switch string(key)
                case "corrected.dark",     t = "DarkSubtracted";
                case "corrected.si",       t = "Si_Corrected";
                case "corrected.filter",   t = "Filter_Corrected";
                case "corrected.baseline", t = "BaselineSubtracted";
                case "corrected.norm",     t = "Normalized";
                case "corrected.bose",     t = "BoseCorrected";
                case "corrected.final",    t = "Corrected";
                otherwise,                 t = "";
            end
        end

        function stem = stripSuffix(name)
            %STRIPSUFFIX  10K_Dark_Si_Corrected -> 10K: a name read back from
            %   a saved folder, before a new suffix is put on it.
            stem = string(name);
            tails = ["_Dark_Correct" "_Wavenumber_Correct" "_Filter_Correct" ...
                "_Normalized" "_Bose_Correct" "_Final" "_Max_Normalized" ...
                "_Background_Normalized" "_Offset" "_Baseline_Subtracted" ...
                "_BoseCorrected" "_DarkSubtracted" "_BaselineSubtracted" ...
                "_Corrected"];
            changed = true;
            while changed
                changed = false;
                % A chain of corrections: _Dark_Si_Filter_Corrected and so on.
                chained = regexprep(stem, "(_(Dark|Si|Filter|Baseline|Norm))+_Corrected$", "");
                if any(chained ~= stem), stem = chained; changed = true; end
                for t = tails
                    k = endsWith(stem, t);
                    if any(k)
                        stem(k) = extractBefore(stem(k), strlength(stem(k)) - strlength(t) + 1);
                        changed = true;
                    end
                end
            end
        end

        function names = displayNames(S, key)
            %DISPLAYNAMES  Each spectrum as a picker shows it: 11K_BoseCorrected.
            %   The stem the files are saved under (the temperature, say),
            %   then what has been done to the set.
            names = raman.app.ProjectIO.stems(S);
            tag = raman.app.ProjectIO.chainTag(S, key);
            if strlength(tag) > 0, names = names + "_" + tag; end
        end

        function names = stems(S)
            %STEMS  What each spectrum is called on disk, before any suffix:
            %   11K, 300K, ... by the series variable, or the name it was read
            %   under. Repeats get _2, _3 rather than overwriting each other.
            n = S.nSpectra;
            names = strings(1, n);
            var = raman.app.ProjectIO.seriesVar(S);
            units = struct('Temperature', "K", 'Pressure', "GPa", 'Field', "T", ...
                'Position', "um", 'X', "um", 'Time', "s");
            if strlength(var) > 0
                v = S.meta.(var);
                for k = 1:n
                    names(k) = string(sprintf("%g", v(k))) + units.(var);
                end
            elseif n > 0
                names = raman.app.ProjectIO.stripSuffix(string(S.meta.Name(:)'));
            end
            names(strlength(names) == 0) = "spectrum";
            for k = 2:n
                stem = names(k); j = 2;
                while any(names(1:k-1) == names(k))
                    names(k) = stem + "_" + j;
                    j = j + 1;
                end
            end
        end

        function v = seriesVar(S)
            %SERIESVAR  The variable saved files are named after, or "".
            v = "";
            if isempty(S) || isempty(S.meta), return, end
            for cand = ["Temperature" "Pressure" "Field" "Position" "X" "Time"]
                if ismember(cand, S.vars) && isnumeric(S.meta.(cand)) && ...
                        all(isfinite(S.meta.(cand)))
                    v = cand; return
                end
            end
        end

        function tf = isProject(root)
            %ISPROJECT  Does ROOT hold a RamanSuite project (its manifest)?
            tf = strlength(string(root)) > 0 && ...
                isfile(fullfile(root, raman.project.Project.MANIFEST));
        end

        function p = canonical(p)
            %CANONICAL  A folder as one string: absolute, no trailing slash.
            p = char(p);
            if ~(numel(p) >= 2 && (p(2) == ':' || startsWith(p, '\\'))) && ...
                    ~startsWith(p, '/')
                p = fullfile(pwd, p);
            end
            p = string(regexprep(p, '[\\/]+$', ''));
        end
    end

    methods
        function obj = ProjectIO(app)
            obj.App = app;
        end

        function inNewWindow(obj, root, create)
            %INNEWWINDOW  Open (or, CREATE, make) the project at ROOT in a
            %   window of its own, built the way the launcher builds one:
            %   title card, recovery backup, everything a person gets.
            %   From a script (not Interactive) the window is built at once
            %   and the project is open in it when this returns.
            if obj.App.Interactive
                obj.App.say("Opening '%s' in a new window...", root);
                drawnow
                RamanApp(Splash=true, Project=root, Create=create, AskProject="false");
            else
                other = RamanApp();
                if create, other.newProject(root); else, other.openProject(root, NewWindow="never"); end
            end
            obj.App.note("opened " + root + " in a new window", root);
        end

        function d = pickFolderFor(obj, prompt)
            start = obj.App.Ctrl.folder.Value;
            if ~isempty(obj.App.Project), start = obj.App.Project.Root; end
            if strlength(start) == 0 || ~isfolder(start), start = pwd; end
            sel = uigetdir(start, prompt);
            figure(obj.App.Fig);
            if isequal(sel, 0), d = ""; else, d = string(sel); end
        end

        % =================================================================
        %  The project folder, where everything is saved
        % =================================================================

        function newProject(obj, root)
            %NEWPROJECT  Choose or create the root folder for this analysis.
            %   ROOT, when given (the start screen chose it already), is used
            %   without asking.
            arguments
                obj
                root (1,1) string = ""
            end
            obj.App.ensureBuilt();
            if strlength(root) > 0
                d = char(root);
            else
                start = pwd;
                if ~isempty(obj.App.Project), start = fileparts(obj.App.Project.Root); end
                d = uigetdir(start, "Choose or create the project folder");
                figure(obj.App.Fig);
                if isequal(d, 0), return, end
                if raman.app.ProjectIO.isProject(d)
                    [~, nm] = fileparts(d);
                    c = uiconfirm(obj.App.Fig, sprintf("'%s' is already a RamanSuite " + ...
                        "project.", nm), "New project", Icon="info", ...
                        Options=["Open it", "Cancel"], DefaultOption=1, CancelOption=2);
                    if c == "Open it", obj.openProject(string(d)); end
                    return
                end
            end
            % A window already working on a project keeps it: the new one
            % gets a window of its own, so two analyses never share data.
            if ~isempty(obj.App.Project)
                obj.inNewWindow(string(d), true);
                return
            end
            try
                P = raman.project.Project(string(d), Create=true);
                P.build();
            catch ME
                uialert(obj.App.Fig, ME.message, "Could not create the project");
                return
            end
            obj.App.Project = P;
            % A different project, so any overwrite decision made about the
            % last one no longer applies.
            obj.Decided = struct();
            obj.refreshProjectBar();
            obj.App.Sources.discover();
            obj.loadConditionsFromProject();
            % Anything loaded before the project existed goes into it now: the
            % raw spectra (11K.txt, ...) and every reference already picked.
            if obj.App.AutoSave && ~isempty(obj.App.Raw), obj.saveRawToProject(); end
            obj.saveReferencesToProject();
            obj.App.say("Project '%s' ready at %s. Everything is saved there from " + ...
                "now on.", P.Name, P.Root);
            obj.offerSession();
            R = obj.App.Recovery;
            if ~isempty(R) && isvalid(R), R.offerRestore(); end
        end

        function openProject(obj, root, opts)
            %OPENPROJECT  Reopen a project folder made earlier.
            arguments
                obj
                root (1,1) string = ""
                opts.LoadSession (1,1) string = "ask"
                % "auto": a window that already has a project open hands a
                % different one to a new window, so two analyses never share
                % one window's data. "never" reuses this window regardless.
                opts.NewWindow (1,1) string = "auto"
            end
            obj.App.ensureBuilt();
            if strlength(root) == 0
                start = pwd;
                if ~isempty(obj.App.Project), start = fileparts(obj.App.Project.Root); end
                d = uigetdir(start, "Open a project folder");
                figure(obj.App.Fig);
                if isequal(d, 0), return, end
                root = string(d);
                % A folder that is not a project is not made into one
                % without asking.
                if ~raman.app.ProjectIO.isProject(root)
                    [~, nm] = fileparts(root);
                    c = uiconfirm(obj.App.Fig, sprintf("'%s' is not a RamanSuite " + ...
                        "project.", nm), "Open project", Icon="warning", ...
                        Options=["Create a project here", "Cancel"], ...
                        DefaultOption=2, CancelOption=2);
                    if c ~= "Create a project here", return, end
                end
            end
            if ~isempty(obj.App.Project)
                here = raman.app.ProjectIO.canonical(obj.App.Project.Root);
                if strcmpi(here, raman.app.ProjectIO.canonical(root))
                    obj.App.say("'%s' is already open in this window.", ...
                        obj.App.Project.Name);
                    return
                end
                if opts.NewWindow == "auto"
                    if opts.LoadSession == "ask"
                        obj.inNewWindow(root, false);
                    else
                        other = RamanApp();
                        other.openProject(root, LoadSession=opts.LoadSession, ...
                            NewWindow="never");
                        obj.App.note("opened " + root + " in a new window", root);
                    end
                    return
                end
            end
            isNew = ~isfile(fullfile(root, raman.project.Project.MANIFEST));
            % Opening walks the whole folder and may read many spectra back
            % off disk, which is not instant on a large project. Say so, the
            % same way scanning a folder does.
            dlg = uiprogressdlg(obj.App.Fig, Title="Opening project", ...
                Message="Reading " + obj.shortPath(root) + " ...", ...
                Indeterminate="on");
            cleanup = onCleanup(@() close(dlg));
            try
                P = raman.project.Project(root, Create=true);
                P.build();
            catch ME
                clear cleanup
                uialert(obj.App.Fig, ME.message, "Could not open that folder");
                return
            end
            obj.App.Project = P;
            % A different project, so any overwrite decision made about the
            % last one no longer applies.
            obj.Decided = struct();
            obj.refreshProjectBar();
            % A project opened again has nothing in memory, but its stage
            % folders are still on disk: offer each of them as something the
            % Fit stage can be pointed at.
            dlg.Message = "Looking for saved spectra...";
            found = obj.App.Sources.discover();
            obj.loadConditionsFromProject();
            obj.loadReferencesFromProject();     % dark, white light, Si
            % The spectra themselves, back on screen with no Scan: the raw
            % data from 01 Raw Data/data, and the source the later stages had
            % chosen (the Bose-corrected folder, normally).
            nRaw = 0;
            if ~isNew
                dlg.Message = "Reading the saved spectra...";
                nRaw = obj.App.Stages.data.loadFromProject(dlg);
                if nRaw > 0
                    obj.App.Sources.select(obj.App.Sources.default());
                    obj.App.Stages.correct.refreshInputs();
                    obj.App.refreshFitSpectra();
                end
            end
            clear cleanup
            if isNew
                obj.App.say("%s had no project in it, so the structure was created " + ...
                    "there.", root);
            elseif nRaw > 0
                obj.App.say("Opened project '%s' · %d spectra loaded, %d saved " + ...
                    "folder(s) available.", P.Name, nRaw, found);
            elseif found > 0
                obj.App.say("Opened project '%s' · %d saved folder(s) of " + ...
                    "spectra can be fitted; stage 3 says which.", P.Name, found);
            else
                obj.App.say("Opened project '%s'.", P.Name);
            end
            % After the message above, so what it says about the restored
            % model is the line left on screen rather than one overwritten
            % a moment later.
            obj.loadPeakNames();
            obj.loadModelFromProject();
            obj.loadVariables();       % what each spectrum was measured at
            obj.loadSnapshots();       % saved versions of the fit
            nFits = obj.loadFitResults();
            if nFits > 0
                obj.App.note(sprintf("restored %d saved fit(s)", nFits), "");
            end
            % The accepted set, and the peak parameters stage 4 reads off it.
            obj.App.FinalFits = obj.loadFinalFits();
            if ~isempty(obj.App.FinalFits)
                obj.App.Stages.peaks.useFinalFits(Quiet=true);
            end
            switch opts.LoadSession
                case "ask",   obj.offerSession();
                case "true",  obj.applySession(P.loadSession());
            end
            % Carrying on from where you left off, said where it is seen.
            if nFits > 0
                fin = "";
                if ~isempty(obj.App.FinalFits)
                    fin = sprintf("; final set of %d spectra loaded", ...
                        obj.App.FinalFits.nFitted);
                end
                obj.App.say("Resumed '%s': %d fit(s) restored%s.", P.Name, nFits, fin);
            end
            % The project's own backup, offered back if its last session crashed.
            R = obj.App.Recovery;
            if ~isempty(R) && isvalid(R), R.offerRestore(); end
        end

        function f = saveModelToProject(obj)
            %SAVEMODELTOPROJECT  Write the model as it stands to model.json.
            %
            %   Written whenever the model changes in a way worth keeping: a
            %   fit, a batch run, a session save, so that closing the window
            %   does not throw away the peaks you chose and the centres and
            %   widths they were fitted to.
            %
            %   This is app.Model, the one on screen, which after a fit holds
            %   the solution. The batch template is written beside it by
            %   SAVEFITSTOPROJECT under the same name for the fit section.
            f = "";
            if isempty(obj.App.Project) || isempty(obj.App.Model), return, end
            if obj.App.Model.nTerms == 0, return, end
            try
                f = obj.App.Project.saveSettings("fit", ...
                    modelStruct(obj.App.Model), Name="model.json");
            catch
                f = "";     % a read-only project must not break fitting
            end
            obj.saveFitResults();
        end

        function f = saveFinalFits(obj)
            %SAVEFINALFITS  The accepted fits, into 03 Fitting/final.
            %
            %   final_fits.mat     the fits themselves, for reopening
            %   final_peaks.csv    every peak of every spectrum: centre, FWHM,
            %                      height, area and errors, with the metadata
            %   aggregated/        one file per peak, in the older layout
            f = "";
            F = obj.App.FinalFits;
            if isempty(obj.App.Project) || isempty(F), return, end
            if ~obj.readyToSave("fit.final", "The final fit folder"), return, end
            f = obj.App.Project.folder("fit.final");
            Final = F; %#ok<NASGU>
            save(fullfile(f, "final_fits.mat"), "Final", "-v7");
            if ~isempty(obj.App.Tracks)
                K = obj.App.Tracks;
                K.Names = obj.App.PeakNames;
                K.write(f, Prefix="final", Flags=false);
                % "final_tracks.csv" reads better as what it is.
                old = fullfile(f, "final_tracks.csv");
                if isfile(old), movefile(old, fullfile(f, "final_peaks.csv"), "f"); end
            end
            obj.App.Project.saveSettings("fit.final", struct( ...
                'nSpectra', F.nSpectra, 'nFitted', F.nFitted, ...
                'Terms', strjoin(F.Template.labels, ", "), ...
                'Saved', string(datetime("now", Format="yyyy-MM-dd HH:mm"))));
        end

        function F = loadFinalFits(obj)
            %LOADFINALFITS  The accepted fits from 03 Fitting/final, or [].
            F = [];
            if isempty(obj.App.Project), return, end
            p = fullfile(obj.App.Project.folder("fit.final", Create=false), "final_fits.mat");
            if ~isfile(p), return, end
            try
                d = load(p, "Final");
                if isa(d.Final, "raman.fit.Series"), F = d.Final; end
            catch
            end
        end

        function savePeakNames(obj)
            %SAVEPEAKNAMES  The names given to the peaks, beside the model.
            if isempty(obj.App.Project), return, end
            L = string(fieldnames(obj.App.PeakNames));
            N = strings(size(L));
            for i = 1:numel(L), N(i) = obj.App.PeakNames.(L(i)); end
            try
                obj.App.Project.saveSettings("fit", ...
                    struct('Labels', {cellstr(L)}, 'Names', {cellstr(N)}), ...
                    Name="peak names.json");
            catch
            end
        end

        function saveSnapshots(obj)
            %SAVESNAPSHOTS  The saved versions of the fit, to 03 Fitting/
            %   snapshots.mat, so they are there on every reopening.
            if isempty(obj.App.Project), return, end
            Snapshots = obj.App.Stages.fit.Snapshots; %#ok<NASGU>
            try
                save(fullfile(obj.App.Project.folder("fit"), "snapshots.mat"), "Snapshots");
            catch
            end
        end

        function loadSnapshots(obj)
            if isempty(obj.App.Project), return, end
            f = fullfile(obj.App.Project.folder("fit"), "snapshots.mat");
            if ~isfile(f), return, end
            try
                s = load(f, "Snapshots");
                obj.App.Stages.fit.Snapshots = s.Snapshots;
            catch
            end
        end

        function saveVariables(obj)
            %SAVEVARIABLES  What each spectrum was measured at, to 01 Raw Data/
            %   variables.csv, and your own variables' names and units beside
            %   it, so a value typed once is there on every reopening.
            if isempty(obj.App.Project) || isempty(obj.App.VarValues), return, end
            try
                obj.App.Project.saveTable(obj.App.VarValues, "raw", "variables");
                obj.App.Project.saveSettings("raw", ...
                    struct('Custom', obj.App.CustomVars), Name="variables.json");
            catch
            end
        end

        function loadVariables(obj)
            obj.App.VarValues = table();
            obj.App.CustomVars = struct('Var', {}, 'Label', {}, 'Unit', {});
            if isempty(obj.App.Project), return, end
            f = fullfile(obj.App.Project.folder("raw"), "variables.csv");
            if ~isfile(f), return, end
            try
                T = readtable(f, TextType="string", Delimiter=",");
                T.Name = string(T.Name);
                obj.App.VarValues = T;
                s = obj.App.Project.loadSettings("raw", Name="variables.json");
                if isstruct(s) && isfield(s, "Custom") && ~isempty(s.Custom)
                    C = s.Custom;
                    for k = 1:numel(C)
                        obj.App.CustomVars(end+1) = struct('Var', string(C(k).Var), ...
                            'Label', string(C(k).Label), 'Unit', string(C(k).Unit));
                    end
                end
            catch
            end
            obj.App.applyVariables();
        end

        function loadPeakNames(obj)
            obj.App.PeakNames = struct();
            if isempty(obj.App.Project), return, end
            try
                s = obj.App.Project.loadSettings("fit", Name="peak names.json");
            catch
                return
            end
            if ~isstruct(s) || ~isfield(s, "Labels"), return, end
            L = string(s.Labels); N = string(s.Names);
            for i = 1:min(numel(L), numel(N))
                if isvarname(char(L(i))), obj.App.PeakNames.(char(L(i))) = N(i); end
            end
        end

        function saveFitResults(obj)
            %SAVEFITRESULTS  Every fit, batch and single, to 03 Fitting/fits.mat.
            %
            %   The CSV tables are for reading; this is for carrying on. Without
            %   it, reopening a project brought back the model but not one fit,
            %   and every spectrum was drawn with the shared model again.
            if isempty(obj.App.Project), return, end
            Batch = obj.App.Fits; %#ok<NASGU>
            M = obj.App.Stages.fit.SingleFits;
            SingleNames = string(keys(M)); %#ok<NASGU>
            SingleFits = values(M); %#ok<NASGU>
            try
                f = fullfile(obj.App.Project.folder("fit"), "fits.mat");
                save(f, "Batch", "SingleNames", "SingleFits", "-v7");
            catch
                % a read-only project must not break fitting
            end
        end

        function n = loadFitResults(obj)
            %LOADFITRESULTS  Put the saved fits back, so each spectrum shows
            %   its own fit again after the project is reopened.
            n = 0;
            if isempty(obj.App.Project), return, end
            f = fullfile(obj.App.Project.folder("fit", Create=false), "fits.mat");
            if ~isfile(f), return, end
            try
                d = load(f, "Batch", "SingleNames", "SingleFits");
            catch
                return      % written by a version this one cannot read
            end
            if isfield(d, "Batch") && isa(d.Batch, "raman.fit.Series")
                obj.App.Fits = d.Batch;
                n = n + d.Batch.nFitted;
            end
            if isfield(d, "SingleNames") && ~isempty(d.SingleNames)
                M = obj.App.Stages.fit.SingleFits;
                for k = 1:numel(d.SingleNames)
                    M(char(d.SingleNames(k))) = d.SingleFits{k};
                end
                n = n + numel(d.SingleNames);
            end
        end

        function tf = loadModelFromProject(obj)
            %LOADMODELFROMPROJECT  Put a saved model back into the window.
            %
            %   Called when a project is opened. The model is restored with its
            %   values, bounds, fixed flags and ties, so reopening a project
            %   lands on the model you left rather than on an empty one.
            tf = false;
            if isempty(obj.App.Project), return, end
            try
                s = obj.App.Project.loadSettings("fit", Name="model.json");
            catch
                return
            end
            if isempty(s) || ~isstruct(s) || ~isfield(s, "Terms"), return, end
            M = modelFromStruct(s);
            if M.nTerms == 0, return, end
            obj.App.Model = M;
            obj.App.ModelBefore = M;
            obj.App.refreshParamTable();
            obj.App.refreshFitPlot();
            obj.App.say("Restored the saved model: %d term(s) · %s.", ...
                M.nTerms, strjoin(M.labels, ", "));
            tf = true;
        end

        function refreshProjectBar(obj)
            % The status bar's Output pane and the stage header say which
            % project, and where this stage writes (RamanApp.refreshHeader).
            obj.App.refreshHeader();
            if ~isempty(obj.App.Project)
                root = string(obj.App.Project.Root);
                % The one point every route to a project passes through, so
                % the only place the recent list needs updating.
                raman.app.Prefs.addRecent(root);
                if ~isempty(obj.App.Cmd), obj.App.Cmd.refreshRecent(); end
            end
            if ~isempty(obj.App.ProjTree), obj.App.ProjTree.later(); end
        end

        function reveal(~, p)
            %REVEAL  Show a folder in the file browser.
            %   Here rather than on the app because the helper that does it
            %   lives in this package.
            openFolder(p);
        end

        function s = shortPath(~, p)
            %SHORTPATH  Enough of a path to recognise it in a status bar. The
            %   whole thing is on the tooltip.
            parts = split(string(p), filesep);
            parts = parts(strlength(parts) > 0);
            if numel(parts) <= 2
                s = string(p);
            else
                s = "..." + filesep + strjoin(parts(end-1:end), filesep);
            end
        end

        function offerSession(obj)
            %OFFERSESSION  Put last time's values back, if there are any.
            if isempty(obj.App.Project), return, end
            s = obj.App.Project.loadSession();
            if isempty(fieldnames(s))
                return
            end
            % Opened again: carry on where it was left, without asking. The
            % spectra already came back from the project's own copy (01 Raw
            % Data/data, saved as 10K.txt, 12K.txt, ...); the folder box keeps
            % pointing there rather than at the original files, so nothing
            % sends anyone back to read the long-named originals.
            if obj.App.Sources.has("raw.data")
                s = rmfield(s, intersect(fieldnames(s), {'folder', 'pattern', 'recursive'}));
            end
            n = obj.applySession(s);
            obj.App.note(sprintf("restored %d setting(s) from the last session", n), "");
        end

        function n = applySession(obj, s)
            %APPLYSESSION  Put saved control values back into the window.
            %   Controls that no longer exist, or values that are no longer a
            %   valid choice (a dropdown whose items come from data that has
            %   not been loaded yet), are skipped rather than erroring: the
            %   window must open even when the saved state no longer fits.
            n = 0;
            if isempty(s) || ~isstruct(s), return, end
            f = fieldnames(s);
            for i = 1:numel(f)
                name = f{i};
                if ~isfield(obj.App.Ctrl, name), continue, end
                c = obj.App.Ctrl.(name);
                if ~isgraphics(c) || ~isprop(c, "Value"), continue, end
                v = s.(name);
                try
                    if isprop(c, "Items")
                        items = c.Items;
                        data = [];
                        if isprop(c, "ItemsData"), data = c.ItemsData; end
                        if ~isempty(data)
                            % Compared as text when both are text, so a
                            % dropdown whose ItemsData is a cell array of
                            % names restores as readily as a numeric one.
                            if ~any(cellfun(@(d) obj.sameChoice(d, v), num2cell(data)))
                                continue
                            end
                        elseif ~ismember(char(string(v)), items)
                            continue
                        end
                        c.Value = v;
                    elseif islogical(c.Value) || isa(c, "matlab.ui.control.CheckBox")
                        c.Value = logical(v);
                    elseif isnumeric(c.Value)
                        if ~isnumeric(v) || ~isscalar(v), continue, end
                        c.Value = v;
                    else
                        c.Value = string(v);
                    end
                    n = n + 1;
                catch
                    % a control that will not take this value keeps its own
                end
            end
            % The Source picker is only a label until the registry is told,
            % and the folder behind it may still have to be read.
            if isfield(obj.App.Ctrl, "fitSource") && ...
                    isgraphics(obj.App.Ctrl.fitSource)
                key = obj.App.Sources.keyForLabel( ...
                    string(obj.App.Ctrl.fitSource.Value));
                if strlength(key) > 0, obj.App.Sources.select(key); end
            end
        end

        function tf = sameChoice(~, a, b)
            %SAMECHOICE  Is a saved value this entry of a dropdown's ItemsData?
            aText = ischar(a) || isstring(a) || iscellstr(a);
            bText = ischar(b) || isstring(b) || iscellstr(b);
            if aText && bText
                tf = isequal(string(a), string(b));
            else
                tf = isequal(a, b);
            end
        end

        function s = sessionSettings(obj)
            %SESSIONSETTINGS  Every control value in the window, as a struct.
            %   Gathered by walking the controls rather than by listing them,
            %   so a control added later is saved without anyone remembering to
            %   add it here.
            s = struct();
            f = fieldnames(obj.App.Ctrl);
            for i = 1:numel(f)
                c = obj.App.Ctrl.(f{i});
                if ~isgraphics(c) || ~isprop(c, "Value"), continue, end
                if isa(c, "matlab.ui.control.Table"), continue, end
                v = c.Value;
                if isnumeric(v) && isscalar(v)
                    s.(f{i}) = v;
                elseif islogical(v) && isscalar(v)
                    s.(f{i}) = v;
                elseif ischar(v) || (isstring(v) && isscalar(v))
                    s.(f{i}) = string(v);
                end
            end
            s.Stage = obj.App.Stage;
        end

        function saveSession(obj)
            if isempty(obj.App.Project), return, end
            try
                obj.App.Project.saveSession(obj.sessionSettings());
            catch ME
                obj.App.say("Could not save the session: %s", ME.message);
            end
            % The session is every control value, and the model is not a
            % control, so it has to be written alongside or it is lost.
            obj.saveModelToProject();
        end

        function showStructure(obj)
            %SHOWSTRUCTURE  What the project folder looks like and what is in it.
            if isempty(obj.App.Project)
                uialert(obj.App.Fig, "No project yet. Use New... to choose a " + ...
                    "folder; everything the app produces is written there in " + ...
                    "a fixed structure.", "No project");
                return
            end
            th = raman.app.ui.Theme.colors();
            f = obj.App.own(raman.app.ui.window(Name="Project structure", ...
                Position=RamanApp.fitToScreen([980 640])));
            movegui(f, "center");
            g = uigridlayout(f, [2 2], Padding=[10 10 10 10], RowSpacing=8, ...
                ColumnSpacing=8, BackgroundColor=th.Workspace);
            g.RowHeight = {'1x', 34}; g.ColumnWidth = {'1x', '1.15x'};

            % ---- left: the folders, as they are on disk ----
            [~, base] = fileparts(obj.App.Project.Root);
            left = raman.app.ui.Card(g, string(base), Fold="none", Undock=false);
            left.Panel.Layout.Row = 1; left.Panel.Layout.Column = 1;
            lg = uigridlayout(left.Body, [1 1], Padding=[4 4 4 4]);
            t = uitree(lg, Tooltip="The project's folders as they are on " + ...
                "disk. Beside each folder of data sits a settings.json recording " + ...
                "what produced it.");
            % ---- right: the folder picked ----
            right = raman.app.ui.Card(g, "Folder", Fold="none", Undock=false);
            right.Panel.Layout.Row = 1; right.Panel.Layout.Column = 2;
            rg = uigridlayout(right.Body, [2 1], Padding=[0 0 0 0], RowSpacing=6);
            rg.RowHeight = {196, '1x'};
            ui = struct('card', right, 'info', [], 'files', []);
            ui.info = raman.app.ui.InfoPanel(rg, OnAction=@(k) openFolder(k));
            ui.files = raman.app.ui.HtmlTable(rg, Title="Files", ...
                ColumnName={'Name', 'Size', 'Changed'}, ColumnWidth={'1x', 'auto', 'auto'}, ...
                Empty="No files");
            ui.files.FitHook = @() [];      % it fills the card, whatever it holds
            t.SelectionChangedFcn = @(src,~) obj.describeNode(src, ui);

            left.addTool("", @() obj.fillProjectTree(t, ui), Icon="reset", ...
                Tooltip="Read the folder again, picking up anything created since");
            left.addTool("", @() openFolder(obj.App.Project.Root), Icon="project", ...
                Tooltip="Open the project folder");

            b = uigridlayout(g, [1 3], Padding=[0 0 0 0], ColumnSpacing=8, ...
                BackgroundColor=th.Workspace);
            b.Layout.Row = 2; b.Layout.Column = [1 2];
            b.ColumnWidth = {'1x', 'fit', 90};
            uilabel(b, Text=string(obj.App.Project.Root), FontColor=th.Muted, ...
                Tooltip=string(obj.App.Project.Root));
            uibutton(b, Text="What has been superseded", ...
                Icon=raman.app.ui.Theme.icon("history", "ink"), ...
                ButtonPushedFcn=@(~,~) obj.showArchives());
            uibutton(b, Text="Close", ButtonPushedFcn=@(~,~) close(f));

            obj.fillProjectTree(t, ui);
            g.RowHeight = {'1x', 34};      % the cards fill the window
            rg.RowHeight = {196, '1x'};    % and the files fill their card
            raman.app.ui.Theme.apply(f);
        end

        function fillProjectTree(obj, t, ui)
            %FILLPROJECTTREE  Build the tree from what is actually on disk.
            %
            %   Walked from the folder rather than from raman.project.layout,
            %   so a folder you made yourself shows up beside the ones the app
            %   makes, and Refresh picks up anything created since.
            if isempty(obj.App.Project) || ~isgraphics(t), return, end
            delete(t.Children);
            root = obj.App.Project.Root;

            % Every layout key, so a described folder can be named even when
            % it is empty, and an undescribed one is still shown.
            L = raman.project.layout();
            keyByPath = containers.Map("KeyType", "char", "ValueType", "any");
            for i = 1:height(L)
                keyByPath(lower(char(strrep(L.Path(i), "/", filesep)))) = ...
                    struct('Key', L.Key(i), 'What', L.What(i));
            end

            [~, base] = fileparts(root);
            top = uitreenode(t, Text=string(base), ...
                Icon=raman.app.ui.Theme.icon("project", "tool"), ...
                NodeData=struct('Path', root, 'What', "Everything this analysis produced"));
            obj.addChildFolders(top, root, "", keyByPath);
            expand(top);
            if ~isempty(top.Children), expand(top.Children(1)); end
            t.SelectedNodes = top;
            obj.describeNode(t, ui);
        end

        function addChildFolders(obj, parent, folder, rel, keyByPath)
            %ADDCHILDFOLDERS  One node per subfolder, with its file count.
            d = dir(folder);
            d = d([d.isdir]);
            d = d(~ismember(string({d.name}), [".", ".."]));
            [~, order] = sort(lower(string({d.name})));
            d = d(order);
            for k = 1:numel(d)
                name = string(d(k).name);
                here = fullfile(folder, name);
                relHere = name;
                if strlength(rel) > 0, relHere = rel + filesep + name; end

                n = numel(dir(fullfile(here, "*")));
                files = dir(here);
                nFiles = nnz(~[files.isdir]);

                what = "";
                kk = lower(char(relHere));
                if isKey(keyByPath, kk)
                    what = keyByPath(kk).What;
                end

                label = name;
                if nFiles > 0
                    label = label + sprintf("  ·  %d", nFiles);
                end
                node = uitreenode(parent, Text=label, ...
                    Icon=raman.app.ui.Theme.icon("project", "tool"), ...
                    NodeData=struct('Path', here, 'What', what));
                obj.addChildFolders(node, here, relHere, keyByPath);
            end
        end

        function describeNode(~, t, ui)
            %DESCRIBENODE  The selected folder: what it is for, what is in
            %   it, and its files.
            if ~isstruct(ui) || ~isvalid(ui.info.Html), return, end
            s = t.SelectedNodes;
            if isempty(s), return, end
            nd = s(1).NodeData;
            if ~isstruct(nd) || ~isfield(nd, "Path"), return, end
            p = string(nd.Path);
            [~, nm] = fileparts(p);
            ui.card.setTitle(nm);
            d = dir(p);
            d = d(~ismember(string({d.name}), [".", ".."]));
            F = d(~[d.isdir]); nSub = nnz([d.isdir]);
            bytes = sum([F.bytes]);
            I = @raman.app.ui.InfoPanel.item;
            last = "--";
            if ~isempty(F)
                [~, k] = max([F.datenum]);
                last = string(datetime(F(k).datenum, ConvertFrom="datenum"), "dd MMM yyyy  HH:mm");
            end
            hasSettings = any(strcmpi({F.name}, "settings.json"));
            items = [I("Files", string(numel(F)), ifelse(isempty(F), "muted", "")) ...
                I("Subfolders", string(nSub), ifelse(nSub == 0, "muted", "")) ...
                I("Size", sizeText(bytes), "muted") ...
                I("Last change", last, "muted") ...
                I("Settings", ifelse(hasSettings, "recorded", "none"), ...
                    ifelse(hasSettings, "good", "muted"), ...
                    "settings.json: what produced this folder, read back to restore the values")];
            what = "";
            if isfield(nd, "What"), what = string(nd.What); end
            S = raman.app.ui.InfoPanel.section("Holds", items, Action="Open", Key=p, Note=what);
            ui.info.update(S);
            % The files, newest first.
            if isempty(F)
                ui.files.Data = table(strings(0,1), strings(0,1), strings(0,1), ...
                    VariableNames={'Name', 'Size', 'Changed'});
            else
                [~, o] = sort([F.datenum], "descend"); F = F(o);
                ui.files.Data = table(string({F.name})', ...
                    arrayfun(@sizeText, [F.bytes])', ...
                    string(datetime([F.datenum], ConvertFrom="datenum"), "dd MMM  HH:mm")', ...
                    VariableNames={'Name', 'Size', 'Changed'});
            end
        end

        function showArchives(obj)
            if isempty(obj.App.Project), return, end
            T = obj.App.Project.archives();
            f = raman.app.ui.window(Name="Archive", Position=[240 240 720 360]);
            raman.app.ui.Theme.claim(f);
            g = uigridlayout(f, [2 1]);
            g.RowHeight = {'fit', '1x'};
            if height(T) == 0
                uilabel(g, Text="Nothing has been superseded yet.", ...
                    FontColor=[0.3 0.4 0.3]);
            else
                uilabel(g, Text= ...
                    "Output that was replaced by a later run. Each folder keeps " + ...
                    "the same structure inside," + newline + ...
                    "so an old analysis stays readable and stays comparable " + ...
                    "with the one that replaced it.", FontColor=[0.4 0.4 0.45]);
            end
            uitable(g, Data=T);
        end

        % -----------------------------------------------------------------
        %  Writing each stage into the project
        % -----------------------------------------------------------------

        function tf = readyToSave(obj, key, what)
            %READYTOSAVE  Is there a project, and may we write over what is there?
            tf = false;
            if isempty(obj.App.Project), return, end
            if ~obj.App.Project.hasOutput(key), tf = true; return, end
            % Autosave writes a section every time its stage produces
            % something: every fit, every refit, every correction. Those are
            % a running record of where the analysis has got to, not a series
            % of results each worth keeping, so each one replaces the last:
            % the folder holds the current state and nothing else, and the
            % Archive does not fill with supersessions nobody asked for.
            % Setting OverwritePolicy to "archive" says you want them kept.
            if obj.App.AutoSave && obj.App.OverwritePolicy ~= "archive"
                obj.App.Project.clear(key);
                tf = true;
                return
            end
            % Already answered for this section this session: do it again
            % without asking. Refitting ten times should leave one set of
            % results, not ten dated archives of the nine you discarded.
            f = matlab.lang.makeValidName(key);
            if isfield(obj.Decided, f)
                switch obj.Decided.(f)
                    case "archive", obj.App.Project.archive(key); tf = true; return
                    case "replace", obj.App.Project.clear(key);   tf = true; return
                end
            end
            switch obj.App.OverwritePolicy
                case "replace"
                    obj.App.Project.clear(key); tf = true;
                case "archive"
                    obj.App.Project.archive(key); tf = true;
                otherwise
                    n = obj.App.Project.countFiles(key);
                    choice = uiconfirm(obj.App.Fig, sprintf( ...
                        "%s already holds %d file(s) from an earlier run.\n\n" + ...
                        "Keep the old one in the Archive folder, or replace it?\n\n" + ...
                        "Whichever you choose is used for this section for the " + ...
                        "rest of the session, so a run that saves repeatedly " + ...
                        "does not ask again.", ...
                        what, n), "This would overwrite earlier output", ...
                        Options=["Archive the old one", "Replace it", "Cancel"], ...
                        DefaultOption=1, CancelOption=3, Icon="warning");
                    switch choice
                        case "Archive the old one"
                            dest = obj.App.Project.archive(key);
                            obj.Decided.(f) = "archive";
                            obj.App.say("Previous %s moved to %s. Later saves " + ...
                                "this session will archive without asking.", what, dest);
                            tf = true;
                        case "Replace it"
                            obj.App.Project.clear(key);
                            obj.Decided.(f) = "replace";
                            obj.App.say("Replaced %s. Later saves this session " + ...
                                "will replace it without asking.", what);
                            tf = true;
                        otherwise
                            tf = false;
                    end
            end
        end

        function saveCorrectionsToProject(obj, stageSets, final)
            %SAVECORRECTIONSTOPROJECT  Each correction's output, in its own folder.
            if isempty(obj.App.Project), return, end
            if isempty(stageSets)
                return          % nothing was enabled; nothing to record
            end
            for k = 1:numel(stageSets)
                f = obj.saveCorrectionStep(stageSets(k).key, stageSets(k).set, ...
                    stageSets(k).settings, stageSets(k).what);
                if strlength(f) > 0
                    [~, leaf] = fileparts(f);
                    obj.App.note(sprintf("wrote %d spectra to %s", ...
                        stageSets(k).set.nSpectra, leaf), f);
                end
            end
            % The end of the chain, saved on its own so the fitting stage has
            % one obvious folder to point at.
            steps = strings(1, numel(stageSets));
            for k = 1:numel(stageSets), steps(k) = stageSets(k).key; end
            obj.saveCorrectionStep("corrected.final", final, ...
                struct('Chain', strjoin(steps, " -> "), ...
                       'nSpectra', final.nSpectra), ...
                "The final corrected folder");
            obj.saveReferencesToProject();
            obj.saveSession();
            obj.App.wrote(obj.App.Project.folder("corrected.final"), ...
                "Corrected data saved: %d step folder(s) plus final.", ...
                numel(stageSets));
        end

        function saveRawToProject(obj)
            %SAVERAWTOPROJECT  The spectra as loaded, plus the display variants.
            obj.saveRawVariant("all");
        end

        function folders = saveRawVariant(obj, which)
            %SAVERAWVARIANT  One of the four raw folders, or all of them.
            %
            %   which is "data", "offset", "norm", "normOffset" or "all".
            %
            %   The four hold the same spectra shown four ways: as loaded,
            %   with the waterfall offset baked in, normalised, and both, and
            %   the files are named the same in each, so 11K.txt, 11K_offset.txt,
            %   11K_norm.txt and 11K_norm_offset.txt are one measurement in
            %   four forms. A figure drawn from any of them is then a folder
            %   you can point at rather than a plot you have to reproduce.
            arguments
                obj
                which (1,1) string = "all"
            end
            folders = string.empty(1,0);
            if isempty(obj.App.Project)
                uialert(obj.App.Fig, "There is no project yet. File > New " + ...
                    "project chooses the folder everything is written to.", ...
                    "No project");
                return
            end
            if isempty(obj.App.Raw), return, end

            offset = obj.App.Ctrl.offset.Value;
            norm = string(obj.App.Ctrl.normalize.Value);
            % Asking for one variant by name and getting nothing deserves an
            % answer; "all" writes whatever the controls describe and says so
            % in the log, without complaining about what is switched off.
            askedOffset = ismember(which, ["offset" "normOffset"]);
            askedNorm   = ismember(which, ["norm" "normOffset"]);
            if askedOffset && offset <= 0
                uialert(obj.App.Fig, "The offset is 0, so the offset folder " + ...
                    "would be a copy of the data folder. Set an offset first.", ...
                    "Nothing to offset");
                return
            end
            if askedNorm && norm == "none"
                uialert(obj.App.Fig, "Normalise is set to none. Choose a " + ...
                    "convention first.", "Nothing to normalise");
                return
            end
            wantOffset = askedOffset || (which == "all" && offset > 0);
            wantNorm   = askedNorm   || (which == "all" && norm ~= "none");

            S = obj.App.Raw;
            names = obj.setNames(S);
            % Where the spectra first came from. After a reopen the folder box
            % names the project's own copy; the original is kept, not lost.
            origin = string(obj.App.Ctrl.folder.Value);
            if strcmpi(strip(origin, "right", filesep), ...
                    strip(string(obj.App.Project.folder("raw.data")), "right", filesep))
                try
                    old = obj.App.Project.loadSettings("raw");
                    if isfield(old, "Folder"), origin = string(old.Folder); end
                catch
                end
            end
            base = struct( ...
                'Folder', origin, ...
                'Pattern', string(obj.App.Ctrl.pattern.Value), ...
                'Recursive', logical(obj.App.Ctrl.recursive.Value), ...
                'Regrid', logical(obj.App.Ctrl.regrid.Value), ...
                'SortBy', string(obj.App.Ctrl.sortby.Value), ...
                'Included', numel(obj.App.includedIndices()), ...
                'nSpectra', S.nSpectra, ...
                'NamedBy', obj.nameVar(S), ...
                'Offset', offset, ...
                'Normalize', norm, ...
                'BackgroundRange', obj.backgroundRegion());
            % The section-level settings sit at the top of 01 Raw Data, where
            % they describe the whole load; each variant folder then records
            % only what makes it different.
            obj.App.Project.saveSettings("raw", base);

            N = [];
            if wantNorm, N = obj.normalizedSet(S, norm); end

            if ismember(which, ["data" "all"])
                folders(end+1) = obj.writeVariant("raw.data", S, names, "", 0, ...
                    struct('Source', "as loaded", 'nSpectra', S.nSpectra), ...
                    "The raw data folder");
            end
            if wantOffset && ismember(which, ["offset" "all"])
                folders(end+1) = obj.writeVariant("raw.offset", S, names, ...
                    "_Offset", offset, ...
                    struct('Offset', offset, 'Source', "raw.data"), ...
                    "The offset folder");
            end
            if wantNorm
                % 01 Raw Data/normalized/<max|background>/, and its offset/
                % subfolder when an offset is set: each kind of normalisation
                % keeps its own folder, so saving one never replaces another.
                [nkey, nlabel] = obj.normFolder(norm);
                % 10K_Max_Normalized.txt, 10K_Background_Normalized.txt
                nsuf = "_" + upper(extractBefore(nlabel, 2)) + ...
                    extractAfter(nlabel, 1) + "_Normalized";
                region = [];
                if norm == "region", region = obj.backgroundRegion(); end
                folders(end+1) = obj.writeVariant(nkey, N, names, ...
                    nsuf, 0, ...
                    struct('Method', nlabel, 'Region', region, ...
                           'Source', "raw.data"), ...
                    "The normalised (" + nlabel + ") folder");
                if offset > 0
                    folders(end+1) = obj.writeVariant(nkey + ".offset", N, names, ...
                        nsuf + "_Offset", offset, ...
                        struct('Method', nlabel, 'Offset', offset, ...
                               'Source', nkey), ...
                        "The normalised (" + nlabel + ") offset folder");
                end
            end

            folders = folders(strlength(folders) > 0);
            if isempty(folders), return, end
            obj.saveConditionsToProject();
            obj.saveSession();
            obj.App.wrote(folders(end), "Wrote %d spectra to %s", ...
                S.nSpectra, strjoin(obj.leafNames(folders), ", "));
            for f = folders(1:end-1)
                [~, leaf] = fileparts(f);
                obj.App.note(sprintf("wrote %d spectra to %s", S.nSpectra, leaf), f);
            end
        end

        function f = writeVariant(obj, key, S, names, suffix, offset, settings, what)
            %WRITEVARIANT  One raw folder, with the overwrite question asked once.
            f = "";
            if isempty(S), return, end
            if ~obj.readyToSave(key, what), return, end
            % Writing a folder of spectra is one file per spectrum, which is
            % not instant. The overwrite question, if there was one, has been
            % answered by now, so nothing is waiting behind this dialog.
            d = uiprogressdlg(obj.App.Fig, Title="Saving", ...
                Message=sprintf("Writing %d spectra to %s...", S.nSpectra, ...
                    regexprep(what, "^The ", "the ")), ...
                Indeterminate="on");
            closer = onCleanup(@() close(d));
            obj.App.Project.saveSet(S, key, Names=names, Suffix=suffix, ...
                Offset=offset, Settings=settings);
            clear closer
            f = obj.App.Project.folder(key);
            % Only the two folders that hold real intensities become sources a
            % later stage may work on. An offset is a way of drawing a figure,
            % not data, and correcting or fitting it would be meaningless.
            if key == "raw.data"
                obj.App.Sources.register(key, S, Folder=f);
            elseif startsWith(key, "raw.norm.") && ~endsWith(key, ".offset")
                obj.App.Sources.register("raw.norm", S, Folder=f);
            end
        end

        function v = nameVar(~, S)
            %NAMEVAR  The variable saved files are named after, or "".
            v = raman.app.ProjectIO.seriesVar(S);
        end

        function names = setNames(~, S)
            %SETNAMES  What each spectrum is called on disk: 11K, 300K, ...
            %
            %   A temperature series is named by its temperature, because that
            %   is what the file is about and what any later figure is keyed
            %   on. The same holds for a pressure, a field or a position; with
            %   none of them the spectrum keeps the name it was read under.
            %   Repeats get a suffix rather than overwriting each other.
            names = raman.app.ProjectIO.stems(S);
        end

        function L = leafNames(~, folders)
            L = strings(1, numel(folders));
            for k = 1:numel(folders)
                [~, leaf] = fileparts(folders(k));
                L(k) = leaf;
            end
        end

        % -----------------------------------------------------------------
        %  The master file: what was the same for every spectrum
        % -----------------------------------------------------------------

        function T = conditionsTable(obj)
            %CONDITIONSTABLE  The measurement conditions, with every field
            %   present even when it has not been filled in yet.
            fields = raman.app.ProjectIO.CONDITION_FIELDS;
            have = obj.App.Conditions;
            T = table(fields(:), strings(numel(fields),1), ...
                VariableNames=["Field" "Value"]);
            if ~isempty(have) && height(have) > 0
                for k = 1:height(have)
                    name = string(have.Field(k));
                    i = find(T.Field == name, 1);
                    if isempty(i)
                        T = [T; {name, string(have.Value(k))}]; %#ok<AGROW>
                    else
                        T.Value(i) = string(have.Value(k));
                    end
                end
            end
        end

        function saveConditionsToProject(obj)
            %SAVECONDITIONSTOPROJECT  Write the master file at the root.
            %   Written beside every save of the raw data, so the one file
            %   that says how the measurement was made cannot be forgotten.
            if isempty(obj.App.Project), return, end
            T = obj.conditionsTable();
            if all(strlength(T.Value) == 0), return, end
            try
                obj.App.Project.saveConditions(T);
            catch ME
                obj.App.say("Could not write the conditions file: %s", ME.message);
            end
        end

        function loadConditionsFromProject(obj)
            %LOADCONDITIONSFROMPROJECT  Put the master file back into the app.
            if isempty(obj.App.Project), return, end
            try
                T = obj.App.Project.loadConditions();
            catch
                return
            end
            if height(T) > 0, obj.App.Conditions = T; end
            try obj.App.Stages.data.refreshConditionsButton(); catch, end
        end

        function N = normalizedSet(obj, S, method)
            %NORMALIZEDSET  The set as stage 1 shows it when normalising.
            %
            %   The range comes from stage 1's own background box. It used to
            %   come from the Fit stage's range, which belongs to a different
            %   question entirely and silently changed what stage 1 drew and
            %   saved whenever a fit range was set.
            if method == "none", N = S; return, end
            r = obj.backgroundRegion();
            if method == "region" && isempty(r)
                error("raman:app:noBackgroundRange", ...
                    "Background normalisation divides by the mean over a " + ...
                    "range, so it needs one. Type bg from and to, or press " + ...
                    "Pick and drag across a featureless stretch of the plot.");
            end
            % Only background level is measured over the range. Max is the
            % spectrum's own maximum: restricting it to the background range
            % would divide by the largest bit of background instead.
            if method == "region"
                N = raman.correct.normalize(S, Method=method, Region=r);
            else
                N = raman.correct.normalize(S, Method=method);
            end
        end

        function [key, label] = normFolder(~, method)
            %NORMFOLDER  The folder under 01 Raw Data/normalized for METHOD.
            switch method
                case "max",    key = "raw.norm.max";        label = "max";
                case "region", key = "raw.norm.background"; label = "background";
                otherwise
                    error("raman:app:badNormalisation", ...
                        "Stage 1 normalises by none, max or background level; " + ...
                        "got '%s'.", method);
            end
        end

        function r = backgroundRegion(obj)
            %BACKGROUNDREGION  Stage 1's background range, [] when unset.
            r = [];
            C = obj.App.Ctrl;
            if ~isfield(C, "bgLo") || ~isgraphics(C.bgLo), return, end
            v = [C.bgLo.Value C.bgHi.Value];
            if v(2) > v(1), r = v; end
        end

        function tf = stepUnchanged(obj, key, settings)
            %STEPUNCHANGED  Does this section already hold exactly this result?
            %
            %   True when the folder has output and the settings recorded
            %   beside it are the same ones about to produce it again. The
            %   settings file is what every correction writes to say what made
            %   its contents, so comparing it is comparing the result.
            %
            %   Anything unreadable or unrecognised counts as changed: writing
            %   again is wasteful, and skipping a write that was needed is
            %   wrong, so the doubtful case takes the wasteful side.
            tf = false;
            if isempty(obj.App.Project), return, end
            if ~obj.App.Project.hasOutput(key), return, end
            try
                old = obj.App.Project.loadSettings(key);
            catch
                return
            end
            if isempty(old) || ~isstruct(old) || ~isstruct(settings), return, end
            tf = isequaln(obj.comparable(old), obj.comparable(settings));
        end

        function s = comparable(~, s)
            %COMPARABLE  A settings struct reduced to what identifies a result.
            %
            %   Two things stop a plain comparison working. SAVESETTINGS adds
            %   its own bookkeeping, SavedAt differs on every single write,
            %   and a JSON round trip returns strings as char and stands row
            %   vectors on end, so a Region written [100 200] reads back 2x1.
            %   Both sides are put in the same shape before comparing.
            if ~isstruct(s), return, end
            for f = ["When" "Written" "SavedAt" "Tool" "Version" "Section" "Elapsed"]
                if isfield(s, f), s = rmfield(s, f); end
            end
            n = fieldnames(s);
            for i = 1:numel(n)
                v = s.(n{i});
                if ischar(v) || isstring(v)
                    s.(n{i}) = reshape(string(v), 1, []);
                elseif isnumeric(v) || islogical(v)
                    s.(n{i}) = reshape(double(v), 1, []);
                end
            end
            s = orderfields(s);
        end

        function f = saveCorrectionStep(obj, key, S, settings, what)
            %SAVECORRECTIONSTEP  One correction's output and the settings used.
            %   Returns the folder written, or "" if nothing was. Announcing it
            %   is the caller's job, so a step saved on its own says so once
            %   rather than twice.
            f = "";
            if isempty(obj.App.Project) || isempty(S), return, end
            % A correction rerun with the settings it already holds would
            % write the identical files over the identical files, and, worse,
            % ask whether to archive them first. If nothing about this step
            % changed, the folder on disk is already the answer (checked
            % below, once the file naming is part of the settings).
            % One measurement, one stem in every folder, and a suffix that
            % says everything done to it so far: 10K.txt raw, then
            % 10K_DarkSubtracted, 10K_Dark_Si_Corrected,
            % 10K_Dark_Si_Filter_Corrected and 10K_BoseCorrected. Recorded in
            % the settings, so a folder written under older names is
            % rewritten rather than kept.
            tag = raman.app.ProjectIO.chainTag(S, key);
            suffix = "";
            if strlength(tag) > 0, suffix = "_" + tag; end
            settings.FileSuffix = suffix;
            if obj.stepUnchanged(key, settings)
                f = obj.App.Project.folder(key);
                return
            end
            if ~obj.readyToSave(key, what), return, end
            obj.App.Project.saveSet(S, key, Names=obj.setNames(S), ...
                Suffix=suffix, Settings=settings);
            f = obj.App.Project.folder(key);
        end

        function n = loadReferencesFromProject(obj)
            %LOADREFERENCESFROMPROJECT  The dark, white light, its dark and Si
            %   standard back from 01 Raw Data/references, each shown by the
            %   name of the file it was first picked from.
            n = 0;
            if isempty(obj.App.Project), return, end
            p = obj.App.Project.folder("raw.refs");
            if ~isfolder(p), return, end
            files = raman.app.ProjectIO.REF_FILES;
            from = obj.refOrigins();
            for k = string(fieldnames(files))'
                f = fullfile(p, files.(k) + ".txt");
                if ~isfile(f), continue, end
                try
                    s = raman.io.read(f);
                    if iscell(s), s = s{1}; end
                catch
                    continue
                end
                if isfield(from, k) && strlength(from.(k)) > 0
                    s.source = from.(k);
                    [~, s.name] = fileparts(from.(k));
                end
                obj.App.Refs.(k) = s;
                n = n + 1;
            end
            obj.App.Stages.correct.showReferences();
        end

        function from = refOrigins(obj)
            %REFORIGINS  Which file each saved reference was picked from.
            from = struct();
            f = fullfile(obj.App.Project.folder("raw.refs"), "references.json");
            if ~isfile(f), return, end
            try
                from = jsondecode(fileread(f));
                for k = string(fieldnames(from))', from.(k) = string(from.(k)); end
            catch
                from = struct();
            end
        end

        function saveReferencesToProject(obj, which)
            %SAVEREFERENCESTOPROJECT  The reference spectra into 01 Raw Data/
            %   references, each under a plain name (dark.txt, white light.txt,
            %   ...), with the file each came from noted in references.json.
            %   Called as soon as one is picked, so reopening the project
            %   brings them all back without asking for the files again.
            arguments
                obj
                which (1,:) string = string(fieldnames(raman.app.ProjectIO.REF_FILES))'
            end
            if isempty(obj.App.Project), return, end
            p = obj.App.Project.folder("raw.refs");
            if ~isfolder(p), mkdir(p); end
            files = raman.app.ProjectIO.REF_FILES;
            from = obj.refOrigins();
            any_ = false;
            for n = which
                s = obj.App.Refs.(n);
                f = fullfile(p, files.(n) + ".txt");
                if isempty(s)
                    % Taken away ("none"): the project forgets it too.
                    if isfile(f), delete(f); end
                    if isfield(from, n), from = rmfield(from, n); end
                    continue
                end
                fid = fopen(f, "w");
                if fid < 0, continue, end
                fprintf(fid, "%.6f\t%.8g\n", [s.x(:)'; s.y(:)']);
                fclose(fid);
                from.(n) = string(s.source);
                any_ = true;
            end
            writelines(jsonencode(from, PrettyPrint=true), ...
                fullfile(p, "references.json"));
            if any_, obj.App.note("saved the reference spectra", p); end
            if ~isempty(obj.App.Response)
                p = obj.App.Project.folder("corrected.refs");
                if ~isfolder(p), mkdir(p); end
                f = fullfile(p, "response curve.txt");
                fid = fopen(f, "w");
                if fid > 0
                    fprintf(fid, "%.6f\t%.8g\n", ...
                        [obj.App.Response.x(:)'; obj.App.Response.y(:)']);
                    fclose(fid);
                end
            end
        end

        function saveFitsToProject(obj)
            %SAVEFITSTOPROJECT  The model, the parameters and every fitted curve.
            if isempty(obj.App.Project) || isempty(obj.App.Fits), return, end
            if ~obj.readyToSave("fit", "The fitting folder"), return, end
            F = obj.App.Fits;

            obj.App.Project.saveTable(F.gofTable(), "fit.parameters", "gof");
            obj.App.Project.saveTable(F.paramTable(), "fit.parameters", "params");
            P = F.peakTable();
            if ~isempty(P)
                obj.App.Project.saveTable(P, "fit.parameters", "peaks");
            end

            % One file per spectrum: the data, the total fit, each component
            % and the residual, so any of it can be replotted elsewhere. Named
            % as the spectra are named everywhere else in the project, so a
            % fitted curve sits beside the data it was fitted to.
            folder = obj.App.Project.folder("fit.spectra");
            names = string.empty(1,0);
            if ~isempty(obj.App.Sources.current())
                names = obj.setNames(obj.App.Sources.current());
            end
            for k = 1:F.nSpectra
                R = F.Results{k};
                if isempty(R), continue, end
                D = table(R.x, R.y, R.yFit, R.Residual, ...
                    VariableNames=["x" "y" "fit" "residual"]);
                Tx = R.Model.evalTerms(R.P, R.x);
                for j = 1:numel(R.Model.labels)
                    D.(matlab.lang.makeValidName(R.Model.labels(j))) = Tx(:,j);
                end
                if numel(names) == F.nSpectra
                    nm = raman.project.Project.safeName(names(k));
                else
                    nm = raman.project.Project.safeName(R.Name);
                end
                writetable(D, fullfile(folder, nm + "_fit.csv"));
            end

            % Which folder of spectra was fitted is the first thing anyone
            % reading these results next year will want to know.
            srcKey = obj.App.Sources.Selected;
            s = struct( ...
                'Source', obj.App.Sources.labelOf(srcKey), ...
                'SourceKey', srcKey, ...
                'SourceFolder', obj.App.Sources.folderOf(srcKey), ...
                'Range', [obj.App.Ctrl.fitLo.Value obj.App.Ctrl.fitHi.Value], ...
                'Weights', string(obj.App.Ctrl.fitWeights.Value), ...
                'Solver', string(obj.App.Ctrl.fitSolver.Value), ...
                'Restarts', obj.App.Ctrl.fitStarts.Value, ...
                'BatchOrder', string(obj.App.Ctrl.fitOrder.Value), ...
                'Seed', string(obj.App.Ctrl.fitSeed.Value), ...
                'Background', obj.App.Stages.fit.backgroundRule(), ...
                'nFitted', F.nFitted, 'nSpectra', F.nSpectra, ...
                'Terms', strjoin(F.Template.labels, ", "), ...
                'Components', strjoin(componentNames(F.Template), ", "));
            obj.App.Project.saveSettings("fit", s);
            obj.App.Project.saveSettings("fit", modelStruct(F.Template), ...
                Name="model.json");
            obj.saveSession();
            obj.App.wrote(obj.App.Project.folder("fit"), ...
                "Fits, parameters and per-spectrum curves saved.");
        end

        function saveTracksToProject(obj)
            if isempty(obj.App.Project) || isempty(obj.App.Tracks), return, end
            if ~obj.readyToSave("fit.peaks", "The peaks folder"), return, end
            try
                obj.App.Tracks.Names = obj.App.PeakNames;
                obj.App.Tracks.write(obj.App.Project.folder("fit.peaks"), ...
                    Prefix="tracks", Flags=false);
            catch ME
                obj.App.say("Could not save the tracks: %s", ME.message);
                return
            end
            th = obj.App.Tracks.Thresholds;
            th.Excluded = nnz(obj.App.Tracks.Excluded);
            th.Flagged = obj.App.Tracks.nFlagged;
            th.Variable = obj.App.Tracks.Var;
            obj.App.Project.saveSettings("fit.peaks", th);
            obj.saveSession();
            obj.App.wrote(obj.App.Project.folder("fit.peaks"), ...
                "Peak tracks saved, with the per-peak files.");
        end

        function savePhysicsToProject(obj)
            %SAVEPHYSICSTOPROJECT  The Klemens fits into 04 Physics/anharmonic.
            %   The spectral weight and Your analysis tabs save their own
            %   folders (a folder per region; your analysis) as they go.
            if isempty(obj.App.Project), return, end
            obj.App.Stages.physics.saveToProject();
            if ~isempty(obj.App.External)
                obj.App.Project.saveTable(obj.App.External, "physics.external", ...
                    "external");
            end
            obj.saveSession();
            obj.App.wrote(obj.App.Project.folder("physics.anharmonic"), ...
                "Physics results saved.");
        end
    end
end

function v = ifelse(c, a, b)
if c, v = a; else, v = b; end
end

function txt = sizeText(nb)
%SIZETEXT  A byte count as people read it: "312 B", "4.2 MB".
units = ["B" "kB" "MB" "GB"]; u = 1;
while nb >= 1024 && u < 4, nb = nb / 1024; u = u + 1; end
if u == 1, txt = string(sprintf("%d %s", round(nb), units(u)));
else, txt = string(sprintf("%.1f %s", nb, units(u))); end
end
