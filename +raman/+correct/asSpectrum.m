function s = asSpectrum(v, what)
%ASSPECTRUM  Coerce a file path, matrix or Spectrum into a raman.Spectrum.
%
%   Lets the correction functions accept a reference as whichever form the
%   caller has to hand, without each of them repeating the checks.

arguments
    v
    what (1,1) string = "reference"
end

if isa(v, "raman.Spectrum")
    s = v;
elseif isstring(v) || ischar(v)
    s = raman.io.read(string(v));
    if iscell(s)
        error("raman:correct:multiSpectrumReference", ...
            "The %s file '%s' holds several spectra; load the one you want " + ...
            "with raman.io.read(..., YColumn=n) and pass it directly.", what, v);
    end
elseif isnumeric(v) && size(v,2) >= 2
    s = raman.Spectrum(v(:,1), v(:,2), Name=what);
else
    error("raman:correct:badReference", ...
        "The %s must be a raman.Spectrum, a file path, or an [x y] matrix; " + ...
        "got a %s.", what, class(v));
end
end
