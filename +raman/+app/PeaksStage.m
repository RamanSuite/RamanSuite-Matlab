classdef PeaksStage < raman.app.Stage
%PEAKSSTAGE  Stage 4: plot what the final fits say about each peak.
%
%   The fits accepted with Final fit (stage 3) give every peak a centre, a
%   width, a height and an area at every temperature. This stage plots any of
%   them against temperature, or against any other variable the spectra
%   carry, and lists the numbers beside the plot. A point can be left out
%   with the Use tick; nothing is dropped automatically.
%
%   Part of the RamanApp window. The application object owns the data and the
%   shell; this owns one piece of the behaviour and reaches the rest through
%   App.
%
%   See also RamanApp, raman.app.Stage, raman.peaks.track

    properties
        TrackTools = []     % the table's toolbar
        % Which row of the tracks table each row of the on-screen table is.
        TableRows (:,1) double = []
        % The variable on the x axis before the last pick, to go back to
        % when the question that a new variable asks is cancelled.
        LastAgainst (1,1) string = "Temperature"
    end

    properties (Constant)
        % What each quantity is called on screen, and its unit.
        LABELS = struct( ...
            'Centre',   ["Raman shift (centre)" "cm⁻¹"], ...
            'FWHM',     ["FWHM (linewidth)" "cm⁻¹"], ...
            'Height',   ["Height" ""], ...
            'Area',     ["Integrated area" ""], ...
            'RelIntensity',  ["Relative intensity (÷ strongest peak)" ""], ...
            'Fraction', ["Share of the spectrum" ""], ...
            'R2',       ["R² of the fit" ""])
    end

    methods
        function obj = PeaksStage(app)
            obj@raman.app.Stage(app);
        end

        function build(obj)
            %BUILD  The Peaks workspace (GUI/UX redesign v2):
            %
            %   [ From final fits / 22 of 24 spectra       Reload final fits ]
            %   +- Plot selection ------+  +- Peak parameters and plot -----+
            %   | Peaks, Plot, Relative |  |   the plot                     |
            %   | to, Against, error    |  |                                |
            %   | bars, join points     |  |   the numbers, with Use ticks  |
            %   | Copy Export MATLAB    |  |                                |
            %   | Continue to Physics   |  |                                |
            %   +-----------------------+  +--------------------------------+
            %
            %   The accepted set is named on top, so working fits are never
            %   taken for accepted results.
            th = raman.app.ui.Theme.colors();
            outer = uigridlayout(obj.App.Panels.peaks, [2 1], Padding=[0 0 0 0], RowSpacing=8);
            outer.RowHeight = {78, '1x'};

            % ---- where the numbers come from, and what to plot: one card ----
            %   From final fits / 22 of 22 spectra     3 peaks · 22 spectra  [reload][tree][Continue]
            %   Peak [▾]  Plot [▾]  Relative to [▾]  Against [▾]   [x] error bars  [x] join
            selCard = raman.app.ui.Card(outer, "From final fits", App=obj.App, Fold="none");
            selCard.Panel.Layout.Row = 1;
            obj.App.Ctrl.trackBanner = selCard.TitleLabel;       % says which set, and how much of it
            obj.App.Ctrl.trackBanner.FontColor = th.AccentDark;
            obj.App.Ctrl.trackSummary = selCard.addLabel("No final fits yet");
            selCard.addTool("", @() obj.useFinalFits(), Icon="import", ...
                Tooltip="Reload final fits: read the set accepted with Final save in stage 3 again");
            s = uigridlayout(selCard.Body, [1 10], Padding=[10 6 10 6], ColumnSpacing=8);
            s.ColumnWidth = {'fit', '1x', 'fit', '1.2x', 'fit', '1.2x', 'fit', '1x', 'fit', 'fit'};
            s.RowHeight = {28};
            uilabel(s, Text="Peak", FontWeight="bold");
            obj.App.Ctrl.trackTerm = uidropdown(s, Items={'(none)'}, ItemsData={''}, ...
                Tooltip="One peak, or all of them together on one plot", ...
                ValueChangedFcn=@(~,~) obj.refreshTrackPlot());
            uilabel(s, Text="Plot", FontWeight="bold");
            obj.App.Ctrl.trackQty = uidropdown(s, Items={'Raman shift (centre)'}, ...
                ItemsData={'Centre'}, ValueChangedFcn=@(~,~) obj.refreshTrackPlot());
            % Divide what is plotted by a reference in the same spectrum: the
            % strongest peak there, or one peak chosen (see raman.peaks.relativeTo).
            uilabel(s, Text="Relative to", FontWeight="bold");
            obj.App.Ctrl.trackRel = uidropdown(s, Items={'nothing (absolute)'}, ...
                ItemsData={'none'}, ...
                Tooltip="Divide by the same quantity of the strongest peak in " + ...
                        "each spectrum, or of a chosen peak", ...
                ValueChangedFcn=@(~,~) obj.refreshTrackPlot());
            uilabel(s, Text="Against", FontWeight="bold");
            obj.App.Ctrl.trackX = uidropdown(s, Items={'Temperature (K)'}, ...
                ItemsData={'Temperature'}, ...
                Tooltip="What the series was measured against. A variable the " + ...
                        "file names did not give is asked for when you pick it.", ...
                ValueChangedFcn=@(src,ev) obj.onAgainst(ev));
            obj.App.Ctrl.trackErr = uicheckbox(s, Text="error bars", Value=true, ...
                ValueChangedFcn=@(~,~) obj.refreshTrackPlot());
            obj.App.Ctrl.trackJoin = uicheckbox(s, Text="join", Value=true, ...
                Tooltip="Join the points with a line", ...
                ValueChangedFcn=@(~,~) obj.refreshTrackPlot());

            % ---- the plot and the numbers behind it, side by side ----
            g = uigridlayout(outer, [1 2], Padding=[0 0 0 0], ColumnSpacing=8);
            g.Layout.Row = 2;
            g.ColumnWidth = {'1.5x', '1x'};

            % Copy, Export and Send to MATLAB sit on the table's own bar.
            % On to the temperature dependence, with this peak and quantity
            % already chosen there; nothing is fitted until Fit is pressed.
            selCard.addTool("", @() obj.App.Stages.fit.showFitTree(), Icon="tree", ...
                Tooltip="Fit tree: the final fit and its snapshot branches");
            selCard.addTool("Continue to Physics", @() obj.continueToPhysics(), ...
                Icon="arrow-right", Primary=true, ...
                Tooltip="Open Physics with the first selected peak and this " + ...
                        "quantity chosen");

            pc = raman.app.ui.Card(g, "Plot", App=obj.App, Fold="none").Body;
            pg = uigridlayout(pc, [1 1], Padding=[6 6 6 6]);
            obj.App.Ax.tracks = uiaxes(pg);
            title(obj.App.Ax.tracks, "No final fits yet");
            % The numbers behind the plot, the full height beside it; untick
            % Use to leave a point out.
            tcard = raman.app.ui.Card(g, "Peak parameters", App=obj.App, Fold="none");
            tg = uigridlayout(tcard.Body, [1 1], Padding=[0 0 0 0]);     % edge to edge
            setappdata(tg, "UserSized", true);
            obj.App.Ctrl.trackTable = raman.app.ui.HtmlTable(tg, App=obj.App, ...
                Data=table(), Card=tcard, Export=false, ...
                Empty="Final fits appear here once saved in Fit", ...
                Tooltip="Untick Use to leave a point out of the plot, the " + ...
                        "export and the stage 5 fit", ...
                CellEditCallback=@(~,ev) obj.onTrackEdit(ev));
            obj.App.Ctrl.trackTable.FitHook = @() [];
            obj.App.Ctrl.trackTable.addTool("export", "", "export", @() obj.exportTracks());
            obj.App.Ctrl.trackTable.addTool("workspace", "", "workspace", @() obj.tracksToWorkspace());
            raman.app.ui.Splitter.attach(g, "cols");
        end

        function t = selectedTerms(obj)
            %SELECTEDTERMS  The peak chosen, or every peak for "All peaks
            %   together".
            v = string(obj.App.Ctrl.trackTerm.Value);
            if any(v == "__all__")
                t = string(obj.App.Ctrl.trackTerm.ItemsData);
                t = t(t ~= "__all__");
            else
                t = v(strlength(v) > 0);
            end
            t = reshape(t, 1, []);
        end

        function continueToPhysics(obj)
            %CONTINUETOPHYSICS  The handoff: Physics opens on the Klemens tab
            %   with the peak and quantity chosen here, when they fit there.
            %   Nothing is run.
            app = obj.App;
            app.showStage("physics");
            C = app.Ctrl;
            terms = obj.selectedTerms();
            if isempty(terms) || ~isfield(C, "phTerm"), return, end
            P = app.Stages.physics;
            try
                P.Tabs.SelectedTab = P.Tabs.Children(1);
                P.onTab();
            catch
            end
            items = string(C.phTerm.ItemsData);
            if isempty(items), items = string(C.phTerm.Items); end
            if any(items == terms(1))
                C.phTerm.Value = char(terms(1));
                try P.onTermChanged(); catch, end
            end
            q = string(C.trackQty.Value);
            if any(string(C.phQty.ItemsData) == q)
                C.phQty.Value = char(q);
                try P.onQuantityChanged(); catch, end
            end
            app.say("Physics: %s", app.peakName(terms(1)));
        end

        function onShow(obj)
            %ONSHOW  Arriving here reads the final fits, if they are newer.
            % Final fit and opening a project both rebuild the parameters;
            % arriving here only has to when nothing has been built yet.
            if ~isempty(obj.App.FinalFits) && isempty(obj.App.Tracks)
                obj.useFinalFits(Quiet=true);
            end
        end

        % -----------------------------------------------------------------
        %  The data
        % -----------------------------------------------------------------

        function useFinalFits(obj, opts)
            %USEFINALFITS  Read every peak's parameters off the final fits.
            arguments
                obj
                opts.Quiet (1,1) logical = false
            end
            F = obj.App.FinalFits;
            if isempty(F)
                if ~opts.Quiet
                    uialert(obj.App.Fig, "There are no final fits yet. Fit the " + ...
                        "spectra in stage 3 and press Final fit.", "No final fits");
                end
                return
            end
            try
                obj.App.Tracks = raman.peaks.track(F);
                obj.App.applyVariables();      % values typed or read earlier
            catch ME
                if ~opts.Quiet, uialert(obj.App.Fig, ME.message, "Could not read the fits"); end
                return
            end
            obj.refreshTrackControls();
            obj.refreshTrackPlot();
            obj.updateTrackSummary();
            if ~opts.Quiet
                obj.App.say("Peak parameters from the final fits: %d peak(s), %d spectra.", ...
                    numel(obj.App.Tracks.terms), F.nFitted);
            end
        end

        function doTrack(obj)
            %DOTRACK  The parameters of the fits as they stand. With no final
            %   fits yet, the current fits are taken as final first.
            if isempty(obj.App.FinalFits)
                obj.App.FinalFits = obj.App.Stages.fit.finalSeries();
            end
            if isempty(obj.App.FinalFits)
                uialert(obj.App.Fig, "Fit the spectra first (stage 3).", "No fits");
                return
            end
            obj.useFinalFits(Quiet=true);
            obj.App.say("Peak parameters: %d peak(s) across %d spectra.", ...
                numel(obj.App.Tracks.terms), obj.App.FinalFits.nFitted);
            if obj.App.AutoSave, obj.App.saveTracksToProject(); end
        end

        function refreshTrackNames(obj)
            %REFRESHTRACKNAMES  The peak pickers, by the names you gave them.
            %   Chosen by label underneath, so renaming a peak never changes
            %   which track is which.
            if isempty(obj.App.Tracks), return, end
            lab = obj.App.Tracks.terms;
            shown = obj.App.peakName(lab);
            lb = obj.App.Ctrl.trackTerm;
            old = string(lb.Value);
            % One peak at a time, or all of them together on one plot.
            items = shown(:)'; data = lab(:)';
            if numel(lab) > 1
                items(end+1) = "All peaks together"; data(end+1) = "__all__";
            end
            lb.Items = cellstr(items); lb.ItemsData = cellstr(data);
            if ismember(old, data), lb.Value = char(old); else, lb.Value = char(data(1)); end
            dd = obj.App.Ctrl.phTerm;
            oldp = string(dd.Value);
            dd.Items = cellstr(shown); dd.ItemsData = cellstr(lab);
            if any(lab == oldp), dd.Value = char(oldp); end
        end

        function refreshTrackControls(obj)
            if isempty(obj.App.Tracks), return, end
            K = obj.App.Tracks;
            obj.refreshTrackNames();
            obj.fillRelative();
            % Quantities, by their names in the language of the physics.
            q = K.quantities;
            first = ["Centre" "FWHM" "Height" "Area" "RelIntensity"];
            q = [intersect(first, q, "stable"), ...
                 setdiff(q, first, "stable")];
            if isempty(q), q = "Centre"; end
            names = arrayfun(@(v) obj.qtyLabel(v), q);
            dd = obj.App.Ctrl.trackQty;
            old = string(dd.Value);
            dd.Items = cellstr(names); dd.ItemsData = cellstr(q);
            if any(q == old), dd.Value = char(old); else, dd.Value = char(q(1)); end
            obj.fillAgainst(K.Var);
            obj.App.physicsFullRange();
        end

        function fillAgainst(obj, prefer)
            %FILLAGAINST  The against list: what a series is measured in.
            %   Temperature, magnetic and electric field, pressure, doping,
            %   any variable you have named, then "Your own...". A variable
            %   the spectra do not carry yet is still offered, and asked for
            %   when picked (see onAgainst).
            arguments, obj, prefer (1,1) string = "", end
            [xs, labels] = obj.xVariables();
            dx = obj.App.Ctrl.trackX;
            old = string(dx.Value);
            dx.Items = cellstr([labels, "Your own variable..."]);
            dx.ItemsData = cellstr([xs, "__new__"]);
            have = obj.hasValues(xs);
            if any(xs == old) && obj.hasValues(old)
                dx.Value = char(old);
            elseif strlength(prefer) > 0 && any(xs == prefer) && obj.hasValues(prefer)
                dx.Value = char(prefer);
            elseif any(have)
                dx.Value = char(xs(find(have, 1)));
            end
            obj.LastAgainst = string(dx.Value);
        end

        function [xs, labels] = xVariables(obj)
            %XVARIABLES  What can go on the x axis, with its physics label.
            %   The built-in variables first, then yours, then any other
            %   numeric column that varies. A running index is not one.
            V = raman.util.Variables.known();
            xs = string({V.Var});
            C = obj.App.CustomVars;
            if ~isempty(C), xs = [xs, string({C.Var})]; end
            K = obj.App.Tracks;
            if ~isempty(K)
                skip = [K.quantities "Flag" "Fitted" "Converged" "AtBound" "Index" ...
                    "Use" "Excluded"];
                for c = string(K.Data.Properties.VariableNames)
                    v = K.Data.(c);
                    if ismember(c, [skip xs]) || endsWith(c, "_err") || ~isnumeric(v)
                        continue
                    end
                    if numel(unique(v(isfinite(v)))) > 1, xs(end+1) = c; end %#ok<AGROW>
                end
            end
            labels = arrayfun(@(v) raman.util.Variables.label(v, C), xs);
            % Say which ones still need values, rather than plotting nothing.
            missing = ~obj.hasValues(xs);
            labels(missing) = labels(missing) + " (not set)";
        end

        function tf = hasValues(obj, xs)
            %HASVALUES  Does the peak table carry a value of each of XS?
            tf = false(size(xs));
            K = obj.App.Tracks;
            if isempty(K), return, end
            vn = string(K.Data.Properties.VariableNames);
            for i = 1:numel(xs)
                if ismember(xs(i), vn) && isnumeric(K.Data.(xs(i)))
                    tf(i) = any(isfinite(K.Data.(xs(i))));
                end
            end
        end

        function onAgainst(obj, ev)
            %ONAGAINST  A variable picked: plot it, or first ask for it.
            v = string(ev.Value);
            if v ~= "__new__" && obj.hasValues(v)
                obj.LastAgainst = v;
                obj.refreshTrackPlot();
                return
            end
            % Not known yet: ask, and go back to what was there if the
            % question is cancelled.
            obj.App.Ctrl.trackX.Value = char(obj.LastAgainst);
            want = v; if v == "__new__", want = "custom"; end
            obj.App.defineVariable(want, @(var) obj.afterDefine(var));
        end

        function afterDefine(obj, var)
            obj.fillAgainst(var);
            if any(string(obj.App.Ctrl.trackX.ItemsData) == var)
                obj.App.Ctrl.trackX.Value = char(var);
                obj.LastAgainst = var;
            end
            obj.refreshTrackPlot();
        end

        function fillRelative(obj)
            %FILLRELATIVE  "relative to": nothing, the strongest peak in each
            %   spectrum, or any one peak, by the names given to them.
            d = obj.App.Ctrl.trackRel;
            old = string(d.Value);
            items = ["nothing (absolute)", "the strongest peak in each spectrum"];
            data = ["none", "strongest"];
            if ~isempty(obj.App.Tracks)
                t = reshape(obj.App.Tracks.terms, 1, []);
                items = [items, "peak " + reshape(obj.App.peakName(t), 1, [])];
                data = [data, t];
            end
            d.Items = cellstr(items); d.ItemsData = cellstr(data);
            if any(data == old), d.Value = char(old); end
        end

        function r = relativeRef(obj)
            r = "none";
            if isfield(obj.App.Ctrl, "trackRel") && isgraphics(obj.App.Ctrl.trackRel)
                r = string(obj.App.Ctrl.trackRel.Value);
            end
        end

        function s = refName(obj, ref)
            if ref == "strongest", s = "strongest peak";
            else, s = obj.App.peakName(ref);
            end
        end

        function s = qtyLabel(obj, q)
            %QTYLABEL  "Raman shift (centre)" for Centre, and so on.
            q = string(q);
            if isfield(obj.LABELS, q), s = obj.LABELS.(q)(1);
            else, s = "parameter " + q;
            end
        end

        function u = qtyUnit(obj, q)
            q = string(q); u = "";
            if isfield(obj.LABELS, q), u = obj.LABELS.(q)(2); end
        end

        % -----------------------------------------------------------------
        %  The plot and the table
        % -----------------------------------------------------------------

        function [x, y, e, use, rows] = series(obj, term, qty, xv)
            %SERIES  One peak's QTY against XV, sorted by XV.
            K = obj.App.Tracks;
            rows = find(K.Data.Term == term);
            % Relative to a reference in each spectrum, if one is chosen.
            [yAll, eAll] = raman.peaks.relativeTo(K.Data, qty, obj.relativeRef());
            x = K.Data.(xv)(rows); y = yAll(rows); e = eAll(rows);
            use = ~K.Excluded(rows);
            ok = isfinite(x) & isfinite(y);
            x = x(ok); y = y(ok); e = e(ok); use = use(ok); rows = rows(ok);
            [x, o] = sort(x);
            y = y(o); e = e(o); use = use(o); rows = rows(o);
        end

        function refreshTrackPlot(obj)
            ax = obj.App.Ax.tracks;
            cla(ax); legend(ax, "off");
            if isempty(obj.App.Tracks)
                title(ax, "No final fits yet"); obj.refreshTrackTable(); return
            end
            terms = obj.selectedTerms();
            qty = string(obj.App.Ctrl.trackQty.Value);
            xv = string(obj.App.Ctrl.trackX.Value);
            cols = lines(max(numel(terms), 1));
            ls = "-"; if ~obj.App.Ctrl.trackJoin.Value, ls = "none"; end
            hold(ax, "on");
            hs = gobjects(0);
            try
                for i = 1:numel(terms)
                    [x, y, e, use] = obj.series(terms(i), qty, xv);
                    c = cols(i,:);
                    if obj.App.Ctrl.trackErr.Value && any(isfinite(e(use)) & e(use) > 0)
                        ee = e(use); ee(~isfinite(ee)) = 0;
                        h = errorbar(ax, x(use), y(use), ee, Marker="o", LineStyle=ls, ...
                            Color=c, MarkerFaceColor=c, MarkerSize=6, CapSize=4, LineWidth=1.2);
                    else
                        h = plot(ax, x(use), y(use), Marker="o", LineStyle=ls, ...
                            Color=c, MarkerFaceColor=c, MarkerSize=6, LineWidth=1.2);
                    end
                    h.DisplayName = obj.App.peakName(terms(i));
                    hs(end+1) = h; %#ok<AGROW>
                    % A point left out stays visible, hollow and grey.
                    if any(~use)
                        plot(ax, x(~use), y(~use), "o", MarkerSize=6, ...
                            Color=[0.65 0.67 0.72], HandleVisibility="off");
                    end
                end
            catch ME
                hold(ax, "off"); title(ax, ME.message, Interpreter="none"); return
            end
            hold(ax, "off");
            raman.app.ui.Theme.plotGrid(ax); box(ax, "on");
            xl = raman.util.Variables.label(xv, obj.App.CustomVars);
            xlabel(ax, xl, Interpreter="none");
            yl = obj.qtyLabel(qty);
            u = obj.qtyUnit(qty);
            ref = obj.relativeRef();
            if ref ~= "none"
                yl = yl + " ÷ " + obj.refName(ref);       % a ratio: no unit
            elseif strlength(u) > 0
                yl = yl + " (" + u + ")";
            end
            ylabel(ax, yl);
            tq = obj.qtyLabel(qty);
            if ref ~= "none", tq = tq + " ÷ " + obj.refName(ref); end
            if numel(terms) > 1
                legend(ax, hs, Location="best", Interpreter="none");
                title(ax, tq + "  vs  " + raman.util.Variables.label(xv, obj.App.CustomVars), ...
                    Interpreter="none");
            else
                title(ax, obj.App.peakName(terms) + ":  " + tq, Interpreter="none");
            end
            obj.refreshTrackTable();
        end

        function refreshTrackTable(obj)
            %REFRESHTRACKTABLE  The numbers on the plot, one row per point.
            t = obj.App.Ctrl.trackTable;
            if isempty(obj.App.Tracks)
                t.Data = table(); obj.TableRows = []; return
            end
            terms = obj.selectedTerms();
            qty = string(obj.App.Ctrl.trackQty.Value);
            xv = string(obj.App.Ctrl.trackX.Value);
            U = false(0,1); P = strings(0,1); X = zeros(0,1); Y = X; E = X; R = X;
            for term = terms(:)'
                [x, y, e, use, rows] = obj.series(term, qty, xv);
                U = [U; use]; P = [P; repmat(obj.App.peakName(term), numel(x), 1)]; %#ok<AGROW>
                X = [X; x]; Y = [Y; y]; E = [E; e]; R = [R; rows]; %#ok<AGROW>
            end
            yn = char(qty); if qty == "Centre", yn = 'Shift'; end
            if obj.relativeRef() ~= "none", yn = [yn ' (relative)']; end
            if numel(terms) > 1
                D = table(U, P, X, Y, E, VariableNames={'Use', 'Peak', char(xv), yn, '±'});
            else
                % One peak: it is named in the plot's title, not on every row.
                D = table(U, X, Y, E, VariableNames={'Use', char(xv), yn, '±'});
            end
            t.Data = D;
            t.ColumnEditable = [true false(1, width(D) - 1)];
            t.ColumnWidth = [{52}, repmat({'auto'}, 1, width(D) - 1)];
            obj.TableRows = R;
        end

        function onTrackEdit(obj, ev)
            %ONTRACKEDIT  The Use tick: leave a point out, or put it back.
            if isempty(obj.App.Tracks) || isempty(ev.Indices), return, end
            if ev.Indices(2) ~= 1 || ev.Indices(1) > numel(obj.TableRows), return, end
            obj.App.Tracks.Excluded(obj.TableRows(ev.Indices(1))) = ~logical(ev.NewData);
            obj.refreshTrackPlot();
            obj.updateTrackSummary();
        end

        function excludeSelected(obj, tf)
            %EXCLUDESELECTED  For scripts: leave out (true) or use the rows
            %   of the tracks table given as indices in tf's place.
            if isempty(obj.App.Tracks), return, end
            obj.App.Tracks.Excluded(tf) = true;
            obj.refreshTrackPlot();
        end

        function includeAll(obj)
            if isempty(obj.App.Tracks), return, end
            obj.App.Tracks = obj.App.Tracks.include();
            obj.refreshTrackPlot();
            obj.updateTrackSummary();
        end

        function updateTrackSummary(obj)
            if isempty(obj.App.Tracks), return, end
            K = obj.App.Tracks;
            nSpec = 0;
            if ~isempty(K.Series), nSpec = K.Series.nFitted; end
            P = @raman.app.ui.Theme.plural;
            txt = sprintf("%d %s  ·  %d fitted %s", numel(K.terms), ...
                P(numel(K.terms), "peak", "peaks"), nSpec, P(nSpec, "spectrum", "spectra"));
            if K.nExcluded > 0
                txt = txt + sprintf("  ·  %d %s left out", K.nExcluded, ...
                    P(K.nExcluded, "point", "points"));
            end
            obj.App.Ctrl.trackSummary.Text = txt + "  ·  03 Fitting / final";
            obj.App.Ctrl.trackSummary.FontColor = [0.20 0.30 0.45];
            % The accepted set, named, with what is missing from it.
            if isfield(obj.App.Ctrl, "trackBanner") && ~isempty(K.Series)
                obj.App.Ctrl.trackBanner.Text = sprintf("From final fits  /  %d of %d spectra", ...
                    K.Series.nFitted, K.Series.nSpectra);
            end
        end

        % -----------------------------------------------------------------
        %  Out of the window
        % -----------------------------------------------------------------

        function copyTable(obj)
            D = obj.App.Ctrl.trackTable.Data;
            if isempty(D) || height(D) == 0, return, end
            D = D(D.Use, 2:end);
            % On screen one peak is named in the title; on the clipboard it
            % travels with its numbers.
            if ~ismember("Peak", string(D.Properties.VariableNames))
                t = obj.selectedTerms();
                D = addvars(D, repmat(obj.App.peakName(t(1)), height(D), 1), ...
                    Before=1, NewVariableNames="Peak");
            end
            raman.util.copyTable(D);
            obj.App.say("Copied %d rows to the clipboard.", height(D));
        end

        function exportTracks(obj)
            if isempty(obj.App.Tracks)
                uialert(obj.App.Fig, "There are no final fits to export yet.", ...
                    "Nothing to export");
                return
            end
            d = obj.App.pickFolderFor("Where should the peak parameters go?");
            if strlength(d) == 0, return, end
            try
                obj.App.Tracks.Names = obj.App.PeakNames;
                files = obj.App.Tracks.write(d, Flags=false);
            catch ME
                uialert(obj.App.Fig, ME.message, "Export failed");
                return
            end
            obj.App.say("Wrote %d file(s) to %s: every peak's parameters, and " + ...
                "one file per peak.", numel(files), d);
        end

        function tracksToWorkspace(obj)
            if isempty(obj.App.Tracks), return, end
            assignin("base", "tracks", obj.App.Tracks);
            assignin("base", "trackTable", obj.App.Tracks.Data);
            obj.App.say("Workspace: tracks, trackTable.");
        end
    end
end
