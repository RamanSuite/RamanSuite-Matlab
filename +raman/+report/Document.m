classdef Document
%DOCUMENT  A report as a list of blocks, written as a web page or as LaTeX.
%
%   A report is a title block (title, authors, affiliation, date, abstract,
%   keywords) and a list of blocks, in order:
%
%     heading     a section (Level 1) or subsection (Level 2), numbered
%     text        paragraphs; maths in $...$ or $$...$$, **bold**, *italic*,
%                 and LaTeX commands such as \textbf{}, \emph{}, \cite{}
%     equation    one displayed, numbered equation, in LaTeX
%     figure      an image with a numbered caption; Width (0..1) and Span
%                 (across both columns)
%     table       a cell array, first row the header, with a numbered caption
%     references  one reference per line, numbered
%     pagebreak   start a new page
%
%   The same document is drawn three ways: HTML for the preview and the PDF
%   (TOHTML), LaTeX for a journal or Overleaf (TOLATEX), and JSON to keep it
%   (SAVE / LOAD). The look of each style is in resources/report/*.css.
%
%   Example
%       d = raman.report.Document(Title="Phonons in TbFeO$_3$");
%       d = d.add("heading", Text="Results");
%       d = d.add("text", Text="The $A_g$ mode softens by 2 cm$^{-1}$.");
%       d = d.add("equation", Text="\omega(T) = \omega_0 - A[1 + 2n_B(\omega_0/2)]");
%       html = d.toHTML();  tex = d.toLaTeX();
%
%   See also raman.report.draft, raman.report.publish, raman.app.ReportStage

    properties
        Title     (1,1) string = "Raman analysis"
        % Placeholders, to be written over: no one's real name by default.
        Authors   (1,1) string = "Lorem Ipsum, Dolor Sit"
        Affiliation (1,1) string = "Lorem ipsum laboratory, Dolor sit amet university"
        Date      (1,1) string = ""
        Abstract  (1,1) string = ""
        Keywords  (1,1) string = ""
        Style     (1,1) string = "article"     % article | magazine | thesis
        Columns   (1,1) double = 2
        Paper     (1,1) string = "A4"          % A4 | Letter
        Blocks    struct = raman.report.Document.emptyBlocks()
        % LaTeX source edited by hand. Empty while the source is still made
        % from the blocks; once you edit it, publishing via LaTeX uses yours.
        Tex       (1,1) string = ""
    end

    properties (Constant)
        TYPES = ["heading" "text" "equation" "figure" "table" "references" "pagebreak"]
        STYLES = ["article" "magazine" "thesis"]
        STYLE_NAMES = ["Scientific article" "Magazine feature" "Thesis chapter"]
    end

    methods
        function obj = Document(opts)
            arguments
                opts.Title (1,1) string = "Raman analysis"
                opts.Style (1,1) string = "article"
            end
            obj.Title = opts.Title; obj.Style = opts.Style;
            obj.Date = string(datetime("today", Format="d MMMM yyyy"));
        end

        % =================================================================
        %  Editing
        % =================================================================
        function [obj, k] = add(obj, type, opts)
            %ADD  A new block, after block AT (default: at the end).
            arguments
                obj
                type (1,1) string {mustBeMember(type, ["heading" "text" "equation" ...
                    "figure" "table" "references" "pagebreak"])}
                opts.At (1,1) double = Inf
                opts.Text (1,1) string = ""
                opts.Caption (1,1) string = ""
                opts.File (1,1) string = ""
                opts.Width (1,1) double = 1
                opts.Span (1,1) logical = false
                opts.Table cell = {}
                opts.Level (1,1) double = 1
                opts.Source (1,1) string = ""   % where a figure was copied from
            end
            b = raman.report.Document.emptyBlocks();
            b(1).Id = raman.report.Document.newId();
            b.Type = type; b.Text = opts.Text; b.Caption = opts.Caption;
            b.File = opts.File; b.Width = opts.Width; b.Span = opts.Span;
            b.Table = opts.Table; b.Level = opts.Level; b.Source = opts.Source;
            if isempty(b.Table) && type == "table"
                b.Table = {'Quantity', 'Value'; '', ''};
            end
            k = min(opts.At, numel(obj.Blocks)) + 1;
            obj.Blocks = [obj.Blocks(1:k-1), b, obj.Blocks(k:end)];
        end

        function obj = remove(obj, k)
            obj.Blocks(k) = [];
        end

        function [obj, k] = move(obj, k, d)
            j = k + d;
            if j < 1 || j > numel(obj.Blocks), return, end
            obj.Blocks([k j]) = obj.Blocks([j k]);
            k = j;
        end

        function [obj, k] = duplicate(obj, k)
            b = obj.Blocks(k);
            b.Id = raman.report.Document.newId();
            obj.Blocks = [obj.Blocks(1:k), b, obj.Blocks(k+1:end)];
            k = k + 1;
        end

        function k = find(obj, id)
            k = find(string({obj.Blocks.Id}) == string(id), 1);
        end

        function L = outline(obj)
            %OUTLINE  One line per block, as the editor's list shows it.
            n = numbers(obj);
            L = strings(1, numel(obj.Blocks));
            for k = 1:numel(obj.Blocks)
                b = obj.Blocks(k);
                switch b.Type
                    case "heading"
                        if b.Level == 1, L(k) = n.sec(k) + "  " + b.Text;
                        else, L(k) = "     " + n.sec(k) + "  " + b.Text;
                        end
                    case "text",       L(k) = "       ¶  " + clip(b.Text, 60);
                    case "equation",   L(k) = "       Eq. (" + n.eq(k) + ")  " + clip(b.Text, 40);
                    case "figure",     L(k) = "       Figure " + n.fig(k) + "  " + clip(b.Caption, 46);
                    case "table",      L(k) = "       Table " + n.tab(k) + "  " + clip(b.Caption, 48);
                    case "references", L(k) = "References (" + numel(refLines(b.Text)) + ")";
                    case "pagebreak",  L(k) = "  ----  new page  ----";
                end
            end
        end

        % =================================================================
        %  As a web page
        % =================================================================
        function s = toHTML(obj, opts)
            %TOHTML  The report as HTML. Page=true (default) gives a whole
            %   page; false only what goes inside <body>. Selected marks one
            %   block for the editor's preview.
            arguments
                obj
                opts.Page (1,1) logical = true
                opts.Selected (1,1) string = ""
            end
            n = numbers(obj);
            cites = obj.citations();
            cols = "one"; if obj.Columns >= 2 && obj.Style ~= "thesis", cols = "two"; end
            h = strings(0,1);
            h(end+1) = "<div class=""sheet " + cols + " " + lower(obj.Paper) + """>";
            h(end+1) = "<header class=""front"" data-block=""front"">";
            h(end+1) = "<h1 class=""title"">" + inlineHTML(obj.Title) + "</h1>";
            if strlength(obj.Authors) > 0
                h(end+1) = "<p class=""authors"">" + inlineHTML(obj.Authors) + "</p>";
            end
            if strlength(obj.Affiliation) > 0
                h(end+1) = "<p class=""affil"">" + inlineHTML(obj.Affiliation) + "</p>";
            end
            if strlength(obj.Date) > 0
                h(end+1) = "<p class=""date"">" + inlineHTML(obj.Date) + "</p>";
            end
            if strlength(strtrim(obj.Abstract)) > 0
                h(end+1) = "<div class=""abstract""><span class=""label"">Abstract.</span> " + ...
                    paras(obj.Abstract, true) + "</div>";
            end
            if strlength(obj.Keywords) > 0
                h(end+1) = "<p class=""keywords""><b>Keywords:</b> " + ...
                    inlineHTML(obj.Keywords) + "</p>";
            end
            h(end+1) = "</header>";
            h(end+1) = "<div class=""body"">";
            for k = 1:numel(obj.Blocks)
                b = obj.Blocks(k);
                a = " data-block=""" + b.Id + """";
                if b.Id == opts.Selected, a = a + " class=""sel"""; end
                switch b.Type
                    case "heading"
                        t = "h2"; if b.Level > 1, t = "h3"; end
                        h(end+1) = "<" + t + a + "><span class=""no"">" + n.sec(k) + ...
                            "</span>" + inlineHTML(b.Text) + "</" + t + ">"; %#ok<AGROW>
                    case "text"
                        h(end+1) = "<div" + a + ">" + paras(b.Text, false) + "</div>"; %#ok<AGROW>
                    case "equation"
                        h(end+1) = "<div" + addClass(a, "eq") + "><div class=""math"">$$" + ...
                            esc(stripMath(b.Text)) + "$$</div><div class=""no"">(" + n.eq(k) + ...
                            ")</div></div>"; %#ok<AGROW>
                    case "figure"
                        c = "figure"; if b.Span, c = "figure span"; end
                        img = "<div class=""todo"">[choose an image for this figure]</div>";
                        if strlength(b.File) > 0
                            img = "<img src=""" + esc(replace(b.File, "\", "/")) + ...
                                """ style=""width:" + round(100 * min(max(b.Width, 0.2), 1)) + "%"">";
                        end
                        h(end+1) = "<figure" + addClass(a, c) + ">" + img + ...
                            "<figcaption><span class=""lab"">Figure " + n.fig(k) + ".</span> " + ...
                            inlineHTML(b.Caption) + "</figcaption></figure>"; %#ok<AGROW>
                    case "table"
                        c = "tablewrap"; if b.Span, c = "tablewrap span"; end
                        h(end+1) = "<div" + addClass(a, c) + "><div class=""tcap"">" + ...
                            "<span class=""lab"">Table " + n.tab(k) + ".</span> " + ...
                            inlineHTML(b.Caption) + "</div>" + tableHTML(b.Table) + "</div>"; %#ok<AGROW>
                    case "references"
                        % Numbered in the order first cited, then the rest.
                        items = strings(1, 0);
                        for e = cites.entries
                            items(end+1) = "<li>" + inlineHTML(e.text) + "</li>"; %#ok<AGROW>
                        end
                        h(end+1) = "<div" + a + "><h2><span class=""no""></span>References</h2>" + ...
                            "<ol class=""refs"">" + strjoin(items, "") + "</ol></div>"; %#ok<AGROW>
                    case "pagebreak"
                        h(end+1) = "<div class=""pagebreak""></div><div" + ...
                            addClass(a, "pagebreak-mark") + ">new page</div>"; %#ok<AGROW>
                end
            end
            h(end+1) = "</div></div>";
            s = strjoin(h, newline);
            s = numberCites(s, cites.keys);
            if ~opts.Page, return, end
            s = raman.report.Document.pageHead(obj.Style, obj.Paper) + s + ...
                raman.report.Document.pageTail();
        end

        % =================================================================
        %  As LaTeX
        % =================================================================
        function c = citations(obj)
            %CITATIONS  The references and their numbers: KEYS in the order
            %   they are first cited in the text (\cite{key}, \cite{a,b}),
            %   then any never cited; ENTRIES in that order, each with its
            %   key and the line printed for it.
            E = struct('key', {}, 'text', {});
            for b = reshape(obj.Blocks, 1, [])
                if b.Type == "references", E = [E, refEntries(b.Text)]; end %#ok<AGROW>
            end
            cited = strings(1, 0);
            for b = reshape(obj.Blocks, 1, [])
                src = b.Text + " " + b.Caption;
                for m = regexp(src, "\\cite\{([^{}]*)\}", "tokens")
                    for k = strtrim(split(string(m{1}{1}), ","))'
                        if strlength(k) > 0 && ~any(cited == k), cited(end+1) = k; end %#ok<AGROW>
                    end
                end
            end
            keys = string({E.key});
            order = [cited(ismember(cited, keys)), keys(~ismember(keys, cited))];
            entries = E([]);
            for k = order
                entries(end+1) = E(find(keys == k, 1)); %#ok<AGROW>
            end
            c = struct('keys', order, 'entries', entries);
        end

        function s = bibtex(obj)
            %BIBTEX  The report's BibTeX, for references.bib: the entries
            %   written in its references blocks, and its plain one-line
            %   references as @misc{ref1, ...}. "" when there is none.
            raw = strings(1, 0); plain = strings(1, 0);
            for b = reshape(obj.Blocks, 1, [])
                if b.Type ~= "references", continue, end
                [ents, lines] = splitBib(b.Text);
                raw = [raw, ents]; plain = [plain, lines]; %#ok<AGROW>
            end
            s = "";
            if isempty(raw), return, end
            for i = 1:numel(plain)
                raw(end+1) = "@misc{ref" + i + "," + newline + "  note = {" + plain(i) + "}" + ...
                    newline + "}"; %#ok<AGROW>
            end
            s = strjoin(raw, string(newline) + newline) + newline;   % (char + char would add codes)
        end

        function s = toLaTeX(obj)
            %TOLATEX  The report as a LaTeX article, ready for pdflatex or
            %   Overleaf. Figures are referred to by their file names, which
            %   sit beside the .tex file.
            two = obj.Columns >= 2 && obj.Style ~= "thesis";
            o = "10pt,a4paper"; if obj.Paper == "Letter", o = "10pt,letterpaper"; end
            if obj.Style == "thesis", o = replace(o, "10pt", "11pt"); end
            if two, o = o + ",twocolumn"; end
            t = strings(0,1);
            t(end+1) = "\documentclass[" + o + "]{article}";
            t(end+1) = "\usepackage[utf8]{inputenc}";
            t(end+1) = "\usepackage[T1]{fontenc}";
            t(end+1) = "\usepackage{amsmath,amssymb,graphicx,booktabs,xcolor}";
            t(end+1) = "\usepackage[margin=17mm]{geometry}";
            t(end+1) = "\usepackage[font=small,labelfont=bf]{caption}";
            t(end+1) = "\usepackage[hidelinks]{hyperref}";
            t(end+1) = "\setlength{\columnsep}{7mm}";
            if obj.Style == "magazine"
                t(end+1) = "\usepackage{helvet}";
                t(end+1) = "\definecolor{accent}{HTML}{1F5FBF}";
                t(end+1) = "\makeatletter";
                t(end+1) = "\renewcommand\section{\@startsection{section}{1}{\z@}" + ...
                    "{-3ex plus -1ex}{1.2ex}{\color{accent}\large\bfseries\sffamily}}";
                t(end+1) = "\renewcommand\subsection{\@startsection{subsection}{2}{\z@}" + ...
                    "{-2ex plus -1ex}{0.8ex}{\normalsize\bfseries\sffamily}}";
                t(end+1) = "\makeatother";
                t(end+1) = "\setcounter{secnumdepth}{0}";
            end
            t(end+1) = "";
            t(end+1) = "\begin{document}";
            front = strings(0,1);
            if obj.Style == "magazine"
                front(end+1) = "{\color{accent}\sffamily\bfseries\Huge " + texInline(obj.Title) + "\par}";
            else
                front(end+1) = "{\centering\LARGE\bfseries " + texInline(obj.Title) + "\par}";
            end
            front(end+1) = "\vspace{3mm}";
            if strlength(obj.Authors) > 0
                front(end+1) = "{\centering\large " + texInline(obj.Authors) + "\par}";
            end
            if strlength(obj.Affiliation) > 0
                front(end+1) = "{\centering\small " + texInline(obj.Affiliation) + "\par}";
            end
            if strlength(obj.Date) > 0
                front(end+1) = "{\centering\small " + texInline(obj.Date) + "\par}";
            end
            if strlength(strtrim(obj.Abstract)) > 0
                front(end+1) = "\vspace{4mm}";
                front(end+1) = "\noindent\begin{minipage}{\textwidth}\small\textbf{Abstract.} " + ...
                    texParas(obj.Abstract) + "\end{minipage}";
            end
            if strlength(obj.Keywords) > 0
                front(end+1) = "\par\vspace{2mm}\noindent{\small\textbf{Keywords:} " + ...
                    texInline(obj.Keywords) + "}";
            end
            front(end+1) = "\vspace{6mm}";
            if two
                t(end+1) = "\twocolumn[{";
                t = [t, front];
                t(end+1) = "}]";
            else
                t = [t, front];
            end
            t(end+1) = "";
            for k = 1:numel(obj.Blocks)
                b = obj.Blocks(k);
                star = ""; if two && b.Span, star = "*"; end
                switch b.Type
                    case "heading"
                        cmd = "\section"; if b.Level > 1, cmd = "\subsection"; end
                        t(end+1) = cmd + "{" + texInline(b.Text) + "}"; %#ok<AGROW>
                    case "text"
                        t(end+1) = texParas(b.Text); %#ok<AGROW>
                    case "equation"
                        t(end+1) = "\begin{equation}" + newline + ...
                            texMath(stripMath(b.Text)) + newline + "\end{equation}"; %#ok<AGROW>
                    case "figure"
                        if strlength(b.File) == 0, continue, end
                        t(end+1) = "\begin{figure" + star + "}[tbp]" + newline + "\centering" + ...
                            newline + "\includegraphics[width=" + sprintf("%.2f", ...
                            min(max(b.Width, 0.2), 1)) + "\linewidth]{" + ...
                            replace(b.File, "\", "/") + "}" + newline + ...
                            "\caption{" + texInline(b.Caption) + "}" + newline + ...
                            "\end{figure" + star + "}"; %#ok<AGROW>
                    case "table"
                        t(end+1) = "\begin{table" + star + "}[tbp]" + newline + "\centering" + ...
                            newline + "\caption{" + texInline(b.Caption) + "}" + newline + ...
                            tableTeX(b.Table) + "\end{table" + star + "}"; %#ok<AGROW>
                    case "references"
                        if strlength(obj.bibtex()) > 0
                            % BibTeX: references.bib beside the .tex (publish
                            % writes it), every entry listed, cited or not.
                            t(end+1) = "\nocite{*}"; %#ok<AGROW>
                            t(end+1) = "\bibliographystyle{unsrt}"; %#ok<AGROW>
                            t(end+1) = "\bibliography{references}"; %#ok<AGROW>
                        else
                            r = refLines(b.Text);
                            t(end+1) = "\begin{thebibliography}{99}"; %#ok<AGROW>
                            for i = 1:numel(r)
                                t(end+1) = "\bibitem{ref" + i + "} " + texInline(r(i)); %#ok<AGROW>
                            end
                            t(end+1) = "\end{thebibliography}"; %#ok<AGROW>
                        end
                    case "pagebreak"
                        t(end+1) = "\clearpage"; %#ok<AGROW>
                end
                t(end+1) = ""; %#ok<AGROW>
            end
            t(end+1) = "\end{document}";
            s = strjoin(t, newline);
        end

        % =================================================================
        %  Keeping it
        % =================================================================
        function save(obj, file)
            S = struct();
            for p = ["Title" "Authors" "Affiliation" "Date" "Abstract" "Keywords" ...
                     "Style" "Columns" "Paper" "Tex"]
                S.(p) = obj.(p);
            end
            B = obj.Blocks;
            for k = 1:numel(B), B(k).Table = string(B(k).Table); end
            S.Blocks = B;
            S.Version = 1;
            fid = fopen(file, "w", "n", "UTF-8");
            if fid < 0, error("raman:report:cannotWrite", "Cannot write %s.", file); end
            fprintf(fid, "%s", jsonencode(S, PrettyPrint=true));
            fclose(fid);
        end
    end

    methods (Static)
        function obj = load(file)
            S = jsondecode(fileread(file));
            obj = raman.report.Document();
            for p = ["Title" "Authors" "Affiliation" "Date" "Abstract" "Keywords" ...
                     "Style" "Paper" "Tex"]
                if isfield(S, p), obj.(p) = string(S.(p)); end
            end
            if isfield(S, "Columns"), obj.Columns = S.Columns; end
            B = raman.report.Document.emptyBlocks();
            if isfield(S, "Blocks") && ~isempty(S.Blocks)
                L = S.Blocks; if ~iscell(L), L = num2cell(L); end
                for k = 1:numel(L)
                    b = L{k};
                    e = struct('Id', "", 'Type', "text", 'Text', "", 'Caption', "", ...
                        'File', "", 'Width', 1, 'Span', false, 'Table', {{}}, ...
                        'Level', 1, 'Source', "");
                    for f = string(fieldnames(e))'
                        if ~isfield(b, f), continue, end
                        v = b.(f);
                        switch f
                            case "Table"
                                if isempty(v), v = {};
                                elseif iscell(v), v = cellfun(@(r) cellstr(string(r))', v, ...
                                        UniformOutput=false); v = vertcat(v{:});
                                else, v = cellstr(string(v));
                                end
                            case {"Width" "Level"}, v = double(v);
                            case "Span", v = logical(v);
                            otherwise, v = string(v); if isempty(v), v = ""; end
                        end
                        e.(f) = v;
                    end
                    B(end+1) = e; %#ok<AGROW>
                end
            end
            obj.Blocks = B;
        end

        function id = newId()
            id = "b" + string(lower(dec2hex(randi(2^31 - 1)))) + ...
                string(lower(dec2hex(randi(2^20))));
        end

        function B = emptyBlocks()
            B = struct('Id', {}, 'Type', {}, 'Text', {}, 'Caption', {}, 'File', {}, ...
                'Width', {}, 'Span', {}, 'Table', {}, 'Level', {}, 'Source', {});
        end

        function s = pageHead(style, paper)
            %PAGEHEAD  Everything above the report: styles, KaTeX, paper size.
            if nargin < 2, paper = "A4"; end
            s = "<!DOCTYPE html><html><head><meta charset=""utf-8"">" + newline + ...
                "<link rel=""stylesheet"" href=""katex/katex.min.css"">" + newline + ...
                "<link rel=""stylesheet"" href=""style/base.css"">" + newline + ...
                "<link id=""theme"" rel=""stylesheet"" href=""style/" + style + ".css"">" + newline + ...
                "<style id=""paper"">@page { size: " + paper + "; }</style>" + newline + ...
                "<script src=""katex/katex.min.js""></script>" + newline + ...
                "<script src=""katex/contrib/auto-render.min.js""></script>" + newline + ...
                "</head><body><div id=""root"">" + newline;
        end

        function s = pageTail()
            s = newline + "</div><script>" + raman.report.Document.mathScript() + ...
                "typeset(document.getElementById('root'));</script></body></html>";
        end

        function s = mathScript()
            %MATHSCRIPT  Typesets every $...$ and $$...$$ with KaTeX.
            s = "function typeset(el){ if (window.renderMathInElement) " + ...
                "renderMathInElement(el, {delimiters:[" + ...
                "{left:'$$',right:'$$',display:true},{left:'\\[',right:'\\]',display:true}," + ...
                "{left:'$',right:'$',display:false},{left:'\\(',right:'\\)',display:false}]," + ...
                "throwOnError:false, strict:'ignore'}); }" + newline;
        end
    end
end

% =========================================================================
%  Numbering
% =========================================================================
function n = numbers(obj)
nb = numel(obj.Blocks);
n.sec = strings(1, nb); n.fig = zeros(1, nb); n.tab = zeros(1, nb); n.eq = zeros(1, nb);
s1 = 0; s2 = 0; f = 0; t = 0; e = 0;
for k = 1:nb
    switch obj.Blocks(k).Type
        case "heading"
            if obj.Blocks(k).Level <= 1, s1 = s1 + 1; s2 = 0; n.sec(k) = string(s1);
            else, s2 = s2 + 1; n.sec(k) = s1 + "." + s2;
            end
        case "figure", f = f + 1; n.fig(k) = f;
        case "table",  t = t + 1; n.tab(k) = t;
        case "equation", e = e + 1; n.eq(k) = e;
    end
end
end

% =========================================================================
%  Text to HTML
% =========================================================================
function s = paras(txt, inline)
%PARAS  Paragraphs separated by blank lines.
p = strtrim(split(string(txt), regexpPattern("\r?\n\s*\r?\n")));
p = p(strlength(p) > 0);
if isempty(p), s = ""; return, end
if inline, s = strjoin(arrayfun(@inlineHTML, p), " "); return, end
s = strjoin("<p>" + arrayfun(@inlineHTML, p) + "</p>", "");
end

function s = inlineHTML(txt)
%INLINEHTML  One run of text: maths kept for KaTeX, markup made HTML.
[parts, isMath] = splitMath(string(txt));
for i = 1:numel(parts)
    if isMath(i), parts(i) = esc(parts(i)); continue, end
    t = esc(parts(i));
    t = regexprep(t, "\[\[(TODO|todo)?:?\s*([^\]]*?)\]\]", "<span class=""todo"">[$2]</span>");
    t = regexprep(t, "\*\*(.+?)\*\*", "<b>$1</b>");
    t = regexprep(t, "(?<![\w*])\*(?!\s)(.+?)(?<!\s)\*(?![\w*])", "<i>$1</i>");
    t = regexprep(t, "\\textbf\{([^{}]*)\}", "<b>$1</b>");
    t = regexprep(t, "\\(?:emph|textit)\{([^{}]*)\}", "<i>$1</i>");
    t = regexprep(t, "\\textsc\{([^{}]*)\}", "<span style=""font-variant:small-caps"">$1</span>");
    t = regexprep(t, "\\texttt\{([^{}]*)\}", "<code>$1</code>");
    t = regexprep(t, "\\cite\{([^{}]*)\}", "<span class=""cite"" data-k=""$1"">[$1]</span>");
    t = regexprep(t, "\\ref\{([^{}]*)\}", "[$1]");
    t = regexprep(t, "\\(textsuperscript)\{([^{}]*)\}", "<sup>$2</sup>");
    t = replace(t, ["\%" "\&amp;" "\#" "\_" "---" "--" "``" "''" "~" "\\"], ...
        ["%" "&amp;" "#" "_" "&mdash;" "&ndash;" "&ldquo;" "&rdquo;" "&nbsp;" "<br>"]);
    t = replace(t, newline, " ");
    parts(i) = t;
end
s = strjoin(parts, "");
end

function [parts, isMath] = splitMath(t)
%SPLITMATH  Text and maths, alternating: $$..$$, \[..\], $..$, \(..\).
pat = "(\$\$.+?\$\$|\\\[.+?\\\]|(?<!\\)\$[^$]+?(?<!\\)\$|\\\(.+?\\\))";
[m, s] = regexp(t, pat, "match", "split");
parts = strings(1, 0); isMath = false(1, 0);
for i = 1:numel(s)
    parts(end+1) = s(i); isMath(end+1) = false; %#ok<AGROW>
    if i <= numel(m), parts(end+1) = m(i); isMath(end+1) = true; end %#ok<AGROW>
end
end

function s = esc(s)
s = replace(string(s), ["&" "<" ">" """"], ["&amp;" "&lt;" "&gt;" "&quot;"]);
end

function a = addClass(a, c)
if contains(a, "class=""sel""")
    a = replace(a, "class=""sel""", "class=""" + c + " sel""");
else
    a = a + " class=""" + c + """";
end
end

function s = tableHTML(C)
if isempty(C), s = ""; return, end
C = string(C);
s = "<table class=""data""><thead><tr>" + ...
    strjoin("<th>" + arrayfun(@inlineHTML, C(1,:)) + "</th>", "") + "</tr></thead><tbody>";
for r = 2:size(C, 1)
    s = s + "<tr>" + strjoin("<td>" + arrayfun(@inlineHTML, C(r,:)) + "</td>", "") + "</tr>";
end
s = s + "</tbody></table>";
end

function E = refEntries(t)
% The references written in a block: BibTeX entries (each by its key, the
% line printed from its fields) and plain one-line references (keys ref1,
% ref2, ...).
E = struct('key', {}, 'text', {});
[ents, lines] = splitBib(t);
for e = ents
    f = bibFields(e);
    if ~isfield(f, "key_"), continue, end
    E(end+1) = struct('key', f.key_, 'text', bibLine(f)); %#ok<AGROW>
end
for i = 1:numel(lines)
    E(end+1) = struct('key', "ref" + i, 'text', lines(i)); %#ok<AGROW>
end
end

function [ents, lines] = splitBib(t)
% BibTeX entries (@type{...}, braces balanced) and the plain lines left over.
t = string(t); ents = strings(1, 0); rest = t;
starts = regexp(t, "@\w+\s*\{", "start");
c = char(t); cut = false(size(c));
for s0 = starts
    depth = 0; e0 = 0;
    for j = s0:numel(c)
        if c(j) == '{', depth = depth + 1;
        elseif c(j) == '}'
            depth = depth - 1;
            if depth == 0, e0 = j; break, end
        end
    end
    if e0 == 0, continue, end
    ents(end+1) = string(c(s0:e0)); %#ok<AGROW>
    cut(s0:e0) = true;
end
if any(cut), rest = string(c(~cut)); end
lines = refLines(rest);
if isempty(ents), return, end
lines = lines(~startsWith(lines, "%"));
end

function f = bibFields(e)
% One BibTeX entry's key and fields (lower-case names), braces removed.
f = struct();
k = regexp(e, "^@\w+\s*\{\s*([^,\s]+)\s*,", "tokens", "once");
if isempty(k), return, end
f.key_ = string(k{1});
for m = regexp(e, "(\w+)\s*=\s*(\{(?:[^{}]|\{[^{}]*\})*\}|""[^""]*""|\d+)", "tokens")
    name = lower(string(m{1}{1}));
    v = strtrim(string(m{1}{2}));
    v = regexprep(v, "^[\{""]|[\}""]$", "");
    v = regexprep(v, "[\{\}]", "");
    f.(matlab.lang.makeValidName(name)) = strtrim(regexprep(v, "\s+", " "));
end
end

function s = bibLine(f)
% A reference as printed: Authors, Title, Journal Volume, Pages (Year).
g = @(n) iff(isfield(f, n), @() f.(n), "");
au = g("author");
if strlength(au) > 0
    a = strtrim(split(au, " and "));
    for i = 1:numel(a)
        if contains(a(i), ",")                      % "Last, First" -> "First Last"
            p = strtrim(split(a(i), ","));
            a(i) = strtrim(p(2) + " " + p(1));
        end
    end
    if numel(a) > 3, au = a(1) + " et al."; else, au = strjoin(a, ", "); end
end
src = g("journal"); if strlength(src) == 0, src = g("booktitle"); end
if strlength(src) == 0, src = g("publisher"); end
bits = [au, g("title"), strtrim(src + " " + g("volume")), g("pages")];
bits = bits(strlength(bits) > 0);
s = strjoin(bits, ", ");
yr = g("year"); if strlength(yr) > 0, s = s + " (" + yr + ")"; end
if strlength(g("note")) > 0 && strlength(s) == 0, s = g("note"); end
s = s + ".";
end

function v = iff(c, a, b)
if c, v = a(); else, v = b; end
end

function s = numberCites(s, keys)
% The preview's citations as numbers: [1], [1, 3], in the order cited.
[tok, mat] = regexp(s, "<span class=""cite"" data-k=""([^""]*)"">[^<]*</span>", "tokens", "match");
for i = 1:numel(mat)
    ks = strtrim(split(string(tok{i}{1}), ","));
    num = strings(1, numel(ks));
    for j = 1:numel(ks)
        k = find(keys == ks(j), 1);
        if isempty(k), num(j) = "?"; else, num(j) = string(k); end
    end
    s = replace(s, mat{i}, "<span class=""cite"">[" + strjoin(num, ", ") + "]</span>");
end
end

function r = refLines(t)
r = strtrim(split(string(t), newline));
r = r(strlength(r) > 0)';
r = regexprep(r, "^\[?\d+[\].]\s*", "");
end

function s = stripMath(t)
s = strtrim(string(t));
s = regexprep(s, "^\$\$(.*)\$\$$", "$1");
s = regexprep(s, "^\\\[(.*)\\\]$", "$1");
s = regexprep(s, "^\$(.*)\$$", "$1");
s = strtrim(s);
end

function s = clip(t, n)
t = regexprep(string(t), "\s+", " ");
if strlength(t) > n, s = extractBefore(t, n) + "..."; else, s = t; end
end

% =========================================================================
%  Text to LaTeX
% =========================================================================
function s = texParas(txt)
p = strtrim(split(string(txt), regexpPattern("\r?\n\s*\r?\n")));
p = p(strlength(p) > 0);
s = strjoin(arrayfun(@texInline, p), string(newline) + newline);
end

function s = texInline(txt)
%TEXINLINE  Text for LaTeX: your LaTeX commands kept, bare specials escaped,
%   markdown bold/italic and the usual Unicode turned into LaTeX.
[parts, isMath] = splitMath(string(txt));
for i = 1:numel(parts)
    if isMath(i), parts(i) = texMath(parts(i)); continue, end
    t = parts(i);
    t = regexprep(t, "\[\[(TODO|todo)?:?\s*([^\]]*?)\]\]", "\\textit{[$2]}");
    t = regexprep(t, "\*\*(.+?)\*\*", "\\textbf{$1}");
    t = regexprep(t, "(?<![\w*])\*(?!\s)(.+?)(?<!\s)\*(?![\w*])", "\\emph{$1}");
    t = regexprep(t, "(?<!\\)([%&#_])", "\\$1");
    t = regexprep(t, "(?<!\\)\^", "\\^{}");
    [a, b] = unicodeMap();
    t = replace(t, a, b(:,1)');
    parts(i) = t;
end
s = strjoin(parts, "");
end

function s = texMath(t)
[a, b] = unicodeMap();
s = replace(string(t), a, b(:,2)');
end

function [a, b] = unicodeMap()
%UNICODEMAP  Characters pdflatex cannot read, as text and as maths.
m = { ...
    "⁻¹", "$^{-1}$", "^{-1}";      "⁻²", "$^{-2}$", "^{-2}";   "²", "$^{2}$", "^{2}";
    "³", "$^{3}$", "^{3}";         "÷", "$\div$", "\div ";      "×", "$\times$", "\times ";
    "±", "$\pm$", "\pm ";          "°", "$^\circ$", "^\circ ";  "χ", "$\chi$", "\chi ";
    "μ", "$\mu$", "\mu ";          "Δ", "$\Delta$", "\Delta ";  "ω", "$\omega$", "\omega ";
    "Γ", "$\Gamma$", "\Gamma ";    "α", "$\alpha$", "\alpha ";  "β", "$\beta$", "\beta ";
    "γ", "$\gamma$", "\gamma ";    "λ", "$\lambda$", "\lambda "; "σ", "$\sigma$", "\sigma ";
    "τ", "$\tau$", "\tau ";        "θ", "$\theta$", "\theta ";  "ν", "$\nu$", "\nu ";
    "Å", "\AA{}", "\text{\AA}";    "≈", "$\approx$", "\approx "; "≤", "$\leq$", "\leq ";
    "≥", "$\geq$", "\geq ";        "→", "$\to$", "\to ";        "·", "$\cdot$", "\cdot ";
    "–", "--", "-";                "—", "---", "-";             "’", "'", "'";
    "“", "``", "";                 "”", "''", "";               char(160), "~", "~"};
a = string(m(:,1))'; b = string(m(:, 2:3));
end

function s = tableTeX(C)
if isempty(C), s = ""; return, end
C = string(C);
nc = size(C, 2);
s = "\begin{tabular}{" + strjoin(repmat("c", 1, nc), "") + "}" + newline + "\toprule" + newline;
s = s + strjoin(arrayfun(@texInline, C(1,:)), " & ") + " \\" + newline + "\midrule" + newline;
for r = 2:size(C, 1)
    s = s + strjoin(arrayfun(@texInline, C(r,:)), " & ") + " \\" + newline;
end
s = s + "\bottomrule" + newline + "\end{tabular}" + newline;
end
