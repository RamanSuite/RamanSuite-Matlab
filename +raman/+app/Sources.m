classdef Sources < handle
%SOURCES  The datasets a fit may be run on, and the folder each one came from.
%
%   Stages 1 and 2 each leave spectra behind: the raw data as loaded, then one
%   folder per correction; dark subtracted, Si calibrated, filter corrected,
%   Bose corrected, normalised, and the end of the chain. This class is the
%   list of them, so that what the later stages work on is a choice you make
%   rather than "whatever the pipeline happened to produce last". The honest
%   answer to "which data was this fitted to?" is then a folder you can point
%   at, and it is written into the settings.json beside the fit.
%
%   The registry holds each set in memory as it is produced and remembers the
%   folder it was written to. Reopening a project has nothing in memory, so
%   DISCOVER walks the project folders instead and the spectra are read back
%   from disk the moment one is chosen, which is what makes the corrections
%   you ran last week selectable today.
%
%       app.Sources.register("corrected.bose", S);   % stage 2 does this
%       app.Sources.labels()                         % what the picker shows
%       app.Sources.select("corrected.bose")         % what the fit will use
%       S = app.Sources.current();
%
%   The default is the Bose-corrected set when there is one: intensities
%   compared between temperatures have to have the thermal population divided
%   out first, so that is what a temperature series should normally be fitted
%   on. When it is absent the preference falls back down the chain.
%
%   See also RamanApp, raman.app.CorrectStage, raman.project.layout

    properties
        App                     % the RamanApp this belongs to
        % One row per available dataset. Set is empty for a source found on
        % disk and not read yet; Folder is "" for one never saved.
        List struct = struct('Key', {}, 'Label', {}, 'Set', {}, ...
                             'Folder', {}, 'Note', {})
        Selected (1,1) string = ""
    end

    properties (Access = private)
        % Set while a batch of sources is being added, so the window is
        % redrawn once at the end rather than after every one of them.
        Quiet (1,1) logical = false
    end

    properties (Constant)
        % Which source to fall back to, best first. Bose leads: see above.
        PREFERRED = ["corrected.bose" "corrected.final" "corrected.norm" ...
                     "corrected.baseline" "corrected.filter" "corrected.si" "corrected.dark" ...
                     "raw.norm" "raw.data"]
    end

    methods
        function obj = Sources(app)
            obj.App = app;
        end

        % -----------------------------------------------------------------
        %  What is available
        % -----------------------------------------------------------------

        function register(obj, key, S, opts)
            %REGISTER  Add or replace one dataset.
            %   register(KEY, S) with the spectra in hand; register(KEY, [],
            %   Folder=F) for one that is only on disk so far.
            arguments
                obj
                key (1,1) string
                S = []
                opts.Folder (1,1) string = ""
                opts.Note (1,1) string = ""
            end
            folder = opts.Folder;
            if strlength(folder) == 0, folder = obj.folderFor(key); end
            row = struct('Key', key, 'Label', raman.app.Sources.labelFor(key), ...
                'Set', S, 'Folder', folder, 'Note', opts.Note);
            i = obj.index(key);
            if isempty(i)
                obj.List(end+1) = row;
            else
                % Registering again keeps what we already knew about it.
                if isempty(S), row.Set = obj.List(i).Set; end
                if strlength(row.Note) == 0, row.Note = obj.List(i).Note; end
                obj.List(i) = row;
            end
            obj.sortList();
            % Redrawing the fit stage matters when the list changed or when
            % the data under the current choice did; a source registered again
            % in the background must not disturb what is on screen.
            if isempty(i)
                obj.refreshPicker();
            elseif obj.Selected == key
                if ~isempty(row.Set), obj.App.Working = row.Set; end
                obj.refreshPicker();
            end
        end

        function registerStages(obj, stageSets)
            %REGISTERSTAGES  The struct array the correction stage builds up.
            for k = 1:numel(stageSets)
                obj.register(stageSets(k).key, stageSets(k).set);
            end
        end

        function forget(obj, key)
            %FORGET  Drop one source, e.g. a normalisation that was turned off.
            i = obj.index(key);
            if isempty(i), return, end
            obj.List(i) = [];
            if obj.Selected == string(key)
                obj.Selected = "";
                obj.ensureSelection();
            end
            obj.refreshPicker();
        end

        function reset(obj)
            %RESET  Forget everything, a new folder was scanned.
            obj.List(:) = [];
            obj.Selected = "";
        end

        function tf = has(obj, key)
            tf = ~isempty(obj.index(key));
        end

        function k = keys(obj)
            if isempty(obj.List), k = string.empty(1,0); return, end
            k = string({obj.List.Key});
        end

        function L = labels(obj)
            if isempty(obj.List), L = string.empty(1,0); return, end
            L = string({obj.List.Label});
        end

        function L = labelOf(obj, key)
            %LABELOF  What this registry calls a source it holds.
            i = obj.index(key);
            if isempty(i)
                L = raman.app.Sources.labelFor(key);
            else
                L = string(obj.List(i).Label);
            end
        end

        function key = keyForLabel(obj, label)
            %KEYFORLABEL  The picker shows labels; the code works in keys.
            key = "";
            i = find(obj.labels() == string(label), 1);
            if ~isempty(i), key = string(obj.List(i).Key); end
        end

        function f = folderOf(obj, key)
            %FOLDEROF  Where this source is on disk, or "".
            f = "";
            i = obj.index(key);
            if ~isempty(i), f = string(obj.List(i).Folder); end
        end

        % -----------------------------------------------------------------
        %  Getting the data
        % -----------------------------------------------------------------

        function S = get(obj, key)
            %GET  The spectra for one source, read from its folder if need be.
            S = [];
            i = obj.index(key);
            if isempty(i), return, end
            S = obj.List(i).Set;
            if ~isempty(S), return, end
            f = string(obj.List(i).Folder);
            if strlength(f) == 0 || ~isfolder(f), return, end
            S = obj.loadFolder(f, Name=obj.List(i).Label);
            % Text files carry numbers, not units: what was Bose-corrected is
            % chi''(omega) again once it is read back.
            if ~isempty(S) && obj.boseApplied(key)
                S.yUnit = "chi";
            end
            obj.List(i).Set = S;            % read once, then kept
        end

        function tf = boseApplied(obj, key)
            %BOSEAPPLIED  Has the Bose correction been applied to this source?
            tf = string(key) == "corrected.bose";
            if tf || string(key) ~= "corrected.final" || isempty(obj.App.Project)
                return
            end
            try
                s = obj.App.Project.loadSettings("corrected.final");
                tf = isstruct(s) && isfield(s, "Chain") && ...
                    contains(string(s.Chain), "corrected.bose");
            catch
                tf = false;
            end
        end

        function S = reload(obj, key)
            %RELOAD  Read a source from its folder again, dropping the copy held.
            %   What is in memory and what is on disk can differ: metadata
            %   edited since the save, a folder written by something else,
            %   and this is how you say which one you mean.
            S = [];
            i = obj.index(key);
            if isempty(i), return, end
            f = string(obj.List(i).Folder);
            if strlength(f) == 0 || ~isfolder(f), return, end
            obj.List(i).Set = [];
            S = obj.get(key);
            if ~isempty(S) && obj.Selected == string(key)
                obj.App.Working = S;
            end
            obj.refreshPicker();
        end

        function S = current(obj)
            %CURRENT  The selected source, or empty when there is none.
            S = [];
            key = obj.ensureSelection();
            if strlength(key) == 0, return, end
            S = obj.get(key);
        end

        function tf = select(obj, key)
            %SELECT  Make one source the data the later stages work on.
            tf = false;
            key = string(key);
            S = obj.get(key);
            if isempty(S), return, end
            obj.Selected = key;
            obj.App.Working = S;
            tf = true;
            obj.refreshPicker();
        end

        function key = ensureSelection(obj)
            %ENSURESELECTION  Keep the choice valid as the list changes.
            key = obj.Selected;
            if strlength(key) > 0 && obj.has(key), return, end
            key = obj.default();
            obj.Selected = key;
            if strlength(key) == 0, return, end
            S = obj.get(key);
            if ~isempty(S), obj.App.Working = S; end
        end

        function key = default(obj)
            %DEFAULT  Bose corrected when there is one; see PREFERRED.
            key = "";
            k = obj.keys();
            if isempty(k), return, end
            for p = obj.PREFERRED
                if ismember(p, k), key = p; return, end
            end
            key = k(end);
        end

        function txt = describe(obj, key)
            %DESCRIBE  One line saying what a source is and where it came from.
            txt = "";
            i = obj.index(key);
            if isempty(i), return, end
            r = obj.List(i);
            bits = string(r.Label);
            if ~isempty(r.Set)
                bits(end+1) = sprintf("%d spectra", r.Set.nSpectra);
            elseif strlength(r.Folder) > 0
                bits(end+1) = "read from its folder when chosen";
            end
            if strlength(r.Note) > 0, bits(end+1) = r.Note; end
            if strlength(r.Folder) > 0, bits(end+1) = r.Folder; end
            txt = strjoin(bits, " · ");
        end

        % -----------------------------------------------------------------
        %  Sources that are on disk rather than in memory
        % -----------------------------------------------------------------

        function n = discover(obj)
            %DISCOVER  Offer the folders a project already holds.
            %   Called when a project is opened: nothing is in memory, but the
            %   spectra are on disk, so every folder that holds anything
            %   becomes a source, read when it is chosen.
            n = 0;
            if isempty(obj.App.Project), return, end
            % Nothing is chosen until the whole folder has been walked:
            % settling on the first source found would mean the raw data
            % every time, when the Bose-corrected folder is the default.
            hadChoice = strlength(obj.Selected) > 0 && obj.has(obj.Selected);
            obj.Quiet = true;
            C = raman.app.Sources.catalogue();
            for k = 1:numel(C)
                key = string(C(k).Key);
                if obj.has(key) && ~isempty(obj.List(obj.index(key)).Set)
                    continue            % already in memory this session
                end
                try
                    if obj.App.Project.countFiles(key) == 0, continue, end
                    folder = obj.App.Project.folder(key, Create=false);
                catch
                    continue
                end
                obj.register(key, [], Folder=folder, Note="saved earlier");
                n = n + 1;
            end
            obj.Quiet = false;
            if ~hadChoice, obj.Selected = ""; end
            obj.ensureSelection();
            obj.refreshPicker();
        end

        function key = addFolder(obj, folder, opts)
            %ADDFOLDER  A folder of spectra that is not one of the project's.
            arguments
                obj
                folder (1,1) string
                opts.Select (1,1) logical = true
                opts.Pattern (1,1) string = ""
            end
            key = "";
            if ~isfolder(folder), return, end
            [~, leaf] = fileparts(folder);
            S = obj.loadFolder(folder, Name=leaf, Pattern=opts.Pattern);
            if isempty(S), return, end
            key = "folder:" + folder;
            row = struct('Key', key, 'Label', "folder:  " + leaf, 'Set', S, ...
                'Folder', folder, 'Note', "chosen by hand");
            i = obj.index(key);
            if isempty(i), obj.List(end+1) = row; else, obj.List(i) = row; end
            obj.sortList();
            if opts.Select, obj.select(key); else, obj.refreshPicker(); end
        end

        function S = loadFolder(obj, folder, opts)
            %LOADFOLDER  Read a folder of saved spectra back into a set.
            %   The metadata.csv the project writes beside the spectra fills in
            %   variables the filename rules did not produce, so a Temperature
            %   that came from a header last week is still there today.
            arguments
                obj
                folder (1,1) string
                opts.Name (1,1) string = ""
                opts.Pattern (1,1) string = ""
            end
            pattern = opts.Pattern;
            if strlength(pattern) == 0
                pattern = "*" + raman.project.Project.SPECTRUM_EXT;
            end
            sortBy = "";
            if isfield(obj.App.Ctrl, "sortby") && isgraphics(obj.App.Ctrl.sortby)
                sortBy = string(obj.App.Ctrl.sortby.Value);
                if sortBy == "(none)", sortBy = ""; end
            end
            regrid = false;
            if isfield(obj.App.Ctrl, "regrid") && isgraphics(obj.App.Ctrl.regrid)
                regrid = logical(obj.App.Ctrl.regrid.Value);
            end
            try
                S = raman.io.scanFolder(folder, Pattern=pattern, ...
                    Rules=obj.App.Rules, SortBy=sortBy, Regrid=regrid, ...
                    Name=opts.Name, Verbose=false);
            catch ME
                obj.App.say("Could not read %s: %s", folder, ME.message);
                S = [];
                return
            end
            S = raman.app.Sources.mergeSavedMeta(S, folder);
            % A saved folder lists 11K, 120K, 60K; the series is in
            % temperature order, and every stage expects it that way.
            if strlength(sortBy) == 0 && ~isempty(S) && ...
                    ismember("Temperature", S.vars) && ...
                    isnumeric(S.meta.Temperature) && all(isfinite(S.meta.Temperature))
                S = S.sortBy("Temperature");
            end
        end
    end

    methods (Access = private)
        function i = index(obj, key)
            i = find(obj.keys() == string(key), 1);
        end

        function sortList(obj)
            %SORTLIST  Pipeline order, with anything unknown after it.
            if numel(obj.List) < 2, return, end
            C = raman.app.Sources.catalogue();
            known = string({C.Key});
            rank = zeros(1, numel(obj.List));
            for k = 1:numel(obj.List)
                i = find(known == string(obj.List(k).Key), 1);
                if isempty(i), rank(k) = numel(known) + k; else, rank(k) = i; end
            end
            [~, ord] = sort(rank);
            obj.List = obj.List(ord);
        end

        function refreshPicker(obj)
            %REFRESHPICKER  Keep the pickers that name a source in step.
            if obj.Quiet, return, end
            if isempty(obj.App.Ctrl) || ~isfield(obj.App.Ctrl, "fitSource")
                return
            end
            if ~isgraphics(obj.App.Ctrl.fitSource), return, end
            obj.App.refreshSourcePickers();
        end

        function f = folderFor(obj, key)
            %FOLDERFOR  Where the project would have written this source.
            f = "";
            if isempty(obj.App.Project) || startsWith(key, "folder:"), return, end
            try
                f = obj.App.Project.folder(key, Create=false);
            catch
                f = "";                 % a key the layout does not know
            end
            % Normalised raw data lives one level down, a folder per kind of
            % normalisation; the source is whichever was written last.
            if key == "raw.norm" && strlength(f) > 0
                best = -Inf; pick = "";
                for sub = ["max" "background"]
                    d = dir(fullfile(f, sub, "*.txt"));
                    if ~isempty(d) && max([d.datenum]) > best
                        best = max([d.datenum]); pick = string(fullfile(f, sub));
                    end
                end
                if strlength(pick) > 0, f = pick; end
            end
        end
    end

    methods (Static)
        function C = catalogue()
            %CATALOGUE  Every source the pipeline can produce, in order.
            %   The key is the project layout key, so a source and the folder
            %   it is written to cannot drift apart.
            C = struct( ...
                'Key', { "raw.data", "raw.norm", ...
                         "corrected.dark", "corrected.si", ...
                         "corrected.filter", "corrected.baseline", "corrected.norm", ...
                         "corrected.bose", "corrected.final" }, ...
                'Label', { "1  Raw, as loaded", "1  Raw, normalised", ...
                           "2  Dark subtracted", "2  Si calibrated", ...
                           "2  Filter corrected", "2  Baseline subtracted", "2  Normalised", ...
                           "2  Bose corrected", "2  Final, end of the pipeline" });
        end

        function L = labelFor(key)
            %LABELFOR  What the picker calls a source.
            C = raman.app.Sources.catalogue();
            i = find(string({C.Key}) == string(key), 1);
            if isempty(i)
                L = string(key);
            else
                L = string(C(i).Label);
            end
        end

        function S = mergeSavedMeta(S, folder)
            %MERGESAVEDMETA  Put back metadata the filename rules did not find.
            if isempty(S), return, end
            f = fullfile(folder, "metadata.csv");
            if ~isfile(f), return, end
            try
                M = raman.project.Project.readCsv(f);
            catch
                return
            end
            v = string(M.Properties.VariableNames);
            if height(M) ~= S.nSpectra, return, end
            % Match on the name the file was actually written under, since a
            % saved folder renames its spectra (11K.txt for a temperature
            % series); fall back to the original name for older folders.
            tf = false; loc = [];
            if ismember("SavedAs", v)
                [tf, loc] = ismember(S.meta.Name, string(M.SavedAs));
            end
            if ~all(tf) && ismember("Name", v)
                [tf, loc] = ismember(S.meta.Name, string(M.Name));
            end
            if isempty(tf) || ~all(tf), return, end
            M = M(loc, :);
            for name = setdiff(v, ["Name" "Source" "SavedAs"], "stable")
                col = M.(name);
                have = string(S.meta.Properties.VariableNames);
                if ~ismember(name, have)
                    S.meta.(name) = col;
                elseif isnumeric(S.meta.(name)) && ~any(isfinite(S.meta.(name)))
                    S.meta.(name) = col;   % nothing was parsed; use what was saved
                end
            end
        end
    end
end
