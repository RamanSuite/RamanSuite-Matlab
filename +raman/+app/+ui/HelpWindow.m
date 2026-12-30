classdef HelpWindow < handle
%HELPWINDOW  The help, as a classic help viewer.
%
%       raman.app.ui.HelpWindow(app)            % opens on Welcome
%       raman.app.ui.HelpWindow(app, "fit")     % opens on a page
%
%   Toolbar (Hide, Back, Forward, Home, Print), and on the left Contents,
%   Index and Search; the page on the right. The pages are ordinary HTML
%   files in help/pages, and help/contents.json lists them:
%   their order in the tree, the books they sit in, and the words that
%   find them in the Index. Writing or correcting the help never means
%   touching this file.
%
%   See also raman.app.Commands

    properties
        App
        Fig
        Pages struct = struct('id', {}, 'title', {}, 'file', {}, 'keywords', {})
        C = struct()
        History (1,:) string = string.empty(1,0)
        At (1,1) double = 0
        Css (1,1) string = ""
        Text (1,:) string = string.empty(1,0)   % page words, for Search
        Spec                    % contents.json, as read
    end

    properties (Constant)
        HOME = "welcome"
    end

    methods
        function obj = HelpWindow(app, page)
            arguments
                app
                page (1,1) string = "welcome"
            end
            obj.App = app;
            obj.load();
            obj.build();
            obj.go(page);
        end

        function d = folder(~)
            d = fullfile(string(raman.app.Prefs.root()), "help");
        end

        function load(obj)
            %LOAD  The contents file: the tree, and every page in it.
            spec = jsondecode(fileread(fullfile(obj.folder(), "contents.json")));
            obj.Spec = spec;
            obj.Css = string(fileread(fullfile(obj.folder(), "style.css")));
            obj.Pages = obj.Pages([]);
            obj.collect(spec);
        end

        function collect(obj, items)
            if isstruct(items), items = num2cell(items); end
            for k = 1:numel(items)
                it = items{k};
                if isfield(it, "page") && ~isempty(it.page)
                    kw = string.empty(1,0);
                    if isfield(it, "keywords"), kw = string(it.keywords(:))'; end
                    obj.Pages(end+1) = struct('id', erase(string(it.page), ".html"), ...
                        'title', string(it.title), 'file', string(it.page), 'keywords', kw);
                end
                if isfield(it, "children"), obj.collect(it.children); end
            end
        end

        function build(obj)
            f = raman.app.ui.window(Name="RamanSuite Help", Position=RamanApp.fitToScreen([1040 700]));
            raman.app.ui.Theme.claim(f);
            if ~isempty(obj.App), obj.App.own(f); end
            movegui(f, "center");
            obj.Fig = f;
            g = uigridlayout(f, [2 1], RowHeight={46, '1x'}, Padding=[0 0 0 0], RowSpacing=0);

            % ---- toolbar ------------------------------------------------
            tb = uigridlayout(g, [1 7], Padding=[8 6 8 6], ColumnSpacing=4, ...
                BackgroundColor=[0.95 0.96 0.98]);
            tb.ColumnWidth = {70, 70, 80, 70, 70, '1x', 160};
            mk = @(txt, tip, fcn) uibutton(tb, Text=txt, Tooltip=tip, ...
                ButtonPushedFcn=@(~,~) fcn());
            obj.C.hide = mk("◧  Hide", "Hide or show the contents", @() obj.toggle());
            obj.C.back = mk("◀  Back", "The page before", @() obj.step(-1));
            obj.C.fwd  = mk("Forward  ▶", "The page after", @() obj.step(1));
            mk("⌂  Home", "Welcome page", @() obj.go(obj.HOME));
            mk("⎙  Print", "Open this page in your browser, to print or save as PDF", ...
                @() obj.print());
            uilabel(tb, Text="");
            obj.C.pdf = mk("User guide (PDF)", "The full guide as a PDF", ...
                @() obj.openPdf());

            % ---- left: contents, index, search; right: the page --------
            body = uigridlayout(g, [1 2], Padding=[6 6 6 6], ColumnSpacing=6);
            body.ColumnWidth = {260, '1x'};
            obj.C.body = body;
            tg = uitabgroup(body);
            % Contents
            t1 = uitab(tg, Title="Contents");
            g1 = uigridlayout(t1, [1 1], Padding=[2 2 2 2]);
            obj.C.tree = uitree(g1, SelectionChangedFcn=@(~,ev) obj.onTree(ev));
            spec = obj.Spec;          % read once, in load
            obj.addNodes(obj.C.tree, spec);
            % Index
            t2 = uitab(tg, Title="Index");
            g2 = uigridlayout(t2, [2 1], RowHeight={26, '1x'}, Padding=[4 4 4 4]);
            obj.C.idxFind = uieditfield(g2, Placeholder="Type a word", ...
                ValueChangingFcn=@(~,ev) obj.fillIndex(ev.Value));
            obj.C.idx = uilistbox(g2, ValueChangedFcn=@(~,ev) obj.go(ev.Value));
            obj.fillIndex("");
            % Search
            t3 = uitab(tg, Title="Search");
            g3 = uigridlayout(t3, [3 1], RowHeight={26, 28, '1x'}, Padding=[4 4 4 4]);
            obj.C.q = uieditfield(g3, Placeholder="Words to find", ...
                ValueChangedFcn=@(~,~) obj.search());
            uibutton(g3, Text="List topics", ButtonPushedFcn=@(~,~) obj.search());
            obj.C.hits = uilistbox(g3, Items={}, ValueChangedFcn=@(~,ev) obj.go(ev.Value));

            right = uigridlayout(body, [2 1], RowHeight={40, '1x'}, Padding=[0 0 0 0], ...
                RowSpacing=0);
            obj.C.title = uilabel(right, Text="", FontSize=20, FontColor=[1 1 1], ...
                BackgroundColor=[0.47 0.60 0.73], HorizontalAlignment="left");
            obj.C.title.Text = "";
            obj.C.page = uihtml(right, HTMLEventReceivedFcn=@(~,ev) obj.onLink(ev));
        end

        function addNodes(obj, parent, items)
            if isstruct(items), items = num2cell(items); end
            for k = 1:numel(items)
                it = items{k};
                isBook = isfield(it, "children");
                id = "";
                if isfield(it, "page") && ~isempty(it.page), id = erase(string(it.page), ".html"); end
                icon = fullfile(obj.folder(), "icons", "page.png");
                if isBook, icon = fullfile(obj.folder(), "icons", "book.png"); end
                n = uitreenode(parent, Text=string(it.title), NodeData=id, Icon=icon);
                if isBook, obj.addNodes(n, it.children); end
            end
        end

        % -----------------------------------------------------------------
        function go(obj, id, record)
            %GO  Show a page by its id (its file name without .html).
            if nargin < 3, record = true; end
            id = string(id);
            k = find([obj.Pages.id] == id, 1);
            if isempty(k), return, end
            p = obj.Pages(k);
            html = string(fileread(fullfile(obj.folder(), "pages", p.file)));
            html = replace(html, "{{version}}", string(obj.version()));
            obj.C.page.HTMLSource = obj.wrap(obj.inlineImages(html));
            obj.C.title.Text = "  " + p.title;
            if record
                obj.History = [obj.History(1:obj.At), id];
                obj.At = numel(obj.History);
            end
            obj.C.back.Enable = matlab.lang.OnOffSwitchState(obj.At > 1);
            obj.C.fwd.Enable = matlab.lang.OnOffSwitchState(obj.At < numel(obj.History));
            obj.select(obj.C.tree, id);
        end

        function step(obj, d)
            k = obj.At + d;
            if k < 1 || k > numel(obj.History), return, end
            obj.At = k;
            obj.go(obj.History(k), false);
        end

        function select(obj, parent, id)
            for n = reshape(parent.Children, 1, [])
                if string(n.NodeData) == id
                    obj.C.tree.SelectedNodes = n;
                    p = n.Parent;
                    while isa(p, "matlab.ui.container.TreeNode"), expand(p); p = p.Parent; end
                    return
                end
                obj.select(n, id);
            end
        end

        function onTree(obj, ev)
            n = ev.SelectedNodes;
            if isempty(n), return, end
            id = string(n(1).NodeData);
            if strlength(id) == 0
                expand(n(1));
                if ~isempty(n(1).Children) && strlength(string(n(1).Children(1).NodeData)) > 0
                    obj.go(n(1).Children(1).NodeData);
                end
                return
            end
            if obj.At == 0 || obj.History(obj.At) ~= id, obj.go(id); end
        end

        function onLink(obj, ev)
            % A link in a page: <a data-page="fit">...</a>
            if ev.HTMLEventName == "page", obj.go(string(ev.HTMLEventData)); end
        end

        function html = inlineImages(obj, html)
            %INLINEIMAGES  <img src="images/x.png"> as the picture itself.
            %   The page is handed to the viewer as text, which cannot reach
            %   files beside it, so each picture travels inside the page.
            m = regexp(html, 'src="images/(?<n>[^"]+)"', "names");
            if isempty(m), return, end
            names = unique(string({m.n}));
            for n = reshape(names, 1, [])
                f = fullfile(obj.folder(), "images", n);
                if ~isfile(f), continue, end
                fid = fopen(f, "r"); bytes = fread(fid, Inf, "*uint8"); fclose(fid);
                [~, ~, e] = fileparts(n);
                mime = "image/png"; if any(lower(e) == [".jpg" ".jpeg"]), mime = "image/jpeg"; end
                html = replace(html, "src=""images/" + n + """", ...
                    "src=""data:" + mime + ";base64," + matlab.net.base64encode(bytes) + """");
            end
        end

        function page = wrap(obj, body)
            % The page in the help's style, with its links sent back here.
            js = "<script>function setup(h){document.addEventListener('click',function(e){" + ...
                "var a=e.target.closest('a[data-page]');if(a){e.preventDefault();" + ...
                "h.sendEventToMATLAB('page',a.getAttribute('data-page'));}});}</script>";
            page = "<!doctype html><html><head><meta charset='utf-8'><style>" + obj.Css + ...
                "</style>" + js + "</head><body>" + body + "</body></html>";
        end

        function fillIndex(obj, filter)
            words = strings(0,1); ids = strings(0,1);
            for p = obj.Pages
                kw = [p.title, p.keywords];
                words = [words; kw(:)]; %#ok<AGROW>
                ids = [ids; repmat(p.id, numel(kw), 1)]; %#ok<AGROW>
            end
            keep = strlength(filter) == 0 | contains(words, string(filter), IgnoreCase=true);
            words = words(keep); ids = ids(keep);
            [words, o] = sort(words); ids = ids(o);
            obj.C.idx.Items = cellstr(words); obj.C.idx.ItemsData = cellstr(ids);
            if ~isempty(ids), obj.C.idx.Value = {}; end
        end

        function search(obj)
            %SEARCH  Every page that holds all the words, most mentions first.
            q = lower(split(strtrim(string(obj.C.q.Value))))';
            q = q(strlength(q) > 0);
            if isempty(q), obj.C.hits.Items = {}; return, end
            % Each page's words are read once, on the first search.
            if isempty(obj.Text)
                obj.Text = strings(1, numel(obj.Pages));
                for k = 1:numel(obj.Pages)
                    t = lower(regexprep(string(fileread(fullfile(obj.folder(), "pages", ...
                        obj.Pages(k).file))), "<[^>]+>", " "));
                    obj.Text(k) = t + " " + lower(obj.Pages(k).title + " " + ...
                        strjoin(obj.Pages(k).keywords));
                end
            end
            score = zeros(1, numel(obj.Pages));
            for k = 1:numel(obj.Pages)
                txt = obj.Text(k);
                c = arrayfun(@(w) count(txt, w), q);
                if all(c > 0), score(k) = sum(c); end
            end
            [s, o] = sort(score, "descend");
            o = o(s > 0);
            if isempty(o)
                obj.C.hits.Items = {'(nothing found)'}; obj.C.hits.ItemsData = {''};
                return
            end
            obj.C.hits.Items = cellstr([obj.Pages(o).title]);
            obj.C.hits.ItemsData = cellstr([obj.Pages(o).id]);
            obj.C.hits.Value = {};
        end

        function toggle(obj)
            w = obj.C.body.ColumnWidth;
            if isequal(w{1}, 0)
                w{1} = 260; obj.C.hide.Text = "◧  Hide";
            else
                w{1} = 0; obj.C.hide.Text = "◨  Show";
            end
            obj.C.body.ColumnWidth = w;
        end

        function print(obj)
            % uihtml cannot print; the browser can, and save as PDF too.
            f = fullfile(tempdir, "RamanSuite help.html");
            writelines(obj.C.page.HTMLSource, f);
            web(char(f), "-browser");
        end

        function openPdf(obj)
            f = fullfile(string(raman.app.Prefs.root()), "help", "RamanSuite_User_Guide.pdf");
            % The Help menu's own command: it opens the PDF, or writes it first.
            if ~isempty(obj.App), obj.App.Cmd.showGuide(); return, end
            if isfile(f), open(f); end
        end

        function v = version(obj)
            v = "";
            try, v = obj.App.Version; catch, end
        end
    end

    methods (Static)
        function pdf = writeGuide(pdf)
            %WRITEGUIDE  The user guide as one PDF, made from these help pages.
            %
            %   A cover, the contents, then every page in the order of
            %   contents.json, each on a new page, with its pictures. The one
            %   source of the guide is the help itself, so the two never differ.
            %   Printed by the web browser on the computer (Edge or Chrome).
            %
            %   See also tools/makeGuide, raman.report.publish_browser
            root = string(raman.app.Prefs.root());
            if nargin < 1, pdf = fullfile(root, "help", "RamanSuite_User_Guide.pdf"); end
            help = fullfile(root, "help");
            spec = jsondecode(fileread(fullfile(help, "contents.json")));
            pages = guidePages(spec, "", struct('title', {}, 'file', {}, 'part', {}));
            v = "";
            try v = RamanApp.Version; catch, end
            css = string(fileread(fullfile(help, "style.css")));
            items = strings(0,1); body = strings(0,1); part = "";
            for k = 1:numel(pages)
                p = pages(k);
                if p.part ~= part
                    part = p.part;
                    if strlength(part) > 0, items(end+1) = "<li class='part'>" + part + "</li>"; end %#ok<AGROW>
                end
                items(end+1) = "<li>" + p.title + "</li>"; %#ok<AGROW>
                html = string(fileread(fullfile(help, "pages", p.file)));
                html = replace(html, "{{version}}", v);
                % Links between pages are plain text on paper.
                html = regexprep(html, "<a data-page=""[^""]*"">(.*?)</a>", "<i>$1</i>");
                body(end+1) = "<section class='page'>" + html + "</section>"; %#ok<AGROW>
            end
            cover = "<section class='cover'><img src='../../resources/RamanSuite_icon.png'>" + ...
                "<h1 class='ct'>RamanSuite</h1><p class='cs'>User guide</p><p class='cv'>Version " + ...
                v + "</p><p class='cv'>" + string(datetime("today", Format="MMMM yyyy")) + ...
                "</p></section>";
            print = join([ ...
                "@page { size: A4; margin: 16mm 15mm 18mm; }"
                "body { margin: 0; max-width: none; font-size: 11pt; }"
                ".page { break-before: page; }"
                ".cover { text-align: center; padding-top: 60mm; }"
                ".cover img { width: 46mm; } .ct { font-size: 40pt; font-style: normal; margin: 8mm 0 2mm; }"
                ".cs { font-size: 20pt; color: #24406a; margin: 0; } .cv { color: #6b7280; margin: 2mm; }"
                ".toc { break-before: page; } .toc ul { list-style: none; padding-left: 0; }"
                ".toc li { margin: 1.5mm 0 1.5mm 6mm; }"
                ".toc .part { font-weight: bold; margin: 4mm 0 1mm; color: #24406a; }"
                "figure.shot img { max-width: 100%; } h1 { font-size: 24pt; }"], newline);
            html = "<!doctype html><html><head><meta charset='utf-8'><style>" + css + newline + ...
                print + "</style></head><body>" + cover + ...
                "<section class='toc'><h1>Contents</h1><ul>" + strjoin(items, "") + ...
                "</ul></section>" + strjoin(body, newline) + "</body></html>";
            tmp = fullfile(help, "_guide.html");    % beside images/, so the pictures load
            fid = fopen(tmp, "w", "n", "UTF-8");
            if fid < 0, error("raman:help:cannotWrite", "Cannot write %s.", tmp); end
            fprintf(fid, "%s", html); fclose(fid);
            c = onCleanup(@() delete(tmp));
            exe = raman.report.publish_browser();
            if strlength(exe) == 0
                error("raman:help:noBrowser", "Edge or Chrome is needed to write the guide.");
            end
            if isfile(pdf), delete(pdf); end
            url = "file:///" + replace(string(tmp), "\", "/");
            % A profile of its own, or a browser already open takes the job and
            % returns at once; then wait for the file to stop growing (as publish).
            prof = fullfile(tempdir, "ramansuite_pdf_profile");
            system("""" + exe + """ --headless=new --disable-gpu --no-pdf-header-footer " + ...
                "--user-data-dir=""" + prof + """ --no-first-run " + ...
                "--virtual-time-budget=8000 --print-to-pdf=""" + pdf + """ """ + url + """");
            t0 = tic; last = -1;
            while toc(t0) < 30
                if isfile(pdf)
                    d = dir(pdf);
                    if d.bytes > 0 && d.bytes == last, break, end
                    last = d.bytes;
                end
                pause(0.3);
            end
            if ~isfile(pdf), error("raman:help:failed", "The browser did not write the guide."); end
        end
    end
end

function pages = guidePages(items, part, pages)
%GUIDEPAGES  The pages of contents.json in reading order, with their part.
if isstruct(items), items = num2cell(items); end
for k = 1:numel(items)
    it = items{k};
    if isfield(it, "children") && ~isempty(it.children)
        pages = guidePages(it.children, string(it.title), pages);
    elseif isfield(it, "page")
        pages(end+1) = struct('title', string(it.title), 'file', string(it.page), ...
            'part', part); %#ok<AGROW>
    end
end
end
