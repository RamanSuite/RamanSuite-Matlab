function T = saved(root)
%SAVED  Every figure saved in a project, newest first.
%
%   T = raman.figures.saved(FIGURESFOLDER) lists the images under a
%   project's 05 Figures folder. Each figure the Figures stage saves has a
%   folder of its own:
%
%       05 Figures/<section>/<name>/<name>.png      the image (also .pdf ...)
%                                  /<name>_data.csv the numbers behind it
%                                  /<name>_about.txt what made it
%                                  /<name>_caption.txt  its caption
%
%   T has one row per figure: Name, Section ("01 Raw Data", "03 Fitting",
%   "04 Physics"), Image (the png, or the first jpg/tif), Caption, Folder,
%   Modified. The Figures stage lists these; the Report stage picks from them.
%
%   See also raman.app.FiguresStage, raman.app.ReportStage

T = table(string.empty(0,1), string.empty(0,1), string.empty(0,1), ...
    string.empty(0,1), string.empty(0,1), datetime.empty(0,1), ...
    VariableNames=["Name" "Section" "Image" "Caption" "Folder" "Modified"]);
if strlength(string(root)) == 0 || ~isfolder(root), return, end
L = [dir(fullfile(root, "**", "*.png")); dir(fullfile(root, "**", "*.jpg")); ...
     dir(fullfile(root, "**", "*.tif"))];
if isempty(L), return, end
seen = strings(0,1);
for k = 1:numel(L)
    [~, n, e] = fileparts(string(L(k).name));
    key = string(fullfile(L(k).folder, n));
    if any(seen == key), continue, end      % one row per figure, png first
    seen(end+1) = key; %#ok<AGROW>
    rel = extractAfter(string(L(k).folder), strlength(string(root)) + 1);
    parts = split(rel, filesep);
    sec = ""; if ~isempty(parts) && strlength(parts(1)) > 0, sec = parts(1); end
    cap = "";
    cf = fullfile(L(k).folder, n + "_caption.txt");
    if isfile(cf), cap = strtrim(string(fileread(cf))); end
    T(end+1, :) = {string(n), sec, string(fullfile(L(k).folder, n + e)), cap, ...
        string(L(k).folder), datetime(L(k).datenum, ConvertFrom="datenum")}; %#ok<AGROW>
end
T = sortrows(T, "Modified", "descend");
end
