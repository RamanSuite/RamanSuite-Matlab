function [files, log] = publish(doc, folder, opts)
%PUBLISH  Write a report: PDF, web page and/or LaTeX source.
%
%   [files, log] = raman.report.publish(DOC, FOLDER, Formats=["pdf" "tex"])
%
%   Formats
%     "pdf"       the report exactly as previewed, printed to PDF by the web
%                 browser already on the computer (Edge, Chrome or Chromium)
%     "html"      report.html, with its figures, styles and KaTeX beside it
%     "tex"       report.tex and its figures, for a journal or Overleaf
%     "latexpdf"  report.tex compiled by pdflatex, if LaTeX is installed
%
%   "latexpdf" writes <Name>_latex.pdf, so it never replaces the browser PDF.
%   The LaTeX source is DOC.Tex when you edited it by hand, otherwise it is
%   made from the blocks. LOG says what went wrong, if anything did.
%
%   See also raman.report.Document, raman.report.assets

arguments
    doc (1,1) raman.report.Document
    folder (1,1) string
    opts.Formats (1,:) string = ["pdf" "html"]
    opts.Name (1,1) string = "report"
end
files = strings(1,0); log = strings(1,0);
raman.report.assets(folder);
html = fullfile(folder, opts.Name + ".html");
writeText(html, doc.toHTML());
if any(opts.Formats == "html"), files(end+1) = html; end

if any(opts.Formats == "pdf")
    pdf = fullfile(folder, opts.Name + ".pdf");
    [ok, msg] = browserPDF(html, pdf);
    if ok, files(end+1) = pdf; else, log(end+1) = msg; end
end

if any(ismember(opts.Formats, ["tex" "latexpdf"]))
    tex = fullfile(folder, opts.Name + ".tex");
    src = doc.Tex;
    if strlength(strtrim(src)) == 0, src = doc.toLaTeX(); end
    writeText(tex, src);
    files(end+1) = tex;
    % BibTeX references: references.bib beside the .tex, as it expects.
    bib = doc.bibtex();
    if strlength(bib) > 0
        writeText(fullfile(folder, "references.bib"), bib);
        files(end+1) = fullfile(folder, "references.bib");
    end
    if any(opts.Formats == "latexpdf")
        [ok, msg, pdf] = latexPDF(tex);
        if ok, files(end+1) = pdf; else, log(end+1) = msg; end
    end
end
if ~any(opts.Formats == "html") && ~any(opts.Formats == "pdf")
    % The page was only a means to the PDF; leave the folder tidy.
    try delete(html); catch, end
end
end

% =========================================================================
function writeText(file, s)
fid = fopen(file, "w", "n", "UTF-8");
if fid < 0, error("raman:report:cannotWrite", "Cannot write %s.", file); end
fprintf(fid, "%s", s);
fclose(fid);
end

function [ok, msg] = browserPDF(html, pdf)
%BROWSERPDF  Print the page to PDF with a headless browser.
ok = false; msg = "";
exe = raman.report.publish_browser();
if strlength(exe) == 0
    msg = "No Edge, Chrome or Chromium was found to print the PDF. " + ...
        "Open report.html and print it to PDF, or publish via LaTeX.";
    return
end
if isfile(pdf), try delete(pdf); catch, end, end
url = "file:///" + replace(string(html), "\", "/");
% A profile of its own: with the browser already open, a headless call on
% the person's profile is handed to the running browser and returns at
% once with nothing printed.
prof = fullfile(tempdir, "ramansuite_pdf_profile");
cmd = """" + exe + """ --headless=new --disable-gpu --no-pdf-header-footer " + ...
    "--user-data-dir=""" + prof + """ --no-first-run " + ...
    "--run-all-compositor-stages-before-draw --virtual-time-budget=8000 " + ...
    "--print-to-pdf=""" + pdf + """ """ + url + """";
[st, out] = system(cmd);
% The browser's launcher can return before the page is printed: wait for
% the file, and for it to stop growing (at most 20 s).
t0 = tic; last = -1;
while toc(t0) < 20
    if isfile(pdf)
        d = dir(pdf);
        if d.bytes > 0 && d.bytes == last, break, end
        last = d.bytes;
    end
    pause(0.3);
end
ok = isfile(pdf);
if ~ok, msg = "The browser could not print the PDF (" + st + "): " + strtrim(string(out)); end
end

function [ok, msg, pdf] = latexPDF(tex)
%LATEXPDF  pdflatex, twice (for the numbering), in the folder of the .tex.
[folder, base] = fileparts(tex);
job = base + "_latex";
pdf = fullfile(folder, job + ".pdf");
exe = raman.report.publish_latex();
ok = false; msg = "";
if strlength(exe) == 0
    msg = "pdflatex was not found. Install MiKTeX, TeX Live or MacTeX, or upload " + ...
        "report.tex and its figures to Overleaf.";
    return
end
here = pwd; back = onCleanup(@() cd(here));
cd(folder);
% With a references.bib: LaTeX, then BibTeX, then LaTeX twice more.
passes = 2;
if isfile(fullfile(folder, "references.bib")) && contains(string(fileread(tex)), "\bibliography{")
    [~, ~] = system("""" + exe + """ -interaction=nonstopmode -jobname=""" + job + """ """ + base + ".tex""");
    bt = replace(exe, "pdflatex", "bibtex");
    if isfile(bt) || ~contains(exe, filesep), [~, ~] = system("""" + bt + """ """ + job + """"); end
end
for pass = 1:passes
    [st, out] = system("""" + exe + """ -interaction=nonstopmode -halt-on-error " + ...
        "-jobname=""" + job + """ """ + base + ".tex""");
    if st ~= 0
        lines = split(string(out), newline);
        err = lines(startsWith(lines, "!") | contains(lines, "Error"));
        if isempty(err), err = lines(max(1, end-6):end); end
        msg = "pdflatex stopped: " + strjoin(strtrim(err(1:min(4, end))), " | ");
        return
    end
end
ok = isfile(pdf);
% Keep the log only when something went wrong.
for e = [".aux" ".log" ".out" ".bbl" ".blg"]
    if isfile(fullfile(folder, job + e)), delete(fullfile(folder, job + e)); end
end
end
