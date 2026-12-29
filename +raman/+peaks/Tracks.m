classdef Tracks
%TRACKS  One fitted peak followed across a series, with its quality flags.
%
%   Built by raman.peaks.track from a raman.fit.Series. This is the object the
%   physics stage consumes: it holds a long table (one row per peak per
%   spectrum) ordered by the series variable, every fitted parameter with its
%   error, the derived centre / height / FWHM / area, and a flag on any row the
%   automatic checks distrust.
%
%       K = raman.peaks.track(F);
%       K                              % rows, tracks, how many flagged
%       K.qc                           % only the flagged rows, with the reason
%       K.plot("p1", "Centre")
%       K = K.exclude(K.Data.Flag);    % drop everything flagged, deliberately
%       [T, w, dw] = K.curve("p1", "FWHM");
%       R = raman.physics.anharmonic(K, "p1", "FWHM", Model="klemens");
%
%   A flag never removes a point. It marks one, and EXCLUDE is the only thing
%   that takes it out of the curve, which keeps the decision to drop data
%   visible in the script rather than buried in a threshold.
%
%   See also raman.peaks.track, raman.physics.anharmonic, raman.fit.Series

    properties
        Data     table = table()      % the long table, one row per peak per spectrum
        Var      (1,1) string = ""    % the series variable (Temperature, ...)
        Name     (1,1) string = ""
        Series                        % the raman.fit.Series behind it
        Excluded (:,1) logical = logical.empty(0,1)
        Thresholds struct = struct()   % what raman.peaks.flag was called with
        Names    struct = struct()     % names given to the peaks, by term label
    end

    properties (Dependent, SetAccess = private)
        nRows
        nFlagged
        nExcluded
        terms
        quantities
    end

    methods
        function v = get.nRows(obj), v = height(obj.Data); end
        function v = get.nFlagged(obj)
            if isempty(obj.Data) || ~ismember("Flag", string(obj.Data.Properties.VariableNames))
                v = 0;
            else
                v = nnz(obj.Data.Flag);
            end
        end
        function v = get.nExcluded(obj), v = nnz(obj.Excluded); end

        function v = get.terms(obj)
            if isempty(obj.Data), v = string.empty(1,0);
            else, v = reshape(unique(obj.Data.Term, "stable"), 1, []);
            end
        end

        function v = get.quantities(obj)
            %QUANTITIES  Columns that can be plotted or fitted against Var.
            v = string.empty(1,0);
            if isempty(obj.Data), return, end
            skip = ["Index" "Name" "Term" "Component" "Flag" "Reason" ...
                    "Fitted" "Converged" "AtBound" obj.Var];
            for c = string(obj.Data.Properties.VariableNames)
                if ismember(c, skip) || endsWith(c, "_err"), continue, end
                if isnumeric(obj.Data.(c)) && any(isfinite(obj.Data.(c)))
                    v(end+1) = c; %#ok<AGROW>
                end
            end
        end

        % -----------------------------------------------------------------
        function T = get(obj, term)
            %GET  One track, as a table ordered by the series variable.
            arguments, obj, term (1,1) string, end
            k = obj.Data.Term == term;
            if ~any(k)
                error("raman:peaks:noSuchTerm", ...
                    "No track '%s'. This set has: %s.", term, ...
                    strjoin(obj.terms, ", "));
            end
            T = obj.Data(k, :);
        end

        function [x, y, e, rows] = curve(obj, term, quantity, opts)
            %CURVE  A quantity against the series variable, ready to fit.
            %
            %   [T, w, dw] = K.curve("p1", "FWHM")
            %
            %   Excluded rows and non-finite values are dropped. Flagged rows
            %   are KEPT unless DropFlagged is set: a flag is advice, and the
            %   decision to act on it belongs in your script, not in here.
            arguments
                obj
                term (1,1) string
                quantity (1,1) string = "Centre"
                opts.DropFlagged (1,1) logical = false
            end
            if strlength(obj.Var) == 0
                error("raman:peaks:noVariable", ...
                    "This set has no numeric series variable to plot against. " + ...
                    "Set K.Var, or add a metadata rule so Temperature (or " + ...
                    "Position, Time, ...) is read from the filenames.");
            end
            rowsAll = find(obj.Data.Term == term);
            if isempty(rowsAll)
                error("raman:peaks:noSuchTerm", ...
                    "No track '%s'. This set has: %s.", term, ...
                    strjoin(obj.terms, ", "));
            end
            vn = string(obj.Data.Properties.VariableNames);
            if ~ismember(quantity, vn)
                error("raman:peaks:noSuchQuantity", ...
                    "No column '%s'. Available: %s.", quantity, ...
                    strjoin(obj.quantities, ", "));
            end
            x = obj.Data.(obj.Var)(rowsAll);
            y = obj.Data.(quantity)(rowsAll);
            if ismember(quantity + "_err", vn)
                e = obj.Data.(quantity + "_err")(rowsAll);
            else
                e = nan(size(y));
            end
            keep = isfinite(x) & isfinite(y) & ~obj.Excluded(rowsAll);
            if opts.DropFlagged && ismember("Flag", vn)
                keep = keep & ~obj.Data.Flag(rowsAll);
            end
            x = x(keep); y = y(keep); e = e(keep);
            rows = rowsAll(keep);
            [x, o] = sort(x); y = y(o); e = e(o); rows = rows(o);
        end

        % -----------------------------------------------------------------
        function obj = exclude(obj, rows)
            %EXCLUDE  Take rows out of every curve (logical mask or indices).
            if islogical(rows)
                if numel(rows) ~= obj.nRows
                    error("raman:peaks:badMask", ...
                        "A logical mask needs %d entries, got %d.", ...
                        obj.nRows, numel(rows));
                end
                obj.Excluded = obj.Excluded | rows(:);
            else
                obj.Excluded(rows) = true;
            end
        end

        function obj = include(obj, rows)
            %INCLUDE  Put excluded rows back.
            if nargin < 2
                obj.Excluded(:) = false;
            elseif islogical(rows)
                obj.Excluded(rows(:)) = false;
            else
                obj.Excluded(rows) = false;
            end
        end

        function obj = reflag(obj, opts)
            %REFLAG  Re-run the quality checks, optionally with new thresholds.
            %
            %   K = K.reflag(JumpFactor=2)      % stricter about identity swaps
            %
            %   Use after editing the table by hand, or when the defaults are
            %   wrong for this sample, a broad magnon band and a sharp phonon
            %   do not deserve the same definition of "a jump".
            arguments
                obj
                opts.R2Min (1,1) double = NaN
                opts.JumpFactor (1,1) double = NaN
                opts.ErrFactor (1,1) double = NaN
                opts.MinFraction (1,1) double = NaN
            end
            th = obj.Thresholds;
            def = struct('R2Min', 0.90, 'JumpFactor', 4, 'ErrFactor', 5, ...
                'MinFraction', 0.01);
            f = fieldnames(def);
            for i = 1:numel(f)
                if ~isnan(opts.(f{i}))
                    th.(f{i}) = opts.(f{i});
                elseif ~isfield(th, f{i})
                    th.(f{i}) = def.(f{i});
                end
            end
            [fl, why] = raman.peaks.flag(obj.Data, obj.Var, ...
                R2Min=th.R2Min, JumpFactor=th.JumpFactor, ...
                ErrFactor=th.ErrFactor, MinFraction=th.MinFraction);
            obj.Data.Flag = fl;
            obj.Data.Reason = why;
            obj.Thresholds = th;
        end

        function T = qc(obj, opts)
            %QC  Just the rows the checks distrust, with the reason.
            arguments
                obj
                opts.All (1,1) logical = false
            end
            if isempty(obj.Data), T = table(); return, end
            k = obj.Data.Flag | obj.Excluded;
            if opts.All, k = true(obj.nRows, 1); end
            cols = intersect(["Index" "Name" string(obj.Var) "Term" "Centre" ...
                              "Centre_err" "FWHM" "R2" "Reason"], ...
                             string(obj.Data.Properties.VariableNames), "stable");
            T = obj.Data(k, cols);
            T.Excluded = obj.Excluded(k);
        end

        % -----------------------------------------------------------------
        function h = plot(obj, term, quantity, opts)
            %PLOT  One track against the series variable, with error bars.
            arguments
                obj
                term (1,1) string = ""
                quantity (1,1) string = "Centre"
                opts.Axes = []
                opts.ShowFlagged (1,1) logical = true
                opts.Marker (1,1) string = "o"
            end
            ax = opts.Axes; if isempty(ax), ax = gca; end
            if strlength(term) == 0, term = obj.terms(1); end
            [x, y, e] = obj.curve(term, quantity);
            hold(ax, "on")
            if any(isfinite(e)) && any(e > 0)
                h = errorbar(ax, x, y, e, Marker=opts.Marker, LineStyle="-", ...
                    LineWidth=1.1, MarkerFaceColor="auto", CapSize=3);
            else
                h = plot(ax, x, y, Marker=opts.Marker, LineStyle="-", ...
                    LineWidth=1.1, MarkerFaceColor="auto");
            end
            % Flagged and excluded points drawn on top, so a trend never hides
            % the fact that some of it is suspect.
            if opts.ShowFlagged
                k = obj.Data.Term == term;
                bad = k & (obj.Data.Flag | obj.Excluded);
                if any(bad)
                    xb = obj.Data.(obj.Var)(bad);
                    yb = obj.Data.(quantity)(bad);
                    plot(ax, xb, yb, "x", MarkerSize=10, LineWidth=1.4, ...
                        Color=[0.85 0.2 0.2]);
                end
            end
            hold(ax, "off")
            xlabel(ax, obj.Var); ylabel(ax, term + "  " + quantity);
            grid(ax, "on"); box(ax, "on")
        end

        % -----------------------------------------------------------------
        function files = write(obj, folder, opts)
            %WRITE  Save the tracks: one CSV for everything, plus per-peak files.
            %
            %   K.write("out/") writes
            %       <name>_tracks.csv       the whole long table
            %       <name>_qc.csv           the flagged rows
            %       aggregated/<term>.txt   one file per peak, in the layout the
            %                               previous Aggregated_Peaks scripts read
            %
            %   The per-peak files exist so the older Klemens / order-parameter
            %   scripts keep working against output from this app: two header
            %   lines, then the series variable followed by each parameter and
            %   its error, tab separated.
            arguments
                obj
                folder (1,1) string
                opts.Prefix (1,1) string = ""
                opts.Aggregated (1,1) logical = true
                % false leaves out the automatic quality flags: the Flag and
                % Reason columns and the _qc file.
                opts.Flags (1,1) logical = true
            end
            if ~isfolder(folder), mkdir(folder); end
            pre = opts.Prefix;
            if strlength(pre) == 0
                pre = obj.Name;
                if strlength(pre) == 0, pre = "tracks"; end
            end
            pre = string(regexprep(char(pre), '[^\w\-]', '_'));

            files = strings(1,0);
            T = obj.Data;
            T.Excluded = obj.Excluded;
            % The name each peak was given, beside the label it was fitted as.
            T = addvars(T, obj.nameOf(T.Term), After="Term", NewVariableNames="Peak");
            if ~opts.Flags
                T = removevars(T, intersect(["Flag" "Reason"], ...
                    string(T.Properties.VariableNames)));
            end
            f = fullfile(folder, pre + "_tracks.csv");
            writetable(T, f);  files(end+1) = string(f);

            Q = table();
            if opts.Flags, Q = obj.qc(); end
            if height(Q) > 0
                f = fullfile(folder, pre + "_qc.csv");
                writetable(Q, f);  files(end+1) = string(f);
            end

            if opts.Aggregated
                aggDir = fullfile(folder, "aggregated");
                if ~isfolder(aggDir), mkdir(aggDir); end
                for t = obj.terms
                    files(end+1) = obj.writeAggregatedTerm(aggDir, t); %#ok<AGROW>
                end
            end
        end

        function disp(obj)
            fprintf("  raman.peaks.Tracks");
            if strlength(obj.Name) > 0, fprintf(" '%s'", obj.Name); end
            fprintf("\n    %d rows, %d track(s): %s\n", obj.nRows, ...
                numel(obj.terms), strjoin(obj.terms, ", "));
            if strlength(obj.Var) > 0
                v = obj.Data.(obj.Var);
                fprintf("    against %s, %.5g to %.5g\n", obj.Var, ...
                    min(v), max(v));
            else
                fprintf("    no series variable, ordered by index\n");
            end
            if obj.nFlagged > 0
                fprintf("    %d row(s) flagged, K.qc to see why\n", obj.nFlagged);
            else
                fprintf("    nothing flagged\n");
            end
            if obj.nExcluded > 0
                fprintf("    %d row(s) excluded by hand\n", obj.nExcluded);
            end
            fprintf("\n");
        end
    end

    methods (Access = private)
        function n = nameOf(obj, terms)
            %NAMEOF  The given name of each term label, or the label itself.
            terms = string(terms);
            n = terms;
            for f = string(fieldnames(obj.Names))'
                n(terms == f) = string(obj.Names.(f));
            end
        end

        function f = writeAggregatedTerm(obj, folder, term)
            T = obj.get(term);
            names = obj.parameterNames(term);
            f = string(fullfile(folder, matlab.lang.makeValidName(term) + ".txt"));
            fid = fopen(f, "w");
            if fid < 0
                error("raman:peaks:cannotWrite", "Cannot write %s.", f);
            end
            closer = onCleanup(@() fclose(fid));
            nm = obj.nameOf(term);
            if nm ~= term
                fprintf(fid, "Peak: %s  (%s)\n", nm, term);
            else
                fprintf(fid, "Peak: %s\n", term);
            end
            hdr = obj.Var;
            if strlength(hdr) == 0, hdr = "Index"; end
            cols = hdr;
            for n = names, cols = [cols, n, "+-" + n + "_err"]; end %#ok<AGROW>
            cols = [cols, "FWHM", "+-FWHM_err", "Area", "+-Area_err"];
            fprintf(fid, "%s\n", strjoin(cols, char(9)));
            xv = T.(char(hdr));
            for i = 1:height(T)
                vals = xv(i);
                for n = names
                    vals(end+1) = T.(char(n))(i); %#ok<AGROW>
                    ec = char(n + "_err");
                    if ismember(string(ec), string(T.Properties.VariableNames))
                        vals(end+1) = T.(ec)(i); %#ok<AGROW>
                    else
                        vals(end+1) = NaN; %#ok<AGROW>
                    end
                end
                vals = [vals, T.FWHM(i), T.FWHM_err(i), T.Area(i), T.Area_err(i)]; %#ok<AGROW>
                fprintf(fid, "%s\n", strjoin(compose("%.8g", vals), char(9)));
            end
        end

        function names = parameterNames(obj, term)
            %PARAMETERNAMES  The fitted parameters of this term, in model order.
            names = string.empty(1,0);
            if isempty(obj.Series) || isempty(obj.Series.Template), return, end
            M = obj.Series.Template;
            k = find(M.labels == term, 1);
            if isempty(k), return, end
            cand = reshape(M.Terms(k).Comp.paramNames, 1, []);
            have = string(obj.Data.Properties.VariableNames);
            for c = cand
                v = string(matlab.lang.makeValidName(c));
                if ismember(v, have), names(end+1) = v; end %#ok<AGROW>
            end
        end
    end
end
