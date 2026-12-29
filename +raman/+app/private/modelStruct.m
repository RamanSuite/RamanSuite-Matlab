function s = modelStruct(M)
%MODELSTRUCT  A fit model as plain data, so model.json is readable and could
%   be rebuilt from later.
s = struct();
s.Name = M.Name;
s.nTerms = M.nTerms;
T = M.paramTable();
s.Terms = struct('Label', {}, 'Component', {});
for k = 1:M.nTerms
    s.Terms(k).Label = M.Terms(k).Label;
    s.Terms(k).Component = M.Terms(k).Comp.Name;
end
s.Parameters = struct('Name', {}, 'Value', {}, 'Lower', {}, 'Upper', {}, ...
    'Fixed', {}, 'Tie', {});
for k = 1:height(T)
    s.Parameters(k).Name  = T.Term(k) + "." + T.Parameter(k);
    s.Parameters(k).Value = T.Value(k);
    s.Parameters(k).Lower = T.Lower(k);
    s.Parameters(k).Upper = T.Upper(k);
    s.Parameters(k).Fixed = T.Fixed(k);
    s.Parameters(k).Tie   = T.Tie(k);
end
end
