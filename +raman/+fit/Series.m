classdef Series
%SERIES  The fits of a whole SpectrumSet, kept together with its metadata.
%
%   Returned by raman.fit.fitSet. It is the object the peak-tracking and
%   physics stages consume: one row per spectrum, the metadata that came off
%   the filenames still attached, and every fitted parameter with its error.
%
%       F = raman.fit.fitSet(S, M, Range=[150 400]);
%       F                              % how many fitted, how many failed
%       F.gofTable                     % R2 / RMSE / convergence per spectrum
%       F.paramTable                   % wide: one row per spectrum
%       F.peakTable                    % long: one row per peak per spectrum
%       F.trend("p1", "Centre")        % centre vs Temperature, with error bars
%       F.plot(3)                      % the third fit, drawn
%       F.write("out/")                % the three tables as CSV
%
%   A failed spectrum keeps its row, with NaNs and the error message in
%   gofTable, rather than disappearing. A series that quietly returns 17 of
%   20 fits is how a trend line acquires a kink that is not in the sample.
%
%   See also raman.fit.fitSet, raman.fit.Result, raman.fit.Model

    properties
        Results  cell   = {}            % 1 x nSpectra, raman.fit.Result or []
        OK       (1,:) logical = logical.empty(1,0)
        Errors   (1,:) string  = string.empty(1,0)
        Template                        % the raman.fit.Model that was fitted
        Meta     table  = table()
        Name     (1,1) string = ""
        Range    (1,2) double = [-Inf Inf]
        Order    (1,:) double = []      % the sequence they were fitted in
        Elapsed  (1,1) double = NaN
    end

    properties (Dependent, SetAccess = private)
        nSpectra
        nFitted
        vars
    end

    methods
        function v = get.nSpectra(obj), v = numel(obj.Results); end
        function v = get.nFitted(obj),  v = nnz(obj.OK); end
        function v = get.vars(obj)
            if isempty(obj.Meta), v = string.empty(1,0);
            else, v = string(obj.Meta.Properties.VariableNames);
            end
        end

        function R = get(obj, k)
            %GET  One raman.fit.Result.
            arguments, obj, k (1,1) double, end
            if k < 1 || k > obj.nSpectra
                error("raman:fit:badIndex", ...
                    "Index %d is outside 1..%d.", k, obj.nSpectra);
            end
            R = obj.Results{k};
            if isempty(R)
                error("raman:fit:noResult", ...
                    "Spectrum %d has no fit: %s", k, obj.Errors(k));
            end
        end

        function T = gofTable(obj)
            %GOFTABLE  One row per spectrum: did it fit, and how well.
            n = obj.nSpectra;
            R2 = nan(n,1); adj = nan(n,1); rmse = nan(n,1); chi = nan(n,1);
            aic = nan(n,1); bic = nan(n,1); nf = nan(n,1);
            conv = false(n,1); bnd = nan(n,1); secs = nan(n,1);
            for k = 1:n
                if isempty(obj.Results{k}), continue, end
                g = obj.Results{k}.GOF;
                R2(k)=g.R2; adj(k)=g.adjR2; rmse(k)=g.RMSE; chi(k)=g.chi2red;
                aic(k)=g.AIC; bic(k)=g.BIC; nf(k)=g.nFree;
                conv(k)=obj.Results{k}.Converged;
                bnd(k)=nnz(obj.Results{k}.AtBound);
                secs(k)=obj.Results{k}.Elapsed;
            end
            T = obj.metaHead();
            T = [T, table(obj.OK(:), conv, R2, adj, rmse, chi, aic, bic, nf, ...
                bnd, secs, obj.Errors(:), ...
                VariableNames=["Fitted" "Converged" "R2" "adjR2" "RMSE" ...
                               "chi2red" "AIC" "BIC" "nFree" "AtBound" ...
                               "Seconds" "Error"])];
        end

        function T = paramTable(obj, opts)
            %PARAMTABLE  Wide: one row per spectrum, two columns per parameter.
            %   Every parameter appears as NAME and NAME_err, so the table can
            %   be dropped straight into a plot or a spreadsheet.
            arguments
                obj
                opts.Params (1,:) string = string.empty(1,0)   % subset, by full name
            end
            names = obj.paramNames();
            if ~isempty(opts.Params)
                names = names(ismember(names, opts.Params));
            end
            n = obj.nSpectra;
            T = obj.metaHead();
            for i = 1:numel(names)
                v = nan(n,1); e = nan(n,1);
                for k = 1:n
                    R = obj.Results{k};
                    if isempty(R), continue, end
                    j = find(R.paramNames == names(i), 1);
                    if isempty(j), continue, end
                    v(k) = R.P(j); e(k) = R.SE(j);
                end
                col = matlab.lang.makeValidName(names(i));
                T.(col) = v;
                T.(col + "_err") = e;
            end
        end

        function T = peakTable(obj, opts)
            %PEAKTABLE  Long: one row per peak per spectrum, with the metadata.
            %   This is the table the tracking and physics stages read: centre,
            %   height, FWHM and area for every peak at every temperature (or
            %   position, or time, whatever the set is a series in).
            arguments
                obj
                opts.Kinds (1,:) string = "peak"
            end
            rows = {};
            head = obj.metaHead();
            for k = 1:obj.nSpectra
                R = obj.Results{k};
                if isempty(R), continue, end
                P = R.peakTable(Kinds=opts.Kinds);
                if isempty(P), continue, end
                h = repmat(head(k,:), height(P), 1);
                rows{end+1} = [h, P]; %#ok<AGROW>
            end
            if isempty(rows)
                T = table(); return
            end
            T = vertcat(rows{:});
        end

        function names = paramNames(obj)
            %PARAMNAMES  Full parameter names, from the first successful fit.
            names = string.empty(1,0);
            for k = 1:obj.nSpectra
                if ~isempty(obj.Results{k})
                    names = obj.Results{k}.paramNames;
                    return
                end
            end
            if ~isempty(obj.Template), names = obj.Template.paramNames; end
        end

        function [h, T] = trend(obj, term, quantity, opts)
            %TREND  Plot one fitted quantity across the series.
            %
            %   F.trend("p1", "Centre")            % vs the first numeric variable
            %   F.trend("p1", "FWHM", Against="Temperature")
            %   F.trend("p1.xc")                   % a raw parameter, with its error
            %
            %   QUANTITY is a peakTable column (Centre, Height, FWHM, Area) or
            %   omitted when TERM is already a full parameter name.
            arguments
                obj
                term (1,1) string
                quantity (1,1) string = ""
                opts.Against (1,1) string = ""
                opts.Axes = []
                opts.Marker (1,1) string = "o"
            end
            xvar = opts.Against;
            if strlength(xvar) == 0, xvar = obj.defaultVar(); end

            if contains(term, ".")
                T = obj.paramTable(Params=term);
                col = matlab.lang.makeValidName(term);
                yv = T.(col); ev = T.(col + "_err");
                ylab = term;
            else
                P = obj.peakTable();
                if isempty(P)
                    error("raman:fit:noPeaks", "No peak rows to plot.");
                end
                k = P.Term == term;
                if ~any(k)
                    error("raman:fit:noSuchTerm", ...
                        "No term '%s' in the results. Available: %s.", ...
                        term, strjoin(unique(P.Term)', ", "));
                end
                if strlength(quantity) == 0, quantity = "Centre"; end
                T = P(k, :);
                yv = T.(quantity);
                if ismember(quantity + "_err", string(T.Properties.VariableNames))
                    ev = T.(quantity + "_err");
                else
                    ev = nan(size(yv));
                end
                ylab = term + " " + quantity;
            end

            if strlength(xvar) == 0
                xv = (1:numel(yv))'; xlab = "index";
            else
                xv = T.(xvar); xlab = xvar;
            end

            ax = opts.Axes; if isempty(ax), ax = gca; end
            good = isfinite(xv) & isfinite(yv);
            if any(isfinite(ev(good)))
                h = errorbar(ax, xv(good), yv(good), ev(good), ...
                    Marker=opts.Marker, LineStyle="-", LineWidth=1.1, ...
                    MarkerFaceColor="auto", CapSize=3);
            else
                h = plot(ax, xv(good), yv(good), Marker=opts.Marker, ...
                    LineStyle="-", LineWidth=1.1);
            end
            xlabel(ax, xlab); ylabel(ax, ylab);
            grid(ax, "on"); box(ax, "on")
        end

        function ax = plot(obj, k, varargin)
            %PLOT  Draw one fit (see raman.fit.Result.plot for the options).
            ax = obj.get(k).plot(varargin{:});
        end

        function files = write(obj, folder, opts)
            %WRITE  Save the tables next to each other, as CSV.
            %   Writes <name>_gof.csv, _params.csv and _peaks.csv. The peak
            %   table is the one the later stages read back.
            arguments
                obj
                folder (1,1) string
                opts.Prefix (1,1) string = ""
            end
            if ~isfolder(folder), mkdir(folder); end
            pre = opts.Prefix;
            if strlength(pre) == 0
                pre = obj.Name;
                if strlength(pre) == 0, pre = "fit"; end
            end
            pre = regexprep(char(pre), '[^\w\-]', '_');
            files = strings(1,0);
            sets = {"gof", obj.gofTable(); "params", obj.paramTable(); ...
                    "peaks", obj.peakTable()};
            for i = 1:size(sets,1)
                T = sets{i,2};
                if isempty(T), continue, end
                f = fullfile(folder, sprintf("%s_%s.csv", pre, sets{i,1}));
                writetable(T, f);
                files(end+1) = string(f); %#ok<AGROW>
            end
        end

        function disp(obj)
            fprintf("  raman.fit.Series");
            if strlength(obj.Name) > 0, fprintf(" '%s'", obj.Name); end
            fprintf("\n    %d of %d spectra fitted", obj.nFitted, obj.nSpectra);
            if ~isnan(obj.Elapsed), fprintf(" in %.1f s", obj.Elapsed); end
            fprintf("\n");
            if ~isempty(obj.Template)
                fprintf("    model: %d terms (%s)\n", obj.Template.nTerms, ...
                    strjoin(obj.Template.labels, ", "));
            end
            bad = find(~obj.OK);
            if ~isempty(bad)
                fprintf("    failed: %s\n", strjoin(string(bad), ", "));
            end
            r2 = nan(1, obj.nSpectra);
            for k = 1:obj.nSpectra
                if ~isempty(obj.Results{k}), r2(k) = obj.Results{k}.GOF.R2; end
            end
            if any(isfinite(r2))
                fprintf("    R2: min %.5f, median %.5f\n", ...
                    min(r2, [], "omitnan"), median(r2, "omitnan"));
            end
            fprintf("\n");
        end
    end

    methods (Access = private)
        function T = metaHead(obj)
            %METAHEAD  The metadata columns that belong on every output table.
            n = obj.nSpectra;
            if isempty(obj.Meta) || height(obj.Meta) ~= n
                T = table((1:n)', VariableNames="Index");
                return
            end
            v = obj.vars;
            drop = intersect("Source", v);
            T = obj.Meta(:, setdiff(v, drop, "stable"));
            T = addvars(T, (1:n)', Before=1, NewVariableNames="Index");
        end

        function v = defaultVar(obj)
            %DEFAULTVAR  The variable a series is most likely a series *in*.
            v = "";
            if isempty(obj.Meta), return, end
            preferred = ["Temperature" "Position" "Time" "Pressure" "Field" "Z"];
            for p = preferred
                if ismember(p, obj.vars) && isnumeric(obj.Meta.(p)) && ...
                        numel(unique(obj.Meta.(p)(isfinite(obj.Meta.(p))))) > 1
                    v = p; return
                end
            end
            for c = obj.vars
                if c == "Index", continue, end
                col = obj.Meta.(c);
                if isnumeric(col) && numel(unique(col(isfinite(col)))) > 1
                    v = c; return
                end
            end
        end
    end
end
