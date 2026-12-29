function [flag, reason] = flag(T, var, opts)
%FLAG  The quality checks applied to a track table.
%
%   [flag, reason] = raman.peaks.flag(T, VAR) returns a logical per row and a
%   readable reason. Kept separate from raman.peaks.track so the same rules can
%   be re-run after a table has been edited (see raman.peaks.Tracks.reflag) and
%   so the thresholds are in one place where they can be argued with.
%
%   Row checks
%     not fitted / not converged / at bound / NaN / low R2 / weak
%   Track checks (each track against its own neighbours, which is the only
%   meaningful comparison, a 2 cm^-1 step is nothing for a broad magnon band
%   and enormous for a sharp phonon)
%     jump          a centre step far above the track's typical step
%     big error     a centre error far above the track's typical error
%     narrow        an FWHM far below the track's median
%   These three are OFF by default; see the arguments block for why.
%
%   Options: R2Min, JumpFactor, ErrFactor, MinFraction, NarrowFactor
%
%   See also raman.peaks.track, raman.peaks.Tracks

arguments
    T table
    var (1,1) string = ""
    opts.R2Min (1,1) double = 0.90
    % The three trend-shape checks are off unless asked for. A centre that
    % moves further between two temperatures than it usually does is the
    % measurement saying something (a mode softening faster near a
    % transition is the result, not a defect) and flagging it invites
    % throwing away the interesting points. A flag should mean the fit did
    % not work: it failed, it did not converge, it came out as NaN, or it is
    % sitting against a bound and so is reporting the bound rather than the
    % data. Set JumpFactor or ErrFactor to a finite number to get the old
    % neighbour comparisons back.
    opts.JumpFactor (1,1) double = Inf
    opts.ErrFactor (1,1) double = Inf
    opts.MinFraction (1,1) double = 0.01
    opts.NarrowFactor (1,1) double = 0
end

n = height(T);
flag = false(n,1);
reason = strings(n,1);
has = @(c) ismember(c, string(T.Properties.VariableNames));

% Row checks, whole columns at a time: a per-row loop indexing into a table
% is what made this slow on long series.
if has("Fitted"), unfit = ~T.Fitted; else, unfit = false(n,1); end
fitted = ~unfit;
if any(unfit)
    [flag(unfit), reason(unfit)] = raise(reason(unfit), "not fitted");
end
if has("Converged")
    m = fitted & ~T.Converged;
    [flag(m), reason(m)] = raise(reason(m), "not converged");
end
if has("AtBound")
    m = fitted & T.AtBound;
    [flag(m), reason(m)] = raise(reason(m), "at bound");
end
% A parameter or its error that came back as NaN is not a value at all.
% Nothing downstream can use it and nothing should plot it. Only the first
% such column is named.
done = ~fitted;
for c = ["Centre" "Centre_err" "FWHM" "FWHM_err" "Area"]
    if ~has(c), continue, end
    m = ~done & ~isfinite(T.(c));
    [flag(m), reason(m)] = raise(reason(m), c + " is not a number");
    done = done | m;
end
if has("R2")
    m = fitted & isfinite(T.R2) & T.R2 < opts.R2Min;
    [flag(m), reason(m)] = raise(reason(m), compose("low R2 (%.4f)", T.R2(m)));
end
if has("Fraction")
    m = fitted & isfinite(T.Fraction) & T.Fraction < opts.MinFraction;
    [flag(m), reason(m)] = raise(reason(m), ...
        compose("weak (%.1f%% of the spectrum)", 100*T.Fraction(m)));
end

if ~has("Term") || n == 0, return, end

% Rows of each track in one pass, rather than a full scan per track.
[~, ~, gi] = unique(T.Term);
groups = accumarray(gi, (1:n)', [], @(v) {sort(v)});
for gk = 1:numel(groups)
    k = groups{gk};
    if numel(k) < 3, continue, end

    if has("Centre")
        c = T.Centre(k);
        d = abs(diff(c));
        med = median(d(isfinite(d)));
        if isfinite(med) && med > 0
            % d(i) is the step from row i to row i+1, so a step that is too
            % big flags the row it lands on, index i+1.
            for i = reshape(find(d > opts.JumpFactor * med), 1, [])
                [flag(k(i+1)), reason(k(i+1))] = raise(reason(k(i+1)), ...
                    sprintf("jump of %.3g (typical step %.3g)", d(i), med));
            end
        end
    end

    if has("Centre_err")
        e = T.Centre_err(k);
        medE = median(e(isfinite(e) & e > 0));
        if isfinite(medE) && medE > 0
            for i = reshape(find(e > opts.ErrFactor * medE), 1, [])
                [flag(k(i)), reason(k(i))] = raise(reason(k(i)), ...
                    sprintf("centre error %.3g vs typical %.3g", e(i), medE));
            end
        end
    end

    if has("FWHM")
        w = T.FWHM(k);
        medW = median(w(isfinite(w)));
        if isfinite(medW) && medW > 0
            for i = reshape(find(w < opts.NarrowFactor * medW), 1, [])
                [flag(k(i)), reason(k(i))] = raise(reason(k(i)), ...
                    sprintf("FWHM %.3g, far below the track median %.3g", ...
                        w(i), medW));
            end
        end
    end
end
end

% =========================================================================
function [f, s] = raise(s, msg)
%RAISE  Append MSG to each reason in S (vectorised; MSG scalar or per-row).
f = true(size(s));
if isempty(s), return, end
first = strlength(s) == 0;
s(~first) = s(~first) + "; ";
s = s + msg;
end
