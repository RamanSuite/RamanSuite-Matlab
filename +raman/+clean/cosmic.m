function [S, found] = cosmic(S, opts)
%COSMIC  Find and remove cosmic-ray spikes.
%
%   [S, found] = raman.clean.cosmic(S, Threshold=5, Width=3)
%
%   A cosmic ray deposits its charge in one or a few pixels: the spectrum
%   jumps up and comes straight back down. A Raman line, however narrow,
%   rises and falls over several points. So the test is on the steps between
%   neighbouring points, after Whitaker & Hayes, Chemometr. Intell. Lab. Syst.
%   179 (2018) 82:
%
%       z = 0.6745 (dy - median(dy)) / MAD(dy)
%
%   the modified z-score of the first differences, robust because neither the
%   median nor the median absolute deviation (MAD) is moved by the spikes
%   themselves. A spike is a step UP with z > Threshold followed, within Width
%   points, by a step DOWN with z < -Threshold that brings the curve back below
%   half the jump, standing on a quiet stretch: the steps just outside it are
%   below the threshold. (At the top of a real line, however sharp, they are
%   steep too, so the line is left alone.) Its points are replaced by the
%   straight line joining the points either side, the same repair as
%   Delete points, bridge.
%
%   Options
%     Threshold  how many robust sigmas a step must reach (default 5). Lower
%                finds smaller spikes and risks the edge of a sharp line.
%     Width      the widest spike, in points (default 3). Anything wider that
%                rises and falls is a feature of the sample, and is left alone.
%     Spectra    which spectra (indices); default all
%
%   FOUND lists every spike repaired: Spectrum (index), Name, Position (the
%   Raman shift of its highest point), Points, and Height above the bridge.
%   The set's history records the settings and the count.
%
%   WHAT TO CHECK.  A very narrow, very strong Raman line (a silicon reference
%   at high resolution, a plasma line) can pass this test. Look at FOUND before
%   trusting the repair, and raise Threshold or lower Width if a real line is
%   listed.
%
%   See also raman.clean.deletePoints, raman.clean.stitch, raman.app.ui.CleanWindow

arguments
    S raman.SpectrumSet
    opts.Threshold (1,1) double {mustBePositive} = 5
    opts.Width (1,1) double {mustBePositive, mustBeInteger} = 3
    opts.Spectra double = []
end

k = opts.Spectra;
if isempty(k), k = 1:S.nSpectra; end

idx = zeros(0,1); names = strings(0,1); pos = zeros(0,1); npts = zeros(0,1); hgt = zeros(0,1);
for i = reshape(k, 1, [])
    s = S.get(i);
    [y, runs] = repair(s.x(:), s.y(:), opts.Threshold, opts.Width);
    if isempty(runs), continue, end
    for r = 1:size(runs, 1)
        a = runs(r, 1); b = runs(r, 2);
        [peak, j] = max(s.y(a:b) - y(a:b));
        idx(end+1,1) = i;                     %#ok<AGROW>
        names(end+1,1) = string(s.name);      %#ok<AGROW>
        pos(end+1,1) = s.x(a + j - 1);        %#ok<AGROW>
        npts(end+1,1) = b - a + 1;            %#ok<AGROW>
        hgt(end+1,1) = peak;                  %#ok<AGROW>
    end
    s.y = y;
    S = S.set(i, s);
end

found = table(idx, names, pos, npts, hgt, ...
    VariableNames=["Spectrum" "Name" "Position" "Points" "Height"]);
S = S.addHistory("cosmic", struct('threshold', opts.Threshold, 'width', opts.Width, ...
    'spectra', k, 'spikes', height(found)));
end

% =========================================================================
function [y, runs] = repair(x, y, thr, width)
%REPAIR  The spikes of one spectrum, bridged. RUNS is [first last] per spike.
runs = zeros(0, 2);
n = numel(y);
if n < 5, return, end
d = diff(y);
med = median(d);
mad = median(abs(d - med));
if mad == 0
    mad = mean(abs(d - med)) / 1.2533;   % flat data: fall back on the mean deviation
end
if ~(mad > 0), return, end
z = 0.6745 * (d - med) / mad;

y0 = y;
j = 1;
while j <= numel(z)
    if z(j) > thr
        % Step up into point j+1. The spike ends at the first step down, within
        % WIDTH points, after which the curve is back below half the jump.
        jump = y0(j+1) - y0(j);
        b = 0;
        for m = 1:min(width, numel(z) - j)
            if z(j+m) < -thr && y0(j+m+1) - y0(j) < jump / 2
                b = j + m;          % last point of the spike
                break
            end
        end
        a = j + 1;                  % first point of the spike
        % A spike stands on a quiet stretch: the steps just outside it are
        % noise. At the top of a real line they are steep too, and it is left.
        quiet = (j == 1 || abs(z(j-1)) < thr) && (b + 1 > numel(z) || abs(z(b+1)) < thr);
        if b > 0 && quiet && a > 1 && b < n
            y(a:b) = interp1([x(a-1) x(b+1)], [y0(a-1) y0(b+1)], x(a:b));
            runs(end+1, :) = [a b]; %#ok<AGROW>
            j = b + 1;
            continue
        end
    end
    j = j + 1;
end
end
