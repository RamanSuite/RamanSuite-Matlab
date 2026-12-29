classdef ParamGrid < handle
%PARAMGRID  The parameter grid, split into peaks and backgrounds.
%
%   Part of the RamanApp window. The application object owns the data
%   and the shell; this owns one piece of the behaviour and reaches the
%   rest through App.
%
%   See also RamanApp, raman.app.FitStage

    properties
        App                     % the RamanApp this belongs to
        % Which model parameter each row of each section is, and
        % the "label.param" the plot is currently highlighting.
        ParamRows = struct('peak', [], 'bg', [])
        SelParam  (1,1) string = ""
    end

    properties (Constant)
        % The columns, by name: the one place their order is set. "Fix"
        % holds the value in a fit; "Fix bounds" holds Lower and Upper
        % against everything that would move them on its own.
        COLS = ["Term" "Name" "Parameter" "Value" "Fix" "Lower" "Upper" ...
                "Fix bounds" "Tie"]
        WIDTHS = {76, 56, 62, 72, 34, 62, 62, 66, 44}
    end

    methods (Static)
        function k = col(name)
            %COL  The position of a column, by its name.
            k = find(raman.app.ui.ParamGrid.COLS == name, 1);
        end
    end

    methods
        function obj = ParamGrid(app)
            obj.App = app;
        end

        function t = makeParamGrid(obj, parent, which)
            %MAKEPARAMGRID  One of the two parameter sections.
            %
            %   The numbers are held as text rather than as doubles. A uitable
            %   ignores ColumnFormat the moment its data is a table or a
            %   numeric cell, and prints a start value of -1138.1 as
            %   -1.1381e+03; text puts the precision back under our control.
            % Name is yours to fill in: "Ag (1)", "E_g", and is what the
            % peak is called in the tracks, the physics stage and the exports.
            C = obj.COLS;
            fmt = repmat({'char'}, 1, numel(C));
            fmt(ismember(C, ["Fix" "Fix bounds"])) = {'logical'};
            t = uitable(parent, Data=cell(0, numel(C)), ...
                ColumnName=cellstr(C), ColumnFormat=fmt, ...
                ColumnEditable=~ismember(C, ["Term" "Parameter"]), ...
                ColumnWidth=obj.WIDTHS, ...
                RowName={}, SelectionType="row", ...
                CellEditCallback=@(~,ev) obj.onParamEdit(which, ev), ...
                SelectionChangedFcn=@(~,~) obj.onParamSelect(which));
        end

        function t = paramGrid(obj, which)
            %PARAMGRID  The uitable for "peak" or "bg".
            if which == "peak", t = obj.App.Ctrl.paramTable; else, t = obj.App.Ctrl.bgTable; end
        end

        function [pk, bg] = splitParams(obj)
            %SPLITPARAMS  Parameter indices belonging to peaks, and the rest.
            n = obj.App.Model.nParams;
            isPk = false(1, n);
            i = 0;
            for k = 1:obj.App.Model.nTerms
                m = numel(obj.App.Model.Terms(k).P0);
                isPk(i+(1:m)) = obj.App.Model.Terms(k).Comp.Kind == "peak";
                i = i + m;
            end
            pk = find(isPk); bg = find(~isPk);
        end

        function onParamEdit(obj, which, ev)
            %ONPARAMEDIT  A cell in one of the parameter grids was changed.
            if isempty(ev.Indices), return, end
            row = ev.Indices(1); col = ev.Indices(2);
            rows = obj.ParamRows.(which);
            if row < 1 || row > numel(rows)
                obj.refreshParamTable(); return
            end
            name = obj.App.Model.paramNames(rows(row));
            locked = ismember(name, obj.App.Model.LockedBounds);
            try
                switch obj.COLS(col)
                    case "Name"
                        % A name belongs to the whole term, whichever of its
                        % rows it was typed into.
                        label = extractBefore(name, ".");
                        obj.App.setPeakName(label, string(ev.NewData));
                        obj.App.Stages.peaks.refreshTrackNames();
                        obj.App.Stages.peaks.refreshTrackPlot();
                    case "Value"
                        % A new width keeps the peak as tall as it was: a
                        % Voigt's A is an area, so narrowing it at fixed A
                        % would make a spike. Shapes whose A is a height
                        % are unaffected.
                        [t, p] = obj.App.Model.paramIndex(name);
                        T = obj.App.Model.Terms(t);
                        pn = string(T.Comp.paramNames);
                        isWidth = T.Comp.Kind == "peak" && ismember(pn(p), ...
                            ["w" "wG" "wL" "Gamma" "gamma" "fwhm" "FWHM" "sigma"]);
                        H0 = 0;
                        if isWidth, [~, ~, H0] = raman.fit.termShape(T.Comp, T.P0); end
                        obj.App.Model = obj.App.Model.setParam(name, ...
                            Value=obj.parseNum(ev.NewData, name, "Value"));
                        if isWidth && H0 > 0
                            obj.App.Model = raman.fit.keepHeight(obj.App.Model, T.Label, H0);
                        end
                    case {"Lower", "Upper"}
                        if locked
                            error("raman:app:boundsFixed", "The bounds of %s are " + ...
                                "fixed. Untick Fix bounds to change them.", name);
                        end
                        w = obj.COLS(col);
                        v = obj.parseNum(ev.NewData, name, w);
                        if w == "Lower"
                            obj.App.Model = obj.App.Model.setParam(name, Lower=v);
                        else
                            obj.App.Model = obj.App.Model.setParam(name, Upper=v);
                        end
                    case "Fix"
                        obj.App.Model = obj.App.Model.setParam(name, Fixed=logical(ev.NewData));
                    case "Fix bounds"
                        obj.App.Model = obj.App.Model.lockBounds(name, logical(ev.NewData));
                    case "Tie"
                        obj.App.Model = obj.App.Model.setParam(name, Tie=string(ev.NewData));
                    otherwise
                        return
                end
            catch ME
                uialert(obj.App.Fig, ME.message, "Cannot set that");
            end
            obj.refreshParamTable();
            obj.App.refreshFitPlot();
        end

        function v = parseNum(~, raw, name, what)
            %PARSENUM  A typed cell back to a number. "inf", "-inf" and plain
            %   exponent forms all work; anything else is refused rather than
            %   quietly written into the model as NaN.
            if isnumeric(raw) && isscalar(raw), v = double(raw); return, end
            v = str2double(strtrim(string(raw)));
            if isnan(v)
                error("raman:app:badNumber", ...
                    "'%s' is not a number, so %s of %s was left alone.", ...
                    string(raw), what, name);
            end
        end

        function refreshParamTable(obj)
            T = obj.App.Model.paramTable();
            [pk, bg] = obj.splitParams();
            obj.ParamRows = struct('peak', pk, 'bg', bg);
            obj.fillParamGrid("peak", T, pk);
            obj.fillParamGrid("bg", T, bg);
            % Writing Data drops the selection; put it back on the same
            % parameter so the highlight and its bound handles survive a fit.
            obj.selectParamRow(obj.SelParam);
        end

        function fillParamGrid(obj, which, T, rows)
            %FILLPARAMGRID  Push one section's rows into its uitable.
            %
            %   A term's name is printed once, on its first row, rather than
            %   again beside every parameter it owns: three parameters of one
            %   Lorentzian are one thing, and repeating the label three times
            %   said so less clearly than a band of colour does. Each term gets
            %   its own tint, and its name is set in the colour its curve is
            %   drawn in, so the grid and the plot name the same peak the same
            %   way.
            t = obj.paramGrid(which);
            C = obj.COLS; c = @(nm) find(C == nm, 1);
            if isempty(T) || isempty(rows)
                t.Data = cell(0, numel(C));
                removeStyle(t);
                return
            end
            n = numel(rows);
            D = cell(n, numel(C));
            term = strings(n,1);
            lockedAll = obj.App.Model.boundsLocked();
            for i = 1:n
                k = rows(i);
                term(i) = T.Term(k);
                first = i == 1 || term(i) ~= term(i-1);
                D{i,c("Term")} = ''; D{i,c("Name")} = '';
                if first
                    D{i,c("Term")} = char(term(i));
                    nm = obj.App.peakName(term(i));
                    if nm ~= term(i), D{i,c("Name")} = char(nm); end
                end
                D{i,c("Parameter")} = char(raman.app.ui.Theme.paramLabel(T.Parameter(k)));
                D{i,c("Value")} = obj.numText(T.Value(k));
                D{i,c("Fix")} = logical(T.Fixed(k));
                D{i,c("Lower")} = obj.numText(T.Lower(k));
                D{i,c("Upper")} = obj.numText(T.Upper(k));
                D{i,c("Fix bounds")} = lockedAll(k);
                D{i,c("Tie")} = char(T.Tie(k));
            end
            t.Data = D;
            obj.bandByTerm(t, term);
            obj.markBounds(t, T, rows);
            % Fixed bounds read as fixed: greyed.
            r = reshape(find(lockedAll(rows)), [], 1);
            if ~isempty(r)
                n1 = numel(r);
                cells = [[r; r], [repmat(c("Lower"), n1, 1); repmat(c("Upper"), n1, 1)]];
                addStyle(t, uistyle(FontColor=[0.45 0.47 0.52], FontAngle="italic", ...
                    BackgroundColor=[0.93 0.94 0.96]), "cell", cells);
            end
        end

        function markBounds(~, t, T, rows)
            %MARKBOUNDS  Show which parameters sit at, or close to, a bound.
            %
            %   The value turns amber and the bound it is pressing against
            %   turns red, so a peak held up by its limits is seen at once
            %   rather than read off a list. Close means within 1% of the
            %   allowed range (or of the value itself, for a one-sided
            %   bound). Fixed parameters are left alone: they sit where they
            %   were put.
            v = T.Value(rows); lo = T.Lower(rows); hi = T.Upper(rows);
            free = ~logical(T.Fixed(rows));
            span = hi - lo;
            tol = 0.01 * span;
            open = ~isfinite(span);
            tol(open) = 1e-3 * max(abs(v(open)), 1);
            nearLo = free & isfinite(lo) & (v - lo) <= tol;
            nearHi = free & isfinite(hi) & (hi - v) <= tol;
            if ~any(nearLo | nearHi), return, end
            col = @(nm) raman.app.ui.ParamGrid.col(nm);
            r = find(nearLo | nearHi);
            addStyle(t, uistyle(BackgroundColor=[1.00 0.90 0.70], ...
                FontWeight="bold"), "cell", [r, repmat(col("Value"), numel(r), 1)]);
            red = uistyle(FontColor=[0.78 0.15 0.10], FontWeight="bold");
            if any(nearLo)
                r = find(nearLo); addStyle(t, red, "cell", [r, repmat(col("Lower"), numel(r), 1)]);
            end
            if any(nearHi)
                r = find(nearHi); addStyle(t, red, "cell", [r, repmat(col("Upper"), numel(r), 1)]);
            end
        end

        function bandByTerm(obj, t, term)
            %BANDBYTERM  One soft stripe per term, and the term's own colour on
            %   the name that heads it.
            removeStyle(t);
            labels = obj.App.Model.labels;
            cmap = lines(max(numel(labels), 1));
            groups = unique(term, "stable");
            for g = 1:numel(groups)
                r = find(term == groups(g));
                if mod(g, 2) == 0
                    addStyle(t, uistyle(BackgroundColor=[0.960 0.972 0.988]), ...
                        "row", r);
                end
                k = find(labels == groups(g), 1);
                if isempty(k), k = g; end
                col = cmap(min(k, size(cmap,1)), :);
                addStyle(t, uistyle(FontColor=col*0.75, FontWeight="bold"), ...
                    "cell", [r(1) 1]);
            end
        end

        function s = numText(~, v)
            %NUMTEXT  A parameter as the grid shows it: six significant
            %   figures, and Inf spelled out rather than rendered as 1e+308.
            if isinf(v)
                if v > 0, s = 'Inf'; else, s = '-Inf'; end
            else
                s = sprintf('%.6g', v);
            end
        end

        function onParamSelect(obj, which)
            %ONPARAMSELECT  A row was clicked: highlight that term on the plot.
            %   Only one of the two sections holds a selection at a time.
            other = "bg"; if which == "bg", other = "peak"; end
            t = obj.paramGrid(other);
            t.Selection = [];
            obj.SelParam = obj.selectedParamName(which);
            obj.App.refreshFitPlot();
            if strlength(obj.SelParam) == 0, return, end
            try
                [t, p] = obj.App.Model.paramIndex(obj.SelParam);
            catch
                return
            end
            if obj.App.paramRole(t, p) == "none"
                obj.App.hint("%s has no place on the plot; edit its " + ...
                    "bounds in the grid.", obj.SelParam);
            else
                obj.App.hint("%s highlighted. Drag the lo/hi markers to set its " + ...
                    "bounds.", obj.SelParam);
            end
        end

        function name = selectedParamName(obj, which)
            %SELECTEDPARAMNAME  Full "label.param" of the highlighted row, or "".
            name = "";
            if nargin < 2
                for w = ["peak" "bg"]
                    name = obj.selectedParamName(w);
                    if strlength(name) > 0, return, end
                end
                return
            end
            sel = obj.paramGrid(which).Selection;
            rows = obj.ParamRows.(which);
            if isempty(sel) || sel(1) < 1 || sel(1) > numel(rows), return, end
            name = obj.App.Model.paramNames(rows(sel(1)));
        end

        function selectParamRow(obj, name)
            %SELECTPARAMROW  Point whichever section owns a parameter at it.
            %   Silently clears the highlight if it no longer exists.
            obj.App.Ctrl.paramTable.Selection = [];
            obj.App.Ctrl.bgTable.Selection = [];
            idx = find(obj.App.Model.paramNames == string(name), 1);
            if isempty(idx), obj.SelParam = ""; return, end
            obj.SelParam = string(name);
            for which = ["peak" "bg"]
                r = find(obj.ParamRows.(which) == idx, 1);
                if ~isempty(r)
                    t = obj.paramGrid(which);
                    t.Selection = r;
                    return
                end
            end
        end

        function t = selectedTermIndex(obj)
            %SELECTEDTERMINDEX  Which term the highlighted parameter belongs to.
            t = 0;
            if strlength(obj.SelParam) == 0, return, end
            parts = split(obj.SelParam, ".");
            k = find(obj.App.Model.labels == parts(1), 1);
            if ~isempty(k), t = k; end
        end

        function showTermValues(obj, M, t)
            %SHOWTERMVALUES  Term T's values from model M, written into the
            %   Value cells as they stand, while a term is dragged on the
            %   plot, before the model itself has taken them.
            names = M.labels(t) + "." + M.Terms(t).Comp.paramNames;
            all = M.paramNames;
            vc = obj.col("Value");
            for which = ["peak" "bg"]
                rows = obj.ParamRows.(which);
                if isempty(rows), continue, end
                tb = obj.paramGrid(which);
                D = tb.Data;
                changed = false;
                for p = 1:numel(names)
                    r = find(rows == find(all == names(p), 1), 1);
                    if isempty(r) || r > size(D, 1), continue, end
                    txt = obj.numText(M.Terms(t).P0(p));
                    if ~isequal(D{r, vc}, txt), D{r, vc} = txt; changed = true; end
                end
                if changed, tb.Data = D; end
            end
        end

        % -----------------------------------------------------------------
    end
end
