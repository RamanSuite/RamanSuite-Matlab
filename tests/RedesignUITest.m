classdef RedesignUITest < matlab.uitest.TestCase
%REDESIGNUITEST  The redesigned window, driven the way a person drives it.
%
%   MATLAB's App Testing Framework presses, types, chooses and drags on the
%   real controls of a visible window: through the same events a mouse and
%   keyboard raise, so this checks the interface itself, not only the code
%   behind it.
%
%       results = runtests("RedesignUITest")
%
%   Covers the common shell (stage rail, header, status bar) and the Fit
%   workspace (source row, tabs, pinned actions, parameter grids, the plot).
%
%   See also test_feedback, test_fit_app

    properties
        App
        Data        % a folder of synthetic spectra
        Truth       % the model they were made from
    end

    methods (TestClassSetup)
        function makeData(tc)
            tc.Data = fullfile(tempdir, "ramansuite_uitest_data");
            if isfolder(tc.Data), rmdir(tc.Data, "s"); end
            mkdir(tc.Data);
            M = raman.fit.Model() ...
                .add("lorentzian", P0=[150 1200 12]).add("lorentzian", P0=[300 2500 8]) ...
                .add("linear", P0=[400 -0.2]);
            tc.Truth = M;
            x = (80:0.5:420)';
            rs = RandStream("mt19937ar", Seed=7);
            for T = [10 100 200 300]
                Mt = M.setParam("lorentzian2.xc", Value=300 - 0.01*T);
                y = Mt.eval(Mt.start(), x) + 10*randn(rs, size(x));
                writematrix([x y], fullfile(tc.Data, sprintf("Sample_633nm_%dK.txt", T)), ...
                    Delimiter="tab", FileType="text");
            end
            tc.addTeardown(@() rmdir(tc.Data, "s"));
        end
    end

    methods (TestMethodSetup)
        function openApp(tc)
            tc.App = RamanApp;
            tc.App.AutoSave = false;
            tc.addTeardown(@() delete(tc.App));
            % Load the folder as a person would: type it, press Scan.
            tc.App.Rail.click("data");
            drawnow
            tc.type(tc.App.Ctrl.folder, char(tc.Data));
            tc.press(tc.button(tc.App.Panels.data, "Scan folder"));
            tc.assertEqual(tc.App.Raw.nSpectra, 4);
        end
    end

    methods (Test)
        function railShowsEveryStageWithItsTitle(tc)
            names = ["Data" "Correct" "Fit" "Peaks" "Physics" "Figures" "Report"];
            for k = 1:numel(names)
                st = tc.App.StageOrder(k);
                tc.App.Rail.click(st);
                tc.verifyEqual(string(tc.App.Ctrl.stageTitle.Text), names(k));
                tc.verifyEqual(string(tc.App.Panels.(st).Visible), "on");
                tc.verifyEqual(tc.App.Rail.Selected, st);
                tc.verifyNotEmpty(tc.App.Rail.Items(k).icon, names(k) + " has its icon");
            end
        end

        function headerSaysWhatIsLoaded(tc)
            crumb = string(tc.App.Ctrl.stageCrumb.Text);
            tc.verifySubstring(crumb, "4 spectra");
            tc.verifySubstring(crumb, "Temperature series");
            tc.verifySubstring(string(tc.App.Fig.Name), "RamanSuite " + tc.App.Version);
        end

        function fitTabsHoldTheRunSettings(tc)
            tc.App.Rail.click("fit");
            C = tc.App.Ctrl;
            tabs = C.fitTabs.Children;
            tc.verifyEqual(string({tabs.Title}), ...
                ["Model" "Fit options" "Batch" "Results" "Snapshots"]);
            % A setting changed in Fit options shows in the Model tab's summary.
            tc.choose(tabs(2));
            tc.choose(C.fitWeights, "poisson");
            tc.verifySubstring(string(C.runSummary.Text), "Weights: poisson");
            tc.press(C.autoRefine);                       % untick refine
            tc.verifySubstring(string(C.runSummary.Text), "Refine: off");
            % The Batch tab says what Fit all will do before it does it.
            tc.choose(tabs(3));
            tc.choose(C.fitSeed, "model");
            tc.verifySubstring(string(C.batchSummary.Text), "4 spectra");
            tc.verifySubstring(string(C.batchSummary.Text), "Seed: model");
        end

        function buildAndFitFromThePinnedRow(tc)
            tc.App.Rail.click("fit");
            C = tc.App.Ctrl;
            tc.choose(C.fitSource, C.fitSource.Items{1});
            % Two peaks placed by clicking on the plot, a line from the list.
            tc.press(C.clickSeed);
            tc.verifyFalse(C.dragPeaks.Value, "click-to-add takes over from dragging");
            ax = tc.App.Ax.fit;
            tc.press(ax, [151 1300]);
            tc.press(ax, [299 2500]);
            tc.press(C.clickSeed);
            tc.choose(C.bgList, "linear");
            tc.press(tc.button(tc.App.Panels.fit, "Add background"));
            M = tc.App.Model;
            tc.verifyEqual(M.nTerms, 3);
            tc.verifyEqual(sum(M.kindMask("peak")), 2);
            % Both grids show their rows, all nine columns.
            tc.verifyEqual(size(C.paramTable.Data, 2), 9);
            tc.verifyEqual(size(C.paramTable.Data, 1), 6);
            tc.verifyEqual(size(C.bgTable.Data, 1), 2);
            % Fit from the pinned row.
            tc.press(tc.button(tc.App.Panels.fit, "Fit spectrum   F5"));
            R = tc.App.FitResult;
            tc.assertNotEmpty(R);
            tc.verifyGreaterThan(R.GOF.R2, 0.99);
            tc.verifySubstring(string(C.fitSummary.Text), "R²");
            tc.verifyEqual(string(C.fitDetails.Enable), "on");
        end

        function fitThisPeakFromTheParameterHeader(tc)
            tc.App.Rail.click("fit");
            M = tc.Truth.setParam("lorentzian2.xc", Value=305) ...
                .setParam("lorentzian2.A", Value=1500);
            tc.App.Model = M;
            tc.App.refreshParamTable();
            % Select the second peak's row in the grid, then fit it alone.
            C = tc.App.Ctrl;
            tc.choose(C.paramTable, [4 3]);              % lorentzian2.xc
            tc.verifySubstring(string(C.selTermNote.Text), "lorentzian2");
            tc.press(tc.button(tc.App.Panels.fit, "Fit this peak"));
            P = tc.App.Model.Terms(2).P0;
            tc.verifyLessThan(abs(P(1) - 299.9), 0.5, "centre back where the data say");
            tc.verifyLessThan(abs(P(2) / 2500 - 1), 0.1, "height back where the data say");
            tc.verifyEqual(tc.App.Model.Terms(1).P0, tc.Truth.Terms(1).P0, ...
                "the other peak is untouched");
        end

        function dragAPeakSideways(tc)
            tc.App.Rail.click("fit");
            M = tc.Truth.setParam("lorentzian1.xc", Lower=147, Upper=153);
            tc.App.Model = M;
            tc.App.refreshParamTable(); tc.App.refreshFitPlot();
            ax = tc.App.Ax.fit;
            tc.verifyTrue(tc.App.Ctrl.dragPeaks.Value);
            % Grab the first peak at its apex and drag it 30 cm-1 to the right.
            Yd = tc.App.Model.evalTerms(tc.App.Model.start(), 150);
            y0 = Yd(1) + Yd(3);                         % drawn on the background
            tc.drag(ax, [150 y0], [180 y0]);
            T = tc.App.Model.Terms(1);
            tc.verifyGreaterThan(T.P0(1), 165, "the peak moved right");
            tc.verifyGreaterThanOrEqual(T.Upper(1), T.P0(1), "its bounds went with it");
        end

        function undockAndDockKeepBothGrids(tc)
            tc.App.Rail.click("fit");
            C = tc.App.Ctrl;
            tc.press(C.undockBtn);
            tc.verifyNotEqual(ancestor(C.paramTable, "figure"), tc.App.Fig);
            tc.press(tc.App.Ctrl.undockedNote);          % made by Undock
            tc.verifyEqual(ancestor(C.paramTable, "figure"), tc.App.Fig);
            tc.verifyEqual(ancestor(C.bgTable, "figure"), tc.App.Fig);
            tc.verifyEqual(C.bgTable.Layout.Column, 2);
        end

        function correctOpensOneStepAtATime(tc)
            tc.App.Rail.click("correct");
            S = tc.App.Stages.correct;
            C = tc.App.Ctrl;
            S.SeqList.click("filter");
            tc.verifyEqual(string(S.Cards.filter.Panel.Visible), "on");
            tc.verifyEqual(string(S.Cards.dark.Panel.Visible), "off");
            tc.verifySubstring(string(C.stepWrites.Text), "03 filter corrected");
            tc.verifySubstring(string(C.stepWrites.Tooltip), "corrected.filter");
            % Every filter control is still there, in its settings.
            for f = ["whiteFile" "whiteDarkFile" "wdMethod" "wdOrder" "respFit" ...
                     "respSpan" "respLo" "respHi" "edgeOn" "edgeCut" "edgeFloor"]
                tc.verifyTrue(isgraphics(C.(f)) && ...
                    ancestor(C.(f), "uipanel") == S.Cards.filter.Panel, f);
            end
            % The tick beside a step puts it in the chain.
            S.SeqList.toggle("bose", true);
            tc.verifyTrue(C.useBose.Value);
            tc.verifySubstring(string(C.seqCount.Text), "1 of 6 included");
            tc.verifyTrue(logical(S.SeqList.Items(6).checked), "the list shows the tick");
        end

        function applyingAStepMarksItApplied(tc)
            tc.App.Rail.click("correct");
            S = tc.App.Stages.correct;
            x = (80:0.5:420)';
            tc.App.Refs.dark = raman.Spectrum(x, 5 + 0*x);
            S.SeqList.click("dark");
            apply = findall(S.Cards.dark.Panel, Type="uibutton", Text="Apply step");
            tc.press(apply);
            tc.verifySubstring(string(S.SeqList.Items(1).note), "applied");
            tc.verifyEqual(S.Showing, "dark", "the before/after shows that step");
        end

        function physicsPillsSwitchTheAnalysis(tc)
            tc.App.Rail.click("physics");
            P = tc.App.Stages.physics;
            tc.verifyEqual(strtrim(P.Tabs.SelectedTab.Title), "Klemens");
            P.Tabs.Bar.click("2");
            tc.verifyEqual(strtrim(P.Tabs.SelectedTab.Title), "Spectral weight");
            tc.verifyEqual(string(tc.App.Ctrl.phInputs.Title), "Regions and integration");
            tc.verifyEqual(string(P.Tabs.Children(2).Panel.Visible), "on");
            tc.verifyEqual(string(P.Tabs.Children(1).Panel.Visible), "off");
            P.Tabs.Bar.click("3");
            tc.verifyEqual(string(tc.App.Ctrl.phInputs.Title), "Choose, derive and fit");
        end

        function reportAndFiguresKeepTheirTabs(tc)
            tc.App.Rail.click("report");
            T = tc.App.Ctrl.repTabs;
            tc.verifyEqual([T.Children.Title], ["1 Start" "2 Edit" "3 LaTeX" "4 Publish"]);
            T.SelectedTab = T.Children(2);               % as the stage's own code does
            tc.verifyEqual(T.SelectedTab.Title, "2 Edit");
            tc.verifyEqual(string(T.Children(2).Panel.Visible), "on");
            tc.App.Rail.click("figures");
            F = tc.App.Ctrl.figTabs;
            tc.verifyEqual(numel(F.Children), 6, "Data, Layout, Style, Text, Export, More");
            F.Bar.click("6");
            tc.verifyEqual(F.SelectedTab.Title, "6 More");
        end

        function peaksHandOnToPhysics(tc)
            tc.App.Rail.click("fit");
            tc.App.Model = tc.Truth; tc.App.refreshParamTable();
            tc.App.Stages.fit.doFitAll();
            tc.App.Stages.fit.doFinalFit(Confirm=false);
            tc.App.Rail.click("peaks");
            tc.App.Stages.peaks.useFinalFits(Quiet=true);
            tc.verifySubstring(string(tc.App.Ctrl.trackBanner.Text), "4 of 4 spectra");
            C = tc.App.Ctrl;
            tc.choose(C.trackTerm, C.trackTerm.Items{2});
            tc.choose(C.trackQty, "FWHM (linewidth)");
            tc.press(tc.button(tc.App.Panels.peaks, "Continue to Physics"));
            tc.verifyEqual(tc.App.Stage, "physics");
            tc.verifyEqual(string(C.phQty.Value), "FWHM");
            tc.verifyEmpty(tc.App.Stages.physics.KlemensFits, "nothing is fitted on arrival");
        end

        function statusBarNamesTheStageOutput(tc)
            tc.App.Rail.click("fit");
            % No project: output is asked for at each save.
            tc.verifyEqual(string(tc.App.Ctrl.projectPath.Text), "No project");
            tc.verifyClass(tc.App.Ctrl.openOutput, "matlab.ui.control.Hyperlink");
        end

        % ---- the HTML table and the start screen ---------------------------

        function htmlTableEditsSelectsAndFitsItsCard(tc)
            f = uifigure; tc.addTeardown(@() delete(f));
            g = uigridlayout(f, [2 1]); g.RowHeight = {'1x', 200};
            raman.app.ui.Card(g, "Above");
            c = raman.app.ui.Card(g, "Numbers");
            T = raman.app.ui.HtmlTable(uigridlayout(c.Body, [1 1]), FitCard=c, ...
                Data=table([true; false], ["a"; "b"], [1; 2]), ...
                ColumnEditable=[true true true], ...
                CellEditCallback=@(s, e) assignin("base", "htEdit", e));
            T.edit(2, 1, true);
            tc.verifyTrue(T.Data.Var1(2), "a tick toggles");
            e = evalin("base", "htEdit");
            tc.verifyEqual(e.Indices, [2 1]);
            T.edit(1, 3, "5");
            tc.verifyEqual(T.Data.Var3(1), 5, "a number typed is a number");
            T.edit(1, 3, "five");
            tc.verifyEqual(T.Data.Var3(1), 5, "not a number: refused");
            T.select(2);
            tc.verifyEqual(T.Selection, 2);
            want = T.preferredHeight() + 35 + T.CardExtra;
            tc.verifyEqual(g.RowHeight{2}, want, "the card is as tall as the table");
            T.Data = table(true(10,1), strings(10,1), (1:10)');
            tc.verifyGreaterThan(g.RowHeight{2}, want, "more rows, a taller card");
            txt = T.copy();
            tc.verifyEqual(numel(splitlines(string(txt))), 11, "header and ten rows");
        end

        function startScreenComesFirstAndSaysWhatWasChosen(tc)
            d = raman.app.ui.StartDialog([]);
            tc.verifyTrue(isvalid(d.Fig));
            d.choose("skip");
            tc.verifyEqual(d.Result.action, "skip");
            tc.verifyFalse(isvalid(d.Fig), "the start screen closes on a choice");
            d = raman.app.ui.StartDialog([]);
            d.openRecent(tc.Data);
            tc.verifyEqual(d.Result.action, "open");
            tc.verifyEqual(d.Result.path, string(tc.Data));
            d = raman.app.ui.StartDialog([]);
            close(d.Fig);
            tc.verifyEqual(d.Result.action, "quit", "closed: nothing else opens");
        end

        % ---- the modules: cards, the gaps between them, table toolbars ----

        function everyStageIsBuiltFromCards(tc)
            want = struct('data', ["Load" "Spectra and metadata" "Load report" "Spectra"], ...
                'correct', ["Correction sequence" "1 · Dark subtraction" "Before / after"], ...
                'peaks', ["From final fits" "Plot" "Peak parameters"], ...
                'physics', ["Model inputs" "Result for this analysis" "Fitted parameters"], ...
                'figures', ["Figure" "Preview"], ...
                'report', ["Report" "Page preview"]);
            for st = string(fieldnames(want))'
                C = raman.app.ui.Card.allIn(tc.App.Panels.(st));
                have = [C.Title];
                for t = want.(st)
                    tc.verifyTrue(any(have == t | startsWith(have, t)), st + ": card " + t);
                end
            end
        end

        function aCardFoldsAndUnfolds(tc)
            tc.App.Rail.click("data");
            c = raman.app.ui.Card.named(tc.App.Panels.data, "Load");
            g = c.Panel.Parent;
            before = g.RowHeight{1};
            tc.press(findall(c.Panel, Type="uibutton", Tooltip="Fold Load"));
            tc.verifyTrue(c.Folded);
            tc.verifyEqual(g.RowHeight{1}, 34, "folded to its header");
            tc.verifyEqual(string(c.Body.Visible), "off");
            tc.App.relayout();
            tc.verifyEqual(g.RowHeight{1}, 34, "a resize leaves it folded");
            tc.press(findall(c.Panel, Type="uibutton", Tooltip="Show Load"));
            tc.verifyFalse(c.Folded);
            tc.verifyEqual(g.RowHeight{1}, before);
            % The table's card is as tall as the spectra imported.
            mc = raman.app.ui.Card.named(tc.App.Panels.data, "Spectra and metadata");
            h4 = mc.Panel.Parent.RowHeight{2};
            tc.verifyTrue(isnumeric(h4) && h4 < 300, "four spectra: a short card");
        end

        function aCardUndocksAndComesBack(tc)
            tc.App.Rail.click("peaks");
            c = raman.app.ui.Card.named(tc.App.Panels.peaks, "Plot");
            ax = tc.App.Ax.tracks;
            tc.press(findall(c.Panel, Type="uibutton", Tooltip="Open Plot in its own window"));
            tc.verifyTrue(c.Undocked);
            tc.verifyEqual(ancestor(ax, "figure"), c.Window, "the plot is in its own window");
            close(c.Window);                         % closing it docks it
            tc.verifyFalse(c.Undocked);
            tc.verifyEqual(ancestor(ax, "figure"), tc.App.Fig);
            tc.verifyTrue(isvalid(ax));
        end

        function theGapBetweenCardsDrags(tc)
            tc.App.Rail.click("data");
            c = raman.app.ui.Card.named(tc.App.Panels.data, "Spectra");
            g = c.Panel.Parent;
            drawnow; pause(0.5); drawnow
            w0 = g.ColumnWidth{1};
            raman.app.ui.Splitter.drag(g, "cols", 1, 80);
            drawnow; pause(0.5); drawnow
            tc.verifyEqual(g.ColumnWidth{1}, w0 + 80, "AbsTol", 3, "the gap moved 80 px right");
            p1 = getpixelposition(c.Panel, true);
            tc.App.relayout();
            drawnow
            tc.verifyEqual(g.ColumnWidth{1}, w0 + 80, "AbsTol", 3, "a resize keeps what was dragged");
            % The press itself: in the gap, the drag starts.
            f = tc.App.Fig;
            gap = p1(1) - 4;
            f.CurrentPoint = [gap, p1(2) + p1(4)/2];
            feval(f.WindowButtonDownFcn, f, []);
            tc.verifyNotEmpty(getappdata(f, "RamanSplitDrag"), "a press in the gap grabs it");
            feval(f.WindowButtonUpFcn, f, []);
            tc.verifyEmpty(getappdata(f, "RamanSplitDrag"));
        end

        function tablesHaveTheirToolbar(tc)
            tc.App.Rail.click("data");
            T = raman.app.ui.TableTools.of(tc.App.Ctrl.metaTable);
            tc.assertNotEmpty(T);
            n = T.find("100K");
            tc.verifyGreaterThanOrEqual(n, 1, "a cell names 100K");
            tc.verifyTrue(all(T.Hits(:, 1) == T.Hits(1, 1)), "all in the one row");
            txt = T.copy();
            L = splitlines(string(txt));
            tc.verifyEqual(numel(L), 5, "a header and four rows");
            tc.verifySubstring(L(1), "Name");
            f = T.popOut();
            tc.addTeardown(@() delete(f));
            big = findall(f, Type="uitable");
            tc.verifyEqual(size(big(1).Data, 1), 4);
            % Tick all / Untick all moved onto the table's own bar.
            tc.press(tc.button(tc.App.Panels.data, "Untick all"));
            tc.verifyEmpty(tc.App.includedIndices());
            tc.press(tc.button(tc.App.Panels.data, "Tick all"));
            % The card's actions moved into its header: still pressable.
            tc.verifyNotEmpty(tc.button(tc.App.Panels.data, "Save all variants"));
            tc.verifyNotEmpty(tc.button(tc.App.Panels.data, "Metadata rules..."));
            tc.verifyEqual(numel(tc.App.includedIndices()), 4);
        end

        % ---- cm_New.pdf ----------------------------------------------------
        function metadataTableIsShortAndConditionsSettled(tc)
            % What every file shares is a measurement condition; the table
            % keeps the name and what varies, and Columns shows the rest.
            tc.App.Rail.click("data");
            vn = string(tc.App.Ctrl.metaTable.Data.Properties.VariableNames);
            tc.verifyEqual(vn, ["Include" "Name" "Temperature"]);
            C = tc.App.Conditions;
            tc.verifyTrue(any(C.Field == "Laser wavelength (nm)" & C.Value == "633"), ...
                "the laser line was settled at import");
            tc.press(tc.button(tc.App.Panels.data, "Columns"));
            vn = string(tc.App.Ctrl.metaTable.Data.Properties.VariableNames);
            tc.verifyGreaterThan(numel(vn), 3, "Columns shows them all");
            tc.press(tc.button(tc.App.Panels.data, "Columns"));
            tc.verifyEqual(numel(tc.App.Ctrl.metaTable.Data.Properties.VariableNames), 3);
        end

        function correctShowsOnlyWhatIsNeeded(tc)
            % No "Show: whole chain" picker, no "Saves to" line: the plots
            % follow the step picked, and the status bar says where it saves.
            tc.App.Rail.click("correct");
            C = tc.App.Ctrl;
            tc.verifyEqual(string(C.correctShow.Parent.Visible), "off");
            tc.verifyEqual(string(C.stepWrites.Visible), "off");
            tc.App.Stages.correct.selectStep("bose");
            tc.press(tc.button(tc.App.Stages.correct.Cards.bose.Panel, "Apply step"));
            tc.verifyEqual(tc.App.Stages.correct.Showing, "bose", ...
                "the applied step's before and after are on show");
        end

        function gridTickTurnsTheGridOff(tc)
            was = raman.app.Prefs.get("PlotGrid", true);
            tc.addTeardown(@() raman.app.Prefs.set("PlotGrid", was));
            tc.App.Rail.click("fit");
            C = tc.App.Ctrl;
            if ~C.plotGrid.Value, tc.press(C.plotGrid); end
            tc.press(C.plotGrid);                         % off
            tc.verifyEqual(string(tc.App.Ax.fit.XGrid), "off");
            tc.verifyFalse(logical(raman.app.Prefs.get("PlotGrid", true)), "kept as a preference");
            tc.press(C.plotGrid);                         % on again
            tc.verifyEqual(string(tc.App.Ax.fit.XGrid), "on");
        end

        function undoAndRedoFromTheEditMenu(tc)
            tc.App.Rail.click("fit");
            C = tc.App.Ctrl;
            n0 = tc.App.Model.nTerms;
            pause(0.5);                                   % a separate action
            tc.choose(C.bgList, "linear");
            tc.press(tc.button(tc.App.Panels.fit, "Add background"));
            tc.verifyEqual(tc.App.Model.nTerms, n0 + 1);
            pause(0.5);
            tc.App.undo();                                % Edit > Undo (Ctrl+Z)
            tc.verifyEqual(tc.App.Model.nTerms, n0);
            tc.App.redo();                                % Edit > Redo (Ctrl+Y)
            tc.verifyEqual(tc.App.Model.nTerms, n0 + 1);
            tc.verifyEqual(string(tc.App.Cmd.Items.undo.Text), "Undo   (Ctrl+Z)");
        end

        function peaksPickOneOrAllTogether(tc)
            tc.App.Rail.click("fit");
            tc.App.Model = tc.Truth; tc.App.refreshParamTable();
            tc.App.Stages.fit.doFitAll(); tc.App.Stages.fit.doFinalFit(Confirm=false);
            tc.App.Rail.click("peaks");
            C = tc.App.Ctrl;
            tc.choose(C.trackTerm, C.trackTerm.Items{1});
            vn = string(C.trackTable.Data.Properties.VariableNames);
            tc.verifyFalse(ismember("Peak", vn), "one peak: named in the title, not a column");
            tc.choose(C.trackTerm, "All peaks together");
            vn = string(C.trackTable.Data.Properties.VariableNames);
            tc.verifyTrue(ismember("Peak", vn), "all peaks: each row says which");
            tc.verifyEqual(height(C.trackTable.Data), 8, "two peaks, four spectra");
        end

        function physicsVariablesGoToTheWorkspace(tc)
            tc.App.Rail.click("fit");
            tc.App.Model = tc.Truth; tc.App.refreshParamTable();
            tc.App.Stages.fit.doFitAll(); tc.App.Stages.fit.doFinalFit(Confirm=false);
            tc.App.Rail.click("physics");
            P = tc.App.Stages.physics;
            P.Tabs.pick(3);                               % Your analysis
            tc.press(tc.button(tc.App.Panels.physics, "Variables..."));
            f = findall(groot, Type="figure", Name="Variables");
            tc.assertNotEmpty(f);
            tc.addTeardown(@() delete(f));
            evalin("base", "clear peaks");
            tc.addTeardown(@() evalin("base", "clear peaks"));
            tc.press(tc.button(f(1), "Send all"));
            tc.assertTrue(evalin("base", "exist('peaks', 'var')") == 1, "peaks is in the workspace");
            p = evalin("base", "peaks");
            tc.verifyTrue(isfield(p, "lorentzian1") && isfield(p.lorentzian1, "xc"));
            tc.verifyNumElements(p.lorentzian1.xc, 4);
            tc.verifyNumElements(p.lorentzian1.Temperature, 4);
            % No quality flags, no settled conditions in the analysis table.
            vn = string(P.analysisTable("peaks").Properties.VariableNames);
            tc.verifyEmpty(intersect(vn, ["R2" "Converged" "AtBound" "Fitted" "Flag" "Laser"]));
        end

        function figuresTakeATextBox(tc)
            tc.App.Rail.click("figures");
            drawnow
            tc.press(tc.button(tc.App.Panels.figures, "Text"));
            f = findall(groot, Type="figure", Name="Text box");
            tc.assertNotEmpty(f);
            tc.type(findall(f(1), Type="uieditfield"), "T = 300 K");
            tc.press(tc.button(f(1), "Add"));
            n = findall(tc.App.Fig, Tag="rs:note1");
            tc.verifyNotEmpty(n, "the note is on the figure");
            tc.verifyEqual(string(n(1).String), "T = 300 K");
            tc.verifyEmpty(findall(tc.App.Fig, Tag="rs:note2"), "one note, not two");
        end

        function helpMenuHasTourShortcutsAndLinks(tc)
            % Help: the quick tour walks the stages; the shortcuts list the
            % keys; home page, problem report and updates use the repository.
            help = findall(tc.App.Fig, Type="uimenu", Text="  Help  ");
            items = string({help.Children.Text});
            for want = ["Quick tour" "Keyboard shortcuts" "RamanSuite home page" ...
                    "Report a problem..." "Check for updates..." "About RamanSuite"]
                tc.verifyTrue(any(items == want), want + " is in Help");
            end
            T = raman.app.ui.QuickTour(tc.App);
            tc.addTeardown(@() delete(T.Fig));
            T.go("next");
            tc.verifyEqual(tc.App.Stage, "data", "step 2 shows the Data stage");
            T.go("next");
            tc.verifyEqual(tc.App.Stage, "correct");
            tc.verifyTrue(raman.app.Links.isNewer("v1.3.1", "1.3.0"));
            tc.verifyFalse(raman.app.Links.isNewer("1.3.0", "v1.3.0"));
        end

        function startScreenStaysAsTheLoadingCard(tc)
            d = raman.app.ui.StartDialog([]);
            tc.addTeardown(@() delete(d));
            d.KeepOpen = true;
            d.choose("skip");
            tc.verifyTrue(isgraphics(d.Fig), "still on screen");
            B = d.Html.Data.busy;
            tc.verifySubstring(string(B.msg), "Opening");
            tc.verifySubstring(string(B.credit), "Farswan", "the title card says who made it");
            tc.verifyNotEmpty(B.line, "and draws the spectrum");
            d.finish();
            tc.verifyFalse(isgraphics(d.Fig), "gone once the window is up");
        end
    end

    methods
        function b = buttonTip(~, parent, tip)
            %BUTTONTIP  The button whose tooltip starts with TIP.
            B = findall(parent, Type="uibutton");
            tips = arrayfun(@(h) string(h.Tooltip), B, UniformOutput=false);
            hit = cellfun(@(t) ~isempty(t) && startsWith(t(1), tip), tips);
            b = B(hit);
            if numel(b) > 1, b = b(1); end
            assert(~isempty(b), "No button with tooltip '%s'", tip);
        end

        function b = button(~, parent, text)
            %BUTTON  The button with this text under PARENT, or, for an
            %   icon button, the one whose tooltip starts with it.
            b = findall(parent, Type="uibutton", Text=text);
            if isempty(b)
                B = findall(parent, Type="uibutton");
                tips = arrayfun(@(h) string(h.Tooltip), B, UniformOutput=false);
                hit = cellfun(@(t) ~isempty(t) && startsWith(t(1), text), tips);
                b = B(hit);
            end
            if numel(b) > 1, b = b(1); end
            assert(~isempty(b), "No button '%s'", text);
        end
    end
end
