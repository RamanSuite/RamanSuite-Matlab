function exe = publish_browser()
%PUBLISH_BROWSER  A browser that can print a page to PDF, or "".
%   Edge is on every Windows computer; Chrome or Chromium elsewhere.
%
%   See also raman.report.publish
c = string.empty(1,0);
if ispc
    for root = [string(getenv("ProgramFiles(x86)")) string(getenv("ProgramFiles")) ...
                string(getenv("LOCALAPPDATA"))]
        c = [c, fullfile(root, "Microsoft", "Edge", "Application", "msedge.exe"), ...
                fullfile(root, "Google", "Chrome", "Application", "chrome.exe")]; %#ok<AGROW>
    end
elseif ismac
    c = ["/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", ...
         "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge", ...
         "/Applications/Chromium.app/Contents/MacOS/Chromium"];
else
    for n = ["google-chrome" "chromium" "chromium-browser" "microsoft-edge"]
        [st, p] = system("which " + n);
        if st == 0, c(end+1) = strtrim(string(p)); end %#ok<AGROW>
    end
end
exe = "";
for f = c
    if isfile(f), exe = f; return, end
end
end
