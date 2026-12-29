function f = makeLabAnimation(outDir, opts)
%MAKELABANIMATION  The Q² Lab logo, alive: an animated GIF that loops.
%
%   makeLabAnimation() writes RamanSuite/resources/Q2Lab_animated.gif:
%   the incoming wave travels in, the lattice vibrates (a phonon), the
%   electron clouds move, and the scattered wave travels out, the logo's
%   own picture of Raman scattering, set going. The Q² and the spectrum are
%   taken from the logo file itself (resources/logos/2_Q2Lab.png).
%
%   The About window plays it. The installer shows still images only, so
%   it keeps the still logo.
%
%   Options: Frames (default 36), Width of the GIF in pixels (default 460).
%
%   See also makeInstallerArt, makeIcon

arguments
    outDir (1,1) string = fullfile(fileparts(fileparts(mfilename("fullpath"))), "resources")
    opts.Frames (1,1) double = 36
    opts.Width (1,1) double = 460
end
logo = fullfile(outDir, "logos", "2_Q2Lab.png");
[L, ~, A] = imread(logo);
L = im2double(L); A = im2double(A);
L = L .* A + (1 - A);                          % on white
[H, W, ~] = size(L);                           % 1179 x 1381, the logo's frame

red = [1 0 0]; black = [0 0 0];
ax = [350 560 773 985]; ay = [548 760]; R = 74;        % the atoms
el = [425 672; 633 640; 818 676; 930 628];             % the electron clouds
% What does not move is copied from the logo: the Q² and the spectrum.
still = ones(H, W, 3);
rows = 840:H; still(rows, :, :) = L(rows, :, :);

