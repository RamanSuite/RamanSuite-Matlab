function out = darkSubtract(s, dark, opts)
%DARKSUBTRACT  Subtract a dark/background reference from a spectrum.
%
%   out = raman.correct.darkSubtract(S, DARK) subtracts DARK, interpolating it
%   onto S's abscissa when the grids differ.
%
%   DARK may be a raman.Spectrum, a file path, or a numeric [x y] matrix.
%
%   Options:
%       Scale        multiply the dark by this before subtracting (default 1).
%                    Use the exposure ratio when the dark was taken with a
%                    different integration time.
%       ClipNegative set resulting negatives to zero (default FALSE)
%                    Off by default on purpose: clipping biases the noise floor
%                    upward and corrupts any subsequent integration or fit of a
%                    weak background. Turn it on only for display.
%       Smooth       moving-average span applied to the dark first (default 0)
%       Method       "raw" (default) subtracts the measured dark counts point
%                    by point; "polynomial" first fits a polynomial to the
%                    dark and subtracts that, evaluated at each spectrum's own
%                    x values, the dark's shape without its noise
%       Order        polynomial order for Method="polynomial" (default 3)
%
%   Accepts a raman.Spectrum or a raman.SpectrumSet.
%
%   See also raman.correct.instrumentResponse, raman.correct.boseCorrect

arguments
    s
    dark
    opts.Scale        (1,1) double  = 1
    opts.ClipNegative (1,1) logical = false
    opts.Smooth       (1,1) double  = 0
    opts.Method       (1,1) string {mustBeMember(opts.Method, ["raw" "polynomial"])} = "raw"
    opts.Order        (1,1) double {mustBeInteger, mustBeNonnegative} = 3
end

d = raman.correct.asSpectrum(dark, "dark reference");
if opts.Smooth > 1
    d = d.withY(movmean(d.y, round(opts.Smooth)), "smooth", ...
        struct('span', opts.Smooth));
end

% What is subtracted at any x: the measured dark, or the polynomial through it.
if opts.Method == "polynomial"
    darkAt = raman.correct.darkPolynomial(d, opts.Order);
else
    darkAt = @(xq) raman.correct.matchGrid(d, xq, "dark reference");
end
info = struct('dark', d.name, 'method', opts.Method, 'scale', opts.Scale, ...
    'clipNegative', opts.ClipNegative);
if opts.Method == "polynomial", info.order = opts.Order; end

if isa(s, "raman.SpectrumSet")
    if s.isShared
        % Fast path: the reference only has to be evaluated once, the
        % subtraction vectorises over the whole matrix, and any extrapolation
        % warning is issued once rather than once per spectrum.
        yd = darkAt(s.x);
        out = s;
        out.Y = s.Y - opts.Scale .* yd(:)';
        info.nNegative = nnz(out.Y < 0);
        if opts.ClipNegative, out.Y(out.Y < 0) = 0; end
        out = out.addHistory("darkSubtract", info);
        return
    end
    o = opts;
    out = s.apply(@(sp) raman.correct.darkSubtract(sp, d, ...
        Scale=o.Scale, ClipNegative=o.ClipNegative, Method=o.Method, ...
        Order=o.Order), Label="darkSubtract");
    return
end

yd = darkAt(s.x);
y = s.y - opts.Scale .* yd(:);

info.nNegative = nnz(y < 0);
if opts.ClipNegative
    y(y < 0) = 0;
end

out = s.withY(y, "darkSubtract", info);
end
