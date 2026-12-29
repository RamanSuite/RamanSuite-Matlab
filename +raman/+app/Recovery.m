classdef Recovery < handle
%RECOVERY  A quiet backup of the work, so a crash or a hang loses nothing.
%
%       R = raman.app.Recovery(app)      % started by RamanApp
%       R.backupNow()                    % at once
%       R.offerRestore()                 % after a project is opened
%
%   Every few minutes (Settings > Saving: Recovery backup, 5 min by
%   default) everything held in memory; the spectra, the corrected data,
%   the model and its peak names, the fits, the final set, the snapshots,
%   the fit tree's branches and the window's settings; is written to one
%   file, recovery.mat, in the project's Settings/recovery folder (or, with
%   no project open, in MATLAB's preferences folder). It is written to a
%   temporary file first and then moved, so a crash in the middle of a
%   backup never leaves a broken one; the one before is kept beside it.
%
%   While a window is open, a small lock file says so. A clean close
%   removes it. Found on opening, it means the last session ended without
%   closing (MATLAB crashed, or was stopped while hung) and the backup
%   is offered back.
%
%   This is separate from auto save (which writes each stage's output into
%   the project as it runs) and from Save: it is a safety net, not output.
%
%   See also RamanApp, raman.app.ProjectIO

    properties
        App
        Timer = []
        Id (1,1) string = ""          % this window, in the lock file
        Folder (1,1) string = ""      % where the lock and the backup are
        LastBackup = NaT
    end

    properties (Dependent)
        Enabled
        Minutes
    end

    methods
        function obj = Recovery(app)
            obj.App = app;
            obj.Id = string(char(java.util.UUID.randomUUID()));
            obj.start();      % the lock is taken by offerRestore, once the
                              % folder (a project's, or none) is known
        end

        function v = get.Enabled(~), v = logical(raman.app.Prefs.get("Backup", true)); end
        function v = get.Minutes(~), v = double(raman.app.Prefs.get("BackupMinutes", 5)); end

        function setEnabled(obj, v)
            raman.app.Prefs.set("Backup", logical(v));
            obj.start();
        end

        function setMinutes(obj, m)
            raman.app.Prefs.set("BackupMinutes", max(1, round(m)));
            obj.start();
        end

        function start(obj)
            %START  (Re)start the timer under the current settings.
            obj.stop();
            if ~obj.Enabled, return, end
            p = 60 * obj.Minutes;
            obj.Timer = timer(Name="RamanSuite recovery", Period=p, StartDelay=p, ...
                ExecutionMode="fixedSpacing", BusyMode="drop", ...
                TimerFcn=@(~, ~) obj.backupNow(Quiet=true));
            start(obj.Timer);
        end

        function stop(obj)
            if ~isempty(obj.Timer) && isvalid(obj.Timer)
                stop(obj.Timer); delete(obj.Timer);
            end
            obj.Timer = [];
        end

        function f = folderFor(obj)
            %FOLDERFOR  The project's Settings/recovery, or one of MATLAB's own.
            P = obj.App.Project;
            if ~isempty(P)
                f = string(fullfile(P.Root, "Settings", "recovery"));
            else
                f = string(fullfile(prefdir, "RamanSuite", "recovery"));
            end
        end

        function useFolder(obj, f)
            %USEFOLDER  Move the lock to F (a project was opened or closed).
            obj.releaseLock();
            obj.Folder = f;
            try
                if ~isfolder(f), mkdir(f); end
                fid = fopen(fullfile(f, "session.lock"), "w");
                if fid > 0
                    fprintf(fid, "%s\n%s\n", obj.Id, string(datetime("now")));
                    fclose(fid);
                end
            catch
            end
        end

        function releaseLock(obj)
            if strlength(obj.Folder) == 0, return, end
            lk = fullfile(obj.Folder, "session.lock");
            try
                if isfile(lk)
                    id = strip(string(splitlines(fileread(lk))));
                    if ~isempty(id) && id(1) == obj.Id, delete(lk); end
                end
            catch
            end
        end

        function delete(obj)
            %DELETE  A clean close: no timer left running, no lock left behind.
            obj.stop();
            obj.releaseLock();
        end

        % -----------------------------------------------------------------
        function ok = backupNow(obj, opts)
            %BACKUPNOW  Everything in memory, into recovery.mat.
            arguments
                obj
                opts.Quiet (1,1) logical = false
            end
            ok = false;
            app = obj.App;
            try
                if ~isvalid(app) || isempty(app.Fig) || ~isvalid(app.Fig), return, end
                if isempty(app.Raw) && (isempty(app.Model) || app.Model.nTerms == 0)
                    return                       % nothing worth keeping yet
                end
                B = obj.collect();
                f = obj.Folder;
                if ~isfolder(f), mkdir(f); end
                tmp = fullfile(f, "recovery.tmp.mat");
                save(tmp, "B", "-v7");
                cur = fullfile(f, "recovery.mat");
                if isfile(cur), movefile(cur, fullfile(f, "recovery_previous.mat"), "f"); end
                movefile(tmp, cur, "f");
                obj.LastBackup = datetime("now");
                ok = true;
                if ~opts.Quiet
                    app.say("Backed up to %s.", f);
                else
                    app.note("recovery backup written", f);
                end
            catch ME
                if ~opts.Quiet, app.say("Backup failed: %s", ME.message); end
            end
        end

        function B = collect(obj)
            %COLLECT  What a restore needs, as one struct.
            app = obj.App;
            fs = app.Stages.fit; cs = app.Stages.correct;
            B = struct('When', datetime("now"), 'Project', "", 'Folder', "", ...
                'Raw', app.Raw, 'Working', app.Working, 'Steps', [], ...
                'Model', app.Model, 'PeakNames', app.PeakNames, ...
                'FitResult', app.FitResult, 'Fits', app.Fits, 'FinalFits', app.FinalFits, ...
                'Snapshots', fs.Snapshots, 'Branches', [], 'RootChoice', fs.RootChoice, ...
                'Session', struct());
            if ~isempty(app.Project), B.Project = string(app.Project.Root); end
            try, B.Folder = string(app.Ctrl.folder.Value); catch, end
            try, B.Steps = cs.Steps; catch, end
            % The tracks are rebuilt from the series on restore.
            if ~isempty(fs.Branches), B.Branches = rmfield(fs.Branches, "Tracks"); end
            try, B.Session = app.IO.sessionSettings(); catch, end
        end

        % -----------------------------------------------------------------
        function tf = crashed(obj, f)
            %CRASHED  Did the last session in F end without closing?
            tf = false;
            lk = fullfile(f, "session.lock");
            if ~isfile(lk) || ~isfile(fullfile(f, "recovery.mat")), return, end
            try
                id = strip(string(splitlines(fileread(lk))));
                tf = isempty(id) || id(1) ~= obj.Id;
            catch
                tf = true;
            end
        end

        function offerRestore(obj)
            %OFFERRESTORE  After opening: if the last session there crashed,
            %   say when its backup was made and offer it back.
            f = obj.folderFor();
            wasCrash = obj.crashed(f);
            obj.useFolder(f);
            if ~wasCrash || ~obj.App.Interactive, return, end
            try
                d = load(fullfile(f, "recovery.mat"), "B"); B = d.B;
            catch
                return
            end
            msg = sprintf("RamanSuite did not close properly last time. Work backed up " + ...
                "at %s can be restored: %s.", string(B.When, "dd MMM HH:mm"), obj.describe(B));
            uiconfirm(obj.App.Fig, msg, "Restore unsaved work?", ...
                Options=["Restore", "Not now"], DefaultOption=1, CancelOption=2, ...
                Icon="question", CloseFcn=@(~, ev) answer(ev.SelectedOption));
            function answer(o)
                if o == "Restore", obj.restore(B); end
            end
        end

        function s = describe(~, B)
            bits = strings(1, 0);
            if ~isempty(B.Raw), bits(end+1) = sprintf("%d spectra", B.Raw.nSpectra); end
            if ~isempty(B.Model) && B.Model.nTerms > 0
                bits(end+1) = sprintf("a model of %d terms", B.Model.nTerms);
            end
            if ~isempty(B.Fits), bits(end+1) = sprintf("%d fits", B.Fits.nFitted); end
            if ~isempty(B.Snapshots), bits(end+1) = sprintf("%d snapshots", numel(B.Snapshots)); end
            if isempty(bits), bits = "the window's settings"; end
            s = strjoin(bits, ", ");
        end

        function restore(obj, B)
            %RESTORE  Put a backup back: data, corrections, model, fits,
            %   snapshots, branches and the window's settings.
            app = obj.App;
            app.ensureBuilt();
            fs = app.Stages.fit;
            try, app.IO.applySession(B.Session); catch, end
            if ~isempty(B.Raw)
                if strlength(B.Folder) > 0, try, app.Ctrl.folder.Value = B.Folder; catch, end, end
                app.Stages.data.adoptRaw(B.Raw);
            end
            if ~isempty(B.Steps)
                try
                    app.Stages.correct.Steps = B.Steps;
                    app.Sources.registerStages(B.Steps);
                    app.Working = B.Working;
                    app.Sources.register("corrected.final", B.Working);
                    app.Sources.select(app.Sources.default());
                    app.Stages.correct.refreshStepInputs();
                catch
                end
            end
            app.Restoring = true;
            app.Model = B.Model;
            app.Restoring = false;
            app.PeakNames = B.PeakNames;
            app.Fits = B.Fits; app.FitResult = B.FitResult; app.FinalFits = B.FinalFits;
            fs.Snapshots = B.Snapshots;
            fs.RootChoice = B.RootChoice;
            if ~isempty(B.Branches)
                Br = B.Branches;
                for i = 1:numel(Br)
                    Br(i).Tracks = [];
                    try, Br(i).Tracks = raman.peaks.track(Br(i).Series); catch, end
                end
                fs.Branches = orderfields(Br, fieldnames(fs.Branches));
            end
            app.refreshFitSpectra();
            app.refreshParamTable();
            try, fs.refreshFitPlot(); catch, end
            if ~isempty(app.FinalFits), app.Stages.peaks.useFinalFits(Quiet=true); end
            app.say("Restored the work backed up at %s.", string(B.When, "HH:mm"));
        end
    end
end