F = opts.Frames;
f = fullfile(outDir, "Q2Lab_animated.gif");
for k = 1:F
    ph = 2*pi*(k-1)/F;
    I = still;
    % ---- the light: in (black) and out (red), each running along ----------
    I = stroke(I, inWave(ph), 9, black);
    I = stroke(I, outWave(ph), 9, red);
    I = arrow(I, [607 520], [0 1], 70, black);
    I = arrow(I, [1245 183], [1 0], 100, red);
    % ---- the lattice: a phonon, each column out of step with the next -------
    dx = 7 * sin(ph - (0:3) * pi/2);
    dy = 4 * cos(ph - (0:3) * pi/2) .* [1; -1];
    X = repmat(ax + dx, 2, 1); Y = repmat(ay', 1, 4) + dy;
    springs = {};
    for c = 1:3
        for r = 1:2
            springs{end+1} = spring([X(r,c) + R, Y(r,c)], [X(r,c+1) - R, Y(r,c+1)], 9); %#ok<AGROW>
        end
    end
    for c = 1:4
        springs{end+1} = spring([X(1,c), Y(1,c) + R], [X(2,c), Y(2,c) - R], 9); %#ok<AGROW>
    end
    I = stroke(I, springs, 2.2, black);
    for r = 1:2
        for c = 1:4, I = atom(I, X(r,c), Y(r,c), R); end
    end
    % ---- the electrons: each circling its place, a fading trail behind ------
    for e = 1:4
        a = ph * (1 + 0.15*e) + e;
        for t = 4:-1:0
            at = a - 0.22*t;
            p = el(e,:) + [22*cos(at) 14*sin(2*at)];
            I = ball(I, p(1), p(2), 30 - 3*t, 1 - 0.2*t);
        end
    end
    I = imresize(min(max(I, 0), 1), opts.Width / W, "lanczos3");
    [ind, map] = rgb2ind(min(max(I, 0), 1), 128, "nodither");
    if k == 1
        imwrite(ind, map, f, "gif", LoopCount=Inf, DelayTime=0.05);
    else
        imwrite(ind, map, f, "gif", WriteMode="append", DelayTime=0.05);
    end
end
fprintf("Animation written: %s (%d frames)\n", f, F);
end

% =========================================================================
function P = inWave(ph)
% The incoming packet: flat, six cycles running right, flat, then down.
x = linspace(85, 520, 900);
env = min(max(min(x - 195, 520 - x) / 18, 0), 1);   % joins the flat ends smoothly
y = 248 - 75 * sin(2*pi*(x - 195)/54 - ph) .* env;
P = {[x' y'; 605 250; 607 470]};
end

function P = outWave(ph)
% The scattered packet: up from the lattice, then six cycles running right.
x = linspace(658, 1150, 1000);
env = min(max(min(x - 775, 1115 - x) / 18, 0), 1);
y = 178 - 80 * sin(2*pi*(x - 775)/56 - ph) .* env;
P = {[658 378; x' y']};
end

function P = spring(a, b, turns)
t = linspace(0, 1, 200)'; d = b - a; L = hypot(d(1), d(2));
n = [-d(2) d(1)] / max(L, eps);
w = 8 * sin(2*pi*turns*t) .* (t > 0.15 & t < 0.85);
P = a + t*d + w*n;
end

function I = stroke(I, P, width, col)
% Draw polylines P (a cell of N x 2 point lists) WIDTH px wide.
[H, W, ~] = size(I);
mask = false(H, W);
if ~iscell(P), P = {P}; end
for k = 1:numel(P)
    p = P{k};
    s = [0; cumsum(hypot(diff(p(:,1)), diff(p(:,2))))];
    q = interp1(s, p, linspace(0, s(end), max(2, ceil(s(end) * 2))));
    ix = min(max(round(q(:,1)), 1), W); iy = min(max(round(q(:,2)), 1), H);
    mask(sub2ind([H W], iy, ix)) = true;
end
a = min(max(width/2 + 0.5 - double(bwdist(mask)), 0), 1);
for c = 1:3, I(:,:,c) = I(:,:,c) .* (1 - a) + col(c) * a; end
end

function I = arrow(I, tip, u, len, col)
n = [-u(2) u(1)]; base = tip - len*u;
[X, Y] = meshgrid(1:size(I,2), 1:size(I,1));
v = [base + 0.42*len*n; tip; base - 0.42*len*n; base + 0.15*len*u];
in = inpolygon(X, Y, v(:,1), v(:,2));
for c = 1:3, ch = I(:,:,c); ch(in) = col(c); I(:,:,c) = ch; end
end

function I = atom(I, cx, cy, R)
% A dark sphere, lit from the middle, with a white plus.
r0 = ceil(R + 2);
xs = max(1, floor(cx - r0)):min(size(I,2), ceil(cx + r0));
ys = max(1, floor(cy - r0)):min(size(I,1), ceil(cy + r0));
[X, Y] = meshgrid(xs, ys);
r = hypot(X - cx, Y - cy);
a = min(max(R + 0.5 - r, 0), 1);
g = 0.95 * max(0, 1 - (r / R).^1.3);              % light centre, black rim
g(r > R - 5) = 0;
plus = (abs(X - cx) < 0.55*R & abs(Y - cy) < 0.09*R) | ...
       (abs(Y - cy) < 0.55*R & abs(X - cx) < 0.09*R);
g(plus) = 1;
for c = 1:3
    ch = I(ys, xs, c);
    I(ys, xs, c) = ch .* (1 - a) + g .* a;
end
end

function I = ball(I, cx, cy, R, alpha)
% A red electron cloud: a glowing ball with a highlight.
r0 = ceil(R*4);       % wide enough that the glow fades to nothing
xs = max(1, floor(cx - r0)):min(size(I,2), ceil(cx + r0));
ys = max(1, floor(cy - r0)):min(size(I,1), ceil(cy + r0));
[X, Y] = meshgrid(xs, ys);
r = hypot(X - cx, Y - cy);
glow = alpha * 0.35 * exp(-(r / (1.5*R)).^2);
core = alpha * min(max(R + 0.5 - r, 0), 1);
hl = exp(-((X - cx + 0.25*R).^2 + (Y - cy + 0.3*R).^2) / (0.18*R)^2);
col = cat(3, ones(size(r)), 0.15 + 0.85*hl, 0.15 + 0.85*hl);
gc = [1 0.35 0.35];
for c = 1:3
    ch = I(ys, xs, c);
    ch = ch .* (1 - glow) + gc(c) * glow;
    I(ys, xs, c) = ch .* (1 - core) + col(:,:,c) .* core;
end
end
