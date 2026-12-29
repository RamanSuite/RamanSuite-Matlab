classdef Prefs
%PREFS  Settings that outlive a session: recent projects and defaults.
%
%   These live in MATLAB's own preference store, not in the suite folder, so
%   the code stays read-only and movable and nothing has to be written next
%   to it. A project's own settings still live inside the project; this is
%   only for what the *application* remembers between runs.
%
%       raman.app.Prefs.get("AutoSave", true)
%       raman.app.Prefs.set("AutoSave", false)
%       raman.app.Prefs.recent()            % most recent project first
%       raman.app.Prefs.addRecent("D:\work\TbFeO3")
%       raman.app.Prefs.forget()            % clear the lot
%
%   See also RamanApp, raman.app.Commands, raman.project.Project

    properties (Constant)
        GROUP = "RamanSuite"
        MAXRECENT = 8
    end

    methods (Static)
        function v = get(name, default)
            %GET  One preference, with the value to use when it has none.
            arguments, name (1,1) string, default = [], end
            g = char(raman.app.Prefs.GROUP);
            if ispref(g, char(name))
                v = getpref(g, char(name));
            else
                v = default;
            end
        end

        function set(name, value)
            %SET  Remember one preference.
            arguments, name (1,1) string, value, end
            setpref(char(raman.app.Prefs.GROUP), char(name), value);
            C = raman.app.Prefs.memory();
            if isKey(C, char(name)), C(char(name)) = value; end
        end

        function v = cached(name, default)
            %CACHED  GET, read once and then held in memory: for a setting
            %   read at every redraw (the plots' grid), where MATLAB's own
            %   preference store, read from disk each time, was a cost.
            %   SET keeps it current.
            arguments, name (1,1) string, default = [], end
            C = raman.app.Prefs.memory();
            k = char(name);
            if ~isKey(C, k), C(k) = raman.app.Prefs.get(name, default); end
            v = C(k);
        end

        function C = memory()
            persistent M
            if isempty(M) || ~isvalid(M), M = containers.Map("KeyType", "char", "ValueType", "any"); end
            C = M;
        end

        function list = recent()
            %RECENT  Projects opened before, most recent first, skipping any
            %   that have since been moved or deleted.
            list = string(raman.app.Prefs.get("Recent", string.empty(1,0)));
            list = reshape(list, 1, []);
            if isempty(list), return, end
            list = list(arrayfun(@isfolder, list) & ~raman.app.Prefs.isScratch(list));
        end

        function addRecent(root)
            %ADDRECENT  Put a project at the top of the recent list. A
            %   project in the system's temporary folder: the tests', a
            %   script's, is never remembered: it would push real ones off.
            arguments, root (1,1) string, end
            if raman.app.Prefs.isScratch(root), return, end
            list = string(raman.app.Prefs.get("Recent", string.empty(1,0)));
            list = reshape(list, 1, []);
            list = list(list ~= root);
            list = [root, list];
            if numel(list) > raman.app.Prefs.MAXRECENT
                list = list(1:raman.app.Prefs.MAXRECENT);
            end
            raman.app.Prefs.set("Recent", list);
        end

        function forgetRecent(root)
            %FORGETRECENT  Take one project off the recent list (the folder stays).
            arguments, root (1,1) string, end
            list = string(raman.app.Prefs.get("Recent", string.empty(1,0)));
            list = reshape(list, 1, []);
            raman.app.Prefs.set("Recent", list(list ~= root));
        end

        function tf = isScratch(p)
            %ISSCRATCH  True for a folder inside the system's temporary folder.
            %   The preference "RememberScratch" (a test of the list itself)
            %   turns this off.
            t = lower(string(strip(tempdir, "right", filesep)));
            tf = startsWith(lower(string(p)), t);
            if isequal(raman.app.Prefs.get("RememberScratch", false), true)
                tf = false(size(tf));
            end
        end

        function forget()
            %FORGET  Throw away everything the application remembers.
            g = char(raman.app.Prefs.GROUP);
            if ispref(g), rmpref(g); end
            remove(raman.app.Prefs.memory(), keys(raman.app.Prefs.memory()));
        end

        function p = root()
            %ROOT  Where the suite is installed, wherever it has been moved to.
            p = string(fileparts(which("RamanApp")));
        end
    end
end
