classdef Card < handle
%CARD  One module of a stage: a titled card that folds, undocks and resizes.
%
%   Every stage is built from cards (settings, a plot, a table) and each
%   card behaves the same way: a header with its title, room for a few tool
%   buttons, a fold button (▾ / ▸) and an undock button (⧉). Folded, only
%   the header is left; undocked, the card's contents move to a window of
%   their own and come back when that window is closed. The gap between two
%   cards drags to resize them (raman.app.ui.Splitter).
%
%       c = raman.app.ui.Card(grid, "Spectra", App=app);
%       c.Panel.Layout.Row = 1;  c.Panel.Layout.Column = 2;
%       q = uigridlayout(c.Body, [3 1]);      % the card's contents
%       c.addTool("Copy", @() ...);           % a button in the header
%       c.fold(true);  c.undock();  c.dock();
%
%   FOLD decides which way a card folds: "rows" leaves the header as a
%   strip across, "cols" leaves a narrow strip down the side, "auto" (the
%   default) folds a card that shares its row with others sideways, and any
%   other card up.
%
%   A card is found again from its panel with Card.of(panel), and all the
%   cards in a window with Card.allIn(fig).
%
%   See also raman.app.ui.Splitter, raman.app.ui.TableTools, raman.app.ui.Theme

    properties
        Panel                   % the card: header and body
        Body                    % the contents' parent: a borderless panel
        Title (1,1) string = ""
        Fold (1,1) string = "auto"
        App = []                % RamanApp, for own() and for saying things
        Folded (1,1) logical = false
        Undocked (1,1) logical = false
        Window = []             % the window an undocked card lives in
        OnChange = []           % called after a fold, undock or dock
        UndockSize = []         % [w h] of its own window; empty: as large as the card
    end

    properties (SetAccess = private)
        TitleLabel              % the header's title, for a stage to restyle
    end

    properties (Access = private)
        Grid                    % header / rule / body
        Head
        Tools                   % the header's tool buttons
        FoldBtn
        DockBtn
        Saved = []              % the track size before a fold or undock
        SavedDim = ""
        NTools = 0
        HasUndock (1,1) logical = true
    end

    methods
        function obj = Card(parent, title, opts)
            arguments
                parent
                title (1,1) string = ""
                opts.App = []
                opts.Fold (1,1) string {mustBeMember(opts.Fold, ["auto" "rows" "cols" "none"])} = "auto"
                opts.Undock (1,1) logical = true
                opts.Row = []
                opts.Column = []
            end
            th = raman.app.ui.Theme.colors();
            obj.Title = title; obj.Fold = opts.Fold; obj.App = opts.App;
            obj.Panel = uipanel(parent, BorderType="line", BackgroundColor=th.Card, ...
                Tag="card");
            if isprop(obj.Panel, "BorderColor"), obj.Panel.BorderColor = th.Border; end
            if ~isempty(opts.Row), obj.Panel.Layout.Row = opts.Row; end
            if ~isempty(opts.Column), obj.Panel.Layout.Column = opts.Column; end
            obj.Panel.UserData = obj;

            obj.Grid = uigridlayout(obj.Panel, [3 1], Padding=[0 0 0 0], RowSpacing=0, ...
                BackgroundColor=th.Card);
            obj.Grid.RowHeight = {34, 1, '1x'};
            obj.Head = uigridlayout(obj.Grid, [1 4], Padding=[10 4 4 4], ColumnSpacing=3, ...
                BackgroundColor=th.Card);
            % The tools always get their room; a long title gives way (cut,
            % whole in its tooltip) rather than the tools running together.
            obj.Head.ColumnWidth = {'1x', 'fit', 0, 0};
            obj.TitleLabel = uilabel(obj.Head, Text=title, FontWeight="bold", ...
                FontSize=12, FontColor=th.Text, Tooltip=title);
            obj.Tools = uigridlayout(obj.Head, [1 1], Padding=[0 0 0 0], ColumnSpacing=4, ...
                BackgroundColor=th.Card);
            obj.Tools.ColumnWidth = {'1x'};
            obj.FoldBtn = uibutton(obj.Head, Text="", Tag="cardTool", ...
                Icon=raman.app.ui.Theme.icon("chevron-down", "tool"), ...
                Tooltip="Fold " + title, ButtonPushedFcn=@(~,~) obj.fold(~obj.Folded));
            obj.DockBtn = uibutton(obj.Head, Text="", Tag="cardTool", ...
                Icon=raman.app.ui.Theme.icon("undock", "tool"), ...
                Tooltip="Open " + title + " in its own window", ...
                ButtonPushedFcn=@(~,~) obj.toggleDock());
            if obj.Fold ~= "none", raman.app.ui.Theme.setCol(obj.Head, 3, 26); end
            if opts.Undock, raman.app.ui.Theme.setCol(obj.Head, 4, 26); end
            obj.HasUndock = opts.Undock;
            rule = uipanel(obj.Grid, BorderType="none", BackgroundColor=th.Border);
            rule.Layout.Row = 2;
            obj.Body = uipanel(obj.Grid, BorderType="none", BackgroundColor=th.Card, ...
                Tag="cardBody");
            obj.Body.Layout.Row = 3;
        end

        function b = addTool(obj, text, fcn, opts)
            %ADDTOOL  A compact action in the header, before fold and undock.
            %   With an Icon and no TEXT it is a square icon button (its
            %   tooltip names it); with both, the icon and a short word.
            %   Primary=true makes it the card's accent action.
            arguments
                obj
                text (1,1) string
                fcn
                opts.Tooltip (1,1) string = ""
                opts.Icon (1,1) string = ""
                opts.Primary (1,1) logical = false
            end
            iconOnly = strlength(text) == 0 && strlength(opts.Icon) > 0;
            if iconOnly, w = 26; else, w = 'fit'; end
            b = uibutton(obj.Tools, Text=text, Tooltip=opts.Tooltip, FontSize=11, ...
                Tag="cardTool", ButtonPushedFcn=@(~,~) fcn());
            if opts.Primary, b.FontWeight = "bold"; end
            if strlength(opts.Icon) > 0
                v = "tool"; if opts.Primary, v = "toolon"; end
                f = raman.app.ui.Theme.icon(opts.Icon, v);
                if strlength(f) > 0, b.Icon = f; b.IconAlignment = "left"; end
            end
            obj.place(b, w);
        end

        function c = addCheck(obj, text, value, opts)
            %ADDCHECK  A tick box in the header (an option of the card's).
            arguments
                obj
                text (1,1) string
                value (1,1) logical = false
                opts.Tooltip (1,1) string = ""
                opts.Changed = []
            end
            c = uicheckbox(obj.Tools, Text=text, Value=value, Tooltip=opts.Tooltip, ...
                FontSize=11);
            if ~isempty(opts.Changed), c.ValueChangedFcn = opts.Changed; end
            obj.place(c, 'fit');
        end

        function l = addLabel(obj, text, opts)
            %ADDLABEL  A short read-out in the header ("7 rows").
            arguments
                obj
                text (1,1) string = ""
                opts.Tooltip (1,1) string = ""
            end
            l = uilabel(obj.Tools, Text=text, FontSize=11, Tooltip=opts.Tooltip, ...
                FontColor=raman.app.ui.Theme.colors().Muted, HorizontalAlignment="right");
            obj.place(l, 'fit');
        end

        function e = addFind(obj, changing, opts)
            %ADDFIND  A Find box in the header: CHANGING(text) as it is typed.
            arguments
                obj
                changing
                opts.Tooltip (1,1) string = "Find: keeps the rows that contain this"
                opts.Width (1,1) double = 96
            end
            im = uiimage(obj.Tools, ImageSource=raman.app.ui.Theme.icon("search", "tool"), ...
                ScaleMethod="fit");
            obj.place(im, 16);
            e = uieditfield(obj.Tools, Placeholder="Find", FontSize=11, Tooltip=opts.Tooltip, ...
                ValueChangingFcn=@(~, ev) changing(string(ev.Value)), ...
                ValueChangedFcn=@(src, ~) changing(string(src.Value)));
            obj.place(e, opts.Width);
        end

        function adopt(obj, h, width)
            %ADOPT  Move an existing control into the header's tools.
            if nargin < 3, width = 'fit'; end
            h.Parent = obj.Tools;
            if isprop(h, "FontSize"), h.FontSize = 11; end
            obj.place(h, width);
        end

        function setTitle(obj, t)
            obj.Title = t;
        end

        function set.Title(obj, t)
            %   The header, the buttons' tooltips and an undocked window's
            %   name all follow the title.
            obj.Title = string(t);
            if ~isempty(obj.TitleLabel) && isvalid(obj.TitleLabel) %#ok<MCSUP>
                obj.TitleLabel.Text = obj.Title; %#ok<MCSUP>
                obj.TitleLabel.Tooltip = obj.Title; %#ok<MCSUP>
                if obj.Undocked, obj.TitleLabel.Text = obj.Title + "   ·   in its own window"; end %#ok<MCSUP>
            end
            if ~isempty(obj.Window) && isvalid(obj.Window), obj.Window.Name = obj.Title; end %#ok<MCSUP>
        end

        function fold(obj, tf)
            %FOLD  Down to the header (TF true), or back as it was.
            tf = logical(tf);
            if tf == obj.Folded || obj.Undocked, return, end
            obj.shrink(tf);
            obj.Folded = tf;
            obj.Body.Visible = matlab.lang.OnOffSwitchState(~tf);
            obj.FoldBtn.Icon = raman.app.ui.Theme.icon( ...
                ternary(tf, "chevron-right", "chevron-down"), "tool");
            obj.FoldBtn.Tooltip = ternary(tf, "Show ", "Fold ") + obj.Title;
            obj.changed();
        end

        function undock(obj)
            %UNDOCK  The card's contents in a window of their own.
            if obj.Undocked, figure(obj.Window); return, end
            if obj.Folded, obj.fold(false); end
            px = getpixelposition(obj.Panel, true);
            main = ancestor(obj.Panel, "figure");
            % As large as the card was (at least 420 x 300), centred over the
            % main window and kept on the screen, worked out from the
            % card's place in the window, it could open in a screen corner.
            scr = get(groot, "ScreenSize");
            if isempty(obj.UndockSize), wh = max(px(3:4), [420 300]);
            else, wh = obj.UndockSize; end
            wh = min(wh, scr(3:4) - [40 90]);
            mp = main.Position;
            xy = round(mp(1:2) + (mp(3:4) - wh) / 2);
            xy = min(max(xy, scr(1:2) + [0 40]), scr(1:2) + scr(3:4) - wh - [0 30]);
            pos = [xy wh];
            % AutoResizeChildren off, so the window's SizeChangedFcn runs (the
            % grid inside sizes itself either way).
            w = raman.app.ui.window(Name=obj.Title, Position=pos, AutoResizeChildren="off", ...
                Color=raman.app.ui.Theme.colors().Card);
            raman.app.ui.Theme.claim(w);
            if ~isempty(obj.App) && ismethod(obj.App, "own"), obj.App.own(w); end
            g = uigridlayout(w, [1 1], Padding=[6 6 6 6]);
            obj.Body.Parent = g;
            % It was row 3 of the card (title, rule, body): here it is the
            % only thing, and fills the window, left at row 3, it made the
            % grid three rows and sat squashed at the bottom.
            obj.Body.Layout.Row = 1; obj.Body.Layout.Column = 1;
            obj.Window = w;
            w.CloseRequestFcn = @(~,~) obj.dock();
            % Maximized (or resized), a plot with a colour bar kept its old
            % size: the top ran off the window and a blank band was left
            % below. A moment after each resize the layout is redone.
            w.SizeChangedFcn = @(src,~) raman.app.ui.Theme.refitSoon(src);
            % Drawn at the main window's scale, its HTML parts too.
            s = raman.app.ui.Theme.scaleOf(main);
            if s ~= 1
                setappdata(w, "UIScale", s);
                setappdata(w, "UIFontScale", raman.app.ui.Theme.fontScaleOf(main));
                t = timer(StartDelay=0.6, ExecutionMode="singleShot", ...
                    TimerFcn=@(~,~) raman.app.ui.Theme.zoomHtml(w, s), ...
                    StopFcn=@(src,~) delete(src));
                start(t);
            end
            obj.Undocked = true;
            obj.shrink(true);
            obj.TitleLabel.Text = obj.Title + "   ·   in its own window";
            obj.TitleLabel.FontColor = raman.app.ui.Theme.colors().Muted;
            obj.DockBtn.Icon = raman.app.ui.Theme.icon("dock", "tool");
            obj.DockBtn.Tooltip = "Put " + obj.Title + " back here";
            obj.FoldBtn.Enable = "off";
            obj.changed();
        end

        function dock(obj)
            %DOCK  Back in the card, where it was; the window closes.
            if ~obj.Undocked, return, end
            if isvalid(obj.Body)
                obj.Body.Parent = obj.Grid;
                obj.Body.Layout.Row = 3;
            end
            w = obj.Window; obj.Window = [];
            if ~isempty(w) && isvalid(w), delete(w); end
            obj.Undocked = false;
            obj.shrink(false);
            obj.TitleLabel.Text = obj.Title;
            obj.TitleLabel.FontColor = raman.app.ui.Theme.colors().Text;
            obj.DockBtn.Icon = raman.app.ui.Theme.icon("undock", "tool");
            obj.DockBtn.Tooltip = "Open " + obj.Title + " in its own window";
            obj.FoldBtn.Enable = "on";
            obj.changed();
        end

        function fitHeight(obj, px)
            %FITHEIGHT  Make the card's row exactly PX tall: a card whose
            %   contents know their size (a table, by its rows) takes that
            %   and no more, and the cards beside it get the rest. A card
            %   folded, undocked, or in a grid sized by hand is left alone.
            if obj.Folded || obj.Undocked, return, end
            g = obj.Panel.Parent;
            if ~isa(g, "matlab.ui.container.GridLayout"), return, end
            if isappdata(g, "UserSized") && getappdata(g, "UserSized"), return, end
            k = obj.Panel.Layout.Row(1);
            px = obj.roomFor(g, k, px);
            now = raman.app.ui.Theme.cell(g, "RowHeight", k);
            if isequal(now, round(px)), return, end
            if isequal(now, 0), return, end         % closed by its owner: stays closed
            raman.app.ui.Theme.setRow(g, k, round(px));
        end

        function px = roomFor(~, g, k, px)
            %ROOMFOR  No taller than the column has room for: a long table
            %   scrolls inside its card rather than pushing the cards below
            %   (and the bottom of the stage) out of the window.
            try
                host = g.Parent;
                while ~isprop(host, "Position") || isa(host, "matlab.ui.container.GridLayout")
                    host = host.Parent;
                end
                pp = getpixelposition(host); H = pp(4);
                rows = g.RowHeight; fixed = 0;
                for i = setdiff(1:numel(rows), k)
                    if isnumeric(rows{i}), fixed = fixed + rows{i}; end
                end
                % Measured in pixels on screen; PX is in design pixels.
                s = raman.app.ui.Theme.scaleOf(g);
                room = (H - fixed - g.Padding(2) - g.Padding(4) - ...
                    g.RowSpacing * (numel(rows) - 1)) / s - 24;
                if room > 120, px = min(px, room); end
            catch
            end
        end

        function toggleDock(obj)
            if obj.Undocked, obj.dock(); else, obj.undock(); end
        end

        function delete(obj)
            w = obj.Window;
            if ~isempty(w) && isvalid(w), delete(w); end
        end
    end

    methods (Static)
        function c = of(panel)
            %OF  The card a panel belongs to, or [].
            c = [];
            h = panel;
            while ~isempty(h) && isvalid(h) && ~isa(h, "matlab.ui.Figure")
                if isa(h, "matlab.ui.container.Panel") && isa(h.UserData, "raman.app.ui.Card")
                    c = h.UserData; return
                end
                h = h.Parent;
            end
        end

        function C = allIn(root)
            %ALLIN  Every card under ROOT.
            P = findall(root, Type="uipanel", Tag="card");
            C = raman.app.ui.Card.empty;
            for k = 1:numel(P)
                if isa(P(k).UserData, "raman.app.ui.Card"), C(end+1) = P(k).UserData; end %#ok<AGROW>
            end
        end

        function C = named(root, title)
            %NAMED  The card under ROOT with this title, or empty.
            C = raman.app.ui.Card.allIn(root);
            if ~isempty(C), C = C([C.Title] == string(title)); end
        end
    end

    methods (Access = private)
        function shrink(obj, tf)
            %SHRINK  The card's track in its grid, down to the header or back.
            g = obj.Panel.Parent;
            if ~isa(g, "matlab.ui.container.GridLayout"), return, end
            if tf
                dim = obj.foldDim(g);
                if dim == "", return, end
                if dim == "cols"
                    k = obj.Panel.Layout.Column(1);
                    obj.Saved = raman.app.ui.Theme.cell(g, "ColumnWidth", k);
                    raman.app.ui.Theme.setCol(g, k, 34);
                    obj.compact(true);
                else
                    k = obj.Panel.Layout.Row(1);
                    obj.Saved = raman.app.ui.Theme.cell(g, "RowHeight", k);
                    raman.app.ui.Theme.setRow(g, k, 34);
                end
                obj.SavedDim = dim;
            elseif obj.SavedDim ~= ""
                if obj.SavedDim == "cols"
                    raman.app.ui.Theme.setCol(g, obj.Panel.Layout.Column(1), obj.Saved);
                    obj.compact(false);
                else
                    raman.app.ui.Theme.setRow(g, obj.Panel.Layout.Row(1), obj.Saved);
                end
                obj.SavedDim = "";
            end
        end

        function compact(obj, on)
            %COMPACT  Folded sideways, the header is just the button to unfold.
            vis = matlab.lang.OnOffSwitchState(~on);
            obj.TitleLabel.Visible = vis; obj.Tools.Visible = vis;
            if on && obj.Undocked
                % In its own window: the strip's one button brings it back.
                obj.Head.ColumnWidth = {0, 0, 0, 26};
                obj.Head.Padding = [3 4 3 4];
            elseif on
                obj.Head.ColumnWidth = {0, 0, 26, 0};
                obj.Head.Padding = [3 4 3 4];
            else
                w = {'1x', 'fit', 0, 0};
                if obj.Fold ~= "none", w{3} = 26; end
                if obj.HasUndock, w{4} = 26; end
                obj.Head.ColumnWidth = w; obj.Head.Padding = [10 4 4 4];
            end
        end

        function place(obj, h, width)
            %PLACE  The next free slot in the header's tools, right-aligned.
            obj.NTools = obj.NTools + 1;
            w = obj.Tools.ColumnWidth; w{end+1} = width; obj.Tools.ColumnWidth = w;
            h.Layout.Row = 1; h.Layout.Column = obj.NTools + 1;
        end

        function dim = foldDim(obj, g)
            dim = obj.Fold;
            if dim == "none", dim = ""; return, end
            if dim ~= "auto", return, end
            L = obj.Panel.Layout;
            if numel(g.ColumnWidth) > 1 && isscalar(L.Column) && ...
                    numel(L.Row) == numel(g.RowHeight) || ...
                    numel(g.ColumnWidth) > 1 && isscalar(L.Column) && numel(g.RowHeight) == 1
                dim = "cols";
            elseif isscalar(L.Row)
                dim = "rows";
            else
                dim = "";
            end
        end

        function changed(obj)
            if ~isempty(obj.OnChange)
                try, obj.OnChange(obj); catch, end
            end
            drawnow limitrate
        end
    end
end

function v = ternary(c, a, b)
if c, v = a; else, v = b; end
end
