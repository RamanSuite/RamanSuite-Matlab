classdef CalibrationDialog < handle
%CALIBRATIONDIALOG  Fit the wavenumber standard, and see what it says.
%
%   The Si line measured by the spectrometer is somewhere; it is really at
%   520.7. The difference is what every spectrum's axis is out by. Measuring it
%   properly means fitting the line, and fitting a line means choosing where it
%   is, so this is a small fitting window rather than a picture: drag the
%   range across the plot, choose the lineshape, fit, look at the residual, and
%   only then take the number.
%
%       d = raman.app.ui.CalibrationDialog(app, correctStage);
%       d.show();
%
%   USE THIS OFFSET writes the shift into the correction pipeline. SAVE writes
%   the fitted parameters, the curve behind the plot and the figure into
%   02 Data Corrected/calibration, beside the folders every other step of the
%   pipeline writes, so the calibration is evidence in the project rather
%   than a number somebody remembers typing.
%
%   See also raman.correct.calibrateAxis, raman.app.CorrectStage

    properties
        App                     % the RamanApp
        Stage                   % the raman.app.CorrectStage this belongs to
        Fig                     % the dialog window
        Ax                      % the standard and the fit
        ResAx                   % the residual
        Ctrl = struct()         % lo, hi, pick, shape, known, summary
        Info = []               % the result as tiles (raman.app.ui.InfoPanel)
        Cal                     % the last calibration computed here
        Problem (1,1) string = ""   % why the last fit failed, if it did
    end

    properties (Constant)
        KEY = "calStandard"     % the range picker registers under this name
    end

    methods
        function obj = CalibrationDialog(app, stage)
            obj.App = app;
            obj.Stage = stage;
        end

        function show(obj)
            %SHOW  Open the window, or bring it forward if it is already open.
            if ~isempty(obj.Fig) && isgraphics(obj.Fig)
                figure(obj.Fig); return
            end
            si = obj.standard();
            if isempty(si)
                uialert(obj.App.Fig, "Pick the measured standard first: the " + ...
                    "Si spectrum from the spectrometer, next to 'standard'.", ...
                    "No standard");
                return
            end

            th = raman.app.ui.Theme.colors();
            obj.Fig = raman.app.ui.window(Name="Fit the wavenumber standard", ...
                Position=RamanApp.fitToScreen([1000 660]), Color=th.Workspace);
            raman.app.ui.Theme.claim(obj.Fig);
            obj.Fig.CloseRequestFcn = @(~,~) obj.close();
            % Cards, as everywhere else: the settings and the result on the
            % left, the line and its residual on the right; what to do with
            % the answer along the foot.
            outer = uigridlayout(obj.Fig, [2 1], RowSpacing=8, Padding=[10 10 10 10], ...
                BackgroundColor=th.Workspace);
            outer.RowHeight = {'1x', 34};
            g = uigridlayout(outer, [1 2], ColumnSpacing=8, Padding=[0 0 0 0], ...
                BackgroundColor=th.Workspace);
            g.ColumnWidth = {300, '1x'};
            left = uigridlayout(g, [2 1], RowSpacing=8, Padding=[0 0 0 0], ...
                BackgroundColor=th.Workspace);
            left.RowHeight = {210, '1x'};

            % ---- settings ----
            setCard = raman.app.ui.Card(left, "Settings", App=obj.App, Undock=false, Fold="none");
            s = uigridlayout(setCard.Body, [5 4], RowSpacing=8, ColumnSpacing=6, ...
                Padding=[12 10 12 10]);
            s.RowHeight = {26, 26, 26, 26, '1x'};
            s.ColumnWidth = {56, '1x', '1x', 'fit'};
            uilabel(s, Text="Range", FontWeight="bold");
            obj.Ctrl.lo = uieditfield(s, "numeric", Value=0, ...
                ValueChangedFcn=@(~,~) obj.onRange());
            obj.Ctrl.hi = uieditfield(s, "numeric", Value=0, ...
                ValueChangedFcn=@(~,~) obj.onRange());
            obj.Ctrl.pick = uibutton(s, "state", Text="Pick", ...
                Tooltip="Shows the whole standard; drag across it to set the " + ...
                        "range the line is fitted over", ...
                ValueChangedFcn=@(src,~) obj.onPick(src.Value));
            b = uibutton(s, Text="Auto range", ...
                Tooltip="A window around the tallest point of the standard", ...
                ButtonPushedFcn=@(~,~) obj.autoRange());
            b.Layout.Row = 2; b.Layout.Column = [2 4];
            l = uilabel(s, Text="Shape", FontWeight="bold"); l.Layout.Row = 3; l.Layout.Column = 1;
            obj.Ctrl.shape = uidropdown(s, ...
                Items=cellstr(raman.app.CorrectStage.CAL_SHAPES), ...
                Value=char(obj.Stage.App.Ctrl.calShape.Value), ...
                ValueChangedFcn=@(~,~) obj.fit());
            obj.Ctrl.shape.Layout.Row = 3; obj.Ctrl.shape.Layout.Column = [2 4];
            l = uilabel(s, Text="Known", FontWeight="bold"); l.Layout.Row = 4; l.Layout.Column = 1;
            obj.Ctrl.known = uieditfield(s, "numeric", ...
                Value=obj.App.Ctrl.knownLine.Value, ...
                Tooltip="Where the line really is: 520.7 for Si", ...
                ValueChangedFcn=@(~,~) obj.fit());
            obj.Ctrl.known.Layout.Row = 4; obj.Ctrl.known.Layout.Column = 2;
            l = uilabel(s, Text="cm⁻¹", FontColor=th.Muted); l.Layout.Row = 4; l.Layout.Column = 3;
            setCard.addTool("Fit", @() obj.fit(), Icon="run", Primary=true, ...
                Tooltip="Fit the line over this range");

            % ---- the result, as tiles ----
            resCard = raman.app.ui.Card(left, "Result", App=obj.App, Undock=false, Fold="none");
            rg = uigridlayout(resCard.Body, [1 1], Padding=[10 8 10 8]);
            obj.Info = raman.app.ui.InfoPanel(rg);
            % The read-outs as text: what scripts and tests read; the tiles
            % show the same.
            keep = uigridlayout(rg, [1 5], Visible="off"); keep.Layout.Row = 1;
            obj.Ctrl.rCentre = uilabel(keep, Text="--"); obj.Ctrl.rWidth = uilabel(keep, Text="--");
            obj.Ctrl.rShift = uilabel(keep, Text="--"); obj.Ctrl.rR2 = uilabel(keep, Text="--");
            obj.Ctrl.summary = uilabel(keep, Text="");

            % ---- the line and its residual ----
            plotCard = raman.app.ui.Card(g, "Standard and fit", App=obj.App);
            pg = uigridlayout(plotCard.Body, [2 1], RowSpacing=2, Padding=[6 4 6 6]);
            pg.RowHeight = {'1x', 120};
            obj.Ax = uiaxes(pg); obj.Ax.Layout.Row = 1;
            obj.ResAx = uiaxes(pg); obj.ResAx.Layout.Row = 2;
            ylabel(obj.ResAx, "residual");
            obj.Ax.ButtonDownFcn = @(~,ev) obj.onAxesClick(ev);
            raman.app.ui.Splitter.attach(g, "cols");

            % ---- what to do with it ----
            b = uigridlayout(outer, [1 5], Padding=[0 0 0 0], ColumnSpacing=8, ...
                BackgroundColor=th.Workspace);
            b.ColumnWidth = {90, '1x', 'fit', 'fit', 'fit'};
            uibutton(b, Text="Close", ButtonPushedFcn=@(~,~) obj.close());
            uilabel(b, Text="");
            uibutton(b, Text="To the workspace", Icon=raman.app.ui.Theme.icon("workspace", "ink"), ...
                Tooltip="siCal (and siFit) into the MATLAB workspace", ...
                ButtonPushedFcn=@(~,~) obj.toWorkspace());
            uibutton(b, Text="Save to the project", ...
                Tooltip="Parameters, the curve behind the plot and the figure, " + ...
                        "into 02 Data Corrected/calibration", ...
                ButtonPushedFcn=@(~,~) obj.saveToProject());
            uibutton(b, Text="Use this offset", FontWeight="bold", ...
                Tooltip="Put the shift this fit implies into the correction " + ...
                        "pipeline", ...
                ButtonPushedFcn=@(~,~) obj.useOffset());

            obj.App.RangeUI.attachRange(obj.KEY, obj.Ax, ...
                obj.Ctrl.lo, obj.Ctrl.hi, obj.Ctrl.pick, ...
                @() obj.onRange(), Figure=obj.Fig);

            % Start on the window the pipeline would have used, so pressing Fit
            % straight away gives the same answer as not opening this at all.
            obj.setRange(obj.Stage.CalRange);
            obj.fit();
            raman.app.ui.Theme.apply(obj.Fig);
        end

        function onPick(obj, on)
            %ONPICK  Picking needs the whole standard on screen to drag across;
            %   once the range is set, the plot closes in on it again.
            obj.App.armRangePick(obj.KEY, on);
            obj.draw();
        end

        function close(obj)
            obj.App.RangeUI.detachRange(obj.KEY);
            if ~isempty(obj.Fig) && isgraphics(obj.Fig), delete(obj.Fig); end
            obj.Fig = [];
        end

        function tf = isOpen(obj)
            tf = ~isempty(obj.Fig) && isgraphics(obj.Fig);
        end

        % -----------------------------------------------------------------
        %  The range
        % -----------------------------------------------------------------

        function setRange(obj, r)
            si = obj.standard();
            if isempty(si), return, end
            if isempty(r) || numel(r) ~= 2 || ~all(isfinite(r)) || r(2) <= r(1)
                known = obj.knownValue();
                r = [known-15, known+15];
            end
            r(1) = max(r(1), si.xRange(1));
            r(2) = min(r(2), si.xRange(2));
            if r(2) <= r(1), r = si.xRange; end
            obj.Ctrl.lo.Value = r(1);
            obj.Ctrl.hi.Value = r(2);
            obj.Stage.CalRange = r;
        end

        function r = range(obj)
            r = [obj.Ctrl.lo.Value obj.Ctrl.hi.Value];
            si = obj.standard();
            if r(2) <= r(1) && ~isempty(si), r = si.xRange; end
        end

        function autoRange(obj)
            %AUTORANGE  A window around the line, wherever it actually is.
            %   Around the tallest point rather than around the known
            %   position: a spectrometer far enough out to need calibrating is
            %   far enough out to put its line outside a window centred on
            %   where the line is supposed to be.
            si = obj.standard();
            if isempty(si), return, end
            [~, i] = max(si.y);
            obj.setRange(si.x(i) + [-15 15]);
            obj.fit();
        end

        function onRange(obj)
            obj.Stage.CalRange = obj.range();
            obj.fit();
        end

        function onAxesClick(obj, ev)
            if obj.App.rangePickArmed(obj.KEY)
                obj.App.RangeUI.beginRangePick(obj.KEY, ev);
            end
        end

        % -----------------------------------------------------------------
        %  The fit
        % -----------------------------------------------------------------

        function cal = fit(obj)
            %FIT  Fit the line over the chosen range and draw what happened.
            cal = [];
            si = obj.standard();
            if isempty(si) || ~obj.isOpen(), return, end
            known = obj.knownValue();
            shape = string(obj.Ctrl.shape.Value);
            r = obj.range();
            try
                [~, cal] = raman.correct.calibrateAxis(si, Reference=si, ...
                    Known=known, Method=shape, Window=r, ...
                    Params=obj.Stage.CalParams);
            catch ME
                % Nothing from the last range is kept: the plot shows the
                % range now chosen, and says why it could not be fitted.
                obj.Cal = [];
                obj.Problem = string(ME.message);
                obj.Ctrl.summary.Text = ME.message;
                obj.draw();
                return
            end
            cal.shape = shape;
            cal.range = r;
            cal.standard = obj.standardName();
            obj.Cal = cal;
            obj.Problem = "";
            obj.Stage.Cal = cal;
            obj.draw();
        end

        function draw(obj)
            %DRAW  The standard over the range now chosen: only that range,
            %   shaded outside it once, and the fit, when there is one.
            if ~obj.isOpen(), return, end
            si = obj.standard();
            if isempty(si), return, end
            cal = obj.Cal;
            R = obj.fitResult();
            r = obj.range();

            ax = obj.Ax; rax = obj.ResAx;
            cla(ax); cla(rax);
            % Anything an older version of this window left hidden from cla.
            delete(findall(ax, "Tag", "calShade"));
            ax.XLimMode = "auto"; ax.YLimMode = "auto";
            hold(ax, "on"); hold(rax, "on");
            % The fitted range with a little room either side, unless a new
            % range is being picked, which needs the whole standard to drag on.
            picking = isfield(obj.Ctrl, "pick") && isgraphics(obj.Ctrl.pick) && ...
                obj.Ctrl.pick.Value;
            if picking
                xl = [min(si.x) max(si.x)];
            else
                pad = 0.10 * diff(r);
                xl = [max(min(si.x), r(1) - pad), min(max(si.x), r(2) + pad)];
                if ~(xl(2) > xl(1)), xl = [min(si.x) max(si.x)]; end
            end

            % Drawn here rather than by Result.plot, which sizes its shading to
            % the axes limits as they are when it draws: widening them
            % afterwards to show the whole standard would leave the shading
            % marking a region the fit never used.
            h = plot(ax, si.x, si.y, "-", Color=[0.62 0.65 0.70], LineWidth=0.5);
            h.HitTest = "off";
            k = si.x >= r(1) & si.x <= r(2);
            h = plot(ax, si.x(k), si.y(k), "o", MarkerSize=3, ...
                MarkerEdgeColor=[0.40 0.42 0.48], LineWidth=0.5);
            h.HitTest = "off";
            if ~isempty(R)
                xf = linspace(min(R.x), max(R.x), 4*numel(R.x))';
                Yt = R.Model.evalTerms(R.P, xf);
                cmap = lines(max(size(Yt,2), 2));
                for j = 1:size(Yt,2)
                    plot(ax, xf, Yt(:,j), "--", LineWidth=1.0, Color=cmap(j,:), ...
                        HitTest="off");
                end
                plot(ax, xf, sum(Yt,2), "-", LineWidth=1.6, Color=[0.80 0.15 0.15], ...
                    HitTest="off");
                plot(rax, R.x, R.Residual, "-", Color=[0.20 0.34 0.60]);
                yline(rax, 0, "-", Color=[0.75 0.75 0.80]);
            end

            % Limits first, then the shading, so what is shaded is what was
            % actually left out of the fit. The y range follows what is on
            % screen, not the whole spectrum.
            xlim(ax, xl); xlim(rax, xl);
            v = si.y(si.x >= xl(1) & si.x <= xl(2));
            if ~isempty(v) && all(isfinite([min(v) max(v)])) && max(v) > min(v)
                yl = [min(v), max(v)] + [-0.05 0.08] * (max(v) - min(v));
            else
                yl = ylim(ax);
            end
            obj.shade(xl(1), r(1), yl);
            obj.shade(r(2), xl(2), yl);
            ylim(ax, yl);
            xlabel(ax, raman.figures.xLabel(si.xUnit));
            ylabel(ax, "Intensity");
            ylabel(rax, "residual");
            if isempty(cal)
                hold(ax, "off"); hold(rax, "off");
                for c = ["rCentre" "rWidth" "rShift" "rR2"], obj.Ctrl.(c).Text = "--"; end
                msg = obj.Problem;
                if strlength(msg) == 0, msg = "No fit over this range."; end
                title(ax, msg, Interpreter="none", Color=[0.7 0.2 0.15]);
                obj.showResult(msg);
                return
            end
            xline(ax, cal.found, "-", sprintf("found %.3f", cal.found), ...
                Color=[0.20 0.34 0.60], LineWidth=1.2, HitTest="off", ...
                LabelVerticalAlignment="top", LabelHorizontalAlignment="left");
            xline(ax, cal.known, "--", sprintf("known %.4g", cal.known), ...
                Color=[0.65 0.25 0.25], LineWidth=1.2, HitTest="off", ...
                LabelVerticalAlignment="bottom");
            hold(ax, "off"); hold(rax, "off");
            title(ax, obj.standardName(), Interpreter="none", Color=[0.15 0.15 0.15]);

            obj.Ctrl.summary.Text = obj.summaryText();
            obj.Ctrl.rCentre.Text = sprintf("%.3f%s cm⁻¹", cal.found, ...
                strrep(obj.Stage.plusMinus(cal.error), "+-", "±"));
            w = NaN;
            if ~isempty(R), w = obj.widthOf(R); end
            if isfinite(w)
                obj.Ctrl.rWidth.Text = sprintf("%.3f cm⁻¹", w);
            else
                obj.Ctrl.rWidth.Text = "--";
            end
            obj.Ctrl.rShift.Text = sprintf("%+.3f cm⁻¹", cal.offset);
            if ~isempty(R)
                obj.Ctrl.rR2.Text = sprintf("%.5f", R.GOF.R2);
            else
                obj.Ctrl.rR2.Text = "no fit";
            end
            obj.showResult("");
        end

        function showResult(obj, problem)
            %SHOWRESULT  The read-outs as tiles: where the line is, how wide,
            %   how far every axis moves, how well it fitted.
            if isempty(obj.Info) || ~isvalid(obj.Info), return, end
            I = @raman.app.ui.InfoPanel.item;
            C = obj.Ctrl;
            if strlength(problem) > 0
                obj.Info.update(raman.app.ui.InfoPanel.section("Result", [], Note=problem));
                return
            end
            r2 = obj.Ctrl.rR2.Text; k = "";
            v = str2double(r2);
            if isfinite(v), if v >= 0.99, k = "good"; elseif v < 0.95, k = "warn"; end, end
            num = @(t) strtrim(erase(string(t), " cm⁻¹"));
            cen = num(C.rCentre.Text);
            obj.Info.update(raman.app.ui.InfoPanel.section("", [ ...
                I("Centre (cm⁻¹)", extractBefore(cen + " ", " "), "accent", cen), ...
                I("FWHM (cm⁻¹)", num(C.rWidth.Text)), ...
                I("Axis shift (cm⁻¹)", num(C.rShift.Text), "accent"), I("R²", r2, k)], Cols=2, ...
                Note=sprintf("Known %.4g: every spectrum's axis moves by %s.", ...
                    obj.knownValue(), C.rShift.Text)));
        end

        function txt = summaryText(obj)
            cal = obj.Cal;
            R = obj.fitResult();
            bits = sprintf("%s over [%.4g %.4g]:  centre %.3f%s cm^-1", ...
                cal.shape, cal.range(1), cal.range(2), cal.found, ...
                obj.Stage.plusMinus(cal.error));
            if ~isempty(R)
                w = obj.widthOf(R);
                if isfinite(w), bits = bits + sprintf(",  FWHM %.3f", w); end
                bits = bits + sprintf(",  R^2 %.5f", R.GOF.R2);
            else
                bits = bits + "   (no lineshape fitted: this is the highest " + ...
                    "point, so it is only as good as the pixel spacing)";
            end
            txt = bits + newline + sprintf( ...
                "Known %.4g, so every spectrum's axis moves by %+.3f cm^-1.", ...
                cal.known, cal.offset);
        end

        % -----------------------------------------------------------------
        %  What to do with it
        % -----------------------------------------------------------------

        function useOffset(obj)
            if isempty(obj.Cal)
                uialert(obj.Fig, "Fit the line first.", "Nothing to use");
                return
            end
            obj.App.Ctrl.calOffset.Value = obj.Cal.offset;
            obj.App.Ctrl.useCal.Value = true;
            obj.App.Ctrl.calShape.Value = char(obj.Cal.shape);
            obj.App.Ctrl.knownLine.Value = obj.Cal.known;
            obj.App.say("Offset %+.3f cm^-1 from the standard; it is applied " + ...
                "when the pipeline is run.", obj.Cal.offset);
        end

        function files = saveToProject(obj)
            %SAVETOPROJECT  The parameters, the curve and the figure.
            files = string.empty(1,0);
            if isempty(obj.Cal)
                uialert(obj.Fig, "Fit the line first.", "Nothing to save");
                return
            end
            if isempty(obj.App.Project)
                uialert(obj.Fig, "There is no project yet. File > New project " + ...
                    "chooses the folder everything is written to.", "No project");
                return
            end
            key = "corrected.calibration";
            if ~obj.App.IO.readyToSave(key, "The calibration folder"), return, end
            folder = obj.App.Project.folder(key);
            base = raman.project.Project.safeName(obj.standardName() + " calibration");
            R = obj.fitResult();

            % The numbers first: a figure whose numbers cannot be recovered is
            % not evidence of anything.
            if ~isempty(R)
                pf = fullfile(folder, base + " parameters.csv");
                writetable(R.paramTable(), pf);
                files(end+1) = string(pf);
            end
            curve = obj.curveTable();
            cf = fullfile(folder, base + " curve.csv");
            writetable(curve, cf);
            files(end+1) = string(cf);

            % Then the picture, drawn again in an ordinary figure so it exports
            % at print resolution rather than at whatever the screen is.
            try
                files = [files obj.exportFigure(fullfile(folder, base))];
            catch ME
                obj.App.say("The calibration figure could not be written: %s", ...
                    ME.message);
            end

            obj.App.Project.saveSettings(key, obj.settingsStruct());
            obj.App.wrote(folder, "Calibration saved: %s, %s and the figure.", ...
                base + " parameters.csv", base + " curve.csv");
        end

        function toWorkspace(obj)
            if isempty(obj.Cal), return, end
            assignin("base", "siCal", obj.Cal);
            R = obj.fitResult();
            if ~isempty(R)
                assignin("base", "siFit", R);
                obj.App.say("Workspace: siCal, siFit.");
            else
                obj.App.say("Workspace: siCal.");
            end
        end
    end

    methods (Access = private)
        function si = standard(obj)
            si = obj.App.Refs.si;
        end

        function n = standardName(obj)
            n = string(obj.App.Ctrl.siFile.Value);
            if strlength(n) == 0
                si = obj.standard();
                if ~isempty(si) && strlength(si.name) > 0, n = si.name; end
            end
            if strlength(n) == 0, n = "standard"; end
            [~, b] = fileparts(n);
            if strlength(b) > 0, n = b; end
        end

        function v = knownValue(obj)
            if isfield(obj.Ctrl, "known") && isgraphics(obj.Ctrl.known)
                v = obj.Ctrl.known.Value;
            else
                v = obj.App.Ctrl.knownLine.Value;
            end
            if ~isfinite(v) || v <= 0, v = 520.7; end
        end

        function R = fitResult(obj)
            R = [];
            if isempty(obj.Cal) || isempty(obj.Cal.fit), return, end
            R = obj.Cal.fit{1};
        end

        function shade(obj, a, b, yl)
            % Visible to cla, so each redraw replaces the shading rather than
            % adding another layer over the last range's.
            if ~(b > a), return, end
            patch(obj.Ax, XData=[a a b b], YData=yl([1 2 2 1]), ...
                FaceColor=[0.42 0.45 0.52], FaceAlpha=0.11, EdgeColor="none", ...
                PickableParts="none", Tag="calShade");
        end

        function w = widthOf(~, R)
            %WIDTHOF  The fitted FWHM, whatever the lineshape calls it.
            %   Measured off the fitted curve rather than read from a
            %   parameter: a Voigt has two widths and neither of them is the
            %   FWHM, so a parameter would be the wrong number to show.
            w = NaN;
            try
                T = R.peakTable();
                if height(T) > 0, w = T.FWHM(1); end
            catch
                % a model with no peak term has no width to report
            end
        end

        function T = curveTable(obj)
            %CURVETABLE  The numbers behind the plot: data, fit, residual.
            R = obj.fitResult();
            si = obj.standard();
            if isempty(R)
                k = si.x >= obj.Cal.range(1) & si.x <= obj.Cal.range(2);
                T = table(si.x(k), si.y(k), VariableNames=["x" "y"]);
                return
            end
            T = table(R.x, R.y, R.yFit, R.Residual, ...
                VariableNames=["x" "y" "fit" "residual"]);
            Tx = R.Model.evalTerms(R.P, R.x);
            for j = 1:numel(R.Model.labels)
                T.(matlab.lang.makeValidName(R.Model.labels(j))) = Tx(:,j);
            end
        end

        function files = exportFigure(obj, base)
            %EXPORTFIGURE  The fit as a file, drawn in an ordinary figure.
            R = obj.fitResult();
            f = figure(Color="w", Visible="off", Position=[100 100 900 620]);
            raman.app.ui.Theme.claim(f, "light");
            closer = onCleanup(@() close(f));
            if ~isempty(R)
                tl = tiledlayout(f, 4, 1, TileSpacing="tight", Padding="compact");
                ax = nexttile(tl, 1, [3 1]);
                rax = nexttile(tl, 4);
                R.plot(Axes=ax, ResidualAxes=rax, Title="");
            else
                ax = axes(f);
                si = obj.standard();
                plot(ax, si.x, si.y, "-");
                xlim(ax, obj.Cal.range);
            end
            hold(ax, "on");
            xline(ax, obj.Cal.found, "-", sprintf("found %.3f", obj.Cal.found), ...
                Color=[0.20 0.34 0.60], LineWidth=1.2);
            xline(ax, obj.Cal.known, "--", sprintf("known %.4g", obj.Cal.known), ...
                Color=[0.65 0.25 0.25], LineWidth=1.2);
            xlabel(ax, "Raman shift  (cm^{-1})");
            ylabel(ax, "Intensity");
            title(ax, sprintf("%s · %s, centre %.3f, offset %+.3f cm^{-1}", ...
                obj.standardName(), obj.Cal.shape, obj.Cal.found, obj.Cal.offset), ...
                Interpreter="none");
            files = raman.figures.export(f, base, Formats="png", ...
                Resolution=300, Notes=obj.summaryText());
        end

        function s = settingsStruct(obj)
            cal = obj.Cal;
            R = obj.fitResult();
            s = struct( ...
                'Standard', obj.standardName(), ...
                'Shape', cal.shape, ...
                'KnownLine', cal.known, ...
                'FoundAt', cal.found, ...
                'Offset', cal.offset, ...
                'FitRangeLo', cal.range(1), ...
                'FitRangeHi', cal.range(2));
            if ~isempty(cal.error) && isfinite(cal.error)
                s.FoundError = cal.error;
            end
            if ~isempty(R)
                s.FitR2 = R.GOF.R2;
                s.FitRMSE = R.GOF.RMSE;
                w = obj.widthOf(R);
                if isfinite(w), s.FWHM = w; end
            else
                s.Fitted = false;
            end
        end
    end
end
