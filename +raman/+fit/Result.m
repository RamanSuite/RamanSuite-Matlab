classdef Result
%RESULT  The outcome of one fit: parameters, errors, goodness of fit, curves.
%
%   Returned by raman.fit.fitSpectrum. It carries enough to redraw and audit
%   the fit without the original data: the fitted model (with the solution
%   baked into its start values), the data actually fitted, the per-term
%   curves, the residual, and how the fit was run.
%
%       R = raman.fit.fitSpectrum(s, M, Range=[150 400]);
%       R                          % summary
%       R.paramTable               % value, standard error, 95% CI, bound flags
%       R.peakTable                % centre / height / FWHM / area per peak
%       R.plot                     % data, total fit, components, residual
%       y = R.eval(xNew)           % the fitted model anywhere
%
%   ERRORS.  Standard errors come from the covariance matrix
%   (J'J)^-1 * SSE/(n - nFree), with J the Jacobian of the *weighted* residual
%   at the solution and nFree the number of parameters the solver actually
%   varied, fixed and tied parameters do not count. A tied parameter is
%   reported with the error of the parameter it follows. A parameter that
%   finished on a bound has no meaningful error, so its error is returned as
%   NaN and AtBound is flagged: that flag is the single most useful thing in
%   the table, because a peak pinned to a bound is a model problem, not a fit.
%
%   See also raman.fit.fitSpectrum, raman.fit.Series, raman.fit.Model

    properties
        Model                   % raman.fit.Model, values = the solution
        Name    (1,1) string = ""
        Source  (1,1) string = ""
        Meta    struct = struct()

        x       (:,1) double = []   % abscissa actually fitted
        y       (:,1) double = []   % data actually fitted
        yFit    (:,1) double = []
        Terms   (:,:) double = []   % nPoints x nTerms
        Residual(:,1) double = []   % y - yFit
        Weights (:,1) double = []

        P       (1,:) double = []   % all parameters, packed order
        SE      (1,:) double = []   % standard errors (NaN where undefined)
        CI      (:,2) double = []   % confidence interval, one row per parameter
        AtBound (1,:) logical = logical.empty(1,0)
        Free    (1,:) logical = logical.empty(1,0)   % varied by the solver
        Cov     (:,:) double = []   % full parameter covariance matrix
        XName   (1,1) string = "x"
        YName   (1,1) string = "y"

        GOF     struct = struct()   % R2 adjR2 RMSE SSE chi2red AIC BIC nFree dof
        Range   (1,2) double = [-Inf Inf]
        Solver  (1,1) string = ""
        ExitFlag (1,1) double = NaN
        Message (1,1) string = ""
        Converged (1,1) logical = false
        Elapsed (1,1) double = NaN
        Confidence (1,1) double = 0.95
    end

    properties (Dependent, SetAccess = private)
        paramNames
        nPoints
    end

    methods
        function v = get.paramNames(obj)
            if isempty(obj.Model), v = string.empty(1,0);
            else, v = obj.Model.paramNames;
            end
        end

        function v = get.nPoints(obj), v = numel(obj.x); end

        function y = eval(obj, xNew)
            %EVAL  The fitted model on any abscissa.
            arguments, obj, xNew (:,1) double, end
            y = obj.Model.eval(obj.P, xNew);
        end

        function Yt = evalTerms(obj, xNew)
            %EVALTERMS  Each fitted term on any abscissa.
            arguments, obj, xNew (:,1) double, end
            Yt = obj.Model.evalTerms(obj.P, xNew);
        end

        function [e, grad] = propagate(obj, fcn, opts)
            %PROPAGATE  The error on any quantity computed from the parameters.
            %
            %   e = R.propagate(@(p) p(3)/p(1))
            %
            %   FCN takes the full parameter vector and returns a scalar. The
            %   error is sqrt(g' * C * g) with g the numerical gradient and C
            %   the parameter covariance, so correlations are included. That
            %   matters: a Voigt FWHM built from wG and wL, or an area built
            %   from an amplitude and a width, has an error that adding the
            %   individual errors in quadrature gets badly wrong, because those
            %   parameters trade off against each other in the fit.
            %
            %   Returns NaN when there is no covariance to work from, rather
            %   than a number with nothing behind it.
            arguments
                obj
                fcn (1,1) function_handle
                opts.Step (1,1) double = 1e-6
            end
            e = NaN; grad = [];
            if isempty(obj.Cov) || isempty(obj.P), return, end
            p = obj.P;
            n = numel(p);
            grad = zeros(n, 1);
            try
                f0 = fcn(p);
            catch
                return
            end
            if ~isscalar(f0) || ~isfinite(f0), return, end
            for i = 1:n
                if ~obj.Free(i), continue, end       % fixed: contributes nothing
                h = opts.Step * max(abs(p(i)), 1);
                up = p; dn = p;
                up(i) = p(i) + h; dn(i) = p(i) - h;
                try
                    grad(i) = (fcn(up) - fcn(dn)) / (2*h);
                catch
                    grad(i) = NaN;
                end
            end
            if any(~isfinite(grad)), return, end
            v = grad.' * obj.Cov * grad;
            if v >= 0, e = sqrt(v); end
        end

        function C = correlation(obj)
            %CORRELATION  Parameter correlation matrix, as a labelled table.
            %   Read this before believing a small error bar. Two parameters
            %   correlated at 0.99 are not two measurements; they are one.
            if isempty(obj.Cov), C = table(); return, end
            d = sqrt(diag(obj.Cov));
            d(d == 0) = NaN;
            M = obj.Cov ./ (d * d.');
            names = matlab.lang.makeValidName(obj.paramNames);
            C = array2table(M, VariableNames=cellstr(names), ...
                RowNames=cellstr(names));
        end

        function T = paramTable(obj)
            %PARAMTABLE  One row per parameter: value, error, CI, status.
            M = obj.Model.paramTable();
            n = height(M);
            if n == 0, T = M; return, end
            se = reshape(obj.SE, [], 1);
            lo = obj.CI(:,1); hi = obj.CI(:,2);
            status = strings(n,1);
            for k = 1:n
                if M.Fixed(k)
                    status(k) = "fixed";
                elseif strlength(M.Tie(k)) > 0
                    status(k) = "tied to " + M.Tie(k);
                elseif obj.AtBound(k)
                    status(k) = "AT BOUND";
                else
                    status(k) = "";
                end
            end
            T = table(M.Term, M.Component, M.Parameter, M.Value, se, lo, hi, ...
                status, M.Unit, ...
                VariableNames=["Term" "Component" "Parameter" "Value" "StdErr" ...
                               "CI_low" "CI_high" "Status" "Unit"]);
        end

        function T = peakTable(obj, opts)
            %PEAKTABLE  Physical descriptors of every peak term.
            %
            %   Centre, height, FWHM and integrated area are measured off the
            %   fitted curve of each peak term rather than read from its
            %   parameters, so they mean the same thing for a Lorentzian, a
            %   Voigt, a Fano and a component you wrote yourself, whose
            %   "A" may be an area, a height or neither.
            %
            %   Where a parameter does carry the centre directly (xc, w0, x0)
            %   its standard error is reported as Centre_err.
            arguments
                obj
                opts.Kinds (1,:) string = "peak"
                opts.Oversample (1,1) double = 8
            end
            M = obj.Model;
            keep = false(1, M.nTerms);
            for k = 1:M.nTerms
                keep(k) = ismember(M.Terms(k).Comp.Kind, opts.Kinds);
            end
            idx = find(keep);
            if isempty(idx)
                T = table(Size=[0 11], ...
                    VariableTypes=[repmat("string",1,2), repmat("double",1,9)], ...
                    VariableNames=["Term" "Component" "Centre" "Centre_err" ...
                                   "Height" "Height_err" "FWHM" "FWHM_err" ...
                                   "Area" "Area_err" "Fraction"]);
                return
            end

            xf = obj.fineGrid(opts.Oversample);
            Yt = M.evalTerms(obj.P, xf);
            total = max(sum(abs(Yt), 2));

            names = obj.paramNames;
            % Where each term's parameters sit in the packed vector. A term's
            % curve depends only on its own slice, so its descriptors only
            % have a gradient there.
            off = cumsum([0, arrayfun(@(t) numel(t.P0), M.Terms(:)')]);
            nrow = numel(idx);
            term = strings(nrow,1); compn = strings(nrow,1);
            ctr = nan(nrow,1); cerr = nan(nrow,1);
            hgt = nan(nrow,1); herr = nan(nrow,1);
            fw = nan(nrow,1); ferr = nan(nrow,1);
            ar = nan(nrow,1); aerr = nan(nrow,1);
            frac = nan(nrow,1);

            for j = 1:nrow
                k = idx(j);
                term(j)  = M.Terms(k).Label;
                compn(j) = M.Terms(k).Comp.Name;
                yk = Yt(:,k);
                [ctr(j), hgt(j), fw(j)] = raman.fit.Result.shapeStats(xf, yk);
                ar(j) = trapz(xf, yk);
                if total > 0, frac(j) = max(abs(yk)) / total; end

                % Errors on the measured descriptors, through the covariance.
                % Same central differences as propagate(), but one evaluation
                % of this term alone per parameter serves all four
                % descriptors, instead of the whole model per descriptor.
                e4 = obj.termErrors(M, k, off(k)+1:off(k+1), xf, ...
                    [ctr(j) hgt(j) fw(j) ar(j)]);
                cerr(j) = e4(1); herr(j) = e4(2); ferr(j) = e4(3); aerr(j) = e4(4);

                % Where a parameter *is* the centre, report it and its own
                % error rather than the value measured off the grid.
                for cand = ["xc" "w0" "x0" "centre" "center"]
                    hit = find(names == M.Terms(k).Label + "." + cand, 1);
                    if ~isempty(hit)
                        ctr(j)  = obj.P(hit);
                        cerr(j) = obj.SE(hit);
                        break
                    end
                end
            end
            T = table(term, compn, ctr, cerr, hgt, herr, fw, ferr, ar, aerr, frac, ...
                VariableNames=["Term" "Component" "Centre" "Centre_err" ...
                               "Height" "Height_err" "FWHM" "FWHM_err" ...
                               "Area" "Area_err" "Fraction"]);
            T = sortrows(T, "Centre");
        end

        function T = gofRow(obj)
            %GOFROW  Goodness of fit as a one-row table, for stacking a series.
            g = obj.GOF;
            T = table(obj.Name, g.R2, g.adjR2, g.RMSE, g.chi2red, g.AIC, g.BIC, ...
                g.nFree, g.dof, obj.Converged, obj.ExitFlag, obj.Elapsed, ...
                VariableNames=["Name" "R2" "adjR2" "RMSE" "chi2red" "AIC" "BIC" ...
                               "nFree" "dof" "Converged" "ExitFlag" "Seconds"]);
        end

        function ax = plot(obj, opts)
            %PLOT  Data, total fit, components and the residual beneath.
            arguments
                obj
                opts.Axes = []
                opts.ResidualAxes = []
                opts.Components (1,1) logical = true
                opts.OnBackground (1,1) logical = true
                opts.Oversample (1,1) double = 4
                opts.Title (1,1) string = "<auto>"
            end
            ax = opts.Axes;
            rax = opts.ResidualAxes;
            if isempty(ax)
                f = figure(Color="w");
                raman.app.ui.Theme.claim(f, "light");
                if isempty(rax)
                    tl = tiledlayout(f, 4, 1, TileSpacing="tight", Padding="compact");
                    ax  = nexttile(tl, 1, [3 1]);
                    rax = nexttile(tl, 4);
                else
                    ax = axes(f); %#ok<LAXES>
                end
            end
            cla(ax);
            xf = obj.fineGrid(opts.Oversample);
            Yt = obj.Model.evalTerms(obj.P, xf);
            total = sum(Yt, 2);
            if opts.OnBackground, Yt = obj.Model.displayTerms(Yt, xf); end

            hold(ax, "on")
            plot(ax, obj.x, obj.y, "o", MarkerSize=3, ...
                MarkerEdgeColor=[0.45 0.45 0.5], LineWidth=0.5);
            if opts.Components && size(Yt,2) > 1
                cmap = lines(size(Yt,2));
                for k = 1:size(Yt,2)
                    plot(ax, xf, Yt(:,k), LineWidth=1.0, LineStyle="--", ...
                        Color=cmap(k,:));
                end
            end
            plot(ax, xf, total, LineWidth=1.8, Color=[0.85 0.15 0.15]);
            hold(ax, "off")
            box(ax, "on"); grid(ax, "on")
            % Units with their exponent raised whole: cm^{-1}, not cm^-1
            % (which raises only the minus sign).
            tex = @(s) replace(string(s), "^-1", "^{-1}");
            ylabel(ax, tex(obj.YName));
            ttl = opts.Title;
            if ttl == "<auto>"
                ttl = sprintf("%s   R² = %.5f   RMSE = %.4g", ...
                    obj.Name, obj.GOF.R2, obj.GOF.RMSE);
            end
            title(ax, ttl, Interpreter="none");

            if ~isempty(rax) && isgraphics(rax)
                cla(rax);
                hold(rax, "on")
                plot(rax, obj.x, obj.Residual, LineWidth=0.9, Color=[0.2 0.4 0.7]);
                yline(rax, 0, Color=[0.6 0.6 0.6]);
                hold(rax, "off")
                box(rax, "on"); grid(rax, "on")
                ylabel(rax, "Residual");
                xlabel(rax, tex(obj.XName));
                linkaxes([ax rax], "x");
            else
                xlabel(ax, obj.XName);
            end
        end

        function disp(obj)
            if isempty(obj.Model)
                fprintf("  raman.fit.Result (empty)\n\n"); return
            end
            fprintf("  raman.fit.Result");
            if strlength(obj.Name) > 0, fprintf(" '%s'", obj.Name); end
            fprintf("\n");
            fprintf("    %s, %d terms, %d free parameters, %d points [%.5g %.5g]\n", ...
                obj.Solver, obj.Model.nTerms, obj.GOF.nFree, obj.nPoints, ...
                obj.Range(1), obj.Range(2));
            fprintf("    R2 = %.6f   adjR2 = %.6f   RMSE = %.5g   chi2red = %.5g\n", ...
                obj.GOF.R2, obj.GOF.adjR2, obj.GOF.RMSE, obj.GOF.chi2red);
            if ~obj.Converged
                fprintf("    NOT CONVERGED (exitflag %d): %s\n", ...
                    obj.ExitFlag, obj.Message);
            end
            nb = nnz(obj.AtBound);
            if nb > 0
                names = obj.paramNames;
                fprintf("    %d parameter(s) at a bound: %s\n", nb, ...
                    strjoin(names(obj.AtBound), ", "));
            end
            fprintf("\n");
        end
    end

    methods (Access = private)
        function e = termErrors(obj, M, k, cols, xf, f0)
            %TERMERRORS  Errors on [centre height fwhm area] of term K.
            %   Equivalent to propagate() on each descriptor: the gradient
            %   outside the term's own parameters COLS is zero, so only those
            %   are perturbed, and only this term is evaluated.
            e = nan(1,4);
            if isempty(obj.Cov) || isempty(obj.P) || isempty(cols), return, end
            p = obj.P;
            free = obj.Free;
            if numel(free) ~= numel(p), free = true(1, numel(p)); end
            comp = M.Terms(k).Comp;
            pk = p(cols);
            G = zeros(numel(cols), 4);
            for ii = 1:numel(cols)
                if ~free(cols(ii)), continue, end
                h = 1e-6 * max(abs(pk(ii)), 1);
                up = pk; dn = pk;
                up(ii) = pk(ii) + h; dn(ii) = pk(ii) - h;
                try
                    G(ii,:) = (raman.fit.Result.allStats(xf, comp.eval(up, xf)) - ...
                               raman.fit.Result.allStats(xf, comp.eval(dn, xf))) / (2*h);
                catch
                    G(ii,:) = NaN;
                end
            end
            C = obj.Cov(cols, cols);
            for s = 1:4
                g = G(:,s);
                if ~isfinite(f0(s)) || any(~isfinite(g)), continue, end
                v = g.' * C * g;
                if v >= 0, e(s) = sqrt(v); end
            end
        end

        function xf = fineGrid(obj, factor)
            if numel(obj.x) < 2, xf = obj.x; return, end
            n = max(numel(obj.x) * max(1, round(factor)), 200);
            xf = linspace(min(obj.x), max(obj.x), n)';
        end
    end

    methods (Static, Access = private)
        function v = allStats(x, y)
            %ALLSTATS  [centre height fwhm area] of one curve.
            y = y(:);
            [c, h, f] = raman.fit.Result.shapeStats(x, y);
            v = [c h f trapz(x, y)];
        end

        function [ctr, hgt, fw] = shapeStats(x, y)
            %SHAPESTATS  Centre, height and FWHM measured off a curve.
            %   Works for any lineshape, including asymmetric and negative ones.
            [~, k] = max(abs(y));
            hgt = y(k);
            ctr = x(k);
            % Parabolic refinement of the extremum, so the centre is not
            % quantised to the evaluation grid.
            if k > 1 && k < numel(x)
                d1 = y(k-1); d2 = y(k); d3 = y(k+1);
                den = d1 - 2*d2 + d3;
                if den ~= 0
                    shift = 0.5 * (d1 - d3) / den;
                    if abs(shift) <= 1
                        ctr = x(k) + shift * (x(k+1) - x(k-1)) / 2;
                    end
                end
            end
            half = hgt / 2;
            fw = NaN;
            if hgt >= 0, above = y >= half; else, above = y <= half; end
            if ~above(k), return, end
            iL = find(~above(1:k), 1, "last");
            if isempty(iL), iL = 1; else, iL = iL + 1; end
            iR = find(~above(k:end), 1, "first");
            if isempty(iR), iR = numel(y); else, iR = k + iR - 2; end
            if iL == 1 || iR == numel(y), return, end   % clipped: not a real width
            xl = raman.fit.Result.crossing(x(iL-1), y(iL-1), x(iL), y(iL), half);
            xr = raman.fit.Result.crossing(x(iR), y(iR), x(iR+1), y(iR+1), half);
            fw = xr - xl;
        end

        function xc = crossing(x1, y1, x2, y2, level)
            if y2 == y1, xc = x1; else, xc = x1 + (level - y1) * (x2 - x1) / (y2 - y1); end
        end
    end
end
