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
            %   the download address of the .mlappinstall for this MATLAB
            %   ("" if none; see INSTALLERFOR). Errors if GitHub cannot be
            %   reached.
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
                A = reshape(A, 1, []);
                k = raman.app.Links.installerFor(string({A.name}));
                if k > 0, asset = string(A(k).browser_download_url); end
            end
        end

        function k = installerFor(names, older2025b)
            %INSTALLERFOR  Which of a release's files (NAMES) this MATLAB
            %   installs: its index, or 0. A release carries two, built in
            %   R2024b and in R2025b ("RamanSuite-R2024b.mlappinstall",
            %   "RamanSuite-R2025b.mlappinstall"); R2025b and later take the
            %   second, earlier releases the first. A release with a single
            %   .mlappinstall (an older build) gives that one. OLDER2025B: whether
            %   this MATLAB is older than R2025b (asked of MATLAB if not given).
            if nargin < 2, older2025b = isMATLABReleaseOlderThan("R2025b"); end
            names = string(names);
            ok = endsWith(names, ".mlappinstall", IgnoreCase=true);
            want = "R2025b"; if older2025b, want = "R2024b"; end
            k = find(ok & contains(names, want, IgnoreCase=true), 1);
            if isempty(k), k = find(ok & ~contains(names, ["R2024b" "R2025b"], IgnoreCase=true), 1); end
            if isempty(k), k = 0; end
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
