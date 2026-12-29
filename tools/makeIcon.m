function files = makeIcon(outDir)
%MAKEICON  Draw the RamanSuite icon at every size the apps need.
%
%   makeIcon() writes RamanSuite_icon.png (1024 px) and RamanSuite_16 ...
%   RamanSuite_512.png into RamanSuite/resources: a rounded tile in the
%   window's navy, with a Raman spectrum; one sharp mode, three small
%   ones, drawn in white with a soft glow. The installed app, the
%   standalone program and the installers all take their icon from here, so
%   changing the look means changing this file and running it once.
%
%   See also buildApp, buildStandalone

arguments
    outDir (1,1) string = fullfile(fileparts(fileparts(mfilename("fullpath"))), "resources")
end
if ~isfolder(outDir), mkdir(outDir); end

N = 2048;                                   % drawn at 2x, then scaled down
[X, Y] = meshgrid((0.5:N) / N, (0.5:N) / N); % 0..1, y down

% ---- the tile: a rounded square, navy at the top to blue at the bottom ----
r = 0.21; m = 0.03;
dx = max(abs(X - 0.5) - (0.5 - m - r), 0);
dy = max(abs(Y - 0.5) - (0.5 - m - r), 0);
tile = smoothEdge(r - hypot(dx, dy), 1.5 / N);
top = [0.07 0.13 0.29]; bot = [0.13 0.38 0.78];
I = zeros(N, N, 3);
for c = 1:3, I(:,:,c) = top(c) + (bot(c) - top(c)) * Y; end

% ---- the spectrum ----------------------------------------------------------
% Sampled finely and marked on the grid; the true distance of every pixel
% to it (bwdist) gives an even line and glow, steep flanks included.
x = linspace(0.11, 0.89, 40000);
lor = @(x0, h, w) h ./ (1 + ((x - x0) / w).^2);
base = 0.72 - 0.03 * (x - 0.5);                   % a gently sloping baseline
y = base - lor(0.62, 0.43, 0.018) - lor(0.31, 0.12, 0.028) ...
         - lor(0.44, 0.065, 0.022) - lor(0.80, 0.095, 0.030);
mask = false(N);
ix = min(max(round(x * N), 1), N); iy = min(max(round(y * N), 1), N);
mask(sub2ind([N N], iy, ix)) = true;
d = double(bwdist(mask)) / N;                     % distance to the curve
lineW = 0.0085;
glow = exp(-(d / 0.04).^2) * 0.50;                % soft cyan glow
line = smoothEdge(lineW - d, 1.5 / N);

cyan = [0.55 0.86 1.00]; white = [1 1 1];
for c = 1:3
    ch = I(:,:,c);
    ch = ch + glow .* (cyan(c) - ch);
    ch = ch + line .* (white(c) - ch);
    I(:,:,c) = ch;
end
% The tile's soft inner highlight along the top edge.
hl = smoothEdge(0.08 - Y, 0.04) .* 0.10;
for c = 1:3, I(:,:,c) = I(:,:,c) + hl .* (1 - I(:,:,c)); end
I = min(max(I, 0), 1);
A = tile;

big = imresize(I, 0.5, "lanczos3"); bigA = imresize(A, 0.5, "lanczos3");
big = min(max(big, 0), 1); bigA = min(max(bigA, 0), 1);
files = string.empty(1,0);
f = fullfile(outDir, "RamanSuite_icon.png");
imwrite(big, f, Alpha=bigA); files(end+1) = f;
for s = [16 24 32 48 64 128 256 512]
    a = imresize(bigA, [s s], "lanczos3"); im = imresize(big, [s s], "lanczos3");
    f = fullfile(outDir, sprintf("RamanSuite_%d.png", s));
    imwrite(min(max(im, 0), 1), f, Alpha=min(max(a, 0), 1));
    files(end+1) = f; %#ok<AGROW>
end
fprintf("Icon written: %d files in %s\n", numel(files), outDir);
end

function a = smoothEdge(sd, w)
% 0 outside, 1 inside, a short ramp across the edge (anti-aliasing).
a = min(max(0.5 + sd / (2 * w), 0), 1);
end
