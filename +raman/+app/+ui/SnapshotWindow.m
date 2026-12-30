classdef SnapshotWindow < handle
%SNAPSHOTWINDOW  Saved versions of the fit: keep, restore, undo, compare.
%
%       raman.app.ui.SnapshotWindow(app, fitStage)
%
%   Left: save the fit as it stands under a name, undo the last fit, and the
%   list of snapshots (names can be edited) with Restore, Compare, Delete.
%   Right: the snapshots chosen for Compare drawn over the spectrum on
%   screen, and a table of their R^2, RMSE, AIC and every parameter side by
%   side, measured on the same data, so the numbers compare.
%
%   The snapshots themselves live in the Fit stage (FitStage.Snapshots) and
%   in the project (03 Fitting/snapshots.mat); this window only shows them.
%
%   See also raman.app.FitStage

    properties
        App
        Stage
        Fig
        C = struct()
    end

    methods
        function obj = SnapshotWindow(app, stage)
            obj.App = app; obj.Stage = stage;
            obj.build();
            obj.refreshList();
            % Something to look at from the start: every snapshot (up to
            % four) on the spectrum on screen.
            n = numel(obj.Stage.Snapshots);
            if n > 0
                obj.C.list.Selection = 1:min(n, 4);
                try, obj.compare(); catch, end
            end
        end

        function build(obj)
            th = raman.app.ui.Theme.colors();
            f = obj.App.own(raman.app.ui.window(Name="Fit snapshots", ...
                Position=RamanApp.fitToScreen([1180 640])));
            movegui(f, "center"); obj.Fig = f;
            % The list on top, as tall as its snapshots; under it the plot
            % and the numbers, side by side, taking the rest.
            g = uigridlayout(f, [2 2], ColumnSpacing=8, RowSpacing=8, ...
                Padding=[10 10 10 10], BackgroundColor=th.Workspace);
            g.ColumnWidth = {'1.25x', '1x'}; g.RowHeight = {170, '1x'};
            setappdata(g, "UserSized", true);
            obj.C.grid = g;

            % ---- the snapshots, their actions in the header ----------------
            sc = raman.app.ui.Card(g, "Snapshots", Fold="none", Undock=false);
            sc.Panel.Layout.Row = 1; sc.Panel.Layout.Column = [1 2];
            sc.addTool("", @() obj.restore(), Icon="reset", ...
                Tooltip="Restore: put the selected snapshot back into the Fit panel");
            sc.addTool("", @() obj.compare(), Icon="compare", ...
                Tooltip="Compare the selected snapshots (Ctrl+click several) on the " + ...
                        "spectrum on screen");
            sc.addTool("", @() obj.undo(), Icon="undo", ...
                Tooltip="Undo the last fit (or restore)");
            sc.addTool("", @() obj.remove(), Icon="delete", Tooltip="Delete the selected");
            sc.addTool("", @() obj.Stage.showFitTree(), Icon="tree", ...
                Tooltip="Fit tree: each snapshot fitted over the same spectra as a branch");
            L = uigridlayout(sc.Body, [2 1], RowSpacing=6, Padding=[8 8 8 4]);
            L.RowHeight = {30, '1x'};
            setappdata(L, "UserSized", true);
            q = uigridlayout(L, [1 3], ColumnSpacing=6, Padding=[0 0 0 0]);
            q.ColumnWidth = {360, 'fit', '1x'};
            obj.C.name = uieditfield(q, Value="", Placeholder="Name, e.g. 3 Lorentzians + linear", ...
                Tooltip="A name for the fit as it is now");
            uibutton(q, Text="Save current", FontWeight="bold", BackgroundColor=th.Accent, ...
                FontColor=[1 1 1], Icon=raman.app.ui.Theme.icon("save", "on"), ...
                Tooltip="Keep the fit as it is now: shapes, values, bounds, names, " + ...
                        "range, background and weights", ...
                ButtonPushedFcn=@(~,~) obj.save());
            uilabel(q, Text="");
            obj.C.list = uitable(L, RowName={}, SelectionType="row", Multiselect="on", ...
                ColumnName={'Name', 'Saved', 'Spectrum', 'Peaks', 'R²'}, ...
                ColumnEditable=[true false false false false], ...
                ColumnWidth={'auto', 110, 'auto', 60, 90}, ...
                Tooltip="Double-click a name to rename. Ctrl+click to choose several. " + ...
                        "R² is the snapshot's own fit.", ...
                CellEditCallback=@(~,ev) obj.rename(ev), ...
                SelectionChangedFcn=@(~,~) obj.compareSelected());

            % ---- right: the comparison and the numbers side by side --------
            pc = raman.app.ui.Card(g, "Comparison", Fold="none", Undock=false);
            pc.Panel.Layout.Row = 2; pc.Panel.Layout.Column = 1;
            obj.C.ax = uiaxes(uigridlayout(pc.Body, [1 1], Padding=[4 4 4 4]));
            box(obj.C.ax, "on"); raman.app.ui.Theme.plotGrid(obj.C.ax);
            tc = raman.app.ui.Card(g, "Side by side", Fold="none", Undock=false);
            tc.Panel.Layout.Row = 2; tc.Panel.Layout.Column = 2;
            tg = uigridlayout(tc.Body, [2 1], Padding=[0 0 0 0], RowSpacing=2);
            tg.RowHeight = {96, '1x'};
            setappdata(tg, "UserSized", true);
            obj.C.sideGrid = tg;
            % How well each fits, as tiles; then only what a peak is: its
            % position, width and height, snapshot beside snapshot.
            obj.C.quality = raman.app.ui.InfoPanel(tg);
            obj.C.table = raman.app.ui.HtmlTable(tg, Card=tc, App=obj.Stage.App, ...
                Empty="Pick snapshots to compare");
            obj.C.table.FitHook = @() [];
            raman.app.ui.Theme.apply(f);
        end

        function compareSelected(obj)
            %COMPARESELECTED  Picking rows compares them at once.
            if ~isempty(obj.selected()), obj.compare(); end
        end

        function refreshList(obj)
            S = obj.Stage.Snapshots;
            n = numel(S);
            D = cell(n, 5);
            for k = 1:n
                D{k,1} = char(S(k).Name);
                D{k,2} = char(string(S(k).When, "dd MMM HH:mm"));
                D{k,3} = char(S(k).Spectrum);
                D{k,4} = nnz(S(k).Model.kindMask("peak"));
                if ~isempty(S(k).Result), D{k,5} = sprintf('%.5f', S(k).Result.GOF.R2);
                else, D{k,5} = '-';
                end
            end
            obj.C.list.Data = D;
            % The list's card as tall as its rows (2 to 8, scrolling after).
            if isfield(obj.C, "grid") && isgraphics(obj.C.grid)
                obj.C.grid.RowHeight{1} = round(34 + 8 + 30 + 6 + 28 + ...
                    min(max(n, 2), 8) * 23.5 + 18);
            end
        end

        function k = selected(obj)
            k = unique(reshape(obj.C.list.Selection, 1, []));   % row indices
            k = k(k >= 1 & k <= numel(obj.Stage.Snapshots));
        end

        function save(obj)
            try
                obj.Stage.captureSnapshot(string(obj.C.name.Value));
            catch ME
                uialert(obj.Fig, ME.message, "Nothing to save"); return
            end
            obj.C.name.Value = "";
            obj.refreshList();
            obj.C.list.Selection = numel(obj.Stage.Snapshots);
        end

        function restore(obj)
            k = obj.selected();
            if numel(k) ~= 1
                uialert(obj.Fig, "Select one snapshot to restore.", "Restore"); return
            end
            obj.Stage.restoreSnapshot(k);
        end

        function undo(obj)
            obj.Stage.resetModelValues();
        end

        function remove(obj)
            k = obj.selected();
            if isempty(k), return, end
            c = uiconfirm(obj.Fig, sprintf("Delete %d snapshot(s)?", numel(k)), ...
                "Delete", Options=["Delete" "Cancel"], DefaultOption=2, Icon="warning");
            if c ~= "Delete", return, end
            obj.Stage.Snapshots(k) = [];
            obj.App.IO.saveSnapshots();
            obj.refreshList();
        end

        function rename(obj, ev)
            k = ev.Indices(1);
            if ev.Indices(2) ~= 1 || k > numel(obj.Stage.Snapshots), return, end
            obj.Stage.Snapshots(k).Name = string(ev.NewData);
            obj.App.IO.saveSnapshots();
        end

        function compare(obj)
            %COMPARE  The chosen snapshots on the spectrum now on screen.
            k = obj.selected();
            if isempty(k)
                uialert(obj.Fig, "Select the snapshots to compare (Ctrl+click " + ...
                    "for several).", "Compare"); return
            end
            s = obj.Stage.fitSpectrumNow();
            ax = obj.C.ax; cla(ax); legend(ax, "off");
            if isempty(s), title(ax, "No spectrum on screen"); return, end
            S = obj.Stage.Snapshots(k);
            lo = min(arrayfun(@(z) z.Range(1), S)); hi = max(arrayfun(@(z) z.Range(2), S));
            m = s.x >= lo & s.x <= hi;
            hold(ax, "on");
            plot(ax, s.x(m), s.y(m), ".", Color=[0.55 0.57 0.62], MarkerSize=7, ...
                DisplayName=string(s.name));
            cols = lines(numel(S));
            for i = 1:numel(S)
                x = linspace(S(i).Range(1), S(i).Range(2), 800)';
                plot(ax, x, S(i).Model.eval(S(i).Model.start(), x), "-", ...
                    LineWidth=1.8, Color=cols(i,:), DisplayName=S(i).Name);
            end
            hold(ax, "off");
            xlabel(ax, "Raman shift (cm^{-1})"); ylabel(ax, "Intensity");
            title(ax, "Snapshots on " + string(s.name), Interpreter="none");
            legend(ax, Location="best", Box="off", Interpreter="none");
            obj.C.table.Data = obj.sideBySide(k);
        end

        function T = sideBySide(obj, k)
            %SIDEBYSIDE  The snapshots compared on what matters.
            %
            %   Fit quality as tiles: R² and AIC on the spectrum on screen,
            %   the best (lowest AIC) marked, and a table of the peaks only:
            %   x_c and width, one row per peak, each quantity's snapshots
            %   side by side (S1, S2, ... as named in the tiles).
            %   Background coefficients are left out: they are not something
            %   one compares.
            st = obj.Stage.snapshotStats(k);
            S = obj.Stage.Snapshots(k);
            n = numel(S);
            I = @raman.app.ui.InfoPanel.item;
            [~, best] = min(st.AIC);
            its = I("", "", ""); its(1) = [];
            for i = 1:n
                tag = sprintf("S%d  %s", i, S(i).Name);
                kind = "";
                if n > 1 && i == best && isfinite(st.AIC(i)), kind = "good"; tag = tag + "  · best"; end
                its(end+1) = I(tag, sprintf("R² %.4f   AIC %.0f", st.R2(i), st.AIC(i)), kind, ...
                    sprintf("RMSE %.4g, %d free parameters", st.RMSE(i), st.FreeParams(i))); %#ok<AGROW>
            end
            obj.C.quality.update(raman.app.ui.InfoPanel.section("Fit quality", its, Cols=min(n, 3)));
            if isfield(obj.C, "sideGrid") && isgraphics(obj.C.sideGrid)
                obj.C.sideGrid.RowHeight{1} = 34 + 50 * ceil(n / 3) + 6;
            end

            % The peaks: every peak label any of them has, by position.
            labs = strings(0, 1); pos = [];
            for i = 1:n
                M = S(i).Model; L = M.labels(M.kindMask("peak"));
                for t = reshape(L, 1, [])
                    if ~ismember(t, labs)
                        labs(end+1, 1) = t; pos(end+1, 1) = pick(M, t, "xc"); %#ok<AGROW>
                    end
                end
            end
            [~, o] = sort(pos); labs = labs(o);
            T = table(obj.App.peakName(labs(:)), VariableNames={'Peak'});
            names = {'Peak'};
            for q = ["xc" "w"]
                for i = 1:n
                    v = nan(numel(labs), 1);
                    for j = 1:numel(labs)
                        if ismember(labs(j), S(i).Model.labels), v(j) = pick(S(i).Model, labs(j), q); end
                    end
                    T.(sprintf("%s_S%d", q, i)) = round(v, 4, "significant");
                    names{end+1} = sprintf("%s · S%d", raman.app.ui.Theme.paramLabel(q), i); %#ok<AGROW>
                end
            end
            obj.C.table.ColumnName = names;

            function v = pick(M, lab, q)
                % The value of LAB's parameter Q; for a width or height under
                % another name (wL, wG, h), the first that starts with it.
                v = NaN;
                nm = M.paramNames; p = M.start();
                own = nm(startsWith(nm, lab + "."));
                short = extractAfter(own, lab + ".");
                hit = find(short == q, 1);
                if isempty(hit), hit = find(startsWith(short, q), 1); end
                if isempty(hit) && q == "A", hit = find(startsWith(short, "h"), 1); end
                if ~isempty(hit), v = p(nm == own(hit)); end
            end
        end
    end
end
