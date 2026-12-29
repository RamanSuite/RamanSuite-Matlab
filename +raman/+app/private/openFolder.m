function openFolder(p)
%OPENFOLDER  Show a folder in the system file browser.
try
    if ispc
        winopen(char(p));
    elseif ismac
        system("open """ + string(p) + """ &");
    else
        system("xdg-open """ + string(p) + """ &");
    end
catch
end
end
