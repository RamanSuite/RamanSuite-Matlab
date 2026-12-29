function assets(folder)
%ASSETS  Put what a report page needs beside it: KaTeX and the styles.
%
%   raman.report.assets(FOLDER) copies resources/katex and resources/report
%   into FOLDER/katex and FOLDER/style, once. A report page refers to them
%   by relative paths, so the folder can be zipped, moved or opened offline.
%
%   See also raman.report.Document, raman.report.publish

root = raman.app.Prefs.root();      % the suite folder, installed or compiled
res = fullfile(root, "resources");
if ~isfolder(folder), mkdir(folder); end
pairs = ["katex" "katex"; "report" "style"];
for i = 1:size(pairs, 1)
    src = fullfile(res, pairs(i,1)); dst = fullfile(folder, pairs(i,2));
    % Styles are copied every time, so an edit to a .css file shows at once.
    if pairs(i,1) == "report" || ~isfolder(dst)
        if ~isfolder(dst), mkdir(dst); end
        copyfile(fullfile(src, "*"), dst, "f");
    end
end
end
