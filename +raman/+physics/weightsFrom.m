function w = weightsFrom(spec, e, n)
%WEIGHTSFROM  Turn a Weights option plus an error column into a weight vector.
%
%   "errors"  1/sigma, the right thing when the error bars mean something,
%             which they do here, since they came out of the spectral fits.
%             Falls back to uniform (with a warning) when no errors survived,
%             rather than silently weighting by nothing.
%   "none"    uniform
%   a vector  used as given
%
%   See also raman.physics.anharmonic, raman.fit.fitSpectrum

arguments
    spec
    e (:,1) double
    n (1,1) double
end

if isnumeric(spec) && ~isempty(spec)
    w = spec(:);
    if numel(w) ~= n
        error("raman:physics:badWeights", ...
            "A numeric Weights vector needs %d entries, got %d.", n, numel(w));
    end
    return
end

switch lower(string(spec))
    case "none"
        w = ones(n,1);
    case "errors"
        good = isfinite(e) & e > 0;
        if nnz(good) < 0.5 * n
            if nnz(good) > 0
                warning("raman:physics:sparseErrors", ...
                    "Only %d of %d points have a usable error bar, so the fit " + ...
                    "is unweighted. Weighting a minority of points would bias " + ...
                    "the result towards them.", nnz(good), n);
            end
            w = ones(n,1);
            return
        end
        w = ones(n,1);
        % Points without an error get the median weight rather than infinite
        % weight; they are ordinary points, not perfect ones.
        w(good) = 1 ./ e(good);
        w(~good) = median(w(good));
        w = w / median(w);        % keep chi2red near 1 in scale
    otherwise
        error("raman:physics:badWeights", ...
            "Weights must be ""errors"", ""none"" or a vector; got ""%s"".", spec);
end
end
