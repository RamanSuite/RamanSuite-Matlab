function exe = publish_latex()
%PUBLISH_LATEX  pdflatex on this computer, or "".
%   Looks on the PATH first, then where MiKTeX, TeX Live and MacTeX install.
%
%   See also raman.report.publish
persistent found
if ~isempty(found) && (strlength(found) == 0 || isfile(found)), exe = found; return, end
exe = "";
if ispc, [st, p] = system("where pdflatex"); else, [st, p] = system("which pdflatex"); end
if st == 0
    p = strtrim(split(string(p), newline));
    p = p(strlength(p) > 0 & isfile(p));
    if ~isempty(p), exe = p(1); end
end
if strlength(exe) == 0
    if ispc
        c = [fullfile(string(getenv("LOCALAPPDATA")), "Programs", "MiKTeX", "miktex", "bin", "x64", "pdflatex.exe"), ...
             fullfile(string(getenv("ProgramFiles")), "MiKTeX", "miktex", "bin", "x64", "pdflatex.exe")];
        d = dir("C:\texlive\*\bin\windows\pdflatex.exe");
        if ~isempty(d), c(end+1) = fullfile(d(end).folder, d(end).name); end
    else
        c = ["/Library/TeX/texbin/pdflatex" "/usr/bin/pdflatex" "/usr/local/bin/pdflatex"];
    end
    for f = c
        if isfile(f), exe = f; break, end
    end
end
found = exe;
end
