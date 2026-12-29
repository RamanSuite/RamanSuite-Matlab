classdef MetaRules
%METARULES  Configurable extraction of experiment variables from file names.
%
%   Almost every Raman dataset encodes its variables in the filename or folder
%   path, and every lab does it differently. Rather than hardcoding one regular
%   expression, this class holds an ordered, editable list of rules and applies
%   them to each file. The rules are data: they can be edited in the app,
%   saved to JSON and shared.
%
%   A rule has fields:
%       Var        metadata variable it produces, e.g. "Temperature"
%       Pattern    regular expression with one capturing group
%       Source     "name" (filename), "path" (full path), or "header"
%       Type       "double" or "string"
%       Transform  optional @(captured) -> value, applied after Type
%       Unit       free text, for display
%       Enabled    logical
%
%   The first rule that matches wins for a given Var, so put specific rules
%   above general ones.
%
%   Usage
%       R = raman.io.MetaRules.default();
%       R.preview("D:\data")            % table of file -> parsed variables
%       m = R.apply("TFO_6_120 s_1200_633nm_3_Filter_11_6K.txt")
%
%   Adding your own
%       R = R.add("Pressure", "(\d+(?:\.\d+)?)\s*GPa", Unit="GPa");
%       R = R.add("Sample",   "^([A-Za-z]+)_", Type="string");
%       R.save("myrules.json");
%
%   DEFAULTS.  The supplied rules cover temperature, laser wavelength, grating,
%   exposure, ND filter, objective, power, position, pressure, field, time and
%   polarization in the notations most commonly seen. They are a starting
%   point, not an authority; check them with PREVIEW on your own folder
%   before trusting a batch run.
%
%   See also raman.io.scanFolder, raman.SpectrumSet

    properties
        rules (1,:) struct = struct('Var',{},'Pattern',{},'Source',{}, ...
                                    'Type',{},'Transform',{},'Unit',{},'Enabled',{})
    end

    methods
        function obj = MetaRules(rules)
            if nargin > 0 && ~isempty(rules), obj.rules = rules; end
        end

        function obj = add(obj, var, pattern, opts)
            %ADD  Append a rule (or prepend it with First=true).
            arguments
                obj
                var     (1,1) string
                pattern (1,1) string
                opts.Source    (1,1) string = "name"
                opts.Type      (1,1) string = "double"
                opts.Transform = []
                opts.Unit      (1,1) string = ""
                opts.Enabled   (1,1) logical = true
                opts.First     (1,1) logical = false
            end
            if ~ismember(opts.Source, ["name" "path" "header"])
                error("raman:io:badSource", ...
                    "Source must be 'name', 'path' or 'header', got '%s'.", opts.Source);
            end
            if ~ismember(opts.Type, ["double" "string"])
                error("raman:io:badType", ...
                    "Type must be 'double' or 'string', got '%s'.", opts.Type);
            end
            % Fail now, on a readable line, rather than inside a batch loop.
            try
                regexp("probe", pattern, "once");
            catch ME
                error("raman:io:badPattern", ...
                    "Rule for '%s' has an invalid pattern: %s", var, ME.message);
            end
            if count(pattern, "(") - count(pattern, "(?:") - count(pattern, "(?<") - ...
                    count(pattern, "(?=") - count(pattern, "(?!") < 1
                warning("raman:io:noCaptureGroup", ...
                    "Rule for '%s' has no capturing group; the whole match will be used.", var);
            end
            r = struct('Var', var, 'Pattern', pattern, 'Source', opts.Source, ...
                'Type', opts.Type, 'Transform', opts.Transform, ...
                'Unit', opts.Unit, 'Enabled', opts.Enabled);
            if opts.First, obj.rules = [r obj.rules]; else, obj.rules(end+1) = r; end
        end

        function obj = remove(obj, var)
            %REMOVE  Drop every rule producing a variable.
            arguments, obj, var (1,1) string, end
            obj.rules = obj.rules(string({obj.rules.Var}) ~= var);
        end

        function obj = enable(obj, var, tf)
            arguments, obj, var (1,1) string, tf (1,1) logical = true, end
            k = string({obj.rules.Var}) == var;
            [obj.rules(k).Enabled] = deal(tf);
        end

        function m = apply(obj, file, headerText)
            %APPLY  Extract variables from one file.
            arguments
                obj
                file (1,1) string
                headerText (1,1) string = ""
            end
            [folder, base, ext] = fileparts(file);
            subject = struct( ...
                'name',   base + ext, ...
                'path',   string(folder), ...
                'header', headerText);

            m = struct();
            for r = obj.rules
                if ~r.Enabled, continue, end
                if isfield(m, r.Var), continue, end     % first match wins
                s = subject.(r.Source);
                if strlength(s) == 0, continue, end
                tok = regexp(s, r.Pattern, "tokens", "once");
                if isempty(tok), continue, end
                if iscell(tok), raw = string(tok{1}); else, raw = string(tok); end

                if r.Type == "double"
                    % Accept 11_6K and 11p6K as 11.6, a widespread way of
                    % writing a decimal point into a filename.
                    v = str2double(replace(raw, ["_" "p"], ["." "."]));
                    if isnan(v), continue, end
                else
                    v = raw;
                end
                if ~isempty(r.Transform)
                    try
                        v = r.Transform(v);
                    catch ME
                        warning("raman:io:transformFailed", ...
                            "Transform for '%s' failed on '%s': %s", ...
                            r.Var, raw, ME.message);
                        continue
                    end
                end
                m.(r.Var) = v;
            end
        end

        function T = preview(obj, target, opts)
            %PREVIEW  Show what the rules extract from a folder or file list.
            %   This is the table shown in the app's Data tab. Always look at it
            %   before a batch run: a silently unmatched variable is the single
            %   most common cause of a ruined analysis.
            arguments
                obj
                target
                opts.Pattern   (1,1) string  = "*.*"
                opts.Recursive (1,1) logical = false
                opts.ReadHeader (1,1) logical = false
            end
            files = raman.io.MetaRules.resolveFiles(target, opts.Pattern, opts.Recursive);
            if isempty(files)
                error("raman:io:noFiles", "No files matched.");
            end
            rows = cell(1, numel(files));
            for k = 1:numel(files)
                hdr = "";
                if opts.ReadHeader, hdr = raman.io.MetaRules.peekHeader(files(k)); end
                m = obj.apply(files(k), hdr);
                [~, b, e] = fileparts(files(k));
                m.File = b + e;
                rows{k} = m;
            end
            T = raman.io.MetaRules.rowsToTable(rows);
            T = movevars(T, "File", Before=1);
        end

        function save(obj, file)
            %SAVE  Write the rules to JSON.
            %   Transform handles are stored as their text; anything that
            %   captures workspace variables will not round-trip, so it is
            %   dropped with a warning rather than silently mis-saved.
            arguments, obj, file (1,1) string, end
            r = obj.rules;
            for k = 1:numel(r)
                if isempty(r(k).Transform)
                    r(k).Transform = "";
                else
                    info = functions(r(k).Transform);
                    if isfield(info,"workspace") && ~isempty(info.workspace) && ...
                            ~isempty(fieldnames(info.workspace{1}))
                        warning("raman:io:transformNotSaved", ...
                            "Transform for '%s' captures workspace variables " + ...
                            "and was not saved.", r(k).Var);
                        r(k).Transform = "";
                    else
                        r(k).Transform = string(func2str(r(k).Transform));
                    end
                end
            end
            fid = fopen(file, "w");
            if fid < 0, error("raman:io:cannotWrite", "Cannot write %s", file); end
            c = onCleanup(@() fclose(fid));
            fprintf(fid, "%s", jsonencode(r, PrettyPrint=true));
        end

        function disp(obj)
            fprintf("  raman.io.MetaRules with %d rule(s)\n\n", numel(obj.rules));
            if isempty(obj.rules), return, end
            T = table(string({obj.rules.Var})', string({obj.rules.Source})', ...
                string({obj.rules.Type})', string({obj.rules.Unit})', ...
                logical([obj.rules.Enabled])', string({obj.rules.Pattern})', ...
                VariableNames=["Var" "Source" "Type" "Unit" "Enabled" "Pattern"]);
            disp(T);
        end
    end

    methods (Static)
        function obj = default()
            %DEFAULT  A starting rule set for common Raman naming conventions.
            obj = raman.io.MetaRules();

            % Temperature. The first rule catches "11_6K" / "11p6K" (11.6 K);
            % the second plain "300K"; the third a "T=" or "T_" prefix.
            % An underscore is also how numbers are kept apart in a name, so
            % "_1200_100K" is a 1200 grating and 100 K, not 1200.1 K: an
            % underscore is read as a decimal point only after at most three
            % digits that start the number, and before a single digit.
            obj = obj.add("Temperature", ...
                "(?<![\d.])(\d{1,3}(?:_\d|p\d{1,3}))\s*[kK](?![a-zA-Z])", Unit="K");
            obj = obj.add("Temperature", "(\d+(?:\.\d+)?)\s*[kK](?![a-zA-Z])", Unit="K");
            obj = obj.add("Temperature", "[Tt][_=\-]?(\d+(?:\.\d+)?)(?!\d|\.\d)", Unit="K");

            obj = obj.add("Laser",      "(\d{3,4})\s*nm", Unit="nm");
            obj = obj.add("Grating",    "[_\- ](\d{3,4})(?:[_\- ]|gr)", Unit="lines/mm");
            obj = obj.add("Exposure",   "(\d+(?:\.\d+)?)\s*s(?![a-zA-Z])", Unit="s");
            obj = obj.add("Accumulations", "(\d+)\s*(?:acc|accum)", Unit="");
            obj = obj.add("NDFilter",   "(\d+(?:\.\d+)?)[_\- ]*Filter", Unit="");
            obj = obj.add("Power",      "(\d+(?:\.\d+)?)\s*mW", Unit="mW");
            obj = obj.add("Objective",  "(\d+)\s*[xX](?![a-zA-Z])", Unit="");
            obj = obj.add("Pressure",   "(\d+(?:\.\d+)?)\s*GPa", Unit="GPa");
            obj = obj.add("Field",      "(\d+(?:\.\d+)?)\s*(?:Tesla|[T](?![a-zA-Z]))", Unit="T");
            obj = obj.add("EField",     "(-?\d+(?:\.\d+)?)\s*kV/?cm", Unit="kV/cm");
            obj = obj.add("Doping",     "(\d+(?:\.\d+)?)\s*%", Unit="%");
            obj = obj.add("Time",       "(\d+(?:\.\d+)?)\s*(?:min|minutes?)", Unit="min", ...
                          Transform=@(v) v*60);
            obj = obj.add("X",          "[_\- ][xX][=_\-]?(-?\d+(?:\.\d+)?)", Unit="um");
            obj = obj.add("Y",          "[_\- ][yY][=_\-]?(-?\d+(?:\.\d+)?)", Unit="um");
            obj = obj.add("Z",          "[_\- ][zZ][=_\-]?(-?\d+(?:\.\d+)?)", Unit="um");
            obj = obj.add("Polarization", "(HH|HV|VH|VV|XX|XY|ZZ)", Type="string");
            obj = obj.add("Sample",     "^([A-Za-z][A-Za-z0-9]*)[_\- ]", Type="string");

            % Several defaults are guesses that fire on many filenames; the ones
            % most likely to be spurious start disabled.
            obj = obj.enable("Objective", false);
            obj = obj.enable("Field", false);
            obj = obj.enable("Grating", false);
        end

        function obj = minimal()
            %MINIMAL  No rules. Build your own from scratch.
            obj = raman.io.MetaRules();
        end

        function obj = load(file)
            %LOAD  Read rules back from JSON.
            arguments, file (1,1) string, end
            r = jsondecode(fileread(file));
            if iscell(r), r = [r{:}]; end
            for k = 1:numel(r)
                if isfield(r(k), "Transform") && strlength(string(r(k).Transform)) > 0
                    r(k).Transform = str2func(r(k).Transform);
                else
                    r(k).Transform = [];
                end
                r(k).Var = string(r(k).Var);
                r(k).Pattern = string(r(k).Pattern);
                r(k).Source = string(r(k).Source);
                r(k).Type = string(r(k).Type);
                r(k).Unit = string(r(k).Unit);
                r(k).Enabled = logical(r(k).Enabled);
            end
            obj = raman.io.MetaRules(reshape(r, 1, []));
        end
    end

    methods (Static)
        % Shared helpers. Public because raman.io.scanFolder and the app's
        % Data tab need the same file-resolution and header-peeking behaviour.
        function files = resolveFiles(target, pattern, recursive)
            if isstring(target) || ischar(target)
                target = string(target);
                if isscalar(target) && isfolder(target)
                    if recursive
                        d = dir(fullfile(target, "**", pattern));
                    else
                        d = dir(fullfile(target, pattern));
                    end
                    d = d(~[d.isdir]);
                    files = string(fullfile({d.folder}, {d.name}));
                else
                    files = target;
                end
            else
                files = string(target);
            end
            files = reshape(files, 1, []);
        end

        function h = peekHeader(file, nLines)
            if nargin < 2, nLines = 30; end
            h = "";
            fid = fopen(file, "r");
            if fid < 0, return, end
            c = onCleanup(@() fclose(fid));
            L = strings(0,1);
            for k = 1:nLines
                l = fgetl(fid);
                if ~ischar(l), break, end
                L(end+1,1) = string(l); %#ok<AGROW>
            end
            h = strjoin(L, newline);
        end

        function T = rowsToTable(rows)
            fields = string.empty;
            for k = 1:numel(rows)
                fields = union(fields, string(fieldnames(rows{k})), "stable");
            end
            n = numel(rows);
            T = table();
            for f = reshape(fields, 1, [])
                vals = cell(1, n);
                for k = 1:n
                    if isfield(rows{k}, f), vals{k} = rows{k}.(f); else, vals{k} = missing; end
                end
                isNum = cellfun(@(v) isnumeric(v) && isscalar(v), vals);
                if any(isNum) && all(isNum | cellfun(@(v) all(ismissing(v)), vals))
                    col = nan(n,1); col(isNum) = cell2mat(vals(isNum));
                    T.(f) = col;
                else
                    col = strings(n,1);
                    for k = 1:n
                        if all(ismissing(vals{k})), col(k) = ""; else, col(k) = string(vals{k}); end
                    end
                    T.(f) = col;
                end
            end
        end
    end
end
