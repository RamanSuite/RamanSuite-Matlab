function E = external(source, opts)
%EXTERNAL  Bring another measurement onto the same temperature axis.
%
%   E = raman.physics.external("chi.txt", Onto=T) reads a two-column file of
%   (temperature, value): a susceptibility, a resistivity, a neutron order
%   parameter, and interpolates it onto the temperatures ONTO, returning a
%   table ready to plot beside the Raman result.
%
%   This is the step behind every "Raman area against Δχ(T)" figure. Doing it
%   explicitly, once, means the comparison is on the record: which file, which
%   column, interpolated or not, and how far outside its own range it was asked
%   to go.
%
%   Options
%     Onto        the abscissa to interpolate onto (required for a comparison)
%     Column      which column holds the value (default 2)
%     Invert      true takes 1/value first, for a file that stores 1/chi
%     Reference   subtract the value at this abscissa; gives Delta and
%                 AbsDelta columns, the |chi(T) - chi(T_N)| of the earlier
%                 scripts
%     RefValue    subtract this number instead, when the reference sits
%                 outside the measured range (chi(T_N) known from a fit)
%     Method      interpolation method (default "linear")
%     Extrapolate false (default) leaves points outside the file's range as
%                 NaN. Extrapolating a susceptibility past its data is how a
%                 comparison figure acquires a feature the sample never had.
%
%   Example
%       E = raman.physics.external("chiEmupermol.txt", Onto=W.Temperature, ...
%                                  RefValue=0.0472);
%       raman.figures.dualAxis(W.Temperature, W.Area, W.Area_err, E.AbsDelta);
%
%   See also raman.physics.spectralWeight, raman.figures.dualAxis

arguments
    source
    opts.Onto (:,1) double = []
    opts.Column (1,1) double = 2
    opts.Invert (1,1) logical = false
    opts.Reference (1,1) double = NaN
    opts.RefValue (1,1) double = NaN
    opts.Method (1,1) string = "linear"
    opts.Extrapolate (1,1) logical = false
    opts.Name (1,1) string = ""
end

% ---- read ---------------------------------------------------------------
if isnumeric(source)
    D = source;
    name = opts.Name;
elseif isstring(source) || ischar(source)
    f = string(source);
    if ~isfile(f)
        error("raman:physics:noFile", "No such file: %s", f);
    end
    D = readmatrix(f);
    D = D(all(isfinite(D(:, [1 min(opts.Column, size(D,2))])), 2), :);
    name = opts.Name;
    if strlength(name) == 0, [~, n0] = fileparts(f); name = string(n0); end
else
    error("raman:physics:badSource", ...
        "external takes a file path or a numeric [x value] matrix; got a %s.", ...
        class(source));
end

if size(D, 2) < opts.Column
    error("raman:physics:noColumn", ...
        "Asked for column %d but the data have only %d.", opts.Column, size(D,2));
end

x0 = D(:,1);
v0 = D(:,opts.Column);
if opts.Invert
    v0 = 1 ./ v0;
end
[x0, k] = sort(x0); v0 = v0(k);
good = isfinite(x0) & isfinite(v0);
x0 = x0(good); v0 = v0(good);

% ---- interpolate --------------------------------------------------------
if isempty(opts.Onto)
    x = x0; v = v0; outside = false(size(x));
else
    x = opts.Onto(:);
    if opts.Extrapolate
        v = interp1(x0, v0, x, opts.Method, "extrap");
    else
        v = interp1(x0, v0, x, opts.Method);
    end
    outside = x < min(x0) | x > max(x0);
    if any(outside)
        warning("raman:physics:outsideRange", ...
            "%d of %d points lie outside the external data (%.4g to %.4g). " + ...
            "They are %s.", nnz(outside), numel(x), min(x0), max(x0), ...
            ternary(opts.Extrapolate, "extrapolated; check them", "NaN"));
    end
end

E = table(x, v, outside, VariableNames=["X" "Value" "Extrapolated"]);

% ---- reference ----------------------------------------------------------
ref = NaN;
if ~isnan(opts.RefValue)
    ref = opts.RefValue;
elseif ~isnan(opts.Reference)
    ref = interp1(x0, v0, opts.Reference, opts.Method, "extrap");
end
if ~isnan(ref)
    E.Delta = v - ref;
    E.AbsDelta = abs(v - ref);
end

E.Properties.UserData = struct('Name', name, 'Reference', ref, ...
    'SourceRange', [min(x0) max(x0)], 'Column', opts.Column, ...
    'Inverted', opts.Invert);
end

function v = ternary(c, a, b)
if c, v = a; else, v = b; end
end
