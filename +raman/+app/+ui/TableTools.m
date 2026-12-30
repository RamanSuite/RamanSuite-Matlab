classdef TableTools < handle
%TABLETOOLS  A toolbar over a table: its size, Find, Copy, Export, Pop out.
%
%   Every table in the application is still MATLAB's own uitable; editing,
%   tick boxes, selection and every callback are untouched. TableTools adds
%   the same strip above each one:
%
%       Peaks   12 rows          [ Find...      ]  Copy  Export...  ⤢
%
%   Find marks every matching cell, scrolls to the first, and Enter (or
%   pressing Find again) steps through them; Copy puts the table on the
%   clipboard with its header, ready for Excel or Origin; Export writes it
%   as CSV; ⤢ opens it large in a window of its own (read-only, with the
%   same tools). The rows are striped and the font is the interface's.
%
%       T = raman.app.ui.TableTools(tbl, Title="Peaks");
%       T.refresh();                    % after the table's Data changes
%       T.find("lorentzian1");          % what typing in Find does
%
%   It moves the table into a small grid of its own, at the table's place,
%   so the code that built the table does not change.
%
%   See also raman.app.ui.Card, raman.app.ui.Theme

    properties
        Table
        Grid
        Title (1,1) string = ""
        App = []
        Hits = zeros(0, 2)      % the cells Find marked
        Hit (1,1) double = 0    % the one scrolled to
    end

    properties (Access = private)
        CountLabel
        FindField
        FindStyle = []
    end

    methods
        function obj = TableTools(tbl, opts)
            arguments
                tbl matlab.ui.control.Table
                opts.Title (1,1) string = ""
                opts.App = []
                opts.Export (1,1) logical = true
                opts.Copy (1,1) logical = true
                opts.PopOut (1,1) logical = true
                opts.Buttons cell = {}      % {text, fcn, tooltip; ...}: the table's own actions
                % A card the table fills: then there is no bar of its own;
                % the count, the actions, Find, Copy and Export go in the
                % card's header, and the table runs edge to edge below it.
                opts.Card = []
            end
            th = raman.app.ui.Theme.colors();
            obj.Table = tbl; obj.Title = opts.Title; obj.App = opts.App;
            if ~isempty(opts.Card)
                obj.inCard(opts.Card, opts);
                return
            end
            parent = tbl.Parent;
            bg = th.Card;
            if isprop(parent, "BackgroundColor"), bg = parent.BackgroundColor; end
            g = uigridlayout(parent, [2 1], Padding=[0 0 0 0], RowSpacing=3, ...
                BackgroundColor=bg);
            g.RowHeight = {26, '1x'};
            if isa(parent, "matlab.ui.container.GridLayout")
                g.Layout = tbl.Layout;
            end
            obj.Grid = g;
            % One compact row: title and size on the left; the table's own
            % actions, Find, and the three common tools as square icons.
            %   [Title  7 rows        (+)(+)  (search)[Find   ]  (copy)(export)(max)]
            nb = size(opts.Buttons, 1);
            bar = uigridlayout(g, [1 9 + nb], Padding=[0 0 0 0], ColumnSpacing=4, ...
                BackgroundColor=bg);
            w = cell(1, nb);
            for k = 1:nb
                w{k} = 'fit';
                if size(opts.Buttons, 2) >= 4 && strlength(string(opts.Buttons{k, 4})) > 0, w{k} = 26; end
            end
            tw = 'fit'; if strlength(opts.Title) == 0, tw = 0; end
            bar.ColumnWidth = [{tw, 'fit', '1x'}, w, ...
                {6, 18, 120, ifw(opts.Copy), ifw(opts.Export), ifw(opts.PopOut)}];
            uilabel(bar, Text=opts.Title, FontWeight="bold", FontColor=th.Text);
            obj.CountLabel = uilabel(bar, Text="", FontColor=th.Muted, FontSize=11);
            uilabel(bar, Text="");
            for k = 1:nb
                b = opts.Buttons(k, :); fcn = b{2};
                tip = ""; if numel(b) >= 3, tip = string(b{3}); end
                ic = ""; if numel(b) >= 4, ic = string(b{4}); end
                txt = string(b{1});
                if strlength(ic) > 0
                    if strlength(tip) == 0, tip = txt; else, tip = txt + newline + tip; end
                    txt = "";
                end
                h = uibutton(bar, Text=txt, Tooltip=tip, FontSize=11, ...
                    ButtonPushedFcn=@(~,~) fcn());
                if strlength(ic) > 0, h.Icon = raman.app.ui.Theme.icon(ic, "tool"); end
            end
            uilabel(bar, Text="");
            uiimage(bar, ImageSource=raman.app.ui.Theme.icon("search", "tool"), ...
                ScaleMethod="fit");
            obj.FindField = uieditfield(bar, Placeholder="Find", FontSize=11, ...
                Tooltip="Marks every cell that contains this; Enter goes to the next", ...
                ValueChangingFcn=@(~, ev) obj.find(ev.Value), ...
                ValueChangedFcn=@(src, ~) obj.next(src.Value));
            obj.tool(bar, opts.Copy, "copy", "Copy the table, with its header", @() obj.copy());
            obj.tool(bar, opts.Export, "export", "Export the table as CSV...", @() obj.export());
            obj.tool(bar, opts.PopOut, "maximize", "Open the table large, in its own window", ...
                @() obj.popOut());
            tbl.Parent = g;
            tbl.Layout.Row = 2; tbl.Layout.Column = 1;
            setappdata(tbl, "TableTools", obj);
            try, tbl.RowStriping = "on"; catch, end
            obj.refresh();
            try
                addlistener(tbl, "Data", "PostSet", @(~,~) obj.refresh());
            catch
                % Data is not observable here: refresh() is called instead
            end
        end

        function refresh(obj)
            %REFRESH  The row count, and Find's marks for the new contents.
            if isempty(obj.Table) || ~isvalid(obj.Table), return, end
            n = size(obj.Table.Data, 1);
            P = @raman.app.ui.Theme.plural;
            obj.CountLabel.Text = sprintf("%d %s", n, P(n, "row", "rows"));
            if strlength(string(obj.FindField.Value)) > 0
                obj.find(obj.FindField.Value);
            end
        end

        function n = find(obj, q)
            %FIND  Mark the cells containing Q (any case); scroll to the first.
            t = obj.Table;
            obj.clearMarks();
            q = lower(strtrim(string(q)));
            obj.Hits = zeros(0, 2); obj.Hit = 0;
            if strlength(q) == 0
                obj.refresh0(); n = 0; return
            end
            S = obj.cellText();
            [r, c] = find(contains(lower(S), q));
            [~, o] = sortrows([r c]); r = r(o); c = c(o);
            obj.Hits = [r(:) c(:)];
            n = numel(r);
            if n > 0
                obj.FindStyle = uistyle(BackgroundColor=[1.00 0.93 0.60], FontWeight="bold");
                addStyle(t, obj.FindStyle, "cell", obj.Hits);
                obj.Hit = 1;
                try, scroll(t, "row", r(1)); catch, end
            end
            m = size(t.Data, 1);
            P = @raman.app.ui.Theme.plural;
            obj.CountLabel.Text = sprintf("%d %s  ·  %d %s", m, P(m, "row", "rows"), ...
                n, P(n, "match", "matches"));
        end

        function next(obj, q)
            %NEXT  The next match (Enter in Find).
            if nargin < 2, q = obj.FindField.Value; end
            if isempty(obj.Hits), obj.find(q); end
            if isempty(obj.Hits), return, end
            obj.Hit = mod(obj.Hit, size(obj.Hits, 1)) + 1;
            try, scroll(obj.Table, "row", obj.Hits(obj.Hit, 1)); catch, end
        end

        function txt = copy(obj)
            %COPY  The table as tab-separated text, header first, to the clipboard.
            S = obj.cellText();
            head = obj.headers(size(S, 2));
            L = [strjoin(head, char(9)); join(S, char(9), 2)];
            txt = strjoin(L, newline);
            clipboard("copy", txt);
            if ~isempty(obj.App) && ismethod(obj.App, "say")
                obj.App.say("Copied %d rows to the clipboard", size(S, 1));
            end
        end

        function export(obj, file)
            %EXPORT  The table as CSV.
            if nargin < 2
                nm = regexprep(lower(obj.Title), "[^a-z0-9]+", "_");
                if strlength(nm) == 0, nm = "table"; end
                [f, p] = uiputfile("*.csv", "Export the table", nm + ".csv");
                if isequal(f, 0), return, end
                file = fullfile(p, f);
            end
            S = obj.cellText();
            T = cell2table(cellstr(S), VariableNames=matlab.lang.makeUniqueStrings( ...
                matlab.lang.makeValidName(cellstr(obj.headers(size(S, 2))))));
            writetable(T, file);
            if ~isempty(obj.App) && ismethod(obj.App, "say")
                obj.App.say("Table written: %s", file);
            end
        end

        function f = popOut(obj)
            %POPOUT  The table, large and read-only, in a window of its own.
            t = obj.Table;
            name = obj.Title; if strlength(name) == 0, name = "Table"; end
            f = raman.app.ui.window(Name=name, Position=RamanApp.fitToScreen([1000 640]));
            raman.app.ui.Theme.claim(f);
            movegui(f, "center");
            if ~isempty(obj.App) && ismethod(obj.App, "own"), obj.App.own(f); end
            g = uigridlayout(f, [1 1], Padding=[10 10 10 10]);
            c = uitable(g, Data=t.Data, ColumnName=t.ColumnName, RowName=t.RowName, ...
                ColumnFormat=t.ColumnFormat);
            raman.app.ui.TableTools(c, Title=name, App=obj.App, PopOut=false);
        end
    end

    methods (Static)
        function T = of(tbl)
            %OF  The toolbar of a table, or [].
            T = [];
            if isappdata(tbl, "TableTools"), T = getappdata(tbl, "TableTools"); end
        end
    end

    methods (Access = private)
        function inCard(obj, card, opts)
            %INCARD  The tools in CARD's header; the table stays where it is.
            tbl = obj.Table;
            obj.CountLabel = card.addLabel("");
            for k = 1:size(opts.Buttons, 1)
                b = opts.Buttons(k, :); fcn = b{2};
                tip = ""; if numel(b) >= 3, tip = string(b{3}); end
                ic = ""; if numel(b) >= 4, ic = string(b{4}); end
                txt = string(b{1});
                if strlength(ic) > 0
                    if strlength(tip) > 0, tip = txt + newline + tip; else, tip = txt; end
                    txt = "";
                end
                card.addTool(txt, fcn, Icon=ic, Tooltip=tip);
            end
            obj.FindField = card.addFind(@(q) obj.find(q));
            if opts.Copy
                card.addTool("", @() obj.copy(), Icon="copy", Tooltip="Copy the table, with its header");
            end
            if opts.Export
                card.addTool("", @() obj.export(), Icon="export", Tooltip="Export the table as CSV...");
            end
            setappdata(tbl, "TableTools", obj);
            try, tbl.RowStriping = "on"; catch, end
            obj.refresh();
            try
                addlistener(tbl, "Data", "PostSet", @(~,~) obj.refresh());
            catch
            end
        end

        function tool(~, bar, on, icon, tip, fcn)
            %TOOL  A square icon button on the bar, or an empty slot.
            if ~on, uilabel(bar, Text=""); return, end
            uibutton(bar, Text="", Tooltip=tip, Icon=raman.app.ui.Theme.icon(icon, "tool"), ...
                ButtonPushedFcn=@(~,~) fcn());
        end

        function refresh0(obj)
            n = size(obj.Table.Data, 1);
            obj.CountLabel.Text = sprintf("%d %s", n, ...
                raman.app.ui.Theme.plural(n, "row", "rows"));
        end

        function clearMarks(obj)
            t = obj.Table;
            if isempty(obj.FindStyle), return, end
            try
                cfg = t.StyleConfigurations;
                for k = height(cfg):-1:1
                    if isequal(cfg.Style(k), obj.FindStyle), removeStyle(t, k); end
                end
            catch
            end
            obj.FindStyle = [];
        end

        function S = cellText(obj)
            %CELLTEXT  Every cell as text, whatever the Data's type.
            D = obj.Table.Data;
            if istable(D)
                S = strings(height(D), width(D));
                for j = 1:width(D)
                    v = D.(j);
                    S(:, j) = asText(v);
                end
            elseif iscell(D)
                S = strings(size(D));
                for k = 1:numel(D), S(k) = strjoin(asText(D{k}), " "); end
            elseif isempty(D)
                S = strings(0, 0);
            else
                S = string(D);
            end
            S(ismissing(S)) = "";
        end

        function h = headers(obj, n)
            c = obj.Table.ColumnName;
            if iscell(c) || isstring(c), h = string(c(:))'; else, h = strings(1, 0); end
            if isempty(h) && istable(obj.Table.Data)
                h = string(obj.Table.Data.Properties.VariableNames);
            end
            if numel(h) < n, h = [h, "Column" + (numel(h)+1:n)]; end
            h = h(1:n);
        end
    end
end

function w = ifw(on)
% A tool's column: a square button, or nothing.
if on, w = 26; else, w = 0; end
end

function s = asText(v)
% One column (or one cell) as text: numbers short, logicals as ✓.
if islogical(v)
    s = repmat("", size(v, 1), 1); s(v(:, 1)) = "✓";
elseif isnumeric(v)
    if size(v, 2) > 1
        s = strings(size(v, 1), 1);
        for i = 1:size(v, 1), s(i) = strjoin(compose("%.6g", v(i, :)), " "); end
    else
        s = compose("%.6g", v);
    end
elseif iscategorical(v) || isstring(v) || ischar(v) || iscellstr(v)
    s = string(v);
    if ischar(v), s = string(cellstr(v)); end
elseif iscell(v)
    s = strings(numel(v), 1);
    for i = 1:numel(v), s(i) = strjoin(asText(v{i}), " "); end
elseif isdatetime(v) || isduration(v)
    s = string(v);
else
    s = repmat(string(class(v)), size(v, 1), 1);
end
s = s(:);
if isempty(s), s = ""; end
end
