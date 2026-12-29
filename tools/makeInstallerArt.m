function files = makeInstallerArt(outDir)
%MAKEINSTALLERART  The pictures the installer shows: Raman scattering, drawn.
%
%   makeInstallerArt() writes into RamanSuite/resources
%     installer_splash.png  the large picture: a laser photon meets a crystal
%                           lattice carrying a phonon, and scatters; the
%                           Rayleigh photon at the laser colour, a Stokes
%                           photon redder, a fainter anti-Stokes photon bluer
%                              above the spectrum that this makes.
%     installer_logo.png    the narrow strip beside the installer's steps.
%
%   Used by buildStandalone in place of the compiler's default picture.
%
%   See also buildStandalone, makeIcon

arguments
    outDir (1,1) string = fullfile(fileparts(fileparts(mfilename("fullpath"))), "resources")
end
if ~isfolder(outDir), mkdir(outDir); end
% The picture belongs at the start only. The strip beside the installer's
% pages carries the logos in resources/logos (any .png/.jpg, top to bottom
% in name order: e.g. 1_IITD.png, 2_Q2Lab.png), on white; with none, it is
% left plain white, the colour of the page.
% The first thing the installer shows is RamanSuite itself: its icon, large,
% with its name, on the window's navy.
files = brand(fullfile(outDir, "installer_splash.png"), outDir);
logo = fullfile(outDir, "installer_logo.png");
imwrite(logoStrip(fullfile(outDir, "logos")), logo);
files(end+1) = string(logo);
fprintf("Installer art: %s\n", strjoin(files, ", "));
end

% =========================================================================
function f = scene(f, px, layout)
W = px(1); H = px(2);
fig = figure(Visible="off", Color=[0.035 0.06 0.14], Units="pixels", ...
    Position=[50 50 W H], InvertHardcopy="off");
ax = axes(fig, Position=[0 0 1 1], Color="none", XLim=[0 W], YLim=[0 H], ...
    Visible="off"); hold(ax, "on");
% A soft vignette: lighter navy towards the middle.
[xx, yy] = meshgrid(linspace(0, W, 200), linspace(0, H, 200));
r = hypot((xx - 0.5*W) / W, (yy - 0.6*H) / H);
surface(ax, xx, yy, -ones(size(xx)), 1 - min(r / 0.75, 1), EdgeColor="none", ...
    FaceColor="interp");
