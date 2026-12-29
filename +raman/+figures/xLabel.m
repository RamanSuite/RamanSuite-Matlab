function s = xLabel(unit, opts)
%XLABEL  The x-axis label for spectra in this unit, and the unit as text.
%
%   raman.figures.xLabel("cm^-1")              -> "Raman shift (cm^{-1})"
%   raman.figures.xLabel("cm^-1", Text=true)   -> "cm⁻¹"
%
%   The one place a unit is turned into something to show. On an axis, TeX
%   has to raise the whole exponent, "cm^-1" raises only the minus and
%   prints cm⁻1. In a label, a field or a dialog there is no TeX at all, so
%   Text=true gives the unit with real superscripts.
%
%   See also raman.figures.yLabel

arguments
    unit = "cm^-1"
    opts.Text (1,1) logical = false
end
u = string(unit);
if strlength(u) == 0, u = "cm^-1"; end
if opts.Text
    s = replace(u, ["cm^{-1}" "cm^-1" "^{-1}" "^-1"], ["cm⁻¹" "cm⁻¹" "⁻¹" "⁻¹"]);
    return
end
u = replace(u, "^{-1}", "^-1");
s = "Raman shift (" + replace(u, "^-1", "^{-1}") + ")";
end
