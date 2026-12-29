classdef Spectrum
%SPECTRUM  A single Raman spectrum: an x axis, a y axis, units and metadata.
%
%   A value class, so every operation returns a new Spectrum and nothing is
%   mutated behind your back. Each operation appends to HISTORY, which is what
%   lets the app answer "how was this trace produced?" later.
%
%   The class is deliberately agnostic about what the spectrum *is*. Whether it
%   came from a temperature series, a map pixel or a kinetics run is recorded in
%   META as ordinary named fields; nothing here is specific to any experiment.
%
%   Example:
%       s = raman.Spectrum(x, y, Name="11K", Meta=struct(Temperature=11));
%       s = s.crop([100 800]);
%
%   See also raman.SpectrumSet, raman.Project

    properties
        x       (:,1) double = []      % abscissa (Raman shift, wavelength, ...)
        y       (:,1) double = []      % ordinate (intensity, counts, ...)
        xUnit   (1,1) string = "cm^-1"
        yUnit   (1,1) string = "counts"
        name    (1,1) string = ""
        meta     (1,1) struct = struct()  % arbitrary named variables (T, P, X, Y, t, ...)
        source  (1,1) string = ""      % originating file, if any
        history (1,:) struct = struct('op',{},'params',{},'when',{})
    end

    properties (Dependent, SetAccess = private)
        n            % number of points
        xRange       % [min max] of the abscissa
    end

    methods
        function obj = Spectrum(x, y, opts)
            arguments
                x (:,1) double = []
                y (:,1) double = []
                opts.xUnit  (1,1) string = "cm^-1"
                opts.yUnit  (1,1) string = "counts"
                opts.Name   (1,1) string = ""
                opts.Meta   (1,1) struct = struct()
                opts.Source (1,1) string = ""
            end
            if numel(x) ~= numel(y)
                error("raman:Spectrum:sizeMismatch", ...
                    "x has %d points but y has %d.", numel(x), numel(y));
            end
            obj.x = x;  obj.y = y;
            obj.xUnit = opts.xUnit;  obj.yUnit = opts.yUnit;
            obj.name = opts.Name;    obj.meta = opts.Meta;
            obj.source = opts.Source;
        end

        function v = get.n(obj),      v = numel(obj.x); end
        function v = get.xRange(obj)
            if isempty(obj.x), v = [NaN NaN]; else, v = [min(obj.x) max(obj.x)]; end
        end

        function obj = addHistory(obj, op, params)
            %ADDHISTORY  Record an operation in the provenance log.
            arguments
                obj
                op     (1,1) string
                params (1,1) struct = struct()
            end
            obj.history(end+1) = struct('op', op, 'params', params, 'when', datetime("now"));
        end

        function obj = sortx(obj)
            %SORTX  Sort ascending in x and drop duplicated abscissa values.
            [xs, k] = sort(obj.x);
            ys = obj.y(k);
            dup = [false; diff(xs) == 0];
            if any(dup)
                % average the duplicates rather than silently dropping data
                [ux, ~, g] = unique(xs);
                uy = accumarray(g, ys, [], @mean);
                xs = ux; ys = uy;
            end
            obj.x = xs; obj.y = ys;
        end

        function obj = crop(obj, range)
            %CROP  Restrict to an inclusive x range [lo hi].
            arguments, obj, range (1,2) double, end
            k = obj.x >= range(1) & obj.x <= range(2);
            if ~any(k)
                error("raman:Spectrum:emptyCrop", ...
                    "Range [%g %g] selects no points (data spans [%g %g]).", ...
                    range(1), range(2), obj.xRange(1), obj.xRange(2));
            end
            obj.x = obj.x(k); obj.y = obj.y(k);
            obj = obj.addHistory("crop", struct('range', range));
        end

        function obj = interpTo(obj, xNew, opts)
            %INTERPTO  Resample onto a new abscissa.
            arguments
                obj
                xNew (:,1) double
                opts.Method (1,1) string = "linear"
                opts.Extrap (1,1) logical = false
            end
            if opts.Extrap
                yNew = interp1(obj.x, obj.y, xNew, opts.Method, "extrap");
            else
                yNew = interp1(obj.x, obj.y, xNew, opts.Method);
            end
            obj.x = xNew; obj.y = yNew;
            obj = obj.addHistory("interpTo", struct('method', opts.Method, ...
                'extrap', opts.Extrap, 'nPoints', numel(xNew)));
        end

        function obj = withY(obj, yNew, op, params)
            %WITHY  Replace y, keeping x/meta and logging the operation.
            %   The standard way for a correction function to return its result.
            arguments
                obj
                yNew   (:,1) double
                op     (1,1) string = "withY"
                params (1,1) struct = struct()
            end
            if numel(yNew) ~= obj.n
                error("raman:Spectrum:sizeMismatch", ...
                    "Replacement y has %d points, expected %d.", numel(yNew), obj.n);
            end
            obj.y = yNew;
            obj = obj.addHistory(op, params);
        end

        function v = getMeta(obj, field, default)
            %GETMETA  Metadata lookup with a default for missing fields.
            arguments, obj, field (1,1) string, default = missing, end
            if isfield(obj.meta, field), v = obj.meta.(field); else, v = default; end
        end

        function obj = setMeta(obj, field, value)
            arguments, obj, field (1,1) string, value, end
            obj.meta.(field) = value;
        end

        function h = plot(obj, varargin)
            h = plot(obj.x, obj.y, varargin{:});
            xlabel(raman.figures.xLabel(obj.xUnit));
            ylabel(raman.figures.yLabel(obj.yUnit));
            if strlength(obj.name) > 0, title(obj.name, Interpreter="none"); end
        end

        function tbl = historyTable(obj)
            %HISTORYTABLE  Provenance as a readable table.
            if isempty(obj.history)
                tbl = table(Size=[0 3], VariableTypes=["string","string","datetime"], ...
                    VariableNames=["op","params","when"]);
                return
            end
            ops = string({obj.history.op}');
            pr  = arrayfun(@(h) raman.util.struct2str(h.params), obj.history, ...
                    UniformOutput=false);
            tbl = table(ops, string(pr(:)), [obj.history.when]', ...
                VariableNames=["op","params","when"]);
        end
    end
end
