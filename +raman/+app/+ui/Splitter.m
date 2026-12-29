classdef Splitter
%SPLITTER  Drag the gap between two cards to share the room differently.
%
%       raman.app.ui.Splitter.attach(grid, "cols")   % side by side
%       raman.app.ui.Splitter.attach(grid, "rows")   % one above the other
%
%   No extra grid tracks and no handles: the gap a grid already leaves
%   between its children is the handle. A press in it (or within a few
%   pixels of it) starts a drag; the pointer shows ↔ or ↕ over it. While
%   dragging, the two tracks either side trade pixels; tracks given as
%   weights ('2x', '1x') stay weights, so the window still scales them, and
%   a fixed track takes its new size in pixels. Neither side goes below
%   MINPX, and a folded card's track is never dragged open.
%
%   The figure's WindowButtonDownFcn is the splitter's (nothing else in the
%   application uses it); the motion and release callbacks of whoever had
%   them are kept and put back when a drag ends, so the peak drag, the
%   range pick and the bound handles are left alone.
%
%   DRAG(grid, dim, k, delta) does what a drag does, for tests and scripts.
%
%   See also raman.app.ui.Card

    properties (Constant)
        MINPX = 140
        GRAB = 5            % pixels either side of a gap that still grab it
    end

    methods (Static)
        function attach(grid, dim)
            arguments
                grid matlab.ui.container.GridLayout
                dim (1,1) string {mustBeMember(dim, ["cols" "rows"])}
            end
            f = ancestor(grid, "figure");
            if isempty(f), return, end
            R = getappdata(f, "RamanSplitters");
            if isempty(R), R = struct('grid', {}, 'dim', {}); end
            keep = arrayfun(@(r) isvalid(r.grid), R);
            R = R(keep);
            if any(arrayfun(@(r) r.grid == grid && r.dim == dim, R)), return, end
            R(end+1) = struct('grid', grid, 'dim', dim);
            setappdata(f, "RamanSplitters", R);
            if isempty(f.WindowButtonDownFcn)
                f.WindowButtonDownFcn = @(src, ~) raman.app.ui.Splitter.onDown(src);
            end
            raman.app.ui.Splitter.arm(f);
        end

        function arm(f)
            %ARM  Watch the pointer for the ↔ / ↕ cue, if no one else is.
            if isempty(f.WindowButtonMotionFcn)
                f.WindowButtonMotionFcn = @(src, ~) raman.app.ui.Splitter.onHover(src);
            end
        end

        function tf = isOurs(fcn)
            tf = isa(fcn, "function_handle") && contains(func2str(fcn), "Splitter.onHover");
        end

        function onDown(f)
            [hit, s] = raman.app.ui.Splitter.hitTest(f, f.CurrentPoint);
            if ~hit, raman.app.ui.Splitter.arm(f); return, end
            s.fig = f;
            s.start = f.CurrentPoint;
            s.motion = f.WindowButtonMotionFcn;
            if raman.app.ui.Splitter.isOurs(s.motion), s.motion = []; end
            s.up = f.WindowButtonUpFcn;
            s.pointer = f.Pointer;
            setappdata(f, "RamanSplitDrag", s);
            raman.app.ui.Splitter.cursor(f, s.dim);
            f.WindowButtonMotionFcn = @(src, ~) raman.app.ui.Splitter.onMove(src);
            f.WindowButtonUpFcn = @(src, ~) raman.app.ui.Splitter.onUp(src);
        end

        function onMove(f)
            s = getappdata(f, "RamanSplitDrag");
            if isempty(s) || ~isvalid(s.grid), return, end
            p = f.CurrentPoint;
            if s.dim == "cols", d = p(1) - s.start(1); else, d = s.start(2) - p(2); end
            raman.app.ui.Splitter.apply(s, d);
            drawnow limitrate
        end

        function onUp(f)
            s = getappdata(f, "RamanSplitDrag");
            if isempty(s), return, end
            rmappdata(f, "RamanSplitDrag");
            f.WindowButtonMotionFcn = s.motion;
            f.WindowButtonUpFcn = s.up;
            f.Pointer = "arrow";
            if isvalid(s.grid), setappdata(s.grid, "UserSized", true); end
            raman.app.ui.Splitter.arm(f);
        end

        function onHover(f)
            persistent last
            if ~isempty(getappdata(f, "RamanSplitDrag")), return, end
            if isempty(last), last = tic; elseif toc(last) < 0.04, return, end
            last = tic;
            [hit, s] = raman.app.ui.Splitter.hitTest(f, f.CurrentPoint);
            if hit
                raman.app.ui.Splitter.cursor(f, s.dim);
            elseif f.Pointer == "custom"
                f.Pointer = "arrow";
            end
        end

        function drag(grid, dim, k, delta)
            %DRAG  As if the gap after track K were dragged by DELTA pixels
            %   (right or down positive).
            s = raman.app.ui.Splitter.measure(grid, dim, k);
            if isempty(s), error("raman:split:noGap", "No gap after track %d.", k); end
            raman.app.ui.Splitter.apply(s, delta);
            setappdata(grid, "UserSized", true);
        end
    end

    methods (Static, Access = private)
        function [hit, s] = hitTest(f, pt)
            hit = false; s = [];
            R = getappdata(f, "RamanSplitters");
            for r = reshape(R, 1, [])
                if ~isvalid(r.grid) || ~showing(r.grid), continue, end
                n = numel(raman.app.ui.Splitter.tracks(r.grid, r.dim));
                for k = 1:n-1
                    t = raman.app.ui.Splitter.measure(r.grid, r.dim, k);
                    if isempty(t), continue, end
                    g = raman.app.ui.Splitter.GRAB;
                    if r.dim == "cols"
                        in = pt(1) >= t.edge(1) - g && pt(1) <= t.edge(2) + g && ...
                             pt(2) >= t.span(1) && pt(2) <= t.span(2);
                    else
                        in = pt(2) >= t.edge(1) - g && pt(2) <= t.edge(2) + g && ...
                             pt(1) >= t.span(1) && pt(1) <= t.span(2);
                    end
                    if in, hit = true; s = t; return, end
                end
            end
        end

        function s = measure(grid, dim, k)
            %MEASURE  The gap after track K: where it is, and the two tracks'
            %   sizes in pixels. Empty if either side has nothing showing,
            %   or is folded.
            s = [];
            kids = grid.Children;
            if isempty(kids), return, end
            P = zeros(numel(kids), 4); A = zeros(numel(kids), 2); ok = false(numel(kids), 1);
            for i = 1:numel(kids)
                c = kids(i);
                if ~isprop(c, "Layout") || (isprop(c, "Visible") && c.Visible == "off"), continue, end
                P(i,:) = getpixelposition(c, true);
                if dim == "cols", r = c.Layout.Column; else, r = c.Layout.Row; end
                A(i,:) = [r(1) r(end)]; ok(i) = true;
            end
            P = P(ok,:); A = A(ok,:);
            if dim == "cols"
                L = A(:,2) == k; R = A(:,1) == k + 1;
                if ~any(L) || ~any(R), return, end
                e1 = max(P(L,1) + P(L,3)); e2 = min(P(R,1));
                a = e1 - min(P(A(:,1) == k, 1));
                b = max(P(A(:,2) == k + 1, 1) + P(A(:,2) == k + 1, 3)) - e2;
                span = [min(P(:,2)), max(P(:,2) + P(:,4))];
                edge = [e1 e2];
            else
                L = A(:,2) == k; R = A(:,1) == k + 1;
                if ~any(L) || ~any(R), return, end
                e1 = max(P(R,2) + P(R,4)); e2 = min(P(L,2));     % y up: row k+1 is below
                a = max(P(A(:,1) == k, 2) + P(A(:,1) == k, 4)) - e2;
                b = e1 - min(P(A(:,2) == k + 1, 2));
                span = [min(P(:,1)), max(P(:,1) + P(:,3))];
                edge = [e1 e2];
            end
            if isempty(a) || isempty(b) || a <= 40 || b <= 40, return, end   % folded
            s = struct('grid', grid, 'dim', dim, 'k', k, 'a', a, 'b', b, ...
                'spec', {raman.app.ui.Splitter.tracks(grid, dim)}, ...
                'edge', edge, 'span', span);
        end

        function t = tracks(grid, dim)
            if dim == "cols", t = grid.ColumnWidth; else, t = grid.RowHeight; end
        end

        function apply(s, d)
            m = raman.app.ui.Splitter.MINPX;
            tot = s.a + s.b;
            a2 = min(max(s.a + d, min(m, s.a)), tot - min(m, s.b));
            b2 = tot - a2;
            w = s.spec; k = s.k;
            wa = weight(w{k}); wb = weight(w{k+1});
            if ~isnan(wa) && ~isnan(wb)
                W = wa + wb;
                w{k} = sprintf('%.4gx', W * a2 / tot);
                w{k+1} = sprintf('%.4gx', W * b2 / tot);
            else
                if isnan(wa), w{k} = round(a2); end
                if isnan(wb), w{k+1} = round(b2); end
            end
            if s.dim == "cols", s.grid.ColumnWidth = w; else, s.grid.RowHeight = w; end
        end

        function cursor(f, dim)
            % A double arrow, drawn: MATLAB's own pointers have none.
            C = nan(16);
            if dim == "cols"
                C(8:9, 2:15) = 1;
                for i = 0:4, C(8-i:9+i, 2+i) = 1; C(8-i:9+i, 15-i) = 1; end
            else
                C(2:15, 8:9) = 1;
                for i = 0:4, C(2+i, 8-i:9+i) = 1; C(15-i, 8-i:9+i) = 1; end
            end
            f.PointerShapeCData = C;
            f.PointerShapeHotSpot = [8 8];
            f.Pointer = "custom";
        end
    end
end

function w = weight(v)
% The weight of an 'Nx' track, or NaN for a fixed or fitted one.
w = NaN;
if (ischar(v) || isstring(v)) && endsWith(string(v), "x")
    w = str2double(extractBefore(string(v), strlength(string(v))));
    if strlength(string(v)) == 1, w = 1; end
end
end

function tf = showing(h)
tf = true;
while ~isempty(h) && ~isa(h, "matlab.ui.Figure")
    if isprop(h, "Visible") && h.Visible == "off", tf = false; return, end
    h = h.Parent;
end
end
