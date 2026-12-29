function varargout = register(c)
%REGISTER  Add a component to the session library, or read what is registered.
%
%   raman.model.register(C) makes component C available by name for the rest of
%   the session, overriding a built-in or plugin of the same name.
%
%   S = raman.model.register() returns the session map (used by
%   raman.model.library; you rarely need this directly).
%
%   raman.model.register("clear") empties the session registrations, restoring
%   the built-in and plugin versions.
%
%   A session registration is deliberately not persistent. To keep a component
%   across restarts, save it as a plugin file in RamanSuite/userlib; see
%   raman.model.exportPlugin.
%
%   See also raman.model.library, raman.model.Component, raman.model.exportPlugin

persistent SESSION
if isempty(SESSION)
    SESSION = containers.Map(KeyType="char", ValueType="any");
end

if nargin == 0
    varargout{1} = SESSION;
    return
end

if (isstring(c) || ischar(c)) && string(c) == "clear"
    SESSION = containers.Map(KeyType="char", ValueType="any");
    if nargout > 0, varargout{1} = SESSION; end
    return
end

if ~isa(c, "raman.model.Component")
    error("raman:model:notAComponent", ...
        "register expects a raman.model.Component, got a %s.", class(c));
end
c.validate();
SESSION(char(c.Name)) = c;

if nargout > 0, varargout{1} = SESSION; end
end
