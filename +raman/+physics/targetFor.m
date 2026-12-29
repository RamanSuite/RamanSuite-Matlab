function t = targetFor(quantity)
%TARGETFOR  Is this quantity a frequency or a linewidth?
%
%   Decides which member of a model pair (klemensShift vs klemensWidth) a
%   column name belongs to, so the caller does not have to say twice.
%
%   See also raman.physics.anharmonic

arguments
    quantity (1,1) string
end

q = lower(quantity);
widthish = ["fwhm" "width" "gamma" "linewidth" "w" "wl" "wg" "g0" "hwhm"];
shiftish = ["centre" "center" "xc" "w0" "shift" "frequency" "omega" "position" "x0"];

if any(q == widthish) || contains(q, "width") || contains(q, "fwhm") || ...
        contains(q, "gamma")
    t = "width";
elseif any(q == shiftish) || contains(q, "centre") || contains(q, "center") || ...
        contains(q, "shift")
    t = "shift";
else
    % An area or an amplitude is neither; the shift form is the sensible
    % default because it is the one with no fixed occupation frequency.
    t = "shift";
end
end
