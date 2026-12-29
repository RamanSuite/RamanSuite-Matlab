function b = defaultBeta(model)
%DEFAULTBETA  The conventional starting exponent for each order-parameter form.
if model == "landau", b = 0.25; else, b = 0.35; end
end
