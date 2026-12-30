classdef Theme
%THEME  The look of the whole application, in one place.
%
%   A dark navy sidebar, a light grey workspace, white cards with a quiet
%   border, one typeface throughout, and a single accent colour that marks
%   the primary action of each panel (the bold buttons: Fit, Apply all,
%   Build, Scan).
%
%       raman.app.ui.Theme.apply(fig)     % style everything in a window
%       c = raman.app.ui.Theme.colors();  % the palette, for code that draws
%
%   APPLY walks the window once and styles what it finds by kind, so a stage
%   gets the look without any of its code knowing about it. Anything tagged
%   "themeSkip" (and the sidebar, which styles itself) is left alone.

    methods (Static)
        function c = colors()
            %COLORS  The palette: light or dark, as the Theme setting says.
            persistent cache cacheMode
            m = raman.app.ui.Theme.resolved();
            if ~isempty(cache) && cacheMode == m, c = cache; return, end
            if m == "sepia"
                % Warm paper: cream surfaces, brown ink, a sienna accent.
                c = struct( ...
                    'Navy',      [0.243 0.188 0.141], ...   % the rail: deep brown
                    'NavyHi',    [0.330 0.262 0.200], ...
                    'NavyText',  [0.905 0.855 0.780], ...
                    'Accent',    [0.612 0.380 0.200], ...   % sienna
                    'AccentDark',[0.490 0.290 0.140], ...
                    'Workspace', [0.973 0.949 0.906], ...   % one plane: the paper
                    'Card',      [0.973 0.949 0.906], ...
                    'Border',    [0.871 0.816 0.729], ...
                    'Text',      [0.231 0.184 0.141], ...
                    'Muted',     [0.541 0.478 0.400], ...
                    'Button',    [0.988 0.973 0.945], ...
                    'Grid',      [0.902 0.863 0.796], ...
                    'StatusBar', [0.973 0.949 0.906], ...
                    'StatusText',[0.290 0.231 0.180], ...
                    'StatusRule',[0.871 0.816 0.729], ...
                    'Tint',      [0.933 0.878 0.796], ...
                    'Hover',     [0.953 0.918 0.859], ...
                    'Sub',       [0.949 0.914 0.851], ...
                    'Line',      [0.843 0.780 0.690], ...
                    'Soft',      [0.890 0.843 0.765], ...
                    'Input',     [0.992 0.980 0.957]);
            elseif m == "dark"
                c = struct( ...
                    'Navy',      [0.071 0.094 0.149], ...
                    'NavyHi',    [0.130 0.170 0.250], ...
                    'NavyText',  [0.780 0.820 0.890], ...
                    'Accent',    [0.290 0.530 0.910], ...
                    'AccentDark',[0.380 0.610 0.960], ...
                    'Workspace', [0.137 0.157 0.200], ...   % one plane: the cards' own colour
                    'Card',      [0.137 0.157 0.200], ...
                    'Border',    [0.240 0.270 0.330], ...
                    'Text',      [0.900 0.920 0.950], ...
                    'Muted',     [0.600 0.640 0.710], ...
                    'Button',    [0.170 0.190 0.240], ...
                    'Grid',      [0.250 0.280 0.340], ...
                    'StatusBar', [0.137 0.157 0.200], ...
                    'StatusText',[0.820 0.850 0.900], ...
                    'StatusRule',[0.250 0.280 0.340], ...
                    'Tint',      [0.170 0.240 0.380], ...   % the accent, faint: a selection
                    'Hover',     [0.170 0.200 0.260], ...   % under the pointer
                    'Sub',       [0.160 0.180 0.230], ...   % a header row, a tile
                    'Line',      [0.300 0.330 0.400], ...   % a control's border
                    'Soft',      [0.240 0.270 0.330], ...   % a card's border
                    'Input',     [0.115 0.130 0.170]);      % inside a field
            else
                c = struct( ...
                    'Navy',      [0.106 0.157 0.259], ...   % sidebar
                    'NavyHi',    [0.165 0.231 0.357], ...   % sidebar hover/secondary
                    'NavyText',  [0.780 0.820 0.890], ...   % sidebar text
                    'Accent',    [0.149 0.420 0.800], ...   % primary actions, selection
                    'AccentDark',[0.110 0.330 0.650], ...
                    'Workspace', [1.000 1.000 1.000], ...   % behind the cards: the same white, one plane
                    'Card',      [1.000 1.000 1.000], ...
                    'Border',    [0.835 0.851 0.882], ...
                    'Text',      [0.133 0.153 0.200], ...
                    'Muted',     [0.455 0.486 0.549], ...
                    'Button',    [1.000 1.000 1.000], ...   % secondary buttons: white, like the inputs
                    'Grid',      [0.880 0.890 0.910], ...
                    'StatusBar', [1.000 1.000 1.000], ...   % the bottom strip: white too, below a rule
                    'StatusText',[0.110 0.110 0.130], ...
                    'StatusRule',[0.780 0.780 0.800], ...   % the lines between panes
                    'Tint',      [0.906 0.937 0.988], ...
                    'Hover',     [0.953 0.965 0.984], ...
                    'Sub',       [0.961 0.969 0.980], ...
                    'Line',      [0.839 0.871 0.910], ...
                    'Soft',      [0.890 0.910 0.937], ...
                    'Input',     [1.000 1.000 1.000]);
            end
            cache = c; cacheMode = m;
        end

        function m = mode(set)
            %MODE  The Theme setting: "light", "sepia", "dark" or "system".
            %   Read from the preferences once and kept: it is asked for by
            %   every component styled, and the preference file is on disk.
            persistent current
            if nargin >= 1, current = string(set); end
            if isempty(current)
                current = string(raman.app.Prefs.get("Theme", "light"));
                if ~ismember(current, ["light" "sepia" "dark" "system"]), current = "light"; end
            end
            m = current;
        end

        function setMode(m)
            %SETMODE  Choose the theme. Windows opened from now on use it; the
            %   main window takes it when it restarts (Settings > Restart now).
            arguments, m (1,1) string {mustBeMember(m, ["light" "sepia" "dark" "system"])}, end
            raman.app.Prefs.set("Theme", m);
            raman.app.ui.Theme.mode(m);
        end

        function m = resolved()
            %RESOLVED  "light", "sepia" or "dark": the setting, with System
            %   looked up.
            m = raman.app.ui.Theme.mode();
            if m == "system", m = raman.app.ui.Theme.resolvedSystem(); end
        end

        function m = resolvedSystem()
            %RESOLVEDSYSTEM  What the operating system uses now (Windows: the
            %   apps' light/dark choice; elsewhere, light). Looked up at most
            %   every few seconds, not for every component.
            persistent last when
            if ~isempty(last) && toc(when) < 5, m = last; return, end
            m = "light";
            try
                if ispc
                    v = winqueryreg("HKEY_CURRENT_USER", ...
                        "Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", ...
                        "AppsUseLightTheme");
                    if v == 0, m = "dark"; end
                end
            catch
            end
            last = m; when = tic;
        end

        function tf = isDark()
            tf = raman.app.ui.Theme.resolved() == "dark";
        end

        function claim(f, m)
            %CLAIM  Window F drawn in RamanSuite's theme, not MATLAB's.
            %   From R2025a a window follows MATLAB's theme, and a MATLAB set
            %   to follow a dark Windows turns it dark a moment after it
            %   opens, under colours RamanSuite chose itself. Giving the
            %   window its theme keeps it as RamanSuite draws it: light for
            %   the Light and Sepia settings, dark for Dark. M "light": a
            %   figure made to be saved, which is always light. Earlier
            %   releases have no themes, and nothing is done.
            if nargin < 2, m = ""; end
            if ~isgraphics(f) || ~isprop(f, "Theme") || isMATLABReleaseOlderThan("R2025a"), return, end
            if m == ""
                m = "light";
                if raman.app.ui.Theme.isDark(), m = "dark"; end
            end
            if isappdata(f, "RamanTheme") && getappdata(f, "RamanTheme") == m, return, end
            try
                f.Theme = m;
                setappdata(f, "RamanTheme", m);
            catch
                % a window that refuses keeps MATLAB's theme
            end
        end

        function s = retint(s)
            %RETINT  An HTML part's CSS for the theme in use. The pages are
            %   written with the light design's colours; in the dark theme each
            %   of those is swapped for its dark counterpart here, in one
            %   table, so no page has to know about themes. Every page also
            %   gets the app's scroll bars (SCROLLCSS).
            if isstring(s)
                s = s + newline + raman.app.ui.Theme.scrollCss();
            else
                s = [char(s) newline char(raman.app.ui.Theme.scrollCss())];
            end
            if raman.app.ui.Theme.resolved() == "light", return, end
            dark = raman.app.ui.Theme.isDark();
            c = raman.app.ui.Theme.colors();
            H = @(v) char(raman.app.ui.Theme.hex(v));
            % White as a surface becomes the card; white text (on an accent
            % button) stays white.
            s = regexprep(char(s), '(background(?:-color)?\s*:\s*)#(?:ffffff|fff)(?![0-9A-Fa-f])', ...
                ['$1' H(c.Card)], "ignorecase");
            map = {
                % surfaces
                {'#F5F7FA', '#F4F6FA', '#FAFBFD', '#F1F3F6', '#F2F6FD'},   H(c.Sub)
                {'#F5F8FD', '#F3F6FB', '#F3F6FA'},                         H(c.Hover)
                {'#E7EFFC', '#E4ECFA', '#E8EFFA', '#EAF1FC', '#E6EAF0'},   H(c.Tint)
                % borders
                {'#EEF1F5', '#E1E6EE', '#E3E8EF', '#DCE3EC', '#E3E7EC'},   H(c.Soft)
                {'#D6DCE5', '#C9D6EA', '#D4E2F7', '#B9CBE6', '#CCD8E0'},   H(c.Line)
                {'#9AA6B8', '#B6C2D3'},                                    H(c.Muted)
                % text
                {'#2B3445', '#1B3A6B', '#1F4E9A', '#222733'},              H(c.Text)
                % the good / warn / bad tints
                {'#E8F5EE', '#E6F3EB', '#F2FAF5'},                         '#1C2C24'
                {'#CDE7D7'},                                               '#2A5A40'
                {'#FFF1D6', '#FFF8EA'},                                    '#2E2717'
                {'#F4DDB0'},                                               '#6A5220'
                {'#FDECEA', '#FBE8EC', '#FDF2F4'},                         '#2E1A1F'
                {'#F2CCD4'},                                               '#6A2A36'
                {'#1E6A44'},                                               '#7FD1A2'
                {'#8A5300'},                                               '#F0C46A'
                {'#A3263B'},                                               '#F08A9C'
                };
            % The good / warn / bad tints read well on paper as they are;
            % only the dark theme needs its own.
            if ~dark, map = map(1:7, :); end
            s = char(s);
            for k = 1:size(map, 1)
                for from = map{k, 1}
                    s = regexprep(s, [regexptranslate("escape", from{1}) '(?![0-9A-Fa-f])'], ...
                        map{k, 2}, "ignorecase");
                end
            end
        end

        function plotGrid(varargin)
            %PLOTGRID  The grid on the app's plots, on, unless it was turned
            %   off (the Fit plot's "grid" tick; kept between sessions).
            on = logical(raman.app.Prefs.cached("PlotGrid", true));
            for k = 1:nargin
                a = varargin{k};
                if isempty(a) || ~isscalar(a) || ~isgraphics(a), continue, end
                if ~(isa(a, "matlab.graphics.axis.Axes") || isa(a, "matlab.ui.control.UIAxes"))
                    continue
                end
                if on, grid(a, "on"); else, grid(a, "off"); end
            end
        end

        function s = paramLabel(name)
            %PARAMLABEL  A parameter as the interface shows it: the centre is
            %   x_c ("lorentzian1.xc" -> "lorentzian1.x_c"). Files keep the
            %   model's own names; this is only what is read on screen.
            s = regexprep(string(name), "(^|\.)xc$", "$1x_c");
        end

        function s = scrollCss()
            %SCROLLCSS  Thin, rounded scroll bars with no arrows and no
            %   track: a pill that darkens under the pointer, the same in
            %   every window and every HTML part.
            c = raman.app.ui.Theme.colors();
            mix = @(a, b, t) raman.app.ui.Theme.hex((1 - t) * a + t * b);
            thumb = mix(c.Card, c.Muted, 0.35); over = mix(c.Card, c.Muted, 0.65);
            s = "*::-webkit-scrollbar{width:10px!important;height:10px!important;background-color:transparent!important}" + ...
                "*::-webkit-scrollbar-track,*::-webkit-scrollbar-track-piece,*::-webkit-scrollbar-corner{" + ...
                    "background-color:transparent!important;border:none!important;box-shadow:none!important}" + ...
                "*::-webkit-scrollbar-button,*::-webkit-scrollbar-button:single-button," + ...
                "*::-webkit-scrollbar-button:vertical:decrement,*::-webkit-scrollbar-button:vertical:increment," + ...
                "*::-webkit-scrollbar-button:horizontal:decrement,*::-webkit-scrollbar-button:horizontal:increment{" + ...
                    "display:none!important;width:0!important;height:0!important;background:none!important}" + ...
                "*::-webkit-scrollbar-thumb,*::-webkit-scrollbar-thumb:vertical,*::-webkit-scrollbar-thumb:horizontal{" + ...
                    "background-color:" + thumb + "!important;border-radius:10px!important;" + ...
                    "border:3px solid transparent!important;background-clip:content-box!important;" + ...
                    "min-height:28px;min-width:28px;box-shadow:none!important}" + ...
                "*::-webkit-scrollbar-thumb:hover{background-color:" + over + "!important;border-width:2px!important}";
        end

        function h = hex(rgb)
            %HEX  A colour as CSS: [0.149 0.42 0.8] -> "#266BCC".
            h = string(sprintf("#%02X%02X%02X", round(255 * rgb)));
        end

        function f = icon(name, variant)
            %ICON  The file of one of the interface's line icons, or "".
            %   VARIANT: "" (rail text colour), "on" (white, for the selected
            %   stage and accent buttons) or "ink" (the text colour). The
            %   icons are written by tools/makeStageIcons from development-docs/design/icons.
            arguments
                name (1,1) string
                variant (1,1) string = "ink"
            end
            % Dark theme: the dark-ink icons would vanish on dark buttons;
            % the light ones are used instead.
            if raman.app.ui.Theme.isDark()
                if variant == "ink", variant = "on"; elseif variant == "tool", variant = "toolon"; end
            end
            suffix = ""; if strlength(variant) > 0, suffix = "_" + variant; end
            here = fileparts(mfilename("fullpath"));            % +raman/+app/+ui
            root = fileparts(fileparts(fileparts(here)));
            f = fullfile(root, "resources", "icons", name + suffix + ".svg");
            if ~isfile(f), f = ""; end
        end

        function m = buttonIcons()
            %BUTTONICONS  Which icon goes beside which button, by its text.
            %   One table for the whole application: a button anywhere that
            %   reads one of these gets that icon, and nothing else needs to
            %   know. Icons sit beside the words, never instead of them.
            %
            %   ONE ICON, ONE MEANING. An icon is shared only by buttons that
            %   do the same thing (every Save writes to disk; both Resets go
            %   back to the start). The seven stage icons belong to the rail
            %   and are used nowhere else. A button with no icon of its own
            %   meaning has none: its words carry it.
            %
            %     run       compute this one        batch    compute them all
            %     save      write to disk           check    accept as final
            %     reset     back to the start       import   read from disk again
            %     project   choose a folder         export   write out a table
            %     copy      to the clipboard        table    the results tables
            %     info      the details             history  snapshots
            %     add-peak  add a peak              plus     add a background
            %     search    find peaks              seed     start from the data
            %     baseline  model the background    delete   remove a term
            %     zoom      one peak on its own     range    pick a range
            %     link      a window of its own     calibrate the standard
            %     scan      read a folder           settings the rules
            persistent map
            if isempty(map)
                pairs = [
                    "Fit spectrum   F5"   "run"
                    "Fit spectrum"        "run"
                    "Apply step"          "run"
                    "Draw"                "run"
                    "Fit all"             "batch"
                    "Apply all ticked"    "batch"
                    "Save progress"       "save"
                    "Save a snapshot now" "save"
                    "Save step"           "save"
                    "Save all"            "save"
                    "Save offset"         "save"
                    "Save normalised"     "save"
                    "Save all variants"   "save"
                    "Save figure"         "save"
                    "Final save..."       "check"
                    "Final save"          "check"
                    "Reset to start"      "reset"
                    "Reset to raw"        "reset"
                    "Reload input"        "import"
                    "Reload final fits"   "import"
                    "Folder..."           "project"
                    "Browse"              "project"
                    "Export CSV..."       "export"
                    "Export..."           "export"
                    "Copy"                "copy"
                    "Copy the plot's data" "copy"
                    "Results..."          "table"
                    "Details..."          "info"
                    "Snapshots..."        "history"
                    "Add peak"            "add-peak"
                    "Add background"      "plus"
                    "Auto-model"          "search"
                    "Seed from data"      "seed"
                    "Background tool..."  "baseline"
                    "Background..."       "baseline"
                    "Remove term"         "delete"
                    "Fit this peak"       "zoom"
                    "Pick"                "range"
                    "Pop out"             "link"
                    "Fit Si..."           "calibrate"
                    "Scan folder"         "scan"
                    "Metadata rules..."   "settings"];
                map = containers.Map(cellstr(pairs(:,1)), cellstr(pairs(:,2)));
            end
            m = map;
        end

        function setRow(g, k, v)
            %SETROW  One row height of grid G: copied out, changed, put back.
            %   Writing into the property in place (g.RowHeight{k} = v) has
            %   been seen to crash MATLAB R2024b when a timer runs during it.
            %   V is in design pixels: it is scaled to the window (see SCALETO).
            raman.app.ui.Theme.setTrack(g, "RowHeight", k, v);
        end

        function setCol(g, k, v)
            %SETCOL  One column width of grid G, the same way as SETROW.
            raman.app.ui.Theme.setTrack(g, "ColumnWidth", k, v);
        end

        function v = cell(g, prop, k)
            %CELL  One entry of a grid's RowHeight or ColumnWidth, read safely,
            %   in design pixels (what was asked for, before the window's scale).
            c = g.(prop); v = c{k};
            st = getappdata(g, "UIBase");
            if isstruct(st) && isfield(st, prop) && numel(st.(prop).set) == numel(c) && ...
                    isequal(c{k}, st.(prop).set{k})
                v = st.(prop).base{k};
            end
        end

        % ---- one scale for the whole window ------------------------------
        %   The interface is laid out in design pixels for a 1360 x 830
        %   window. Every fixed size: grid rows and columns, padding, gaps
        %      and every font is multiplied by one factor that follows the
        %   window: smaller on a laptop, larger on a big screen, changing
        %   continuously as the window is resized. Sizes the code sets later
        %   are taken as design pixels and scaled too.

        function s = scaleFor(f)
            %SCALEFOR  The scale that suits window F as it is now.
            p = f.Position;
            s = min(p(3) / 1360, p(4) / 830);
            s = min(max(s, 0.72), 1.6);
            % In steps of 0.05, and 1 near the design size: a window a little
            % off it is drawn as designed, and a small resize changes nothing
            % (laying every grid out again is not free).
            s = round(s * 20) / 20;
            if abs(s - 1) < 0.06, s = 1; end
        end

        function s = scaleOf(h)
            %SCALEOF  The scale H's window is drawn at now (1 until rescaled).
            s = 1;
            f = ancestor(h, "figure");
            if ~isempty(f) && isappdata(f, "UIScale"), s = getappdata(f, "UIScale"); end
        end

        function fitWindow(f, g)
            %FITWINDOW  A small dialog F exactly as tall as its grid G's rows
            %   (a hidden row counts nothing, a 'fit' row one line), its top
            %   edge where it was: no empty band under the buttons.
            rows = g.RowHeight; h = g.Padding(2) + g.Padding(4); used = 0;
            for i = 1:numel(rows)
                r = rows{i};
                if isnumeric(r)
                    v = r;
                else
                    kids = findobj(g.Children, "flat", "Visible", "on");
                    kids = kids(arrayfun(@(c) any(c.Layout.Row == i), kids));
                    v = 20 * ~isempty(kids);
                end
                h = h + v; used = used + (v > 0);
            end
            h = h + g.RowSpacing * max(used - 1, 0) + 4;
            p = f.Position;
            f.Position = [p(1), p(2) + p(4) - h, p(3), h];
        end

        function fs = fontScaleOf(h)
            %FONTSCALEOF  The scale H's window draws its fonts at. Fonts move
            %   in steps of 1/8 (redrawing every control's text is slow, and
            %   a step is too small to see), the layout continuously.
            fs = 1;
            f = ancestor(h, "figure");
            if ~isempty(f) && isappdata(f, "UIFontScale"), fs = getappdata(f, "UIFontScale"); end
        end

        function rescale(f)
            %RESCALE  Scale window F to its size (SCALEFOR), if that changed:
            %   the layout at once; the fonts, when they cross a step, on
            %   what is on screen at once and the rest a moment later.
            %   Panels listed in F's appdata "UIScaleDefer" (a window's
            %   stages) are the "rest" while hidden.
            if isempty(f) || ~isvalid(f), return, end
            s = raman.app.ui.Theme.scaleFor(f);
            if isappdata(f, "UIScale") && abs(getappdata(f, "UIScale") - s) < 0.01, return, end
            setappdata(f, "UIScale", s);
            fs = round(s * 8) / 8;
            G = findall(f, "Type", "uigridlayout");
            for k = 1:numel(G), raman.app.ui.Theme.scaleGrid(G(k), s); end
            raman.app.ui.Theme.zoomHtml(f, s);
            if fs == raman.app.ui.Theme.fontScaleOf(f), return, end
            setappdata(f, "UIFontScale", fs);
            later = gobjects(1, 0);
            if isappdata(f, "UIScaleDefer")
                D = getappdata(f, "UIScaleDefer");
                later = D(isgraphics(D) & arrayfun(@(p) p.Visible == "off", D));
            end
            O = raman.app.ui.Theme.fontObjects(f);
            if ~isempty(later)
                % Leave out what the hidden panels hold (marked, then kept).
                L = raman.app.ui.Theme.fontObjects(later);
                for k = 1:numel(L), setappdata(L(k), "UILater", true); end
                O = O(~arrayfun(@(o) isappdata(o, "UILater"), O));
                for k = 1:numel(L), rmappdata(L(k), "UILater"); end
            end
            raman.app.ui.Theme.scaleFonts(O, fs);
            setappdata(f, "UIScalePending", later);
            raman.app.ui.Theme.scaleLater(f);
        end

        function scaleLater(f)
            %SCALELATER  The hidden panels' fonts, one panel a tick, in the
            %   background (a panel shown first catches up in SCALETO).
            if ~isvalid(f) || ~isappdata(f, "UIScalePending"), return, end
            P = getappdata(f, "UIScalePending");
            P = P(isgraphics(P));
            if isempty(P), return, end
            t = timer(StartDelay=0.4, ExecutionMode="singleShot", ...
                TimerFcn=@(~,~) step(), StopFcn=@(src,~) delete(src));
            start(t);
            function step()
                if ~isvalid(f), return, end
                P = getappdata(f, "UIScalePending"); P = P(isgraphics(P));
                if isempty(P), return, end
                try
                    raman.app.ui.Theme.scaleFonts(raman.app.ui.Theme.fontObjects(P(1)), ...
                        raman.app.ui.Theme.fontScaleOf(f));
                catch
                end
                setappdata(f, "UIScalePending", P(2:end));
                raman.app.ui.Theme.scaleLater(f);
            end
        end

        function scaleTo(root, s)
            %SCALETO  Every grid under ROOT at scale S, and every font at
            %   the window's font scale. Quick when nothing has changed:
            %   only what differs is set.
            G = findall(root, "Type", "uigridlayout");
            for k = 1:numel(G), raman.app.ui.Theme.scaleGrid(G(k), s); end
            raman.app.ui.Theme.scaleFonts(raman.app.ui.Theme.fontObjects(root), ...
                raman.app.ui.Theme.fontScaleOf(root(1)));
        end

        function O = fontObjects(roots)
            %FONTOBJECTS  The app's own controls and axes under ROOTS (not
            %   the text drawn inside a plot).
            O = gobjects(0, 1);
            for r = reshape(roots, 1, [])
                o = findall(r, "-property", "FontSize");
                O = [O; o(arrayfun(@(x) startsWith(class(x), "matlab.ui."), o))]; %#ok<AGROW>
            end
        end

        function scaleFonts(O, fs)
            %SCALEFONTS  Each object's font at FS times its design size. A
            %   font the code has set since the last scaling is the new
            %   design size.
            for k = 1:numel(O)
                o = O(k);
                if ~isvalid(o), continue, end
                b = getappdata(o, "UIFont");
                cur = o.FontSize;
                if isempty(b) || cur ~= b(2), base = cur; else, base = b(1); end
                new = base * fs;
                if new ~= cur, o.FontSize = new; end
                setappdata(o, "UIFont", [base new]);
            end
        end

        function scaleGrid(g, s)
            %SCALEGRID  One grid's tracks, padding and gaps at scale S. An
            %   entry still as it was last scaled keeps its design size; one
            %   the code has changed since is taken as the new design size.
            st = getappdata(g, "UIBase");
            if ~isstruct(st), st = struct(); end
            for prop = ["RowHeight" "ColumnWidth"]
                cur = g.(prop);
                if isfield(st, prop) && numel(st.(prop).set) == numel(cur)
                    base = st.(prop).base; set = st.(prop).set;
                    for i = 1:numel(cur)
                        if ~isequal(cur{i}, set{i}), base{i} = cur{i}; end
                    end
                else
                    base = cur;
                end
                new = base;
                for i = 1:numel(new)
                    if isnumeric(new{i}), new{i} = new{i} * s; end
                end
                if ~isequal(new, cur), g.(prop) = new; end
                st.(prop) = struct('base', {base}, 'set', {new});
            end
            for prop = ["Padding" "RowSpacing" "ColumnSpacing"]
                cur = g.(prop);
                if isfield(st, prop) && isequal(cur, st.(prop).set)
                    base = st.(prop).base;
                else
                    base = cur;
                end
                new = base * s;
                if ~isequal(new, cur), g.(prop) = new; end
                st.(prop) = struct('base', base, 'set', new);
            end
            setappdata(g, "UIBase", st);
        end

        function setTrack(g, prop, k, v)
            %SETTRACK  Entry K of a grid's RowHeight or ColumnWidth to V
            %   design pixels, drawn at the window's scale.
            s = raman.app.ui.Theme.scaleOf(g);
            c = g.(prop);
            nv = v;
            if isnumeric(v), nv = v * s; end
            st = getappdata(g, "UIBase");
            if ~isstruct(st), st = struct(); end
            if ~isfield(st, prop)
                % Never scaled: the rest are design sizes, drawn as they are
                % until the next SCALETO scales them.
                st.(prop) = struct('base', {c}, 'set', {c});
            elseif numel(st.(prop).set) ~= numel(c)
                % Scaled, then tracks were added or taken away: the rest as
                % drawn, taken back to design sizes.
                base = c;
                for i = 1:numel(base)
                    if isnumeric(base{i}), base{i} = base{i} / s; end
                end
                st.(prop) = struct('base', {base}, 'set', {c});
            end
            c{k} = nv;
            st.(prop).base{k} = v;
            st.(prop).set{k} = nv;
            g.(prop) = c;
            setappdata(g, "UIBase", st);
        end

        function quiet(label, target)
            %QUIET  Take an explanatory sentence off the panel: the label is
            %   hidden and its row closed up (its place in the grid is kept,
            %   so nothing placed after it moves), and the words go to
            %   TARGET's tooltip, if one is given. Help has them too.
            if nargin >= 2 && ~isempty(target) && isprop(target, "Tooltip")
                tip = string(target.Tooltip);
                txt = strjoin(string(label.Text), " ");
                if strlength(tip) > 0, txt = tip + newline + txt; end
                target.Tooltip = txt;
            end
            label.Visible = "off";
            g = label.Parent;
            if isa(g, "matlab.ui.container.GridLayout") && isscalar(label.Layout.Row)
                raman.app.ui.Theme.setRow(g, label.Layout.Row, 0);
            end
        end

        function w = plural(n, one, many)
            %PLURAL  ONE when N is 1, MANY otherwise: "1 spectrum", "7 spectra".
            if n == 1, w = string(one); else, w = string(many); end
        end

        function f = font()
            %FONT  The interface typeface.
            if ispc, f = "Segoe UI"; elseif ismac, f = "Helvetica Neue"; else, f = "Helvetica"; end
        end

        function refitSoon(f, opts)
            %REFITSOON  Lay window F out afresh once a resize has settled
            %   (REFIT). A burst of resizes, a drag on the window's edge,
            %   makes one refit, Delay seconds after the last. Scale=true
            %   also scales the whole window to its new size (RESCALE).
            arguments
                f
                opts.Delay (1,1) double = 0.25
                opts.Scale (1,1) logical = false
            end
            if isempty(f) || ~isvalid(f), return, end
            t = getappdata(f, "RefitTimer");
            if ~isempty(t) && isvalid(t), stop(t); delete(t); end
            t = timer(StartDelay=opts.Delay, ExecutionMode="singleShot", ...
                TimerFcn=@(~,~) raman.app.ui.Theme.refit(f, opts.Scale), ...
                StopFcn=@(src,~) delete(src));
            setappdata(f, "RefitTimer", t);
            start(t);
        end

        function refit(f, scale)
            %REFIT  Make every plot in window F fill its place again.
            %   MATLAB leaves an axes with a colour bar at its old size when
            %   the window grows or shrinks: the top runs off and a blank
            %   band is left below (or it spills over the controls). Nudging
            %   the window's top grid by a pixel and back has it lay every
            %   child out afresh, at the size the window is now. SCALE: the
            %   whole window is first scaled to that size (RESCALE).
            if isempty(f) || ~isvalid(f), return, end
            if nargin > 1 && scale
                try, raman.app.ui.Theme.rescale(f); catch, end
            end
            g = findobj(f, "-depth", 1, Type="uigridlayout");
            if isempty(g), return, end
            drawnow
            for k = 1:numel(g)
                p = g(k).Padding;
                g(k).Padding = p + [0 0 0 1];
            end
            drawnow
            for k = 1:numel(g)
                if isvalid(g(k)), g(k).Padding = g(k).Padding - [0 0 0 1]; end
            end
        end

        function cssSoon(f, delay)
            %CSSSOON  CSS, a moment from now, when the page has settled.
            if nargin < 2, delay = 0.6; end
            if ~usejava("desktop"), return, end      % a batch run: no screen
            t = timer(StartDelay=delay, ExecutionMode="singleShot", ...
                TimerFcn=@(~,~) raman.app.ui.Theme.css(f), ...
                StopFcn=@(src,~) delete(src));
            start(t);
        end

        function ok = css(f)
            %CSS  The look MATLAB's properties cannot give, for a whole window.
            %
            %   A uifigure is a web page. One stylesheet, added to it, gives
            %   every native control the same shape as the application's own
            %   HTML parts (the tiles, the tables): rounded corners, a soft
            %   blue-grey border that turns blue under the pointer, a focus
            %   ring on the field being typed in, rounded cards and tables,
            %   light tab headers. Colours stay with the properties (APPLY).
            %   This reaches inside MATLAB's window, which MathWorks does not
            %   document; if that ever changes, the window simply keeps
            %   MATLAB's own look; nothing fails.
            ok = false;
            if ~isa(f, "matlab.ui.Figure") || ~isvalid(f), return, end
            if ~usejava("desktop") && ~isappdata(groot, "RamanForceCss"), return, end
            ws = warning("off", "all");
            restore = onCleanup(@() warning(ws));
            try
                w = struct(struct(struct(f).Controller).PlatformHost).CEF;
                % Only a panel that draws a border is a card and gets rounded
                % corners; a borderless one (the rail, a plain container) is
                % marked flat, now, and as panels are added later.
                js = sprintf(['(function(){var s=document.getElementById("ramanTheme");' ...
                    'if(!s){s=document.createElement("style");s.id="ramanTheme";' ...
                    'document.head.appendChild(s);} s.textContent=%s;' ...
                    'function mark(){document.querySelectorAll(".gbtPanel:not(.rsChecked)").forEach(function(p){' ...
                    ' var b=p.querySelector(":scope > .gbtPanelBorder, :scope .gbtPanelBorder");' ...
                    ' var w=b?parseFloat(getComputedStyle(b).borderTopWidth):0;' ...
                    ' if(!(w>0)||getComputedStyle(b).borderTopStyle==="none") p.classList.add("rsFlat");' ...
                    ' p.classList.add("rsChecked");});}' ...
                    'mark(); if(!window.rsObs){window.rsObs=new MutationObserver(function(){' ...
                    ' clearTimeout(window.rsT); window.rsT=setTimeout(mark,60);});' ...
                    ' window.rsObs.observe(document.body,{childList:true,subtree:true});}' ...
                    'return "ok";})()'], ...
                    jsonencode(raman.app.ui.Theme.stylesheet()));
                % At most 3 s: a page still being built may not answer, and
                % MATLAB waits for the answer (it once hung a test run).
                ok = contains(string(w.executeJS(js, 3)), "ok");
            catch
            end
        end

        function ok = zoomHtml(f, z)
            %ZOOMHTML  The app's HTML parts (the rail, lists, tiles, tables,
            %   the report page) in window F drawn at zoom Z, to match the
            %   window's scale (RESCALE): each is a frame in the page, and
            %   its contents are zoomed, now, and every frame made or
            %   reloaded later. Undocumented, like CSS; fails quietly.
            ok = false;
            if ~isa(f, "matlab.ui.Figure") || ~isvalid(f), return, end
            if ~usejava("desktop") && ~isappdata(groot, "RamanForceCss"), return, end
            ws = warning("off", "all");
            restore = onCleanup(@() warning(ws));
            try
                w = struct(struct(struct(f).Controller).PlatformHost).CEF;
                js = sprintf(['(function(){window.rsZoom=%.4f;' ...
                    'function apply(){document.querySelectorAll("iframe").forEach(function(i){' ...
                    ' try{var e=i.contentDocument&&i.contentDocument.documentElement;' ...
                    '  if(e&&e.style.zoom!=String(window.rsZoom)) e.style.zoom=window.rsZoom;}catch(x){}});}' ...
                    'apply(); if(!window.rsZoomT) window.rsZoomT=setInterval(apply,500);' ...
                    'return "ok";})()'], z);
                ok = contains(string(w.executeJS(js, 3)), "ok");
            catch
            end
        end

        function s = stylesheet()
            %STYLESHEET  The rules CSS adds (see CSS).
            c = raman.app.ui.Theme.colors();
            H = @raman.app.ui.Theme.hex;
            line = H(c.Line); soft = H(c.Soft); acc = H(c.Accent); accD = H(c.AccentDark);
            tint = H(c.Tint); sub = H(c.Sub); txt = H(c.Text); mut = H(c.Muted); inp = H(c.Input);
            card = H(c.Card);
            hair = H(0.55 * c.Card + 0.45 * c.Soft);      % a row's hairline
            accRGB = sprintf("%d, %d, %d", round(255 * c.Accent));
            s = strjoin([ ...
                % buttons: rounded, a soft border, blue under the pointer
                ".mwPushButton,.vc-statebutton,[class*=mwToggleButton],[class*=mwStateButton]{" + ...
                    "border-radius:7px!important;border:1px solid " + line + "!important;" + ...
                    "box-shadow:none!important;transition:border-color .12s,box-shadow .12s}"
                ".mwPushButton:hover,[class*=mwStateButton]:hover{border-color:" + acc + "!important;" + ...
                    "box-shadow:0 1px 3px rgba(30,50,90,.12)!important}"
                ".mwPushButton[style*=""" + accRGB + """]{border-color:" + accD + "!important}"
                % inputs: the same shape, a focus ring
                % Every box you type in or choose from has one shape: text,
                % numbers (MATLAB draws those with an older widget, the
                % vc-numberField), drop-downs, spinners, lists.
                ".mwTextField,.mwComboBox,.vc-numberField,[class*=mwListBox],[class*=mwTextArea]{" + ...
                    "border-radius:7px!important;border:1px solid " + line + "!important;" + ...
                    "background-color:" + inp + "!important;transition:border-color .12s,box-shadow .12s}"
                ".mwTextField:focus-within,.mwComboBox:focus-within,.vc-numberField:focus-within," + ...
                    ".vc-numberField.dijitFocused,[class*=mwTextArea]:focus-within{" + ...
                    "border-color:" + acc + "!important;box-shadow:0 0 0 3px rgba(" + accRGB + ",.16)!important}"
                ".mwComboBox:hover,.mwTextField:hover,.vc-numberField:hover{border-color:" + mut + "!important}"
                ".vc-numberField .dijitInputField,.vc-numberField input{background-color:transparent!important}"
                % a drop-down is one box: no box inside it, no boxed arrow,
                % a thin chevron
                ".mwComboBox .mwTextField,.mwComboBox .mwTextField:hover,.mwComboBox .mwTextField:focus-within{" + ...
                    "border:none!important;border-radius:0!important;box-shadow:none!important;" + ...
                    "background-color:transparent!important}"
                ".mwComboBox .mwArrowContainerNode{background-color:transparent!important;border:none!important}"
                ".mwComboBox .mwArrowNode{border-style:solid!important;border-color:" + mut + "!important;" + ...
                    "border-width:0 1.6px 1.6px 0!important;width:6px!important;height:6px!important;" + ...
                    "transform:translateY(-2px) rotate(45deg);box-sizing:border-box!important}"
                ".mwComboBox:hover .mwArrowNode{border-color:" + acc + "!important}"
                % spinner: the number and its two steps read as one control
                ".mwSpinner .mwTextField{border-radius:7px 0 0 7px!important;border-right:none!important}"
                ".mwIncrementButtonWrapper,.mwDecrementButtonWrapper{border-color:" + line + "!important;" + ...
                    "background-color:" + inp + "!important}"
                ".mwIncrementButtonWrapper{border-radius:0 7px 0 0!important}"
                ".mwDecrementButtonWrapper{border-radius:0 0 7px 0!important}"
                ".mwIncrementButtonWrapper:hover,.mwDecrementButtonWrapper:hover{background-color:" + tint + "!important}"
                % lists: the selection in the accent's tint
                ".mwListItemSelected{background-color:" + tint + "!important;color:" + txt + "!important}"
                % cards and panels
                ".gbtPanel:not(.rsFlat) > .gbtPanelBorder,.gbtPanel:not(.rsFlat) .gbtPanelBorder{" + ...
                    "border-color:" + soft + "!important;border-radius:9px!important}"
                ".gbtPanel:not(.rsFlat){border-radius:9px}"
                ".gbtPanel.rsFlat,.gbtPanel.rsFlat .gbtPanelBorder{border-radius:0!important}"
                % tabs
                ".gbtTabGroupBorder,.topTabContentWrapper{border-color:" + soft + "!important}"
                ".mwTabContainer .tabBar{background-color:" + card + "!important;border-color:" + soft + "!important}"
                ".mwTabContainer .tab{border-color:" + soft + "!important;border-radius:7px 7px 0 0!important;" + ...
                    "background-color:" + sub + "!important}"
                ".mwTabContainer .tab .mwTabLabel{color:" + mut + "!important}"
                ".mwTabContainer .checkedTab{background-color:" + card + "!important}"
                ".mwTabContainer .checkedTab .mwTabLabel{color:" + txt + "!important;font-weight:600}"
                % tables
                % A table has no frame of its own: the card around it is the
                % frame, and the shaded header row starts it.
                "[class*=mw-table-outer-wrapper]{border:none!important;border-radius:0!important;" + ...
                    "overflow:hidden}"
                "[class*=header-cell],[class*=mw-table-header] th,.mw-table-header-thead th,.mw-table-header-thead td{" + ...
                    "background-color:" + sub + "!important;color:" + mut + "!important;font-weight:600!important}"
                "[class*=mw-table-outer-wrapper],.mw-table-component{background-color:" + card + "!important}"
                % the header's strip over the scroll bar: the header's colour
                ".mw-table-header-wrapper{background-color:" + sub + "!important}"
                % the box MATLAB puts in the header's corner above a vertical
                % scroll bar: it carried its own grey and a dark frame
                ".mw-table-top-right-affordance{background-color:" + sub + "!important;" + ...
                    "border:none!important;border-bottom:1px solid " + soft + "!important}"
                ".mw-table-tbody-row-header{background-color:" + sub + "!important;color:" + mut + "!important}"
                % No grid: rows run on, parted by a hairline; columns by space.
                % The header keeps a faint divider, where a column is resized.
                ".mw-table-cell,[class*=mw-table] td{border-left:hidden!important;" + ...
                    "border-right:hidden!important;border-top:none!important;" + ...
                    "border-bottom:1px solid " + hair + "!important}"
                ".mw-table-header-column,.mw-table-header-thead th{border-left-color:" + hair + "!important;" + ...
                    "border-right-color:transparent!important;border-top-color:transparent!important;" + ...
                    "border-bottom:1px solid " + soft + "!important}"
                ".mw-table-no-left-border{border-left-color:transparent!important}"
                % scroll bars
                raman.app.ui.Theme.scrollCss()
                % tick boxes
                ".mwCheckBoxRadioIconNode{border-radius:4px!important;border-color:" + mut + "!important;" + ...
                    "background-color:" + inp + "!important}"
                ], newline);
            if raman.app.ui.Theme.resolved() ~= "light"
                % Dark or sepia: MATLAB's own light surfaces inside controls (menus of
                % a drop-down, a table's cells, a tree) follow too.
                s = s + newline + strjoin([ ...
                    "body,.figureContainerNode{background-color:" + H(c.Workspace) + "!important}"
                    "[class*=mw-table] td,[class*=mw-table] .mw-default-row{background-color:" + card + "!important;color:" + txt + "!important}"
                    ".dijitMenu,.dijitComboBoxMenu,.mwComboBoxMenu,[class*=dropdownmenu]{background-color:" + card + "!important;color:" + txt + "!important;border-color:" + line + "!important}"
                    ".dijitMenuItemHover,.dijitMenuItemSelected{background-color:" + tint + "!important}"
                    ".mwTreeNode,.mwTreeNode *{color:" + txt + "!important}"
                    "input,textarea{color:" + txt + "!important;background-color:" + inp + "!important}"
                    ], newline);
            end
        end

        function apply(root)
            %APPLY  Style every component under ROOT by its kind.
            c = raman.app.ui.Theme.colors();
            fn = raman.app.ui.Theme.font();
            if isa(root, "matlab.ui.Figure")
                raman.app.ui.Theme.claim(root);
                root.Color = c.Workspace;
                % The stylesheet, once the window is up and has settled,
                % from a timer, so building a window never waits on its page.
                if root.Visible == "on", raman.app.ui.Theme.cssSoon(root); end
            end
            h = findall(root);
            for i = 1:numel(h)
                o = h(i);
                if isprop(o, "Tag") && o.Tag == "themeSkip", continue, end
                try
                    raman.app.ui.Theme.styleOne(o, c, fn);
                catch
                    % a component that refuses a property keeps its own
                end
            end
        end

        function applySoon(f)
            %APPLYSOON  Style a window once whoever is building it has finished.
            %   A dialog is registered when it is created, before its contents
            %   exist; a single-shot timer styles it a moment later, after the
            %   code building it has returned. One call, in RamanApp.own,
            %   covers every dialog the application opens.
            if ~isgraphics(f), return, end
            raman.app.ui.Theme.claim(f);
            f.Color = raman.app.ui.Theme.colors().Workspace;
            % How long a dialog takes to build is not known in advance, so it
            % is watched: once its contents stop changing between two looks,
            % it is finished, and it is styled then. Gives up after 10 s.
            t = timer(StartDelay=0.3, Period=0.3, TasksToExecute=33, ...
                ExecutionMode="fixedSpacing", UserData=-1, ...
                TimerFcn=@(src,~) styleWhenBuilt(src, f), ...
                StopFcn=@(src,~) delete(src));
            start(t);
            function styleWhenBuilt(tm, fig)
                % The window may close at any moment, even mid-styling: then
                % there is nothing left to style, and nothing to report.
                try
                    if ~isgraphics(fig), stop(tm); return, end
                    n = numel(findall(fig));
                    if n > 1 && n == tm.UserData
                        raman.app.ui.Theme.apply(fig);
                        stop(tm);
                    else
                        tm.UserData = n;
                    end
                catch
                    try, stop(tm); catch, end
                end
            end
        end

        function styleOne(o, c, fn)
            %STYLEONE  One component.
            if isprop(o, "FontName"), o.FontName = fn; end
            if raman.app.ui.Theme.resolved() ~= "light", raman.app.ui.Theme.darken(o, c); end
            switch class(o)
                case "matlab.ui.container.Panel"
                    if strlength(string(o.Title)) > 0
                        % A titled panel is a card: white, a hairline border,
                        % and a title that reads as a heading.
                        o.FontWeight = "bold"; o.FontSize = 12;
                        o.ForegroundColor = c.Text;
                        if isprop(o, "BorderColor"), o.BorderColor = c.Border; end
                        if all(o.BackgroundColor > 0.97)
                            o.BackgroundColor = c.Card;
                        end
                    elseif o.BorderType == "none" && all(abs(o.BackgroundColor - 0.96) < 0.02)
                        o.BackgroundColor = c.Workspace;
                    end
                case "matlab.ui.control.Button"
                    if o.Tag == "rail", return, end
                    bold = o.FontWeight == "bold";
                    if bold
                        % The primary action of its panel.
                        o.BackgroundColor = c.Accent;
                        o.FontColor = [1 1 1];
                    else
                        o.BackgroundColor = c.Button;
                        o.FontColor = c.Text;
                    end
                    % Its icon, by what it says (Theme.buttonIcons), white on
                    % an accent button. A button given its own icon keeps it.
                    m = raman.app.ui.Theme.buttonIcons();
                    t = char(strtrim(string(o.Text)));
                    if isKey(m, t) && (isempty(o.Icon) || contains(string(o.Icon), ...
                            filesep + "icons" + filesep))
                        v = "ink"; if bold, v = "on"; end
                        f = raman.app.ui.Theme.icon(m(t), v);
                        if strlength(f) > 0, o.Icon = f; o.IconAlignment = "left"; end
                    end
                case "matlab.ui.control.StateButton"
                    o.BackgroundColor = c.Button;
                    o.FontColor = c.Text;
                case {"matlab.ui.control.UIAxes"}
                    o.FontName = fn;
                    if raman.app.ui.Theme.isDark(), o.Color = c.Card; end
                    o.XColor = c.Muted; o.YColor = c.Muted;
                    o.GridColor = c.Grid; o.GridAlpha = 1;
                    o.Title.Color = c.Text;
                    o.Title.FontWeight = "bold";
                case "matlab.ui.control.Table"
                    o.FontSize = 12;
                    % As tall as its data, wherever that can be done
                    % (raman.app.ui.TableFit): every table, once.
                    if ~isappdata(o, "TableFit")
                        try, raman.app.ui.TableFit.attach(o); catch, end
                    end
                    % One stripe, the same in every table.
                    if size(o.BackgroundColor, 1) <= 2 && all(o.BackgroundColor(:) > 0.9)
                        o.BackgroundColor = [c.Card; c.Sub];
                        if isprop(o, "ForegroundColor"), o.ForegroundColor = c.Text; end
                    end
                case {"matlab.ui.control.DropDown", "matlab.ui.control.EditField", ...
                      "matlab.ui.control.NumericEditField", "matlab.ui.control.Spinner", ...
                      "matlab.ui.control.ListBox", "matlab.ui.control.TextArea"}
                    % Every input looks the same: white on the white card,
                    % its border marking it out (MATLAB draws drop-downs grey
                    % and fields white). A colour set on purpose is kept.
                    if all(o.BackgroundColor > 0.9) || isequal(o.BackgroundColor, c.Card)
                        o.BackgroundColor = c.Input;
                    end
                    if isprop(o, "FontColor") && all(abs(o.FontColor) < 0.01)
                        o.FontColor = c.Text;
                    end
                case "matlab.ui.container.Tab"
                    % A tab's page is a card: white, like every other card,
                    % not MATLAB's grey.
                    o.BackgroundColor = c.Card;
                case "matlab.ui.container.GridLayout"
                    % Compact: MATLAB's default 10 px of padding and spacing,
                    % wherever a grid was not given its own, comes down to
                    % the design's 6 / 8. One place, every window.
                    if isequal(o.Padding, [10 10 10 10]), o.Padding = [6 6 6 6]; end
                    if isequal(o.RowSpacing, 10), o.RowSpacing = 6; end
                    if isequal(o.ColumnSpacing, 10), o.ColumnSpacing = 8; end
                    if all(abs(o.BackgroundColor - 0.94) < 0.011)
                        % MATLAB's default grey shows as a grey patch on a
                        % white card; take the card's colour instead.
                        p = o.Parent;
                        if isa(p, "matlab.ui.container.Tab")
                            o.BackgroundColor = c.Card;      % the tab is made white too
                        elseif isprop(p, "BackgroundColor")
                            o.BackgroundColor = p.BackgroundColor;
                        end
                    end
            end
        end

        function darken(o, c)
            %DARKEN  The dark theme for code that wrote light colours in by
            %   hand: white surfaces become cards (or the inside of a field),
            %   light-grey ones the workspace, near-black text the text colour
            %   and grey text the muted one. Coloured text: a warning, a
            %   link, keeps its colour.
            light = @(v) isnumeric(v) && numel(v) == 3 && all(v > 0.9);
            greyish = @(v) isnumeric(v) && numel(v) == 3 && (max(v) - min(v)) < 0.16;
            if isprop(o, "BackgroundColor")
                v = o.BackgroundColor;
                if light(v)
                    if all(v > 0.985), o.BackgroundColor = c.Card;
                    else, o.BackgroundColor = c.Workspace; end
                end
            end
            for p = ["FontColor" "ForegroundColor"]
                if isprop(o, p)
                    v = o.(p);
                    if isnumeric(v) && numel(v) == 3 && greyish(v) && mean(v) < 0.6
                        if mean(v) < 0.3, o.(p) = c.Text; else, o.(p) = c.Muted; end
                    elseif isnumeric(v) && numel(v) == 3 && mean(v) < 0.5 && v(3) > v(1)
                        o.(p) = c.AccentDark;          % a dark blue heading: the light blue
                    end
                end
            end
            if isa(o, "matlab.ui.container.Tree") || isa(o, "matlab.ui.container.CheckBoxTree")
                o.BackgroundColor = c.Input; o.FontColor = c.Text;
            end
        end
    end
end
