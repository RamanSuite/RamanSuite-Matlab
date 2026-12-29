function s = axisLabel(quantity, target)
%AXISLABEL  A readable y-axis label for a fitted temperature dependence.

arguments
    quantity (1,1) string
    target (1,1) string = "shift"
end

switch lower(quantity)
    case {"centre", "center", "xc"}
        s = "Raman shift (cm^{-1})";
    case {"fwhm", "width", "gamma", "linewidth"}
        s = "Linewidth (cm^{-1})";
    case "area"
        s = "Integrated area (arb. units)";
    case "height"
        s = "Peak height (arb. units)";
    otherwise
        if target == "width"
            s = quantity + " (cm^{-1})";
        else
            s = quantity;
        end
end
end
