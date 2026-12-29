classdef SpectrumSet
%SPECTRUMSET  A collection of Raman spectra sharing one metadata table.
%
%   This is the single data model for every measurement kind the app supports:
%
%       temperature series   meta has a Temperature column
%       line scan / depth    meta has Position (or Z)
%       2D map / hypercube   meta has X and Y
%       kinetics             meta has Time
%       a lone spectrum      a set of length 1
%
%   Nothing in this class knows which of those it is holding. Analyses declare
%   the variable they need (see requireVar) and work unchanged on any of them.
%
%   STORAGE.  When every spectrum shares one abscissa the ordinate is kept as a
%   dense nSpectra-by-nPoints matrix (Y). That is compact enough for maps of
%   1e5+ pixels and lets whole-set operations vectorise. Ragged sets (different
%   grids per spectrum) are supported too and can be put on a common grid with
%   REGRID.
%
%   Example:
%       S = raman.io.scanFolder("Data/out/Bose Corrected");
%       S = S.sortBy("Temperature");
%       s = S.get(1);
%
%   See also raman.Spectrum, raman.Project, raman.io.scanFolder

    properties
        x      (:,1) double = []      % shared abscissa (empty when ragged)
        Y      (:,:) double = []      % nSpectra x nPoints (shared-grid case)
        ragged (1,:) cell   = {}      % 1xN cell of raman.Spectrum (ragged case)
        meta   table        = table() % nSpectra rows, one column per variable
        xUnit  (1,1) string = "cm^-1"
        yUnit  (1,1) string = "counts"
        name   (1,1) string = ""
        history (1,:) struct = struct('op',{},'params',{},'when',{})
    end

    properties (Dependent, SetAccess = private)
        nSpectra
        nPoints
        isShared     % true when all spectra sit on the shared grid x
        vars         % metadata variable names
    end

    methods
        function obj = SpectrumSet(spectra, opts)
            %SPECTRUMSET  Build from an array or cell array of raman.Spectrum.
            arguments
                spectra = {}
                opts.Name (1,1) string = ""
                opts.ForceRagged (1,1) logical = false
            end
            obj.name = opts.Name;
            if isempty(spectra), return, end
            if ~iscell(spectra), spectra = num2cell(spectra); end
            spectra = spectra(:)';

            % Units come from the first spectrum; a mismatch is a warning rather
            % than an error so a mixed import still loads and can be repaired.
            obj.xUnit = spectra{1}.xUnit;
            obj.yUnit = spectra{1}.yUnit;
            u = cellfun(@(s) s.xUnit, spectra);
            if numel(unique(u)) > 1
                warning("raman:SpectrumSet:mixedUnits", ...
                    "Spectra have differing x units (%s); using %s.", ...
                    strjoin(unique(u), ", "), obj.xUnit);
            end

            shared = ~opts.ForceRagged && raman.SpectrumSet.gridsMatch(spectra);
            if shared
                obj.x = spectra{1}.x;
                rows = cellfun(@(s) s.y(:)', spectra, UniformOutput=false);
                obj.Y = vertcat(rows{:});
            else
                obj.ragged = spectra;
            end
            obj.meta = raman.SpectrumSet.buildMetaTable(spectra);
        end

        function v = get.nSpectra(obj)
            if obj.isShared, v = size(obj.Y,1); else, v = numel(obj.ragged); end
        end

        function v = get.nPoints(obj)
            if obj.isShared, v = numel(obj.x); else, v = NaN; end
        end

        function v = get.isShared(obj), v = ~isempty(obj.x); end

        function v = get.vars(obj), v = string(obj.meta.Properties.VariableNames); end

        function s = get(obj, k)
            %GET  Extract one spectrum as a raman.Spectrum.
            arguments, obj, k (1,1) double, end
            if obj.isShared
                s = raman.Spectrum(obj.x, obj.Y(k,:)', xUnit=obj.xUnit, yUnit=obj.yUnit);
            else
                s = obj.ragged{k};
            end
            s.name   = obj.metaValue(k, "Name", "");
            s.source = obj.metaValue(k, "Source", "");
            if ~isempty(obj.meta), s.meta = table2struct(obj.meta(k,:)); end
        end

        function obj = set(obj, k, s)
            %SET  Replace one spectrum in place.
            arguments, obj, k (1,1) double, s (1,1) raman.Spectrum, end
            if obj.isShared
                if ~isequal(s.x, obj.x)
                    s = s.interpTo(obj.x, Extrap=true);
                end
                obj.Y(k,:) = s.y(:)';
            else
                obj.ragged{k} = s;
            end
        end

        function obj = subset(obj, k)
            %SUBSET  Select spectra by index or logical mask.
            if islogical(k), k = find(k); end
            if obj.isShared, obj.Y = obj.Y(k,:); else, obj.ragged = obj.ragged(k); end
            if ~isempty(obj.meta), obj.meta = obj.meta(k,:); end
            obj = obj.addHistory("subset", struct('n', numel(k)));
        end

        function obj = sortBy(obj, var, opts)
            %SORTBY  Order the set by a metadata variable.
            arguments
                obj
                var (1,1) string
                opts.Direction (1,1) string = "ascend"
            end
            obj.requireVar(var);
            [~, k] = sort(obj.meta.(var), opts.Direction);
            obj = obj.subset(k);
            obj = obj.addHistory("sortBy", struct('var', var));
        end

        function requireVar(obj, var)
            %REQUIREVAR  Error clearly when an analysis needs a variable the set lacks.
            %   Analysis modules call this: an anharmonic fit requires
            %   "Temperature", a map image requires "X" and "Y". The message
            %   reports what the set does have, which is usually enough for the
            %   user to fix their metadata rules.
            arguments, obj, var (1,:) string, end
            miss = setdiff(var, obj.vars);
            if ~isempty(miss)
                error("raman:SpectrumSet:missingVar", ...
                    "This set has no metadata variable '%s'.\nAvailable: %s\n" + ...
                    "Add a rule (raman.io.MetaRules) so it is read from the " + ...
                    "filename or file header.", ...
                    strjoin(miss, "', '"), strjoin(obj.vars, ", "));
            end
        end

        function obj = regrid(obj, xNew, opts)
            %REGRID  Put every spectrum on a common abscissa.
            %   With no target, uses the overlap of all spectra at the median
            %   point spacing, so no extrapolated data is invented.
            arguments
                obj
                xNew (:,1) double = []
                opts.Method (1,1) string = "linear"
            end
            if isempty(xNew)
                if obj.isShared, return, end
                lo = max(cellfun(@(s) min(s.x), obj.ragged));
                hi = min(cellfun(@(s) max(s.x), obj.ragged));
                dx = median(cellfun(@(s) median(diff(s.x)), obj.ragged));
                if ~(hi > lo)
                    error("raman:SpectrumSet:noOverlap", ...
                        "Spectra share no common x range; cannot regrid.");
                end
                xNew = (lo:dx:hi)';
            end
            n = obj.nSpectra;
            Ynew = zeros(n, numel(xNew));
            for k = 1:n
                s = obj.get(k);
                Ynew(k,:) = interp1(s.x, s.y, xNew, opts.Method, "extrap")';
            end
            obj.x = xNew; obj.Y = Ynew; obj.ragged = {};
            obj = obj.addHistory("regrid", ...
                struct('nPoints', numel(xNew), 'method', opts.Method));
        end

        function obj = apply(obj, fcn, opts)
            %APPLY  Map a function over every spectrum.
            %   FCN takes a raman.Spectrum (and optionally its index) and returns
            %   a raman.Spectrum. This is how batch corrections are run.
            arguments
                obj
                fcn (1,1) function_handle
                opts.Label (1,1) string = "apply"
                opts.Progress = []
            end
            n = obj.nSpectra;
            out = cell(1,n);
            takesIndex = nargin(fcn) >= 2;
            % A large set runs on the worker pool when the performance
            % settings allow one (see raman.util.Perf); progress is then
            % reported once, at the end.
            if raman.util.Perf.useWorkers(n, 200)
                in = cell(1, n);
                for k = 1:n, in{k} = obj.get(k); end
                if takesIndex
                    parfor k = 1:n, out{k} = fcn(in{k}, k); end
                else
                    parfor k = 1:n, out{k} = fcn(in{k}); end
                end
                if ~isempty(opts.Progress), opts.Progress(n, n); end
            else
                for k = 1:n
                    if takesIndex
                        out{k} = fcn(obj.get(k), k);
                    else
                        out{k} = fcn(obj.get(k));
                    end
                    if ~isempty(opts.Progress), opts.Progress(k, n); end
                end
            end
            m = obj.meta;
            h = obj.history;
            obj = raman.SpectrumSet(out, Name=obj.name);
            obj.meta = m;            % preserve original metadata
            obj.history = h;         % and provenance
            obj = obj.addHistory(opts.Label, struct('n', n));
        end

        function obj = addHistory(obj, op, params)
            arguments, obj, op (1,1) string, params (1,1) struct = struct(), end
            obj.history(end+1) = struct('op', op, 'params', params, 'when', datetime("now"));
        end

        function C = cube(obj, opts)
            %CUBE  Reshape a mapped set into an (nY x nX x nPoints) hypercube.
            %   Requires X and Y metadata on a rectangular grid.
            arguments
                obj
                opts.XVar (1,1) string = "X"
                opts.YVar (1,1) string = "Y"
            end
            obj.requireVar([opts.XVar opts.YVar]);
            if ~obj.isShared
                error("raman:SpectrumSet:notShared", ...
                    "Regrid the set before building a cube.");
            end
            xs = unique(obj.meta.(opts.XVar));
            ys = unique(obj.meta.(opts.YVar));
            if numel(xs)*numel(ys) ~= obj.nSpectra
                error("raman:SpectrumSet:notRectangular", ...
                    "Map is not a full rectangular grid (%d unique X x %d unique Y " + ...
                    "= %d, but the set holds %d spectra).", ...
                    numel(xs), numel(ys), numel(xs)*numel(ys), obj.nSpectra);
            end
            [~, ix] = ismember(obj.meta.(opts.XVar), xs);
            [~, iy] = ismember(obj.meta.(opts.YVar), ys);
            C = nan(numel(ys), numel(xs), obj.nPoints);
            for k = 1:obj.nSpectra
                C(iy(k), ix(k), :) = obj.Y(k,:);
            end
        end

        function h = plotAll(obj, opts)
            %PLOTALL  Overlay or waterfall the whole set, coloured by a variable.
            arguments
                obj
                opts.ColorBy  (1,1) string = ""
                opts.Offset   (1,1) double = 0
                opts.Colormap (1,1) string = "turbo"
                opts.Axes     = []
                opts.Highlight (1,:) double = []
            end
            ax = opts.Axes;
            if isempty(ax), ax = gca; end
            n = obj.nSpectra;
            h = gobjects(1,n);
            if n == 0, return, end
            [cols, cbar] = obj.lineColours(opts.ColorBy, opts.Colormap);
            % One plot call for the whole set (one line per column) instead
            % of one per spectrum, each line thinned for drawing only.
            off = (0:n-1) * opts.Offset;
            hold(ax, "on")
            if obj.isShared
                [xd, Yd] = raman.util.Perf.decimate(obj.x, obj.Y.' + off);
                h = plot(ax, xd, Yd, LineWidth=1.1);
            else
                for k = 1:n
                    s = obj.ragged{k};
                    [xd, yd] = raman.util.Perf.decimate(s.x, s.y + off(k));
                    h(k) = plot(ax, xd, yd, LineWidth=1.1);
                end
            end
            hold(ax, "off")
            h = reshape(h, 1, []);
            set(h, {'Color'}, num2cell(cols, 2));
            hl = opts.Highlight(opts.Highlight >= 1 & opts.Highlight <= n);
            if ~isempty(hl), set(h(hl), LineWidth=2.4); end
            xlabel(ax, raman.figures.xLabel(obj.xUnit));
            ylabel(ax, raman.figures.yLabel(obj.yUnit));
            if isempty(cbar)
                % Nothing to read colours against: no bar left over from
                % the last variable, saying the wrong thing.
                if ~isempty(ax.Colorbar) && isvalid(ax.Colorbar)
                    colorbar(ax, "off");
                end
            else
                colormap(ax, cbar.map);
                clim(ax, cbar.lim);
                % Building a colour bar (and its label) is slow; the one
                % already on the axes is reused.
                cb = ax.Colorbar;
                if isempty(cb) || ~isvalid(cb), cb = colorbar(ax); end
                % Written across the top of the bar, short ("T (K)"): run
                % down its side, the label fell outside a plot in a card and
                % was cut off.
                t = shortBarLabel(cbar.label);
                if ~strcmp(cb.Title.String, t)
                    cb.Label.String = "";
                    cb.Title.String = t;
                    cb.Title.FontWeight = "normal";
                end
            end
            box(ax, "on")
        end

        function [cols, cbar] = lineColours(obj, var, mapName)
            %LINECOLOURS  One colour per spectrum, by the value of VAR.
            %
            %   The colour says what the spectrum's VAR is: 11 K and 12 K are
            %   neighbours on the colour scale and 300 K is at the far end,
            %   whatever order the set is in. With no VAR, or one that is not
            %   a number: the spectra are told apart by their place in the
            %   set, and there is no colour bar, since there is no scale to
            %   read off it. A VAR that is the same for every spectrum gives
            %   them all one colour. A spectrum with no value is grey.
            %
            %   CBAR is empty when no bar should be shown, else a struct with
            %   the map, the limits and the label.
            arguments
                obj
                var (1,1) string = ""
                mapName (1,1) string = "turbo"
            end
            n = obj.nSpectra;
            cbar = [];
            v = [];
            if strlength(var) > 0 && ismember(var, obj.vars) && isnumeric(obj.meta.(var))
                v = double(obj.meta.(var)(:));
            end
            if isempty(v) || ~any(isfinite(v))
                cmap = feval(mapName, max(n, 2));
                cols = cmap(1:n, :);
                return
            end
            ok = isfinite(v);
            lo = min(v(ok)); hi = max(v(ok));
            cols = repmat([0.62 0.62 0.66], n, 1);
            if hi == lo
                cols(ok, :) = repmat([0.15 0.35 0.65], nnz(ok), 1);
                return
            end
            m = 256;
            cmap = feval(mapName, m);
            k = round((v(ok) - lo) / (hi - lo) * (m - 1)) + 1;
            cols(ok, :) = cmap(k, :);
            lab = var;
            try lab = raman.util.Variables.label(var); catch, end
            cbar = struct('map', cmap, 'lim', [lo hi], 'label', lab);
        end

        function disp(obj)
            fprintf("  raman.SpectrumSet");
            if strlength(obj.name) > 0, fprintf(" '%s'", obj.name); end
            fprintf("\n    %d spectra", obj.nSpectra);
            if obj.isShared
                fprintf(", shared grid of %d points [%.5g %.5g] %s\n", ...
                    obj.nPoints, obj.x(1), obj.x(end), obj.xUnit);
            else
                fprintf(", ragged grids\n");
            end
            if ~isempty(obj.meta)
                fprintf("    variables: %s\n", strjoin(obj.vars, ", "));
            end
            fprintf("\n");
        end
    end

    methods (Access = private)
        function v = metaValue(obj, k, field, default)
            if ~isempty(obj.meta) && ismember(field, obj.meta.Properties.VariableNames)
                v = obj.meta.(field)(k);
                if iscell(v), v = string(v{1}); end
                v = string(v);
            else
                v = default;
            end
        end
    end

    methods (Static, Access = private)
        function tf = gridsMatch(spectra)
            x1 = spectra{1}.x;
            tf = all(cellfun(@(s) numel(s.x) == numel(x1) && isequal(s.x, x1), spectra));
        end

        function T = buildMetaTable(spectra)
            % Union of every meta field across the set. Spectra missing a field
            % get a typed blank (NaN / "") rather than failing the concatenation,
            % which matters when a folder mixes naming conventions.
            fields = string.empty;
            for k = 1:numel(spectra)
                fields = union(fields, string(fieldnames(spectra{k}.meta)), "stable");
            end
            fields = union(["Name","Source"], fields, "stable");
            n = numel(spectra);
            T = table();
            for f = reshape(fields,1,[])
                vals = cell(1,n);
                for k = 1:n
                    if f == "Name"
                        vals{k} = spectra{k}.name;
                    elseif f == "Source"
                        vals{k} = spectra{k}.source;
                    elseif isfield(spectra{k}.meta, f)
                        vals{k} = spectra{k}.meta.(f);
                    else
                        vals{k} = missing;
                    end
                end
                isNum  = cellfun(@(v) isnumeric(v) && isscalar(v), vals);
                isMiss = cellfun(@(v) all(ismissing(v)), vals);
                if all(isNum | isMiss) && any(isNum)
                    col = nan(n,1);
                    col(isNum) = cell2mat(vals(isNum));
                    T.(f) = col;
                else
                    col = strings(n,1);
                    for k = 1:n
                        if isMiss(k), col(k) = ""; else, col(k) = string(vals{k}); end
                    end
                    T.(f) = col;
                end
            end
        end
    end
end

function t = shortBarLabel(label)
% A colour bar's title, short enough to sit across the top of the bar:
% "Temperature (K)" -> "T (K)". A variable without a usual symbol keeps its
% name.
t = string(label);
sym = struct('Temperature', "T", 'Pressure', "P", 'Field', "B", 'Time', "t", ...
    'Position', "x", 'Power', "P");
tok = regexp(t, "^\s*([A-Za-z]+)\s*(\(.*\))?\s*$", "tokens", "once");
if isempty(tok), return, end
name = tok{1}; unit = ""; if numel(tok) > 1, unit = tok{2}; end
if isfield(sym, name)
    t = strtrim(sym.(name) + " " + unit);
end
end
