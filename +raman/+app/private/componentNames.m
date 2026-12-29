function n = componentNames(M)
%COMPONENTNAMES  The component behind each term of a model.
n = strings(1, M.nTerms);
for k = 1:M.nTerms
    n(k) = M.Terms(k).Comp.Name;
end
end
