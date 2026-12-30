classdef FiguresStage < raman.app.Stage
%FIGURESSTAGE  Stage 6: build a figure step by step, and export it.
%
%   The left side asks five questions, one tab each:
%     Data           what to plot: spectra, peak parameters, one fit, the
%                    Physics plot, or your own script
%     Layout         how: all on one plot, stacked, one panel each, colour map
%     Style          font, colours, lines, markers, transparency, ticks, grid
%     Text & axes    title, axis labels, legend, colour bar, limits, log axes
%     Export         size, resolution, formats; pop out; copy
%   and the preview on the right redraws as each answer changes. The drawing
%   itself is raman.figures.studio, so the preview, the pop-out and the file
%   are the same picture.
%
%   See also RamanApp, raman.app.Stage, raman.figures.studio

    properties (Constant)
        % A template keeps these: every setting of the Style tab, and the size.
        TEMPLATE_KEYS = ["figFont" "figFontSize" "figFontColor" "figBoldTitle" "figBoldNums" ...
            "figLineW" "figLineStyle" "figMarker" "figMarkerSize" "figMarkerFace" ...
            "figMarkerFaceColor" "figMarkerEdge" "figMarkerEdgeColor" "figAlpha" "figErr" ...
            "figCap" "figColorMode" "figCmap" "figColor" "figFill" "figFillAlpha" ...
            "figFillMode" "figFillColor" "figFitColor" "figDataColor" "figCompStyle" ...
            "figResStyle" "figResColor" "figAxesW" "figTickDir" "figTickLen" "figMinor" ...
            "figBox" "figGrid" "figBg" "figPlotBg" "figSize" "figW" "figH"]
        MINE = "Template: "                 % how a saved template is listed
        FORGET = "Remove a template..."
        KINDS = ["spectra" "peaks" "fit" "physics" "script" "combine"]
        KIND_LABELS = ["Spectra" "Peak parameters against a variable" ...
            "One fit with its components" "A plot from Physics or Peaks, as on screen" ...
            "Your own script" "Combine saved figures (panels, insets)"]
        % Layouts, by what they do, for each kind.
        LAYOUTS = struct( ...
            'spectra', {{"overlay" "stack" "subplots" "heatmap"; ...
                         "All on one plot" "Stacked, one above the other" ...
                         "One panel each" "Colour map (intensity vs variable)"}}, ...
            'peaks',   {{"overlay" "stack" "subplots"; ...
                         "All on one plot" "Stacked, one above the other" "One panel each"}}, ...
            'fit',     {{"fit"; "Data, fit, components and residual"}}, ...
            'physics', {{"copy"; "As drawn on screen"}}, ...
            'script',  {{"script"; "As your script draws it"}}, ...
            'combine', {{"row" "column" "grid"; "Side by side" "One above the other" "A grid"}})
        LAYOUT_HELP = struct( ...
            'overlay',  "Every trace on the same axes, coloured by the variable.", ...
            'stack',    "Each trace lifted above the one before: the classic " + ...
                        "temperature series. Set the gap below, or leave it on auto.", ...
            'subplots', "A grid of small panels, one per trace, sharing the x axis.", ...
            'heatmap',  "Intensity as colour: Raman shift across, the variable " + ...
                        "(temperature, field...) up.", ...
            'fit',      "The data as points, the fit as a line, each component " + ...
                        "dashed, and the residual underneath.", ...
            'copy',     "The plot exactly as the Physics (or Peaks) stage shows " + ...
                        "it, restyled with your font, sizes and colours.", ...
            'script',   "Whatever your code draws. Font, ticks and labels from " + ...
                        "the Style and Text tabs are applied after it runs.", ...
            'row',      "The panels side by side, (a), (b), ...; insets in a corner " + ...
                        "of the panel they belong to.", ...
            'column',   "The panels one above the other, (a), (b), ...; insets in " + ...
                        "a corner of their panel.", ...
            'grid',     "The panels in a grid, (a), (b), ...; insets in a corner of " + ...
                        "their panel.")
        % The parts of a figure the Any property tab can reach (see
        % raman.figures.studio, partsOf).
        PARTS = ["axes" "lines" "error bars" "fills" "text" "legend" "colour bar" ...
                 "title" "x label" "y label" "x axis" "y axis" "layout" "figure"]
        FONTS =["Arial" "Helvetica" "Calibri" "Times New Roman" "Cambria" ...
                 "Garamond" "Georgia" "Palatino Linotype" "Courier New" "Consolas"]
        SIZES = struct('Name', {"Journal, one column", "Journal, 1.5 columns", ...
            "Journal, two columns", "Slide", "Poster", "Custom"}, ...
            'WH', {[8.5 6.5], [12 8.5], [17.8 11], [25 14], [30 22], []})
    end

    properties (SetAccess = private)
        % Shapes drawn on the figure, in data units: an arrow from (x1, y1)
        % to (x2, y2), a line, or the box a rectangle or ellipse fills.
        Shapes = struct('type', {}, 'x1', {}, 'y1', {}, 'x2', {}, 'y2', {}, 'color', {}, ...
            'width', {}, 'style', {}, 'fill', {})
    end

    properties (Access = private)
        Host                % the preview panel the studio draws into
        Parts = struct()    % the Data tab's panel for each kind
        % Labels and legends dragged in the preview: tag and position, kept
        % in the figure's description so redraws and exports keep them
        Moved = struct('tag', {}, 'pos', {})
        % Text boxes added on the figure (Text in the preview's header):
        % what they say and where, in data units, drawn in the preview and
        % in every export the same way.
        Notes = struct('text', {}, 'pos', {}, 'box', {}, 'angle', {})
        ShapeDrag = []          % a shape being dragged
        ShapeButton = []        % the preview's Shape tool
        % What the preview shows now: coming back to the stage with nothing
        % changed does not draw it all again.
        DrawnSpec = []
        DeferDraw (1,1) logical = false
    end

    methods
        function obj = FiguresStage(app)
            obj@raman.app.Stage(app);
        end

        function build(obj)
            %BUILD  The Figures workspace (GUI/UX redesign v2): the six tabs as
            %   pills across the top; the tab's settings and Draw / Pop out /
            %   Save figure on the left; the preview on the right.
            outer = uigridlayout(obj.App.Panels.figures, [2 1], Padding=[0 0 0 0], RowSpacing=6);
            outer.RowHeight = {40, '1x'};
            g = uigridlayout(outer, [1 2]);
            g.Layout.Row = 2;
            g.ColumnWidth = {420, '1x'};
            obj.App.split(g, 420);       % gives way on a small screen
            g.Padding = [0 0 0 0];
            g.ColumnSpacing = 8;

            left = raman.app.ui.Card(g, "Figure", App=obj.App).Body;
            lg = uigridlayout(left, [2 1], Padding=[6 6 6 6], RowSpacing=6);
            lg.RowHeight = {'1x', 0};       % row 2: the actions, now on the preview's header
            tg = raman.app.ui.PillTabs(outer, lg);
            tg.Bar.Html.Layout.Row = 1;
            tg.Host.Layout.Row = 1;
            obj.App.Ctrl.figTabs = tg;
            obj.buildData(tg.addTab("1 Data"));
            obj.buildLayout(tg.addTab("2 Layout"));
            obj.buildStyle(tg.addTab("3 Style"));
            obj.buildText(tg.addTab("4 Text"));
            obj.buildExport(tg.addTab("5 Export"));
            obj.buildMore(tg.addTab("6 More"));

            prevCard = raman.app.ui.Card(g, "Preview", App=obj.App);
            right = prevCard.Body;
            % The figure's actions, on the preview they act on.
            obj.App.Ctrl.figLive = prevCard.addCheck("live", true, ...
                Tooltip="Redraw the preview as soon as anything changes");
            prevCard.addTool("Text", @() obj.addNote(), Icon="file-text", ...
                Tooltip="Add a text box to the figure: type it, then drag it " + ...
                        "where it goes. Right-click it to turn, edit or remove it.");
            % Shapes, from a list (a menu that pops up from a button did not
            % always show): picking one draws it, and the list says "Add
            % shape" again.
            obj.ShapeButton = uidropdown(prevCard.Panel, ...
                Items={'Add shape...', 'Arrow', 'Double arrow', 'Line', 'Rectangle', 'Ellipse'}, ...
                ItemsData={'', 'arrow', 'doublearrow', 'line', 'rectangle', 'ellipse'}, Value='', ...
                Tooltip="Draw on the figure: an arrow, a double arrow, a line, a " + ...
                        "rectangle or an ellipse. Drag its ends (or corners) where " + ...
                        "they go, the middle to move it; right-click it for colour, " + ...
                        "fill, thickness, line style, or to remove it.", ...
                ValueChangedFcn=@(src,~) obj.onShapePick(src));
            prevCard.adopt(obj.ShapeButton, 112);
            prevCard.addTool("Redraw", @() obj.drawFigure(), Icon="run", ...
                Tooltip="Draw the preview again from the settings (Ctrl+D)");
            prevCard.addTool("", @() obj.showPopOut(), Icon="maximize", ...
                Tooltip="Pop out" + newline + ...
                        "Open it in a MATLAB figure window, at the export's proportions");
            prevCard.addTool("Save figure", @() obj.exportFigure(), Icon="save", Primary=true, ...
                Tooltip="Into the project (05 Figures), named and captioned in the Export tab (Ctrl+E)");
            raman.app.ui.Splitter.attach(g, "cols");
            rg = uigridlayout(right, [1 1], Padding=[4 4 4 4]);
            obj.Host = uipanel(rg, BorderType="none", BackgroundColor=[1 1 1], ...
                Tag="themeSkip");
            obj.App.Ax.figures = obj.Host;
            obj.message("Choose what to plot on the left.");

            obj.updateFigureControls();
        end

        function onShow(obj)
            % The stage is on screen at once; a preview that has to be drawn
            % (the first visit, new data) follows a moment later.
            obj.DeferDraw = obj.App.Interactive;
            try
                obj.updateFigureControls();
            catch ME
                obj.DeferDraw = false; rethrow(ME)
            end
            obj.DeferDraw = false;
            obj.catchUp();
        end
    end

    % =====================================================================
    %  The five tabs
    % =====================================================================
    methods (Access = private)
        function buildData(obj, tab)
            g = uigridlayout(tab, [3 1], Padding=[8 8 8 8], RowSpacing=8);
            g.RowHeight = {24, 26, '1x'};
            uilabel(g, Text="What do you want to plot?", FontWeight="bold");
            obj.App.Ctrl.figKind = uidropdown(g, Items=cellstr(obj.KIND_LABELS), ...
                ItemsData=cellstr(obj.KINDS), ...
                ValueChangedFcn=@(~,~) obj.onKind());
            box = uigridlayout(g, [1 1], Padding=[0 0 0 0]);

            % ---- spectra ----
            p = uigridlayout(box, [7 2], Padding=[0 0 0 0], RowSpacing=6);
            p.ColumnWidth = {96, '1x'};
            p.RowHeight = {26, 22, '1x', 26, 26, 26, 26};
            p.Layout.Row = 1; p.Layout.Column = 1;
            obj.Parts.spectra = p;
            uilabel(p, Text="From");
            obj.App.Ctrl.figSource = uidropdown(p, Items={'(nothing loaded)'}, ...
                ItemsData={''}, Tooltip="Which stage of the data: raw, corrected...", ...
                ValueChangedFcn=@(~,~) obj.onSource());
            l = uilabel(p, Text="Spectra"); l.Layout.Row = 2;
            q = uigridlayout(p, [1 4], Padding=[0 0 0 0], ColumnSpacing=4);
            q.Layout.Row = 2; q.Layout.Column = 2;
            uibutton(q, Text="All", ButtonPushedFcn=@(~,~) obj.pickEvery(1));
            uibutton(q, Text="Every 2nd", ButtonPushedFcn=@(~,~) obj.pickEvery(2));
            uibutton(q, Text="Every 5th", ButtonPushedFcn=@(~,~) obj.pickEvery(5));
            uibutton(q, Text="Ends", Tooltip="The first and the last", ...
                ButtonPushedFcn=@(~,~) obj.pickEvery(0));
            obj.App.Ctrl.figSpectra = uilistbox(p, Items={}, Multiselect="on", ...
                Tooltip="Ctrl+click or Shift+click to choose several", ...
                ValueChangedFcn=@(~,~) obj.changed());
            obj.App.Ctrl.figSpectra.Layout.Row = 3;
            obj.App.Ctrl.figSpectra.Layout.Column = [1 2];
            uilabel(p, Text="Colour / order by");
            obj.App.Ctrl.figColorBy = uidropdown(p, Items={'(file order)'}, ...
                ItemsData={''}, ValueChangedFcn=@(~,~) obj.changed());
            uilabel(p, Text="Raman shift");
            q = uigridlayout(p, [1 3], Padding=[0 0 0 0], ColumnSpacing=4);
            q.ColumnWidth = {'1x', 20, '1x'};
            obj.App.Ctrl.figLo = uieditfield(q, "numeric", Value=0, ...
                ValueChangedFcn=@(~,~) obj.changed());
            uilabel(q, Text="to", HorizontalAlignment="center");
            obj.App.Ctrl.figHi = uieditfield(q, "numeric", Value=0, ...
                ValueChangedFcn=@(~,~) obj.changed());
            uilabel(p, Text="Normalise");
            obj.App.Ctrl.figNorm = uidropdown(p, ...
                Items={'no', 'each to its maximum', 'each to its area', 'each to 0..1'}, ...
                ItemsData={'none', 'max', 'area', 'minmax'}, ...
                ValueChangedFcn=@(~,~) obj.changed());
            obj.App.Ctrl.figSpecNote = uilabel(p, Text="", FontColor=[0.45 0.48 0.55]);
            obj.App.Ctrl.figSpecNote.Layout.Column = [1 2];

            % ---- peak parameters ----
            p = uigridlayout(box, [5 2], Padding=[0 0 0 0], RowSpacing=6);
            p.ColumnWidth = {96, '1x'};
            p.RowHeight = {110, 26, 26, 26, '1x'};
            p.Layout.Row = 1; p.Layout.Column = 1;
            obj.Parts.peaks = p;
            l = uilabel(p, Text="Peaks", VerticalAlignment="top"); l.Layout.Row = 1;
            obj.App.Ctrl.figPeaks = uilistbox(p, Items={}, Multiselect="on", ...
                Tooltip="One peak, or several (Ctrl+click)", ...
                ValueChangedFcn=@(~,~) obj.changed());
            uilabel(p, Text="Quantity");
            obj.App.Ctrl.figQty = uidropdown(p, Items={'Raman shift (centre)'}, ...
                ItemsData={'Centre'}, ValueChangedFcn=@(~,~) obj.changed());
            uilabel(p, Text="relative to");
            obj.App.Ctrl.figRel = uidropdown(p, Items={'nothing (absolute)'}, ...
                ItemsData={'none'}, ValueChangedFcn=@(~,~) obj.changed());
            uilabel(p, Text="against");
            obj.App.Ctrl.figAgainst = uidropdown(p, Items={'Temperature (K)'}, ...
                ItemsData={'Temperature'}, ValueChangedFcn=@(~,~) obj.changed());
            obj.App.Ctrl.figPeakNote = uilabel(p, Text="", WordWrap="on", ...
                VerticalAlignment="top", FontColor=[0.45 0.48 0.55]);
            obj.App.Ctrl.figPeakNote.Layout.Column = [1 2];

            % ---- one fit ----
            p = uigridlayout(box, [4 2], Padding=[0 0 0 0], RowSpacing=6);
            p.ColumnWidth = {96, '1x'};
            p.RowHeight = {26, 22, 22, '1x'};
            p.Layout.Row = 1; p.Layout.Column = 1;
            obj.Parts.fit = p;
            uilabel(p, Text="Spectrum");
            obj.App.Ctrl.figFitPick = uidropdown(p, Items={'(no fit yet)'}, ...
                ItemsData={''}, ValueChangedFcn=@(~,~) obj.changed());
            obj.App.Ctrl.figComponents = uicheckbox(p, Text="show each component", ...
                Value=true, ValueChangedFcn=@(~,~) obj.changed());
            obj.App.Ctrl.figComponents.Layout.Column = 2;
            obj.App.Ctrl.figResidual = uicheckbox(p, Text="residual underneath", ...
                Value=true, ValueChangedFcn=@(~,~) obj.changed());
            obj.App.Ctrl.figResidual.Layout.Column = 2;

            % ---- a plot from another stage ----
            p = uigridlayout(box, [3 2], Padding=[0 0 0 0], RowSpacing=6);
            p.ColumnWidth = {96, '1x'};
            p.RowHeight = {26, 60, '1x'};
            p.Layout.Row = 1; p.Layout.Column = 1;
            obj.Parts.physics = p;
            uilabel(p, Text="Copy");
            obj.App.Ctrl.figCopyFrom = uidropdown(p, ...
                Items={'the Physics plot', 'the Peaks plot'}, ...
                ItemsData={'physics', 'tracks'}, ValueChangedFcn=@(~,~) obj.changed());
            l = uilabel(p, WordWrap="on", VerticalAlignment="top", ...
                FontColor=[0.45 0.48 0.55], Text="Set the plot up in its own " + ...
                "stage first (the Klemens fit, a spectral weight, your analysis). " + ...
                "It is copied as it is, then given your style.");
            l.Layout.Column = [1 2];
            raman.app.ui.Theme.quiet(l, obj.App.Ctrl.figCopyFrom);

            % ---- your own script ----
            p = uigridlayout(box, [4 1], Padding=[0 0 0 0], RowSpacing=4);
            p.RowHeight = {22, '1x', 26, 150};
            p.Layout.Row = 1; p.Layout.Column = 1;
            obj.Parts.script = p;
            uilabel(p, Text="Your MATLAB code (draws into ax):", FontWeight="bold");
            obj.App.Ctrl.figCode = uitextarea(p, Value=obj.exampleScript(), ...
                FontName="Consolas", WordWrap="off");
            q = uigridlayout(p, [1 3], Padding=[0 0 0 0], ColumnSpacing=4);
            uibutton(q, Text="Run", FontWeight="bold", ...
                ButtonPushedFcn=@(~,~) obj.drawFigure());
            uibutton(q, Text="Example", ...
                Tooltip="Put the example script back", ...
                ButtonPushedFcn=@(~,~) obj.resetScript());
            uibutton(q, Text="Copy names", ...
                Tooltip="Copy the list of variables to the clipboard", ...
                ButtonPushedFcn=@(~,~) clipboard("copy", ...
                    strjoin(string(obj.App.Ctrl.figVars.Value), newline)));
            obj.App.Ctrl.figVars = uitextarea(p, Editable="off", ...
                FontName="Consolas", FontSize=11, ...
                Tooltip="The variables your script can use");

            % ---- figures saved earlier, combined ----
            % Tick the saved figures to use; each is a panel, (a), (b) ...,
            % or an inset in a corner of one. Made from each figure's .fig.
            p = uigridlayout(box, [4 2], Padding=[0 0 0 0], RowSpacing=6);
            p.RowHeight = {22, '1x', 26, 26};
            p.ColumnWidth = {96, '1x'};
            p.Layout.Row = 1; p.Layout.Column = 1;
            obj.Parts.combine = p;
            l = uilabel(p, Text="Saved figures to combine", FontWeight="bold");
            l.Layout.Column = [1 2];
            obj.App.Ctrl.figCombine = uitable(p, RowName={}, ...
                ColumnName={'Use', 'Figure', 'As', 'In panel', 'Corner', 'Size'}, ...
                ColumnFormat={'logical', 'char', {'panel', 'inset'}, {'(a)', '(b)', '(c)', '(d)', '(e)', '(f)'}, ...
                    {'top right', 'top left', 'bottom right', 'bottom left'}, 'numeric'}, ...
                ColumnEditable=[true false true true true true], ...
                ColumnWidth={36, '1x', 62, 62, 92, 48}, ...
                Tooltip="Tick the figures to use. A panel takes the next letter; " + ...
                        "an inset sits in a corner of the panel named, at Size " + ...
                        "(a fraction of it). Save figure writes the .fig they come from.", ...
                CellEditCallback=@(~,~) obj.changed());
            obj.App.Ctrl.figCombine.Layout.Column = [1 2];
            uilabel(p, Text="Panel labels");
            obj.App.Ctrl.figPanelLabels = uidropdown(p, Items={'(a)', 'a', '(A)', 'A', 'none'}, ...
                ValueChangedFcn=@(~,~) obj.changed());
            b = uibutton(p, Text="Refresh the list", ...
                Tooltip="Read the project's saved figures again", ...
                ButtonPushedFcn=@(~,~) obj.fillCombine());
            b.Layout.Column = [1 2];
        end

        function fillCombine(obj)
            %FILLCOMBINE  The project's saved figures that can be combined
            %   (those with a .fig), keeping what was set for any still there.
            t = obj.App.Ctrl.figCombine;
            old = t.Data;
            rows = cell(0, 6); files = strings(0, 1);
            if ~isempty(obj.App.Project)
                try
                    T = raman.figures.saved(fullfile(obj.App.Project.Root, "05 Figures"));
                catch
                    T = table();
                end
                for k = 1:height(T)
                    f = fullfile(T.Folder(k), T.Name(k) + ".fig");
                    if ~isfile(f), continue, end
                    rows(end+1, :) = {false, char(T.Name(k)), 'panel', '(a)', 'top right', 0.4}; %#ok<AGROW>
                    files(end+1, 1) = f; %#ok<AGROW>
                end
            end
            if iscell(old) && ~isempty(old) && size(old, 2) == 6 && ~isempty(t.UserData)
                for k = 1:size(rows, 1)
                    i = find(string(t.UserData) == files(k), 1);
                    if ~isempty(i) && i <= size(old, 1), rows(k, :) = old(i, :); end
                end
            end
            t.Data = rows;
            t.UserData = files;
            if isempty(rows)
                t.Tooltip = "No saved figure has a .fig yet: draw one, then Save figure.";
            end
        end

        function C = combineParts(obj)
            %COMBINEPARTS  What the combination is made of, from the table.
            t = obj.App.Ctrl.figCombine;
            D = t.Data; files = string(t.UserData);
            P = struct('file', {}, 'name', {}, 'role', {}, 'host', {}, 'corner', {}, 'size', {});
            if iscell(D)
                for k = 1:size(D, 1)
                    if ~D{k, 1} || k > numel(files), continue, end
                    host = double(D{k, 4}(2)) - double('a') + 1;
                    P(end+1) = struct('file', files(k), 'name', string(D{k, 2}), ...
                        'role', string(D{k, 3}), 'host', host, 'corner', string(D{k, 5}), ...
                        'size', double(D{k, 6})); %#ok<AGROW>
                end
            end
            C = struct('parts', P, 'labelStyle', string(obj.App.Ctrl.figPanelLabels.Value));
        end

        function buildLayout(obj, tab)
            g = uigridlayout(tab, [8 2], Padding=[8 8 8 8], RowSpacing=8);
            g.ColumnWidth = {120, '1x'};
            g.RowHeight = {24, 26, 52, 22, 26, 22, 22, '1x'};
            l = uilabel(g, Text="How should it be arranged?", FontWeight="bold");
            l.Layout.Column = [1 2];
            obj.App.Ctrl.figLayout = uidropdown(g, Items={'All on one plot'}, ...
                ItemsData={'overlay'}, ValueChangedFcn=@(~,~) obj.onLayout());
            obj.App.Ctrl.figLayout.Layout.Column = [1 2];
            obj.App.Ctrl.figLayoutHelp = uilabel(g, Text="", WordWrap="on", ...
                VerticalAlignment="top", FontColor=[0.4 0.43 0.5]);
            obj.App.Ctrl.figLayoutHelp.Layout.Column = [1 2];
            raman.app.ui.Theme.quiet(obj.App.Ctrl.figLayoutHelp);   % the layout's tooltip says it

            l = uilabel(g, Text="Stacked", FontWeight="bold"); l.Layout.Column = [1 2];
            uilabel(g, Text="Gap between traces");
            obj.App.Ctrl.figOffset = uieditfield(g, Value="auto", ...
                Tooltip="A number in the y units, or auto", ...
                ValueChangedFcn=@(~,~) obj.changed());
            obj.App.Ctrl.figLabels = uicheckbox(g, Text="name each trace at its end", ...
                Value=true, ValueChangedFcn=@(~,~) obj.changed());
            obj.App.Ctrl.figLabels.Layout.Column = [1 2];
            obj.App.Ctrl.figStackTicks = uicheckbox(g, Text="keep the y-axis numbers", ...
                ValueChangedFcn=@(~,~) obj.changed());
            obj.App.Ctrl.figStackTicks.Layout.Column = [1 2];

            sub = uigridlayout(g, [4 2], Padding=[0 0 0 0], RowSpacing=8);
            sub.ColumnWidth = {120, '1x'};
            sub.RowHeight = {22, 26, 22, '1x'};
            sub.Layout.Column = [1 2];
            l = uilabel(sub, Text="One panel each", FontWeight="bold"); l.Layout.Column = [1 2];
            uilabel(sub, Text="Columns (0 = auto)");
            obj.App.Ctrl.figCols = uispinner(sub, Value=0, Limits=[0 12], ...
                RoundFractionalValues="on", ValueChangedFcn=@(~,~) obj.changed());
            obj.App.Ctrl.figSameY = uicheckbox(sub, Text="same y scale in every panel", ...
                ValueChangedFcn=@(~,~) obj.changed());
            obj.App.Ctrl.figSameY.Layout.Column = [1 2];
        end

        function buildStyle(obj, tab)
            g = uigridlayout(tab, [1 1], Padding=[0 0 0 0], Scrollable="on", RowHeight={'fit'});   % as tall as its rows, so it scrolls
            g = uigridlayout(g, [33 2], Padding=[8 8 8 8], RowSpacing=6);
            g.ColumnWidth = {130, '1x'};
            g.RowHeight = repmat({24}, 1, 33);
            ch = @(~,~) obj.changed();

            % The ready-made styles, then the person's own: every setting of
            % this tab and the figure's size, saved under a name to use again.
            uilabel(g, Text="Ready-made style");
            q = uigridlayout(g, [1 2], Padding=[0 0 0 0], ColumnSpacing=6);
            q.ColumnWidth = {'1x', 'fit'};
            obj.App.Ctrl.figPreset = uidropdown(q, Items=obj.presetItems(), ...
                ValueChangedFcn=@(src,~) obj.applyPreset(string(src.Value)));
            uibutton(q, Text="Save as template...", ...
                Tooltip="Keep every setting of this tab, and the figure's size, " + ...
                        "under a name: it is offered here from then on, in every project", ...
                ButtonPushedFcn=@(~,~) obj.saveTemplate());

            obj.heading(g, "Text");
            uilabel(g, Text="Font");
            obj.App.Ctrl.figFont = uidropdown(g, Items=cellstr(obj.FONTS), ...
                Value='Arial', Editable="on", ValueChangedFcn=ch, ...
                Tooltip="Pick one, or type the name of any font on this computer");
            uilabel(g, Text="Size (pt)");
            obj.App.Ctrl.figFontSize = uispinner(g, Value=11, Limits=[5 40], Step=1, ...
                ValueChangedFcn=ch);
            uilabel(g, Text="Colour");
            obj.App.Ctrl.figFontColor = uicolorpicker(g, Value=[0 0 0], ValueChangedFcn=ch);
            uilabel(g, Text="Bold");
            q = uigridlayout(g, [1 2], Padding=[0 0 0 0]);
            obj.App.Ctrl.figBoldTitle = uicheckbox(q, Text="title", Value=true, ...
                ValueChangedFcn=ch);
            obj.App.Ctrl.figBoldNums = uicheckbox(q, Text="numbers", ValueChangedFcn=ch);

            obj.heading(g, "Lines and points");
            uilabel(g, Text="Line width");
            obj.App.Ctrl.figLineW = uispinner(g, Value=1.2, Limits=[0.25 8], Step=0.25, ...
                ValueChangedFcn=ch);
            uilabel(g, Text="Line style");
            obj.App.Ctrl.figLineStyle = uidropdown(g, ...
                Items={'solid', 'dashed', 'dotted', 'dash-dot', 'no line (points only)'}, ...
                ItemsData={'-', '--', ':', '-.', 'none'}, ValueChangedFcn=ch);
            uilabel(g, Text="Marker");
            obj.App.Ctrl.figMarker = uidropdown(g, ...
                Items={'none', 'circle', 'square', 'diamond', 'triangle', 'cross', 'plus', 'dot'}, ...
                ItemsData={'none', 'o', 's', 'd', '^', 'x', '+', '.'}, ValueChangedFcn=ch);
            uilabel(g, Text="Marker size");
            obj.App.Ctrl.figMarkerSize = uispinner(g, Value=6, Limits=[1 30], ...
                ValueChangedFcn=ch);
            % The circles and dots: filled with the line's colour, hollow, or
            % one colour; their rim likewise.
            uilabel(g, Text="Marker fill");
            q = uigridlayout(g, [1 2], Padding=[0 0 0 0]);
            obj.App.Ctrl.figMarkerFace = uidropdown(q, ...
                Items={'as the line', 'hollow', 'one colour'}, ...
                ItemsData={'line', 'none', 'color'}, ValueChangedFcn=ch, ...
                Tooltip="Inside each marker (circles, squares, the data points of a fit)");
            obj.App.Ctrl.figMarkerFaceColor = uicolorpicker(q, Value=[1 1 1], ValueChangedFcn=ch);
            uilabel(g, Text="Marker edge");
            q = uigridlayout(g, [1 2], Padding=[0 0 0 0]);
            obj.App.Ctrl.figMarkerEdge = uidropdown(q, Items={'as the line', 'one colour'}, ...
                ItemsData={'line', 'color'}, ValueChangedFcn=ch, ...
                Tooltip="The rim of each marker");
            obj.App.Ctrl.figMarkerEdgeColor = uicolorpicker(q, Value=[0 0 0], ValueChangedFcn=ch);
            uilabel(g, Text="Opacity");
            obj.App.Ctrl.figAlpha = uislider(g, Value=1, Limits=[0.1 1], ...
                MajorTicks=[], MinorTicks=[], ValueChangedFcn=ch, ...
                Tooltip="Left is see-through, right is solid");
            uilabel(g, Text="Error bars");
            q = uigridlayout(g, [1 2], Padding=[0 0 0 0]);
            obj.App.Ctrl.figErr = uicheckbox(q, Text="show", Value=true, ValueChangedFcn=ch);
            obj.App.Ctrl.figCap = uispinner(q, Value=3, Limits=[0 20], ...
                Tooltip="Cap width", ValueChangedFcn=ch);

            obj.heading(g, "Colours");
            uilabel(g, Text="Colour the traces");
            obj.App.Ctrl.figColorMode = uidropdown(g, ...
                Items={'by the variable (colour map)', 'all one colour', 'distinct colours'}, ...
                ItemsData={'colormap', 'single', 'order'}, ValueChangedFcn=ch);
            uilabel(g, Text="Colour map");
            obj.App.Ctrl.figCmap = uidropdown(g, ...
                Items={'turbo', 'parula', 'viridis', 'jet', 'hot', 'cool', ...
                       'winter', 'copper', 'blue-red', 'gray'}, ValueChangedFcn=ch);
            uilabel(g, Text="One colour");
            obj.App.Ctrl.figColor = uicolorpicker(g, Value=[0 0.45 0.74], ValueChangedFcn=ch);
            uilabel(g, Text="Fill under curves");
            q = uigridlayout(g, [1 2], Padding=[0 0 0 0]);
            q.ColumnWidth = {50, '1x'};
            obj.App.Ctrl.figFill = uicheckbox(q, Text="", ValueChangedFcn=ch);
            obj.App.Ctrl.figFillAlpha = uislider(q, Value=0.2, Limits=[0.05 1], ...
                MajorTicks=[], MinorTicks=[], ValueChangedFcn=ch, ...
                Tooltip="How solid the fill is");
            uilabel(g, Text="Fill colour");
            q = uigridlayout(g, [1 2], Padding=[0 0 0 0]);
            obj.App.Ctrl.figFillMode = uidropdown(q, Items={'as the line', 'one colour'}, ...
                ItemsData={'same', 'one'}, ValueChangedFcn=ch);
            obj.App.Ctrl.figFillColor = uicolorpicker(q, Value=[0.6 0.7 0.9], ValueChangedFcn=ch);
            uilabel(g, Text="Fit / data colour");
            q = uigridlayout(g, [1 2], Padding=[0 0 0 0]);
            obj.App.Ctrl.figFitColor = uicolorpicker(q, Value=[0.85 0.12 0.12], ...
                ValueChangedFcn=ch);
            obj.App.Ctrl.figDataColor = uicolorpicker(q, Value=[0.35 0.37 0.42], ...
                ValueChangedFcn=ch);
            uilabel(g, Text="Fit components");
            obj.App.Ctrl.figCompStyle = uidropdown(g, Items={'dashed', 'solid', 'dotted', 'dash-dot'}, ...
                ItemsData={'--', '-', ':', '-.'}, ValueChangedFcn=ch);
            uilabel(g, Text="Residual");
            q = uigridlayout(g, [1 2], Padding=[0 0 0 0]);
            obj.App.Ctrl.figResStyle = uidropdown(q, Items={'line', 'points', 'stems', 'shaded'}, ...
                ItemsData={'line', 'points', 'stems', 'area'}, ValueChangedFcn=ch);
            obj.App.Ctrl.figResColor = uicolorpicker(q, Value=[0.35 0.37 0.42], ValueChangedFcn=ch);

            obj.heading(g, "Axes and ticks");
            uilabel(g, Text="Axis line width");
            obj.App.Ctrl.figAxesW = uispinner(g, Value=1, Limits=[0.25 5], Step=0.25, ...
                ValueChangedFcn=ch);
            uilabel(g, Text="Ticks");
            obj.App.Ctrl.figTickDir = uidropdown(g, Items={'inside', 'outside', 'both'}, ...
                ItemsData={'in', 'out', 'both'}, ValueChangedFcn=ch);
            uilabel(g, Text="Tick length");
            obj.App.Ctrl.figTickLen = uispinner(g, Value=0.015, Limits=[0 0.1], ...
                Step=0.005, ValueDisplayFormat="%.3f", ValueChangedFcn=ch);
            uilabel(g, Text="Minor ticks / box");
            q = uigridlayout(g, [1 2], Padding=[0 0 0 0]);
            obj.App.Ctrl.figMinor = uicheckbox(q, Text="minor", ValueChangedFcn=ch);
            obj.App.Ctrl.figBox = uicheckbox(q, Text="box", Value=true, ValueChangedFcn=ch);
            uilabel(g, Text="Grid");
            obj.App.Ctrl.figGrid = uidropdown(g, Items={'none', 'major', 'major and minor'}, ...
                ItemsData={'off', 'major', 'minor'}, ValueChangedFcn=ch);
            uilabel(g, Text="Background");
            q = uigridlayout(g, [1 2], Padding=[0 0 0 0]);
            obj.App.Ctrl.figBg = uicolorpicker(q, Value=[1 1 1], ValueChangedFcn=ch, ...
                Tooltip="Around the plot");
            obj.App.Ctrl.figPlotBg = uicolorpicker(q, Value=[1 1 1], ValueChangedFcn=ch, ...
                Tooltip="Inside the axes");
        end

        function buildText(obj, tab)
            g = uigridlayout(tab, [1 1], Padding=[0 0 0 0], Scrollable="on", RowHeight={'fit'});   % as tall as its rows, so it scrolls
            g = uigridlayout(g, [17 2], Padding=[8 8 8 8], RowSpacing=6);
            g.ColumnWidth = {110, '1x'};
            g.RowHeight = [{24, 34}, repmat({24}, 1, 14), {170}];
            ch = @(~,~) obj.changed();
            uilabel(g, Text="Text is written in");
            obj.App.Ctrl.figInterp = uidropdown(g, ...
                Items={'TeX:  cm^{-1},  \alpha,  x_0', 'LaTeX:  $\mathrm{cm}^{-1}$,  $\alpha$', ...
                       'plain text'}, ...
                ItemsData={'tex', 'latex', 'none'}, ValueChangedFcn=@(~,~) obj.onInterp());
            l = uilabel(g, WordWrap="on", FontColor=[0.45 0.48 0.55], ...
                Text="Empty = automatic, a space = none. Used for the title, the axis " + ...
                     "labels, the legend, the trace names and the tick numbers.");
            l.Layout.Column = [1 2];
            raman.app.ui.Theme.quiet(l, obj.App.Ctrl.figInterp);
            uilabel(g, Text="Title");
            obj.App.Ctrl.figTitle = uieditfield(g, ValueChangedFcn=ch, ...
                Tooltip="Empty = automatic, a space = none");
            raman.app.ui.Theme.quiet(l, obj.App.Ctrl.figInterp);
            uilabel(g, Text="x-axis label");
            obj.App.Ctrl.figXLabel = uieditfield(g, ValueChangedFcn=ch);
            uilabel(g, Text="y-axis label");
            obj.App.Ctrl.figYLabel = uieditfield(g, ValueChangedFcn=ch);

            obj.heading(g, "Legend and colour bar");
            uilabel(g, Text="Legend");
            obj.App.Ctrl.figLegend = uidropdown(g, ...
                Items={'none', 'best place', 'top right', 'top left', 'bottom right', ...
                       'bottom left', 'outside, right'}, ...
                ItemsData={'off', 'best', 'northeast', 'northwest', 'southeast', ...
                           'southwest', 'eastoutside'}, ValueChangedFcn=ch);
            uilabel(g, Text="");
            obj.App.Ctrl.figLegendBox = uicheckbox(g, Text="frame round the legend", ...
                ValueChangedFcn=ch);
            uilabel(g, Text="Colour bar");
            q = uigridlayout(g, [1 2], Padding=[0 0 0 0]);
            q.ColumnWidth = {50, '1x'};
            obj.App.Ctrl.figColorbar = uicheckbox(q, Text="", Value=true, ...
                ValueChangedFcn=ch);
            obj.App.Ctrl.figCbLabel = uieditfield(q, ValueChangedFcn=ch, ...
                Placeholder="its label (automatic)");

            obj.heading(g, "Axes");
            uilabel(g, Text="x from / to");
            q = uigridlayout(g, [1 2], Padding=[0 0 0 0]);
            obj.App.Ctrl.figXFrom = uieditfield(q, Placeholder="auto", ValueChangedFcn=ch);
            obj.App.Ctrl.figXTo = uieditfield(q, Placeholder="auto", ValueChangedFcn=ch);
            uilabel(g, Text="y from / to");
            q = uigridlayout(g, [1 2], Padding=[0 0 0 0]);
            obj.App.Ctrl.figYFrom = uieditfield(q, Placeholder="auto", ValueChangedFcn=ch);
            obj.App.Ctrl.figYTo = uieditfield(q, Placeholder="auto", ValueChangedFcn=ch);
            uilabel(g, Text="Scale");
            q = uigridlayout(g, [1 3], Padding=[0 0 0 0]);
            obj.App.Ctrl.figLogX = uicheckbox(q, Text="log x", ValueChangedFcn=ch);
            obj.App.Ctrl.figLogY = uicheckbox(q, Text="log y", ValueChangedFcn=ch);
            obj.App.Ctrl.figRevX = uicheckbox(q, Text="reverse x", ValueChangedFcn=ch);

            obj.heading(g, "Fit");
            uilabel(g, Text="Residual label");
            obj.App.Ctrl.figResLabel = uieditfield(g, Value="Residual", ValueChangedFcn=ch);

            l = uilabel(g, Text="Trace names", ...
                Tooltip="Type a new name to rename a trace", ...
                FontWeight="bold", FontColor=[0.12 0.3 0.6]);
            l.Layout.Column = [1 2];
            obj.App.Ctrl.figNames = uitable(g, Data=cell(0, 2), RowName={}, ...
                ColumnName={'Name', 'Shown as'}, ColumnEditable=[false true], ...
                ColumnWidth={'1x', '1x'}, ...
                Tooltip="TeX or LaTeX as chosen above, e.g. $T_\mathrm{N}$ = 120 K", ...
                CellEditCallback=@(~,~) obj.changed());
            obj.App.Ctrl.figNames.Layout.Column = [1 2];
        end

        function buildExport(obj, tab)
            g = uigridlayout(tab, [1 1], Padding=[0 0 0 0], Scrollable="on", RowHeight={'fit'});   % as tall as its rows, so it scrolls
            g = uigridlayout(g, [15 2], Padding=[8 8 8 8], RowSpacing=6);
            g.ColumnWidth = {110, '1x'};
            g.RowHeight = [repmat({24}, 1, 4), {22, 24, 48, 22, 30, 26, 22, 22, 150, 26, '1x'}];
            uilabel(g, Text="Size");
            obj.App.Ctrl.figSize = uidropdown(g, ...
                Items=cellstr(string({obj.SIZES.Name})), ...
                ValueChangedFcn=@(src,~) obj.onSize(string(src.Value)));
            uilabel(g, Text="Width x height");
            q = uigridlayout(g, [1 3], Padding=[0 0 0 0], ColumnSpacing=4);
            q.ColumnWidth = {'1x', '1x', 24};
            obj.App.Ctrl.figW = uieditfield(q, "numeric", Value=8.5, Limits=[2 60], ...
                ValueChangedFcn=@(~,~) obj.customSize());
            obj.App.Ctrl.figH = uieditfield(q, "numeric", Value=6.5, Limits=[2 60], ...
                ValueChangedFcn=@(~,~) obj.customSize());
            uilabel(q, Text="cm");
            uilabel(g, Text="Resolution");
            obj.App.Ctrl.figDPI = uidropdown(g, Items={'300 dpi', '600 dpi', '1200 dpi'}, ...
                ItemsData={300, 600, 1200}, Value=600);
            uilabel(g, Text="Formats");
            q = uigridlayout(g, [1 5], Padding=[0 0 0 0], ColumnSpacing=2);
            obj.App.Ctrl.figPNG = uicheckbox(q, Text="png", Value=true);
            obj.App.Ctrl.figPDF = uicheckbox(q, Text="pdf", Value=true);
            obj.App.Ctrl.figSVG = uicheckbox(q, Text="svg");
            obj.App.Ctrl.figTIF = uicheckbox(q, Text="tif");
            obj.App.Ctrl.figFIG = uicheckbox(q, Text="fig");

            obj.heading(g, "Save it in the project");
            uilabel(g, Text="Name");
            obj.App.Ctrl.figName = uieditfield(g, Value="", ...
                Placeholder="e.g. Fig1_spectra (made from the plot if empty)");
            l = uilabel(g, Text="Caption", VerticalAlignment="top");
            l.Layout.Row = 7;
            obj.App.Ctrl.figCaption = uitextarea(g, WordWrap="on", ...
                Placeholder="What the figure shows. The report uses it as the caption.");
            obj.App.Ctrl.figWhere = uilabel(g, Text="", FontColor=[0.45 0.48 0.55], ...
                WordWrap="on");
            obj.App.Ctrl.figWhere.Layout.Column = [1 2];
            q = uigridlayout(g, [1 2], Padding=[0 0 0 0], ColumnSpacing=4);
            q.Layout.Column = [1 2];
            uibutton(q, Text="Save in the project", FontWeight="bold", ...
                Tooltip="Into 05 Figures, in a folder named after the figure (Ctrl+E)", ...
                ButtonPushedFcn=@(~,~) obj.exportFigure());
            uibutton(q, Text="Save elsewhere...", ...
                ButtonPushedFcn=@(~,~) obj.exportFigure(Elsewhere=true));
            q = uigridlayout(g, [1 2], Padding=[0 0 0 0], ColumnSpacing=4);
            q.Layout.Column = [1 2];
            uibutton(q, Text="Copy to clipboard", ...
                Tooltip="Paste straight into Word or PowerPoint", ...
                ButtonPushedFcn=@(~,~) obj.copyFigure());
            uibutton(q, Text="Open the figures folder", ...
                ButtonPushedFcn=@(~,~) obj.openFigures());

            obj.heading(g, "Figures saved in this project");
            l = uilabel(g, Text="The Report stage picks its figures from this list.", ...
                FontColor=[0.45 0.48 0.55]);
            l.Layout.Column = [1 2];
            obj.App.Ctrl.figSaved = uilistbox(g, Items={}, ...
                Tooltip="Double-click to open the folder of that figure", ...
                DoubleClickedFcn=@(src,~) obj.openSaved(src));
            obj.App.Ctrl.figSaved.Layout.Column = [1 2];
            raman.app.ui.Theme.quiet(l, obj.App.Ctrl.figSaved);
            q = uigridlayout(g, [1 2], Padding=[0 0 0 0], ColumnSpacing=4);
            q.Layout.Column = [1 2];
            uibutton(q, Text="Add to the report", ...
                Tooltip="Puts the selected figure at the end of the report, with its caption", ...
                ButtonPushedFcn=@(~,~) obj.sendToReport());
            uibutton(q, Text="Refresh the list", ButtonPushedFcn=@(~,~) obj.fillSaved());
        end

        function openFigures(obj)
            if isempty(obj.App.Project)
                uialert(obj.App.Fig, "Open or create a project first (File menu).", "No project");
                return
            end
            openFolder(obj.App.Project.folder("figures"));
        end

        function openSaved(obj, lb)
            if isempty(lb.Value) || strlength(string(lb.Value)) == 0, return, end
            openFolder(fileparts(string(lb.Value)));
            obj.App.say("Opened %s", fileparts(string(lb.Value)));
        end

        function sendToReport(obj)
            lb = obj.App.Ctrl.figSaved;
            if isempty(lb.Value) || strlength(string(lb.Value)) == 0
                uialert(obj.App.Fig, "Select a saved figure first.", "No figure"); return
            end
            obj.App.ensureBuilt();
            obj.App.Stages.report.addSavedFigure(string(lb.Value));
            obj.App.say("Added to the report. Stage 7 shows it at the end.");
        end

        function buildMore(obj, tab)
            %BUILDMORE  Every MATLAB graphics property, by name, for whatever
            %   the other tabs do not cover.
            g = uigridlayout(tab, [8 1], Padding=[8 8 8 8], RowSpacing=6);
            g.RowHeight = {48, '1x', 26, 22, 26, '1x', 26, 26};
            moreNote = uilabel(g, WordWrap="on", FontColor=[0.4 0.43 0.5], Text= ...
                "Set any property MATLAB has, on any part of the figure. Applied " + ...
                "after everything else. Values as in MATLAB: 0.5, [1 0 0], 'none', " + ...
                "'on'. Double-click a property below to add it.");
            obj.App.Ctrl.figExtra = uitable(g, Data=cell(0, 3), RowName={}, ...
                ColumnName={'Part', 'Property', 'Value'}, ...
                ColumnEditable=[true true true], ColumnWidth={90, '1x', '1x'}, ...
                ColumnFormat={cellstr(obj.PARTS), 'char', 'char'}, ...
                CellEditCallback=@(~,~) obj.changed());
            raman.app.ui.Theme.quiet(moreNote, obj.App.Ctrl.figExtra);
            q = uigridlayout(g, [1 3], Padding=[0 0 0 0], ColumnSpacing=4);
            uibutton(q, Text="Add a row", ButtonPushedFcn=@(~,~) obj.addExtra("axes", "", ""));
            uibutton(q, Text="Remove selected", ButtonPushedFcn=@(~,~) obj.removeExtra());
            uibutton(q, Text="Clear all", ButtonPushedFcn=@(~,~) obj.clearExtra());
            uilabel(g, Text="What can be set:", FontWeight="bold");
            obj.App.Ctrl.figPropPart = uidropdown(g, Items=cellstr(obj.PARTS), ...
                ValueChangedFcn=@(~,~) obj.listProperties());
            obj.App.Ctrl.figPropList = uilistbox(g, Items={}, FontName="Consolas", ...
                Tooltip="Double-click to add it to the table with its current value", ...
                DoubleClickedFcn=@(src,~) obj.pickProperty(src));
            obj.App.Ctrl.figProblems = uilabel(g, Text="", FontColor=[0.75 0.2 0.15], ...
                WordWrap="on");
            uibutton(g, Text="Pop out and open MATLAB's property editor", ...
                Tooltip="Every property of every part, edited by hand", ...
                ButtonPushedFcn=@(~,~) obj.inspectFigure());
        end

        function heading(~, g, txt)
            l = uilabel(g, Text=txt, FontWeight="bold", FontColor=[0.12 0.3 0.6]);
            l.Layout.Column = [1 2];
        end
    end

    % =====================================================================
    %  Reacting to the controls
    % =====================================================================
    methods
        function onKind(obj)
            k = string(obj.App.Ctrl.figKind.Value);
            for f = obj.KINDS
                obj.Parts.(f).Visible = matlab.lang.OnOffSwitchState(f == k);
            end
            L = obj.LAYOUTS.(k);
            d = obj.App.Ctrl.figLayout;
            old = string(d.Value);
            d.ItemsData = cellstr([L{1,:}]); d.Items = cellstr([L{2,:}]);
            if any([L{1,:}] == old), d.Value = char(old); end
            if k == "script", obj.showVariables(); end
            if k == "combine", obj.fillCombine(); end
            obj.fillSaved();
            obj.onLayout();
        end

        function onLayout(obj)
            lay = string(obj.App.Ctrl.figLayout.Value);
            obj.App.Ctrl.figLayoutHelp.Text = obj.LAYOUT_HELP.(lay);
            obj.App.Ctrl.figLayout.Tooltip = obj.LAYOUT_HELP.(lay);
            on = @(tf) matlab.lang.OnOffSwitchState(tf);
            for c = ["figOffset" "figLabels" "figStackTicks"]
                obj.App.Ctrl.(c).Enable = on(lay == "stack");
            end
            obj.App.Ctrl.figLabels.Enable = on(lay == "stack" && ...
                string(obj.App.Ctrl.figKind.Value) == "spectra");
            for c = ["figCols" "figSameY"]
                obj.App.Ctrl.(c).Enable = on(lay == "subplots");
            end
            obj.changed();
        end

        function onSource(obj)
            obj.fillSpectra();
            obj.changed();
        end

        function changed(obj)
            %CHANGED  Anything changed: redraw, if the preview is live.
            if ~isfield(obj.App.Ctrl, "figLive") || ~obj.App.Ctrl.figLive.Value, return, end
            if string(obj.App.Ctrl.figKind.Value) == "script"
                % Code is run when asked, not on every keystroke elsewhere.
                return
            end
            % Nothing changed since it was drawn: leave it.
            try
                if ~isempty(obj.DrawnSpec) && isgraphics(obj.Host) && ...
                        ~isempty(obj.Host.Children) && isequaln(obj.figureSpec(), obj.DrawnSpec)
                    return
                end
            catch
            end
            if obj.DeferDraw
                t = timer(StartDelay=0.05, ExecutionMode="singleShot", ...
                    TimerFcn=@(~,~) drawLater(obj), StopFcn=@(src,~) delete(src));
                start(t);
                return
            end
            obj.drawFigure();
            function drawLater(o)
                if isvalid(o) && isgraphics(o.Host), o.changed(); end
            end
        end

        function pickEvery(obj, n)
            lb = obj.App.Ctrl.figSpectra;
            all = lb.ItemsData;
            if isempty(all), return, end
            if n == 0, pick = all(unique([1 numel(all)]));
            else, pick = all(1:n:end);
            end
            lb.Value = pick;
            obj.changed();
        end

        function applyPreset(obj, name)
            C = obj.App.Ctrl;
            if startsWith(name, obj.MINE)
                obj.applyTemplate(extractAfter(name, obj.MINE)); return
            elseif name == obj.FORGET
                obj.forgetTemplate(); return
            end
            switch name
                case "Journal"
                    v = {"Times New Roman", 9, 1.0, 0.8, "in", true, true, "off"};
                case "Presentation"
                    v = {"Arial", 16, 2.0, 1.5, "out", false, false, "off"};
                case "Screen"
                    v = {"Arial", 11, 1.2, 1.0, "in", false, true, "major"};
                otherwise, return
            end
            C.figFont.Value = char(v{1}); C.figFontSize.Value = v{2};
            C.figLineW.Value = v{3}; C.figAxesW.Value = v{4};
            C.figTickDir.Value = char(v{5}); C.figMinor.Value = v{6};
            C.figBox.Value = v{7}; C.figGrid.Value = char(v{8});
            C.figPreset.Value = '(choose to apply)';
            obj.changed();
        end

        function items = presetItems(obj)
            %PRESETITEMS  The ready-made styles, the person's templates, and
            %   (when there are any) the way to remove one.
            items = {'(choose to apply)', 'Journal', 'Presentation', 'Screen'};
            T = obj.templates();
            for k = 1:numel(T), items{end+1} = char(obj.MINE + T(k).name); end %#ok<AGROW>
            if ~isempty(T), items{end+1} = char(obj.FORGET); end
        end

        function T = templates(~)
            %TEMPLATES  The figure styles saved by the person (name, values).
            T = struct('name', {}, 'values', {});
            j = raman.app.Prefs.get("FigureTemplates", "");
            if strlength(string(j)) == 0, return, end
            try
                T = jsondecode(char(j));
                if isempty(T), T = struct('name', {}, 'values', {}); end
                T = reshape(T, 1, []);
                for k = 1:numel(T), T(k).name = string(T(k).name); end
            catch
                T = struct('name', {}, 'values', {});
            end
        end

        function saveTemplate(obj)
            %SAVETEMPLATE  This tab's settings and the figure's size, kept
            %   under a name (the same name replaces it).
            a = inputdlg("Name of the template:", "Save as template", [1 44], {'My style'});
            if isempty(a) || strlength(strtrim(string(a{1}))) == 0, return, end
            name = strtrim(string(a{1}));
            C = obj.App.Ctrl; v = struct();
            for f = obj.TEMPLATE_KEYS
                if isfield(C, f) && isgraphics(C.(f)), v.(f) = C.(f).Value; end
            end
            T = obj.templates();
            T = T([T.name] ~= name);
            T(end+1) = struct('name', name, 'values', v);
            raman.app.Prefs.set("FigureTemplates", jsonencode(T));
            C.figPreset.Items = obj.presetItems();
            C.figPreset.Value = '(choose to apply)';
            obj.App.say("Template '%s' saved: Ready-made style offers it from now on.", name);
        end

        function applyTemplate(obj, name)
            T = obj.templates();
            k = find([T.name] == name, 1);
            C = obj.App.Ctrl;
            C.figPreset.Value = '(choose to apply)';
            if isempty(k), return, end
            v = T(k).values;
            for f = reshape(string(fieldnames(v)), 1, [])
                if ~isfield(C, f) || ~isgraphics(C.(f)), continue, end
                try
                    val = v.(f);
                    if ischar(val) || isstring(val), val = char(val); end
                    if islogical(C.(f).Value), val = logical(val); end
                    C.(f).Value = val;
                catch
                end
            end
            obj.changed();
            obj.App.say("Template '%s' applied.", name);
        end

        function forgetTemplate(obj)
            C = obj.App.Ctrl;
            C.figPreset.Value = '(choose to apply)';
            T = obj.templates();
            if isempty(T), return, end
            [i, ok] = listdlg(ListString=cellstr([T.name]), SelectionMode="multiple", ...
                Name="Remove templates", PromptString="Templates to remove:", ListSize=[260 160]);
            if ~ok || isempty(i), return, end
            T(i) = [];
            raman.app.Prefs.set("FigureTemplates", jsonencode(T));
            C.figPreset.Items = obj.presetItems();
            C.figPreset.Value = '(choose to apply)';
            obj.App.say("Template(s) removed.");
        end

        function onSize(obj, name)
            i = find(string({obj.SIZES.Name}) == name, 1);
            wh = obj.SIZES(i).WH;
            if isempty(wh), return, end
            obj.App.Ctrl.figW.Value = wh(1); obj.App.Ctrl.figH.Value = wh(2);
        end

        function customSize(obj)
            obj.App.Ctrl.figSize.Value = 'Custom';
        end

        function onInterp(obj)
            %ONINTERP  TeX, LaTeX or plain: the automatic labels follow.
            obj.changed();
        end

        function fillNames(obj, spec)
            %FILLNAMES  The rename table: one row per trace, keeping what
            %   was typed for a name that is still there.
            t = obj.App.Ctrl.figNames;
            names = string.empty(0,1);
            switch spec.kind
                case {"spectra" "peaks"}, names = reshape(string({spec.data.name}), [], 1);
                case "fit"
                    names = [reshape(string(spec.termNames), [], 1); "data"; "fit"];
            end
            old = t.Data;
            shown = repmat({''}, numel(names), 1);
            for i = 1:numel(names)
                j = find(string(old(:,1)) == names(i), 1);
                if ~isempty(j), shown{i} = char(string(old{j,2})); end
            end
            t.Data = [cellstr(names), shown];
        end

        function addExtra(obj, part, prop, value)
            t = obj.App.Ctrl.figExtra;
            t.Data = [t.Data; {char(part), char(prop), char(value)}];
            obj.changed();
        end

        function removeExtra(obj)
            t = obj.App.Ctrl.figExtra;
            if isempty(t.Selection), return, end
            r = unique(t.Selection(:, 1));
            t.Data(r, :) = [];
            obj.changed();
        end

        function clearExtra(obj)
            obj.App.Ctrl.figExtra.Data = cell(0, 3);
            obj.changed();
        end

        function listProperties(obj)
            %LISTPROPERTIES  What the chosen part of the preview can be set to.
            part = string(obj.App.Ctrl.figPropPart.Value);
            ax = findobj(obj.Host, Type="axes");
            h = [];
            switch part
                case "axes",       h = ax;
                case "lines",      h = findobj(obj.Host, Type="line");
                case "error bars", h = findobj(obj.Host, Type="errorbar");
                case "fills",      h = [findobj(obj.Host, Type="patch"); findobj(obj.Host, Type="area")];
                case "text",       h = findobj(obj.Host, Type="text");
                case "legend",     h = findobj(obj.Host, Type="legend");
                case "colour bar", h = findobj(obj.Host, Type="colorbar");
                case "title",      if ~isempty(ax), h = ax(1).Title; end
                case "x label",    if ~isempty(ax), h = ax(1).XLabel; end
                case "y label",    if ~isempty(ax), h = ax(1).YLabel; end
                case "x axis",     if ~isempty(ax), h = ax(1).XAxis; end
                case "y axis",     if ~isempty(ax), h = ax(1).YAxis; end
                case "layout",     h = findobj(obj.Host, Type="tiledlayout");
                case "figure",     h = obj.Host;
            end
            lb = obj.App.Ctrl.figPropList;
            if isempty(h)
                lb.Items = {'(none on the preview; draw first)'}; lb.ItemsData = {''};
                return
            end
            h = h(1);
            % Only what can be set, and only plain values: no handles, no
            % callbacks.
            p = string(fieldnames(set(h)));
            p = p(~endsWith(p, ["Fcn" "Mode" "Children" "Parent" "UserData" ...
                "Tag" "Interruptible" "BusyAction" "UIContextMenu" "ContextMenu"]));
            items = strings(size(p));
            for i = 1:numel(p)
                try v = get(h, p(i)); catch, v = "?"; end
                items(i) = sprintf("%-22s %s", p(i), shortValue(v));
            end
            lb.Items = cellstr(items); lb.ItemsData = cellstr(p);
        end

        function pickProperty(obj, lb)
            p = string(lb.Value);
            if strlength(p) == 0, return, end
            obj.addExtra(obj.App.Ctrl.figPropPart.Value, p, ...
                strtrim(extractAfter(string(lb.Items{strcmp(lb.ItemsData, lb.Value)}), ...
                strlength(p))));
        end

        function inspectFigure(obj)
            %INSPECTFIGURE  Pop out, then MATLAB's own property editor on it
            %   (which needs an ordinary MATLAB figure).
            [ax, ~] = obj.popOutFigure("matlab");
            if isempty(ax), return, end
            try
                inspect(ax(1));
            catch
                try
                    propertyeditor(obj.App.LastFigure, "on");
                catch ME
                    uialert(obj.App.Fig, "MATLAB's property editor is not " + ...
                        "available here (" + ME.message + "). Use the table instead.", ...
                        "Property editor");
                end
            end
        end

        function resetScript(obj)
            obj.App.Ctrl.figCode.Value = obj.exampleScript();
        end
    end

    % =====================================================================
    %  Keeping the lists in step with the data
    % =====================================================================
    methods
        function updateFigureControls(obj)
            %UPDATEFIGURECONTROLS  Refill every list from what is loaded now.
            if ~isfield(obj.App.Ctrl, "figKind") || ~isgraphics(obj.App.Ctrl.figKind)
                return
            end
            obj.fillSources();
            obj.fillSaved();
            obj.fillPeaks();
            obj.fillFits();
            k = string(obj.App.Ctrl.figKind.Value);
            obj.onKindQuiet(k);
            if k == "script", obj.showVariables(); end
            if obj.later("drawFigure"), return, end
            obj.changed();
        end

        function onKindQuiet(obj, k)
            for f = obj.KINDS
                obj.Parts.(f).Visible = matlab.lang.OnOffSwitchState(f == k);
            end
            L = obj.LAYOUTS.(k);
            d = obj.App.Ctrl.figLayout;
            old = string(d.Value);
            d.ItemsData = cellstr([L{1,:}]); d.Items = cellstr([L{2,:}]);
            if any([L{1,:}] == old), d.Value = char(old); end
            obj.App.Ctrl.figLayoutHelp.Text = obj.LAYOUT_HELP.(string(d.Value));
            d.Tooltip = obj.LAYOUT_HELP.(string(d.Value));
        end

        function fillSources(obj)
            d = obj.App.Ctrl.figSource;
            old = string(d.Value);
            keys = string.empty(1,0); labels = keys;
            if ~isempty(obj.App.Working) && obj.App.Working.nSpectra > 0
                keys = "__working__"; labels = "The data being worked on";
            end
            if ~isempty(obj.App.Sources)
                keys = [keys obj.App.Sources.keys()];
                labels = [labels obj.App.Sources.labels()];
            end
            if isempty(keys)
                d.Items = {'(nothing loaded)'}; d.ItemsData = {''};
            else
                d.Items = cellstr(labels); d.ItemsData = cellstr(keys);
                if any(keys == old), d.Value = char(old); end
            end
            obj.fillSpectra();
        end

        function fillSpectra(obj)
            S = obj.spectrumSet();
            lb = obj.App.Ctrl.figSpectra;
            cb = obj.App.Ctrl.figColorBy;
            if isempty(S)
                lb.Items = {}; lb.ItemsData = {};
                obj.App.Ctrl.figSpecNote.Text = "Load spectra in stage 1 first.";
                return
            end
            n = S.nSpectra;
            names = obj.spectrumNames(S);
            same = numel(lb.Items) == n && isequal(string(lb.Items), names);
            if ~same
                lb.Items = cellstr(names); lb.ItemsData = num2cell(1:n);
                lb.Value = num2cell(1:n);
            end
            % What the spectra can be coloured and ordered by.
            vars = string.empty(1,0);
            for v = S.vars
                x = S.meta.(v);
                if isnumeric(x) && numel(unique(x(isfinite(x)))) > 1, vars(end+1) = v; end %#ok<AGROW>
            end
            labels = arrayfun(@(v) raman.util.Variables.label(v, obj.App.CustomVars), vars);
            old = string(cb.Value);
            cb.Items = cellstr(["(file order)" labels]); cb.ItemsData = cellstr(["" vars]);
            if any(vars == old), cb.Value = char(old);
            elseif any(vars == "Temperature"), cb.Value = 'Temperature';
            elseif ~isempty(vars), cb.Value = char(vars(1));
            end
            % The range: what was there, unless it lies outside these data.
            [lo, hi] = obj.span(S);
            if obj.App.Ctrl.figHi.Value <= obj.App.Ctrl.figLo.Value || ...
                    obj.App.Ctrl.figLo.Value >= hi || obj.App.Ctrl.figHi.Value <= lo
                obj.App.Ctrl.figLo.Value = floor(lo);
                obj.App.Ctrl.figHi.Value = ceil(hi);
            end
            obj.App.Ctrl.figSpecNote.Text = sprintf("%d spectra, %g to %g cm⁻¹", ...
                n, round(lo), round(hi));
        end

        function fillPeaks(obj)
            K = obj.App.Tracks;
            C = obj.App.Ctrl;
            if isempty(K) || isempty(K.Data)
                C.figPeaks.Items = {}; C.figPeaks.ItemsData = {};
                C.figPeakNote.Text = "No peak parameters yet: fit the spectra " + ...
                    "(stage 3), press Final fit, then open stage 4.";
                return
            end
            C.figPeakNote.Text = "";
            t = reshape(string(K.terms), 1, []);
            old = string(C.figPeaks.Value);
            C.figPeaks.Items = cellstr(obj.App.peakName(t)); C.figPeaks.ItemsData = cellstr(t);
            keep = intersect(old, t, "stable");
            if isempty(keep), keep = t(1); end
            C.figPeaks.Value = cellstr(keep);

            q = K.quantities;
            first = ["Centre" "FWHM" "Height" "Area" "RelIntensity"];
            q = [intersect(first, q, "stable"), setdiff(q, first, "stable")];
            names = arrayfun(@(v) obj.qtyLabel(v), q);
            setList(C.figQty, names, q);

            setList(C.figRel, ["nothing (absolute)", "the strongest peak in each spectrum", ...
                "peak " + reshape(obj.App.peakName(t), 1, [])], ["none" "strongest" t]);

            % What the series ran against: the variables with values.
            V = raman.util.Variables.known();
            xs = string({V.Var});
            if ~isempty(obj.App.CustomVars), xs = [xs string({obj.App.CustomVars.Var})]; end
            skip = [K.quantities "Flag" "Fitted" "Converged" "AtBound" "Index" "Use" "Excluded"];
            for c = string(K.Data.Properties.VariableNames)
                v = K.Data.(c);
                if ismember(c, [skip xs]) || endsWith(c, "_err") || ~isnumeric(v), continue, end
                if numel(unique(v(isfinite(v)))) > 1, xs(end+1) = c; end %#ok<AGROW>
            end
            have = arrayfun(@(v) ismember(v, string(K.Data.Properties.VariableNames)) && ...
                isnumeric(K.Data.(v)) && any(isfinite(K.Data.(v))), xs);
            xs = xs(have);
            if isempty(xs), xs = "Index"; end
            setList(C.figAgainst, arrayfun(@(v) raman.util.Variables.label(v, ...
                obj.App.CustomVars), xs), xs);
        end

        function fillFits(obj)
            d = obj.App.Ctrl.figFitPick;
            items = string.empty(1,0); data = items;
            if ~isempty(obj.App.FitResult)
                items(end+1) = "The fit on screen in stage 3"; data(end+1) = "last";
            end
            for src = ["FinalFits" "Fits"]
                F = obj.App.(src);
                if isempty(F), continue, end
                tag = "final"; if src == "Fits", tag = "batch"; end
                for k = 1:F.nSpectra
                    if ~F.OK(k), continue, end
                    R = F.get(k);
                    lab = string(R.Name);
                    if src == "Fits", lab = lab + "  (fit all)"; end
                    items(end+1) = lab; data(end+1) = tag + ":" + k; %#ok<AGROW>
                end
                if src == "FinalFits" && ~isempty(data), break, end
            end
            if isempty(items)
                d.Items = {'(no fit yet)'}; d.ItemsData = {''}; return
            end
            setList(d, items, data);
        end
    end

    % =====================================================================
    %  From the controls to a figure
    % =====================================================================
    methods
        function spec = figureSpec(obj)
            %FIGURESPEC  Everything the controls say, as raman.figures.studio
            %   takes it.
            C = obj.App.Ctrl;
            kind = string(C.figKind.Value);
            spec.kind = kind;
            if kind == "physics", spec.kind = "copy"; end
            spec.layout = string(C.figLayout.Value);
            [spec.data, auto] = obj.figureData(kind);
            if isfield(auto, "termNames"), spec.termNames = auto.termNames; end
            spec.style = struct( ...
                'Font', string(C.figFont.Value), 'FontSize', C.figFontSize.Value, ...
                'FontColor', C.figFontColor.Value, 'TitleBold', C.figBoldTitle.Value, ...
                'BoldNumbers', C.figBoldNums.Value, ...
                'LineWidth', C.figLineW.Value, 'LineStyle', string(C.figLineStyle.Value), ...
                'Marker', string(C.figMarker.Value), 'MarkerSize', C.figMarkerSize.Value, ...
                'MarkerFace', string(C.figMarkerFace.Value), 'MarkerFaceColor', C.figMarkerFaceColor.Value, ...
                'MarkerEdge', string(C.figMarkerEdge.Value), 'MarkerEdgeColor', C.figMarkerEdgeColor.Value, ...
                'CapSize', C.figCap.Value, 'Alpha', C.figAlpha.Value, ...
                'ErrorBars', C.figErr.Value, ...
                'ColorMode', string(C.figColorMode.Value), 'Colormap', string(C.figCmap.Value), ...
                'SingleColor', C.figColor.Value, 'DataColor', C.figDataColor.Value, ...
                'FitColor', C.figFitColor.Value, ...
                'Fill', C.figFill.Value, 'FillAlpha', C.figFillAlpha.Value, ...
                'FillColorMode', string(C.figFillMode.Value), 'FillColor', C.figFillColor.Value, ...
                'ComponentStyle', string(C.figCompStyle.Value), ...
                'ResidualStyle', string(C.figResStyle.Value), 'ResidualColor', C.figResColor.Value, ...
                'Background', C.figBg.Value, 'PlotBackground', C.figPlotBg.Value, ...
                'AxesWidth', C.figAxesW.Value, 'Box', C.figBox.Value, ...
                'Grid', string(C.figGrid.Value), 'MinorTicks', C.figMinor.Value, ...
                'TickDir', string(C.figTickDir.Value), 'TickLength', C.figTickLen.Value);
            if kind == "peaks" && spec.style.LineStyle == "-" && spec.style.Marker == "none"
                spec.style.Marker = "o";     % a series is points, joined
            end
            for a = ["Title" "XLabel" "YLabel" "Colorbar"]
                auto.(a) = autoText(auto.(a), string(C.figInterp.Value));
            end
            off = str2double(C.figOffset.Value);
            spec.labels = struct( ...
                'Title', textOr(C.figTitle.Value, auto.Title), ...
                'XLabel', textOr(C.figXLabel.Value, auto.XLabel), ...
                'YLabel', textOr(C.figYLabel.Value, auto.YLabel), ...
                'Legend', string(C.figLegend.Value), 'LegendBox', C.figLegendBox.Value, ...
                'Colorbar', C.figColorbar.Value, ...
                'ColorbarLabel', textOr(C.figCbLabel.Value, auto.Colorbar), ...
                'XLim', [num(C.figXFrom.Value) num(C.figXTo.Value)], ...
                'YLim', [num(C.figYFrom.Value) num(C.figYTo.Value)], ...
                'LogX', C.figLogX.Value, 'LogY', C.figLogY.Value, 'ReverseX', C.figRevX.Value, ...
                'StackOffset', off, 'StackLabels', C.figLabels.Value, ...
                'StackTicks', C.figStackTicks.Value, ...
                'Cols', C.figCols.Value, ...
                'SameY', C.figSameY.Value, ...
                'Components', C.figComponents.Value, 'Residual', C.figResidual.Value, ...
                'Interpreter', string(C.figInterp.Value), 'Rename', {C.figNames.Data}, ...
                'ResidualLabel', string(C.figResLabel.Value));
            if C.figCols.Value == 0, spec.labels.Cols = NaN; end
            spec.labels.Moved = obj.Moved;
            spec.labels.Notes = obj.Notes;
            spec.labels.Shapes = obj.Shapes;
            spec.extra = C.figExtra.Data;
            % Show the automatic labels in the empty fields, as a hint.
            C.figTitle.Placeholder = char(auto.Title);
            C.figXLabel.Placeholder = char(auto.XLabel);
            C.figYLabel.Placeholder = char(auto.YLabel);
        end

        function [data, auto] = figureData(obj, kind)
            %FIGUREDATA  The numbers for KIND, and the labels they suggest.
            auto = struct('Title', "", 'XLabel', "", 'YLabel', "", 'Colorbar', "");
            switch kind
                case "spectra"
                    [data, auto] = obj.spectraData(auto);
                case "peaks"
                    [data, auto] = obj.peaksData(auto);
                case "fit"
                    R = obj.chosenFit();
                    data = R;
                    auto.XLabel = "Raman shift (cm^{-1})";
                    auto.YLabel = "Intensity (arb. units)";
                    auto.Title = replace(string(R.Name), "_", "\_");
                    auto.termNames = obj.App.peakName(R.Model.labels);
                case "physics"
                    ax = obj.App.Ax.(string(obj.App.Ctrl.figCopyFrom.Value));
                    if isempty(findobj(ax, "-isa", "matlab.graphics.chart.primitive.Line", ...
                            "-or", "-isa", "matlab.graphics.chart.primitive.ErrorBar"))
                        error("raman:app:nothingThere", ...
                            "That plot is empty: draw it in its own stage first.");
                    end
                    data = ax;
                    % Superscripts as TeX: not every font has a superscript minus.
                    sup = @(s) replace(join(string(s), " "), ["⁻¹" "⁻²" "²"], ["^{-1}" "^{-2}" "^{2}"]);
                    auto.XLabel = sup(ax.XLabel.String);
                    auto.YLabel = sup(ax.YLabel.String);
                case "script"
                    data = struct('Code', strjoin(string(obj.App.Ctrl.figCode.Value), newline), ...
                        'Vars', obj.scriptVariables());
                case "combine"
                    data = obj.combineParts();
            end
        end

        function [T, auto] = spectraData(obj, auto)
            S = obj.spectrumSet();
            if isempty(S)
                error("raman:app:noData", "Load a folder of spectra first (stage 1).");
            end
            k = obj.figureSelection();
            if isempty(k), error("raman:app:nothing", "Choose at least one spectrum."); end
            C = obj.App.Ctrl;
            rng = [C.figLo.Value C.figHi.Value];
            if rng(2) <= rng(1), rng = [-Inf Inf]; end
            cv = string(C.figColorBy.Value);
            unit = "";
            if strlength(cv) > 0
                d = raman.util.Variables.find(cv, obj.App.CustomVars);
                if ~isempty(d), unit = string(d.Unit); end
            end
            names = obj.spectrumNames(S);
            how = string(C.figNorm.Value);
            T = struct('x', {}, 'y', {}, 'name', {}, 'value', {});
            for i = k
                s = S.get(i);
                in = s.x >= rng(1) & s.x <= rng(2);
                x = s.x(in); y = raman.figures.normalizeTrace(x, s.y(in), how);
                v = NaN; nm = names(i);
                if strlength(cv) > 0
                    v = S.meta.(cv)(i);
                    if isfinite(v), nm = strtrim(sprintf("%g %s", v, unit)); end
                end
                T(end+1) = struct('x', x(:), 'y', y(:), 'name', nm, 'value', v); %#ok<AGROW>
            end
            if strlength(cv) > 0
                [~, o] = sort([T.value]); T = T(o);
            end
            auto.XLabel = "Raman shift (cm^{-1})";
            switch how
                case "none"
                    auto.YLabel = "Intensity (arb. units)";
                    if S.yUnit == "chi", auto.YLabel = "\chi'' (arb. units)"; end
                otherwise, auto.YLabel = "Normalised intensity";
            end
            if strlength(cv) > 0
                auto.Colorbar = raman.util.Variables.label(cv, obj.App.CustomVars);
            end
            if string(C.figLayout.Value) == "heatmap"
                auto.YLabel = auto.Colorbar;
                if strlength(auto.YLabel) == 0, auto.YLabel = "Spectrum"; end
                auto.Colorbar = "Intensity";
            end
        end

        function [P, auto] = peaksData(obj, auto)
            K = obj.App.Tracks;
            if isempty(K) || isempty(K.Data)
                error("raman:app:noTracks", ...
                    "No peak parameters yet: press Final fit in stage 3.");
            end
            C = obj.App.Ctrl;
            terms = string(C.figPeaks.Value);
            if isempty(terms), error("raman:app:nothing", "Choose at least one peak."); end
            qty = string(C.figQty.Value); ref = string(C.figRel.Value);
            xv = string(C.figAgainst.Value);
            [yAll, eAll] = raman.peaks.relativeTo(K.Data, qty, ref);
            if xv == "Index", xAll = K.Data.Index; else, xAll = double(K.Data.(xv)); end
            P = struct('x', {}, 'y', {}, 'e', {}, 'name', {});
            for t = terms
                r = K.Data.Term == t & ~K.Excluded;
                x = xAll(r); y = yAll(r); e = eAll(r);
                ok = isfinite(x) & isfinite(y);
                [x, o] = sort(x(ok)); y = y(ok); e = e(ok);
                P(end+1) = struct('x', x, 'y', y(o), 'e', e(o), ...
                    'name', obj.App.peakName(t)); %#ok<AGROW>
            end
            auto.XLabel = raman.util.Variables.label(xv, obj.App.CustomVars);
            yl = obj.qtyLabel(qty);
            u = "";
            if isfield(raman.app.PeaksStage.LABELS, qty)
                u = raman.app.PeaksStage.LABELS.(qty)(2);
            end
            if ref == "strongest", yl = yl + " ÷ strongest peak";
            elseif ref ~= "none", yl = yl + " ÷ " + obj.App.peakName(ref);
            elseif strlength(u) > 0, yl = yl + " (" + u + ")";
            end
            auto.YLabel = yl;
        end

        function R = chosenFit(obj)
            v = string(obj.App.Ctrl.figFitPick.Value);
            if v == "last" || (strlength(v) == 0 && ~isempty(obj.App.FitResult))
                R = obj.App.FitResult;
            elseif startsWith(v, "final:")
                R = obj.App.FinalFits.get(str2double(extractAfter(v, ":")));
            elseif startsWith(v, "batch:")
                R = obj.App.Fits.get(str2double(extractAfter(v, ":")));
            else
                R = [];
            end
            if isempty(R)
                error("raman:app:noFit", "Fit a spectrum in stage 3 first.");
            end
        end

        function V = scriptVariables(obj)
            %SCRIPTVARIABLES  The data, under names a physicist would use.
            V = struct();
            S = obj.spectrumSet();
            if ~isempty(S) && S.nSpectra > 0
                if ~S.isShared
                    try S = S.regrid(S.get(1).x); catch, end
                end
                if S.isShared
                    V.shift = S.x(:);
                    V.intensity = S.Y';
                end
                V.names = obj.spectrumNames(S)';
                for v = S.vars
                    x = S.meta.(v);
                    if ~isnumeric(x) || all(~isfinite(x)), continue, end
                    nm = lower(extractBefore(v, 2)) + extractAfter(v, 1);
                    if v == "EField", nm = "efield"; end
                    if isvarname(nm) && ~isfield(V, nm), V.(nm) = double(x(:)); end
                end
            end
            if ~isempty(obj.App.Tracks) && ~isempty(obj.App.Tracks.Data)
                T = obj.App.Tracks.Data;
                T.Peak = obj.App.peakName(T.Term);
                T = movevars(T, "Peak", Before=1);
                V.peaks = T(~obj.App.Tracks.Excluded, :);
            end
            try
                R = obj.chosenFit();
                V.fit = struct('shift', R.x, 'data', R.y, 'fit', R.yFit, ...
                    'residual', R.Residual, 'components', R.Terms, ...
                    'componentNames', obj.App.peakName(R.Model.labels));
            catch
            end
            if ~isempty(obj.App.PhysicsData) && istable(obj.App.PhysicsData)
                V.physics = obj.App.PhysicsData;
            end
        end

        function showVariables(obj)
            %SHOWVARIABLES  List what a script can use, with a line each.
            try V = obj.scriptVariables(); catch, V = struct(); end
            say = { ...
                'shift',     'Raman shift, cm^-1 (one column)'
                'intensity', 'one column per spectrum: intensity(:, k)'
                'names',     'the spectrum names, names(k)'
                'temperature','temperature of each spectrum, K'
                'field',     'magnetic field of each spectrum, T'
                'efield',    'electric field of each spectrum, kV/cm'
                'pressure',  'pressure of each spectrum, GPa'
                'doping',    'doping of each spectrum, %'
                'peaks',     'table: one row per peak per spectrum (peaks.Centre, peaks.FWHM, peaks.Peak, ...)'
                'fit',       'one fit: fit.shift, fit.data, fit.fit, fit.residual, fit.components'
                'physics',   'the table behind the Physics plot'};
            lines = "Variables you can use:";
            for f = string(fieldnames(V))'
                i = find(string(say(:,1)) == f, 1);
                if isempty(i), what = "one value per spectrum";
                else, what = string(say{i,2});
                end
                sz = size(V.(f));
                lines(end+1) = sprintf("  %-12s %s  [%dx%d]", f, what, sz(1), sz(2)); %#ok<AGROW>
            end
            if numel(lines) == 1, lines(end+1) = "  (load data first)"; end
            lines = [lines, "", "Drawing:", ...
                "  ax              the axes to draw in:  plot(ax, x, y)", ...
                "  a = panels(2,1) a grid of panels:     plot(a(1), ...)", ...
                "  fig             the figure (or panel) itself"];
            obj.App.Ctrl.figVars.Value = cellstr(lines);
        end

        function s = exampleScript(~)
            s = { ...
                '% Every spectrum, coloured by temperature, with peak centres beneath.'
                'a = panels(2, 1);'
                'c = turbo(numel(names));'
                'hold(a(1), "on")'
                'for k = 1:numel(names)'
                '    plot(a(1), shift, intensity(:, k), Color=c(k, :), DisplayName=names(k));'
                'end'
                'xlabel(a(1), "Raman shift (cm^{-1})"); ylabel(a(1), "Intensity")'
                ''
                'if exist("peaks", "var")'
                '    for p = unique(peaks.Peak)'''
                '        r = peaks.Peak == p;'
                '        plot(a(2), peaks.Temperature(r), peaks.Centre(r), "o-", DisplayName=p);'
                '        hold(a(2), "on")'
                '    end'
                '    xlabel(a(2), "Temperature (K)"); ylabel(a(2), "Centre (cm^{-1})")'
                'end'};
        end

        function drawFigure(obj, parent)
            %DRAWFIGURE  Draw what the controls describe into the preview
            %   (or into PARENT, a figure or panel).
            if nargin < 2 || isempty(parent), parent = obj.Host; end
            if parent == obj.Host
                % A label or legend dragged in the preview is remembered
                setappdata(obj.Host, "rsOnLabelMoved", @(tag, pos) obj.labelMoved(tag, pos));
            end
            try
                spec = obj.figureSpec();
                out = raman.figures.studio(spec, parent);
            catch ME
                if parent == obj.Host, obj.message(ME.message); end
                obj.App.say("%s", ME.message);
                if parent ~= obj.Host, rethrow(ME); end
                return
            end
            obj.App.FigData = out.data;
            if parent == obj.Host
                obj.DrawnSpec = spec;
                obj.fillNames(spec);
                p = out.problems;
                obj.App.Ctrl.figProblems.Text = strjoin(p, newline);
                obj.noteMenus();
                obj.App.say("Figure drawn");
            end
        end

        function noteMenus(obj)
            %NOTEMENUS  A right-click menu on each text box in the preview:
            %   turn it, edit it, frame it, remove it.
            f = ancestor(obj.Host, "figure");
            for t = reshape(findall(obj.Host, "-regexp", "Tag", "^rs:note\d+$"), 1, [])
                k = str2double(extractAfter(string(t.Tag), "rs:note"));
                if ~isfinite(k) || k > numel(obj.Notes), continue, end
                cm = uicontextmenu(f);
                uimenu(cm, Text="Rotate 90° anticlockwise", MenuSelectedFcn=@(~,~) obj.turnNote(k, 90));
                uimenu(cm, Text="Rotate 90° clockwise", MenuSelectedFcn=@(~,~) obj.turnNote(k, -90));
                uimenu(cm, Text="Angle...", MenuSelectedFcn=@(~,~) obj.askNoteAngle(k));
                uimenu(cm, Text="Upright", MenuSelectedFcn=@(~,~) obj.setNote(k, "angle", 0));
                uimenu(cm, Text="Edit text...", Separator="on", MenuSelectedFcn=@(~,~) obj.askText(k));
                uimenu(cm, Text="Box around it", Checked=matlab.lang.OnOffSwitchState(obj.noteField(k, "box", false)), ...
                    MenuSelectedFcn=@(~,~) obj.setNote(k, "box", ~obj.noteField(k, "box", false)));
                uimenu(cm, Text="Remove", Separator="on", MenuSelectedFcn=@(~,~) obj.labelMoved(t.Tag, []));
                t.ContextMenu = cm;
            end
            % The shapes: pressed, dragged by an end (a corner) or by the
            % middle; their own menu on the right button.
            for h = reshape(findall(obj.Host, "-regexp", "Tag", "^rs:shape\d+$"), 1, [])
                k = str2double(extractAfter(string(h.Tag), "rs:shape"));
                if ~isfinite(k) || k > numel(obj.Shapes), continue, end
                h.PickableParts = "visible"; h.HitTest = "on";
                h.ButtonDownFcn = @(src, ev) obj.beginShapeDrag(k, src, ev);
                h.ContextMenu = obj.shapeItemMenu(f, k);
            end
        end

        % ---- shapes: arrows, lines, rectangles, ellipses ---------------------
        function onShapePick(obj, src)
            t = string(src.Value);
            src.Value = '';
            if strlength(t) > 0, obj.addShape(t); end
        end

        function shapeMenu(obj)
            %SHAPEMENU  The Shape tool: which shape to draw, as a menu under
            %   the button.
            f = ancestor(obj.Host, "figure");
            cm = uicontextmenu(f);
            kinds = ["arrow" "doublearrow" "line" "rectangle" "ellipse"];
            words = ["Arrow" "Double arrow" "Line" "Rectangle" "Ellipse"];
            for i = 1:numel(kinds)
                uimenu(cm, Text=words(i), MenuSelectedFcn=@(~,~) obj.addShape(kinds(i)));
            end
            try
                p = getpixelposition(obj.ShapeButton, true);
                open(cm, p(1), p(2));
            catch
                obj.addShape("arrow");
            end
        end

        function cm = shapeItemMenu(obj, f, k)
            cm = uicontextmenu(f);
            S = obj.Shapes(k);
            uimenu(cm, Text="Colour...", MenuSelectedFcn=@(~,~) obj.shapeColour(k, "color"));
            if ismember(S.type, ["rectangle" "ellipse"])
                fl = uimenu(cm, Text="Fill");
                uimenu(fl, Text="None", Checked=matlab.lang.OnOffSwitchState(isempty(S.fill)), ...
                    MenuSelectedFcn=@(~,~) obj.setShape(k, "fill", []));
                uimenu(fl, Text="A colour (see-through)...", ...
                    Checked=matlab.lang.OnOffSwitchState(~isempty(S.fill)), ...
                    MenuSelectedFcn=@(~,~) obj.shapeColour(k, "fill"));
            end
            th = uimenu(cm, Text="Thickness");
            for w = [0.5 1 1.5 2 3 4]
                uimenu(th, Text=sprintf("%g pt", w), ...
                    Checked=matlab.lang.OnOffSwitchState(obj.shapeWidth(k) == w), ...
                    MenuSelectedFcn=@(~,~) obj.setShape(k, "width", w));
            end
            ln = uimenu(cm, Text="Line");
            sty = ["-" "--" ":"]; wd = ["Solid" "Dashed" "Dotted"];
            cur = string(S.style); if strlength(cur) == 0, cur = "-"; end
            for i = 1:3
                uimenu(ln, Text=wd(i), Checked=matlab.lang.OnOffSwitchState(cur == sty(i)), ...
                    MenuSelectedFcn=@(~,~) obj.setShape(k, "style", sty(i)));
            end
            if S.type == "arrow"
                uimenu(cm, Text="Point the other way", MenuSelectedFcn=@(~,~) obj.flipShape(k));
            end
            uimenu(cm, Text="Remove", Separator="on", MenuSelectedFcn=@(~,~) obj.removeShape(k));
        end

        function addShape(obj, type)
            %ADDSHAPE  A shape of TYPE in the middle of the plot, an arrow
            %   pointing down at it from a little above, then dragged
            %   where it belongs.
            ax = findobj(obj.Host, "Type", "axes");
            if isempty(ax)
                obj.App.say("Draw a figure first."); return
            end
            a = ax(end); xl = a.XLim; yl = a.YLim;
            x = mean(xl);
            switch string(type)
                case {"arrow", "doublearrow"}
                    p = [x, yl(1) + 0.85*diff(yl), x, yl(1) + 0.60*diff(yl)];
                    if type == "doublearrow"
                        p = [xl(1) + 0.35*diff(xl), yl(1) + 0.7*diff(yl), xl(1) + 0.65*diff(xl), yl(1) + 0.7*diff(yl)];
                    end
                case "line"
                    p = [xl(1) + 0.35*diff(xl), yl(1) + 0.5*diff(yl), xl(1) + 0.65*diff(xl), yl(1) + 0.5*diff(yl)];
                otherwise
                    p = [xl(1) + 0.40*diff(xl), yl(1) + 0.40*diff(yl), xl(1) + 0.60*diff(xl), yl(1) + 0.65*diff(yl)];
            end
            obj.Shapes(end+1) = struct('type', string(type), 'x1', p(1), 'y1', p(2), ...
                'x2', p(3), 'y2', p(4), 'color', [], 'width', [], 'style', "-", 'fill', []);
            obj.DrawnSpec = [];
            obj.drawFigure();
            obj.App.say("Drag its ends (or corners) where they go, the middle to move it; " + ...
                "right-click it for colour, fill, thickness, or to remove it.");
        end

        function w = shapeWidth(obj, k)
            w = obj.App.Ctrl.figLineW.Value;
            if k <= numel(obj.Shapes) && ~isempty(obj.Shapes(k).width), w = obj.Shapes(k).width; end
        end

        function setShape(obj, k, field, v)
            if k > numel(obj.Shapes), return, end
            obj.Shapes(k).(field) = v;
            obj.DrawnSpec = []; obj.drawFigure();
        end

        function shapeColour(obj, k, field)
            c0 = obj.App.Ctrl.figFontColor.Value;
            if ~isempty(obj.Shapes(k).(field)), c0 = obj.Shapes(k).(field); end
            c = uisetcolor(c0, "Colour");
            figure(obj.App.Fig);
            if isequal(c, 0), return, end
            obj.setShape(k, field, c);
        end

        function flipShape(obj, k)
            S = obj.Shapes(k);
            obj.Shapes(k).x1 = S.x2; obj.Shapes(k).y1 = S.y2;
            obj.Shapes(k).x2 = S.x1; obj.Shapes(k).y2 = S.y1;
            obj.DrawnSpec = []; obj.drawFigure();
        end

        function removeShape(obj, k)
            if k > numel(obj.Shapes), return, end
            obj.Shapes(k) = [];
            obj.DrawnSpec = []; obj.drawFigure();
            obj.App.say("Removed.");
        end

        function beginShapeDrag(obj, k, src, ev)
            %BEGINSHAPEDRAG  Pressed on shape K: the end (corner) nearer the
            %   press follows the mouse, or, pressed away from both, all of it.
            f = ancestor(obj.Host, "figure");
            if string(f.SelectionType) == "alt", return, end     % the menu's
            ax = ancestor(src, "axes");
            S = obj.Shapes(k);
            cp = ev.IntersectionPoint(1:2);
            nx = diff(ax.XLim); ny = diff(ax.YLim);
            d1 = hypot((cp(1) - S.x1) / nx, (cp(2) - S.y1) / ny);
            d2 = hypot((cp(1) - S.x2) / nx, (cp(2) - S.y2) / ny);
            part = "middle";
            if min(d1, d2) < 0.03
                if d2 <= d1, part = "second"; else, part = "first"; end
            end
            obj.ShapeDrag = struct('k', k, 'ax', ax, 'part', part, 'cp', cp, 'S', S, ...
                'interactions', ax.Interactions);
            ax.Interactions = [];
            f.WindowButtonMotionFcn = @(~,~) obj.moveShape();
            f.WindowButtonUpFcn = @(~,~) obj.endShapeDrag();
        end

        function moveShape(obj, cp)
            d = obj.ShapeDrag;
            if isempty(d) || ~isgraphics(d.ax), return, end
            if nargin < 2, cp = d.ax.CurrentPoint(1, 1:2); end
            S = d.S; dx = cp(1) - d.cp(1); dy = cp(2) - d.cp(2);
            switch d.part
                case "second", S.x2 = S.x2 + dx; S.y2 = S.y2 + dy;
                case "first",  S.x1 = S.x1 + dx; S.y1 = S.y1 + dy;
                otherwise
                    S.x1 = S.x1 + dx; S.y1 = S.y1 + dy; S.x2 = S.x2 + dx; S.y2 = S.y2 + dy;
            end
            obj.Shapes(d.k) = S;
            % Redrawn in place: just this shape, not the figure.
            delete(findall(d.ax, Tag="rs:shape" + d.k));
            hold(d.ax, "on");
            raman.figures.drawShape(d.ax, S, d.k, obj.App.Ctrl.figFontColor.Value, obj.App.Ctrl.figLineW.Value);
            hold(d.ax, "off");
            drawnow limitrate
        end

        function endShapeDrag(obj)
            f = ancestor(obj.Host, "figure");
            f.WindowButtonUpFcn = [];
            d = obj.ShapeDrag; obj.ShapeDrag = [];
            obj.App.PeakUI.idle();
            if isempty(d), return, end
            if isgraphics(d.ax), d.ax.Interactions = d.interactions; end
            obj.DrawnSpec = []; obj.drawFigure();
        end

        function v = noteField(obj, k, field, default)
            v = default;
            if k <= numel(obj.Notes) && isfield(obj.Notes, field) && ~isempty(obj.Notes(k).(field))
                v = obj.Notes(k).(field);
            end
        end

        function setNote(obj, k, field, v)
            %SETNOTE  One property of text box K (angle, box, text), redrawn.
            if k > numel(obj.Notes), return, end
            obj.Notes(k).(field) = v;
            obj.DrawnSpec = [];
            obj.drawFigure();
        end

        function turnNote(obj, k, by)
            a = mod(obj.noteField(k, "angle", 0) + by + 180, 360) - 180;
            obj.setNote(k, "angle", a);
            obj.App.say("Text turned to %g°.", a);
        end

        function askNoteAngle(obj, k)
            %ASKNOTEANGLE  Any angle for text box K, in degrees.
            a = inputdlg("Angle, degrees anticlockwise (0 = upright):", "Rotate text", ...
                [1 40], {sprintf("%g", obj.noteField(k, "angle", 0))});
            if isempty(a), return, end
            v = str2double(a{1});
            if ~isfinite(v), return, end
            obj.setNote(k, "angle", mod(v + 180, 360) - 180);
        end

        function addNote(obj, txt, framed, angle)
            %ADDNOTE  Text on the figure: asked for, placed near the top
            %   middle of the plot, then dragged where it belongs. Plain
            %   text unless FRAMED (a box around it).
            if nargin < 2
                obj.askText(); return          % Add in it places the note
            end
            if nargin < 3, framed = false; end
            if strlength(strtrim(string(txt))) == 0, return, end
            ax = findobj(obj.Host, "Type", "axes");
            pos = [0.5 0.9];
            if ~isempty(ax)
                a = ax(end); xl = a.XLim; yl = a.YLim;
                pos = [mean(xl), yl(1) + 0.88 * diff(yl)];
            end
            if nargin < 4, angle = 0; end
            obj.Notes(end+1) = struct('text', string(txt), 'pos', pos, 'box', logical(framed), ...
                'angle', angle);
            obj.DrawnSpec = [];
            obj.drawFigure();
            obj.App.say("Text added. Drag it where it goes; right-click it to turn, edit or " + ...
                "remove it.");
        end

        function f = askText(obj, k)
            %ASKTEXT  A small window asking for the text of a note, whether
            %   it is framed, and its angle; Add puts it on the figure. With
            %   K, text box K is edited instead. It does not block.
            if nargin < 2, k = 0; end
            editing = k >= 1 && k <= numel(obj.Notes);
            f = obj.App.own(raman.app.ui.window(Name="Text box", Position=RamanApp.fitToScreen([460 124]), ...
                WindowStyle="modal"));
            movegui(f, "center");
            g = uigridlayout(f, [2 1], Padding=[12 12 12 10], RowSpacing=10);
            g.RowHeight = {30, 32};
            e = uieditfield(g, Placeholder="Text (TeX: x_c, \omega_0, ^{\circ}C ...)");
            b = uigridlayout(g, [1 5], Padding=[0 0 0 0], ColumnSpacing=8);
            b.ColumnWidth = {'fit', 'fit', 64, 80, 80};
            framed = uicheckbox(b, Text="Box around it", Value=false, ...
                Tooltip="A white box with a thin frame behind the text; off: the text alone");
            uilabel(b, Text="Angle", HorizontalAlignment="right");
            ang = uispinner(b, Value=0, Limits=[-180 180], Step=15, ...
                ValueDisplayFormat="%g°", ...
                Tooltip="Degrees, anticlockwise: 90 runs it up the side, 0 is upright");
            word = "Add"; if editing, word = "Apply"; end
            uibutton(b, Text=word, FontWeight="bold", ButtonPushedFcn=@(~,~) done(true));
            uibutton(b, Text="Cancel", ButtonPushedFcn=@(~,~) done(false));
            if editing
                e.Value = char(obj.Notes(k).text);
                framed.Value = logical(obj.noteField(k, "box", false));
                ang.Value = obj.noteField(k, "angle", 0);
            end
            raman.app.ui.Theme.apply(f);
            try, focus(e); catch, end
            function done(ok)
                txt = strtrim(string(e.Value));
                box = logical(framed.Value);
                a = ang.Value;
                if isvalid(f), delete(f); end
                if ~ok || strlength(txt) == 0, return, end
                if editing
                    obj.Notes(k).text = txt; obj.Notes(k).box = box; obj.Notes(k).angle = a;
                    obj.DrawnSpec = []; obj.drawFigure();
                else
                    obj.addNote(txt, box, a);
                end
            end
        end

        function labelMoved(obj, tag, pos)
            %LABELMOVED  Remember where a label or legend was dragged ([] after
            %   a double-click: forget it, so it is drawn in its own place).
            %   A text box (rs:note<k>) moves itself; double-clicked, it goes.
            if startsWith(string(tag), "rs:note")
                k = str2double(extractAfter(string(tag), "rs:note"));
                if ~isfinite(k) || k < 1 || k > numel(obj.Notes), return, end
                if isempty(pos)
                    obj.Notes(k) = [];
                    obj.DrawnSpec = []; obj.drawFigure();
                    obj.App.say("Text box removed.");
                else
                    obj.Notes(k).pos = pos(1:2);
                end
                return
            end
            keep = ~strcmp(string({obj.Moved.tag}), tag);
            obj.Moved = obj.Moved(keep);
            if ~isempty(pos)
                obj.Moved(end+1) = struct('tag', tag, 'pos', pos);
                obj.App.say("Moved. Double-click it to put it back; the export keeps it where it is.");
            else
                obj.App.say("Put back where it is drawn.");
            end
        end

        function message(obj, txt)
            %MESSAGE  A line of text where the figure would be.
            delete(allchild(obj.Host));
            obj.Host.BackgroundColor = [1 1 1];
            g = uigridlayout(obj.Host, [1 1]);
            uilabel(g, Text=txt, HorizontalAlignment="center", WordWrap="on", ...
                FontSize=13, FontColor=[0.45 0.48 0.55]);
        end

        function k = figureSelection(obj)
            %FIGURESELECTION  The spectra ticked in the Data tab, as indices.
            v = obj.App.Ctrl.figSpectra.Value;
            if iscell(v), k = cell2mat(v); else, k = v; end
            k = reshape(sort(k), 1, []);
        end

        function f = exportFigureWindow(obj, how)
            %EXPORTFIGUREWINDOW  A fresh figure at the export size. HOW:
            %   "hidden" (saving, copying, the report: drawn off screen and
            %   closed after), "window" (Pop out: a RamanSuite window, its
            %   icon on it) or "matlab" (an ordinary MATLAB figure, for
            %   MATLAB's own property editor).
            if nargin < 2, how = "hidden"; end
            C = obj.App.Ctrl;
            switch how
                case "window"
                    ppi = get(groot, "ScreenPixelsPerInch");
                    wh = round([C.figW.Value C.figH.Value] / 2.54 * ppi);
                    f = obj.App.own(raman.app.ui.window(Color="w", Position=[60 60 wh], ...
                        Name="RamanSuite figure"));
                otherwise
                    f = obj.App.own(figure(Color="w", Units="centimeters", ...
                        Position=[2 2 C.figW.Value C.figH.Value], Name="RamanSuite figure", ...
                        NumberTitle="off", Visible=matlab.lang.OnOffSwitchState(how == "matlab")));
            end
            obj.App.LastFigure = f;
        end

        function [ax, data] = popOutFigure(obj, how)
            %POPOUTFIGURE  The same figure drawn at the export size, in a
            %   window as EXPORTFIGUREWINDOW says (hidden by default).
            if nargin < 2, how = "hidden"; end
            f = obj.exportFigureWindow(how);
            try
                spec = obj.figureSpec();
                out = raman.figures.studio(spec, f);
            catch ME
                close(f);
                uialert(obj.App.Fig, ME.message, "Could not draw that");
                ax = []; data = []; return
            end
            ax = out.axes; data = out.data;
            obj.App.FigData = data;
        end

        function showPopOut(obj)
            %SHOWPOPOUT  The figure in its own window, to look at: the export's
            %   proportions at a size that reads on screen. At the export's
            %   own size (8.5 cm wide, say) Windows will not make the window
            %   that narrow and the plot sits small in it; the saved files
            %   keep the export size either way (EXPORTFIGURE sets it).
            [ax, ~] = obj.popOutFigure("window");
            if isempty(ax), return, end
            f = obj.App.LastFigure;
            p = f.Position;
            k = max(1, 760 / p(3));
            scr = get(groot, "ScreenSize");
            k = min(k, 0.85 * scr(4) / p(4));
            f.Position(3:4) = round(p(3:4) * max(k, 1));
            movegui(f, "center");
        end

        function copyFigure(obj)
            %COPYFIGURE  The figure, at export size, onto the clipboard.
            [ax, ~] = obj.popOutFigure();
            if isempty(ax), return, end
            f = obj.App.LastFigure;
            try
                copygraphics(f, Resolution=obj.App.Ctrl.figDPI.Value);
                obj.App.say("Figure copied to the clipboard");
            catch ME
                uialert(obj.App.Fig, ME.message, "Could not copy");
            end
            close(f);
        end

        function target = exportFigure(obj, opts)
            %EXPORTFIGURE  Redraw at the export size and save it with its data.
            %   Into the project's 05 Figures/<section>/<name>/ by default, so
            %   the Report stage finds it; Elsewhere=true asks where.
            arguments
                obj
                opts.Elsewhere (1,1) logical = false
                opts.Name (1,1) string = ""
                opts.Replace (1,1) logical = false
            end
            target = "";
            C = obj.App.Ctrl;
            fmts = string.empty(1,0);
            for f = ["PNG" "PDF" "SVG" "TIF" "FIG"]
                if C.("fig" + f).Value, fmts(end+1) = lower(f); end %#ok<AGROW>
            end
            % The MATLAB figure is always kept as well: "Combine saved
            % figures" builds panels and insets from it.
            if ~isempty(fmts) && ~any(fmts == "fig"), fmts(end+1) = "fig"; end
            if isempty(fmts)
                uialert(obj.App.Fig, "Tick at least one format in the Export tab.", ...
                    "No format");
                return
            end
            name = opts.Name;
            if strlength(name) == 0, name = strtrim(string(C.figName.Value)); end
            if strlength(name) == 0, name = obj.defaultName(); end
            name = fileName(name);

            if opts.Elsewhere || isempty(obj.App.Project)
                start = name + ".png";
                if ~isempty(obj.App.Project)
                    start = fullfile(obj.App.Project.folder(obj.figureSection()), start);
                end
                [f, p] = uiputfile({'*.png', 'Image'}, "Save the figure as", start);
                figure(obj.App.Fig);
                if isequal(f, 0), return, end
                [~, name] = fileparts(f); name = string(name);
                folder = string(fullfile(p, name));
            else
                folder = string(fullfile(obj.App.Project.folder(obj.figureSection()), name));
                if isfolder(folder) && ~opts.Replace
                    a = uiconfirm(obj.App.Fig, sprintf("A figure called '%s' is " + ...
                        "already saved. Replace it?", name), "Figure exists", ...
                        Options=["Replace" "Keep both" "Cancel"], DefaultOption=2, CancelOption=3);
                    if a == "Cancel", return, end
                    if a == "Keep both"
                        i = 2;
                        while isfolder(folder + "_" + i), i = i + 1; end
                        name = name + "_" + i; folder = folder + "_" + i;
                    end
                end
            end
            [ax, data] = obj.popOutFigure();
            if isempty(ax), return, end
            target = fullfile(folder, name);
            try
                files = raman.figures.export(obj.App.LastFigure, target, ...
                    Data=data, Formats=fmts, Resolution=C.figDPI.Value, ...
                    Size=[C.figW.Value C.figH.Value] / 2.54, Notes=obj.figureNotes());
                cap = strtrim(strjoin(string(C.figCaption.Value), " "));
                if strlength(cap) > 0
                    fid = fopen(target + "_caption.txt", "w", "n", "UTF-8");
                    fprintf(fid, "%s", cap); fclose(fid);
                end
            catch ME
                if isgraphics(obj.App.LastFigure), close(obj.App.LastFigure); end
                uialert(obj.App.Fig, ME.message, "Export failed");
                return
            end
            close(obj.App.LastFigure);
            where = folder;
            if ~isempty(obj.App.Project) && startsWith(folder, obj.App.Project.Root)
                where = extractAfter(folder, strlength(obj.App.Project.Root) + 1);
            end
            C.figWhere.Text = "Saved: " + where + "  (" + numel(files) + " files)";
            C.figName.Value = "";
            obj.fillSaved();
            obj.App.wrote(folder, "Figure '%s' saved in %s", name, where);
        end

        function n = defaultName(obj)
            %DEFAULTNAME  A name from what is plotted: spectra_stack, fit_11K...
            C = obj.App.Ctrl;
            k = string(C.figKind.Value);
            switch k
                case "spectra", n = "spectra_" + string(C.figLayout.Value);
                case "peaks", n = "peaks_" + string(C.figQty.Value);
                case "fit"
                    n = "fit";
                    try n = "fit_" + string(obj.chosenFit().Name); catch, end
                case "physics", n = string(C.figCopyFrom.Value) + "_plot";
                case "combine", n = "combined";
                otherwise, n = "figure";
            end
        end

        function fillSaved(obj)
            %FILLSAVED  The figures saved in this project, newest first.
            w = obj.App.Ctrl.figWhere;
            if ~startsWith(w.Text, "Saved:")
                if isempty(obj.App.Project)
                    w.Text = "No project open: Save asks where.";
                else
                    sec = string(obj.App.Project.folder(obj.figureSection(), Create=false));
                    w.Text = "Saves into: " + extractAfter(sec, strlength(obj.App.Project.Root) + 1) + ...
                        filesep + "<name>" + filesep;
                end
            end
            lb = obj.App.Ctrl.figSaved;
            if isempty(obj.App.Project)
                lb.Items = {'(no project open: figures are saved where you choose)'};
                lb.ItemsData = {''}; return
            end
            T = raman.figures.saved(obj.App.Project.folder("figures", Create=false));
            if height(T) == 0
                lb.Items = {'(none yet)'}; lb.ItemsData = {''}; return
            end
            lb.Items = cellstr(T.Name + " · " + T.Section + "   " + ...
                string(T.Modified, "d MMM HH:mm"));
            lb.ItemsData = cellstr(T.Image);
        end

        function s = figureNotes(obj)
            %FIGURENOTES  What the provenance file should say about this figure.
            C = obj.App.Ctrl;
            lines = "plot: " + string(C.figKind.Value) + ", " + string(C.figLayout.Value);
            if string(C.figKind.Value) == "spectra"
                S = obj.spectrumSet();
                if ~isempty(S)
                    lines(end+1) = sprintf("data: %s, %d of %d spectra, %g to %g cm-1", ...
                        string(C.figSource.Items(strcmp(C.figSource.ItemsData, C.figSource.Value))), ...
                        numel(obj.figureSelection()), S.nSpectra, C.figLo.Value, C.figHi.Value);
                    if ~isempty(S.history)
                        lines(end+1) = "corrections: " + strjoin(string({S.history.op}), " -> ");
                    end
                end
            elseif string(C.figKind.Value) == "script"
                lines = [lines, "script:", string(C.figCode.Value)'];
            end
            if ~isempty(obj.App.Physics)
                lines(end+1) = "physics: " + obj.App.Physics.Name;
            end
            s = strjoin(lines, newline);
        end

        function key = figureSection(obj)
            %FIGURESECTION  Which Figures subfolder this figure belongs in.
            switch string(obj.App.Ctrl.figKind.Value)
                case {"spectra", "script"}, key = "figures.raw";
                case "fit",                 key = "figures.fit";
                otherwise,                  key = "figures.physics";
            end
        end
    end

    methods (Access = private)
        function S = spectrumSet(obj)
            S = [];
            key = string(obj.App.Ctrl.figSource.Value);
            if key == "__working__", S = obj.App.Working;
            elseif strlength(key) > 0 && ~isempty(obj.App.Sources)
                S = obj.App.Sources.get(key);
            end
            if ~isempty(S) && S.nSpectra == 0, S = []; end
        end

        function n = spectrumNames(~, S)
            n = "Spectrum " + (1:S.nSpectra);
            if ismember("Name", S.vars)
                m = string(S.meta.Name)';
                ok = strlength(m) > 0;
                n(ok) = m(ok);
            end
        end

        function [lo, hi] = span(~, S)
            if S.isShared, lo = min(S.x); hi = max(S.x); return, end
            lo = Inf; hi = -Inf;
            for k = 1:S.nSpectra
                s = S.get(k); lo = min(lo, min(s.x)); hi = max(hi, max(s.x));
            end
        end

        function s = qtyLabel(~, q)
            q = string(q);
            if isfield(raman.app.PeaksStage.LABELS, q), s = raman.app.PeaksStage.LABELS.(q)(1);
            else, s = "parameter " + q;
            end
        end
    end
end

% =========================================================================
function setList(d, items, data)
old = string(d.Value);
d.Items = cellstr(items); d.ItemsData = cellstr(data);
if any(string(data) == old), d.Value = char(old); end
end

function s = textOr(v, auto)
%TEXTOR  What a label field says: empty for automatic, a space for none.
v = string(v);
if strlength(v) == 0, s = string(auto); else, s = strtrim(v); end
end

function v = num(s)
v = str2double(s);
if ~isfinite(v), v = NaN; end
end

function s = shortValue(v)
%SHORTVALUE  A property value as one short line, written as MATLAB reads it.
if ischar(v) || isstring(v)
    s = "'" + string(v) + "'";
elseif islogical(v) && isscalar(v)
    s = string(mat2str(v));
elseif isnumeric(v) && numel(v) <= 4
    s = string(mat2str(v, 4));
elseif isa(v, "matlab.lang.OnOffSwitchState")
    s = "'" + string(v) + "'";
else
    s = "(" + class(v) + ")";
end
if strlength(s) > 40, s = extractBefore(s, 38) + "..."; end
end

function s = autoText(s, interp)
%AUTOTEXT  An automatic label, written for the chosen interpreter.
s = string(s);
switch interp
    case "latex"
        s = replace(s, ["cm^{-1}" "\chi''" "÷" "cm⁻¹" "²" "%"], ...
            ["cm$^{-1}$" "$\chi''$" "$\div$" "cm$^{-1}$" "$^2$" "\%"]);
    case "none"
        s = replace(s, ["cm^{-1}" "\chi''" "\_"], ["cm⁻¹" "χ''" "_"]);
end
end

function n = fileName(n)
%FILENAME  A name that is safe as a file and folder name everywhere.
n = regexprep(strtrim(string(n)), '[\/:*?"<>|\s]+', "_");
n = regexprep(n, "_+", "_");
if strlength(n) == 0, n = "figure"; end
end
