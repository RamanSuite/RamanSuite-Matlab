function c = get(name)
%GET  Fetch a model component by name.
%
%   c = raman.model.get("quadQEP")
%
%   Unknown names fail with the list of what is available and a nudge toward
%   defining your own, which is the usual reason a name is missing.
%
%   See also raman.model.library, raman.model.fromExpression

arguments
    name (1,1) string
end

L = raman.model.library();
if isKey(L, char(name))
    c = L(char(name));
    return
end

% Case-insensitive rescue: the name is nearly always just miscapitalised.
k = string(keys(L));
hit = find(lower(k) == lower(name), 1);
if ~isempty(hit)
    c = L(char(k(hit)));
    return
end

near = k(contains(lower(k), lower(name)) | contains(lower(name), lower(k)));
msg = sprintf("No model component named '%s'.", name);
if ~isempty(near)
    msg = msg + sprintf("\nDid you mean: %s?", strjoin(near, ", "));
end
msg = msg + sprintf("\nAvailable: %s", strjoin(sort(k), ", "));
msg = msg + newline + "To add your own, see raman.model.fromExpression " + ...
    "or drop a plugin in RamanSuite/userlib.";
error("raman:model:unknownComponent", "%s", msg);
end
