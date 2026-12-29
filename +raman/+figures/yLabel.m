function s = yLabel(unit)
%YLABEL  The y-axis label for spectra in this unit.
%
%   raman.figures.yLabel("counts")   -> "Intensity (counts)"
%   raman.figures.yLabel("chi")      -> "χ″(ω) (arb. units)"
%
%   Bose-corrected spectra are marked "chi" by raman.correct.boseCorrect:
%   divided by the thermal population factor, what is left is the imaginary
%   part of the Raman susceptibility, and the axis says so.
%
%   See also raman.correct.boseCorrect

unit = string(unit);
if unit == "chi"
    s = "χ″(ω) (arb. units)";
elseif strlength(unit) == 0
    s = "Intensity";
else
    s = "Intensity (" + unit + ")";
end
end
