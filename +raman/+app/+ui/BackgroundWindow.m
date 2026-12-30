classdef BackgroundWindow < handle
%BACKGROUNDWINDOW  Model the background on its own, then hand it to the fit.
%
%   The spectrum on screen in the Fit stage, over its fit range. What the
%   background model is fitted to is chosen under "Fit to":
%
%     the data, with the peaks masked   the peaks are found and left out,
%                                       with a few FWHM around each and any
%                                       ranges typed under "Also leave out";
%     a curve through points I place    press Place points and click where
%                                       the background is: the model is
%                                       fitted to a smooth curve through
%                                       those points;
%     the data under a curve I place    the same points draw a line, and the
%                                       data at or below it are background.
%
%   Build a background from any of the background and continuum components
%   (several at once, if it takes more than one; a sloppy Gaussian asks
%   where its Gaussians sit, as in the Fit stage), fit it, look at what is
%   left over, or press Compare to have every background model tried and
%   ranked by AIC. Send to the fit replaces the background terms of the main
%   model with these, with their fitted values and bounds as starting
%   point; tick "hold it fixed" to keep them there in the main fit.
%
%       w = raman.app.ui.BackgroundWindow(app, fitStage);
%
%   See also raman.fit.detectPeaks, raman.fit.autoBounds, raman.app.FitStage

    properties
        App                     % the RamanApp
        Stage                   % the raman.app.FitStage it belongs to
        Fig
        Ax
        ResAx
        Ctrl = struct()
        Model                   % raman.fit.Model: the background being built
        Result                  % raman.fit.Result of the last background fit
        x (:,1) double = []     % the fit range of the spectrum on screen
        y (:,1) double = []
        Use (:,1) logical = []  % true where a data point is fitted as background
        Anchors (:,2) double = zeros(0, 2)  % points placed by hand, [x y]
        Name (1,1) string = ""
        Note (1,1) string = ""  % a warning about the points, shown in the summary
        Grab = []               % a drag in progress: a point, or the curve
        Sliders = []            % (no longer shown; kept so old scripts find it empty)
        Tuner = []              % raman.app.ui.ParamTuner: the parameter cards
        Library = []            % raman.app.ui.ModelLibrary: the shapes to add
        Diag = []               % raman.app.ui.InfoPanel: how the model does
        CompareCard = []
        SelName (1,1) string = ""       % the row selected there ("term.param")
        SelTerm (1,1) string = ""       % its term (Delete removes it)
        SliderParam (1,1) string = ""   % the parameter on the slider
        SpanFor (1,1) string = ""       % the parameter the ± span was set for
        RowNames string = strings(0, 1) % "term.param" of each table row
        Sliding (1,1) logical = false   % a slide in progress (one undo step)
    end

    methods
        function obj = BackgroundWindow(app, stage)
            obj.App = app;
            obj.Stage = stage;
            obj.build();
            obj.reload();
        end

        function build(obj)
            th = raman.app.ui.Theme.colors();
            obj.Fig = obj.App.own(raman.app.ui.window(Name="Background model", ...
                Position=RamanApp.fitToScreen([1440 880]), Color=th.Workspace));
            % Centred by fitToScreen, clear of the taskbar (movegui centred
            % it on the whole screen, its bottom bar under the taskbar).
            % Three columns of cards: what counts as background and the model
            % built of it; the plot, its residual and how well it does; the
            % model's parameters, each on a card of its own.
            g = uigridlayout(obj.Fig, [1 3], ColumnSpacing=8, Padding=[10 10 10 10], ...
                BackgroundColor=th.Workspace);
            g.ColumnWidth = {400, '1x', 260};

            % ---- left: what is background, the model, what to do with it ----
            L = uigridlayout(g, [5 1], RowSpacing=8, Padding=[0 0 0 0], ...
                BackgroundColor=th.Workspace);
            L.RowHeight = {178, '1x', 34, 0, 46};

            whatCard = raman.app.ui.Card(L, "What is background", App=obj.App, ...
                Undock=false, Fold="rows");
            m = uigridlayout(whatCard.Body, [4 4], RowSpacing=6, ColumnSpacing=6, ...
                Padding=[10 8 10 8], BackgroundColor=[1 1 1]);
            m.RowHeight = {24, 24, 24, 26}; m.ColumnWidth = {'fit', 70, 'fit', '1x'};
            uilabel(m, Text="Fit to");
            obj.Ctrl.mode = uidropdown(m, ...
                Items={'the data, with the peaks masked', ...
                       'a curve through points I place', ...
                       'the data under a curve I place'}, ...
                ItemsData={'mask', 'curve', 'under'}, Value='mask', ...
                Tooltip="What the background model is fitted to", ...
                ValueChangedFcn=@(~,~) obj.onMode());
            obj.Ctrl.mode.Layout.Column = [2 4];
            uilabel(m, Text="Threshold");
            obj.Ctrl.sigma = uispinner(m, Value=3, Limits=[0.5 100], Step=0.5, ...
                Tooltip="A peak stands this many noise sigmas above its " + ...
                        "surroundings. Low values find noise as peaks and " + ...
                        "mask almost everything.", ...
                ValueChangedFcn=@(~,~) obj.remask());
            uilabel(m, Text="Mask width");
            obj.Ctrl.width = uispinner(m, Value=1.5, Limits=[0.25 10], Step=0.25, ...
                ValueDisplayFormat="%.2g × FWHM", ...
                Tooltip="How far either side of each peak is left out, in FWHM", ...
                ValueChangedFcn=@(~,~) obj.remask());
            uilabel(m, Text="Also leave out");
            obj.Ctrl.extra = uieditfield(m, Value="", Placeholder="e.g. 140-170, 610-700", ...
                Tooltip="Ranges to mask as well, as from-to pairs separated by commas", ...
                ValueChangedFcn=@(~,~) obj.remask());
            obj.Ctrl.extra.Layout.Column = [2 4];
            obj.Ctrl.place = uibutton(m, "state", Text="Place points", ...
                Tooltip="While pressed, a click on the plot places a point " + ...
                        "where the background is; drag a point to move it, " + ...
                        "right-click it to remove it", ...
                ValueChangedFcn=@(~,~) obj.onPlace());
            obj.Ctrl.place.Layout.Column = [1 2];
            uibutton(m, Text="Clear points", ...
                ButtonPushedFcn=@(~,~) obj.clearAnchors());
            obj.Ctrl.nPoints = uilabel(m, Text="no points placed", ...
                FontColor=[0.40 0.42 0.48]);

            % The model: the shapes to add it from, its formula, its terms,
            % what it may do, how it stands.
            modelCard = raman.app.ui.Card(L, "Background model", App=obj.App, ...
                Undock=false, Fold="rows");
            mg = uigridlayout(modelCard.Body, [6 1], RowSpacing=6, Padding=[10 8 10 8]);
            Lib = raman.model.library(AsTable=true);
            names = Lib.Name(ismember(Lib.Kind, ["background" "continuum"]));
            % The library exactly as tall as its tiles (three to a row, 68 px
            % a row; past five rows it scrolls); the formula is centred in
            % what is left, so no loose gap opens anywhere.
            libH = min(ceil(numel(names) / 3), 5) * 68 + 4;
            mg.RowHeight = {libH, '1x', 28, 28, 'fit', 0};
            obj.Library = raman.app.ui.ModelLibrary(mg, Names=names(:)', ...
                OnPick=@(nm) obj.addFromLibrary(nm));
            obj.Ctrl.formula = uilabel(mg, Text="", Interpreter="latex", FontSize=14, ...
                WordWrap="on", HorizontalAlignment="center", VerticalAlignment="center");
            t = uigridlayout(mg, [1 3], Padding=[0 0 0 0], ColumnSpacing=6);
            t.ColumnWidth = {'fit', '1x', 'fit'};
            uilabel(t, Text="Term");
            obj.Ctrl.terms = uidropdown(t, Items={'(none)'}, ...
                Tooltip="The terms of the model; Remove (or Delete) takes the one shown away", ...
                ValueChangedFcn=@(src,~) obj.onTermPick(string(src.Value)));
            uibutton(t, Text="Remove", ButtonPushedFcn=@(~,~) obj.removeTerm());
            c = uigridlayout(mg, [1 2], Padding=[0 0 0 0], ColumnSpacing=6);
            c.ColumnWidth = {'fit', '1x'};
            uilabel(c, Text="Condition");
            obj.Ctrl.rule = uidropdown(c, ...
                Items={'each term ≥ 0', '0 ≤ background ≤ data, each term ≥ 0', 'free'}, ...
                ItemsData={'pos', 'le0', 'free'}, Value='pos', ...
                ValueChangedFcn=@(~,~) obj.draw(), ...
                Tooltip="What the background may do: every term positive; " + ...
                        "also never above the data; or anything");
            obj.Ctrl.summary = uilabel(mg, Text="", WordWrap="on", ...
                FontColor=[0.20 0.30 0.45]);
            % Kept out of sight, as the record scripts and tests read: the
            % component list, the plain table, the single slider.
            hid = uigridlayout(mg, [1 3], Padding=[0 0 0 0], Visible="off");
            obj.Ctrl.comp = uidropdown(hid, Items={'linear'});
            obj.Ctrl.table = uitable(hid, RowName={}, SelectionType="row", ...
                ColumnName={'Term', 'Parameter', 'Value', 'Lower', 'Upper', 'Fix'}, ...
                ColumnEditable=[false false true true true true], ...
                CellEditCallback=@(~,ev) obj.onEdit(ev), ...
                SelectionChangedFcn=@(~,~) obj.syncSlider());
            sl = uigridlayout(hid, [1 4], Padding=[0 0 0 0]);
            obj.Ctrl.sliderName = uilabel(sl, Text="");
            obj.Ctrl.slider = uislider(sl, MajorTicks=[], MinorTicks=[], ...
                ValueChangingFcn=@(~,ev) obj.onSlide(ev.Value, false), ...
                ValueChangedFcn=@(src,~) obj.onSlide(src.Value, true));
            obj.Ctrl.sliderValue = uilabel(sl, Text="");
            obj.Ctrl.sliderSpan = uieditfield(sl, "numeric", Value=0, Limits=[0 Inf], ...
                ValueChangedFcn=@(~,~) obj.centreSlider());
            modelCard.addTool("Fit background", @() obj.fitBackground(), Icon="run", ...
                Primary=true, Tooltip="Fit this model to the background points");
            modelCard.addTool("", @() obj.reload(), Icon="reset", ...
                Tooltip="Reset" + newline + "Start again from the fit's own background terms");

            % ---- every model, ranked (folded until wanted) ----
            obj.CompareCard = raman.app.ui.Card(L, "Compare models", App=obj.App, ...
                Undock=false, Fold="rows");
            cg = uigridlayout(obj.CompareCard.Body, [1 1], Padding=[10 8 10 8]);
            obj.Ctrl.compare = uitable(cg, RowName={}, SelectionType="row", ...
                ColumnName={'Model', 'R²', 'χ²ᵣ', 'AIC', 'Free'}, ...
                ColumnWidth={'2x', 64, 64, 60, 38}, ...
                Tooltip="Click a row to load that model", ...
                SelectionChangedFcn=@(src,~) obj.pickCompared(src));
            obj.CompareCard.addTool("Compare", @() obj.compare(), Icon="batch", ...
                Tooltip="Compare models" + newline + "Fit every background and " + ...
                        "continuum component (alone, and with a constant) to the " + ...
                        "same points, ranked by AIC");

            % ---- what to do with it ----
            % A bar of the cards' own look, its edges in line with theirs.
            bar = uipanel(L, BorderType="line", BackgroundColor=th.Card, Tag="card");
            if isprop(bar, "BorderColor"), bar.BorderColor = th.Border; end
            bar.Layout.Row = 5;
            s = uigridlayout(bar, [1 4], Padding=[8 6 8 6], ColumnSpacing=10, ...
                BackgroundColor=th.Card);
            s.ColumnWidth = {80, '1x', 'fit', 110};
            uibutton(s, Text="Close", ButtonPushedFcn=@(~,~) delete(obj.Fig));
            uilabel(s, Text="");
            obj.Ctrl.hold = uicheckbox(s, Text="hold it fixed", Value=false, ...
                Tooltip="Send every background parameter fixed, so the main " + ...
                        "fit moves only the peaks on top of it");
            uibutton(s, Text="Send to fit", FontWeight="bold", ...
                Tooltip="Replace the background terms of the main model with " + ...
                        "these, values and bounds included", ...
                ButtonPushedFcn=@(~,~) obj.sendToFit());

            % ---- middle: the spectrum, the points, the background; how it does ----
            plotCard = raman.app.ui.Card(g, "Background fit", App=obj.App);
            % Undo and redo: one history for every window of the app (Ctrl+Z,
            % Ctrl+Y work here too).
            plotCard.addTool("↶", @() obj.App.undo(), ...
                Tooltip="Undo the last change, here or in the fit (Ctrl+Z)");
            plotCard.addTool("↷", @() obj.App.redo(), ...
                Tooltip="Redo (Ctrl+Y)");
            R = uigridlayout(plotCard.Body, [3 1], RowSpacing=4, Padding=[6 4 6 6]);
            R.RowHeight = {'1x', 130, 64};
            obj.Ax = uiaxes(R);
            obj.ResAx = uiaxes(R);
            obj.Diag = raman.app.ui.InfoPanel(R);
            obj.Ax.ButtonDownFcn = @(~,ev) obj.onAxesClick(ev);
            % The wheel zooms; presses are the window's own (points, and
            % dragging the background into shape: ONAXESCLICK).
            obj.Ax.Interactions = zoomInteraction;
            % Delete removes the selected term (Ctrl+Z: back).
            setappdata(obj.Fig, "OnDelete", @() obj.deleteSelected());

            % ---- right: each parameter on a card ----
            % Folds sideways to a strip, or opens in a small window of its
            % own; either way the plot takes the column.
            parCard = raman.app.ui.Card(g, "Parameters", App=obj.App, Fold="cols");
            parCard.UndockSize = [300 420];
            pg = uigridlayout(parCard.Body, [1 1], Padding=[6 6 6 6]);
            obj.Tuner = raman.app.ui.ParamTuner(pg, ...
                OnChange=@(name, field, v, final) obj.onRowChange(name, field, v, final), Compact=true);

            obj.Ctrl.comp.Items = cellstr(names);
            if ismember("linear", names), obj.Ctrl.comp.Value = 'linear'; end
            raman.app.ui.Theme.apply(obj.Fig);
            obj.CompareCard.fold(true);
        end

        function addFromLibrary(obj, name)
            %ADDFROMLIBRARY  A tile of the library clicked: that component is
            %   added, seeded from the background points.
            obj.Ctrl.comp.Value = char(name);
            obj.addTerm();
        end

        function onTermPick(obj, label)
            if label == "(none)", return, end
            obj.SelTerm = label;
        end

        function reload(obj)
            %RELOAD  The spectrum and fit range on screen in the Fit stage, and
            %   the background terms its model has now. Points placed by hand
            %   are kept while the spectrum is the same one.
            s = obj.Stage.fitSpectrumNow();
            if isempty(s), return, end
            [obj.x, obj.y] = obj.Stage.fitData(s);
            if string(s.name) ~= obj.Name
                obj.Anchors = zeros(0, 2);
            end
            if ~isempty(obj.Model), obj.remember("reset"); end
            obj.Name = string(s.name);
            M = raman.fit.Model(Name="background");
            F = obj.App.Model;
            for t = 1:F.nTerms
                T = F.Terms(t);
                if T.Comp.Kind == "peak", continue, end
                M = M.add(T.Comp, Label=T.Label, P0=T.P0, Lower=T.Lower, ...
                    Upper=T.Upper, Fixed=T.Fixed);
            end
            if M.nTerms == 0
                M = M.add("linear", SeedX=obj.x, SeedY=obj.y);
            end
            obj.Model = M;
            obj.Result = [];
            obj.Fig.Name = "Background model · " + obj.Name;
            obj.remask();
        end

        % -----------------------------------------------------------------
        %  Which points are background
        % -----------------------------------------------------------------
        function remask(obj)
            %REMASK  Which data points are fitted, as "Fit to" says: all but
            %   the peaks found (each with a window of Mask width x its FWHM)
            %   and the ranges typed in; or those at or under the curve
            %   through the points placed. With "a curve through points I
            %   place" no data point is fitted, the curve is.
            x = obj.x; y = obj.y;
            obj.Note = "";
            mode = obj.mode();
            use = true(size(x));
            if mode == "mask" && numel(x) >= 7
                try
                    P = raman.fit.detectPeaks(x, y, Sigma=obj.Ctrl.sigma.Value, ...
                        Shoulders=true);
                    for i = 1:height(P)
                        w = max(P.Width(i), 2 * median(diff(x)));
                        use(abs(x - P.Position(i)) <= obj.Ctrl.width.Value * w) = false;
                    end
                catch
                end
            end
            for r = obj.extraRanges()'
                use(x >= r(1) & x <= r(2)) = false;
            end
            switch mode
                case "curve"
                    use(:) = false;
                    if isempty(obj.Anchors)
                        obj.Note = "Press Place points and click where the " + ...
                            "background is.";
                    end
                case "under"
                    if isempty(obj.Anchors)
                        use(:) = false;
                        obj.Note = "Press Place points and click along the " + ...
                            "background: the data at or under that line are fitted.";
                    else
                        [c, in] = obj.curveAt(x);
                        use = use & in & y <= c + 2 * obj.noise();
                    end
            end
            if mode == "mask" && nnz(use) < max(5, numel(x) * 0.05)
                obj.Note = "Almost everything is masked: raise the threshold, " + ...
                    "lower Mask width, or place points by hand.";
            end
            obj.Use = use;
            obj.Result = [];
            enable = matlab.lang.OnOffSwitchState(mode == "mask");
            obj.Ctrl.sigma.Enable = enable;
            obj.Ctrl.width.Enable = enable;
            obj.refreshTable();
            obj.draw();
        end

        function m = mode(obj)
            m = string(obj.Ctrl.mode.Value);
        end

        function onMode(obj)
            if obj.mode() ~= "mask" && isempty(obj.Anchors) && ~obj.Ctrl.place.Value
                obj.Ctrl.place.Value = true;
                obj.onPlace();
                return
            end
            obj.remask();
        end

        function R = extraRanges(obj)
            %EXTRARANGES  "140-170, 610-700" as a two-column matrix.
            R = zeros(0, 2);
            t = strtrim(string(obj.Ctrl.extra.Value));
            if strlength(t) == 0, return, end
            for part = strsplit(t, [",", ";"])
                v = str2double(regexp(part, "-?\d+(\.\d+)?", "match"));
                if numel(v) >= 2 && all(isfinite(v(1:2)))
                    R(end+1, :) = sort(v(1:2)); %#ok<AGROW>
                end
            end
        end

        function s = noise(obj)
            %NOISE  The point-to-point noise of the spectrum, robustly.
            d = diff(obj.y);
            s = 1.4826 * median(abs(d - median(d))) / sqrt(2);
            if ~isfinite(s), s = 0; end
        end

        function [xs, ys] = targets(obj)
            %TARGETS  What the background model is fitted to: the data points
            %   in Use, or the curve through the points placed, sampled at the
            %   data's own x between the first point and the last.
            if obj.mode() == "curve"
                A = obj.Anchors;
                if isempty(A)
                    xs = zeros(0, 1); ys = xs;
                elseif size(A, 1) == 1
                    xs = obj.x; ys = repmat(A(1, 2), size(xs));
                else
                    [ys, in] = obj.curveAt(obj.x);
                    xs = obj.x(in); ys = ys(in);
                    if numel(xs) < size(A, 1)
                        xs = A(:, 1); ys = A(:, 2);
                    end
                end
            else
                xs = obj.x(obj.Use); ys = obj.y(obj.Use);
            end
        end

        % -----------------------------------------------------------------
        %  Points placed by hand
        % -----------------------------------------------------------------
        function [c, in] = curveAt(obj, xq)
            %CURVEAT  The smooth curve through the points placed (a shape-
            %   preserving cubic, so it does not overshoot between them), and
            %   which xq lie between the first point and the last. One point
            %   is a flat line through it.
            A = obj.Anchors;
            c = nan(size(xq)); in = false(size(xq));
            if isempty(A), return, end
            if size(A, 1) == 1
                c(:) = A(1, 2); in(:) = true; return
            end
            in = xq >= A(1, 1) & xq <= A(end, 1);
            c(in) = pchip(A(:, 1), A(:, 2), xq(in));
        end

        function onPlace(obj)
            on = obj.Ctrl.place.Value;
            if on
                obj.Fig.Pointer = "crosshair";
                if obj.mode() == "mask"
                    obj.Ctrl.mode.Value = 'curve';
                end
            else
                obj.Fig.Pointer = "arrow";
            end
            obj.remask();
        end

        function onAxesClick(obj, ev)
            %ONAXESCLICK  A press on the plot.
            %   With Place points pressed: on a point, drag it to move it
            %   (right-click removes it); elsewhere, a click places a point.
            %   Otherwise: on the background curve, drag it to reshape it,
            %   a plain drag bends it where it was grabbed, with Shift it
            %   moves up and down as a whole.
            if isempty(obj.x), return, end
            sel = string(obj.Fig.SelectionType);
            p = ev.IntersectionPoint(1:2);
            if obj.Ctrl.place.Value
                i = obj.anchorAt(p(1), p(2));
                if i > 0 && sel == "alt"
                    obj.removeAnchor(i);
                elseif i > 0
                    obj.beginAnchorDrag(i);
                elseif sel ~= "alt"
                    obj.placeAnchor(p(1), p(2));
                end
                return
            end
            if sel == "alt", return, end
            if obj.nearCurve(p(1), p(2))
                obj.beginShapeDrag(p, sel == "extend");      % Shift-press: "extend"
            end
        end

        function i = anchorAt(obj, px, py)
            %ANCHORAT  The point placed within about 1.5% of the axes of
            %   (px, py), or 0.
            i = 0;
            A = obj.Anchors;
            if isempty(A), return, end
            xl = xlim(obj.Ax); yl = ylim(obj.Ax);
            d = hypot((A(:,1) - px) / diff(xl), (A(:,2) - py) / diff(yl));
            [dm, k] = min(d);
            if dm < 0.015, i = k; end
        end

        function placeAnchor(obj, px, py)
            %PLACEANCHOR  Add a point at (px, py).
            if px < min(obj.x) || px > max(obj.x), return, end
            obj.remember("place a point");
            A = obj.Anchors;
            if ~isempty(A)
                A(abs(A(:,1) - px) < eps(px) * 10, :) = [];
            end
            A = sortrows([A; px py], 1);
            obj.Anchors = A;
            if obj.mode() == "mask"
                obj.Ctrl.mode.Value = 'curve';
            end
            obj.remask();
        end

        function removeAnchor(obj, i)
            %REMOVEANCHOR  Take point I away (a right-click on it).
            if i < 1 || i > size(obj.Anchors, 1), return, end
            obj.remember("remove a point");
            obj.Anchors(i, :) = [];
            obj.remask();
        end

        function beginAnchorDrag(obj, i)
            %BEGINANCHORDRAG  Move point I with the mouse until it comes up.
            obj.remember("move a point");
            obj.Grab = struct('kind', "anchor", 'i', i);
            obj.Fig.WindowButtonMotionFcn = @(~,~) obj.moveAnchor();
            obj.Fig.WindowButtonUpFcn = @(~,~) obj.endDrag();
        end

        function moveAnchor(obj, cp)
            g = obj.Grab;
            if isempty(g) || g.kind ~= "anchor", return, end
            if nargin < 2, cp = obj.Ax.CurrentPoint(1, 1:2); end
            cp(1) = min(max(cp(1), min(obj.x)), max(obj.x));
            obj.Anchors(g.i, :) = cp;
            [obj.Anchors, o] = sortrows(obj.Anchors, 1);
            obj.Grab.i = find(o == g.i, 1);
            obj.draw();
            drawnow limitrate
        end

        function clearAnchors(obj)
            obj.remember("clear the points");
            obj.Anchors = zeros(0, 2);
            obj.remask();
        end

        % -----------------------------------------------------------------
        %  Reshaping the background with the mouse
        % -----------------------------------------------------------------
        function tf = nearCurve(obj, px, py)
            %NEARCURVE  Is (px, py) within about 25 pixels of the model?
            tf = false;
            M = obj.Model;
            if isempty(M) || M.nTerms == 0, return, end
            pix = getpixelposition(obj.Ax);
            yc = M.eval(M.start(), px);
            tf = abs(yc - py) / (diff(obj.Ax.YLim) / max(pix(4), 1)) <= 25;
        end

        function beginShapeDrag(obj, p, whole)
            %BEGINSHAPEDRAG  The model follows the grabbed point. WHOLE: only
            %   the parameter that lifts it as a whole (a constant, an
            %   offset) moves; otherwise the free parameters change as
            %   little as they can elsewhere while the curve passes through
            %   the pointer, grabbed near an end it bends there, in the
            %   middle it bows.
            M = obj.Model;
            [free, P0, lo, hi] = obj.packed(M);
            if ~any(free), return, end
            xf = linspace(min(obj.x), max(obj.x), 300)';
            fi = find(free);
            J = zeros(numel(xf), numel(fi)); j0 = zeros(1, numel(fi));
            f0 = M.eval(P0, xf); g0 = M.eval(P0, p(1));
            for k = 1:numel(fi)
                h = 1e-4 * max(abs(P0(fi(k))), 1);
                q = P0; q(fi(k)) = q(fi(k)) + h;
                J(:, k) = (M.eval(q, xf) - f0) / h;
                j0(k) = (M.eval(q, p(1)) - g0) / h;
            end
            if whole
                % The parameter whose effect is the same everywhere.
                c = std(J, 0, 1) ./ max(abs(mean(J, 1)), eps);
                c(abs(mean(J, 1)) < eps) = Inf;
                [cm, k] = min(c);
                if ~(cm < 1e-3), whole = false; else, v = zeros(numel(fi), 1); v(k) = 1; end
            end
            if ~whole
                L = 0.15 * (max(obj.x) - min(obj.x));
                w = 1 - exp(-((xf - p(1)) / L).^2);
                A = J' * (w .* J);
                A = A + 1e-9 * max(trace(A), eps) * eye(size(A));
                v = A \ j0';
            end
            if ~(abs(j0 * v) > eps), return, end
            obj.remember("reshape the background");
            obj.Grab = struct('kind', "shape", 'y0', p(2), 'P0', P0, 'fi', fi, ...
                'dir', v / (j0 * v), 'lo', lo, 'hi', hi);
            obj.Fig.Pointer = "fleur";
            obj.Fig.WindowButtonMotionFcn = @(~,~) obj.moveShape();
            obj.Fig.WindowButtonUpFcn = @(~,~) obj.endDrag();
        end

        function moveShape(obj, cp)
            g = obj.Grab;
            if isempty(g) || g.kind ~= "shape", return, end
            if nargin < 2, cp = obj.Ax.CurrentPoint(1, 1:2); end
            P = g.P0;
            P(g.fi) = P(g.fi) + reshape(g.dir * (cp(2) - g.y0), 1, []);
            P = min(max(P, g.lo), g.hi);
            M = obj.unpacked(obj.Model, P);
            if obj.breaksMore(M), return, end       % held to the condition
            obj.Model = M;
            obj.Result = [];
            obj.drawQuick();
            drawnow limitrate
        end

        function endDrag(obj)
            obj.Fig.WindowButtonMotionFcn = [];
            obj.Fig.WindowButtonUpFcn = [];
            obj.Fig.Pointer = "arrow";
            if obj.Ctrl.place.Value, obj.Fig.Pointer = "crosshair"; end
            g = obj.Grab; obj.Grab = [];
            if isempty(g), return, end
            if g.kind == "anchor", obj.remask(); else, obj.refreshTable(); obj.draw(); end
        end

        function [free, P, lo, hi] = packed(~, M)
            %PACKED  The model's values, bounds and which are free, packed.
            free = []; P = []; lo = []; hi = [];
            for t = 1:M.nTerms
                T = M.Terms(t);
                free = [free, ~T.Fixed & strlength(T.Tie) == 0]; %#ok<AGROW>
                P = [P, T.P0]; lo = [lo, T.Lower]; hi = [hi, T.Upper]; %#ok<AGROW>
            end
            free = logical(free);
        end

        function M = unpacked(~, M, P)
            %UNPACKED  Packed values P back into the model's terms.
            i0 = 0;
            for t = 1:M.nTerms
                n = numel(M.Terms(t).P0);
                M.Terms(t).P0 = reshape(P(i0 + (1:n)), 1, []);
                i0 = i0 + n;
            end
        end

        % -----------------------------------------------------------------
        %  The condition (each term >= 0; also under the data)
        % -----------------------------------------------------------------
        function [v, msg] = violation(obj, M)
            %VIOLATION  How far model M is outside the condition chosen under
            %   Condition (0: inside it), and what it does wrong, in words.
            v = 0; msg = "";
            if nargin < 2, M = obj.Model; end
            if isempty(M) || M.nTerms == 0 || isempty(obj.x), return, end
            rule = string(obj.Ctrl.rule.Value);
            if rule == "free", return, end
            p = M.start();
            Yt = M.evalTerms(p, obj.x);
            [lowest, i] = min(Yt(:));
            if lowest < 0
                v = -lowest;
                [r, ~] = ind2sub(size(Yt), i);
                msg = sprintf("goes below zero (%.4g at %.4g)", lowest, obj.x(r));
            end
            if rule == "le0"
                [xs, ys] = obj.targets();
                if ~isempty(xs)
                    slack = 0; if obj.mode() ~= "curve", slack = 2 * obj.noise(); end
                    [over, j] = max(M.eval(p, xs) - ys - slack);
                    if over > 0
                        v = v + over;
                        txt = sprintf("rises above the data (by %.4g at %.4g)", over, xs(j));
                        if strlength(msg) > 0, msg = msg + " and " + txt; else, msg = txt; end
                    end
                end
            end
        end

        function tf = breaksMore(obj, M)
            %BREAKSMORE  Would M be further outside the condition than the
            %   model now? (A change that brings it back is always allowed.)
            v1 = obj.violation(M);
            if v1 <= 0, tf = false; return, end
            v0 = obj.violation(obj.Model);
            tf = v1 > v0 * (1 + 1e-9) + eps;
        end

        % -----------------------------------------------------------------
        %  The slider
        % -----------------------------------------------------------------
        function syncSlider(obj)
            %SYNCSLIDER  The slider on the parameter selected in the table
            %   (the first free one, if none is), between its bounds, or
            %   around its value where a bound is infinite.
            D = obj.Ctrl.table.Data;
            obj.SliderParam = "";
            if isempty(D) || height(D) == 0
                obj.Ctrl.slider.Enable = "off"; obj.Ctrl.sliderName.Text = "";
                obj.Ctrl.sliderValue.Text = ""; return
            end
            sel = obj.Ctrl.table.Selection;
            if isempty(sel)
                r = find(~D.Fix, 1); if isempty(r), r = 1; end
            else
                r = sel(1);
            end
            v = D.Value(r); lo = D.Lower(r); hi = D.Upper(r);
            name = obj.RowNames(r);
            if name ~= obj.SpanFor
                % A quarter of the value either side (a tenth of the bounds'
                % width for a value at zero): fine enough to see the curve
                % move, not fling it. The ± box changes it.
                span = 0.25 * abs(v);
                if span == 0
                    span = 1;
                    if isfinite(lo) && isfinite(hi) && hi > lo, span = (hi - lo) / 10; end
                end
                obj.Ctrl.sliderSpan.Value = span;
                obj.SpanFor = name;
            end
            obj.SliderParam = name;
            obj.Ctrl.slider.Enable = matlab.lang.OnOffSwitchState(~D.Fix(r));
            obj.Ctrl.sliderName.Text = raman.app.ui.Theme.paramLabel(obj.SliderParam);
            obj.Ctrl.sliderName.Tooltip = obj.SliderParam;
            obj.centreSlider(v, lo, hi);
        end

        function centreSlider(obj, v, lo, hi)
            %CENTRESLIDER  The slider from value - span to value + span (the ±
            %   box), inside the parameter's bounds.
            if strlength(obj.SliderParam) == 0, return, end
            if nargin < 2
                [t, p] = obj.Model.paramIndex(obj.SliderParam);
                T = obj.Model.Terms(t); v = T.P0(p); lo = T.Lower(p); hi = T.Upper(p);
            end
            span = obj.Ctrl.sliderSpan.Value;
            if ~(span > 0), span = max(abs(v), 1); end
            a = max(v - span, lo); b = min(v + span, hi);
            if ~(b > a), a = v - span; b = v + span; end
            obj.Ctrl.slider.Limits = [a b];
            obj.Ctrl.slider.Value = min(max(v, a), b);
            obj.Ctrl.sliderValue.Text = sprintf("%.5g", v);
        end

        function onSlide(obj, v, final)
            %ONSLIDE  The slider moved: the parameter takes the value and the
            %   curve follows; on release the table catches up.
            if strlength(obj.SliderParam) == 0, return, end
            if ~obj.Sliding
                obj.remember("slide " + obj.SliderParam);
                obj.Sliding = true;
            end
            try
                M = obj.Model.setParam(obj.SliderParam, Value=v);
            catch
                return
            end
            % Held to the condition: a value that takes the background further
            % outside it is not taken (the slider goes back).
            if obj.breaksMore(M)
                [t, p] = obj.Model.paramIndex(obj.SliderParam);
                obj.Ctrl.slider.Value = min(max(obj.Model.Terms(t).P0(p), ...
                    obj.Ctrl.slider.Limits(1)), obj.Ctrl.slider.Limits(2));
            else
                obj.Model = M;
                obj.Result = [];
                obj.Ctrl.sliderValue.Text = sprintf("%.5g", v);
                if final, obj.draw(); else, obj.drawQuick(); end
                drawnow limitrate
            end
            if final
                obj.Sliding = false;
                sel = obj.Ctrl.table.Selection;
                obj.refreshTable();
                if ~isempty(sel), obj.Ctrl.table.Selection = sel; end
                obj.centreSlider();         % centred on the new value
            end
        end

        % -----------------------------------------------------------------
        %  Undo, redo: the app's one history (RamanApp.remember)
        % -----------------------------------------------------------------
        function remember(obj, what)
            obj.App.remember("background model, " + what, @() obj.state(), @(S) obj.restore(S));
        end

        function S = state(obj)
            if ~isvalid(obj) || ~isgraphics(obj.Fig)
                error("raman:app:closed", "The background window is closed.");
            end
            S = struct('Model', obj.Model, 'Anchors', obj.Anchors, 'Result', obj.Result);
        end

        function restore(obj, S)
            obj.Model = S.Model; obj.Anchors = S.Anchors;
            obj.remask();
            obj.Result = S.Result;
            obj.draw();
            figure(obj.Fig);
        end

        % -----------------------------------------------------------------
        %  The model
        % -----------------------------------------------------------------
        function addTerm(obj)
            name = string(obj.Ctrl.comp.Value);
            [xs, ys] = obj.targets();
            if numel(xs) < 2
                uialert(obj.Fig, "There are no background points yet: place " + ...
                    "some, or fit to the data with the peaks masked.", "No points");
                return
            end
            if name == "sloppyGauss"
                obj.Stage.askSloppyGauss(xs, ys, obj.Model, ...
                    @(M, ~) obj.setModel(raman.fit.autoBounds(M, xs, ys, Mode="fill")));
                return
            end
            try
                M = obj.Model.add(name, SeedX=xs, SeedY=ys);
                M = raman.fit.autoBounds(M, xs, ys, Only=M.labels(end));
                M = raman.fit.seedShape(M, M.labels(end), xs, ys);
            catch ME
                uialert(obj.Fig, ME.message, "Could not add that");
                return
            end
            obj.setModel(M, "add " + name);
        end

        function setModel(obj, M, what)
            if nargin < 3, what = "change the model"; end
            obj.remember(what);
            obj.Model = M; obj.Result = [];
            obj.refreshTable(); obj.draw();
        end

        function deleteSelected(obj)
            %DELETESELECTED  The Delete key: the selected term goes, not
            %   while a box is being typed in.
            try
                h = obj.Fig.CurrentObject;
                if ~isempty(h) && (isa(h, "matlab.ui.control.EditField") || ...
                        isa(h, "matlab.ui.control.NumericEditField")), return, end
            catch
            end
            if isempty(obj.Model) || obj.Model.nTerms == 0, return, end
            if strlength(obj.SelTerm) == 0
                obj.App.say("Select a term's row first, then press Delete."); return
            end
            obj.setModel(obj.Model.remove(obj.SelTerm), "remove " + obj.SelTerm);
            obj.SelTerm = "";
        end

        function removeTerm(obj)
            if obj.Model.nTerms == 0, return, end
            label = obj.Model.labels(end);
            if strlength(obj.SelTerm) > 0 && ismember(obj.SelTerm, obj.Model.labels)
                obj.setModel(obj.Model.remove(obj.SelTerm), "remove " + obj.SelTerm);
                obj.SelTerm = ""; obj.SelName = "";
                return
            end
            sel = obj.Ctrl.table.Selection;
            D = obj.Ctrl.table.Data;
            if ~isempty(sel) && ~isempty(D)
                label = extractBefore(obj.RowNames(sel(1)), ".");
            end
            obj.setModel(obj.Model.remove(label), "remove " + label);
        end

        function refreshTable(obj)
            M = obj.Model;
            if isempty(M) || M.nTerms == 0
                obj.Ctrl.table.Data = table(); obj.syncSlider(); return
            end
            P = M.paramTable();
            % Each term named once, on its first row, as in the fit's tables;
            % the full name of every row is kept for the code (ROWNAMES).
            obj.RowNames = string(P.Term) + "." + string(P.Parameter);
            shown = string(P.Term);
            shown([false; shown(2:end) == shown(1:end-1)]) = "";
            P.Term = shown;
            obj.Ctrl.table.Data = table(P.Term, P.Parameter, P.Value, P.Lower, ...
                P.Upper, P.Fixed, VariableNames=["Term" "Parameter" "Value" ...
                "Lower" "Upper" "Fix"]);
            obj.syncSlider();
            obj.refreshModelView();
        end

        function refreshModelView(obj)
            %REFRESHMODELVIEW  The parameter cards, the formula and the list
            %   of terms, from the model as it is.
            M = obj.Model;
            if ~isempty(obj.Tuner)
                cards = struct('name', {}, 'symbol', {}, 'what', {}, 'value', {}, 'lower', {}, ...
                    'upper', {}, 'fixed', {}, 'tmin', {}, 'tmax', {});
                if ~isempty(M)
                    for t = 1:M.nTerms
                        T = M.Terms(t); nm = T.Comp.paramNames;
                        vars = string(T.Comp.Params.Properties.VariableNames);
                        for i = 1:numel(nm)
                            what = "";
                            if ismember("Description", vars)
                                what = strtrim(regexprep(string(T.Comp.Params.Description(i)), "\s*[\(\[].*$", ""));
                                if strlength(what) > 0, what = upper(extractBefore(what, 2)) + extractAfter(what, 1); end
                            end
                            if M.nTerms > 1, what = T.Label + "   " + what; end
                            [a, b] = obj.track(T.P0(i), T.Lower(i), T.Upper(i));
                            cards(end+1) = struct('name', char(T.Label + "." + nm(i)), ...
                                'symbol', char(raman.app.ui.Theme.paramLabel(nm(i))), 'what', char(what), ...
                                'value', T.P0(i), 'lower', T.Lower(i), 'upper', T.Upper(i), ...
                                'fixed', logical(T.Fixed(i)), 'tmin', a, 'tmax', b); %#ok<AGROW>
                        end
                    end
                end
                obj.Tuner.update(cards);
            end
            if isfield(obj.Ctrl, "formula") && isgraphics(obj.Ctrl.formula)
                rhs = strings(1, 0);
                if ~isempty(M)
                    for t = 1:M.nTerms
                        f = raman.app.ui.Formula.of(M.Terms(t).Comp, "B");
                        if strlength(f) > 0, rhs(end+1) = extractBetween(f, "B = ", strlength(f)); end %#ok<AGROW>
                    end
                end
                rhs = erase(rhs, "$");
                if isempty(rhs), obj.Ctrl.formula.Text = "";
                else, obj.Ctrl.formula.Text = "$B(x) = " + strjoin(rhs, " + ") + "$";
                end
                obj.Ctrl.formula.Tooltip = strjoin(obj.componentNames(M), " + ");
                labs = strings(1, 0); if ~isempty(M), labs = M.labels; end
                if isempty(labs), obj.Ctrl.terms.Items = {'(none)'}; obj.Ctrl.terms.Value = '(none)';
                else
                    obj.Ctrl.terms.Items = cellstr(labs);
                    if ~ismember(obj.SelTerm, labs), obj.SelTerm = labs(end); end
                    obj.Ctrl.terms.Value = char(obj.SelTerm);
                end
            end
        end

        function [a, b] = track(~, v, lo, hi)
            %TRACK  A card's slider track: the value with room either side (a
            %   quarter of it, four times over), taking in a bound that is
            %   near; a far bound sits at the end of the track. Centred on the
            %   value again after each change.
            s = 0.25 * abs(v);
            if s == 0
                s = 1;
                if isfinite(lo) && isfinite(hi) && hi > lo, s = (hi - lo) / 10; end
            end
            a = v - 4*s; b = v + 4*s;
            if isfinite(lo) && lo > a, a = lo - 0.5*s; end
            if isfinite(hi) && hi < b, b = hi + 0.5*s; end
            if ~(b > a), a = v - 1; b = v + 1; end
        end

        function [a, b] = reach(~, v, lo, hi)
            %REACH  A row slider's ends: a quarter of the value either side
            %   (a tenth of the bounds' width at zero), inside the bounds.
            %   It is centred again on the value after each slide.
            span = 0.25 * abs(v);
            if span == 0
                span = 1;
                if isfinite(lo) && isfinite(hi) && hi > lo, span = (hi - lo) / 10; end
            end
            a = max(v - span, lo); b = min(v + span, hi);
            if ~(b > a), a = v - span; b = v + span; end
        end

        function onRowSelect(obj, name)
            obj.SelName = name;
            obj.SelTerm = extractBefore(name, ".");
            obj.SliderParam = name;
        end

        function onRowChange(obj, name, field, v, final)
            %ONROWCHANGE  A row's slider moved, or a value, bound or Fix was
            %   typed or ticked there.
            if field == "Slide"
                obj.SliderParam = name;
                obj.onSlide(v, final);
                return
            end
            M = obj.Model;
            try
                switch field
                    case "Value", M = M.setParam(name, Value=v);
                    case "Lower", M = M.setParam(name, Lower=v);
                    case "Upper", M = M.setParam(name, Upper=v);
                    case "Fix",   M = M.setParam(name, Fixed=logical(v));
                end
            catch ME
                uialert(obj.Fig, ME.message, "Cannot set that");
                obj.refreshTable();
                return
            end
            obj.setModel(M, "edit " + name);
        end

        function onEdit(obj, ev)
            D = obj.Ctrl.table.Data;
            r = ev.Indices(1);
            name = obj.RowNames(r);
            col = string(D.Properties.VariableNames{ev.Indices(2)});
            M = obj.Model;
            try
                switch col
                    case "Value", M = M.setParam(name, Value=double(ev.NewData));
                    case "Lower", M = M.setParam(name, Lower=double(ev.NewData));
                    case "Upper", M = M.setParam(name, Upper=double(ev.NewData));
                    case "Fix",   M = M.setParam(name, Fixed=logical(ev.NewData));
                end
            catch ME
                uialert(obj.Fig, ME.message, "Cannot set that");
            end
            obj.setModel(M, "edit " + name);
        end

        % -----------------------------------------------------------------
        %  Fitting it
        % -----------------------------------------------------------------
        function R = fitModel(obj, M, mon)
            %FITMODEL  M fitted to the background points alone.
            if nargin < 3, mon = []; end
            [xs, ys] = obj.targets();
            if numel(xs) < 2
                error("raman:app:noPoints", "There are no background points " + ...
                    "to fit: place some, or fit to the data with the peaks masked.");
            end
            s = raman.Spectrum(xs, ys);
            s.name = obj.Name + " (background)";
            M = raman.fit.autoBounds(M, xs, ys, Mode="fill");
            % The points are background already, noise and all: "<= data"
            % means within the noise of them, or the curve is pushed under
            % every dip of the noise. A curve placed by hand has none.
            slack = 0;
            if obj.mode() ~= "curve", slack = 2 * obj.noise(); end
            rule = string(obj.Ctrl.rule.Value);
            R = raman.fit.fitSpectrum(s, M, Background=rule, ...
                BackgroundSlack=slack, Monitor=mon);
            % Held under the data from the start, a shape can be trapped far
            % from where it belongs (a plateau that cannot widen without first
            % poking above a point). Fitted with only "each term >= 0" first,
            % and held under the data from there, it often does better: the
            % better of the two is kept, both obey the condition.
            if ismember(rule, ["le" "lt" "le0" "lt0"])
                try
                    R0 = raman.fit.fitSpectrum(s, M, Background="pos", Monitor=mon);
                    R1 = raman.fit.fitSpectrum(s, R0.Model, Background=rule, ...
                        BackgroundSlack=slack, Monitor=mon);
                    if R1.GOF.SSE < R.GOF.SSE, R = R1; end
                catch ME
                    if ME.identifier == "raman:fit:cancelled", rethrow(ME); end
                end
            end
        end

        function fitBackground(obj)
            if isempty(obj.Model) || obj.Model.nTerms == 0
                uialert(obj.Fig, "Add a component first.", "No model"); return
            end
            dlg = uiprogressdlg(obj.Fig, Title="Fitting the background", ...
                Message="Fitting...", Indeterminate="on", Cancelable="on", ...
                CancelText="Stop");
            mon = raman.fit.Monitor(@(info) stopOrTell(dlg, info));
            try
                R = obj.fitModel(obj.Model, mon);
            catch ME
                close(dlg);
                if ME.identifier ~= "raman:fit:cancelled"
                    uialert(obj.Fig, ME.message, "Fit failed");
                end
                return
            end
            close(dlg);
            obj.remember("fit");
            obj.Result = R;
            obj.Model = R.Model;
            obj.refreshTable(); obj.draw();
        end

        function compare(obj)
            %COMPARE  Every background and continuum component, alone and
            %   with a constant offset, fitted to the same points; ranked by
            %   AIC, which weighs how well each fits against how many
            %   parameters it needs. The model being built is in the list too.
            [xs, ys] = obj.targets();
            if numel(xs) < 2
                uialert(obj.Fig, "There are no background points yet: place " + ...
                    "some, or fit to the data with the peaks masked.", "No points");
                return
            end
            Lib = raman.model.library(AsTable=true);
            names = Lib.Name(ismember(Lib.Kind, ["background" "continuum"]));
            names = setdiff(names, "sloppyGauss", "stable");
            cands = {};
            labels = strings(0, 1);
            if ~isempty(obj.Model) && obj.Model.nTerms > 0
                cands{end+1, 1} = obj.Model;
                labels(end+1, 1) = "this model: " + ...
                    strjoin(obj.componentNames(obj.Model), " + ");
            end
            for nm = reshape(names, 1, [])
                for withC = [false true]
                    if withC && ismember(nm, ["constant" "linear" "quadratic" "cubic"])
                        continue
                    end
                    try
                        M = raman.fit.Model().add(nm, SeedX=xs, SeedY=ys);
                        if withC, M = M.add("constant", SeedX=xs, SeedY=ys); end
                        M = raman.fit.autoBounds(M, xs, ys);
                        M = raman.fit.seedShape(M, M.labels(1), xs, ys);
                    catch
                        continue
                    end
                    cands{end+1, 1} = M; %#ok<AGROW>
                    lab = nm; if withC, lab = nm + " + constant"; end
                    labels(end+1, 1) = lab; %#ok<AGROW>
                end
            end
            n = numel(cands);
            dlg = uiprogressdlg(obj.Fig, Title="Comparing background models", ...
                Message="Starting...", Value=0, Cancelable="on", CancelText="Stop");
            mon = raman.fit.Monitor(@(info) dlg.CancelRequested);
            R2 = nan(n, 1); chi = R2; aic = R2; nf = R2;
            res = cell(n, 1);
            t0 = tic;
            for i = 1:n
                if dlg.CancelRequested, break, end
                left = "";
                if i > 1
                    left = sprintf("   ·   about %.0f s left", toc(t0)/(i-1)*(n-i+1));
                end
                dlg.Value = (i-1)/n;
                dlg.Message = sprintf("%d of %d: %s%s", i, n, labels(i), left);
                drawnow limitrate
                try
                    r = obj.fitModel(cands{i}, mon);
                catch ME
                    if ME.identifier == "raman:fit:cancelled", break, end
                    continue
                end
                res{i} = r;
                R2(i) = r.GOF.R2; chi(i) = r.GOF.chi2red;
                aic(i) = r.GOF.AIC; nf(i) = r.GOF.nFree;
            end
            close(dlg);
            ok = ~cellfun(@isempty, res);
            T = table(labels(ok), round(R2(ok), 5), round(chi(ok), 4, "significant"), ...
                round(aic(ok)), nf(ok), VariableNames=["Model" "R2" "Chi2red" "AIC" "Free"]);
            [T, o] = sortrows(T, "AIC");
            kept = res(ok);
            obj.Ctrl.compare.Data = T;
            obj.Ctrl.compare.UserData = kept(o);
            removeStyle(obj.Ctrl.compare);
            if height(T) > 0
                addStyle(obj.Ctrl.compare, uistyle(BackgroundColor=[0.88 0.96 0.88], ...
                    FontWeight="bold"), "row", 1);
                obj.Ctrl.summary.Text = sprintf("Best by AIC: %s (R² %.5f). Click a " + ...
                    "row to load it, then Send to the fit.", T.Model(1), T.R2(1));
            else
                obj.Ctrl.summary.Text = "No background model could be fitted to these points.";
            end
        end

        function pickCompared(obj, tbl)
            if isempty(tbl.Selection) || isempty(tbl.UserData), return, end
            R = tbl.UserData{tbl.Selection(1)};
            obj.remember("load a compared model");
            obj.Result = R;
            obj.Model = R.Model;
            obj.refreshTable(); obj.draw();
        end

        function n = componentNames(~, M)
            n = strings(1, M.nTerms);
            for t = 1:M.nTerms, n(t) = M.Terms(t).Comp.Name; end
        end

        % -----------------------------------------------------------------
        %  Into the main fit
        % -----------------------------------------------------------------
        function sendToFit(obj)
            %SENDTOFIT  Replace the main model's background terms with these;
            %   held fixed there, if "hold it fixed" is ticked.
            B = obj.Model;
            if isempty(B) || B.nTerms == 0
                uialert(obj.Fig, "There is no background to send.", "Nothing to send");
                return
            end
            pin = obj.Ctrl.hold.Value;
            M = obj.App.Model;
            old = M.labels(~M.kindMask("peak"));
            for lab = old, M = M.remove(lab); end
            for t = 1:B.nTerms
                T = B.Terms(t);
                lab = T.Label;
                if ismember(lab, M.labels), lab = ""; end
                fx = T.Fixed;
                if pin, fx = true(size(fx)); end
                M = M.add(T.Comp, Label=lab, P0=T.P0, Lower=T.Lower, ...
                    Upper=T.Upper, Fixed=fx);
            end
            obj.App.ModelBefore = obj.App.Model;
            obj.App.Model = M;
            obj.App.FitResult = [];
            obj.App.refreshParamTable();
            obj.Stage.refreshFitPlot();
            what = strjoin(obj.componentNames(B), " + ");
            how = "";
            if pin, how = ", held fixed"; end
            if isempty(old)
                obj.App.say("Background sent to the fit: %s%s.", what, how);
            else
                obj.App.say("Background sent to the fit: %s%s, in place of %s.", ...
                    what, how, strjoin(old, ", "));
            end
            figure(obj.App.Fig);
        end

        % -----------------------------------------------------------------
        function draw(obj)
            ax = obj.Ax; rax = obj.ResAx;
            if isempty(ax) || ~isgraphics(ax), return, end
            cla(ax); cla(rax);
            ax.XLimMode = "auto"; ax.YLimMode = "auto";
            x = obj.x; y = obj.y; k = obj.Use;
            if isempty(x), return, end
            mode = obj.mode();
            A = obj.Anchors;
            hold(ax, "on");
            plot(ax, x, y, "-", Color=[0.82 0.83 0.86], DisplayName="spectrum");
            if mode ~= "curve"
                what = "background points";
                if mode == "under", what = "data under your line"; end
                plot(ax, x(~k), y(~k), ".", Color=[0.80 0.80 0.84], ...
                    MarkerSize=6, DisplayName="not fitted");
                plot(ax, x(k), y(k), ".", Color=[0.25 0.30 0.40], ...
                    MarkerSize=7, DisplayName=what);
            end
            if size(A, 1) >= 1
                [xs, ys] = obj.curvePath();
                style = "-"; if mode == "under", style = "--"; end
                plot(ax, xs, ys, style, Color=[0.10 0.55 0.30], ...
                    LineWidth=1.6, DisplayName="your curve");
                plot(ax, A(:,1), A(:,2), "o", MarkerSize=7, ...
                    MarkerFaceColor=[0.95 0.55 0.10], MarkerEdgeColor=[0.55 0.25 0], ...
                    DisplayName="your points");
            end
            M = obj.Model;
            [xs, ys] = obj.targets();
            if ~isempty(M) && M.nTerms > 0
                xf = linspace(min(x), max(x), 800)';
                Yt = M.evalTerms(M.start(), xf);
                if M.nTerms > 1
                    cmap = lines(M.nTerms);
                    for t = 1:M.nTerms
                        plot(ax, xf, Yt(:,t), "--", Color=cmap(t,:), ...
                            LineWidth=1.1, DisplayName=M.Terms(t).Label, Tag="bgTerm" + t);
                    end
                end
                col = [0.85 0.15 0.15];
                if isempty(obj.Result), col = [0.45 0.45 0.50]; end
                plot(ax, xf, sum(Yt, 2), "-", Color=col, LineWidth=2, ...
                    DisplayName="background model", Tag="bgModel");
                if ~isempty(xs)
                    hold(rax, "on");
                    r = ys - M.eval(M.start(), xs);
                    plot(rax, xs, r, ".", Color=[0.20 0.34 0.60], MarkerSize=6, Tag="bgResid");
                    yline(rax, 0, Color=[0.6 0.6 0.6]);
                    hold(rax, "off");
                end
            end
            hold(ax, "off");
            % Clicks go through the lines to the axes, where they place points.
            set(ax.Children, 'HitTest', 'off', 'PickableParts', 'none');
            legend(ax, Location="northeast", Box="off");
            raman.app.ui.Theme.plotGrid(ax, rax); box(ax, "on"); box(rax, "on");
            ylabel(ax, "Intensity"); ylabel(rax, "Data − model");
            xlabel(rax, raman.figures.xLabel("cm^-1"));
            xlim(rax, xlim(ax));

            nA = size(A, 1);
            if nA == 0
                obj.Ctrl.nPoints.Text = "no points placed";
            elseif obj.Ctrl.place.Value
                obj.Ctrl.nPoints.Text = sprintf("%d placed  ·  click one to remove", nA);
            else
                obj.Ctrl.nPoints.Text = sprintf("%d point(s) placed", nA);
            end

            onWhat = sprintf("%d background points (of %d)", numel(xs), numel(x));
            if mode == "curve"
                onWhat = sprintf("your curve through %d point(s)", nA);
            end
            % The spectrum as the title; where the background stands, quieter,
            % underneath.
            title(ax, obj.Name, Interpreter="none");
            if isempty(M) || M.nTerms == 0
                subtitle(ax, "No component yet", Color=[0.42 0.45 0.52]);
                obj.Ctrl.summary.Text = strtrim("Fitting to " + onWhat + ". " + obj.Note);
            elseif isempty(obj.Result)
                subtitle(ax, "Start values (not fitted yet)", Color=[0.42 0.45 0.52]);
                obj.Ctrl.summary.Text = strtrim(sprintf("%s, to be fitted to %s. %s", ...
                    strjoin(obj.componentNames(M), " + "), onWhat, obj.Note));
            else
                g = obj.Result.GOF;
                subtitle(ax, sprintf("Background fitted      R² = %.4f      reduced χ² = %.4g", ...
                    g.R2, g.chi2red), Color=[0.42 0.45 0.52], Interpreter="none");
                txt = sprintf("%s: R² %.5f on %s, AIC %.1f.", ...
                    strjoin(obj.componentNames(M), " + "), g.R2, onWhat, g.AIC);
                if g.R2 < 0
                    txt = txt + " R² below 0: a flat line would do better, as " + ...
                        "this shape cannot follow these points on its own " + ...
                        "(add a constant, or press Compare)";
                    if any(string(obj.Ctrl.rule.Value) == ["le0" "le" "lt" "lt0"])
                        txt = txt + ", or it is held under the data";
                    end
                    txt = txt + ".";
                end
                obj.Ctrl.summary.Text = txt;
            end
            % Outside the condition (a start value, a slide, a drag): said in
            % red; Fit background brings it inside.
            [bad, why] = obj.violation(M);
            if bad > 0
                cond = obj.Ctrl.rule.Items{strcmp(obj.Ctrl.rule.ItemsData, obj.Ctrl.rule.Value)};
                obj.Ctrl.summary.Text = "Caution: the background " + why + ", outside '" + ...
                    string(cond) + "'. Fit background brings it inside." + newline + ...
                    string(obj.Ctrl.summary.Text);
                obj.Ctrl.summary.FontColor = [0.75 0.20 0.15];
            else
                obj.Ctrl.summary.FontColor = [0.20 0.30 0.45];
            end
            obj.showDiagnostics();
        end

        function showDiagnostics(obj)
            %SHOWDIAGNOSTICS  How the model does against what it is fitted
            %   to, as tiles: RMSE, mean residual, R², free parameters, points.
            if isempty(obj.Diag) || ~isvalid(obj.Diag), return, end
            I = @raman.app.ui.InfoPanel.item;
            M = obj.Model;
            [xs, ys] = obj.targets();
            if isempty(M) || M.nTerms == 0 || isempty(xs)
                obj.Diag.update(raman.app.ui.InfoPanel.section("", ...
                    [I("RMSE", "none", "muted"), I("Mean residual", "none", "muted"), ...
                     I("Free parameters", "0", "muted"), I("Points", string(numel(xs)), "muted")], Cols=5));
                return
            end
            r = ys - M.eval(M.start(), xs);
            nFree = sum(arrayfun(@(t) nnz(~M.Terms(t).Fixed & strlength(M.Terms(t).Tie) == 0), 1:M.nTerms));
            r2 = 1 - sum(r.^2) / max(sum((ys - mean(ys)).^2), eps);
            k = "good"; if r2 < 0.5, k = "warn"; end
            if isempty(obj.Result), k = "muted"; end
            obj.Diag.update(raman.app.ui.InfoPanel.section("", ...
                [I("RMSE", sprintf("%.4g", sqrt(mean(r.^2)))), ...
                 I("Mean residual", sprintf("%.4g", mean(r))), ...
                 I("R²", sprintf("%.4f", r2), k), ...
                 I("Free parameters", string(nFree)), ...
                 I("Points", string(numel(xs)))], Cols=5));
        end

        function drawQuick(obj)
            %DRAWQUICK  While a slider or a drag moves: only the model's
            %   curves and the residual change, in place (a full DRAW at each
            %   step made sliding stutter). DRAW follows on release.
            ax = obj.Ax; M = obj.Model;
            tot = findobj(ax, Tag="bgModel");
            if isempty(tot) || isempty(M) || M.nTerms == 0, obj.draw(); return, end
            xf = tot(1).XData(:);
            Yt = M.evalTerms(M.start(), xf);
            if size(Yt, 2) ~= numel(findobj(ax, "-regexp", "Tag", "^bgTerm\d+$")) && M.nTerms > 1
                obj.draw(); return
            end
            set(tot(1), YData=sum(Yt, 2), Color=[0.45 0.45 0.50]);
            for t = 1:M.nTerms
                h = findobj(ax, Tag="bgTerm" + t);
                if ~isempty(h), h(1).YData = Yt(:, t); end
            end
            r = findobj(obj.ResAx, Tag="bgResid");
            if ~isempty(r)
                [xs, ys] = obj.targets();
                if numel(xs) == numel(r(1).XData), r(1).YData = ys - M.eval(M.start(), xs); end
            end
        end

        function [xs, ys] = curvePath(obj)
            %CURVEPATH  The curve through the points placed, finely, to draw.
            A = obj.Anchors;
            if size(A, 1) == 1
                xs = [min(obj.x); max(obj.x)]; ys = [A(1,2); A(1,2)];
                return
            end
            xs = linspace(A(1,1), A(end,1), 400)';
            ys = obj.curveAt(xs);
        end
    end
end

function stop = stopOrTell(dlg, info)
% The background fit's progress line, and its Stop.
stop = ~isvalid(dlg) || dlg.CancelRequested;
if ~stop
    dlg.Message = sprintf("Fitting...  %.1f s, %d evaluations", info.Elapsed, ...
        info.Evaluations);
end
drawnow limitrate
end
