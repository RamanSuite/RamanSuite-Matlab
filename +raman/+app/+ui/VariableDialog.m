classdef VariableDialog < handle
%VARIABLEDIALOG  Say what a series was measured against, and its values.
%
%       raman.app.ui.VariableDialog(app, names, files, Var="Pressure", ...
%           OnDone=@(def, V) ...)
%
%   NAMES are the spectra (e.g. "11K"), FILES the file each came from. The
%   value of the variable for each spectrum is read from its file name by
%   saying what text sits next to the number: "GPa" in 12.5GPa, "T" in
%   2T, "x=" in x=0.15, with no regular expression to write. The result is
%   shown at once and every value can be typed over, so a name the rule
%   cannot read is fixed by hand. (The expression it builds is shown, and
%   can be edited, for anyone who wants one.)
%
%   ONDONE receives the definition (Var, Label, Unit) and a table with a
%   Name column and one column named Var.
%
%   See also raman.util.Variables

    properties
        App
        Fig
        Names (:,1) string
        Files (:,1) string
        OnDone
        C = struct()
    end

    methods
        function obj = VariableDialog(app, names, files, opts)
            arguments
                app
                names (:,1) string
                files (:,1) string
                opts.Var (1,1) string = ""
                opts.OnDone = []
            end
            obj.App = app; obj.Names = names; obj.Files = files;
            obj.OnDone = opts.OnDone;
            obj.build(opts.Var);
        end

        function build(obj, want)
            muted = [0.38 0.41 0.48];
            th = raman.app.ui.Theme.colors();
            f = obj.App.own(raman.app.ui.window(Name="What was varied", ...
                Position=RamanApp.fitToScreen([620 640]), WindowStyle="modal"));
            movegui(f, "center"); obj.Fig = f;
            g = uigridlayout(f, [4 1], RowSpacing=10, Padding=[14 12 14 12]);
            g.RowHeight = {'fit', 'fit', '1x', 34};

            % ---- the variable -------------------------------------------
            p = uipanel(g, Title="Variable", FontWeight="bold", BackgroundColor=[1 1 1]);
            m = uigridlayout(p, [2 4], RowSpacing=6, ColumnSpacing=8, BackgroundColor=[1 1 1]);
            m.RowHeight = {26, 26}; m.ColumnWidth = {70, '1x', 40, 110};
            K = raman.util.Variables.known();
            items = [arrayfun(@(d) d.Label + " (" + d.Unit + ")", K), "Your own..."];
            data = [string({K.Var}), "custom"];
            uilabel(m, Text="Measured");
            obj.C.var = uidropdown(m, Items=cellstr(items), ItemsData=cellstr(data), ...
                ValueChangedFcn=@(~,~) obj.onVar());
            obj.C.var.Layout.Column = [2 4];
            uilabel(m, Text="Name");
            obj.C.name = uieditfield(m, Value="", Placeholder="e.g. Strain", ...
                ValueChangedFcn=@(~,~) obj.preview());
            uilabel(m, Text="unit");
            obj.C.unit = uieditfield(m, Value="", Placeholder="e.g. %");

            % ---- reading it from the file names -------------------------
            p = uipanel(g, Title="Read it from the file names", FontWeight="bold", ...
                BackgroundColor=[1 1 1]);
            m = uigridlayout(p, [3 4], RowSpacing=6, ColumnSpacing=8, BackgroundColor=[1 1 1]);
            m.RowHeight = {26, 26, 'fit'}; m.ColumnWidth = {70, 150, 90, '1x'};
            uilabel(m, Text="Number");
            obj.C.where = uidropdown(m, Items={'comes before', 'comes after', ...
                'is not in the names'}, ItemsData={'before', 'after', 'none'}, ...
                ValueChangedFcn=@(~,~) obj.preview());
            uilabel(m, Text="the text");
            obj.C.text = uieditfield(m, Value="", Placeholder="GPa, T, K, x=, %", ...
                ValueChangedFcn=@(~,~) obj.preview(), ...
                ValueChangingFcn=@(~,ev) obj.preview(ev.Value));
            uilabel(m, Text="Pattern", FontColor=muted);
            obj.C.regex = uieditfield(m, Value="", FontName="Consolas", ...
                Tooltip="Built from the two boxes above. Edit it only if you " + ...
                        "know regular expressions; one (...) group = the number.", ...
                ValueChangedFcn=@(~,~) obj.preview(string.empty, true));
            obj.C.regex.Layout.Column = [2 4];
            obj.C.note = uilabel(m, Text="", FontColor=muted, WordWrap="on");
            obj.C.note.Layout.Column = [1 4];

            % ---- the values, editable -----------------------------------
            obj.C.table = uitable(g, ColumnEditable=[false false true], ...
                ColumnName={'Spectrum', 'File', 'Value'}, ...
                ColumnWidth={90, 'auto', 90});

            b = uigridlayout(g, [1 3], Padding=[0 0 0 0], ColumnSpacing=8);
            b.ColumnWidth = {'1x', 120, 120};
            uilabel(b, Text="Type over any value the names do not give.", FontColor=muted);
            uibutton(b, Text="Use these values", FontWeight="bold", ...
                BackgroundColor=th.Accent, FontColor=[1 1 1], ...
                ButtonPushedFcn=@(~,~) obj.done());
            uibutton(b, Text="Cancel", ButtonPushedFcn=@(~,~) delete(obj.Fig));

            if strlength(want) > 0 && ismember(want, data)
                obj.C.var.Value = char(want);
            elseif strlength(want) > 0
                obj.C.var.Value = 'custom'; obj.C.name.Value = want;
            end
            obj.onVar();
        end

        function onVar(obj)
            v = string(obj.C.var.Value);
            on = matlab.lang.OnOffSwitchState(v == "custom");
            obj.C.name.Enable = on; obj.C.unit.Enable = on;
            if v ~= "custom"
                d = raman.util.Variables.find(v);
                k = find(string({raman.util.Variables.known().Var}) == v, 1);
                K = raman.util.Variables.known();
                obj.C.name.Value = d.Label; obj.C.unit.Value = d.Unit;
                obj.C.text.Value = K(k).Suffix;
                obj.C.where.Value = 'before';
            end
            obj.preview();
        end

        function preview(obj, typing, fromRegex)
            %PREVIEW  Read every name with the current rule, show the values.
            arguments
                obj
                typing string = string.empty
                fromRegex (1,1) logical = false
            end
            txt = string(obj.C.text.Value);
            if ~isempty(typing), txt = typing; end
            where = string(obj.C.where.Value);
            if ~fromRegex
                if where == "none" || strlength(strtrim(txt)) == 0
                    obj.C.regex.Value = "";
                else
                    obj.C.regex.Value = raman.util.Variables.pattern(txt, where);
                end
            end
            p = string(obj.C.regex.Value);
            % The file name without its folder: a folder called 300K must
            % not give every spectrum in it the same temperature.
            [~, base] = fileparts(obj.Files);
            src = string(base);
            src(strlength(src) == 0) = obj.Names(strlength(src) == 0);
            v = nan(numel(obj.Names), 1);
            try
                v = raman.util.Variables.parse(src, p);
                % A name that was cut down to the value (11K) still says it.
                miss = isnan(v);
                v(miss) = raman.util.Variables.parse(obj.Names(miss), p);
                bad = "";
            catch ME
                bad = "That pattern is not valid: " + ME.message;
            end
            old = obj.C.table.Data;
            obj.C.table.Data = table(obj.Names, src, v, ...
                VariableNames=["Spectrum" "File" "Value"]);
            % Values typed by hand survive a change of rule where it finds none.
            if istable(old) && height(old) == numel(v)
                keep = isnan(v) & isfinite(old.Value);
                obj.C.table.Data.Value(keep) = old.Value(keep);
            end
            n = nnz(isfinite(obj.C.table.Data.Value));
            if strlength(bad) > 0
                obj.C.note.Text = bad; obj.C.note.FontColor = [0.75 0.25 0.15];
            else
                obj.C.note.Text = sprintf("%d of %d spectra have a value.", n, numel(v));
                obj.C.note.FontColor = [0.38 0.41 0.48];
            end
        end

        function done(obj)
            v = string(obj.C.var.Value);
            if v == "custom"
                lab = strtrim(string(obj.C.name.Value));
                if strlength(lab) == 0
                    uialert(obj.Fig, "Give the variable a name.", "No name"); return
                end
                var = string(matlab.lang.makeValidName(lab));
                def = struct('Var', var, 'Label', lab, 'Unit', string(obj.C.unit.Value));
            else
                def = raman.util.Variables.find(v);
                var = def.Var;
            end
            D = obj.C.table.Data;
            if ~any(isfinite(D.Value))
                uialert(obj.Fig, "No spectrum has a value yet. Say what text " + ...
                    "sits next to the number, or type the values in.", "No values");
                return
            end
            V = table(D.Spectrum, D.Value, VariableNames=["Name" var]);
            f = obj.OnDone;
            delete(obj.Fig);
            if ~isempty(f), f(def, V); end
        end
    end
end
