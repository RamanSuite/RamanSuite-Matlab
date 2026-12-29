function h = drawShape(ax, S, k, colour, width)
%DRAWSHAPE  One shape added on a figure, drawn into AX in data units.
%
%   h = raman.figures.drawShape(AX, S, K, COLOUR, WIDTH) draws shape S:
%   S.type "arrow", "doublearrow", "line", "rectangle" or "ellipse", from
%   (S.x1, S.y1) to (S.x2, S.y2) (an arrow points at the second; a
%   rectangle or ellipse fills the box they span), with S.color, S.width,
%   S.style ("-", "--", ":") and S.fill (a colour, see-through, or empty)
%   where given, COLOUR and WIDTH otherwise. Every part is tagged
%   rs:shape<K>, so the Figures stage can drag and edit it.
%
%   See also raman.figures.arrowHead, raman.figures.studio

col = colour; if isfield(S, "color") && numel(S.color) == 3, col = S.color; end
w = width; if isfield(S, "width") && ~isempty(S.width) && S.width > 0, w = S.width; end
ls = "-"; if isfield(S, "style") && strlength(string(S.style)) > 0, ls = string(S.style); end
fillc = "none"; if isfield(S, "fill") && numel(S.fill) == 3, fillc = S.fill; end
type = "arrow"; if isfield(S, "type") && strlength(string(S.type)) > 0, type = string(S.type); end
tag = "rs:shape" + k;
args = {"Tag", tag, "HandleVisibility", "off", "Clipping", "off"};
h = gobjects(0);
x1 = S.x1; y1 = S.y1; x2 = S.x2; y2 = S.y2;
switch type
    case {"arrow", "doublearrow"}
        [hx, hy] = raman.figures.arrowHead(ax, x1, y1, x2, y2, w);
        ex = mean(hx(2:3)); ey = mean(hy(2:3));
        sx = x1; sy = y1;
        if type == "doublearrow"
            [tx, ty] = raman.figures.arrowHead(ax, x2, y2, x1, y1, w);
            sx = mean(tx(2:3)); sy = mean(ty(2:3));
            h(end+1) = patch(ax, tx, ty, col, args{:}, EdgeColor=col, LineWidth=0.5);
        end
        % The shaft stops where a head begins, so a thick line does not
        % poke through the tip.
        h(end+1) = line(ax, [sx ex], [sy ey], args{:}, Color=col, LineWidth=w, LineStyle=ls);
        h(end+1) = patch(ax, hx, hy, col, args{:}, EdgeColor=col, LineWidth=0.5);
    case "line"
        h(end+1) = line(ax, [x1 x2], [y1 y2], args{:}, Color=col, LineWidth=w, LineStyle=ls);
    case {"rectangle", "ellipse"}
        if type == "rectangle"
            px = [x1 x2 x2 x1]; py = [y1 y1 y2 y2];
        else
            t = linspace(0, 2*pi, 120);
            px = (x1 + x2)/2 + abs(x2 - x1)/2 * cos(t);
            py = (y1 + y2)/2 + abs(y2 - y1)/2 * sin(t);
        end
        fa = 0; if ~isequal(fillc, "none"), fa = 0.25; end
        fc = fillc; if isequal(fc, "none"), fc = col; end
        h(end+1) = patch(ax, px, py, fc, args{:}, FaceAlpha=fa, EdgeColor=col, ...
            LineWidth=w, LineStyle=ls);
end
end
