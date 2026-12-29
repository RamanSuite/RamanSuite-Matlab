classdef Formula
%FORMULA  A component's formula, written as LaTeX for a label to show.
%
%   s = raman.app.ui.Formula.of(comp)          % "$B(x) = c_0 + A\,x^{n}$"
%   s = raman.app.ui.Formula.ofExpression("A*exp(-x/tau) + c0", ["A" "tau" "c0"])
%
%   Read off the component's own function, with its parameter names, and
%   written out by the Symbolic Math Toolbox when it is installed; without
%   it, the expression is shown as typed. "" when nothing can be made of it.
%
%   See also raman.app.ui.BackgroundWindow, raman.model.Component

    methods (Static)
        function s = of(comp, lhs)
            if nargin < 2, lhs = "f(x)"; end
            s = "";
            try
                body = string(func2str(comp.Fcn));
                body = regexprep(body, "^@\(\s*\w+\s*,\s*\w+\s*\)\s*", "");
                names = comp.paramNames;
                for i = numel(names):-1:1          % p(10) before p(1)
                    body = regexprep(body, "p\(" + i + "\)", names(i));
                end
                s = raman.app.ui.Formula.ofExpression(body, names, lhs);
            catch
            end
        end

        function s = ofExpression(expr, names, lhs)
            %OFEXPRESSION  An expression in x and the parameters NAMES.
            if nargin < 3, lhs = "f(x)"; end
            expr = string(expr);
            s = "";
            if strlength(strtrim(expr)) == 0, return, end
            % What the fit guards with, not what the formula says.
            e = regexprep(expr, "max\(\s*eps\s*,\s*([^()]+?)\s*\)", "$1");
            e = regexprep(e, "\.\*", "*"); e = regexprep(e, "\./", "/");
            e = regexprep(e, "\.\^", "^");
            e = regexprep(e, "ones\(size\(x\)\)", "1");
            key = char(e + "|" + lhs);
            persistent cache
            if isempty(cache), cache = containers.Map(); end
            if isKey(cache, key), s = cache(key); return, end
            t = "";
            try
                if ~isempty(ver("symbolic"))
                    t = string(latex(str2sym(e)));
                end
            catch
                t = "";
            end
            if strlength(t) == 0
                t = replace(e, "*", " \cdot ");
            end
            % Subscripts for names like x0, c1, w2 ("x0" -> x_0) that the
            % toolbox writes as plain letters and digits.
            t = regexprep(t, "\\mathrm\{([A-Za-z])(\d+)\}", "$1_{$2}");
            s = "$" + lhs + " = " + t + "$";
            cache(key) = s;
        end
    end
end
