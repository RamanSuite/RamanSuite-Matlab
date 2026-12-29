function [v, e] = relativeTo(T, qty, ref)
%RELATIVETO  A peak quantity divided by the same quantity of a reference,
%   spectrum by spectrum.
%
%   [v, e] = raman.peaks.relativeTo(T, QTY, REF) for the peak table T (one row
%   per peak per spectrum, with Term, Index, QTY and, if present, QTY_err)
%   returns, for every row, QTY divided by the reference in the same
%   spectrum, and its error:
%
%     REF = "strongest"   the largest QTY of any peak in that spectrum: the
%                         strongest peak reads 1, every other its fraction
%     REF = a peak label  that peak's QTY in the same spectrum: the ratio of
%                         one peak to another, e.g. ph2 / ph1
%     REF = "" or "none"  QTY itself, unchanged
%
%   Errors: for a named peak both errors are combined,
%   e = v * sqrt((e1/q1)^2 + (eRef/qRef)^2); for "strongest" the error of
%   the row's own value is scaled (the reference is the measured maximum).
%
%   See also raman.peaks.track, raman.app.PeaksStage

arguments
    T table
    qty (1,1) string
    ref (1,1) string = "strongest"
end
q = double(T.(qty));
vn = string(T.Properties.VariableNames);
eq = nan(size(q));
if ismember(qty + "_err", vn), eq = double(T.(qty + "_err")); end
if ref == "" || ref == "none"
    v = q; e = eq; return
end
[g, ~] = findgroups(T.Index);
if ref == "strongest"
    mx = splitapply(@(z) max([z(isfinite(z)); -Inf]), q, g);
    r = mx(g); er = zeros(size(r));
else
    isRef = string(T.Term) == ref;
    r = nan(size(q)); er = nan(size(q));
    [ok, loc] = ismember(T.Index, T.Index(isRef));
    refRows = find(isRef);
    r(ok) = q(refRows(loc(ok)));
    er(ok) = eq(refRows(loc(ok)));
end
v = q ./ r;
v(~isfinite(r) | r == 0) = NaN;
e = abs(v) .* sqrt((eq ./ q).^2 + (er ./ r).^2);
end
