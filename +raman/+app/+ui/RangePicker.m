classdef RangePicker < handle
%RANGEPICKER  A lo/hi pair picked by dragging across a plot.
%
%   Part of the RamanApp window. The application object owns the data
%   and the shell; this owns one piece of the behaviour and reaches the
%   rest through App.
%
%   See also RamanApp, raman.app.FitStage

    properties
        App                     % the RamanApp this belongs to
        % One entry per registered range, and the state of a
        % rubber-band pick while the mouse is down.
        Ranges    = struct()
        RangePick = struct('active', false)
    end

    methods
        function obj = RangePicker(app)
            obj.App = app;
        end

        function attachRange(obj, key, ax, loCtrl, hiCtrl, pickBtn, applyFcn, opts)
            %ATTACHRANGE  Register a lo/hi pair as pickable on an axes.
            %   Figure= says which window the drag happens in, so a range can
            %   be picked in a dialog as readily as in the main window.
            arguments
                obj, key (1,1) string, ax, loCtrl, hiCtrl, pickBtn
                applyFcn = []
                opts.Figure = []
            end
            fig = opts.Figure;
            if isempty(fig), fig = obj.App.Fig; end
            obj.Ranges.(key) = struct('ax', ax, 'lo', loCtrl, 'hi', hiCtrl, ...
                'pick', pickBtn, 'apply', applyFcn, 'fig', fig);
        end

        function detachRange(obj, key)
            %DETACHRANGE  Forget a range whose window has closed.
            if isfield(obj.Ranges, key), obj.Ranges = rmfield(obj.Ranges, key); end
        end

        function armRangePick(obj, key, on)
            %ARMRANGEPICK  The Pick button. While it is down the next drag
            %   across the plot sets the range instead of doing whatever that
            %   axes normally does with a drag.
            if ~isfield(obj.Ranges, key), return, end
            if on
                obj.App.say("Drag across the plot to set the range. Press Pick " + ...
                    "again to cancel.");
            else
                obj.App.say("Range pick cancelled.");
            end
        end

        function tf = rangePickArmed(obj, key)
            tf = false;
            if ~isfield(obj.Ranges, key), return, end
            b = obj.Ranges.(key).pick;
            tf = ~isempty(b) && isvalid(b) && b.Value;
        end

        function beginRangePick(obj, key, ev)
            %BEGINRANGEPICK  Mouse down on the axes with Pick armed.
            R = obj.Ranges.(key);
            ax = R.ax;
            x0 = ev.IntersectionPoint(1);
            xl = xlim(ax); yl = ylim(ax);
            xlim(ax, xl); ylim(ax, yl);
            hold(ax, "on")
            h = patch(ax, 'XData', [x0 x0 x0 x0], 'YData', yl([1 2 2 1]), ...
                'FaceColor', [0.20 0.45 0.80], 'FaceAlpha', 0.14, ...
                'EdgeColor', [0.20 0.45 0.80], 'LineWidth', 1.2, ...
                'PickableParts', 'none', 'Tag', 'rangePick');
            hold(ax, "off")
            obj.RangePick = struct('active', true, 'key', key, 'ax', ax, ...
                'x0', x0, 'x1', x0, 'patch', h, ...
                'fig', obj.figureFor(key), ...
                'savedInteractions', ax.Interactions);
            ax.Interactions = [];
            f = obj.RangePick.fig;
            f.WindowButtonMotionFcn = @(~,~) obj.onRangePickMove();
            f.WindowButtonUpFcn     = @(~,~) obj.endRangePick();
        end

        function f = figureFor(obj, key)
            %FIGUREFOR  The window a range is dragged in: the one its plot is
            %   in now, a card popped out takes its plot to a window of its
            %   own, and the mouse-up must be heard there.
            f = obj.App.Fig;
            if ~isfield(obj.Ranges, key), return, end
            R = obj.Ranges.(key);
            if isgraphics(R.ax)
                fa = ancestor(R.ax, "figure");
                if ~isempty(fa), f = fa; return, end
            end
            if isfield(R, "fig") && ~isempty(R.fig) && isgraphics(R.fig)
                f = R.fig;
            end
        end

        function onRangePickMove(obj)
            if ~obj.RangePick.active, return, end
            p = obj.RangePick;
            if ~isvalid(p.patch), obj.endRangePick(); return, end
            cp = p.ax.CurrentPoint;
            if isempty(cp), return, end
            x1 = min(max(cp(1,1), p.ax.XLim(1)), p.ax.XLim(2));
            obj.RangePick.x1 = x1;
            lo = min(p.x0, x1); hi = max(p.x0, x1);
            p.patch.XData = [lo lo hi hi];
            drawnow limitrate
        end

        function endRangePick(obj)
            %ENDRANGEPICK  Mouse up: a drag wide enough to mean something
            %   becomes the range, a stray click is ignored.
            if ~isfield(obj.RangePick, 'active') || ~obj.RangePick.active
                return
            end
            p = obj.RangePick;
            obj.RangePick = struct('active', false);
            if isfield(p, "fig") && ~isempty(p.fig) && isgraphics(p.fig)
                p.fig.WindowButtonMotionFcn = [];
                p.fig.WindowButtonUpFcn     = [];
                if p.fig == obj.App.Fig, obj.App.PeakUI.idle(); end
            end
            p.ax.Interactions = p.savedInteractions;
            if isvalid(p.patch), delete(p.patch); end
            % The limits were held still for the drag; they follow the data again.
            p.ax.XLimMode = "auto"; p.ax.YLimMode = "auto";
            R = obj.Ranges.(p.key);
            if ~isempty(R.pick) && isvalid(R.pick), R.pick.Value = false; end

            lo = min(p.x0, p.x1); hi = max(p.x0, p.x1);
            if hi - lo < 0.01*diff(p.ax.XLim)
                % Pick is up again, so whatever the plot showed for picking
                % (the whole spectrum, say) goes back to the range as it was.
                if ~isempty(R.apply), R.apply(); end
                obj.App.say("Range unchanged. Drag across the plot rather than " + ...
                    "clicking on it.");
                return
            end
            obj.setRange(p.key, lo, hi);
        end

        function setRange(obj, key, lo, hi)
            %SETRANGE  Write a range back to its two fields and redraw.
            if ~isfield(obj.Ranges, key), return, end
            R = obj.Ranges.(key);
            R.lo.Value = lo;
            R.hi.Value = hi;
            if ~isempty(R.apply), R.apply(); end
            obj.App.say("Range set to %.6g - %.6g.", lo, hi);
        end

        function drawRangeEdges(obj, key)
            %DRAWRANGEEDGES  The range as a shaded exterior with two draggable
            %   edges. Only worth drawing when the axes shows more than the
            %   range itself, otherwise the edges land on the border.
            if ~isfield(obj.Ranges, key), return, end
            R = obj.Ranges.(key);
            ax = R.ax;
            lo = R.lo.Value; hi = R.hi.Value;
            if ~isfinite(lo) || ~isfinite(hi) || hi <= lo, return, end
            xl = xlim(ax); yl = ylim(ax);
            if lo <= xl(1) && hi >= xl(2), return, end
            xlim(ax, xl); ylim(ax, yl);

            grey = [0.42 0.45 0.52];
            hold(ax, "on")
            shades = struct('lower', gobjects(0), 'upper', gobjects(0));
            edges = {"lower", [xl(1) lo]; "upper", [hi xl(2)]};
            for k = 1:2
                a = edges{k,2};
                if a(2) <= a(1), continue, end
                shades.(edges{k,1}) = patch(ax, ...
                    'XData', a([1 1 2 2]), 'YData', yl([1 2 2 1]), ...
                    'FaceColor', grey, 'FaceAlpha', 0.11, 'EdgeColor', 'none', ...
                    'PickableParts', 'none', 'Tag', 'rangeShade');
            end

            info = struct('kind', "range", 'key', key, 'name', key + " range", ...
                'param', "fit", 'role', "centre", 'term', 0, 'index', 0, ...
                'anchor', NaN, 'base', 0, 'colour', grey, ...
                'gripFrac', 0.94, 'labelAtTop', false, ...
                'side', "lower", 'value', lo, 'shade', gobjects(0));
            for side = ["lower" "upper"]
                info.side = side;
                if side == "lower", info.value = lo; else, info.value = hi; end
                info.shade = shades.(side);
                obj.App.makeBoundHandle(ax, info, xl, yl);
            end
            hold(ax, "off")
        end
    end
end