colormap(ax, [linspace(0.035, 0.10, 64)', linspace(0.06, 0.17, 64)', linspace(0.14, 0.34, 64)']);

if layout == "square"
    lat = [0.50*W 0.55*H]; cell = 0.072*W; nx = 6; ny = 4;
    spec = [0.08*W 0.06*H 0.84*W 0.22*H];
    titleAt = [0.5*W 0.93*H]; tsz = 30;
else
    lat = [0.50*W 0.52*H]; cell = 0.13*W; nx = 4; ny = 5;
    spec = [0.08*W 0.05*H 0.84*W 0.16*H];
    titleAt = [0.5*W 0.94*H]; tsz = 17;
end

% ---- the crystal: atoms, bonds, and a phonon displacing them -------------
[gi, gj] = meshgrid(0:nx-1, 0:ny-1);
X0 = lat(1) + (gi - (nx-1)/2) * cell; Y0 = lat(2) + (gj - (ny-1)/2) * cell;
u = 0.16 * cell * sin(2*pi*gi/(nx-1) * 0.9);        % transverse phonon
Xa = X0; Ya = Y0 + u;
bond = [0.45 0.60 0.85];
for i = 1:ny
    plot(ax, Xa(i,:), Ya(i,:), "-", Color=[bond 0.55], LineWidth=1.6);
end
for j = 1:nx
    plot(ax, Xa(:,j), Ya(:,j), "-", Color=[bond 0.55], LineWidth=1.6);
end
s = (cell / 6)^2 * 6;
scatter(ax, Xa(:), Ya(:), s*2.4, [0.30 0.55 0.95], "filled", MarkerFaceAlpha=0.25);
scatter(ax, Xa(:), Ya(:), s, [0.62 0.80 1.00], "filled");
scatter(ax, Xa(:) - cell*0.05, Ya(:) + cell*0.05, s*0.25, [1 1 1], "filled", ...
    MarkerFaceAlpha=0.8);                           % a highlight on each atom
% The phonon's wave, faint, through the lattice.
xs = linspace(min(X0(:)), max(X0(:)), 200);
plot(ax, xs, lat(2) - (ny/2 + 0.6)*cell + 0.16*cell*sin(2*pi*(xs - min(xs))/ ...
    (max(xs) - min(xs)) * 0.9), "-", Color=[0.55 0.86 1 0.5], LineWidth=1.2);

% ---- light: the laser in, three photons out ------------------------------
hit = [lat(1) - 0.4*cell, lat(2) + 0.1*cell];
% One laser photon in (532 nm, green); out, one Stokes photon (lower energy,
% yellow-green, longer waves) and a fainter anti-Stokes one (higher energy,
% cyan, shorter waves). The Rayleigh line is in the spectrum below.
laser = [0.25 0.95 0.35];
stokes = [0.85 0.95 0.25]; anti = [0.30 0.85 1.00];
photon(ax, [0.0*W, hit(2) + 0.02*H], hit, laser, 3.0, 13, W);
photon(ax, hit, hit + [0.10*W 0.34*H], stokes, 2.2, 10, W);        % Stokes
photon(ax, hit, hit + [-0.36*W 0.20*H], anti, 1.5, 16, W);         % anti-Stokes
% The flash where the light meets the crystal.
for k = 6:-1:1
    scatter(ax, hit(1), hit(2), (k*0.012*W)^2, [1 0.85 0.75], "filled", ...
        MarkerFaceAlpha=0.06);
end

% ---- the spectrum it makes: anti-Stokes | Rayleigh | Stokes -------------
x = linspace(0, 1, 800);
lor = @(x0, h, w) h ./ (1 + ((x - x0) / w).^2);
y = 0.05 + lor(0.5, 0.95, 0.008) + lor(0.70, 0.30, 0.012) + lor(0.80, 0.18, 0.014) ...
    + lor(0.30, 0.11, 0.012) + lor(0.20, 0.05, 0.014);
y = y / max(y);
px_ = spec(1) + x * spec(3); py = spec(2) + y * spec(4);
fill(ax, [px_ fliplr(px_)], [py repmat(spec(2), 1, numel(px_))], [0.55 0.86 1], ...
    FaceAlpha=0.08, EdgeColor="none");
plot(ax, px_, py, "-", Color=[0.55 0.86 1 0.35], LineWidth=6);
plot(ax, px_, py, "-", Color=[1 1 1], LineWidth=1.8);
plot(ax, [spec(1) spec(1) + spec(3)], [spec(2) spec(2)], "-", Color=[0.5 0.6 0.8 0.5]);
if layout == "square"
    lab = @(xf, t, c) text(ax, spec(1) + xf*spec(3), spec(2) - 0.03*H, t, ...
        Color=c, FontSize=10, HorizontalAlignment="center", FontName="Segoe UI");
    lab(0.25, "anti-Stokes", anti); lab(0.5, "Rayleigh", laser); lab(0.75, "Stokes", ...
        stokes);
end

% ---- the name -------------------------------------------------------------
text(ax, titleAt(1), titleAt(2), "RamanSuite", Color=[1 1 1], FontSize=tsz, ...
    FontWeight="bold", HorizontalAlignment="center", FontName="Segoe UI");
if layout == "square"
    text(ax, titleAt(1), titleAt(2) - 0.055*H, "light  ·  matter  ·  phonons", ...
        Color=[0.62 0.80 1.00], FontSize=12, HorizontalAlignment="center", ...
        FontName="Segoe UI");
end

exportgraphics(fig, f, Resolution=96, BackgroundColor="current");
close(fig);
f = string(f);
end

function f = brand(f, res)
W = 600; H = 600;
fig = figure(Visible="off", Color=[0.035 0.06 0.14], Units="pixels", ...
    Position=[50 50 W H], InvertHardcopy="off");
ax = axes(fig, Position=[0 0 1 1], Color="none", XLim=[0 W], YLim=[0 H], ...
    Visible="off", YDir="normal"); hold(ax, "on");
[xx, yy] = meshgrid(linspace(0, W, 200), linspace(0, H, 200));
r = hypot((xx - 0.5*W) / W, (yy - 0.6*H) / H);
surface(ax, xx, yy, -ones(size(xx)), 1 - min(r / 0.75, 1), EdgeColor="none", ...
    FaceColor="interp");
colormap(ax, [linspace(0.035, 0.13, 64)', linspace(0.06, 0.22, 64)', linspace(0.14, 0.44, 64)']);
[ic, ~, a] = imread(fullfile(res, "RamanSuite_icon.png"));
s = 250;
image(ax, [W/2 - s/2, W/2 + s/2], [H*0.62 + s/2, H*0.62 - s/2], ic, ...
    AlphaData=im2double(a));
v = "";
try
    t = regexp(fileread(fullfile(fileparts(res), "RamanApp.m")), ...
        'Version\s*=\s*"([\d.]+)"', "tokens", "once");
    v = "Version " + string(t{1});
catch
end
text(ax, W/2, H*0.30, "RamanSuite", Color=[1 1 1], FontSize=40, FontWeight="bold", ...
    HorizontalAlignment="center", FontName="Segoe UI");
text(ax, W/2, H*0.215, "Raman analysis tool", Color=[0.62 0.80 1.00], FontSize=17, ...
    HorizontalAlignment="center", FontName="Segoe UI");
text(ax, W/2, H*0.07, v, Color=[0.55 0.62 0.75], FontSize=12, ...
    HorizontalAlignment="center", FontName="Segoe UI");
exportgraphics(fig, f, Resolution=96, BackgroundColor="current");
close(fig);
f = string(f);
end

function S = logoStrip(folder)
% The logos, each scaled to the strip's width and stacked with space
% between, centred on a white strip the size the installer shows (drawn at
% twice that, for a sharp result on high-resolution screens).
W = 224; H = 580; pad = 16; gap = 28;
S = ones(H, W, 3);
L = [dir(fullfile(folder, "*.png")); dir(fullfile(folder, "*.jpg")); ...
     dir(fullfile(folder, "*.jpeg"))];
if isempty(L), return, end
[~, o] = sort(lower({L.name})); L = L(o);
imgs = cell(1, numel(L));
for k = 1:numel(L)
    [im, ~, a] = imread(fullfile(L(k).folder, L(k).name));
    im = im2double(im);
    if size(im, 3) == 1, im = repmat(im, 1, 1, 3); end
    if ~isempty(a)                                   % transparent -> white
        a = im2double(a);
        im = im .* a + (1 - a);
    end
    s = min((W - 2*pad) / size(im, 2), (H - 2*pad) / numel(L) / size(im, 1) * 0.9);
    imgs{k} = min(max(imresize(im, s, "lanczos3"), 0), 1);
end
total = sum(cellfun(@(i) size(i, 1), imgs)) + gap * (numel(imgs) - 1);
y = max(1, round((H - total) / 2));
for k = 1:numel(imgs)
    im = imgs{k}; [h, w, ~] = size(im);
    x = round((W - w) / 2) + 1;
    S(y:y+h-1, x:x+w-1, :) = im;
    y = y + h + gap;
end
end

function photon(ax, a, b, col, amp, waves, W)
% A photon: a wavy line from A to B, with a glow under it.
t = linspace(0, 1, 400);
d = b - a; L = hypot(d(1), d(2)); n = [-d(2) d(1)] / L;
env = sin(pi * t).^0.4;                            % tapers at both ends
w = amp * W / 200 * env .* sin(2*pi*waves*t);
x = a(1) + d(1)*t + n(1)*w; y = a(2) + d(2)*t + n(2)*w;
plot(ax, x, y, "-", Color=[col 0.25], LineWidth=7);
plot(ax, x, y, "-", Color=col, LineWidth=2.2);
% An arrowhead at the far end.
u = d / L; h = 0.022 * W;
tip = b; base1 = b - h*u + 0.5*h*n; base2 = b - h*u - 0.5*h*n;
patch(ax, [tip(1) base1(1) base2(1)], [tip(2) base1(2) base2(2)], col, EdgeColor="none");
end
