classdef BoundHandles < handle
%BOUNDHANDLES  Parameter bounds drawn on the fit axes as markers you can drag.
%
%   Part of the RamanApp window. The application object owns the data
%   and the shell; this owns one piece of the behaviour and reaches the
%   rest through App.
%
%   See also RamanApp, raman.app.FitStage

    properties
        App                     % the RamanApp this belongs to
        % State of a bound handle while it is being dragged.
        BoundDrag = struct('active', false)
    end

    methods
        function obj = BoundHandles(app)
            obj.App = app;
        end

        function role = paramRole(obj, t, p)
            %PARAMROLE  "centre", "width", "amplitude" or "none" for one
            %   parameter of term T, from its declared name, unit and
            %   description. "none" means it has no place on the plot.
            role = "none";
            if t < 1 || t > obj.App.Model.nTerms, return, end
            c = obj.App.Model.Terms(t).Comp;
            if p < 1 || p > c.nParams, return, end
            nm = lower(string(c.paramNames(p)));
            vars = string(c.Params.Properties.VariableNames);
            unit = ""; desc = "";
            if ismember("Unit", vars)
                unit = lower(strtrim(string(c.Params.Unit(p))));
            end
            if ismember("Description", vars)
                desc = lower(string(c.Params.Description(p)));
            end

            widths  = ["w" "wg" "wl" "width" "fwhm" "gamma" "sigma" "hwhm"];
            centres = ["xc" "x0" "w0" "centre" "center" "mu" "pos" "peak"];
            heights = ["a" "h" "amp" "height" "i0" "y0"];

            if ismember(nm, widths) || contains(desc, "fwhm") || ...
                    contains(desc, "width") || contains(desc, "damping")
                role = "width";
            elseif ismember(nm, centres) || contains(desc, "centre") || ...
                    contains(desc, "center") || contains(desc, "frequency")
                role = "centre";
            elseif contains(desc, "height") || contains(desc, "amplitude") || ...
                    (strlength(desc) == 0 && ismember(nm, heights) && ...
                     ismember(unit, ["a.u." "counts"]))
                % Only a genuine height: an integrated area or an oscillator
                % strength is not a distance up the y axis, so it gets no
                % handle rather than a misleading one.
                role = "amplitude";
            end
        end

        function xc = termCentre(obj, t)
            %TERMCENTRE  Where term T sits on the x axis, or NaN if it has no
            %   position, width and height handles hang off this.
            xc = NaN;
            if t < 1 || t > obj.App.Model.nTerms, return, end
            for p = 1:obj.App.Model.Terms(t).Comp.nParams
                if obj.paramRole(t, p) == "centre"
                    xc = obj.App.Model.Terms(t).P0(p);
                    return
                end
            end
        end

        function b = baselineAt(obj, t, xq)
            %BASELINEAT  Every term except T, at XQ. A height handle is drawn
            %   on top of this so it lands where the eye expects the peak top.
            b = 0;
            if obj.App.Model.nTerms < 2 || ~isfinite(xq), return, end
            Yt = obj.App.Model.evalTerms(obj.App.Model.start(), xq);
            b = sum(Yt) - Yt(t);
        end

        function drawBoundHandles(obj)
            %DRAWBOUNDHANDLES  Put the selected parameter's two bounds on the
            %   fit axes as draggable markers.
            ax = obj.App.Ax.fit;
            if ~isfield(obj.App.Ctrl, 'showBounds') || ~obj.App.Ctrl.showBounds.Value
                return
            end
            if obj.App.Model.nTerms == 0 || strlength(obj.App.SelParam) == 0, return, end
            try
                [t, p] = obj.App.Model.paramIndex(obj.App.SelParam);
            catch
                return                              % model changed under us
            end
            role = obj.paramRole(t, p);
            if role == "none", return, end

            % Freeze the view: a handle spans the axes, and must not be able to
            % stretch them while it is drawn or while it is dragged.
            xl = xlim(ax); yl = ylim(ax);
            xlim(ax, xl); ylim(ax, yl);

            cmap = lines(obj.App.Model.nTerms);
            info = struct( ...
                'kind',   "bound", ...
                'key',    "", ...
                'name',   obj.App.SelParam, ...
                'param',  string(obj.App.Model.Terms(t).Comp.paramNames(p)), ...
                'role',   role, ...
                'term',   t, ...
                'index',  p, ...
                'anchor', obj.termCentre(t), ...
                'base',   0, ...
                'colour', cmap(min(t, size(cmap,1)), :), ...
                'gripFrac', 0.06, ...
                'labelAtTop', true, ...
                'side',   "lower", ...
                'value',  0, ...
                'shade',  gobjects(0));

            switch role
                case "width"
                    if ~isfinite(info.anchor), return, end
                case "amplitude"
                    if ~isfinite(info.anchor), info.anchor = mean(xl); end
                    info.base = obj.baselineAt(t, info.anchor);
            end

            hold(ax, "on")
            for side = ["lower" "upper"]
                info.side = side;
                if side == "lower"
                    info.value = obj.App.Model.Terms(t).Lower(p);
                else
                    info.value = obj.App.Model.Terms(t).Upper(p);
                end
                obj.makeBoundHandle(ax, info, xl, yl);
            end
            hold(ax, "off")
        end

        function makeBoundHandle(obj, ax, info, xl, yl)
            %MAKEBOUNDHANDLE  One bound: a line, a fat invisible strip to grab
            %   it by, an inward-pointing grip and a label carrying the number.
            [pos, vertical] = obj.boundToAxis(info);
            if vertical, lim = xl; span = diff(xl); else, lim = yl; span = diff(yl); end
            if span <= 0, return, end

            % An infinite or off-screen bound is parked at the edge, dotted, so
            % it can still be grabbed and pulled into range.
            off = ~isfinite(pos) || pos < lim(1) || pos > lim(2);
            if off
                if ~isfinite(pos)
                    if info.value < 0 || info.side == "lower"
                        draw = lim(1) + 0.012*span;
                    else
                        draw = lim(2) - 0.012*span;
                    end
                else
                    draw = min(max(pos, lim(1) + 0.012*span), lim(2) - 0.012*span);
                end
                ls = ":";
            else
                draw = pos; ls = "-";
            end

            col = info.colour;
            grab = 0.012 * span;                    % half-width of the grab strip
            if vertical
                lineX = [draw draw];  lineY = yl;
                gx = draw + [-grab -grab grab grab]; gy = yl([1 2 2 1]);
            else
                lineX = xl;           lineY = [draw draw];
                gx = xl([1 1 2 2]);   gy = draw + [-grab grab grab -grab];
            end

            hLine = plot(ax, lineX, lineY, LineStyle=ls, LineWidth=1.6, Color=col);
            hLine.PickableParts = "none";

            % A width bound is drawn on the right flank; its faint mirror on the
            % left flank is what makes it read as a width and not a position.
            hMirror = gobjects(0);
            if info.role == "width"
                mp = info.anchor - info.value/2;
                if ~isfinite(mp), mp = xl(1); end
                hMirror = plot(ax, [mp mp], yl, LineStyle=":", LineWidth=0.9, ...
                    Color=1 - 0.5*(1 - col));
                hMirror.PickableParts = "none";
            end

            % The grip: a solid marker pointing into the allowed interval, so
            % the two sides read as the jaws of a range rather than two lines.
            % Range edges sit high and label low, parameter bounds the other
            % way round, so the two kinds never pile up on each other.
            gf = 0.06; topLabel = true;
            if isfield(info, 'gripFrac'),   gf = info.gripFrac; end
            if isfield(info, 'labelAtTop'), topLabel = info.labelAtTop; end
            if vertical
                mk = ">"; if info.side == "upper", mk = "<"; end
                mx = draw; my = yl(1) + gf*diff(yl);
            else
                mk = "^"; if info.side == "upper", mk = "v"; end
                mx = xl(1) + 0.04*diff(xl); my = draw;
            end
            hMark = plot(ax, mx, my, Marker=mk, MarkerSize=8, ...
                MarkerFaceColor=col, MarkerEdgeColor=col*0.6, LineStyle="none");
            hMark.PickableParts = "none";

            if vertical
                tx = draw;
                if topLabel
                    ty = yl(2) - 0.03*diff(yl); va = "top";
                else
                    ty = yl(1) + 0.03*diff(yl); va = "bottom";
                end
                if info.side == "lower", ha = "right"; else, ha = "left"; end
            else
                % Inside the interval, so the label of a bound parked against
                % the top of the axes is not pushed off the edge.
                tx = xl(2) - 0.02*diff(xl); ty = draw;
                ha = "right";
                if info.side == "lower", va = "bottom"; else, va = "top"; end
            end
            hTxt = text(ax, tx, ty, obj.boundLabel(info), ...
                Color=col*0.55, FontSize=9, FontWeight="bold", ...
                HorizontalAlignment=ha, VerticalAlignment=va, Clipping="on");
            hTxt.PickableParts = "none";

            % The strip is what the mouse actually hits. Nearly transparent but
            % pickable everywhere, so the bound has a comfortable target.
            art = struct('line', hLine, 'mark', hMark, 'text', hTxt, ...
                'mirror', hMirror, 'xl', xl, 'yl', yl, 'vertical', vertical);
            tag = 'boundGrab';
            if info.kind == "range", tag = 'rangeGrab'; end
            hGrab = patch(ax, 'XData', gx, 'YData', gy, 'FaceColor', col, ...
                'FaceAlpha', 0.09, 'EdgeColor', 'none', ...
                'PickableParts', 'all', 'Tag', tag);
            hGrab.UserData = obj.mergeStruct(info, art);
            hGrab.ButtonDownFcn = @(src,~) obj.beginBoundDrag(src);
        end

        function [pos, vertical] = boundToAxis(~, info)
            %BOUNDTOAXIS  Where a bound value sits on the axes, and along which
            %   axis it slides.
            switch info.role
                case "centre"
                    pos = info.value; vertical = true;
                case "width"
                    % Drawn at the half-maximum edge that width would put on
                    % the right-hand flank of the peak.
                    pos = info.anchor + info.value/2; vertical = true;
                case "amplitude"
                    pos = info.base + info.value; vertical = false;
                otherwise
                    pos = NaN; vertical = true;
            end
        end

        function v = axisToBound(~, info, cp)
            %AXISTOBOUND  The inverse: a point on the axes back to a value.
            switch info.role
                case "centre",    v = cp(1,1);
                case "width",     v = 2*abs(cp(1,1) - info.anchor);
                case "amplitude", v = cp(1,2) - info.base;
                otherwise,        v = info.value;
            end
        end

        function s = boundLabel(~, info)
            %BOUNDLABEL  The little tag that rides with a handle.
            if info.kind == "range"
                if info.side == "lower", tag = "fit from"; else, tag = "fit to"; end
                s = sprintf(" %s %.6g ", tag, info.value);
                return
            end
            if info.side == "lower", tag = "lo"; else, tag = "hi"; end
            s = sprintf(" %s %s %.4g ", info.param, tag, info.value);
        end

        % -----------------------------------------------------------------

        function beginBoundDrag(obj, src)
            %BEGINBOUNDDRAG  Mouse down on a bound handle.
            if ~isstruct(src.UserData), return, end
            ax = ancestor(src, "axes");
            d = src.UserData;
            d.active = true;
            d.grab = src;
            d.ax = ax;
            d.savedInteractions = ax.Interactions;
            ax.Interactions = [];        % pan must not fight the drag
            % The window the plot is in now (a popped-out card has its own).
            d.fig = ancestor(ax, "figure");
            obj.BoundDrag = d;
            d.fig.WindowButtonMotionFcn = @(~,~) obj.onBoundDragMove();
            d.fig.WindowButtonUpFcn     = @(~,~) obj.endBoundDrag();
        end

        function onBoundDragMove(obj)
            %ONBOUNDDRAGMOVE  Follow the mouse. The model is left alone until
            %   the button comes up; only the drawing moves.
            if ~obj.BoundDrag.active, return, end
            d = obj.BoundDrag;
            if ~isvalid(d.grab), obj.endBoundDrag(); return, end
            ax = d.ax;
            cp = ax.CurrentPoint;
            if isempty(cp), return, end
            % Hold the drag inside the visible window, so letting the mouse
            % wander off the axes cannot fling a bound to some absurd number.
            cp(1,1) = min(max(cp(1,1), ax.XLim(1)), ax.XLim(2));
            cp(1,2) = min(max(cp(1,2), ax.YLim(1)), ax.YLim(2));
            d.value = obj.clampBound(d, obj.axisToBound(d, cp));
            obj.BoundDrag = d;
            obj.moveBoundHandle(d);
            drawnow limitrate
        end

        function v = clampBound(obj, d, v)
            %CLAMPBOUND  Keep a dragged edge legal: below its partner if it is
            %   the lower one, above it if it is the upper, and non-negative
            %   where a negative value has no meaning.
            if ~isfinite(v), return, end
            if d.kind == "range"
                R = obj.App.Ranges.(d.key);
                if d.side == "lower"
                    v = min(v, R.hi.Value);
                else
                    v = max(v, R.lo.Value);
                end
                return
            end
            T = obj.App.Model.Terms(d.term);
            if d.side == "lower"
                v = min(v, T.Upper(d.index));
            else
                v = max(v, T.Lower(d.index));
            end
            if d.role == "width", v = max(v, 0); end
        end

        function moveBoundHandle(obj, d)
            %MOVEBOUNDHANDLE  Redraw one handle at its dragged value.
            [pos, vertical] = obj.boundToAxis(d);
            xl = d.xl; yl = d.yl;
            if vertical
                pos = min(max(pos, xl(1)), xl(2));
                d.line.XData = [pos pos];
                d.grab.XData = pos + 0.012*diff(xl)*[-1 -1 1 1];
                d.mark.XData = pos;
                d.text.Position(1) = pos;
                if ~isempty(d.mirror) && isvalid(d.mirror)
                    mp = min(max(d.anchor - d.value/2, xl(1)), xl(2));
                    d.mirror.XData = [mp mp];
                end
                if ~isempty(d.shade) && isvalid(d.shade)
                    if d.side == "lower"
                        d.shade.XData = [xl(1) xl(1) pos pos];
                    else
                        d.shade.XData = [pos pos xl(2) xl(2)];
                    end
                end
            else
                pos = min(max(pos, yl(1)), yl(2));
                d.line.YData = [pos pos];
                d.grab.YData = pos + 0.012*diff(yl)*[-1 1 1 -1];
                d.mark.YData = pos;
                d.text.Position(2) = pos;
            end
            d.line.LineStyle = "-";
            d.text.String = obj.boundLabel(d);
        end

        function endBoundDrag(obj)
            %ENDBOUNDDRAG  Mouse up: commit the dragged value to the model.
            if ~isfield(obj.BoundDrag, 'active') || ~obj.BoundDrag.active
                return
            end
            d = obj.BoundDrag;
            obj.BoundDrag = struct('active', false);
            if isfield(d, 'fig') && isgraphics(d.fig) && d.fig ~= obj.App.Fig
                d.fig.WindowButtonMotionFcn = []; d.fig.WindowButtonUpFcn = [];
            end
            obj.App.Fig.WindowButtonUpFcn     = [];
            obj.App.PeakUI.idle();       % the hand back, or nothing
            if isfield(d, 'savedInteractions') && isvalid(d.ax)
                d.ax.Interactions = d.savedInteractions;
            end
            if d.kind == "range"
                R = obj.App.Ranges.(d.key);
                if d.side == "lower"
                    obj.App.setRange(d.key, d.value, R.hi.Value);
                else
                    obj.App.setRange(d.key, R.lo.Value, d.value);
                end
                return
            end
            % Bounds the user fixed (Fix bounds ticked) do not move by dragging.
            if ismember(d.name, obj.App.Model.LockedBounds)
                obj.App.refreshParamTable();
                obj.App.refreshFitPlot();
                obj.App.say("The bounds of %s are fixed. Untick Fix bounds to move them.", d.name);
                return
            end
            try
                if d.side == "lower"
                    obj.App.Model = obj.App.Model.setParam(d.name, Lower=d.value);
                else
                    obj.App.Model = obj.App.Model.setParam(d.name, Upper=d.value);
                end
            catch ME
                uialert(obj.App.Fig, ME.message, "Cannot set that bound");
            end
            obj.App.refreshParamTable();
            obj.App.refreshFitPlot();
            obj.App.say("%s: %s bound set to %.6g.", d.name, d.side, d.value);
        end

        function s = mergeStruct(~, a, b)
            %MERGESTRUCT  b's fields on top of a's.
            s = a;
            f = fieldnames(b);
            for k = 1:numel(f), s.(f{k}) = b.(f{k}); end
        end

        % -----------------------------------------------------------------
        %  Ranges on a plot
        %
        %  Several stages ask for a lo/hi pair over the wavenumber axis: the
        %  window the fit is run in, the window a figure is drawn over. Typing
        %  two numbers to say "that peak, there" is the wrong instrument, so a
        %  range is registered here once and then gets, for free, a Pick button
        %  that turns a drag across the plot into the pair, and, where the
        %  plot shows more than the range itself, two draggable edges with
        %  the excluded data shaded behind them.
        %
        %  attachRange is the whole interface. A stage that later grows a
        %  range needs one call and nothing else.
        % -----------------------------------------------------------------
    end
end
