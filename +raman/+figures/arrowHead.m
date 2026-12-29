function [hx, hy] = arrowHead(ax, x1, y1, x2, y2, width)
%ARROWHEAD  The triangle of an arrow's head, in the data units of AX.
%
%   [hx, hy] = raman.figures.arrowHead(AX, X1, Y1, X2, Y2, WIDTH) is the
%   head of an arrow from (X1, Y1) to (X2, Y2), pointing at (X2, Y2): a
%   triangle a few points long (more for a thicker WIDTH), worked out on the
%   screen so it keeps its shape whatever the axes' scales, then given back
%   in data units. The Figures stage draws it as a patch beside the line.
%
%   See also raman.figures.studio, raman.app.FiguresStage

if nargin < 6 || isempty(width), width = 1.2; end
pix = getpixelposition(ax);
w = max(pix(3), 1); h = max(pix(4), 1);
sx = diff(ax.XLim) / w; sy = diff(ax.YLim) / h;       % data per pixel
if strcmp(ax.XScale, "log") || strcmp(ax.YScale, "log")
    sx = abs(sx); sy = abs(sy);
end
dx = (x2 - x1) / sx; dy = (y2 - y1) / sy;              % in pixels
n = hypot(dx, dy);
if n == 0, hx = x2 * [1 1 1]; hy = y2 * [1 1 1]; return, end
ux = dx / n; uy = dy / n;
len = 9 + 2.5 * width; half = 3.5 + width;
bx = -len * ux; by = -len * uy;                        % back along the shaft
px = -uy * half; py = ux * half;                       % across it
hx = x2 + [0, (bx + px), (bx - px)] * sx;
hy = y2 + [0, (by + py), (by - py)] * sy;
end
