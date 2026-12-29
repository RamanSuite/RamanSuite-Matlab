classdef PeakDrag < handle
%PEAKDRAG  Pick a peak, or a background, up off the fit plot and move it.
%
%   With "drag peaks" ticked above the fit plot, the pointer turns into a
%   hand over the plot. Press on a curve, or near one, and drag: the term
%   follows the mouse. Sideways moves its centre, up and down its height,
%   and the grabbed point stays under the pointer, so it does not jump when
%   you take hold of a flank rather than the apex. The parameter table
%   shows the new values while you drag; the model takes them when the
%   mouse comes up.
%
%   Peaks and backgrounds alike. Up and down is worked out from the term's
%   own formula, not its parameter names:
%     - a term proportional to one parameter (a peak's area or height, a
%       background's amplitude) is scaled by it, so the curve keeps its
%       shape and only grows or shrinks;
%     - a term with an additive offset (a line's or polynomial's a0, a
%       constant) is lifted by it, so a background slides up and down;
%     - sideways moves whatever the component calls its centre (a peak's
%       xc, an edge's x0). A background with none moves up and down only.
%
%   The drag obeys the model where you have said so: a Fixed or tied
%   parameter does not move, so pinning a centre and then dragging changes
%   only the height, and a centre whose bounds are fixed (Fix bounds) stops
%   at them. Otherwise a centre dragged past its Lower or Upper takes them
%   with it, the same width apart; they were set around where the peak
%   was, and the drag says where it is. A height stays inside its bounds.
%
%   See also RamanApp, raman.app.ui.BoundHandles, raman.app.FitStage

    properties
        App                     % the RamanApp this belongs to
        Drag    = struct('active', false)
        Preview                 % the model as the drag has it, not yet committed
        Grab    (1,1) double = 25   % how near a press must be to a curve, in pixels
        Vertical = []           % which parameter lifts each kind of term (MOVABLE)
    end

    methods
        function obj = PeakDrag(app)
            obj.App = app;
        end

        % -----------------------------------------------------------------
        %  The hand
        % -----------------------------------------------------------------
        function tf = handOn(obj)
            %HANDON  Dragging is on, and click-to-add is not taking presses.
            c = obj.App.Ctrl;
            tf = isfield(c, "dragPeaks") && isvalid(c.dragPeaks) && c.dragPeaks.Value;
            if tf && isfield(c, "clickSeed") && isvalid(c.clickSeed)
                tf = ~c.clickSeed.Value;
            end
        end

        function idle(obj)
            %IDLE  Nothing is being dragged: the hand shows over the fit plot
            %   while dragging is on, the plain arrow everywhere else. Every
            %   drag on the main window (peaks, bounds, ranges) ends here.
            f = obj.App.Fig;
            if isempty(f) || ~isvalid(f), return, end
            if obj.handOn()
                f.WindowButtonMotionFcn = @(~,~) obj.hover();
            else
                f.WindowButtonMotionFcn = [];
                if f.Pointer == "hand", f.Pointer = "arrow"; end
                raman.app.ui.Splitter.arm(f);     % the ↔ cue over the card gaps
            end
        end

        function hover(obj)
            f = obj.App.Fig;
            if obj.overFitAxes()
                if f.Pointer ~= "hand", f.Pointer = "hand"; end
                return
            end
            if f.Pointer == "hand", f.Pointer = "arrow"; end
            % Off the plot, the gaps between cards still show they resize.
            raman.app.ui.Splitter.onHover(f);
        end

        function tf = overFitAxes(obj)
            tf = false;
            app = obj.App;
            if app.Stage ~= "fit" || ~isfield(app.Ax, "fit"), return, end
            ax = app.Ax.fit;
            if ~isvalid(ax), return, end
            cp = ax.CurrentPoint;
            if isempty(cp), return, end
            x = cp(1,1); y = cp(1,2);
            tf = x >= ax.XLim(1) && x <= ax.XLim(2) && y >= ax.YLim(1) && y <= ax.YLim(2);
        end

        % -----------------------------------------------------------------
        function attach(obj, h, t)
            %ATTACH  Make one drawn term curve something you can pick up.
            %   Called by the Fit stage for each curve as it draws it.
            [ic, iv] = obj.movable(t);
            if ic == 0 && iv == 0, return, end
            h.PickableParts = "visible";
            h.HitTest = "on";
            h.UserData = struct('term', t);
            h.ButtonDownFcn = @(src,ev) obj.begin(src, ev);
        end

        function [ic, iv, vmode, slope] = movable(obj, t, M)
            %MOVABLE  Which parameter of term T follows x (IC), and which
            %   follows y (IV), with how: VMODE "scale" (the term is
            %   proportional to it) or "offset" (the term goes up by SLOPE per
            %   unit of it). Zero for either when the term has none, or when it
            %   is fixed or tied.
            if nargin < 3, M = obj.App.Model; end
            ic = 0; iv = 0; vmode = ""; slope = 1;
            if t < 1 || t > M.nTerms, return, end
            T = M.Terms(t);
            free = ~T.Fixed & strlength(T.Tie) == 0;
            for p = find(free)
                if obj.App.paramRole(t, p) == "centre", ic = p; break, end
            end
            % Which parameter lifts it depends on the formula and on which
            % parameters are free (and non-zero), not on where it is: worked
            % out once per kind of term and remembered, every redraw asks.
            key = sprintf("%s|%s|%s", T.Comp.Name, char('0' + free), char('0' + (T.P0 ~= 0)));
            if isempty(obj.Vertical), obj.Vertical = containers.Map("KeyType", "char", "ValueType", "any"); end
            if isKey(obj.Vertical, char(key))
                r = obj.Vertical(char(key));
                iv = r{1}; vmode = r{2}; slope = r{3};     % an offset's slope is constant
                return
            end
            % Tried where the term is on show: across the fit plot.
            xs = [];
            if isfield(obj.App.Ax, "fit") && isvalid(obj.App.Ax.fit)
                xl = obj.App.Ax.fit.XLim;
                if all(isfinite(xl)) && diff(xl) > 0, xs = linspace(xl(1), xl(2), 301)'; end
            end
            [iv, vmode, slope] = raman.app.ui.PeakDrag.verticalParam(T, free, xs);
            obj.Vertical(char(key)) = {iv, vmode, slope};
        end

        % -----------------------------------------------------------------
        function tf = grabNearest(obj, ev)
            %GRABNEAREST  A press on the plot itself, not on a curve: pick up
            %   the term whose curve passes nearest, if one is close enough.
            %   TF: one was picked up.
            tf = false;
            ax = obj.App.Ax.fit;
            cp = ev.IntersectionPoint;
            pix = getpixelposition(ax);
            perPix = diff(ax.YLim) / max(pix(4), 1);
            best = Inf; pick = [];
            for h = reshape(findobj(ax, Tag="termCurve"), 1, [])
                if isempty(h.ButtonDownFcn), continue, end     % not movable
                xd = h.XData; yd = h.YData;
                if cp(1) < min(xd) || cp(1) > max(xd), continue, end
                yc = interp1(xd, yd, cp(1));
                dpx = abs(yc - cp(2)) / perPix;
                if dpx < best, best = dpx; pick = h; end
            end
            if ~isempty(pick) && best <= obj.Grab
                obj.begin(pick, ev);
                tf = obj.Drag.active;
            end
        end

        % -----------------------------------------------------------------
        function begin(obj, src, ev)
            %BEGIN  Mouse down on a term curve.
            app = obj.App;
            % The right button opens the plot's menu; it does not drag.
            if string(app.Fig.SelectionType) == "alt", return, end
            % A peak clicked twice (select, then drag) is a double-click to
            % MATLAB, which can answer it by zooming all the way out: the view
            % the person had is put back.
            if string(app.Fig.SelectionType) == "open" && isfield(app.Stages, "fit")
                app.Stages.fit.keepViewSoon();
            end
            % Picking a range is a mode, and it wins: the press belongs to the
            % rubber band, not to whatever curve happens to be under it.
            if app.rangePickArmed("fit")
                app.beginRangePick("fit", ev); return
            end
            if ~isstruct(src.UserData) || ~isfield(src.UserData, 'term'), return, end
            t = src.UserData.term;
            M = app.Model;
            [ic, iv, vmode, slope] = obj.movable(t, M);
            if ic == 0 && iv == 0, return, end

            ax = ancestor(src, "axes");
            cp = ev.IntersectionPoint;
            xf = src.XData(:);
            % What the grabbed term is worth where it was grabbed, and at its
            % tallest. Scaling by the first keeps the grabbed point under the
            % pointer; on a far tail, where that is a tiny number and a small
            % move would be a huge change, the apex is followed instead.
            T = M.Terms(t);
            f0 = T.Comp.eval(T.P0, xf);
            g0 = T.Comp.eval(T.P0, cp(1));
            [~, k] = max(abs(f0)); H0 = f0(k);
            % At its centre, if it has one, a peak's height is exact rather
            % than the best of a sampled curve (fixed or not, it is still
            % where the top is).
            for p = 1:T.Comp.nParams
                if app.paramRole(t, p) == "centre"
                    hc = T.Comp.eval(T.P0, T.P0(p));
                    if abs(hc) >= abs(H0), H0 = hc; end
                    break
                end
            end
            gref = g0;
            if ~isfinite(gref) || abs(gref) < 0.3 * abs(H0), gref = H0; end

            % The centre's bounds, as they were, and whether they are the
            % user's to keep (Fix bounds) or may travel with the peak.
            lo0 = -Inf; hi0 = Inf; locked = false; hardLo = -Inf; hardHi = Inf;
            if ic > 0
                lo0 = T.Lower(ic); hi0 = T.Upper(ic);
                locked = ismember(M.labels(t) + "." + T.Comp.paramNames(ic), M.LockedBounds);
                try
                    hardLo = T.Comp.Params.Lower(ic); hardHi = T.Comp.Params.Upper(ic);
                catch
                end
            end
            obj.Drag = struct('active', true, 'term', t, 'ax', ax, ...
                'curve', src, 'x0', cp(1), 'y0', cp(2), ...
                'lo0', lo0, 'hi0', hi0, 'locked', locked, 'hardLo', hardLo, 'hardHi', hardHi, ...
                'ic', ic, 'iv', iv, 'vmode', vmode, 'slope', slope, 'gref', gref, ...
                'c0', obj.startOf(M, t, ic), 'v0', obj.startOf(M, t, iv), ...
                'xf', xf, 'width', src.LineWidth, ...
                'savedInteractions', ax.Interactions, 'shown', tic);
            obj.Preview = M;
            ax.Interactions = [];               % pan must not fight the drag
            src.LineWidth = max(src.LineWidth, 2.6);
            app.Fig.Pointer = "fleur";
            app.Fig.WindowButtonMotionFcn = @(~,~) obj.move();
            app.Fig.WindowButtonUpFcn     = @(~,~) obj.finish();
        end

        function move(obj)
            %MOVE  Follow the mouse.
            if ~obj.Drag.active, return, end
            cp = obj.Drag.ax.CurrentPoint;
            if isempty(cp), return, end
            obj.moveTo(cp(1,1), cp(1,2));
        end

        function moveTo(obj, x, y)
            %MOVETO  Put the grabbed point at (X, Y) and redraw in place. The
            %   mouse is only one way to call this; a script is another.
            if ~obj.Drag.active, return, end
            d = obj.Drag;
            if ~isvalid(d.curve), obj.finish(); return, end
            % Held inside the visible window, so letting the mouse wander off
            % the axes cannot fling a term somewhere absurd.
            x = min(max(x, d.ax.XLim(1)), d.ax.XLim(2));
            y = min(max(y, d.ax.YLim(1)), d.ax.YLim(2));

            M = obj.App.Model;
            if d.ic > 0, M = obj.slide(M, d, d.c0 + (x - d.x0)); end
            if d.iv > 0
                dy = y - d.y0;
                switch d.vmode
                    case "scale"
                        % Never through zero: a peak pulled down flattens
                        % towards nothing rather than turning upside down.
                        r = max((d.gref + dy) / d.gref, 1e-3);
                        M = obj.put(M, d.term, d.iv, d.v0 * r);
                    case "offset"
                        M = obj.put(M, d.term, d.iv, d.v0 + dy / d.slope);
                end
            end
            obj.Preview = M;
            obj.redraw(M);
            % The values in the table follow the drag, a few times a second.
            if toc(d.shown) > 0.12
                obj.showValues(M, d);
                obj.Drag.shown = tic;
            end
            drawnow limitrate
        end

        function finish(obj)
            %FINISH  Mouse up: the preview becomes the model.
            if ~isfield(obj.Drag, 'active') || ~obj.Drag.active, return, end
            d = obj.Drag;
            obj.Drag = struct('active', false);
            app = obj.App;
            app.Fig.WindowButtonUpFcn = [];
            obj.idle();
            app.Fig.Pointer = "arrow";
            if obj.handOn() && obj.overFitAxes(), app.Fig.Pointer = "hand"; end
            if isvalid(d.ax), d.ax.Interactions = d.savedInteractions; end
            if isvalid(d.curve), d.curve.LineWidth = d.width; end

            if ~isempty(obj.Preview), app.Model = obj.Preview; end
            obj.Preview = [];

            % Point the grid at what was just moved, so the row, the highlight
            % and the bound markers all follow the term.
            label = app.Model.labels(d.term);
            p = d.ic; if p == 0, p = d.iv; end
            name = label + "." + app.Model.Terms(d.term).Comp.paramNames(p);
            app.refreshParamTable();
            app.selectParamRow(name);
            app.refreshFitPlot();
            msg = obj.describe(app.Model, d);
            if d.ic > 0 && app.Model.Terms(d.term).Lower(d.ic) ~= d.lo0
                msg = msg + sprintf(" (its bounds moved with it: %.6g to %.6g)", ...
                    app.Model.Terms(d.term).Lower(d.ic), app.Model.Terms(d.term).Upper(d.ic));
            end
            app.say("Moved %s: %s.", label, msg);
        end

        % -----------------------------------------------------------------
        function showValues(obj, M, d)
            %SHOWVALUES  The moved values, in the table and the status bar.
            app = obj.App;
            try
                app.Grid.showTermValues(M, d.term);
            catch
                % the table is only a mirror; the drag goes on without it
            end
            app.showStatus(sprintf("Moving %s: %s", M.labels(d.term), obj.describe(M, d)));
        end

        function s = describe(~, M, d)
            T = M.Terms(d.term);
            nm = T.Comp.paramNames;
            bits = string.empty(1,0);
            for p = [d.ic d.iv]
                if p > 0, bits(end+1) = sprintf("%s = %.6g", nm(p), T.P0(p)); end %#ok<AGROW>
            end
            s = strjoin(bits, ", ");
        end

        function redraw(obj, M)
            %REDRAW  Update the drawn curves in place. No replot, so the object
            %   being dragged survives the drag.
            d = obj.Drag;
            Yt = M.evalTerms(M.start(), d.xf);
            total = sum(Yt, 2);
            % Drawn the way the Fit stage drew them, or the curve under the
            % mouse would jump to the foot of the axes on the first move.
            floors = zeros(size(Yt));
            ctl = obj.App.Ctrl;
            if isfield(ctl, "componentsOnBg") && ctl.componentsOnBg.Value
                [Yt, base, floors] = M.displayTerms(Yt, d.xf);
                bt = findobj(d.ax, Tag="bgTotal");
                if ~isempty(bt), bt(1).YData = base; end
            end
            isBg = M.kindMask("background");
            for h = findobj(d.ax, Tag="termCurve")'
                k = h.UserData.term;
                if k >= 1 && k <= size(Yt,2), h.YData = Yt(:,k); end
            end
            tot = findobj(d.ax, Tag="modelTotal");
            if ~isempty(tot), tot(1).YData = total; end
            hl = findobj(d.ax, Tag="termHighlight");
            if ~isempty(hl) && isstruct(hl(1).UserData) && ...
                    isfield(hl(1).UserData, 'term')
                k = hl(1).UserData.term;
                if k >= 1 && k <= size(Yt,2)
                    if isBg(k)
                        floorY = min(0, min(Yt(:,k))) * ones(size(d.xf));
                    else
                        floorY = floors(:,k);
                    end
                    kk = isfinite(Yt(:,k)) & isfinite(floorY);
                    set(hl(1), XData=[d.xf(kk); flipud(d.xf(kk))], ...
                        YData=[Yt(kk,k); flipud(floorY(kk))]);
                end
            end
        end

        function v = startOf(~, M, t, p)
            v = NaN;
            if p > 0, v = M.Terms(t).P0(p); end
        end

        function M = slide(~, M, d, c)
            %SLIDE  Move a centre to C. Dragged past its Lower or Upper, the
            %   bounds go with it, the same width apart: the drag says where
            %   the peak is, and a window set around where it used to be
            %   should not hold it back. Only bounds you have fixed (Fix
            %   bounds) stop it; nothing goes past the component's own limits.
            t = d.term; p = d.ic;
            if d.locked
                M.Terms(t).P0(p) = min(max(c, d.lo0), d.hi0);
                return
            end
            c = min(max(c, d.hardLo), d.hardHi);
            shift = 0;
            if c > d.hi0, shift = c - d.hi0; elseif c < d.lo0, shift = c - d.lo0; end
            M.Terms(t).Lower(p) = d.lo0 + shift;
            M.Terms(t).Upper(p) = d.hi0 + shift;
            M.Terms(t).P0(p) = c;
        end

        function M = put(~, M, t, p, v)
            %PUT  Write a dragged value in, held inside its own bounds.
            M.Terms(t).P0(p) = min(max(v, M.Terms(t).Lower(p)), M.Terms(t).Upper(p));
        end
    end

    methods (Static)
        function [iv, vmode, slope] = verticalParam(T, free, xs)
            %VERTICALPARAM  The parameter that moves term T up and down.
            %
            %   Read off the formula by trying it on XS: a parameter that the
            %   term is proportional to (doubling it doubles the curve) scales
            %   it; one whose effect is the same at every x lifts it. A
            %   background is lifted if it can be, so a line slides rather
            %   than tilts; a peak is scaled.
            iv = 0; vmode = ""; slope = 1;
            c = T.Comp; p0 = T.P0;
            if nargin < 2 || isempty(free), free = true(size(p0)); end
            if nargin < 3 || isempty(xs), xs = linspace(0, 1000, 401)'; end
            try
                f0 = c.eval(p0, xs);
            catch
                return
            end
            if ~all(isfinite(f0)), return, end
            n0 = norm(f0);
            scaleP = 0; offP = 0; offSlope = 1;
            for p = find(free)
                % proportional?
                if p0(p) ~= 0 && n0 > 0 && scaleP == 0
                    q = p0; q(p) = 2*p0(p);
                    f2 = c.eval(q, xs);
                    if norm(f2 - 2*f0) <= 1e-6 * n0, scaleP = p; end
                end
                % a pure offset?
                if offP == 0
                    h = 1e-3 * max(abs(p0(p)), 1);
                    q = p0; q(p) = p0(p) + h;
                    dfx = (c.eval(q, xs) - f0) / h;
                    m = mean(dfx);
                    if abs(m) > 0 && max(abs(dfx - m)) <= 1e-6 * abs(m)
                        offP = p; offSlope = m;
                    end
                end
            end
            isBg = c.Kind == "background";
            if offP > 0 && (isBg || scaleP == 0)
                iv = offP; vmode = "offset"; slope = offSlope;
            elseif scaleP > 0
                iv = scaleP; vmode = "scale";
            end
        end
    end
end
