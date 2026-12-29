function n = refName(s)
%REFNAME  A reference spectrum's name, or a note that there was not one.
if isempty(s)
    n = "(none)";
else
    n = s.name;
    if strlength(n) == 0, n = s.source; end
    if strlength(n) == 0, n = "(unnamed)"; end
end
end
