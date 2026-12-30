classdef ReportStage < raman.app.Stage
%REPORTSTAGE  Stage 7: write the analysis up as a paper, edit it, publish it.
%
%   Four tabs, in the order the work is done:
%     Start     title, authors, style (scientific article, magazine feature,
%               thesis chapter), abstract, and Write the draft, which turns
%               the analysis into a first draft with figures, tables and
%               equations, leaving [[gaps]] for what only you know
%     Edit      the outline: add, move, duplicate and delete sections,
%               paragraphs, equations, figures, tables, references and page
%               breaks; edit the one selected. Maths in LaTeX ($...$)
%     LaTeX     the whole report as LaTeX source, editable, compiled here
%               with pdflatex when LaTeX is installed
%     Publish   PDF as previewed, PDF via LaTeX, LaTeX source, web page
%   The preview on the right is the page as it will print; double-click
%   anything in it to edit it.
%
%   The report lives in 06 Report as report.json, beside its figures, and is
%   reopened with the project. Nothing here re-analyses anything.
%
%   See also raman.report.Document, raman.report.draft, raman.report.publish

    properties
        Doc                 % raman.report.Document
        Folder (1,1) string = ""   % where the report, its figures and preview live
        LastPDF (1,1) string = ""
    end

    properties (Access = private)
        Sel (1,1) string = ""      % the block being edited
        Preview                    % uihtml
        Rows                       % the editor grid, to show one block type's rows
    end

    methods
        function obj = ReportStage(app)
            obj@raman.app.Stage(app);
            obj.Doc = raman.report.Document();
        end

        function build(obj)
            %BUILD  The Report workspace (GUI/UX redesign v2): Start / Edit /
            %   LaTeX / Publish as pills across the top; the tab on the left,
            %   the page itself on the right.
            outer = uigridlayout(obj.App.Panels.report, [2 1], Padding=[0 0 0 0], RowSpacing=6);
            outer.RowHeight = {40, '1x'};
            g = uigridlayout(outer, [1 2]);
            g.Layout.Row = 2;
            g.ColumnWidth = {440, '1x'};
            obj.App.split(g, 440);       % gives way on a small screen
            g.Padding = [0 0 0 0];
            g.ColumnSpacing = 8;

            left = raman.app.ui.Card(g, "Report", App=obj.App).Body;
            lg = uigridlayout(left, [1 1], Padding=[6 6 6 6]);
            tg = raman.app.ui.PillTabs(outer, lg);
            tg.Bar.Html.Layout.Row = 1;
            obj.App.Ctrl.repTabs = tg;
            obj.buildStart(tg.addTab("1 Start"));
            obj.buildEdit(tg.addTab("2 Edit"));
            obj.buildLatex(tg.addTab("3 LaTeX"));
            obj.buildPublish(tg.addTab("4 Publish"));

            right = raman.app.ui.Card(g, "Page preview", App=obj.App).Body;
            raman.app.ui.Splitter.attach(g, "cols");
            rg = uigridlayout(right, [1 1], Padding=[0 0 0 0]);
            obj.Preview = uihtml(rg, HTMLEventReceivedFcn=@(~,ev) obj.onPreviewEvent(ev));
            obj.App.Ax.report = obj.Preview;
            obj.loadFolder();
            obj.refreshAll();
        end

        function onShow(obj)
            % A project opened since the last visit has its own report.
            f = obj.reportFolder();
            if f ~= obj.Folder, obj.loadFolder(); obj.refreshAll(); end
            obj.refreshConditionsNote();
            obj.App.Ctrl.repLatexNote.Text = obj.latexNote();
        end
    end

    % =====================================================================
    %  The four tabs
    % =====================================================================
    methods (Access = private)
        function buildStart(obj, tab)
            g = uigridlayout(tab, [1 1], Padding=[0 0 0 0], Scrollable="on", RowHeight={'fit'});   % as tall as its rows, so it scrolls
            g = uigridlayout(g, [16 2], Padding=[8 8 8 8], RowSpacing=6);
            g.ColumnWidth = {92, '1x'};
            g.RowHeight = [repmat({24}, 1, 9), {110}, {22}, {44}, {34}, {30}, {40}, {'1x'}];
            meta = @(f) @(src,~) obj.setMeta(f, src.Value);
            uilabel(g, Text="Title");
            obj.App.Ctrl.repTitle = uieditfield(g, ValueChangedFcn=meta("Title"));
            uilabel(g, Text="Authors");
            obj.App.Ctrl.repAuthors = uieditfield(g, ValueChangedFcn=meta("Authors"), ...
                Placeholder="Name Surname, Name Surname");
            uilabel(g, Text="Affiliation");
            obj.App.Ctrl.repAffil = uieditfield(g, ValueChangedFcn=meta("Affiliation"));
            uilabel(g, Text="Date");
            obj.App.Ctrl.repDate = uieditfield(g, ValueChangedFcn=meta("Date"));
            uilabel(g, Text="Keywords");
            obj.App.Ctrl.repKeywords = uieditfield(g, ValueChangedFcn=meta("Keywords"));
            uilabel(g, Text="Look");
            obj.App.Ctrl.repStyle = uidropdown(g, ...
                Items=cellstr(raman.report.Document.STYLE_NAMES), ...
                ItemsData=cellstr(raman.report.Document.STYLES), ...
                ValueChangedFcn=meta("Style"));
            uilabel(g, Text="Columns");
            obj.App.Ctrl.repColumns = uidropdown(g, Items={'two (journal)', 'one'}, ...
                ItemsData={2, 1}, ValueChangedFcn=meta("Columns"));
            uilabel(g, Text="Paper");
            obj.App.Ctrl.repPaper = uidropdown(g, Items={'A4', 'US Letter'}, ...
                ItemsData={'A4', 'Letter'}, ValueChangedFcn=meta("Paper"));
            l = uilabel(g, Text="Abstract", FontWeight="bold"); l.Layout.Column = [1 2];
            obj.App.Ctrl.repAbstract = uitextarea(g, WordWrap="on", ...
                ValueChangedFcn=@(src,~) obj.setMeta("Abstract", strjoin(string(src.Value), newline)));
            obj.App.Ctrl.repAbstract.Layout.Column = [1 2];

            l = uilabel(g, Text="Write the draft from the analysis", FontWeight="bold", ...
                FontColor=[0.12 0.3 0.6]);
            l.Layout.Column = [1 2];
            q = uigridlayout(g, [2 3], Padding=[0 0 0 0], RowSpacing=2, ColumnSpacing=4);
            q.Layout.Column = [1 2];
            parts = ["spectra" "Spectra"; "fit" "A fit + its equations"; "peaks" "Peaks vs variable";
                     "physics" "Anharmonic fit"; "tables" "Tables of numbers"; "figures" "Exported figures"];
            for k = 1:size(parts, 1)
                obj.App.Ctrl.("repInc_" + parts(k,1)) = uicheckbox(q, Text=parts(k,2), Value=true);
            end
            l = uilabel(g, WordWrap="on", FontColor=[0.45 0.48 0.55], Text= ...
                "Figures, tables, equations and the numbers in the text come from " + ...
                "your analysis. Gaps only you can fill are marked [[like this]].");
            l.Layout.Column = [1 2];
            raman.app.ui.Theme.quiet(l, obj.App.Ctrl.("repInc_" + parts(1,1)).Parent);
            q = uigridlayout(g, [1 2], Padding=[0 0 0 0], ColumnSpacing=6);
            q.Layout.Column = [1 2];
            obj.App.Ctrl.repCondBtn = uibutton(q, Text="Measurement conditions...", ...
                Tooltip="Sample, instrument, laser, grating, objective, acquisition, " + ...
                        "cryostat: the Experimental section is written from them", ...
                ButtonPushedFcn=@(~,~) obj.App.Stages.data.showConditions( ...
                    OnSaved=@() obj.refreshConditionsNote()));
            uibutton(q, Text="Write the draft", FontWeight="bold", ...
                ButtonPushedFcn=@(~,~) obj.writeDraft());
            obj.App.Ctrl.repStartNote = uilabel(g, Text="", WordWrap="on", ...
                FontColor=[0.45 0.48 0.55], VerticalAlignment="top");
            obj.App.Ctrl.repStartNote.Layout.Column = [1 2];
        end

        function buildEdit(obj, tab)
            g = uigridlayout(tab, [5 1], Padding=[8 8 8 8], RowSpacing=6);
            g.RowHeight = {'1x', 26, 26, 26, '1.6x'};
            obj.App.Ctrl.repOutline = uilistbox(g, Items={}, FontName="Consolas", ...
                ValueChangedFcn=@(src,~) obj.select(string(src.Value), false));
            add = @(t) @(~,~) obj.addBlock(t);
            q = uigridlayout(g, [1 4], Padding=[0 0 0 0], ColumnSpacing=4);
            uibutton(q, Text="+ Section", ButtonPushedFcn=add("heading"));
            uibutton(q, Text="+ Text", ButtonPushedFcn=add("text"));
            uibutton(q, Text="+ Equation", ButtonPushedFcn=add("equation"));
            uibutton(q, Text="+ Figure", ButtonPushedFcn=add("figure"));
            q = uigridlayout(g, [1 4], Padding=[0 0 0 0], ColumnSpacing=4);
            uibutton(q, Text="+ Table", ButtonPushedFcn=add("table"));
            uibutton(q, Text="+ References", ButtonPushedFcn=add("references"));
            uibutton(q, Text="+ New page", ButtonPushedFcn=add("pagebreak"));
            uibutton(q, Text="+ Subsection", ButtonPushedFcn=@(~,~) obj.addBlock("heading", 2));
            q = uigridlayout(g, [1 4], Padding=[0 0 0 0], ColumnSpacing=4);
            uibutton(q, Text="Move up", ButtonPushedFcn=@(~,~) obj.moveBlock(-1));
            uibutton(q, Text="Move down", ButtonPushedFcn=@(~,~) obj.moveBlock(+1));
            uibutton(q, Text="Duplicate", ButtonPushedFcn=@(~,~) obj.duplicateBlock());
            uibutton(q, Text="Delete", ButtonPushedFcn=@(~,~) obj.deleteBlock());

            p = raman.app.ui.Card(g, "Selected block", App=obj.App, Fold="rows", Undock=false).Body;
            e = uigridlayout(p, [9 2], Padding=[6 6 6 6], RowSpacing=5);
            e.ColumnWidth = {70, '1x'};
            obj.Rows = e;
            % 1 level  2 text  3 hint  4 caption  5 file  6 width
            % 7 table  8 table buttons  9 nothing selected
            uilabel(e, Text="Level");
            obj.App.Ctrl.repLevel = uidropdown(e, Items={'Section', 'Subsection'}, ...
                ItemsData={1, 2}, ValueChangedFcn=@(src,~) obj.setField("Level", src.Value));
            obj.App.Ctrl.repTextLabel = uilabel(e, Text="Text", VerticalAlignment="top");
            obj.App.Ctrl.repText = uitextarea(e, WordWrap="on", ...
                ValueChangedFcn=@(src,~) obj.setField("Text", strjoin(string(src.Value), newline)), ...
                ValueChangingFcn=@(~,ev) obj.setField("Text", strjoin(string(ev.Value), newline), true));
            obj.App.Ctrl.repHint = uilabel(e, WordWrap="on", FontSize=10, ...
                FontColor=[0.45 0.48 0.55], VerticalAlignment="top", Text="");
            obj.App.Ctrl.repHint.Layout.Column = [1 2];
            uilabel(e, Text="Caption");
            obj.App.Ctrl.repCaption = uieditfield(e, ...
                ValueChangedFcn=@(src,~) obj.setField("Caption", src.Value), ...
                ValueChangingFcn=@(~,ev) obj.setField("Caption", ev.Value, true));
            obj.App.Ctrl.repFileLabel = uilabel(e, Text="Image");
            q = uigridlayout(e, [1 2], Padding=[0 0 0 0], ColumnSpacing=4);
            obj.App.Ctrl.repFigBtns = q;
            uibutton(q, Text="Pick a saved figure...", FontWeight="bold", ...
                Tooltip="The figures saved in this project (05 Figures), or any image", ...
                ButtonPushedFcn=@(~,~) obj.pickFigure());
            uibutton(q, Text="From the Figures stage", ...
                Tooltip="The figure set up in stage 6, at its export size", ...
                ButtonPushedFcn=@(~,~) obj.imageFromFigures());
            % For a references block, in the same row: a BibTeX file read in.
            obj.App.Ctrl.repBibBtn = uibutton(e, Text="Load a .bib file...", ...
                Tooltip="Read the entries of a BibTeX file into this block; cite them in " + ...
                        "the text as \cite{key}", ...
                ButtonPushedFcn=@(~,~) obj.loadBib());
            obj.App.Ctrl.repBibBtn.Layout.Row = q.Layout.Row; obj.App.Ctrl.repBibBtn.Layout.Column = 2;
            uilabel(e, Text="Width");
            q = uigridlayout(e, [1 2], Padding=[0 0 0 0], ColumnSpacing=8);
            q.ColumnWidth = {'1x', 'fit'};
            obj.App.Ctrl.repWidth = uislider(q, Limits=[20 100], Value=100, ...
                MajorTicks=[], MinorTicks=[], ...
                ValueChangedFcn=@(src,~) obj.setField("Width", src.Value / 100));
            obj.App.Ctrl.repSpan = uicheckbox(q, Text="across both columns", ...
                ValueChangedFcn=@(src,~) obj.setField("Span", src.Value));
            obj.App.Ctrl.repTable = uitable(e, Data=cell(0, 2), ColumnEditable=true, ...
                CellEditCallback=@(src,~) obj.setField("Table", src.Data));
            obj.App.Ctrl.repTable.Layout.Column = [1 2];
            q = uigridlayout(e, [1 5], Padding=[0 0 0 0], ColumnSpacing=4);
            q.Layout.Column = [1 2];
            uibutton(q, Text="+ Row", ButtonPushedFcn=@(~,~) obj.tableEdit("addRow"));
            uibutton(q, Text="+ Column", ButtonPushedFcn=@(~,~) obj.tableEdit("addCol"));
            uibutton(q, Text="- Row", ButtonPushedFcn=@(~,~) obj.tableEdit("delRow"));
            uibutton(q, Text="- Column", ButtonPushedFcn=@(~,~) obj.tableEdit("delCol"));
            uibutton(q, Text="Paste", Tooltip="Paste cells copied from Excel or Origin", ...
                ButtonPushedFcn=@(~,~) obj.tableEdit("paste"));
            obj.App.Ctrl.repNothing = uilabel(e, Text="No block selected", ...
                FontColor=[0.45 0.48 0.55]);
            obj.App.Ctrl.repNothing.Layout.Column = [1 2];
        end

        function buildLatex(obj, tab)
            g = uigridlayout(tab, [4 1], Padding=[8 8 8 8], RowSpacing=6);
            g.RowHeight = {44, '1x', 26, 40};
            texNote = uilabel(g, WordWrap="on", FontColor=[0.4 0.43 0.5], Text= ...
                "The report as LaTeX. Edit anything: from then on Publish uses your " + ...
                "version. 'Make again' throws your edits away and rebuilds it.");
            obj.App.Ctrl.repTex = uitextarea(g, FontName="Consolas", FontSize=11, ...
                WordWrap="off", ValueChangedFcn=@(src,~) obj.setTex(src.Value));
            raman.app.ui.Theme.quiet(texNote, obj.App.Ctrl.repTex);
            q = uigridlayout(g, [1 3], Padding=[0 0 0 0], ColumnSpacing=4);
            uibutton(q, Text="Make again from the document", ...
                ButtonPushedFcn=@(~,~) obj.remakeTex());
            uibutton(q, Text="Compile PDF", FontWeight="bold", ...
                ButtonPushedFcn=@(~,~) obj.publish(["latexpdf"], true));
            uibutton(q, Text="Copy all", ...
                ButtonPushedFcn=@(~,~) clipboard("copy", obj.texSource()));
            obj.App.Ctrl.repLatexNote = uilabel(g, Text="", WordWrap="on", ...
                FontColor=[0.45 0.48 0.55], VerticalAlignment="top");
        end

        function buildPublish(obj, tab)
            g = uigridlayout(tab, [10 2], Padding=[8 8 8 8], RowSpacing=6);
            g.ColumnWidth = {92, '1x'};
            g.RowHeight = {24, 22, 22, 22, 22, 24, 30, 26, 26, '1x'};
            uilabel(g, Text="File name");
            obj.App.Ctrl.repName = uieditfield(g, Value="RamanSuite report");
            obj.App.Ctrl.repFmtPDF = uicheckbox(g, Value=true, ...
                Text="PDF, exactly as the preview");
            obj.App.Ctrl.repFmtPDF.Layout.Column = [1 2];
            obj.App.Ctrl.repFmtLatexPDF = uicheckbox(g, ...
                Text="PDF typeset by LaTeX (pdflatex)");
            obj.App.Ctrl.repFmtLatexPDF.Layout.Column = [1 2];
            obj.App.Ctrl.repFmtTex = uicheckbox(g, Value=true, ...
                Text="LaTeX source and figures (for a journal or Overleaf)");
            obj.App.Ctrl.repFmtTex.Layout.Column = [1 2];
            obj.App.Ctrl.repFmtHTML = uicheckbox(g, Text="Web page (HTML)");
            obj.App.Ctrl.repFmtHTML.Layout.Column = [1 2];
            obj.App.Ctrl.repFolderLabel = uilabel(g, Text="", FontColor=[0.45 0.48 0.55]);
            obj.App.Ctrl.repFolderLabel.Layout.Column = [1 2];
            b = uibutton(g, Text="Publish", FontWeight="bold", ...
                ButtonPushedFcn=@(~,~) obj.publish());
            b.Layout.Column = [1 2];
            q = uigridlayout(g, [1 3], Padding=[0 0 0 0], ColumnSpacing=4);
            q.Layout.Column = [1 2];
            uibutton(q, Text="Open the PDF", ButtonPushedFcn=@(~,~) obj.openReport());
            uibutton(q, Text="Open the folder", ButtonPushedFcn=@(~,~) obj.revealFolder());
            uibutton(q, Text="Save a copy...", ButtonPushedFcn=@(~,~) obj.saveCopy());
            obj.App.Ctrl.repStatus = uilabel(g, Text="", WordWrap="on", ...
                VerticalAlignment="top", FontColor=[0.3 0.33 0.4]);
            obj.App.Ctrl.repStatus.Layout.Row = [9 10];
            obj.App.Ctrl.repStatus.Layout.Column = [1 2];
        end
    end

    % =====================================================================
    %  Editing, public, so a script can drive it
    % =====================================================================
    methods
        function writeDraft(obj, opts)
            %WRITEDRAFT  Replace the report with a draft written from the analysis.
            arguments
                obj
                opts.Confirm (1,1) logical = true
                opts.RequireConditions (1,1) logical = true
            end
            obj.App.ensureBuilt();
            miss = obj.App.Stages.data.missingConditions();
            if opts.RequireConditions && ~isempty(miss)
                if ~opts.Confirm
                    error("raman:report:conditions", "The measurement conditions " + ...
                        "the report needs are not filled in: %s.", strjoin(miss, ", "));
                end
                % Ask, then carry on once they are saved.
                obj.App.say("The report needs the measurement conditions first.");
                obj.App.Stages.data.showConditions(Required=true, ...
                    OnSaved=@() obj.afterConditions());
                return
            end
            if opts.Confirm && ~isempty(obj.Doc.Blocks)
                a = uiconfirm(obj.App.Fig, "This replaces the report as it is now, " + ...
                    "with your edits. Write a new draft?", "Write the draft", ...
                    Options=["Write a new draft" "Cancel"], DefaultOption=2);
                if a ~= "Write a new draft", return, end
            end
            obj.App.ensureBuilt();
            inc = string.empty(1,0);
            for p = ["spectra" "fit" "peaks" "physics" "tables" "figures"]
                if obj.App.Ctrl.("repInc_" + p).Value, inc(end+1) = p; end %#ok<AGROW>
            end
            dlg = [];
            if opts.Confirm
                dlg = uiprogressdlg(obj.App.Fig, Title="Report", Indeterminate="on", ...
                    Message="Writing the draft and drawing its figures...");
            end
            old = obj.Doc;
            try
                d = raman.report.draft(obj.App, obj.Folder, Include=inc, Style=old.Style, ...
                    Authors=old.Authors, Affiliation=old.Affiliation);
            catch ME
                if ~isempty(dlg), close(dlg); end
                uialert(obj.App.Fig, ME.message, "Could not write the draft");
                return
            end
            if ~isempty(dlg), close(dlg); end
            d.Columns = old.Columns; d.Paper = old.Paper;
            obj.Doc = d; obj.Sel = "";
            obj.changed();
            obj.refreshAll();
            obj.App.Ctrl.repStartNote.Text = sprintf("Draft written: %d blocks. Fill " + ...
                "the highlighted gaps in 2 Edit, then Publish.", numel(d.Blocks));
            obj.App.say("Report draft written. Fill the highlighted gaps, then Publish.");
        end

        function afterConditions(obj)
            %AFTERCONDITIONS  The conditions are complete: write the draft.
            obj.refreshConditionsNote();
            obj.writeDraft();
        end

        function refreshConditionsNote(obj)
            %REFRESHCONDITIONSNOTE  Say whether the Experimental section can
            %   be written from the measurement conditions.
            miss = obj.App.Stages.data.missingConditions();
            b = obj.App.Ctrl.repCondBtn;
            if isempty(miss)
                b.Text = "Measurement conditions"; b.FontColor = [0.1 0.1 0.1];
            else
                b.Text = sprintf("Measurement conditions (%d to fill)", numel(miss));
                b.FontColor = [0.75 0.35 0];
            end
        end

        function addBlock(obj, type, level, opts)
            arguments
                obj
                type (1,1) string
                level (1,1) double = 1
                opts.Pick (1,1) logical = true   % a new figure asks which image
            end
            k = obj.Doc.find(obj.Sel);
            if isempty(k), k = numel(obj.Doc.Blocks); end
            switch type
                case "heading",  t = "New section"; if level > 1, t = "New subsection"; end
                case "text",     t = "Write here. Maths: $\omega_0$ = 350 cm$^{-1}$.";
                case "equation", t = "\omega(T) = \omega_0 - A\left[1 + 2n(\omega_0/2)\right]";
                case "references", t = "Author, Title, Journal Volume, Page (Year).";
                otherwise,       t = "";
            end
            [obj.Doc, j] = obj.Doc.add(type, At=k, Text=t, Level=level);
            obj.Sel = obj.Doc.Blocks(j).Id;
            obj.changed();
            obj.refreshOutline(); obj.refreshEditor(); obj.refreshPreview(true);
            obj.App.Ctrl.repTabs.SelectedTab = obj.App.Ctrl.repTabs.Children(2);
            if type == "figure" && opts.Pick, obj.pickFigure(); end
        end

        function moveBlock(obj, d)
            k = obj.Doc.find(obj.Sel); if isempty(k), return, end
            obj.Doc = obj.Doc.move(k, d);
            obj.changed(); obj.refreshOutline(); obj.refreshPreview(true);
        end

        function duplicateBlock(obj)
            k = obj.Doc.find(obj.Sel); if isempty(k), return, end
            [obj.Doc, j] = obj.Doc.duplicate(k);
            obj.Sel = obj.Doc.Blocks(j).Id;
            obj.changed(); obj.refreshOutline(); obj.refreshPreview(true);
        end

        function deleteBlock(obj)
            k = obj.Doc.find(obj.Sel); if isempty(k), return, end
            obj.Doc = obj.Doc.remove(k);
            n = numel(obj.Doc.Blocks);
            obj.Sel = "";
            if n > 0, obj.Sel = obj.Doc.Blocks(min(k, n)).Id; end
            obj.changed(); obj.refreshOutline(); obj.refreshEditor(); obj.refreshPreview(false);
        end

        function select(obj, id, fromPreview)
            obj.Sel = id;
            if fromPreview
                obj.App.Ctrl.repTabs.SelectedTab = obj.App.Ctrl.repTabs.Children(2);
                if id ~= "front" && any(string(obj.App.Ctrl.repOutline.ItemsData) == id)
                    obj.App.Ctrl.repOutline.Value = char(id);
                end
            end
            if id == "front"
                obj.App.Ctrl.repTabs.SelectedTab = obj.App.Ctrl.repTabs.Children(1);
            end
            obj.refreshEditor();
            obj.refreshPreview(~fromPreview);
        end

        function setField(obj, f, v, live)
            %SETFIELD  The selected block's F is now V. LIVE: while typing.
            if nargin < 4, live = false; end
            k = obj.Doc.find(obj.Sel); if isempty(k), return, end
            switch f
                case {"Text" "Caption"}, v = string(v);
                case "Table", v = cellfun(@char, cellstr(string(v)), UniformOutput=false);
            end
            obj.Doc.Blocks(k).(f) = v;
            obj.refreshPreview(false);
            if live, return, end
            obj.changed();
            obj.refreshOutline();
        end

        function setMeta(obj, f, v)
            if f == "Columns", obj.Doc.(f) = double(v); else, obj.Doc.(f) = string(v); end
            obj.changed(); obj.refreshPreview(false);
        end

        function loadBib(obj)
            %LOADBIB  A BibTeX file's entries, added to the selected
            %   references block (kept in the report: no file to lose).
            k = obj.Doc.find(obj.Sel);
            if isempty(k) || obj.Doc.Blocks(k).Type ~= "references", return, end
            [f, p] = uigetfile({'*.bib', 'BibTeX (*.bib)'}, "BibTeX file");
            figure(obj.App.Fig);
            if isequal(f, 0), return, end
            txt = string(fileread(fullfile(p, f)));
            old = strtrim(obj.Doc.Blocks(k).Text);
            if old == "Author, Title, Journal Volume, Page (Year).", old = ""; end
            new = strtrim(old + newline + newline + strtrim(txt));
            obj.setField("Text", new);
            obj.App.Ctrl.repText.Value = cellstr(split(new, newline));
            n = numel(regexp(txt, "@\w+\s*\{", "match"));
            obj.App.say("%d reference(s) read from %s. Cite them in the text as \\cite{key}.", n, f);
        end

        function chooseImage(obj)
            %CHOOSEIMAGE  Any image on the computer, for the selected figure.
            [f, p] = uigetfile({'*.png;*.jpg;*.jpeg', 'Images (png, jpg)'}, "Image for this figure");
            figure(obj.App.Fig);
            if isequal(f, 0), return, end
            obj.useImage(string(fullfile(p, f)), "");
        end

        function pickFigure(obj)
            %PICKFIGURE  Choose from the figures saved in this project, with
            %   a preview and the caption saved with each, or browse.
            T = raman.figures.saved(obj.figuresRoot());
            f = obj.App.own(raman.app.ui.window(Name="Figures in this project", ...
                Position=[260 160 860 520]));
            g = uigridlayout(f, [3 2], ColumnWidth={320, '1x'}, RowHeight={'fit', '1x', 32});
            where = "No project open: browse for an image.";
            if ~isempty(obj.App.Project)
                where = obj.App.IO.shortPath(obj.figuresRoot());
            end
            l = uilabel(g, Text=where, WordWrap="on", FontColor=[0.4 0.43 0.5]);
            l.Layout.Column = [1 2];
            lb = uilistbox(g, Items={}, ItemsData={});
            right = uigridlayout(g, [3 1], RowHeight={'1x', 'fit', 'fit'}, Padding=[0 0 0 0]);
            im = uiimage(right, ScaleMethod="fit");
            cap = uilabel(right, Text="", WordWrap="on", FontAngle="italic");
            src = uilabel(right, Text="", WordWrap="on", FontColor=[0.45 0.48 0.55], FontSize=10);
            if height(T) == 0
                lb.Items = {'(no figures saved yet)'}; lb.ItemsData = {0};
            else
                lb.Items = cellstr(T.Name + " · " + T.Section);
                lb.ItemsData = num2cell(1:height(T));
            end
            show = @(i) showOne(i);
            lb.ValueChangedFcn = @(s,~) show(s.Value);
            lb.DoubleClickedFcn = @(s,~) use(s.Value);
            b = uigridlayout(g, [1 3], Padding=[0 0 0 0], ColumnSpacing=6);
            b.Layout.Column = [1 2];
            uibutton(b, Text="Use this figure", FontWeight="bold", ...
                ButtonPushedFcn=@(~,~) use(lb.Value));
            uibutton(b, Text="Browse for another image...", ...
                ButtonPushedFcn=@(~,~) browse());
            uibutton(b, Text="Cancel", ButtonPushedFcn=@(~,~) close(f));
            if height(T) > 0, lb.Value = 1; show(1); end

            function showOne(i)
                if i < 1, return, end
                im.ImageSource = char(T.Image(i));
                cap.Text = ifs(strlength(T.Caption(i)) > 0, T.Caption(i), "(no caption saved)");
                src.Text = T.Image(i);
            end
            function use(i)
                if i < 1, return, end
                close(f);
                obj.useImage(T.Image(i), T.Caption(i));
            end
            function browse()
                close(f);
                obj.chooseImage();
            end
        end

        function addSavedFigure(obj, image)
            %ADDSAVEDFIGURE  A saved figure as a new block at the end of the
            %   report, with the caption saved beside it.
            T = raman.figures.saved(fileparts(fileparts(fileparts(image))));
            cap = "";
            i = find(T.Image == string(image), 1);
            if ~isempty(i), cap = T.Caption(i); end
            [obj.Doc, j] = obj.Doc.add("figure");
            obj.Sel = obj.Doc.Blocks(j).Id;
            obj.useImage(string(image), cap);
            obj.refreshOutline(); obj.refreshPreview(true);
        end

        function useImage(obj, file, caption)
            %USEIMAGE  FILE for the selected figure block (a new one if none
            %   is selected), copied beside the report so the report travels
            %   with its figures.
            k = obj.Doc.find(obj.Sel);
            if isempty(k) || obj.Doc.Blocks(k).Type ~= "figure"
                [obj.Doc, k] = obj.Doc.add("figure", At=max([k 0]));
                obj.Sel = obj.Doc.Blocks(k).Id;
            end
            [~, n, e] = fileparts(file);
            dst = regexprep(string(n), "[^\w-]", "_") + lower(e);
            copyfile(file, fullfile(obj.Folder, "figures", dst), "f");
            src = file;
            if ~isempty(obj.App.Project) && startsWith(file, obj.App.Project.Root)
                src = extractAfter(file, strlength(obj.App.Project.Root) + 1);
            end
            obj.Doc.Blocks(k).File = "figures/" + dst;
            obj.Doc.Blocks(k).Source = src;
            if strlength(obj.Doc.Blocks(k).Caption) == 0 && strlength(caption) > 0
                obj.Doc.Blocks(k).Caption = caption;
            end
            obj.changed();
            obj.refreshOutline(); obj.refreshEditor(); obj.refreshPreview(true);
            obj.App.say("Figure from %s", src);
        end

        function r = figuresRoot(obj)
            r = "";
            if ~isempty(obj.App.Project)
                r = string(obj.App.Project.folder("figures", Create=false));
            end
        end

        function imageFromFigures(obj)
            %IMAGEFROMFIGURES  The figure set up in stage 6, drawn at its
            %   export size into the report's figures folder.
            obj.App.ensureBuilt();
            [ax, ~] = obj.App.popOutFigure();
            if isempty(ax), return, end
            f = obj.App.LastFigure;
            c = onCleanup(@() close(f));
            dst = "figure_" + string(datetime("now", Format="HHmmss")) + ".png";
            exportgraphics(f, fullfile(obj.Folder, "figures", dst), Resolution=300, ...
                BackgroundColor="white");
            obj.setField("File", "figures/" + dst);
            k = obj.Doc.find(obj.Sel);
            if ~isempty(k) && strlength(obj.Doc.Blocks(k).Caption) == 0
                t = findobj(f, "-property", "Title");
                cap = "";
                for h = reshape(t, 1, [])
                    try s = string(h.Title.String); catch, continue, end
                    if ~isempty(s) && strlength(s(1)) > 0, cap = s(1); break, end
                end
                obj.setField("Caption", cap + ifs(strlength(cap) > 0, ".", ""));
            end
            obj.refreshEditor();
        end

        function tableEdit(obj, what)
            t = obj.App.Ctrl.repTable;
            C = t.Data; if isempty(C), C = {'', ''}; end
            switch what
                case "addRow", C(end+1, :) = {''};
                case "addCol", C(:, end+1) = {''};
                case "delRow", if size(C, 1) > 1, C(end, :) = []; end
                case "delCol", if size(C, 2) > 1, C(:, end) = []; end
                case "paste"
                    s = string(clipboard("paste"));
                    L = split(strip(s, "right", newline), newline);
                    L = strip(L, "right", char(13));
                    cells = arrayfun(@(l) split(l, char(9))', L, UniformOutput=false);
                    w = max(cellfun(@numel, cells));
                    if w < 1 || strlength(s) == 0, return, end
                    C = repmat({''}, numel(cells), w);
                    for r = 1:numel(cells), C(r, 1:numel(cells{r})) = cellstr(cells{r}); end
            end
            t.Data = C;
            obj.setField("Table", C);
            obj.refreshEditor();
        end

        function setTex(obj, v)
            obj.Doc.Tex = strjoin(string(v), newline);
            obj.changed();
            obj.App.Ctrl.repLatexNote.Text = "Edited by hand: Publish uses this version. " + ...
                obj.latexNote();
        end

        function remakeTex(obj)
            obj.Doc.Tex = "";
            obj.changed();
            obj.refreshTex();
            obj.App.Ctrl.repLatexNote.Text = "Made again from the document. " + obj.latexNote();
        end

        function s = texSource(obj)
            s = obj.Doc.Tex;
            if strlength(strtrim(s)) == 0, s = obj.Doc.toLaTeX(); end
        end

        % =================================================================
        %  Publishing
        % =================================================================
        function files = publish(obj, formats, quiet)
            %PUBLISH  Write the formats ticked in 4 Publish (or FORMATS).
            if nargin < 3, quiet = false; end
            C = obj.App.Ctrl;
            if nargin < 2 || isempty(formats)
                formats = string.empty(1,0);
                if C.repFmtPDF.Value, formats(end+1) = "pdf"; end
                if C.repFmtLatexPDF.Value, formats(end+1) = "latexpdf"; end
                if C.repFmtTex.Value, formats(end+1) = "tex"; end
                if C.repFmtHTML.Value, formats(end+1) = "html"; end
            end
            files = strings(1,0);
            if isempty(formats)
                uialert(obj.App.Fig, "Tick at least one format.", "Nothing to publish");
                return
            end
            if isempty(obj.Doc.Blocks)
                uialert(obj.App.Fig, "The report is empty. Write the draft in 1 Start, " + ...
                    "or add blocks in 2 Edit.", "Nothing to publish");
                return
            end
            dlg = uiprogressdlg(obj.App.Fig, Title="Publishing", Indeterminate="on", ...
                Message="Writing " + strjoin(formats, ", ") + "...");
            name = replace(string(C.repName.Value), ["\" "/" ":" "*" "?" """" "<" ">" "|"], "_");
            if strlength(strtrim(name)) == 0, name = "report"; end
            try
                [files, log] = raman.report.publish(obj.Doc, obj.Folder, ...
                    Formats=formats, Name=name);
            catch ME
                close(dlg);
                uialert(obj.App.Fig, ME.message, "Could not publish");
                return
            end
            close(dlg);
            pdfs = files(endsWith(files, ".pdf"));
            if ~isempty(pdfs), obj.LastPDF = pdfs(end); end
            [~, n, e] = fileparts(files);
            msg = "Written: " + strjoin(n + e, ", ");
            if ~isempty(log), msg = msg + newline + newline + strjoin(log, newline); end
            C.repStatus.Text = msg;
            if any(formats == "latexpdf"), C.repLatexNote.Text = msg; end
            if ~isempty(files)
                obj.App.wrote(obj.Folder, "Report published: %s", strjoin(n + e, ", "));
            end
            if ~isempty(log) && ~quiet
                uialert(obj.App.Fig, strjoin(log, newline), "Some of it was not written", ...
                    Icon="warning");
            end
        end

        function openReport(obj)
            f = obj.LastPDF;
            if strlength(f) == 0 || ~isfile(f)
                d = dir(fullfile(obj.Folder, "*.pdf"));
                if isempty(d)
                    uialert(obj.App.Fig, "No PDF yet. Press Publish.", "Nothing to open");
                    return
                end
                [~, i] = max([d.datenum]); f = string(fullfile(d(i).folder, d(i).name));
            end
            try
                if ispc, winopen(char(f));
                elseif ismac, system("open """ + f + """ &");
                else, system("xdg-open """ + f + """ &");
                end
            catch
                uialert(obj.App.Fig, "The report is at" + newline + f, "Report");
            end
        end

        function revealFolder(obj)
            openFolder(obj.Folder);
        end

        function saveCopy(obj)
            f = obj.LastPDF;
            if strlength(f) == 0 || ~isfile(f)
                uialert(obj.App.Fig, "No PDF yet. Press Publish.", "Nothing to save"); return
            end
            [n, p] = uiputfile("*.pdf", "Save a copy of the report", f);
            figure(obj.App.Fig);
            if isequal(n, 0), return, end
            copyfile(f, fullfile(p, n));
            obj.App.wrote(string(p), "Report copied to %s", fullfile(p, n));
        end
    end

    % =====================================================================
    %  Keeping the screen and the file in step
    % =====================================================================
    methods (Access = private)
        function f = reportFolder(obj)
            if ~isempty(obj.App.Project)
                f = string(obj.App.Project.folder("report"));
            else
                f = string(fullfile(tempdir, "RamanSuite report"));
            end
        end

        function loadFolder(obj)
            %LOADFOLDER  The report of the project now open, or a new one.
            obj.Folder = obj.reportFolder();
            if ~isfolder(fullfile(obj.Folder, "figures")), mkdir(fullfile(obj.Folder, "figures")); end
            raman.report.assets(obj.Folder);
            j = fullfile(obj.Folder, "report.json");
            obj.Doc = raman.report.Document();
            if isfile(j)
                try obj.Doc = raman.report.Document.load(j); catch, end
            end
            if ~isempty(obj.App.Project) && obj.Doc.Title == "Raman analysis"
                obj.Doc.Title = "Raman spectroscopy of " + string(obj.App.Project.Name);
            end
            obj.Sel = "";
            % The preview page: styles and KaTeX load once; each change
            % replaces only the report inside it.
            page = raman.report.Document.pageHead(obj.Doc.Style, obj.Doc.Paper) + ...
                "</div><script>" + raman.report.Document.mathScript() + previewScript() + ...
                "</script></body></html>";
            fid = fopen(fullfile(obj.Folder, "preview.html"), "w", "n", "UTF-8");
            fprintf(fid, "%s", page); fclose(fid);
            if ~isempty(obj.Preview) && isvalid(obj.Preview)
                obj.Preview.HTMLSource = char(fullfile(obj.Folder, "preview.html"));
            end
            obj.App.Ctrl.repFolderLabel.Text = "Into: " + obj.Folder;
        end

        function changed(obj)
            %CHANGED  Keep the report on disk as it is on screen.
            % Each report keeps its own authors; none are carried into the
            % next project (a new report starts from placeholders).
            try obj.Doc.save(fullfile(obj.Folder, "report.json")); catch, end
        end

        function refreshAll(obj)
            C = obj.App.Ctrl; d = obj.Doc;
            C.repTitle.Value = char(d.Title); C.repAuthors.Value = char(d.Authors);
            C.repAffil.Value = char(d.Affiliation); C.repDate.Value = char(d.Date);
            C.repKeywords.Value = char(d.Keywords);
            C.repStyle.Value = char(d.Style); C.repColumns.Value = d.Columns;
            C.repPaper.Value = char(d.Paper);
            C.repAbstract.Value = cellstr(split(d.Abstract, newline));
            obj.refreshOutline(); obj.refreshEditor(); obj.refreshTex();
            obj.refreshPreview(false);
            C.repLatexNote.Text = obj.latexNote();
        end

        function refreshOutline(obj)
            lb = obj.App.Ctrl.repOutline;
            if isempty(obj.Doc.Blocks)
                lb.Items = {'(empty; write the draft in 1 Start, or add blocks)'};
                lb.ItemsData = {''}; return
            end
            lb.Items = cellstr(obj.Doc.outline());
            lb.ItemsData = cellstr(string({obj.Doc.Blocks.Id}));
            if any(string(lb.ItemsData) == obj.Sel), lb.Value = char(obj.Sel); end
        end

        function refreshEditor(obj)
            %REFRESHEDITOR  Show the rows the selected block's type uses.
            C = obj.App.Ctrl; e = obj.Rows;
            k = obj.Doc.find(obj.Sel);
            type = "none"; if ~isempty(k), type = obj.Doc.Blocks(k).Type; end
            % rows: level text hint caption file width table tablebtns nothing
            show = struct('heading', [1 1 0 0 0 0 0 0 0], 'text', [0 1 1 0 0 0 0 0 0], ...
                'equation', [0 1 1 0 0 0 0 0 0], 'figure', [0 0 1 1 1 1 0 0 0], ...
                'table', [0 0 1 1 0 1 1 1 0], 'references', [0 1 1 0 1 0 0 0 0], ...
                'pagebreak', [0 0 0 0 0 0 0 0 1], 'none', [0 0 0 0 0 0 0 0 1]);
            v = show.(type);
            h = {24, '1x', 40, 24, 26, 24, '1x', 26, 24};
            for r = 1:9
                if ~v(r), h{r} = 0; end
                for c = e.Children'
                    if c.Layout.Row == r, c.Visible = matlab.lang.OnOffSwitchState(v(r)); end
                end
            end
            e.RowHeight = h;
            % Row 5 is the figure's image, or a references block's BibTeX.
            isRef = type == "references";
            C.repFigBtns.Visible = matlab.lang.OnOffSwitchState(type == "figure");
            C.repBibBtn.Visible = matlab.lang.OnOffSwitchState(isRef);
            if isRef, C.repFileLabel.Text = "BibTeX"; else, C.repFileLabel.Text = "Image"; end
            if type == "pagebreak", C.repNothing.Text = "A new page starts here.";
            else, C.repNothing.Text = "No block selected";
            end
            if isempty(k), return, end
            b = obj.Doc.Blocks(k);
            C.repText.Value = cellstr(split(b.Text, newline));
            C.repTextLabel.Text = "Text";
            % How to write each kind of block is the text box's tooltip; the
            % line under it says only what a figure block holds.
            tip = ""; C.repHint.Text = "";
            switch type
                case "heading", C.repLevel.Value = min(max(b.Level, 1), 2); C.repTextLabel.Text = "Title";
                case "text"
                    tip = "Maths in LaTeX: $\omega_0$ in the line, $$...$$ on its own. " + ...
                        "**bold**, *italic*, \textbf{}, \emph{}. A blank line starts a new " + ...
                        "paragraph. [[ ]] marks a gap to fill.";
                case "equation"
                    C.repTextLabel.Text = "LaTeX";
                    tip = "One displayed equation, numbered, e.g. " + ...
                        "\Gamma(T) = \Gamma_0 + A[1 + 2n(\omega_0/2)]";
                case "references"
                    C.repTextLabel.Text = "References";
                    tip = "BibTeX entries (@article{key, author = {...}, ...}), or one " + ...
                        "reference per line. Cite them in the text as \cite{key} " + ...
                        "(\cite{ref1}, \cite{ref2}... for lines): they are numbered " + ...
                        "in the order first cited.";
                    C.repHint.Text = "Cite as \cite{key}; Load a .bib file reads one in.";
                case "table"
                    tip = "The first row is the header. Cells take maths: " + ...
                        "$\omega_0$ (cm$^{-1}$).";
                    C.repTable.Tooltip = tip;
                case "figure"
                    if strlength(b.File) == 0
                        C.repHint.Text = "No image yet";
                    else
                        C.repHint.Text = "Image: " + b.File + ifs(strlength(b.Source) > 0, ...
                            "   (from " + b.Source + ")", "");
                    end
            end
            C.repText.Tooltip = tip;
            C.repCaption.Value = char(b.Caption);
            C.repWidth.Value = round(100 * min(max(b.Width, 0.2), 1));
            C.repSpan.Value = b.Span;
            if type == "table"
                T = b.Table; if isempty(T), T = {'', ''}; end
                C.repTable.Data = T;
                C.repTable.RowName = cellstr(["Header", string(1:size(T, 1) - 1)]);
                C.repTable.ColumnName = cellstr(string(char(64 + (1:size(T, 2))'))');
            end
        end

        function refreshTex(obj)
            obj.App.Ctrl.repTex.Value = cellstr(split(obj.texSource(), newline));
        end

        function refreshPreview(obj, scroll)
            if isempty(obj.Preview) || ~isvalid(obj.Preview), return, end
            obj.Preview.Data = struct('html', obj.Doc.toHTML(Page=false, Selected=obj.Sel), ...
                'theme', obj.Doc.Style, 'paper', obj.Doc.Paper, 'sel', obj.Sel, ...
                'scroll', scroll, 'stamp', string(posixtime(datetime("now")) * 1000));
        end

        function onPreviewEvent(obj, ev)
            if ev.HTMLEventName == "pick"
                obj.select(string(ev.HTMLEventData), true);
            end
        end

        function s = latexNote(~)
            if strlength(raman.report.publish_latex()) > 0
                s = "pdflatex found";
            else
                s = "No LaTeX installed: publish the LaTeX source and compile it on " + ...
                    "Overleaf, or install MiKTeX / TeX Live.";
            end
        end
    end
end

% =========================================================================
function s = previewScript()
%PREVIEWSCRIPT  The preview: redraw the report when MATLAB sends a new one,
%   and say which block was double-clicked.
s = join([ ...
    "function setup(h) {"
    "  function draw() {"
    "    var d = h.Data; if (!d || !d.html) return;"
    "    var th = document.getElementById('theme');"
    "    var want = 'style/' + d.theme + '.css';"
    "    if (th.getAttribute('href').split('?')[0] !== want) th.setAttribute('href', want + '?' + d.stamp);"
    "    document.getElementById('paper').textContent = '@page { size: ' + d.paper + '; }';"
    "    var root = document.getElementById('root');"
    "    var y = window.scrollY;"
    "    root.innerHTML = d.html;"
    "    root.querySelectorAll('img').forEach(function (i) {"
    "      i.src = i.getAttribute('src') + '?' + d.stamp; });"
    "    typeset(root);"
    "    window.scrollTo(0, y);"
    "    if (d.sel && d.scroll) {"
    "      var e = root.querySelector('[data-block=""' + d.sel + '""]');"
    "      if (e) e.scrollIntoView({block: 'center'});"
    "    }"
    "  }"
    "  h.addEventListener('DataChanged', draw);"
    "  document.addEventListener('dblclick', function (ev) {"
    "    var b = ev.target.closest('[data-block]');"
    "    if (b) h.sendEventToMATLAB('pick', b.getAttribute('data-block'));"
    "  });"
    "  draw();"
    "}"], newline);
end

function s = ifs(c, a, b)
if c, s = string(a); else, s = string(b); end
end
