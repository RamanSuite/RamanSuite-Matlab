classdef Project < handle
%PROJECT  A folder on disk that holds everything one analysis produces.
%
%   A project is a root folder with a fixed structure (see
%   raman.project.layout): the raw spectra as loaded, each correction step in
%   its own folder, the fits, the physics, the figures and a report. Beside
%   every folder of data sits a settings.json saying what produced it, which
%   is what lets the app open again next week and put the same values back in
%   the boxes.
%
%       P = raman.project.Project("D:\work\TbFeO3 2025", Create=true);
%       P.tree                                  % what the structure is
%       P.saveSet(S, "raw.data", Settings=s);   % spectra + the settings used
%       s = P.loadSettings("raw");              % put them back
%
%   NOTHING IS SILENTLY OVERWRITTEN.  Writing into a section that already holds
%   output requires a decision: replace it, or archive it first. ARCHIVE moves
%   the old contents into Archive/<date>_<time>/ keeping the same structure, so
%   a superseded analysis stays readable and stays where it can be compared.
%
%       P.archive("fit");        % move 03 Fitting aside, dated
%       P.clear("fit");          % or throw it away, deliberately
%
%   A project is a handle object: it *is* the folder, and passing it around
%   does not copy it.
%
%   See also raman.project.layout, RamanApp

    properties (SetAccess = private)
        Root (1,1) string = ""
        Name (1,1) string = ""
        Created datetime = NaT
    end

    properties
        % Written into every settings file, so a folder of output can always
        % be traced back to the version of the code that made it.
        Tool (1,1) string = "RamanSuite"
    end

    properties (Constant)
        MANIFEST = "project.json"
        SETTINGS_FILE = "settings.json"
        SPECTRUM_EXT = ".txt"
        CONDITIONS = "measurement conditions.csv"
    end

    methods
        function obj = Project(root, opts)
            %PROJECT  Open an existing project folder, or create one.
            arguments
                root (1,1) string
                opts.Create (1,1) logical = false
                opts.Name (1,1) string = ""
            end
            root = string(fullpath(root));
            if ~isfolder(root)
                if ~opts.Create
                    error("raman:project:noRoot", ...
                        "No project folder at %s. Pass Create=true to make one.", ...
                        root);
                end
                [ok, msg] = mkdir(root);
                if ~ok
                    error("raman:project:cannotCreate", ...
                        "Could not create %s: %s", root, msg);
                end
            end
            obj.Root = root;
            [~, base] = fileparts(root);
            obj.Name = opts.Name;
            if strlength(obj.Name) == 0, obj.Name = string(base); end

            manifest = fullfile(root, obj.MANIFEST);
            if isfile(manifest)
                m = raman.project.Project.readJson(manifest);
                if isfield(m, "Created")
                    obj.Created = datetime(m.Created, ...
                        InputFormat="yyyy-MM-dd HH:mm:ss");
                end
                if isfield(m, "Name") && strlength(opts.Name) == 0
                    obj.Name = string(m.Name);
                end
            else
                obj.Created = datetime("now");
            end
            obj.writeManifest();
        end

        % -----------------------------------------------------------------
        %  Paths
        % -----------------------------------------------------------------
        function p = folder(obj, key, opts)
            %FOLDER  The absolute path of a section, created if it is not there.
            %
            %   P.folder("corrected.bose")
            %   P.folder("figures.raw", Sub="waterfall")   % a folder per figure
            arguments
                obj
                key (1,1) string
                opts.Sub (1,1) string = ""
                opts.Create (1,1) logical = true
            end
            rel = raman.project.Project.relPath(key);
            p = string(fullfile(obj.Root, rel));
            if strlength(opts.Sub) > 0
                p = string(fullfile(p, raman.project.Project.safeName(opts.Sub)));
            end
            if opts.Create && ~isfolder(p), mkdir(p); end
        end

        function tf = hasOutput(obj, key)
            %HASOUTPUT  Does this section already hold anything?
            %   Asked before writing, so the app can offer to archive rather
            %   than quietly replacing a previous analysis.
            % Files, counted through subfolders. An empty section that has
            % merely been created is not output, and must not trigger the
            % "this would overwrite something" prompt.
            tf = obj.countFiles(key) > 0;
        end

        function n = countFiles(obj, key)
            p = obj.folder(key, Create=false);
            if ~isfolder(p), n = 0; return, end
            d = dir(fullfile(p, "**", "*"));
            n = nnz(~[d.isdir]);
        end

        function obj = build(obj)
            %BUILD  Create every folder of the structure at once.
            L = raman.project.layout();
            for k = 1:height(L)
                p = fullfile(obj.Root, L.Path(k));
                if ~isfolder(p), mkdir(p); end
            end
            obj.writeManifest();
        end

        function T = tree(obj, opts)
            %TREE  The structure, with what is in each part of it.
            arguments
                obj
                opts.Print (1,1) logical = true
            end
            L = raman.project.layout();
            n = height(L);
            files = zeros(n,1); made = false(n,1);
            for k = 1:n
                p = fullfile(obj.Root, L.Path(k));
                made(k) = isfolder(p);
                if made(k)
                    d = dir(fullfile(p, "*"));
                    files(k) = nnz(~[d.isdir]);
                end
            end
            T = L;
            T.Exists = made;
            T.Files = files;
            if opts.Print
                fprintf("\n  %s\n  %s\n", obj.Root, repmat('-', 1, 72));
                for k = 1:n
                    depth = count(L.Path(k), "/");
                    pad = repmat(' ', 1, 2 + 2*depth);
                    [~, leaf] = fileparts(L.Path(k));
                    mark = "   ";
                    if made(k), mark = " . "; end
                    if files(k) > 0, mark = sprintf("%3d", files(k)); end
                    fprintf("  %s %s%-28s %s\n", mark, pad, leaf, L.What(k));
                end
                fprintf("  %s\n  a number is how many files are there\n\n", ...
                    repmat('-', 1, 72));
            end
        end

        % -----------------------------------------------------------------
        %  Saving data
        % -----------------------------------------------------------------
        function files = saveSet(obj, S, key, opts)
            %SAVESET  Write a SpectrumSet into a section, one file per spectrum.
            %
            %   P.saveSet(S, "corrected.bose", Settings=s)
            %
            %   Files are two-column tab-separated text named after each
            %   spectrum, the format the rest of this project already reads,
            %   and the one Origin opens without being asked twice. The
            %   metadata table goes beside them as metadata.csv, and SETTINGS
            %   as settings.json.
            arguments
                obj
                S
                key (1,1) string
                opts.Settings struct = struct()
                opts.Names (1,:) string = string.empty(1,0)
                opts.Suffix (1,1) string = ""
                opts.Offset (1,1) double = 0
                opts.Metadata (1,1) logical = true
                opts.Format (1,1) string = "%.6f\t%.8g\n"
            end
            if ~isa(S, "raman.SpectrumSet")
                error("raman:project:notASet", ...
                    "saveSet writes a raman.SpectrumSet; got a %s.", class(S));
            end
            if ~isempty(opts.Names) && numel(opts.Names) ~= S.nSpectra
                error("raman:project:namesMismatch", ...
                    "Names has %d entries for %d spectra.", ...
                    numel(opts.Names), S.nSpectra);
            end
            p = obj.folder(key);
            files = strings(1, S.nSpectra);
            saved = strings(S.nSpectra, 1);
            for k = 1:S.nSpectra
                s = S.get(k);
                if isempty(opts.Names)
                    nm = s.name;
                else
                    nm = opts.Names(k);
                end
                if strlength(nm) == 0, nm = sprintf("spectrum_%03d", k); end
                nm = raman.project.Project.safeName(nm) + opts.Suffix;
                f = fullfile(p, nm + obj.SPECTRUM_EXT);
                y = s.y + (k-1) * opts.Offset;
                writeSpectrum(f, s.x, y, opts.Format);
                files(k) = string(f);
                saved(k) = nm;
            end
            if opts.Metadata && ~isempty(S.meta)
                % SavedAs is what the file is actually called here, which is
                % how a folder read back later finds the metadata that
                % produced it even though it was renamed on the way in.
                M = S.meta;
                M.SavedAs = saved;
                writetable(M, fullfile(p, "metadata.csv"));
            end
            if ~isempty(fieldnames(opts.Settings))
                obj.saveSettings(key, opts.Settings);
            end
        end

        function f = saveTable(obj, T, key, name, opts)
            %SAVETABLE  Write one table into a section as CSV.
            arguments
                obj
                T table
                key (1,1) string
                name (1,1) string
                opts.Sub (1,1) string = ""
            end
            p = obj.folder(key, Sub=opts.Sub);
            f = string(fullfile(p, raman.project.Project.safeName(name) + ".csv"));
            writetable(T, f);
        end

        % -----------------------------------------------------------------
        %  Settings
        % -----------------------------------------------------------------
        function f = saveSettings(obj, key, s, opts)
            %SAVESETTINGS  Record what produced a section's contents.
            arguments
                obj
                key (1,1) string
                s struct
                opts.Sub (1,1) string = ""
                opts.Name (1,1) string = ""
            end
            p = obj.folder(key, Sub=opts.Sub);
            name = opts.Name;
            if strlength(name) == 0, name = obj.SETTINGS_FILE; end
            s.SavedAt = string(datetime("now"), "yyyy-MM-dd HH:mm:ss");
            s.Tool = obj.Tool;
            s.Section = key;
            f = string(fullfile(p, name));
            raman.project.Project.writeJson(f, s);
        end

        function s = loadSettings(obj, key, opts)
            %LOADSETTINGS  Read a section's settings back, or an empty struct.
            %   Returns empty rather than erroring when a section has never
            %   been written: "load the previous values" should be a no-op on a
            %   fresh project, not a failure.
            arguments
                obj
                key (1,1) string
                opts.Sub (1,1) string = ""
                opts.Name (1,1) string = ""
            end
            name = opts.Name;
            if strlength(name) == 0, name = obj.SETTINGS_FILE; end
            p = obj.folder(key, Sub=opts.Sub, Create=false);
            f = fullfile(p, name);
            if ~isfile(f), s = struct(); return, end
            s = raman.project.Project.readJson(f);
        end

        % -----------------------------------------------------------------
        %  The master file
        % -----------------------------------------------------------------
        function f = saveConditions(obj, T)
            %SAVECONDITIONS  The measurement conditions, for the whole project.
            %
            %   Laser, grating, objective, slit, acquisition time,
            %   accumulations, filter, power, everything that was the same
            %   for every spectrum and is therefore nowhere in the data. It
            %   sits at the root, beside project.json, because it describes
            %   the measurement rather than any one stage of the analysis.
            %
            %   T is a two-column table (Field, Value), written as CSV so it
            %   opens anywhere, and mirrored into the manifest.
            arguments
                obj
                T table
            end
            f = string(fullfile(obj.Root, obj.CONDITIONS));
            writetable(T, f);
            obj.writeManifest();
        end

        function T = loadConditions(obj)
            %LOADCONDITIONS  The master file, or an empty table.
            f = fullfile(obj.Root, obj.CONDITIONS);
            if ~isfile(f)
                T = table(string.empty(0,1), string.empty(0,1), ...
                    VariableNames=["Field" "Value"]);
                return
            end
            T = raman.project.Project.readCsv(f, AllText=true);
            v = string(T.Properties.VariableNames);
            if numel(v) >= 2 && ~all(ismember(["Field" "Value"], v))
                T.Properties.VariableNames(1:2) = {'Field', 'Value'};
            end
            T.Field = string(T.Field);
            T.Value = string(T.Value);
            T.Field(ismissing(T.Field)) = "";
            T.Value(ismissing(T.Value)) = "";
        end

        function f = saveSession(obj, s)
            %SAVESESSION  Everything the window had set, for the next time.
            f = obj.saveSettings("settings", s, Name="session.json");
        end

        function s = loadSession(obj)
            s = obj.loadSettings("settings", Name="session.json");
        end

        % -----------------------------------------------------------------
        %  Superseding output
        % -----------------------------------------------------------------
        function [dest, moved] = archive(obj, keys, opts)
            %ARCHIVE  Move sections aside, dated, keeping the same structure.
            %
            %   P.archive("fit")                    % just the fitting output
            %   P.archive(["fit" "physics"])
            %   P.archive()                         % everything but Settings
            %
            %   The archived copy keeps its path inside the dated folder, so
            %   Archive/2026-08-27_1432/03 Fitting/parameters/peaks.csv is
            %   exactly where it was. A superseded analysis stays comparable
            %   with the one that replaced it.
            arguments
                obj
                keys (1,:) string = string.empty(1,0)
                opts.Label (1,1) string = ""
            end
            if isempty(keys)
                L = raman.project.layout();
                keys = L.Key(~ismember(L.Key, ["settings" "archive"]))';
                keys = topLevel(keys);
            end
            stamp = string(datetime("now"), "yyyy-MM-dd_HHmm");
            if strlength(opts.Label) > 0
                stamp = stamp + "_" + raman.project.Project.safeName(opts.Label);
            end
            dest = string(fullfile(obj.folder("archive"), stamp));
            moved = strings(1,0);
            for key = keys
                src = obj.folder(key, Create=false);
                if ~isfolder(src) || ~obj.hasOutput(key), continue, end
                rel = raman.project.Project.relPath(key);
                target = fullfile(dest, rel);
                parent = fileparts(target);
                if ~isfolder(parent), mkdir(parent); end
                [ok, msg] = movefile(src, target);
                if ~ok
                    error("raman:project:cannotArchive", ...
                        "Could not move %s into the archive: %s", src, msg);
                end
                mkdir(src);              % leave the section in place, empty
                moved(end+1) = rel;      %#ok<AGROW>
            end
            if isempty(moved)
                % Nothing was there; do not leave an empty dated folder behind
                % pretending something was superseded.
                if isfolder(dest), rmdir(dest, "s"); end
                dest = "";
                return
            end
            raman.project.Project.writeJson(fullfile(dest, "archived.json"), ...
                struct('ArchivedAt', string(datetime("now"), "yyyy-MM-dd HH:mm:ss"), ...
                       'Sections', moved, 'Label', opts.Label, ...
                       'Reason', "superseded by a later run"));
        end

        function n = clear(obj, keys)
            %CLEAR  Delete a section's contents outright.
            %   The deliberate alternative to archive. Nothing calls this on
            %   its own, the app asks first.
            arguments
                obj
                keys (1,:) string
            end
            n = 0;
            for key = keys
                p = obj.folder(key, Create=false);
                if ~isfolder(p), continue, end
                n = n + obj.countFiles(key);
                rmdir(p, "s");
                mkdir(p);
            end
        end

        function T = archives(obj)
            %ARCHIVES  What has been superseded, and when.
            root = obj.folder("archive", Create=false);
            T = table(Size=[0 3], VariableTypes=["string" "datetime" "string"], ...
                VariableNames=["Folder" "When" "Sections"]);
            if ~isfolder(root), return, end
            d = dir(root);
            d = d([d.isdir] & ~ismember({d.name}, {'.', '..'}));
            for k = 1:numel(d)
                f = fullfile(root, d(k).name, "archived.json");
                when = NaT; sections = "";
                if isfile(f)
                    m = raman.project.Project.readJson(f);
                    if isfield(m, "ArchivedAt")
                        when = datetime(m.ArchivedAt, ...
                            InputFormat="yyyy-MM-dd HH:mm:ss");
                    end
                    if isfield(m, "Sections")
                        sections = strjoin(string(m.Sections), ", ");
                    end
                end
                T = [T; {string(d(k).name), when, sections}]; %#ok<AGROW>
            end
        end

        % -----------------------------------------------------------------
        function disp(obj)
            fprintf("  raman.project.Project '%s'\n", obj.Name);
            fprintf("    %s\n", obj.Root);
            if ~isnat(obj.Created)
                fprintf("    created %s\n", string(obj.Created, "yyyy-MM-dd HH:mm"));
            end
            L = raman.project.layout();
            filled = string.empty(1,0);
            for k = 1:height(L)
                if obj.hasOutput(L.Key(k)) && ~contains(L.Path(k), "/")
                    filled(end+1) = L.Path(k); %#ok<AGROW>
                end
            end
            if isempty(filled)
                fprintf("    empty; nothing written yet\n");
            else
                fprintf("    holds: %s\n", strjoin(filled, ", "));
            end
            fprintf("\n");
        end
    end

    methods (Access = private)
        function writeManifest(obj)
            m = struct();
            m.Name = obj.Name;
            m.Tool = obj.Tool;
            m.Created = string(obj.Created, "yyyy-MM-dd HH:mm:ss");
            m.LastOpened = string(datetime("now"), "yyyy-MM-dd HH:mm:ss");
            m.Structure = "raman.project.layout";
            if isfile(fullfile(obj.Root, obj.CONDITIONS))
                m.Conditions = obj.CONDITIONS;
            end
            raman.project.Project.writeJson(fullfile(obj.Root, obj.MANIFEST), m);
        end
    end

    methods (Static)
        function p = relPath(key)
            %RELPATH  A section key -> its path inside the root.
            L = raman.project.layout();
            k = find(L.Key == key, 1);
            if isempty(k)
                error("raman:project:unknownSection", ...
                    "No section '%s'. Available: %s.", key, ...
                    strjoin(L.Key', ", "));
            end
            p = strrep(L.Path(k), "/", filesep);
        end

        function T = readCsv(file, opts)
            %READCSV  Read a CSV this project wrote.
            %
            %   The delimiter and the header row are stated rather than
            %   guessed: metadata.csv holds Windows paths, and readtable's
            %   detection happily decides that '\' is the delimiter and that
            %   the first row of data is the header.
            %
            %   AllText=true keeps every column as typed. A column of mostly
            %   numbers is otherwise read as numbers, which turns a filter
            %   written "2 (25%)" into NaN, fine for data, wrong for a file
            %   whose whole purpose is to record what somebody wrote down.
            arguments
                file (1,1) string
                opts.AllText (1,1) logical = false
            end
            if opts.AllText
                io = detectImportOptions(file, Delimiter=",", ...
                    VariableNamingRule="preserve", TextType="string");
                io = setvartype(io, "string");
                T = readtable(file, io);
                return
            end
            T = readtable(file, TextType="string", ...
                Delimiter=",", ReadVariableNames=true, ...
                VariableNamingRule="preserve");
        end

        function s = safeName(s)
            %SAFENAME  A name that survives being a filename on any platform.
            s = string(regexprep(char(s), '[<>:"/\\|?*]', '_'));
            s = strtrim(s);
            if strlength(s) == 0, s = "unnamed"; end
        end

        function writeJson(file, s)
            txt = jsonencode(s, PrettyPrint=true);
            fid = fopen(file, "w");
            if fid < 0
                error("raman:project:cannotWrite", "Cannot write %s.", file);
            end
            closer = onCleanup(@() fclose(fid));
            fprintf(fid, "%s\n", txt);
        end

        function s = readJson(file)
            try
                s = jsondecode(fileread(file));
            catch ME
                warning("raman:project:badJson", ...
                    "Could not read %s (%s); treating it as empty.", ...
                    file, ME.message);
                s = struct();
            end
            if ~isstruct(s), s = struct(); end
        end
    end
end

% =========================================================================
function writeSpectrum(file, x, y, fmt)
fid = fopen(file, "w");
if fid < 0
    error("raman:project:cannotWrite", "Cannot write %s.", file);
end
closer = onCleanup(@() fclose(fid));
fprintf(fid, fmt, [x(:)'; y(:)']);
end

function p = fullpath(p)
p = char(p);
if isempty(p), return, end
% Leave a path that is already absolute alone; make a relative one absolute
% against the current folder rather than against wherever the app happens to
% chdir to later.
if numel(p) >= 2 && (p(2) == ':' || startsWith(p, '\\'))
    return
end
if startsWith(p, '/')
    return
end
p = fullfile(pwd, p);
end

function keys = topLevel(keys)
%TOPLEVEL  Keep only the outermost section of each branch.
%   Archiving "fit" must move the whole of 03 Fitting, not race its own
%   subfolders.
keep = true(1, numel(keys));
for i = 1:numel(keys)
    for j = 1:numel(keys)
        if i ~= j && startsWith(keys(i), keys(j) + ".")
            keep(i) = false;
        end
    end
end
keys = keys(keep);
end
