classdef Variables
%VARIABLES  The experiment variables a series can run in, one list.
%
%   A Raman series is measured against something: temperature, a magnetic or
%   electric field, pressure, doping, or a variable of your own. This class
%   is the one place that knows them: their names, how they are labelled on
%   an axis, their units, and how a value is found in a file name. Add a
%   variable to KNOWN and every picker in the suite offers it.
%
%       V = raman.util.Variables.known()          % the built-in list
%       raman.util.Variables.label("Field")       % "Magnetic field (T)"
%       p = raman.util.Variables.pattern("GPa")   % regex: the number before GPa
%       v = raman.util.Variables.parse(names, p)  % one value per name
%       T = raman.util.Variables.attach(T, V)     % join values onto a table
%
%   Values a user typed or parsed are kept as a table with a Name column
%   (the spectrum name, e.g. "11K") and one column per variable; ATTACH puts
%   them onto any table that has a Name column, so the Peaks and Physics
%   stages see the same numbers.
%
%   See also raman.io.MetaRules, raman.app.ui.VariableDialog

    methods (Static)
        function V = known()
            %KNOWN  The built-in variables: Var, Label, Unit, Suffix.
            %   Suffix is what follows the number in a typical file name.
            V = struct( ...
                'Var',    {"Temperature", "Field",          "EField",          "Pressure", "Doping"}, ...
                'Label',  {"Temperature", "Magnetic field", "Electric field",  "Pressure", "Doping"}, ...
                'Unit',   {"K",           "T",              "kV/cm",           "GPa",      "%"}, ...
                'Suffix', {"K",           "T",              "kV/cm",           "GPa",      "%"});
        end

        function s = label(var, custom)
            %LABEL  An axis label: "Magnetic field (T)", or the name as given.
            %   CUSTOM is the struct array of your own variables (Var, Label,
            %   Unit), searched after the built-in ones.
            arguments
                var (1,1) string
                custom struct = struct('Var', {}, 'Label', {}, 'Unit', {})
            end
            d = raman.util.Variables.find(var, custom);
            if isempty(d), s = var; return, end
            s = d.Label;
            if strlength(d.Unit) > 0, s = s + " (" + d.Unit + ")"; end
        end

        function d = find(var, custom)
            %FIND  The definition of VAR, built in or yours, or [].
            arguments
                var (1,1) string
                custom struct = struct('Var', {}, 'Label', {}, 'Unit', {})
            end
            d = [];
            for D = {raman.util.Variables.known(), custom}
                L = D{1};
                for k = 1:numel(L)
                    if string(L(k).Var) == var
                        d = struct('Var', string(L(k).Var), ...
                            'Label', string(L(k).Label), 'Unit', string(L(k).Unit));
                        return
                    end
                end
            end
        end

        function p = pattern(text, where)
            %PATTERN  A regular expression for "the number next to TEXT".
            %   WHERE is "before" (default: 12.5GPa, 300 K, 2_5T; the number
            %   comes before the text) or "after" (H=2.5, x0.15, after it).
            %   A decimal written with _ or p (2_5, 2p5) counts as 2.5.
            arguments
                text (1,1) string
                where (1,1) string = "before"
            end
            num = "(-?\d+(?:[._p]\d+)?)";
            t = regexptranslate("escape", strtrim(text));
            if where == "after"
                p = t + "\s*[=_\-]?\s*" + num;
            else
                % Not followed by a letter, so "5T" matches but "5Tb" does not.
                p = num + "\s*" + t + "(?![A-Za-z])";
            end
        end

        function v = parse(names, p)
            %PARSE  The number PATTERN captures in each name (NaN where none).
            names = string(names(:));
            v = nan(numel(names), 1);
            if strlength(p) == 0, return, end
            for k = 1:numel(names)
                % The last match: the file name, not a folder, decides.
                t = regexp(names(k), p, "tokens");
                if isempty(t), continue, end
                s = string(t{end}{1});
                s = replace(s, ["_" "p"], ["." "."]);
                v(k) = str2double(s);
            end
        end

        function T = attach(T, V)
            %ATTACH  Put the values in V onto T, matched by spectrum Name.
            %   Columns of V replace columns of T with the same name; a row
            %   of T with no match keeps what it had (NaN if it had nothing).
            if isempty(V) || isempty(T) || ~ismember("Name", string(T.Properties.VariableNames))
                return
            end
            [tf, loc] = ismember(string(T.Name), string(V.Name));
            for c = setdiff(string(V.Properties.VariableNames), "Name", "stable")
                col = V.(c);
                if ismember(c, string(T.Properties.VariableNames)) && isnumeric(T.(c))
                    out = double(T.(c));
                else
                    out = nan(height(T), 1);
                end
                out(tf) = col(loc(tf));
                T.(c) = out;
            end
        end
    end
end
