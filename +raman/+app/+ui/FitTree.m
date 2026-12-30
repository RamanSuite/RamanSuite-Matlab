classdef FitTree < handle
%FITTREE  The final fit and its branches, side by side.
%
%       raman.app.ui.FitTree(app, fitStage)
%
%   The root of the tree is the final fit (03 Fitting/final). Under it is
%   every snapshot of the model: fitted over the same spectra, a snapshot
%   becomes a branch, with a folder of its own under final/branches.
%
%   For the node picked:
%     - what it is: spectra fitted, peaks, range, background, R^2, folder
%     - its components, each ticked to be used or not (all, or some)
%     - every parameter of the components in use, spectrum by spectrum
%     - the physics of the components in use (anharmonic fit of the
%       position or the width), previewed in one click and saved into the
%       node's own folder (physics/), with the settings that made it
%
%   Every node keeps its own choice and its own physics; nothing one does
%   touches another.
%
%   See also raman.app.FitStage, raman.physics.anharmonic, raman.peaks.track

    properties
        App
        Stage
        Fig
        C = struct()
        Sel (1,1) string = ""        % "" = the final fit; else a snapshot's name
        Last = struct()              % the last physics preview, per node
        Open (1,1) logical = false   % the components of the node on show listed
    end

    methods
        function obj = FitTree(app, stage)
            obj.App = app; obj.Stage = stage;
            stage.loadBranches();
            obj.build();
            obj.refreshTree();
            obj.show("");
        end

        function build(obj)
            th = raman.app.ui.Theme.colors();
            f = obj.App.own(raman.app.ui.window(Name="Fit tree", ...
                Position=RamanApp.fitToScreen([1440 840])));
            movegui(f, "center"); obj.Fig = f;
            g = uigridlayout(f, [2 3], Padding=[10 10 10 10], RowSpacing=8, ...
                ColumnSpacing=8, BackgroundColor=th.Workspace);
            g.RowHeight = {'1x', 34}; g.ColumnWidth = {300, '1.2x', '1x'};

            % ---- the tree ----
            tc = raman.app.ui.Card(g, "Fits", Fold="none", Undock=false);
            tc.Panel.Layout.Row = 1; tc.Panel.Layout.Column = 1;
            tc.addTool("", @() obj.fitSelected(), Icon="run", ...
                Tooltip="Fit this snapshot over the spectra of the final fit");
            tc.addTool("", @() obj.fitAll(), Icon="batch", ...
                Tooltip="Fit every snapshot that is not a branch yet");
            tc.addTool("", @() obj.openFolder(), Icon="project", ...
                Tooltip="Open this node's folder");
            tg = uigridlayout(tc.Body, [1 1], Padding=[0 0 0 0]);
            obj.C.tree = raman.app.ui.TreeDiagram(tg, ...
                OnSelect=@(id) obj.pick(id), ...
                OnToggle=@(id, term) obj.toggle(id, term), ...
                OnFit=@(id) obj.fitNode(id), ...
                OnExpand=@(~) obj.flipOpen());

            % ---- the node: what it is, its components, its parameters ----
            mid = uigridlayout(g, [3 1], Padding=[0 0 0 0], RowSpacing=8, ...
                BackgroundColor=th.Workspace);
            mid.Layout.Row = 1; mid.Layout.Column = 2;
            mid.RowHeight = {176, 210, '1x'};
            obj.C.infoCard = raman.app.ui.Card(mid, "Final fit", Fold="none", Undock=false);
            obj.C.info = raman.app.ui.InfoPanel( ...
                uigridlayout(obj.C.infoCard.Body, [1 1], Padding=[0 0 0 0]), ...
                OnAction=@(k) obj.onAction(k));
            cc = raman.app.ui.Card(mid, "Components", Fold="none", Undock=false);
            cc.addTool("", @() obj.useAll(true), Icon="check-all", ...
                Tooltip="Use every component");
            cc.addTool("", @() obj.useAll(false), Icon="uncheck-all", ...
                Tooltip="Use none");
            obj.C.comp = raman.app.ui.HtmlTable( ...
                uigridlayout(cc.Body, [1 1], Padding=[0 0 0 0]), ...
                ColumnName={'Use', 'Peak', 'Shape', 'x_c', 'FWHM'}, ...
                ColumnEditable=[true false false false false], ...
                ColumnWidth={52, '1x', 'auto', 'auto', 'auto'}, ...
                Toolbar=false, Empty="Not fitted yet", ...
                CellEditCallback=@(~, ev) obj.onUse(ev));
            obj.C.comp.FitHook = @() [];
            pc = raman.app.ui.Card(mid, "Parameters", Fold="none", Undock=false);
            obj.C.params = raman.app.ui.HtmlTable( ...
                uigridlayout(pc.Body, [1 1], Padding=[0 0 0 0]), ...
                Card=pc, App=obj.App, Empty="No components in use");
            obj.C.params.FitHook = @() [];
            obj.C.mid = mid;

            % ---- the physics of the node ----
            ph = raman.app.ui.Card(g, "Physics", Fold="none", Undock=false);
            ph.Panel.Layout.Row = 1; ph.Panel.Layout.Column = 3;
            obj.C.physCard = ph;
            obj.C.btnMode = ph.addTool("Compare", @() obj.setMode(), Icon="compare", ...
                Tooltip="Compare the branches over the whole series: a peak's " + ...
                        "position, width or height, or R², branch beside branch");
            obj.C.btnPreview = ph.addTool("Preview", @() obj.preview(), Icon="physics", Primary=true, ...
                Tooltip="Fit the components in use against the series variable");
            obj.C.btnSave = ph.addTool("", @() obj.savePhysics(), Icon="save", ...
                Tooltip="Save this physics into the node's folder (physics/)");
            host = uigridlayout(ph.Body, [1 1], Padding=[0 0 0 0]);
            obj.C.cmp = obj.buildCompare(host);
            pg = uigridlayout(host, [3 1], Padding=[0 0 0 0], RowSpacing=6);
            pg.Layout.Row = 1; pg.Layout.Column = 1;
            obj.C.physGrid = pg;
            pg.RowHeight = {28, '1x', 170};
            q = uigridlayout(pg, [1 4], Padding=[0 0 0 0], ColumnSpacing=8);
            q.ColumnWidth = {'fit', '1x', 'fit', '1x'};
            uilabel(q, Text="Of");
            obj.C.qty = uidropdown(q, Items={'Position', 'Width (FWHM)'}, ...
                ItemsData={'Centre', 'FWHM'}, Value='Centre');
            uilabel(q, Text="Model");
            obj.C.model = uidropdown(q, Items={'Klemens (3-phonon)', 'Balkanski (3+4)'}, ...
                ItemsData={'klemens', 'balkanski'}, Value='klemens');
            obj.C.ax = uiaxes(pg);
            box(obj.C.ax, "on"); raman.app.ui.Theme.plotGrid(obj.C.ax);
            obj.C.phys = raman.app.ui.InfoPanel(pg);

            % ---- foot ----
            b = uigridlayout(g, [1 2], Padding=[0 0 0 0], ColumnSpacing=8, ...
                BackgroundColor=th.Workspace);
            b.Layout.Row = 2; b.Layout.Column = [1 3];
            b.ColumnWidth = {'1x', 90};
            obj.C.path = uilabel(b, Text="", FontColor=th.Muted);
            uibutton(b, Text="Close", ButtonPushedFcn=@(~, ~) delete(f));
            g.RowHeight = {'1x', 34};
            mid.RowHeight = {176, 150, '1x'};
            raman.app.ui.Theme.apply(f);
        end

        % -----------------------------------------------------------------
        function refreshTree(obj)
            %REFRESHTREE  Draw the tree: the final fit, its branches, and
            %   the components of the node on show as its leaves.
            N = @raman.app.ui.TreeDiagram.node;
            F = obj.App.FinalFits;
            kids = {};
            for S = reshape(obj.Stage.Snapshots, 1, [])
                i = obj.Stage.branchIndex(S.Name);
                if isempty(i)
                    kids{end+1} = N(S.Name, S.Name, "todo", Sub="not fitted", ...
                        Tip=S.Name + ": not fitted yet. Double-click to fit it over " + ...
                        "the spectra of the final fit."); %#ok<AGROW>
                else
                    B = obj.Stage.Branches(i);
                    kids{end+1} = N(S.Name, S.Name, "branch", ...
                        Sub=obj.nodeSub(S.Name, B.Series.nFitted), ...
                        Chips=obj.compChips(S.Name)); %#ok<AGROW>
                end
            end
            % The tree holds fits only: the final fit and its branches. A
            % fit's peaks are not branches of it; they are drawn on its
            % own row, as chips, for the node on show.
            if isempty(F)
                root = N("", "Final fit", "todo", Sub="not saved yet", Children=kids, ...
                    Tip="Save a final fit in the Fit stage (Final save)");
            else
                root = N("", "Final fit", "root", Sub=obj.nodeSub("", F.nFitted), ...
                    Chips=obj.compChips(""), Children=kids);
            end
            obj.C.tree.update(root, obj.Sel);
        end

        function s = nodeSub(obj, name, nFitted)
            %NODESUB  "22 spectra · 3 of 5 peaks", what a node holds.
            s = sprintf("%d", nFitted);
            [K, ~, ~, use] = obj.nodeData(name);
            if ~isempty(K)
                n = numel(K.terms); u = numel(intersect(use, string(K.terms)));
                if u == n, s = s + sprintf("  ·  %d peaks", n);
                else, s = s + sprintf("  ·  %d of %d peaks", u, n); end
            end
        end

        function c = compChips(obj, name)
            %COMPCHIPS  The peaks of the node on show, as chips on its row.
            c = {};
            if string(name) ~= obj.Sel, return, end
            [K, ~, ~, use] = obj.nodeData(name);
            if isempty(K), return, end
            for t = reshape(string(K.terms), 1, [])
                on = ismember(t, use);
                c{end+1} = raman.app.ui.TreeDiagram.chip(obj.App.peakName(t), t, on, ...
                    ifelse(on, "In use. Click to leave it out.", "Left out. Click to use it.")); %#ok<AGROW>
            end
        end

        function pick(obj, id)
            %PICK  A node clicked: show it, and compare from it if comparing.
            obj.show(id);
            if obj.comparing(), obj.fillComparePeaks(); obj.drawCompare(); end
        end

        function flipOpen(obj)
            obj.Open = ~obj.Open;
            obj.refreshTree();
        end

        function toggle(obj, id, term)
            %TOGGLE  A component leaf clicked: in use, or not.
            if string(id) ~= obj.Sel, obj.show(id); end
            [K, ~, ~, use] = obj.nodeData(obj.Sel);
            if isempty(K), return, end
            if ismember(term, use), use = setdiff(use, term, "stable");
            else, use = union(use, term, "stable"); end
            obj.setUse(use);
        end

        function fitNode(obj, id)
            obj.Sel = string(id);
            obj.fitSelected();
        end

        function show(obj, name)
            %SHOW  Fill the right-hand side for node NAME.
            obj.Sel = name;
            obj.refreshTree();                  % its components hang from it
            [K, M, F, use] = obj.nodeData(name);
            I = @raman.app.ui.InfoPanel.item;
            if strlength(name) == 0
                obj.C.infoCard.setTitle("Final fit");
            else
                obj.C.infoCard.setTitle(name);
            end
            folder = obj.Stage.branchFolder(name, Create=false);
            obj.C.path.Text = folder; obj.C.path.Tooltip = folder;
            if isempty(K)
                act = ""; key = "";
                if strlength(name) > 0, act = "Fit this branch"; key = "fit"; end
                note = "Not fitted yet";
                if strlength(name) == 0, note = "No final fit saved yet (Fit stage: Final save)"; end
                obj.C.info.update(raman.app.ui.InfoPanel.section("Branch", [], ...
                    Note=note, Action=act, Key=key));
                obj.C.comp.Data = table(false(0,1), strings(0,1), strings(0,1), ...
                    zeros(0,1), zeros(0,1), VariableNames= ...
                    {'Use', 'Peak', 'Shape', 'Centre', 'FWHM'});
                obj.C.params.Data = table();
                obj.drawPhysics([], []);
                return
            end
            G = F.gofTable();
            r2 = median(G.R2, "omitnan");
            rng = "all";
            if ~isempty(F.Range) && all(isfinite(F.Range))
                rng = sprintf("%.0f - %.0f", F.Range);
            end
            items = [I("Spectra", sprintf("%d / %d", F.nFitted, numel(F.OK)), ...
                    ifelse(F.nFitted == numel(F.OK), "good", "warn")) ...
                I("Components", sprintf("%d of %d used", numel(use), numel(K.terms)), "accent") ...
                I("Median R²", sprintf("%.4f", r2), ifelse(r2 > 0.98, "good", "warn")) ...
                I("Range (cm⁻¹)", rng, "muted") ...
                I("Terms", strjoin(M.labels, ", "), "muted")];
            obj.C.info.update(raman.app.ui.InfoPanel.section( ...
                ifelse(strlength(name) == 0, "Root", "Branch"), items, ...
                Action="Open folder", Key="open", Cols=3));
            obj.fillComponents(K, use);
            obj.fillParams(K, use);
            key = obj.lastKey(name);
            if isfield(obj.Last, key)
                L = obj.Last.(key); obj.drawPhysics(L.T, L.curves, K);
            else
                obj.drawPhysics([], []);
            end
        end

        function [K, M, F, use] = nodeData(obj, name)
            %NODEDATA  The tracks, model, series and components in use of a node.
            K = []; M = []; F = []; use = strings(1, 0);
            if strlength(name) == 0
                F = obj.App.FinalFits;
                if isempty(F), return, end
                K = obj.App.Tracks;
                if isempty(K), try, K = raman.peaks.track(F); catch, return, end, end
                M = F.Template;
                use = obj.Stage.RootChoice.Use;
                if isempty(use), use = reshape(K.terms, 1, []); end
            else
                i = obj.Stage.branchIndex(name);
                if isempty(i), return, end
                B = obj.Stage.Branches(i);
                K = B.Tracks; M = B.Model; F = B.Series; use = B.Use;
            end
            use = intersect(use, K.terms, "stable");
        end

        function fillComponents(obj, K, use)
            terms = reshape(K.terms, [], 1);
            n = numel(terms);
            D = K.Data;
            shape = strings(n, 1); ctr = nan(n, 1); fw = nan(n, 1);
            for j = 1:n
                r = D.Term == terms(j);
                if ismember("Component", D.Properties.VariableNames)
                    c = string(D.Component(r)); if ~isempty(c), shape(j) = c(1); end
                end
                if ismember("Centre", D.Properties.VariableNames), ctr(j) = median(D.Centre(r), "omitnan"); end
                if ismember("FWHM", D.Properties.VariableNames), fw(j) = median(D.FWHM(r), "omitnan"); end
            end
            names = obj.App.peakName(terms);
            obj.C.comp.Data = table(ismember(terms, use), names(:), shape, ...
                round(ctr, 2), round(fw, 2), ...
                VariableNames={'Use', 'Peak', 'Shape', 'Centre', 'FWHM'});
            obj.C.terms = terms;
            % The card is as tall as its components: no empty box, no scroll
            % for the usual handful.
            obj.C.mid.RowHeight{2} = min(34 + 44 + max(n, 1) * 30 + 52, 360);
        end

        function fillParams(obj, K, use)
            D = K.Data;
            D = D(ismember(D.Term, use), :);
            keep = intersect(["Name" string(K.Var) "Term" "Centre" "Centre_err" ...
                "FWHM" "FWHM_err" "Height" "Height_err" "Area" "Area_err"], ...
                string(D.Properties.VariableNames), "stable");
            D = D(:, keep);
            if ismember("Term", keep), D.Term = obj.App.peakName(D.Term); end
            for v = string(D.Properties.VariableNames)
                if isnumeric(D.(v)), D.(v) = round(D.(v), 4, "significant"); end
            end
            obj.C.params.Data = D;
        end

        % -----------------------------------------------------------------
        function onUse(obj, ev)
            terms = obj.C.terms;
            [K, ~, ~, use] = obj.nodeData(obj.Sel);
            if isempty(K), return, end
            t = terms(ev.Indices(1));
            if ev.NewData, use = union(use, t, "stable"); else, use = setdiff(use, t, "stable"); end
            obj.setUse(use);
        end

        function useAll(obj, on)
            [K, ~, ~, ~] = obj.nodeData(obj.Sel);
            if isempty(K), return, end
            if on, obj.setUse(reshape(K.terms, 1, [])); else, obj.setUse(strings(1, 0)); end
        end

        function setUse(obj, use)
            %SETUSE  This node's components in use, its own, saved with it.
            use = reshape(string(use), 1, []);
            if strlength(obj.Sel) == 0
                obj.Stage.RootChoice.Use = use;
            else
                i = obj.Stage.branchIndex(obj.Sel);
                obj.Stage.Branches(i).Use = use;
            end
            obj.Stage.saveBranch(obj.Sel);
            obj.show(obj.Sel);
        end

        function onAction(obj, key)
            switch string(key)
                case "fit", obj.fitSelected();
                case "open", obj.openFolder();
            end
        end

        function fitSelected(obj)
            if strlength(obj.Sel) == 0
                uialert(obj.Fig, "The final fit is made in the Fit stage (Final save). " + ...
                    "Pick a snapshot to fit it as a branch.", "Final fit");
                return
            end
            obj.fitOne(obj.Sel);
            obj.refreshTree(); obj.show(obj.Sel);
        end

        function fitAll(obj)
            S = obj.Stage.Snapshots;
            todo = strings(1, 0);
            for s = reshape(S, 1, [])
                if isempty(obj.Stage.branchIndex(s.Name)), todo(end+1) = s.Name; end %#ok<AGROW>
            end
            if isempty(todo)
                obj.App.say("Every snapshot is a branch already."); return
            end
            for nm = todo
                if ~obj.fitOne(nm), break, end
            end
            obj.refreshTree(); obj.show(obj.Sel);
        end

        function ok = fitOne(obj, name)
            ok = false;
            try
                obj.Stage.fitBranch(name);
                ok = true;
            catch ME
                if obj.Stage.isStop(ME)
                    obj.App.say("Stopped; nothing from that run was kept.");
                else
                    uialert(obj.Fig, ME.message, "Could not fit '" + name + "'");
                end
            end
        end

        function openFolder(obj)
            f = obj.Stage.branchFolder(obj.Sel, Create=false);
            if strlength(f) == 0 || ~isfolder(f)
                uialert(obj.Fig, "This node has no folder yet: fit it (a branch) or " + ...
                    "save the final fit first.", "No folder");
                return
            end
            obj.App.IO.reveal(f);
        end

        % -----------------------------------------------------------------
        function preview(obj)
            [K, ~, ~, use] = obj.nodeData(obj.Sel);
            if isempty(K)
                uialert(obj.Fig, "Fit this node first.", "Nothing fitted"); return
            end
            if isempty(use)
                uialert(obj.Fig, "Tick at least one component under Components.", ...
                    "No components"); return
            end
            if strlength(K.Var) == 0
                uialert(obj.Fig, "The spectra carry no series variable (Temperature, ...) " + ...
                    "to fit against.", "No variable"); return
            end
            d = uiprogressdlg(obj.Fig, Title="Physics", Message="Fitting...", Indeterminate="on");
            c = onCleanup(@() close(d));
            [T, curves] = obj.Stage.branchPhysics(K, use, string(obj.C.qty.Value), ...
                string(obj.C.model.Value));
            obj.Last.(obj.lastKey(obj.Sel)) = struct('T', T, 'curves', curves, ...
                'qty', string(obj.C.qty.Value), 'model', string(obj.C.model.Value));
            obj.drawPhysics(T, curves, K);
        end

        function drawPhysics(obj, T, curves, K)
            ax = obj.C.ax; delete(allchild(ax)); legend(ax, "off");
            if isempty(curves)
                title(ax, ""); obj.C.phys.update(raman.app.ui.InfoPanel.section( ...
                    "Constants", [], Note="Preview fits the components in use"));
                return
            end
            hold(ax, "on");
            cmap = lines(numel(curves));
            for j = 1:numel(curves)
                c = curves(j);
                if isempty(c.x), continue, end
                nm = obj.App.peakName(c.term);
                if isempty(c.e) || all(isnan(c.e))
                    plot(ax, c.x, c.y, "o", Color=cmap(j,:), MarkerFaceColor=cmap(j,:), ...
                        MarkerSize=4, DisplayName=nm);
                else
                    errorbar(ax, c.x, c.y, c.e, "o", Color=cmap(j,:), ...
                        MarkerFaceColor=cmap(j,:), MarkerSize=4, CapSize=0, DisplayName=nm);
                end
                if c.ok
                    plot(ax, c.xf, c.yf, "-", Color=cmap(j,:), LineWidth=1.6, ...
                        HandleVisibility="off");
                end
            end
            hold(ax, "off");
            if nargin >= 4 && ~isempty(K), xlabel(ax, K.Var); end
            q = string(obj.C.qty.Value);
            ylabel(ax, ifelse(q == "Centre", "Raman shift (cm^{-1})", "FWHM (cm^{-1})"));
            legend(ax, Location="best", Box="off");
            % The constants, one section per component.
            I = @raman.app.ui.InfoPanel.item;
            S = raman.app.ui.InfoPanel.section("Constants", []);
            S(1) = [];
            for j = 1:numel(curves)
                c = curves(j);
                nm = obj.App.peakName(c.term);
                if ~c.ok
                    S(end+1) = raman.app.ui.InfoPanel.section(nm, [], Note=c.msg); %#ok<AGROW>
                    continue
                end
                r = T(T.Peak == c.term, :);
                its = I("", "", ""); its(1) = [];
                for v = string(r.Properties.VariableNames)
                    if ismember(v, ["Peak" "Name" "Quantity" "Model" "nPoints" "RMSE"]) || ...
                            endsWith(v, "_err"), continue, end
                    val = r.(v);
                    if ~isnumeric(val), continue, end
                    txt = sprintf("%.4g", val);
                    ev = v + "_err";
                    if ismember(ev, r.Properties.VariableNames) && isfinite(r.(ev))
                        txt = txt + sprintf(" ± %.2g", r.(ev));
                    end
                    kind = "";
                    if v == "R2", kind = ifelse(val > 0.95, "good", "warn"); end
                    its(end+1) = I(v, txt, kind); %#ok<AGROW>
                end
                S(end+1) = raman.app.ui.InfoPanel.section(nm, its, Cols=4); %#ok<AGROW>
            end
            obj.C.phys.update(S);
        end

        function savePhysics(obj)
            key = obj.lastKey(obj.Sel);
            if ~isfield(obj.Last, key)
                uialert(obj.Fig, "Preview first: the physics saved is what is on show.", ...
                    "Nothing to save"); return
            end
            if isempty(obj.App.Project)
                uialert(obj.Fig, "There is no project to save into.", "No project"); return
            end
            L = obj.Last.(key);
            [~, ~, ~, use] = obj.nodeData(obj.Sel);
            settings = struct('Node', ifelse(strlength(obj.Sel) == 0, "Final fit", obj.Sel), ...
                'Quantity', L.qty, 'Model', L.model, 'Components', strjoin(use, ", "), ...
                'Saved', string(datetime("now", Format="yyyy-MM-dd HH:mm")));
            f = obj.Stage.savePhysics(obj.Sel, L.T, obj.C.ax, settings);
            P = struct('Settings', settings, 'Table', L.T);
            if strlength(obj.Sel) == 0
                obj.Stage.RootChoice.Physics = P;
            else
                i = obj.Stage.branchIndex(obj.Sel);
                obj.Stage.Branches(i).Physics = P;
            end
            obj.Stage.saveBranch(obj.Sel);
            obj.App.wrote(f, "Physics of '%s' saved.", settings.Node);
        end

        % -----------------------------------------------------------------
        %  Compare: the branches over the whole series
        % -----------------------------------------------------------------
        function C = buildCompare(obj, host)
            g = uigridlayout(host, [3 1], Padding=[0 0 0 0], RowSpacing=6, Visible="off");
            g.Layout.Row = 1; g.Layout.Column = 1;
            g.RowHeight = {28, '1x', 120};
            q = uigridlayout(g, [1 4], Padding=[0 0 0 0], ColumnSpacing=8);
            q.ColumnWidth = {'fit', '1x', 'fit', '1x'};
            uilabel(q, Text="Of");
            C.qty = uidropdown(q, Items={'Position (x_c)', 'Width (FWHM)', 'Height', 'R² per spectrum'}, ...
                ItemsData={'Centre', 'FWHM', 'Height', 'R2'}, Value='Centre', ...
                ValueChangedFcn=@(~, ~) obj.drawCompare());
            C.peakLabel = uilabel(q, Text="Peak");
            C.peak = uidropdown(q, Items={'-'}, ItemsData={''}, ...
                Tooltip="A peak of the node on show; in the other branches the " + ...
                        "peak nearest to it in position is taken", ...
                ValueChangedFcn=@(~, ~) obj.drawCompare());
            C.ax = uiaxes(g);
            box(C.ax, "on"); raman.app.ui.Theme.plotGrid(C.ax);
            C.info = raman.app.ui.InfoPanel(g);
            C.grid = g;
        end

        function setMode(obj)
            %SETMODE  The right-hand card: Physics of one node, or Compare.
            cmp = obj.C.cmp.grid.Visible == "off";
            obj.C.cmp.grid.Visible = cmp; obj.C.physGrid.Visible = ~cmp;
            obj.C.btnPreview.Visible = ~cmp; obj.C.btnSave.Visible = ~cmp;
            if cmp
                obj.C.physCard.setTitle("Compare branches");
                obj.C.btnMode.Text = "Physics";
                obj.C.btnMode.Icon = raman.app.ui.Theme.icon("physics", "tool");
                obj.fillComparePeaks(); obj.drawCompare();
            else
                obj.C.physCard.setTitle("Physics");
                obj.C.btnMode.Text = "Compare";
                obj.C.btnMode.Icon = raman.app.ui.Theme.icon("compare", "tool");
            end
        end

        function tf = comparing(obj)
            tf = isfield(obj.C, "cmp") && obj.C.cmp.grid.Visible == "on";
        end

        function fillComparePeaks(obj)
            %FILLCOMPAREPEAKS  The peaks of the node on show, by their names.
            [K, ~, ~, ~] = obj.nodeData(obj.Sel);
            d = obj.C.cmp.peak;
            if isempty(K), d.Items = {'-'}; d.ItemsData = {''}; d.Value = ''; return, end
            t = reshape(string(K.terms), 1, []);
            old = string(d.Value);
            d.Items = cellstr(obj.App.peakName(t)); d.ItemsData = cellstr(t);
            if ismember(old, t), d.Value = char(old); else, d.Value = char(t(1)); end
        end

        function drawCompare(obj)
            %DRAWCOMPARE  Every fitted node over the series, one line each.
            C = obj.C.cmp; ax = C.ax;
            delete(allchild(ax)); legend(ax, "off");
            q = string(C.qty.Value);
            C.peak.Enable = q ~= "R2"; C.peakLabel.Enable = q ~= "R2";
            nodes = strings(1, 0);
            if ~isempty(obj.App.FinalFits), nodes(end+1) = ""; end
            for B = reshape(obj.Stage.Branches, 1, []), nodes(end+1) = B.Name; end %#ok<AGROW>
            [K0, ~, ~, ~] = obj.nodeData(obj.Sel);
            ref = string(C.peak.Value);
            c0 = NaN;
            if ~isempty(K0) && strlength(ref) > 0
                c0 = median(K0.Data.Centre(K0.Data.Term == ref), "omitnan");
            end
            I = @raman.app.ui.InfoPanel.item;
            its = I("", "", ""); its(1) = [];
            cmap = lines(max(numel(nodes), 1));
            hold(ax, "on");
            for i = 1:numel(nodes)
                [K, ~, F, ~] = obj.nodeData(nodes(i));
                if isempty(K) || strlength(K.Var) == 0, continue, end
                nm = ifelse(strlength(nodes(i)) == 0, "Final fit", nodes(i));
                D = K.Data;
                r2 = median(F.gofTable().R2, "omitnan");
                if q == "R2"
                    t1 = K.terms(1); r = D.Term == t1;
                    x = D.(K.Var)(r); y = D.R2(r); e = [];
                    lab = nm; val = sprintf("R² %.4f", r2);
                else
                    if ~isfinite(c0), continue, end
                    % The peak nearest the chosen one, by median position.
                    tt = string(K.terms);
                    med = arrayfun(@(t) median(D.Centre(D.Term == t), "omitnan"), tt);
                    [~, j] = min(abs(med - c0)); t = tt(j);
                    [x, y, e] = K.curve(t, q);
                    lab = nm + "  (" + obj.App.peakName(t) + ")";
                    val = sprintf("%.4g", median(y, "omitnan"));
                    val = val + sprintf("   R² %.4f", r2);
                end
                if isempty(e) || all(isnan(e))
                    plot(ax, x, y, "-o", Color=cmap(i,:), MarkerFaceColor=cmap(i,:), ...
                        MarkerSize=4, LineWidth=1.4, DisplayName=lab);
                else
                    errorbar(ax, x, y, e, "-o", Color=cmap(i,:), MarkerFaceColor=cmap(i,:), ...
                        MarkerSize=4, LineWidth=1.4, CapSize=0, DisplayName=lab);
                end
                its(end+1) = I(lab, val, ifelse(nodes(i) == obj.Sel, "accent", "")); %#ok<AGROW>
            end
            hold(ax, "off");
            if ~isempty(K0), xlabel(ax, K0.Var); end
            labels = struct('Centre', "Raman shift (cm^{-1})", 'FWHM', "FWHM (cm^{-1})", ...
                'Height', "Height", 'R2', "R^2");
            ylabel(ax, labels.(q));
            if ~isempty(its)
                lg = legend(ax, Location="best", Box="off", Interpreter="none");
                % A click on an entry hides that branch, and shows it again.
                lg.ItemHitFcn = @(~, ev) set(ev.Peer, Visible=~ev.Peer.Visible);
            end
            what = ifelse(q == "R2", "Median of each", "Median over the series");
            obj.C.cmp.info.update(raman.app.ui.InfoPanel.section(what, its, Cols=2));
        end

        function k = lastKey(~, name)
            if strlength(name) == 0, k = "root"; else, k = "b_" + matlab.lang.makeValidName(name); end
        end
    end
end

function v = ifelse(c, a, b)
if c, v = a; else, v = b; end
end
