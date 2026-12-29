function p = paramStruct(R)
%PARAMSTRUCT  A fit result as a plain struct of named constants and errors.
%
%   p = raman.physics.paramStruct(R) gives p.w0, p.w0_err, p.C, p.C_err, ...
%   plus p.R2, p.RMSE and p.Range. Term labels are stripped, since a physics
%   model has exactly one term and "an.w0" is noise in a printout.
%
%   See also raman.physics.anharmonic, raman.fit.Result

arguments
    R (1,1) raman.fit.Result
end

p = struct();
names = R.paramNames;
for i = 1:numel(names)
    parts = split(names(i), ".");
    f = matlab.lang.makeValidName(parts(end));
    p.(f) = R.P(i);
    p.(f + "_err") = R.SE(i);
end
p.R2 = R.GOF.R2;
p.RMSE = R.GOF.RMSE;
p.Range = R.Range;
p.nPoints = R.GOF.nPoints;
p.Converged = R.Converged;
end
