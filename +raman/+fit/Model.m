classdef Model
%MODEL  A composite spectral model: a sum of named raman.model.Component terms.
%
%   A model is a list of *terms*. Each term is one component from the library
%   (a peak, a background or a continuum: built-in, plugin or one you defined
%   yourself this session) together with a short instance LABEL and its own
%   start value, bounds, fixed flags and ties. Two Lorentzians in one model are
%   two terms sharing a component; they are told apart by their labels.
%
%   Every parameter has a full name "label.param", e.g. "ph1.xc". That name is
%   what setParam, ties, the result tables and the app's parameter grid all
%   use, so a parameter can be referred to unambiguously anywhere.
%
%       M = raman.fit.Model();
%       M = M.add("lorentzian", Label="ph1", P0=[195 500 8]);
%       M = M.add("lorentzian", Label="ph2", P0=[233 300 12]);
%       M = M.add("quadratic");
%       M = M.setParam("ph2.w", Tie="ph1.w");      % one shared width
%       M = M.setParam("ph1.xc", Lower=190, Upper=200);
%
%       R = raman.fit.fitSpectrum(s, M, Range=[150 400]);
%
%   Shorthand: raman.fit.Model(["lorentzian" "lorentzian" "linear"]) builds the
%   same thing with automatic labels.
%
%   FIXED vs TIED.  A fixed parameter is held at its start value and costs the
%   fit nothing. A tied parameter is forced equal to another parameter, which
%   is then the only one actually varied, so tying two widths removes one
%   degree of freedom rather than adding a penalty term. Both are handled by
%   reducing the parameter vector before the solver ever sees it, so the
%   reported degrees of freedom, errors and AIC stay consistent.
%
%   See also raman.fit.fitSpectrum, raman.fit.fitSet, raman.model.Component

    properties
        Terms  struct = struct('Label',{},'Comp',{},'P0',{},'Lower',{}, ...
                               'Upper',{},'Fixed',{},'Tie',{})
        Name  (1,1) string = ""
        % Parameters whose Lower and Upper are fixed by the user ("label.param"):
        % nothing changes them on its own, not refine widening a bound a
        % fit rests on, not the batch's "follow" window, not dragging the
        % bound handles. Only typing new bounds in does, once unlocked.
        LockedBounds (1,:) string = string.empty(1,0)
    end

    properties (Dependent, SetAccess = private)
        nTerms
        nParams
        labels
        paramNames      % full "label.param" names, in packing order
    end

    methods
        function obj = Model(spec, opts)
            %MODEL  Build an empty model, or one from a list of component names.
            arguments
                spec = string.empty
                opts.Name (1,1) string = ""
            end
            obj.Name = opts.Name;
            if isempty(spec), return, end
            if isa(spec, "raman.model.Component") || isstring(spec) || ischar(spec)
                spec = num2cell(spec);
            end
            if ~iscell(spec), spec = {spec}; end
            for k = 1:numel(spec)
                obj = obj.add(spec{k});
            end
        end

        function v = get.nTerms(obj), v = numel(obj.Terms); end

        function v = get.nParams(obj)
            v = 0;
            for k = 1:numel(obj.Terms), v = v + numel(obj.Terms(k).P0); end
        end

        function v = get.labels(obj)
            if isempty(obj.Terms)
                v = string.empty(1,0);
            else
                v = string({obj.Terms.Label});
            end
        end

        function v = get.paramNames(obj)
            v = string.empty(1,0);
            for k = 1:numel(obj.Terms)
                pn = reshape(obj.Terms(k).Comp.paramNames, 1, []);
                v = [v, obj.Terms(k).Label + "." + pn];   %#ok<AGROW>
            end
        end

        % -----------------------------------------------------------------
        function obj = add(obj, comp, opts)
            %ADD  Append a term.
            %
            %   M = M.add("lorentzian")
            %   M = M.add("lorentzian", Label="ph1", P0=[195 500 8])
            %   M = M.add(c, Lower=..., Upper=..., Fixed=[false true false])
            %
            %   SeedX/SeedY use the component's own Guess against that data
            %   instead of its declared defaults.
            arguments
                obj
                comp
                opts.Label (1,1) string = ""
                opts.P0    (1,:) double = []
                opts.Lower (1,:) double = []
                opts.Upper (1,:) double = []
                opts.Fixed (1,:) logical = logical.empty(1,0)
                opts.Tie   (1,:) string = string.empty(1,0)
                opts.SeedX (:,1) double = []
                opts.SeedY (:,1) double = []
            end
            if ~isa(comp, "raman.model.Component")
                comp = raman.model.get(string(comp));
            end
            comp.validate();

            label = opts.Label;
            if strlength(label) == 0
                label = obj.uniqueLabel(comp.Name);
            elseif ismember(label, obj.labels)
                error("raman:fit:duplicateLabel", ...
                    "This model already has a term labelled '%s'. Labels must " + ...
                    "be unique: they are how parameters are named.", label);
            end
            if ~isvarname(char(label))
                error("raman:fit:badLabel", ...
                    "Label '%s' is not a valid identifier (letters, digits and " + ...
                    "underscore, not starting with a digit).", label);
            end

            k = comp.nParams;
            t = struct();
            t.Label = label;
            t.Comp  = comp;
            if ~isempty(opts.SeedX)
                t.P0 = comp.initial(opts.SeedX, opts.SeedY);
            else
                t.P0 = reshape(comp.Params.Default, 1, []);
            end
            t.Lower = reshape(comp.Params.Lower, 1, []);
            t.Upper = reshape(comp.Params.Upper, 1, []);
            t.Fixed = false(1, k);
            if ismember("Fixed", string(comp.Params.Properties.VariableNames))
                t.Fixed = reshape(logical(comp.Params.Fixed), 1, []);
            end
            t.Tie = strings(1, k);

            t = raman.fit.Model.overrideField(t, "P0",    opts.P0,    label, k);
            t = raman.fit.Model.overrideField(t, "Lower", opts.Lower, label, k);
            t = raman.fit.Model.overrideField(t, "Upper", opts.Upper, label, k);
            t = raman.fit.Model.overrideField(t, "Fixed", opts.Fixed, label, k);
            t = raman.fit.Model.overrideField(t, "Tie",   opts.Tie,   label, k);

            t.P0 = min(max(t.P0, t.Lower), t.Upper);

            if isempty(obj.Terms)
                obj.Terms = t;
            else
                obj.Terms(end+1) = t;
            end
        end

        function obj = remove(obj, label)
            %REMOVE  Drop a term by label (or index), clearing ties into it.
            if isnumeric(label)
                k = label;
            else
                k = obj.termIndex(string(label));
            end
            gone = obj.Terms(k).Label;
            obj.Terms(k) = [];
            for i = 1:numel(obj.Terms)
                dead = startsWith(obj.Terms(i).Tie, gone + ".");
                obj.Terms(i).Tie(dead) = "";
            end
        end

        function k = termIndex(obj, label)
            %TERMINDEX  Index of a term from its label.
            k = find(obj.labels == string(label), 1);
            if isempty(k)
                error("raman:fit:noSuchTerm", ...
                    "No term labelled '%s'. This model has: %s.", ...
                    label, strjoin(obj.labels, ", "));
            end
        end

        function [t, p] = paramIndex(obj, fullName)
            %PARAMINDEX  Locate "label.param" -> term index, parameter index.
            fullName = string(fullName);
            parts = split(fullName, ".");
            if numel(parts) ~= 2
                error("raman:fit:badParamName", ...
                    "Parameter names are 'label.param'; got '%s'.", fullName);
            end
            t = obj.termIndex(parts(1));
            p = find(obj.Terms(t).Comp.paramNames == parts(2), 1);
            if isempty(p)
                error("raman:fit:noSuchParam", ...
                    "Term '%s' (%s) has no parameter '%s'. It has: %s.", ...
                    parts(1), obj.Terms(t).Comp.Name, parts(2), ...
                    strjoin(obj.Terms(t).Comp.paramNames, ", "));
            end
        end

        function obj = lockBounds(obj, fullName, tf)
            %LOCKBOUNDS  Fix (TF true) or free one parameter's bounds.
            %   M = M.lockBounds("ph1.xc", true)
            obj.paramIndex(fullName);               % validates the name
            obj.LockedBounds = setdiff(obj.LockedBounds, fullName, "stable");
            if tf, obj.LockedBounds(end+1) = fullName; end
        end

        function m = boundsLocked(obj)
            %BOUNDSLOCKED  Logical over all parameters: bounds fixed or not.
            m = ismember(obj.paramNames, obj.LockedBounds);
        end

        function obj = setParam(obj, fullName, opts)
            %SETPARAM  Change one parameter's value, bounds, fixed flag or tie.
            %
            %   M = M.setParam("ph1.xc", Value=195, Lower=190, Upper=200)
            %   M = M.setParam("ph2.w",  Tie="ph1.w")
            %   M = M.setParam("bg1.a2", Fixed=true)
            arguments
                obj
                fullName (1,1) string
                opts.Value (1,1) double = NaN
                opts.Lower (1,1) double = NaN
                opts.Upper (1,1) double = NaN
                opts.Fixed = []
                opts.Tie   (1,1) string = "<keep>"
            end
            [t, p] = obj.paramIndex(fullName);
            if ~isnan(opts.Lower), obj.Terms(t).Lower(p) = opts.Lower; end
            if ~isnan(opts.Upper), obj.Terms(t).Upper(p) = opts.Upper; end
            if ~isnan(opts.Value), obj.Terms(t).P0(p)    = opts.Value; end
            if ~isempty(opts.Fixed), obj.Terms(t).Fixed(p) = logical(opts.Fixed); end
            if opts.Tie ~= "<keep>"
                if strlength(opts.Tie) > 0
                    if opts.Tie == fullName
                        error("raman:fit:selfTie", ...
                            "'%s' cannot be tied to itself.", fullName);
                    end
                    obj.paramIndex(opts.Tie);   % validates that the target exists
                end
                obj.Terms(t).Tie(p) = opts.Tie;
            end
            if obj.Terms(t).Lower(p) > obj.Terms(t).Upper(p)
                error("raman:fit:badBounds", ...
                    "'%s': lower bound %g is above upper bound %g.", ...
                    fullName, obj.Terms(t).Lower(p), obj.Terms(t).Upper(p));
            end
            obj.Terms(t).P0(p) = min(max(obj.Terms(t).P0(p), ...
                obj.Terms(t).Lower(p)), obj.Terms(t).Upper(p));
        end

        % -----------------------------------------------------------------
        %  Vector form
        % -----------------------------------------------------------------
        function p = start(obj),  p = obj.gather("P0");    end
        function v = lower(obj),  v = obj.gather("Lower"); end
        function v = upper(obj),  v = obj.gather("Upper"); end
        function v = fixed(obj),  v = logical(obj.gather("Fixed")); end

        function v = ties(obj)
            v = strings(1, obj.nParams);
            i = 0;
            for k = 1:numel(obj.Terms)
                m = numel(obj.Terms(k).P0);
                v(i+(1:m)) = obj.Terms(k).Tie;
                i = i + m;
            end
        end

        function obj = setValues(obj, p)
            %SETVALUES  Write a packed parameter vector back into the terms.
            p = reshape(p, 1, []);
            if numel(p) ~= obj.nParams
                error("raman:fit:paramCount", ...
                    "This model has %d parameters but received %d.", ...
                    obj.nParams, numel(p));
            end
            i = 0;
            for k = 1:numel(obj.Terms)
                m = numel(obj.Terms(k).P0);
                obj.Terms(k).P0 = p(i+(1:m));
                i = i + m;
            end
        end

        function obj = autoSeed(obj, x, y, opts)
            %AUTOSEED  Re-seed terms from the data using each component's Guess.
            %   Terms whose component supplies no Guess keep their current start
            %   values, so a hand-tuned peak is not thrown away.
            arguments
                obj
                x (:,1) double
                y (:,1) double
                opts.Only (1,:) string = string.empty(1,0)   % labels; empty = all
            end
            for k = 1:numel(obj.Terms)
                if ~isempty(opts.Only) && ~ismember(obj.Terms(k).Label, opts.Only)
                    continue
                end
                c = obj.Terms(k).Comp;
                if isempty(c.Guess), continue, end
                p = c.initial(x, y);
                obj.Terms(k).P0 = min(max(p, obj.Terms(k).Lower), obj.Terms(k).Upper);
            end
        end

        % -----------------------------------------------------------------
        %  Reduction: full parameter vector <-> the free ones the solver sees
        % -----------------------------------------------------------------
        function [q0, ql, qu, expand, root] = reduce(obj)
            %REDUCE  Map the model onto its independent (free) parameters.
            %
            %   [q0,ql,qu,expand] = M.reduce() returns start values and bounds
            %   for the free parameters only, and EXPAND(q) -> the full vector.
            %   ROOT(i) is the index of the parameter that parameter i follows
            %   (itself, when untied).
            n = obj.nParams;
            names = obj.paramNames;
            tie   = obj.ties();
            p0 = obj.start(); lb = obj.lower(); ub = obj.upper();
            fx = obj.fixed();

            root = 1:n;
            for i = 1:n
                seen = i; j = i;
                while strlength(tie(j)) > 0
                    nxt = find(names == tie(j), 1);
                    if isempty(nxt)
                        error("raman:fit:danglingTie", ...
                            "'%s' is tied to '%s', which is not in the model.", ...
                            names(i), tie(j));
                    end
                    if ismember(nxt, seen)
                        error("raman:fit:circularTie", ...
                            "Circular tie involving '%s'.", names(i));
                    end
                    seen(end+1) = nxt; %#ok<AGROW>
                    j = nxt;
                end
                root(i) = j;
            end

            % A parameter tied to a fixed one is itself fixed, and follows the
            % root's start value rather than its own.
            p0 = p0(root);
            fx = fx(root);

            isRoot = root == (1:n);
            freeRoots = find(isRoot & ~fx);

            q0 = p0(freeRoots); ql = lb(freeRoots); qu = ub(freeRoots);

            slot = zeros(1, n);
            slot(freeRoots) = 1:numel(freeRoots);
            expand = @(q) raman.fit.Model.expandVector(q, root, slot, p0);
        end

        % -----------------------------------------------------------------
        %  Evaluation
        % -----------------------------------------------------------------
        function y = eval(obj, p, x)
            %EVAL  Total model: the sum of every term.
            arguments, obj, p (1,:) double, x (:,1) double, end
            y = sum(obj.evalTerms(p, x), 2);
        end

        function Yt = evalTerms(obj, p, x)
            %EVALTERMS  Each term separately, as an nPoints-by-nTerms matrix.
            arguments, obj, p (1,:) double, x (:,1) double, end
            if numel(p) ~= obj.nParams
                error("raman:fit:paramCount", ...
                    "This model has %d parameters but received %d.", ...
                    obj.nParams, numel(p));
            end
            Yt = zeros(numel(x), numel(obj.Terms));
            i = 0;
            for k = 1:numel(obj.Terms)
                m = numel(obj.Terms(k).P0);
                Yt(:,k) = obj.Terms(k).Comp.eval(p(i+(1:m)), x);
                i = i + m;
            end
        end

        function [Yd, base, floors] = displayTerms(obj, Yt, x, opts)
            %DISPLAYTERMS  The terms as they are drawn: each peak standing on
            %   the background rather than on zero, but kept apart from it.
            %
            %   [Yd, base, floors] = M.displayTerms(Yt), with Yt from
            %   evalTerms. BASE is the sum of the background terms.
            %
            %   A peak is drawn over its own extent only (where it is above 1%
            %   of its height; NaN elsewhere), lifted onto a straight line
            %   that meets the background at the two ends of that extent. So
            %   a peak shows its own shape, sitting where the data are, and a
            %   feature of the background (a hump, a step) is not copied
            %   into every peak drawn across it. FLOORS is that line for each
            %   column, what a fill under the peak should stop at.
            %   A continuum (broad by nature) stands on the whole background;
            %   the background columns are returned as they are, on zero.
            %
            %   M.displayTerms(Yt, Mode="stacked") is the old, additive view:
            %   every peak and continuum plus the whole background, at every x.
            %   Display only, the fit and the tables stay one term per column.
            %   X (optional) is the grid Yt was evaluated on; without it the
            %   points are taken as evenly spaced.
            arguments
                obj
                Yt double
                x (:,1) double = []
                opts.Mode (1,1) string {mustBeMember(opts.Mode, ["peaks" "stacked"])} = "peaks"
                opts.Extent (1,1) double = 0.01
            end
            isBg = obj.kindMask("background");
            n = size(Yt, 1);
            base = sum(Yt(:, isBg), 2);
            if isempty(x) || numel(x) ~= n, x = (1:n)'; end
            Yd = Yt;
            floors = zeros(size(Yt));
            for k = 1:size(Yt, 2)
                if isBg(k), continue, end
                if opts.Mode == "stacked" || obj.Terms(k).Comp.Kind ~= "peak"
                    Yd(:,k) = Yt(:,k) + base;
                    floors(:,k) = base;
                    continue
                end
                y = Yt(:,k);
                top = max(abs(y));
                on = abs(y) >= opts.Extent * top;
                if ~(top > 0) || ~any(on)
                    Yd(:,k) = NaN; floors(:,k) = NaN;
                    continue
                end
                l = find(on, 1); r = find(on, 1, "last");
                fl = NaN(n, 1);
                if r > l
                    fl(l:r) = base(l) + (base(r) - base(l)) * (x(l:r) - x(l)) / (x(r) - x(l));
                else
                    fl(l) = base(l);
                end
                Yd(:,k) = y + fl;
                floors(:,k) = fl;
            end
        end

        function y = evalAt(obj, x)
            %EVALAT  The model at its current start (or fitted) values.
            y = obj.eval(obj.start(), x);
        end

        function k = kindMask(obj, kind)
            %KINDMASK  Logical over terms: "peak", "background" or "continuum".
            k = false(1, numel(obj.Terms));
            for i = 1:numel(obj.Terms)
                k(i) = obj.Terms(i).Comp.Kind == string(kind);
            end
        end

        % -----------------------------------------------------------------
        function T = paramTable(obj)
            %PARAMTABLE  Every parameter as one row, what the app's grid shows.
            n = obj.nParams;
            if n == 0
                T = table(Size=[0 10], ...
                    VariableTypes=["string" "string" "string" "double" "double" ...
                                   "double" "logical" "string" "string" "string"], ...
                    VariableNames=["Term" "Component" "Parameter" "Value" ...
                                   "Lower" "Upper" "Fixed" "Tie" "Unit" "Description"]);
                return
            end
            term = strings(n,1); compn = strings(n,1); pname = strings(n,1);
            unit = strings(n,1); desc = strings(n,1);
            i = 0;
            for k = 1:numel(obj.Terms)
                c = obj.Terms(k).Comp;
                m = c.nParams;
                term(i+(1:m))  = obj.Terms(k).Label;
                compn(i+(1:m)) = c.Name;
                pname(i+(1:m)) = reshape(c.paramNames, [], 1);
                v = string(c.Params.Properties.VariableNames);
                if ismember("Unit", v),        unit(i+(1:m)) = string(c.Params.Unit); end
                if ismember("Description", v), desc(i+(1:m)) = string(c.Params.Description); end
                i = i + m;
            end
            T = table(term, compn, pname, obj.start()', obj.lower()', obj.upper()', ...
                obj.fixed()', obj.ties()', unit, desc, ...
                VariableNames=["Term" "Component" "Parameter" "Value" "Lower" ...
                               "Upper" "Fixed" "Tie" "Unit" "Description"]);
        end

        function h = plot(obj, x, opts)
            %PLOT  The model at its current values, with each term shown.
            arguments
                obj
                x (:,1) double = linspace(0,1000,1000)'
                opts.Axes = []
                opts.Components (1,1) logical = true
            end
            ax = opts.Axes; if isempty(ax), ax = gca; end
            p = obj.start();
            Yt = obj.evalTerms(p, x);
            hold(ax, "on")
            h = plot(ax, x, sum(Yt,2), LineWidth=1.8, Color=[0.85 0.2 0.2]);
            if opts.Components && obj.nTerms > 1
                for k = 1:obj.nTerms
                    plot(ax, x, Yt(:,k), LineWidth=0.9, LineStyle="--");
                end
            end
            hold(ax, "off")
            box(ax, "on")
        end

        function disp(obj)
            fprintf("  raman.fit.Model");
            if strlength(obj.Name) > 0, fprintf(" '%s'", obj.Name); end
            fprintf("\n    %d terms, %d parameters", obj.nTerms, obj.nParams);
            try
                q = obj.reduce();
                fprintf(" (%d free)", numel(q));
            catch
                fprintf(" (ties unresolved)");
            end
            fprintf("\n");
            for k = 1:numel(obj.Terms)
                fprintf("      %-12s %-16s [%s]\n", obj.Terms(k).Label, ...
                    obj.Terms(k).Comp.Name, ...
                    strjoin(compose("%.4g", obj.Terms(k).P0), " "));
            end
            fprintf("\n");
        end
    end

    methods (Access = private)
        function v = gather(obj, field)
            v = zeros(1, obj.nParams);
            i = 0;
            for k = 1:numel(obj.Terms)
                m = numel(obj.Terms(k).P0);
                v(i+(1:m)) = obj.Terms(k).(field);
                i = i + m;
            end
        end

        function label = uniqueLabel(obj, base)
            base = regexprep(char(base), '[^A-Za-z0-9_]', '');
            if isempty(base) || ~isletter(base(1)), base = ['c' base]; end
            existing = obj.labels;
            k = 1;
            label = string(sprintf("%s%d", base, k));
            while ismember(label, existing)
                k = k + 1;
                label = string(sprintf("%s%d", base, k));
            end
        end
    end

    methods (Static, Access = private)
        function t = overrideField(t, field, value, label, k)
            if isempty(value), return, end
            if numel(value) ~= k
                error("raman:fit:optionSize", ...
                    "Term '%s' takes %d values for %s, but %d were given.", ...
                    label, k, field, numel(value));
            end
            t.(field) = reshape(value, 1, []);
        end

        function p = expandVector(q, root, slot, rootVals)
            p = rootVals;
            s = slot(root);
            live = s > 0;
            p(live) = q(s(live));
        end
    end
end
