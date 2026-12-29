classdef Links
%LINKS  Where RamanSuite lives on GitHub: home page, problems, updates.
%
%   The repository is named once, in resources/credits.json:
%       "Repository": "owner/RamanSuite"
%
%       raman.app.Links.home()                 % https://github.com/owner/RamanSuite
%       raman.app.Links.issue(title, body)     % a new issue, filled in
%       [tag, page, asset] = raman.app.Links.latest()   % the newest release
%       raman.app.Links.isNewer("1.3.1", "1.3.0")       % true
%
%   See also raman.app.Commands

    methods (Static)
        function r = repo()
            %REPO  "owner/name" from resources/credits.json, or "" if unset.
            r = "";
            try
                c = jsondecode(fileread(fullfile(raman.app.Prefs.root(), ...
                    "resources", "credits.json")));
                if isfield(c, "Repository"), r = strtrim(string(c.Repository)); end
            catch
            end
            r = regexprep(r, "^(https?://)?(www\.)?github\.com/", "");
            r = regexprep(r, "(\.git)?/?$", "");
        end

        function u = home()
            u = "";
            r = raman.app.Links.repo();
            if strlength(r) > 0, u = "https://github.com/" + r; end
        end

        function u = issue(title, body)
            %ISSUE  The repository's new-issue page, title and text filled in.
            u = "";
            h = raman.app.Links.home();
            if strlength(h) == 0, return, end
            uri = matlab.net.URI(h + "/issues/new");
            uri.Query = matlab.net.QueryParameter("title", char(title), "body", char(body));
            u = string(uri);
        end

        function [tag, page, asset] = latest()
            %LATEST  The newest release: its tag ("v1.3.1"), its page, and
            %   the download address of its .mlappinstall ("" if none).
            %   Errors if GitHub cannot be reached.
            r = raman.app.Links.repo();
            if strlength(r) == 0
                error("raman:app:noRepository", "No GitHub repository is set.");
            end
            o = weboptions(Timeout=10, ContentType="json", ...
                HeaderFields={'Accept', 'application/vnd.github+json'});
            R = webread("https://api.github.com/repos/" + r + "/releases/latest", o);
            tag = string(R.tag_name); page = string(R.html_url); asset = "";
            if isfield(R, "assets") && ~isempty(R.assets)
                A = R.assets;
                if iscell(A), A = [A{:}]; end
                for a = reshape(A, 1, [])
                    if endsWith(string(a.name), ".mlappinstall")
                        asset = string(a.browser_download_url); break
                    end
                end
            end
        end

        function tf = isNewer(a, b)
            %ISNEWER  Is version A later than B? ("v1.4.0" > "1.3.9")
            va = parts(a); vb = parts(b);
            n = max(numel(va), numel(vb));
            va(end+1:n) = 0; vb(end+1:n) = 0;
            k = find(va ~= vb, 1);
            tf = ~isempty(k) && va(k) > vb(k);
            function v = parts(s)
                s = regexprep(string(s), "^[vV]", "");
                v = str2double(split(s, "."))';
                v(isnan(v)) = 0;
            end
        end
    end
end
