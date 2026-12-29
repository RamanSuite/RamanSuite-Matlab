function out = applyResponse(s, resp, opts)
%APPLYRESPONSE  Divide a spectrum by an instrument response curve.
%
%   out = raman.correct.applyResponse(S, R) where R comes from
%   raman.correct.instrumentResponse.
%
%   Options:
%       MinResponse  refuse to divide where the response is below this
%                    (default 1e-3); those points are left uncorrected and
%                    counted in the history, rather than exploding.
%
%   Accepts a raman.Spectrum or a raman.SpectrumSet.
%
%   See also raman.correct.instrumentResponse

arguments
    s
    resp
    opts.MinResponse (1,1) double = 1e-3
end

r = raman.correct.asSpectrum(resp, "instrument response");

if isa(s, "raman.SpectrumSet")
    if s.isShared
        % Fast path; see the note in raman.correct.darkSubtract.
        yr = heldAt(r, s.x);
        k = yr(:)' >= opts.MinResponse;
        out = s;
        out.Y(:,k) = s.Y(:,k) ./ yr(k)';
        out = out.addHistory("applyResponse", struct( ...
            'minResponse', opts.MinResponse, 'nSkipped', nnz(~k)));
        return
    end
    o = opts;
    out = s.apply(@(sp) raman.correct.applyResponse(sp, r, ...
        MinResponse=o.MinResponse), Label="applyResponse");
    return
end

yr = heldAt(r, s.x);
y = s.y;
k = yr >= opts.MinResponse;
y(k) = y(k) ./ yr(k);

out = s.withY(y, "applyResponse", struct( ...
    'minResponse', opts.MinResponse, 'nSkipped', nnz(~k)));
end

function yr = heldAt(r, x)
%HELDAT  The response at X, held at its end values outside its range.
%   A response is measured over a range; beyond it, extrapolating a line
%   through the last two points can run anywhere, so the end value stands.
lo = min(r.x); hi = max(r.x);
yr = interp1(r.x, r.y, min(max(x(:), lo), hi), "linear");
end
