classdef HtmlTable < handle
%HTMLTABLE  A table drawn in HTML: a toolbar, a styled grid, the uitable API.
%
%   MATLAB's uitable cannot be styled much (its header not at all). This is
%   the application's own table, in one uihtml component:
%
%     Rules  20 rows                 (search)[ find / filter ]  (copy)(export)(max)
%     +----+-------------+-------------+----------+-------------------------+
%     | ON | MEASURES    | VARIABLE    | READ FROM| PATTERN                 |  sticky
%     +----+-------------+-------------+----------+-------------------------+
%     | ●  | Temperature | Temperature | name     | (\d+)\s*K               |  hover,
%     | ○  | Grating     | Grating     | name     | _(\d{3,4})              |  selection
%
%   It speaks uitable's language, so code that used a uitable keeps working:
%   Data (table or cell), ColumnName, ColumnEditable, ColumnFormat (a cell
%   of choices makes that column a drop-down), ColumnWidth (px, 'auto' or
%   'Nx'), Selection, SelectionType="row", Multiselect, CellEditCallback and
%   SelectionChangedFcn (called with this object and an event carrying
%   Indices, PreviousData, NewData / Selection), Tooltip, Layout, Visible,
%   Parent. scroll(T, "row", k) scrolls to a row.
%
%   Ticks are toggles; a double-click edits an editable cell; a click on a
%   header sorts the view (the data stay in their order, and every index the
%   callbacks see is the data's). Typing in the toolbar's box filters the
%   rows shown; Copy puts the table on the clipboard with its header; Export
%   writes CSV; the last button opens it large in a window of its own.
%
%       T = raman.app.ui.HtmlTable(parent, Title="Rules", Data=D, ...
%               ColumnEditable=[true false true], Mono=5, ...
%               CellEditCallback=@(src, ev) ...);
%       T.edit(r, c, value)     % what an edit does, for tests
%       T.select(r)             % what a click does
%
%   See also raman.app.ui.TableTools, raman.app.ui.Card, raman.app.ui.Theme

    properties
        Html                        % the uihtml component
        Title (1,1) string = ""
        App = []
        ColumnName = {}
        ColumnEditable = false
        ColumnFormat = {}
        ColumnWidth = 'auto'
        Mono double = []            % columns in a fixed-width font
        SelectionType (1,1) string = "row"
        Multiselect (1,1) logical = false
        CellEditCallback = []
        SelectionChangedFcn = []
        Tools struct = struct('key', {}, 'label', {}, 'icon', {}, 'fcn', {}, 'primary', {})
        ShowToolbar (1,1) logical = true
        Export (1,1) logical = true
        PopOut (1,1) logical = true
        Empty (1,1) string = "Nothing here yet"
        % A card (raman.app.ui.Card) whose height follows the rows: it is
        % made as tall as the table needs (MinRows to MaxRows of them,
        % scrolling beyond) and the cards beside it take the rest.
        FitCard = []
        MinRows (1,1) double = 3
        MaxRows (1,1) double = 12
        CardExtra (1,1) double = 14     % the card's padding around the table
        FitHook = []                    % raman.app.ui.TableFit: called after each draw
        HostCard = []                   % the card whose header carries the tools
        Query (1,1) string = ""         % the header's Find
    end

    properties (Access = private)
        CountLabel = []
        ToolAnchor = []
    end

    properties (Constant)
        ROWPX = 29          % one row, as drawn
        HEADPX = 30         % the header row
        BARPX = 32          % the toolbar, with its gap
    end

    properties (Dependent)
        Data
        Selection
        Layout
        Visible
        Parent
        Tooltip
    end

    properties (Access = private)
        D = table()
        Sel double = []
        Tip (1,1) string = ""
        Ready (1,1) logical = false
    end

    methods
        function obj = HtmlTable(parent, opts)
            arguments
                parent
                opts.Title (1,1) string = ""
                opts.App = []
                opts.Data = table()
                opts.ColumnName = {}
                opts.ColumnEditable = false
                opts.ColumnFormat = {}
                opts.ColumnWidth = 'auto'
                opts.Mono double = []
                opts.Multiselect (1,1) logical = false
                opts.CellEditCallback = []
                opts.SelectionChangedFcn = []
                opts.Tooltip (1,1) string = ""
                opts.Toolbar (1,1) logical = true
                opts.Export (1,1) logical = true
                opts.PopOut (1,1) logical = true
                opts.Empty (1,1) string = "Nothing here yet"
                opts.FitCard = []
                opts.MinRows (1,1) double = 3
                opts.MaxRows (1,1) double = 12
                % A card the table fills: the count, Find, Copy, Export and
                % the table's own tools go in the card's header; the table
                % runs edge to edge, without a frame or a bar of its own.
                opts.Card = []
            end
            obj.FitCard = opts.FitCard; obj.MinRows = opts.MinRows; obj.MaxRows = opts.MaxRows;
            obj.Title = opts.Title; obj.App = opts.App;
            obj.ColumnName = opts.ColumnName; obj.ColumnEditable = opts.ColumnEditable;
            obj.ColumnFormat = opts.ColumnFormat; obj.ColumnWidth = opts.ColumnWidth;
            obj.Mono = opts.Mono; obj.Multiselect = opts.Multiselect;
            obj.CellEditCallback = opts.CellEditCallback;
            obj.SelectionChangedFcn = opts.SelectionChangedFcn;
            obj.Tip = opts.Tooltip; obj.ShowToolbar = opts.Toolbar;
            obj.Export = opts.Export; obj.PopOut = opts.PopOut; obj.Empty = opts.Empty;
            obj.Html = uihtml(parent, HTMLSource=obj.page(), ...
                HTMLEventReceivedFcn=@(~, ev) obj.onEvent(ev.HTMLEventName, ev.HTMLEventData));
            setappdata(obj.Html, "HtmlTable", obj);
            % As tall as its data, wherever that can be done (TableFit).
            if isempty(obj.FitCard)
                setappdata(obj.Html, "TableFit", struct('min', obj.MinRows, 'max', obj.MaxRows));
                obj.FitHook = @() raman.app.ui.TableFit.fit(obj);
            end
            obj.D = opts.Data;
            if ~isempty(opts.Card)
                obj.HostCard = opts.Card;
                obj.ShowToolbar = false;
                c = opts.Card;
                obj.CountLabel = c.addLabel("");
                obj.ToolAnchor = c;
                c.addFind(@(q) obj.setQuery(q));
                c.addTool("", @() obj.copy(), Icon="copy", Tooltip="Copy the table, with its header");
                if obj.Export
                    c.addTool("", @() obj.export(), Icon="export", Tooltip="Export the table as CSV...");
                end
                if obj.PopOut
                    c.addTool("", @() obj.popOut(), Icon="maximize", ...
                        Tooltip="Open the table large, in its own window");
                end
            end
            obj.Ready = true;
            obj.render();
        end

        function setQuery(obj, q)
            %SETQUERY  Keep only the rows containing Q (the header's Find).
            obj.Query = lower(strtrim(string(q)));
            obj.render();
        end

        % ---- the uitable-like properties --------------------------------
        function v = get.Data(obj), v = obj.D; end
        function set.Data(obj, v)
            obj.D = v;
            n = size(v, 1);
            obj.Sel = obj.Sel(obj.Sel <= n); %#ok<MCSUP>
            obj.render();
        end
        function v = get.Selection(obj), v = obj.Sel; end
        function set.Selection(obj, v)
            obj.Sel = reshape(double(v), 1, []);
            obj.render();
        end
        function v = get.Layout(obj), v = obj.Html.Layout; end
        function set.Layout(obj, v), obj.Html.Layout = v; end
        function v = get.Visible(obj), v = obj.Html.Visible; end
        function set.Visible(obj, v), obj.Html.Visible = v; end
        function v = get.Parent(obj), v = obj.Html.Parent; end
        function set.Parent(obj, v), obj.Html.Parent = v; end
        function v = get.Tooltip(obj), v = obj.Tip; end
        function set.Tooltip(obj, v), obj.Tip = string(v); obj.render(); end
        function set.ColumnName(obj, v), obj.ColumnName = v; obj.render(); end
        function set.ColumnEditable(obj, v), obj.ColumnEditable = v; obj.render(); end
        function set.ColumnFormat(obj, v), obj.ColumnFormat = v; obj.render(); end
        function set.ColumnWidth(obj, v), obj.ColumnWidth = v; obj.render(); end
        function set.Title(obj, v), obj.Title = string(v); obj.render(); end

        function px = preferredHeight(obj)
            %PREFERREDHEIGHT  How tall the table wants to be, toolbar and
            %   header included: its rows, between MinRows and MaxRows.
            n = size(obj.D, 1);
            n = min(max(n, obj.MinRows), obj.MaxRows);
            px = obj.ShowToolbar * obj.BARPX + obj.HEADPX + n * obj.ROWPX + 4;
        end

        function scroll(obj, ~, k)
            %SCROLL  Bring row K into view.
            if isempty(obj.Html) || ~isvalid(obj.Html), return, end
            obj.Html.Data = setfield(obj.Html.Data, 'scrollTo', double(k)); %#ok<SFLD>
        end

        function addTool(obj, key, label, icon, fcn, primary)
            %ADDTOOL  A button of the table's own on its toolbar.
            if nargin < 6, primary = false; end
            if ~isempty(obj.HostCard)
                tip = string(label); if strlength(tip) == 0, tip = string(key); end
                obj.HostCard.addTool(string(label), fcn, Icon=string(icon), ...
                    Tooltip=upper(extractBefore(tip, 2)) + extractAfter(tip, 1), Primary=primary);
                return
            end
            obj.Tools(end+1) = struct('key', string(key), 'label', string(label), ...
                'icon', string(icon), 'fcn', fcn, 'primary', logical(primary));
            obj.render();
        end

        function edit(obj, r, c, value)
            %EDIT  Set cell (R, C) as an edit in the table does, callback and all.
            obj.onEvent("edit", struct('r', r, 'c', c, 'v', value));
        end

        function select(obj, rows)
            %SELECT  Select rows as a click does, callback and all.
            obj.onEvent("select", struct('rows', rows));
        end

        function txt = copy(obj)
            %COPY  The table, header first, tab-separated, to the clipboard.
            [S, head] = obj.textCells();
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
            [S, head] = obj.textCells();
            T = cell2table(cellstr(S), VariableNames=matlab.lang.makeUniqueStrings( ...
                matlab.lang.makeValidName(cellstr(head))));
            writetable(T, file);
        end

        function f = popOut(obj)
            %POPOUT  The table large, read-only, in a window of its own.
            name = obj.Title; if strlength(name) == 0, name = "Table"; end
            f = raman.app.ui.window(Name=name, Position=RamanApp.fitToScreen([1000 640]));
            raman.app.ui.Theme.claim(f);
            movegui(f, "center");
            if ~isempty(obj.App) && ismethod(obj.App, "own"), obj.App.own(f); end
            g = uigridlayout(f, [1 1], Padding=[8 8 8 8]);
            raman.app.ui.HtmlTable(g, Title=name, App=obj.App, Data=obj.D, ...
                ColumnName=obj.ColumnName, ColumnWidth=obj.ColumnWidth, Mono=obj.Mono, ...
                PopOut=false);
        end

        function delete(obj)
            if ~isempty(obj.Html) && isvalid(obj.Html), delete(obj.Html); end
        end
    end

    methods (Static)
        function T = of(h)
            %OF  The HtmlTable a uihtml component draws, or [].
            T = [];
            if isappdata(h, "HtmlTable"), T = getappdata(h, "HtmlTable"); end
        end
    end

    methods (Access = private)
        function render(obj)
            if ~obj.Ready || isempty(obj.Html) || ~isvalid(obj.Html), return, end
            if ~isempty(obj.FitCard) && isvalid(obj.FitCard)
                % The card around the table takes the table's height.
                obj.FitCard.fitHeight(obj.preferredHeight() + 35 + obj.CardExtra);
            elseif ~isempty(obj.FitHook)
                obj.FitHook();
            end
            [S, head, kind] = obj.textCells();
            n = size(S, 1); m = size(S, 2);
            ed = obj.editable(m);
            fmt = obj.formats(m);
            w = obj.widths(m);
            cols = cell(1, m);
            for j = 1:m
                cols{j} = struct('name', char(head(j)), 'kind', char(kind(j)), ...
                    'edit', ed(j), 'choices', {cellstr(fmt{j})}, 'w', char(w(j)), ...
                    'mono', any(obj.Mono == j));
            end
            rows = cell(1, n);
            for i = 1:n, rows{i} = cellstr(S(i, :)); end
            tools = cell(1, numel(obj.Tools));
            for k = 1:numel(obj.Tools)
                t = obj.Tools(k);
                tools{k} = struct('key', char(t.key), 'label', char(t.label), ...
                    'svg', char(svgIcon(t.icon)), 'primary', t.primary);
            end
            if ~isempty(obj.CountLabel) && isvalid(obj.CountLabel)
                P = @raman.app.ui.Theme.plural;
                t = sprintf("%d %s", n, P(n, "row", "rows"));
                if strlength(obj.Query) > 0
                    hits = nnz(any(contains(lower(S), obj.Query), 2));
                    t = sprintf("%d of %d", hits, n);
                end
                obj.CountLabel.Text = t;
            end
            obj.Html.Data = struct('title', char(obj.Title), 'cols', {cols}, ...
                'query', char(obj.Query), 'card', ~isempty(obj.HostCard), ...
                'rows', {rows}, 'sel', {num2cell(obj.Sel)}, 'tip', char(obj.Tip), ...
                'toolbar', obj.ShowToolbar, 'export', obj.Export, 'popout', obj.PopOut, ...
                'tools', {tools}, 'empty', char(obj.Empty), 'multi', obj.Multiselect, ...
                'scrollTo', 0, 'icons', struct('search', char(svgIcon("search")), ...
                    'copy', char(svgIcon("copy")), 'export', char(svgIcon("export")), ...
                    'max', char(svgIcon("maximize"))));
        end

        function onEvent(obj, name, d)
            switch string(name)
                case "select"
                    prev = obj.Sel;
                    r = double(d.rows); if iscell(r), r = cell2mat(r); end
                    obj.Sel = reshape(r, 1, []);
                    if ~isempty(obj.SelectionChangedFcn)
                        ev = struct('Selection', obj.Sel(:), 'PreviousSelection', prev(:), ...
                            'Source', obj, 'EventName', "SelectionChanged");
                        obj.SelectionChangedFcn(obj, ev);
                    end
                case "edit"
                    obj.applyEdit(double(d.r), double(d.c), d.v);
                case "copy",   obj.copy();
                case "export", obj.export();
                case "popout", obj.popOut();
                case "tool"
                    k = find([obj.Tools.key] == string(d), 1);
                    if ~isempty(k), f = obj.Tools(k).fcn; f(); end
            end
        end

        function applyEdit(obj, r, c, v)
            D = obj.D;
            if istable(D), old = D{r, c}; else, old = D{r, c}; end
            if iscell(old) && isscalar(old), old = old{1}; end
            new = v;
            if islogical(old)
                new = logical(v);
            elseif isnumeric(old)
                new = str2double(string(v));
                if isnan(new) && ~(isstring(v) && lower(v) == "nan")
                    obj.render(); return        % refused: not a number
                end
            elseif isstring(old)
                new = string(v);
            elseif ischar(old)
                new = char(v);
            elseif iscategorical(old)
                new = categorical(string(v));
            end
            if istable(D)
                if iscell(D.(c)), D.(c){r} = new; else, D{r, c} = new; end
            else
                D{r, c} = new;
            end
            obj.D = D;
            obj.render();
            if ~isempty(obj.CellEditCallback)
                ev = struct('Indices', [r c], 'PreviousData', old, 'NewData', new, ...
                    'EditData', v, 'Error', '', 'Source', obj, 'EventName', "CellEdit");
                obj.CellEditCallback(obj, ev);
            end
        end

        function [S, head, kind] = textCells(obj)
            D = obj.D;
            if istable(D)
                m = width(D); n = height(D);
                S = strings(n, m); kind = strings(1, m);
                for j = 1:m
                    [S(:, j), kind(j)] = colText(D.(j));
                end
                vn = string(D.Properties.VariableNames);
            elseif iscell(D)
                [n, m] = size(D);
                S = strings(n, m); kind = repmat("text", 1, m);
                for j = 1:m
                    col = D(:, j);
                    if ~isempty(col) && all(cellfun(@(x) islogical(x) && isscalar(x), col))
                        kind(j) = "logical";
                        S(:, j) = string(cellfun(@(x) double(x), col));
                    elseif ~isempty(col) && all(cellfun(@(x) isnumeric(x) && isscalar(x), col))
                        kind(j) = "number";
                        S(:, j) = string(cellfun(@numText, col, UniformOutput=false));
                    else
                        S(:, j) = string(cellfun(@anyText, col, UniformOutput=false));
                    end
                end
                vn = "Column " + string(1:m);
            else
                S = strings(0, 0); kind = strings(1, 0); vn = strings(1, 0); m = 0;
            end
            S(ismissing(S)) = "";
            head = string(obj.ColumnName);
            if isempty(head) || numel(head) < m
                head = [reshape(head, 1, []), vn(numel(head)+1:m)];
            end
            head = reshape(head(1:m), 1, []);
        end

        function e = editable(obj, m)
            e = logical(obj.ColumnEditable);
            if isscalar(e), e = repmat(e, 1, m); end
            if numel(e) < m, e(end+1:m) = false; end
            e = e(1:m);
        end

        function f = formats(obj, m)
            f = repmat({{}}, 1, m);
            F = obj.ColumnFormat;
            if ~iscell(F), return, end
            for j = 1:min(m, numel(F))
                if iscell(F{j}), f{j} = F{j}; end
            end
        end

        function w = widths(obj, m)
            w = repmat("auto", 1, m);
            W = obj.ColumnWidth;
            if ~iscell(W), return, end
            for j = 1:min(m, numel(W))
                v = W{j};
                if isnumeric(v), w(j) = v + "px";
                elseif endsWith(string(v), "x"), w(j) = string(v);
                end
            end
        end

        function html = page(~)
            th = raman.app.ui.Theme.colors();
            hex = @(rgb) sprintf("#%02X%02X%02X", round(255 * rgb));
            font = char(raman.app.ui.Theme.font());
            css = sprintf([ ...
                '*{box-sizing:border-box}' ...
                'html,body{margin:0;height:100%%;background:#fff;color:%s;' ...
                'font-family:"%s",Segoe UI,Arial,sans-serif;font-size:12.5px}' ...
                'body{display:flex;flex-direction:column}' ...
                '#bar{display:flex;align-items:center;gap:6px;padding:0 0 6px}' ...
                '#bar .t{font-weight:700;font-size:12.5px}' ...
                '#bar .n{color:%s;font-size:11.5px;margin-left:4px;white-space:nowrap;flex:none}' ...
                '#bar .t{white-space:nowrap;flex:none}' ...
                '#bar .sp{flex:1}' ...
                '.srch{display:flex;align-items:center;gap:5px;border:1px solid %s;border-radius:7px;' ...
                'padding:0 8px;height:26px;width:170px;background:#fff}' ...
                '.srch:focus-within{border-color:%s;box-shadow:0 0 0 3px rgba(38,107,204,.14)}' ...
                '.srch svg{width:14px;height:14px;color:%s;flex:none}' ...
                '.srch input{border:none;outline:none;font:inherit;width:100%%;background:transparent}' ...
                '.ib{width:26px;height:26px;border:1px solid %s;border-radius:7px;background:#fff;' ...
                'display:flex;align-items:center;justify-content:center;cursor:pointer;color:%s;padding:0}' ...
                '.ib:hover{border-color:%s;color:%s}.ib svg{width:15px;height:15px}' ...
                '.tb{height:26px;border:1px solid %s;border-radius:7px;background:#fff;padding:0 9px;' ...
                'display:flex;align-items:center;gap:5px;cursor:pointer;font:inherit;font-size:12px;color:%s}' ...
                '.tb:hover{border-color:%s}.tb svg{width:14px;height:14px}' ...
                '.tb.pr{background:%s;border-color:%s;color:#fff;font-weight:600}' ...
                '#wrap{flex:0 1 auto;min-height:0;overflow:auto;border:1px solid %s;border-radius:8px}' ...
                'th.fill,td.fill{padding:0;cursor:default}' ...
                '#wrap.incard{border:none;border-radius:0}' ...
                'table{border-collapse:separate;border-spacing:0;width:100%%;table-layout:auto}' ...
                'th{position:sticky;top:0;z-index:1;background:#F5F7FA;text-align:left;font-weight:700;' ...
                'font-size:11.5px;color:%s;' ...
                'padding:7px 10px;border-bottom:1px solid %s;white-space:nowrap;cursor:pointer}' ...
                'th:hover{color:%s}th .ar{opacity:.7;margin-left:3px}' ...
                'td{padding:5px 10px;border-bottom:1px solid #EEF1F5;white-space:nowrap;' ...
                'overflow:hidden;text-overflow:ellipsis;max-width:520px}' ...
                'tr:hover td{background:#F5F8FD}' ...
                'tr.sel td{background:#E7EFFC}tr.sel td:first-child{box-shadow:inset 3px 0 0 %s}' ...
                'td.num{text-align:right;font-variant-numeric:tabular-nums}' ...
                'td.mono{font-family:Consolas,"Cascadia Mono",monospace;font-size:12px;color:#2B3445}' ...
                'td.ed{cursor:text}td.ed:hover{box-shadow:inset 0 0 0 1px #C9D6EA}' ...
                'td.lg{text-align:center;width:44px}' ...
                '.tg{display:inline-block;width:16px;height:16px;border-radius:4px;border:1.5px solid #9AA6B8;' ...
                'vertical-align:middle;position:relative;background:#fff}' ...
                '.tg.on{background:%s;border-color:%s}' ...
                '.tg.on:after{content:"";position:absolute;left:4.5px;top:1px;width:4px;height:8px;' ...
                'border:solid #fff;border-width:0 2px 2px 0;transform:rotate(45deg)}' ...
                '.tg.ro{opacity:.8}td.ed .tg{cursor:pointer}' ...
                'td input,td select{font:inherit;width:100%%;border:1px solid %s;border-radius:4px;' ...
                'padding:2px 5px;outline:none}' ...
                'mark{background:#FFE9A8;border-radius:2px;padding:0}' ...
                '.empty{padding:28px;text-align:center;color:%s}'], ...
                hex(th.Text), font, hex(th.Muted), hex(th.Border), hex(th.Accent), hex(th.Muted), ...
                hex(th.Border), hex(th.Text), hex(th.Accent), hex(th.Accent), ...
                hex(th.Border), hex(th.Text), hex(th.Accent), hex(th.Accent), hex(th.Accent), ...
                hex(th.Border), hex(th.Muted), hex(th.Border), hex(th.Text), hex(th.Accent), ...
                hex(th.Accent), hex(th.Accent), hex(th.Accent), hex(th.Muted));
            js = [ ...
                'function setup(h){' ...
                ' var sortC=-1, sortD=1, q="", D={};' ...
                ' function el(t,c,x){var e=document.createElement(t); if(c) e.className=c;' ...
                '   if(x!==undefined) e.textContent=x; return e;}' ...
                ' function arr(a){return a===undefined||a===null?[]:(Array.isArray(a)?a:[a]);}' ...
                ' function hl(td,s){if(!q){td.textContent=s;return;} var i=s.toLowerCase().indexOf(q);' ...
                '   if(i<0){td.textContent=s;return;} td.appendChild(document.createTextNode(s.slice(0,i)));' ...
                '   td.appendChild(el("mark","",s.slice(i,i+q.length)));' ...
                '   td.appendChild(document.createTextNode(s.slice(i+q.length)));}' ...
                ' function bar(){var b=document.getElementById("bar"); b.innerHTML="";' ...
                '  b.style.display=D.toolbar?"flex":"none"; if(!D.toolbar) return;' ...
                '  if(D.title) b.appendChild(el("span","t",D.title));' ...
                '  b.appendChild(el("span","n",""));' ...
                '  b.appendChild(el("span","sp"));' ...
                '  arr(D.tools).forEach(function(t){var x=el("button","tb"+(t.primary?" pr":""));' ...
                '   if(t.svg){var s=el("span"); s.innerHTML=t.svg; s.style.display="flex"; x.appendChild(s);}' ...
                '   if(t.label) x.appendChild(el("span","",t.label)); x.title=t.label;' ...
                '   x.addEventListener("click",function(){h.sendEventToMATLAB("tool",t.key);}); b.appendChild(x);});' ...
                '  var s=el("label","srch"); var ic=el("span"); ic.innerHTML=D.icons.search; ic.style.display="flex";' ...
                '  s.appendChild(ic); var inp=el("input"); inp.placeholder="Find"; inp.value=q;' ...
                '  inp.addEventListener("input",function(){q=inp.value.toLowerCase(); body();}); s.appendChild(inp);' ...
                '  b.appendChild(s);' ...
                '  function ib(key,svg,tip){var x=el("button","ib"); x.innerHTML=svg; x.title=tip;' ...
                '   x.addEventListener("click",function(){h.sendEventToMATLAB(key,0);}); b.appendChild(x);}' ...
                '  ib("copy",D.icons.copy,"Copy the table, with its header");' ...
                '  if(D.export) ib("export",D.icons.export,"Export the table as CSV...");' ...
                '  if(D.popout) ib("popout",D.icons.max,"Open the table large, in its own window");}' ...
                ' function body(){var w=document.getElementById("wrap"); var st=w.scrollTop; w.innerHTML="";' ...
                '  var C=arr(D.cols), R=arr(D.rows).map(function(r){return arr(r);});' ...
                '  var sel=arr(D.sel); var tb=el("table"); var cg=el("colgroup");' ...
                '  var flex=C.some(function(c){return /[0-9.]x$/.test(c.w);});' ...
                '  C.forEach(function(c){var x=el("col"); if(/px$/.test(c.w)) x.style.width=c.w;' ...
                '   else if(!/[0-9.]x$/.test(c.w)) x.style.width="1%"; cg.appendChild(x);});' ...
                '  if(!flex) cg.appendChild(el("col"));' ...
                '  tb.appendChild(cg); var th=el("thead"), tr=el("tr");' ...
                '  C.forEach(function(c,j){var x=el("th","",c.name); if(sortC===j){x.appendChild(el("span","ar",sortD>0?"▲":"▼"));}' ...
                '   x.addEventListener("click",function(){if(sortC===j) sortD=-sortD; else {sortC=j; sortD=1;} body();});' ...
                '   tr.appendChild(x);}); if(!flex) tr.appendChild(el("th","fill",""));' ...
                '  th.appendChild(tr); tb.appendChild(th);' ...
                '  var idx=R.map(function(r,i){return i;});' ...
                '  if(q) idx=idx.filter(function(i){return R[i].some(function(s){return String(s).toLowerCase().indexOf(q)>=0;});});' ...
                '  if(sortC>=0){var k=C[sortC].kind; idx.sort(function(a,b){var x=R[a][sortC], y=R[b][sortC];' ...
                '   if(k==="number"||k==="logical"){x=parseFloat(x); y=parseFloat(y); if(isNaN(x)) x=-Infinity; if(isNaN(y)) y=-Infinity;' ...
                '    return (x-y)*sortD;} return String(x).localeCompare(String(y),undefined,{numeric:true})*sortD;});}' ...
                '  var bd=el("tbody");' ...
                '  idx.forEach(function(i){var r=el("tr"); if(sel.indexOf(i+1)>=0) r.className="sel";' ...
                '   C.forEach(function(c,j){var v=R[i][j]; var cls=c.kind==="number"?"num":(c.kind==="logical"?"lg":"");' ...
                '    if(c.mono) cls+=" mono"; if(c.edit) cls+=" ed"; var td=el("td",cls);' ...
                '    if(c.kind==="logical"){var g=el("span","tg"+(v==="1"?" on":"")+(c.edit?"":" ro")); td.appendChild(g);' ...
                '     if(c.edit) td.addEventListener("click",function(e){e.stopPropagation();' ...
                '      h.sendEventToMATLAB("edit",{r:i+1,c:j+1,v:v==="1"?false:true});});}' ...
                '    else {hl(td,v); td.title=v;' ...
                '     if(c.edit) td.addEventListener("dblclick",function(e){e.stopPropagation(); edit(td,i,j,c,v);});}' ...
                '    r.appendChild(td);}); if(!flex) r.appendChild(el("td","fill",""));' ...
                '   r.addEventListener("click",function(e){var s=[i+1]; if(D.multi&&(e.ctrlKey||e.metaKey)){' ...
                '     s=arr(D.sel).slice(); var p=s.indexOf(i+1); if(p>=0) s.splice(p,1); else s.push(i+1);}' ...
                '    D.sel=s; body(); h.sendEventToMATLAB("select",{rows:s});});' ...
                '   bd.appendChild(r);});' ...
                '  tb.appendChild(bd); w.appendChild(tb);' ...
                '  if(!R.length) w.appendChild(el("div","empty",D.empty||""));' ...
                '  var n=document.querySelector("#bar .n"); if(n) n.textContent=(q?idx.length+" of ":"")+R.length+(R.length===1?" row":" rows");' ...
                '  w.scrollTop=st; if(D.tip) w.title=D.tip;}' ...
                ' function edit(td,i,j,c,v){td.innerHTML=""; var x;' ...
                '  var ch=arr(c.choices); if(ch.length){x=el("select"); ch.forEach(function(o){var op=el("option","",o); op.value=o;' ...
                '   if(o===v) op.selected=true; x.appendChild(op);});' ...
                '   x.addEventListener("change",function(){h.sendEventToMATLAB("edit",{r:i+1,c:j+1,v:x.value});});}' ...
                '  else {x=el("input"); x.value=v; x.addEventListener("keydown",function(e){' ...
                '   if(e.key==="Enter"){h.sendEventToMATLAB("edit",{r:i+1,c:j+1,v:x.value});}' ...
                '   if(e.key==="Escape"){body();}});' ...
                '   x.addEventListener("blur",function(){if(x.value!==v) h.sendEventToMATLAB("edit",{r:i+1,c:j+1,v:x.value}); else body();});}' ...
                '  td.appendChild(x); x.focus(); if(x.select) x.select();}' ...
                ' function draw(){D=h.Data||{}; if(!D.toolbar) q=(D.query||"").toLowerCase();' ...
                '  document.getElementById("wrap").className=D.card?"incard":""; bar(); body();' ...
                '  if(D.scrollTo>0){var rows=document.querySelectorAll("#wrap tbody tr");' ...
                '   var k=D.scrollTo-1; if(rows[k]) rows[k].scrollIntoView({block:"nearest"});}}' ...
                ' h.addEventListener("DataChanged",draw); draw();' ...
                '}'];
            css = raman.app.ui.Theme.retint(css);
            html = sprintf(['<!DOCTYPE html><html><head><meta charset="utf-8">' ...
                '<style>%s</style><script>%s</script></head><body>' ...
                '<div id="bar"></div><div id="wrap"></div></body></html>'], css, js);
        end
    end
end

% =====================================================================
function [s, kind] = colText(v)
% One table variable as text, and what kind of column it is.
n = size(v, 1);
if islogical(v)
    kind = "logical"; s = string(double(v(:, 1)));
elseif isnumeric(v)
    kind = "number";
    if size(v, 2) > 1
        s = strings(n, 1);
        for i = 1:n, s(i) = strjoin(compose("%.6g", v(i, :)), " "); end
    else
        s = arrayfun(@numText, v);
    end
elseif isstring(v) || iscategorical(v)
    kind = "text"; s = string(v(:, 1));
elseif ischar(v)
    kind = "text"; s = string(cellstr(v));
elseif iscell(v)
    kind = "text";
    if ~isempty(v) && all(cellfun(@(x) islogical(x) && isscalar(x), v))
        kind = "logical"; s = string(cellfun(@double, v));
    else
        s = string(cellfun(@anyText, v, UniformOutput=false));
    end
elseif isdatetime(v) || isduration(v)
    kind = "text"; s = string(v);
else
    kind = "text"; s = repmat(string(class(v)), n, 1);
end
s = reshape(s, [], 1);
if numel(s) < n, s(end+1:n) = ""; end
end

function s = numText(x)
if isempty(x) || ~isfinite(x)
    if isempty(x), s = ""; else, s = string(x); end
elseif x == round(x) && abs(x) < 1e9
    s = string(sprintf("%d", x));
else
    s = string(sprintf("%.6g", x));
end
end

function s = anyText(x)
if ischar(x) || isstring(x), s = strjoin(string(x), " ");
elseif isnumeric(x) && isscalar(x), s = numText(x);
elseif islogical(x) && isscalar(x), s = string(double(x));
elseif isnumeric(x), s = strjoin(compose("%.6g", x(:)'), " ");
else, s = string(class(x));
end
if isempty(s), s = ""; end
end

function s = svgIcon(name)
s = "";
if strlength(string(name)) == 0, return, end
f = fullfile(fileparts(which("RamanApp")), "resources", "icons", "raw", string(name) + ".svg");
if isfile(f), s = string(fileread(f)); end
end
