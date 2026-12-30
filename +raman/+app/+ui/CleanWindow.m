classdef CleanWindow < handle
%CLEANWINDOW  The window behind the Data cleaning menu.
%
%   One window, three jobs, chosen at the top:
%     Delete points      a range of Raman shift, picked on the plot or typed,
%                        bridged with a straight line in the spectra chosen,
%                        or cut from every spectrum
%     Remove cosmic rays find spikes and bridge them (raman.clean.cosmic)
%     Stitch spectra     join spectra taken in overlapping windows (raman.clean.stitch)
%   The spectra are listed on the left and drawn on the right; Undo puts back
%   the data as it was before the last step.
%
%   See also raman.app.Cleaning, raman.clean.deletePoints

    properties
        Clean               % raman.app.Cleaning
        Fig
        Mode (1,1) string = "delete"
    end

    properties (Access = private)
        C = struct()        % controls
        Parts = struct()    % one panel per mode
        Ax
        Clicks = []         % picked x positions, while picking
    end

    properties (Constant)
        MODES = ["delete" "cosmic" "stitch"]
        MODE_NAMES = ["Delete points" "Remove cosmic rays" "Stitch spectra"]
    end

    methods
        function obj = CleanWindow(clean, mode)
            obj.Clean = clean;
            app = clean.App;
            obj.Fig = app.own(raman.app.ui.window(Name="Data cleaning", Position=[140 120 1120 640]));
            g = uigridlayout(obj.Fig, [1 2], ColumnWidth={320, '1x'});
            left = uigridlayout(g, [6 1], RowSpacing=8, Padding=[4 4 4 4]);
            left.RowHeight = {24, 26, 22, '1x', 230, 30};
            uilabel(left, Text="What to clean", FontWeight="bold");
            obj.C.mode = uidropdown(left, Items=cellstr(obj.MODE_NAMES), ...
                ItemsData=cellstr(obj.MODES), ValueChangedFcn=@(s,~) obj.setMode(s.Value));
            uilabel(left, Text="Spectra (Ctrl+click for several)");
            obj.C.list = uilistbox(left, Items={}, Multiselect="on", ...
                ValueChangedFcn=@(~,~) obj.redraw());
            box = uigridlayout(left, [1 1], Padding=[0 0 0 0]);
            obj.buildDelete(box); obj.buildCosmic(box); obj.buildStitch(box);
            b = uigridlayout(left, [1 2], Padding=[0 0 0 0], ColumnSpacing=6);
            obj.C.undo = uibutton(b, Text="Undo", ButtonPushedFcn=@(~,~) clean.undo());
            uibutton(b, Text="Close", ButtonPushedFcn=@(~,~) delete(obj.Fig));

            right = uipanel(g, Title="Spectra", BackgroundColor=[1 1 1]);
            rg = uigridlayout(right, [1 1]);
            obj.Ax = uiaxes(rg);
            obj.Ax.ButtonDownFcn = @(~,ev) obj.onClick(ev);
            xlabel(obj.Ax, "Raman shift (cm^{-1})"); ylabel(obj.Ax, "Intensity");
            obj.refresh();
            obj.setMode(mode);
        end

        function delete(obj)
            if ~isempty(obj.Fig) && isvalid(obj.Fig), delete(obj.Fig); end
        end

        function setMode(obj, mode)
            obj.Mode = string(mode);
            obj.C.mode.Value = char(obj.Mode);
            for m = obj.MODES
                obj.Parts.(m).Visible = matlab.lang.OnOffSwitchState(m == obj.Mode);
            end
            obj.Fig.Name = "Data cleaning · " + obj.MODE_NAMES(obj.MODES == obj.Mode);
            obj.redraw();
        end

        function refresh(obj)
            %REFRESH  The list of spectra, from the data now loaded.
            S = obj.Clean.App.Raw;
            if isempty(S), return, end
            names = "Spectrum " + (1:S.nSpectra);
            if ismember("Name", S.vars), names = string(S.meta.Name)'; end
            old = obj.C.list.Value;
            obj.C.list.Items = cellstr(names);
            obj.C.list.ItemsData = num2cell(1:S.nSpectra);
            if isempty(old), obj.C.list.Value = {1};
            else, obj.C.list.Value = old(cellfun(@(v) v <= S.nSpectra, old));
            end
            u = obj.Clean.lastLabel();
            obj.C.undo.Enable = matlab.lang.OnOffSwitchState(strlength(u) > 0);
            obj.C.undo.Tooltip = "Undo: " + u;
            obj.redraw();
        end
    end

    % =====================================================================
    methods (Access = private)
        function buildDelete(obj, box)
            p = uigridlayout(box, [7 2], RowSpacing=6, Padding=[0 0 0 0]);
            p.ColumnWidth = {90, '1x'};
            p.RowHeight = {24, 26, 26, 24, 26, 32, '1x'};
            p.Layout.Row = 1; p.Layout.Column = 1;
            obj.Parts.delete = p;
            l = uilabel(p, Text="Points between", FontWeight="bold"); l.Layout.Column = [1 2];
            uilabel(p, Text="From / to");
            q = uigridlayout(p, [1 2], Padding=[0 0 0 0], ColumnSpacing=4);
            obj.C.lo = uieditfield(q, "numeric", ValueChangedFcn=@(~,~) obj.redraw());
            obj.C.hi = uieditfield(q, "numeric", ValueChangedFcn=@(~,~) obj.redraw());
            obj.C.pick = uibutton(p, "state", Text="Pick on the plot", ...
                Tooltip="Then click twice on the plot: the two ends of the range", ...
                ValueChangedFcn=@(s,~) obj.armPick(s.Value));
            obj.C.pick.Layout.Column = [1 2];
            obj.C.count = uilabel(p, Text="", FontColor=[0.45 0.48 0.55]);
            obj.C.count.Layout.Column = [1 2];
            uilabel(p, Text="Do");
            obj.C.how = uidropdown(p, ...
                Items={'Bridge them with a straight line (selected spectra)', ...
                       'Cut these Raman shifts from every spectrum'}, ...
                ItemsData={'bridge', 'cut'});
            b = uibutton(p, Text="Apply", FontWeight="bold", ...
                ButtonPushedFcn=@(~,~) obj.applyDelete());
            b.Layout.Column = [1 2];
        end

        function buildCosmic(obj, box)
            p = uigridlayout(box, [6 2], RowSpacing=6, Padding=[0 0 0 0]);
            p.ColumnWidth = {110, '1x'};
            p.RowHeight = {24, 26, 26, 30, 30, '1x'};
            p.Layout.Row = 1; p.Layout.Column = 1;
            obj.Parts.cosmic = p;
            l = uilabel(p, Text="Spikes from cosmic rays", FontWeight="bold"); l.Layout.Column = [1 2];
            uilabel(p, Text="Threshold (sigma)");
            obj.C.thr = uispinner(p, Value=5, Limits=[2 50]);
            uilabel(p, Text="Widest spike (pts)");
            obj.C.width = uispinner(p, Value=3, Limits=[1 20]);
            b = uibutton(p, Text="Find spikes", ButtonPushedFcn=@(~,~) obj.runCosmic(false));
            b.Layout.Column = [1 2];
            b = uibutton(p, Text="Remove them", FontWeight="bold", ...
                ButtonPushedFcn=@(~,~) obj.runCosmic(true));
            b.Layout.Column = [1 2];
            obj.C.thr.Tooltip = "A spike is a step up and straight back down within the widest " + ...
                "spike, larger than the threshold in robust sigmas of the steps " + ...
                "(Whitaker & Hayes 2018). It is bridged like Delete points.";
            obj.C.spikes = uilabel(p, WordWrap="on", VerticalAlignment="top", ...
                FontColor=[0.45 0.48 0.55], Text="");     % what Find spikes found
            obj.C.spikes.Layout.Column = [1 2];
        end

        function buildStitch(obj, box)
            p = uigridlayout(box, [5 2], RowSpacing=6, Padding=[0 0 0 0]);
            p.ColumnWidth = {110, '1x'};
            p.RowHeight = {24, 44, 26, 30, '1x'};
            p.Layout.Row = 1; p.Layout.Column = 1;
            obj.Parts.stitch = p;
            l = uilabel(p, Text="Join overlapping windows", FontWeight="bold"); l.Layout.Column = [1 2];
            l = uilabel(p, WordWrap="on", FontColor=[0.45 0.48 0.55], Text= ...
                "Select the spectra of one condition taken in different spectral " + ...
                "windows; they are joined into one.");
            l.Layout.Column = [1 2];
            uilabel(p, Text="In the overlap");
            obj.C.overlap = uidropdown(p, ...
                Items={'scale to match', 'average', 'keep the first'}, ...
                ItemsData={'scale', 'average', 'first'});
            raman.app.ui.Theme.quiet(l, obj.C.overlap);
            b = uibutton(p, Text="Stitch", FontWeight="bold", ...
                ButtonPushedFcn=@(~,~) obj.runStitch());
            b.Layout.Column = [1 2];
            l = uilabel(p, WordWrap="on", VerticalAlignment="top", FontColor=[0.45 0.48 0.55], ...
                Text="Scale: the next window is matched to the joined one by least " + ...
                "squares over the overlap, then cross-faded across it.");
            l.Layout.Column = [1 2];
            raman.app.ui.Theme.quiet(l, obj.C.overlap);
        end

        % -----------------------------------------------------------------
        function k = selected(obj)
            v = obj.C.list.Value;
            if iscell(v), k = cell2mat(v); else, k = v; end
            k = reshape(k, 1, []);
        end

        function redraw(obj)
            ax = obj.Ax;
            if isempty(ax) || ~isvalid(ax), return, end
            cla(ax); hold(ax, "on");
            S = obj.Clean.App.Raw;
            k = obj.selected();
            if isempty(S) || isempty(k), hold(ax, "off"); return, end
            cols = lines(max(numel(k), 1));
            n = 0;
            [lo, hi] = obj.range();
            for i = 1:numel(k)
                s = S.get(k(i));
                h = plot(ax, s.x, s.y, "-", Color=cols(i,:), LineWidth=1, ...
                    DisplayName=string(obj.C.list.Items{k(i)}));
                h.PickableParts = "none";
                if obj.Mode == "delete" && hi > lo
                    in = s.x >= lo & s.x <= hi;
                    n = n + nnz(in);
                    if any(in)
                        m = plot(ax, s.x(in), s.y(in), "o", Color=[0.85 0.15 0.15], ...
                            MarkerSize=5, HandleVisibility="off");
                        m.PickableParts = "none";
                    end
                end
            end
            if obj.Mode == "delete" && hi > lo
                yl = ylim(ax);
                r = patch(ax, [lo hi hi lo], [yl(1) yl(1) yl(2) yl(2)], [0.85 0.15 0.15], ...
                    FaceAlpha=0.08, EdgeColor="none", HandleVisibility="off");
                r.PickableParts = "none";
                ylim(ax, yl);
                obj.C.count.Text = sprintf("%d point(s) in the range, in %d spectra", n, numel(k));
            elseif obj.Mode == "delete"
                obj.C.count.Text = "Pick a range on the plot, or type it.";
            end
            hold(ax, "off");
            if numel(k) > 1 && numel(k) <= 8, legend(ax, Location="best", Interpreter="none");
            else, legend(ax, "off");
            end
        end

        function [lo, hi] = range(obj)
            %RANGE  From and To, whichever way round they were typed.
            lo = min(obj.C.lo.Value, obj.C.hi.Value);
            hi = max(obj.C.lo.Value, obj.C.hi.Value);
        end

        function armPick(obj, on)
            obj.Clicks = [];
            if on
                obj.Clean.App.say("Click the two ends of the range on the plot.");
            end
        end

        function onClick(obj, ev)
            if ~obj.C.pick.Value, return, end
            obj.Clicks(end+1) = ev.IntersectionPoint(1);
            if numel(obj.Clicks) == 2
                r = sort(obj.Clicks);
                obj.C.lo.Value = r(1); obj.C.hi.Value = r(2);
                obj.C.pick.Value = false; obj.Clicks = [];
                obj.redraw();
            end
        end

        function applyDelete(obj)
            [lo, hi] = obj.range();
            if ~(hi > lo)
                uialert(obj.Fig, "Choose a range first: Pick on the plot, or type From and To.", ...
                    "No range"); return
            end
            how = string(obj.C.how.Value);
            k = obj.selected();
            if how == "bridge"
                label = sprintf("Bridged %.1f-%.1f cm-1 in %d spectra", lo, hi, numel(k));
                fcn = @(S) raman.clean.deletePoints(S, [lo hi], Spectra=k, How="bridge");
            else
                a = uiconfirm(obj.Fig, sprintf("Cut %.1f-%.1f cm-1 from every spectrum?", lo, hi), ...
                    "Cut points", Options=["Cut" "Cancel"], DefaultOption=2);
                if a ~= "Cut", return, end
                label = sprintf("Cut %.1f-%.1f cm-1 from every spectrum", lo, hi);
                fcn = @(S) raman.clean.deletePoints(S, [lo hi], How="cut");
            end
            obj.Clean.apply(label, fcn);
        end

        function runCosmic(obj, apply)
            %RUNCOSMIC  Find the spikes (and list them), or remove them.
            thr = obj.C.thr.Value; w = obj.C.width.Value; k = obj.selected();
            try
                [~, found] = raman.clean.cosmic(obj.Clean.App.Raw, Threshold=thr, Width=w, Spectra=k);
            catch ME
                uialert(obj.Fig, ME.message, "Cosmic rays"); return
            end
            if height(found) == 0
                obj.C.spikes.Text = sprintf("No spike above %g sigma in the %d spectra chosen.", thr, numel(k));
                return
            end
            where = strjoin(compose("%s at %.1f", found.Name, found.Position), "; ");
            obj.C.spikes.Text = sprintf("%d spike(s): %s", height(found), where);
            if apply
                label = sprintf("Removed %d cosmic-ray spike(s) (%g sigma, up to %d points)", ...
                    height(found), thr, w);
                obj.Clean.apply(label, @(S) raman.clean.cosmic(S, Threshold=thr, Width=w, Spectra=k));
            end
        end

        function runStitch(obj)
            k = obj.selected();
            if numel(k) < 2
                uialert(obj.Fig, "Select the spectra of one condition, taken in different windows.", ...
                    "Stitch"); return
            end
            how = string(obj.C.overlap.Value);
            label = sprintf("Stitched %d windows into one spectrum (%s)", numel(k), how);
            obj.Clean.apply(label, @(S) raman.clean.stitch(S, Groups={k}, Overlap=how));
        end
    end
end
