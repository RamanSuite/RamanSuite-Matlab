function S = deletePoints(S, range, opts)
%DELETEPOINTS  Take bad points out of spectra: bridge them, or cut them.
%
%   S = raman.clean.deletePoints(S, [lo hi], Spectra=k, How="bridge")
%
%   S       a raman.SpectrumSet
%   range   [lo hi] in Raman shift: the points with lo <= x <= hi
%   Spectra which spectra (indices); default all
%   How     "bridge"  replace them with a straight line between the points
%                     either side; the usual repair for a spike or a dead
%                     pixel, and the spectrum keeps its grid
%           "cut"     remove those Raman shifts from every spectrum (the set
%                     must share one grid, so a cut is always all spectra)
%
%   The set's history records what was done, so a figure or report can say
%   which points were repaired.
%
%   See also raman.clean.cosmic, raman.clean.stitch, raman.app.ui.CleanWindow

arguments
    S raman.SpectrumSet
    range (1,2) double
    opts.Spectra double = []
    opts.How (1,1) string {mustBeMember(opts.How, ["bridge" "cut"])} = "bridge"
end
range = sort(range);
k = opts.Spectra; if isempty(k), k = 1:S.nSpectra; end

if opts.How == "cut"
    if S.isShared
        keep = ~(S.x >= range(1) & S.x <= range(2));
        if ~any(~keep), return, end
        S.x = S.x(keep); S.Y = S.Y(:, keep);
    else
        for i = 1:S.nSpectra
            s = S.ragged{i};
            keep = ~(s.x >= range(1) & s.x <= range(2));
            s.x = s.x(keep); s.y = s.y(keep);
            S.ragged{i} = s;
        end
    end
    S = S.addHistory("deletePoints", struct('range', range, 'how', "cut", 'spectra', "all"));
    return
end

n = 0;
for i = reshape(k, 1, [])
    s = S.get(i);
    in = s.x >= range(1) & s.x <= range(2);
    if ~any(in) || nnz(~in) < 2, continue, end
    y = s.y;
    y(in) = interp1(s.x(~in), y(~in), s.x(in), "linear", "extrap");
    s.y = y;
    S = S.set(i, s);
    n = n + 1;
end
S = S.addHistory("deletePoints", struct('range', range, 'how', "bridge", 'spectra', k, 'n', n));
end
