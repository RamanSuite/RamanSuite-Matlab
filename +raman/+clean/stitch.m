function [S, info] = stitch(S, opts)
%STITCH  Join spectra measured in overlapping windows.
%
%   [S, info] = raman.clean.stitch(S, Groups={[1 2 3], [4 5 6]}, Overlap="scale")
%
%   For spectra taken in several spectral windows (e.g. 80-800 and
%   700-1500 cm^-1) at the same condition: each group becomes one spectrum,
%   which takes the place of the group's first member; the others leave the
%   set. The windows are joined in order of where they start.
%
%   Overlap  what happens where two windows overlap:
%     "scale"    (default) the next window is multiplied by the factor that
%                matches it to what is already joined, by least squares over
%                the overlap; detector efficiency and exposure differ from
%                window to window, then the two are cross-faded linearly
%                across the overlap, so the join has no step
%     "average"  no scaling; cross-faded across the overlap
%     "first"    the window already joined is kept in the overlap; the next
%                one contributes only beyond it
%
%   Groups   cell array of index vectors, one per spectrum to make; default
%            all spectra in one group.
%
%   INFO has one row per join: Group, Window (the spectrum joined), Overlap
%   (cm^-1 of overlap), Factor (the scale applied; 1 unless "scale"). A join
%   with no overlap is made all the same, the gap left as it is, Factor 1,
%   and Overlap 0: there is nothing to match it by.
%
%   The set's history records the groups and the factors.
%
%   See also raman.clean.deletePoints, raman.clean.cosmic, raman.app.ui.CleanWindow

arguments
    S raman.SpectrumSet
    opts.Groups = []
    opts.Overlap (1,1) string {mustBeMember(opts.Overlap, ["scale" "average" "first"])} = "scale"
end

groups = opts.Groups;
if isempty(groups), groups = {1:S.nSpectra}; end
if ~iscell(groups), groups = {groups}; end

spectra = arrayfun(@(i) S.get(i), 1:S.nSpectra, UniformOutput=false);
drop = false(1, S.nSpectra);
g = zeros(0,1); win = zeros(0,1); ov = zeros(0,1); fac = zeros(0,1);
for gi = 1:numel(groups)
    members = unique(round(groups{gi}(:)'), "stable");
    members = members(members >= 1 & members <= S.nSpectra);
    if numel(members) < 2, continue, end
    starts = cellfun(@(s) min(s.x), spectra(members));
    [~, order] = sort(starts);
    members = members(order);
    joined = spectra{members(1)};
    xj = joined.x(:); yj = joined.y(:);
    [xj, k] = sort(xj); yj = yj(k);
    for m = members(2:end)
        s = spectra{m};
        [xs, k] = sort(s.x(:)); ys = s.y(k);
        [xj, yj, width, f] = join(xj, yj, xs, ys, opts.Overlap);
        g(end+1,1) = gi; win(end+1,1) = m; ov(end+1,1) = width; fac(end+1,1) = f; %#ok<AGROW>
    end
    out = raman.Spectrum(xj, yj, xUnit=joined.xUnit, yUnit=joined.yUnit, ...
        Name=joined.name, Meta=joined.meta, Source=joined.source);
    spectra{members(1)} = out;
    drop(members(2:end)) = true;
end

keep = find(~drop);
meta = S.meta;
S2 = raman.SpectrumSet(spectra(keep), Name=S.name, ForceRagged=true);
if ~isempty(meta), S2.meta = meta(keep, :); end
S2.history = S.history;
S = S2.addHistory("stitch", struct('groups', {groups}, 'overlap', opts.Overlap, 'factors', fac));
info = table(g, win, ov, fac, VariableNames=["Group" "Window" "Overlap" "Factor"]);
end

% =========================================================================
function [x, y, width, f] = join(xa, ya, xb, yb, how)
%JOIN  Window B joined onto A (A starts first).
lo = max(min(xa), min(xb));
hi = min(max(xa), max(xb));
f = 1;
if ~(hi > lo)
    % No overlap: put them side by side, gap and all
    width = 0;
    x = [xa; xb(xb > max(xa))];
    y = [ya; yb(xb > max(xa))];
    return
end
width = hi - lo;
inA = xa >= lo & xa <= hi;
if how == "scale" && nnz(inA) >= 3
    % Least squares: the f that makes f*B closest to A over the overlap
    yA = ya(inA);
    bOnA = interp1(xb, yb, xa(inA), "linear");
    ok = isfinite(bOnA);
    den = sum(bOnA(ok).^2);
    if nnz(ok) >= 3 && den > 0
        f = sum(yA(ok) .* bOnA(ok)) / den;
    end
end
yb = f * yb;

before = xa < lo;                     % only A
overlapA = inA;                       % blended, on A's grid
after = xb > hi;                      % only B
x = [xa(before); xa(overlapA); xb(after)];
switch how
    case "first"
        yo = ya(overlapA);
    otherwise
        t = (xa(overlapA) - lo) / (hi - lo);         % 0 -> 1 across the overlap
        bOn = interp1(xb, yb, xa(overlapA), "linear", "extrap");
        yo = (1 - t) .* ya(overlapA) + t .* bOn;
end
y = [ya(before); yo; yb(after)];
% A extending past B's end (B inside A): keep A's tail
tailA = xa > hi;
if any(tailA) && max(xb) < max(xa)
    x = [x; xa(tailA)]; y = [y; ya(tailA)];
end
[x, k] = unique(x, "stable");
y = y(k);
[x, k] = sort(x); y = y(k);
end
