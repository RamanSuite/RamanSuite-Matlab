function [x, y, e, label, omega0] = pullCurve(source, term, quantity, opts)
%PULLCURVE  Get (x, y, error) out of whatever the caller had to hand.
%
%   Shared by every raman.physics module so they all accept the same three
%   things: a raman.peaks.Tracks plus a track name, a table, or plain vectors.
%
%   [x, y, e, label, omega0] = raman.physics.pullCurve(SOURCE, TERM, QUANTITY)
%
%   OMEGA0 comes back as the lowest-x centre of that track when the source
%   knows it, so a linewidth fit can fix its occupation factor to something
%   measured rather than guessed. It is NaN when the source cannot supply it.
%
%   See also raman.physics.anharmonic, raman.peaks.Tracks

arguments
    source
    term = ""
    quantity (1,1) string = "Centre"
    opts.Errors (:,1) double = []
    opts.DropFlagged (1,1) logical = false
    opts.Var (1,1) string = ""
end

omega0 = NaN;
label = "";
if (isstring(term) || ischar(term)) && isscalar(string(term))
    label = string(term);
end

if isa(source, "raman.peaks.Tracks")
    if strlength(label) == 0
        if numel(source.terms) > 1
            error("raman:physics:whichTrack", ...
                "This set has %d tracks (%s); name the one to fit.", ...
                numel(source.terms), strjoin(source.terms, ", "));
        end
        term = source.terms(1);
        label = term;
    else
        term = label;
    end
    [x, y, e] = source.curve(term, quantity, DropFlagged=opts.DropFlagged);
    % The bare frequency a width fit needs: the coldest measured centre.
    try
        [xc, cc] = source.curve(term, "Centre", DropFlagged=opts.DropFlagged);
        if ~isempty(cc), omega0 = cc(find(xc == min(xc), 1)); end
    catch
    end
    if strlength(label) == 0, label = term; end
    return
end

if istable(source)
    vn = string(source.Properties.VariableNames);
    xv = opts.Var;
    if strlength(xv) == 0
        for cand = ["Temperature" "Position" "Time" "Pressure" "Field" "X"]
            if ismember(cand, vn), xv = cand; break, end
        end
    end
    if strlength(xv) == 0 || ~ismember(xv, vn)
        error("raman:physics:noXColumn", ...
            "Cannot tell which column is the abscissa. Pass Var=""...""; " + ...
            "the table has: %s.", strjoin(vn, ", "));
    end
    if ~ismember(quantity, vn)
        error("raman:physics:noYColumn", ...
            "The table has no column '%s'. It has: %s.", quantity, ...
            strjoin(vn, ", "));
    end
    if strlength(label) > 0 && ismember("Term", vn)
        source = source(source.Term == label, :);
    end
    x = source.(xv); y = source.(quantity);
    if ismember(quantity + "_err", vn)
        e = source.(quantity + "_err");
    else
        e = nan(size(y));
    end
    if ismember("Centre", vn) && ~isempty(x)
        omega0 = source.Centre(find(x == min(x), 1));
    end
    if strlength(label) == 0, label = quantity; end
else
    % plain vectors: pullCurve(T, y)
    x = source(:);
    if isnumeric(term) && ~isempty(term)
        y = term(:);
    else
        error("raman:physics:noY", ...
            "Given a vector of x values, the second argument must be the " + ...
            "matching y values.");
    end
    e = opts.Errors;
    if isempty(e), e = nan(size(y)); end
    label = quantity;
end

x = x(:); y = y(:); e = e(:);
if numel(x) ~= numel(y)
    error("raman:physics:sizeMismatch", ...
        "x has %d points but y has %d.", numel(x), numel(y));
end
if numel(e) ~= numel(y), e = nan(size(y)); end

keep = isfinite(x) & isfinite(y);
x = x(keep); y = y(keep); e = e(keep);
[x, k] = sort(x); y = y(k); e = e(k);

if numel(x) < 3
    error("raman:physics:tooFewPoints", ...
        "Only %d usable points: not enough to fit a temperature dependence.", ...
        numel(x));
end
end
