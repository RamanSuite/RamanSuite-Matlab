classdef Cleaning < handle
%CLEANING  The Data cleaning menu: cosmic rays, stitching, deleting points.
%
%   Cleaning acts on the spectra as loaded (stage 1), before any correction,
%   because a spike or a dead pixel is in the measurement itself. Each step
%   is one call to APPLY, which keeps a copy for Undo, carries the change to
%   the data being worked on, records it in the data's history and writes the
%   cleaned spectra to 01 Raw Data.
%
%       app.Clean.open("delete")      % or "cosmic", "stitch"
%       app.Clean.apply("Bridge 518-522 cm-1", @(S) raman.clean.deletePoints(S, [518 522]))
%       app.Clean.undo()
%
%   See also raman.clean.deletePoints, raman.clean.cosmic, raman.clean.stitch,
%   raman.app.ui.CleanWindow

    properties
        App
        Undo = struct('Label', {}, 'Raw', {}, 'Working', {})
        Window              % raman.app.ui.CleanWindow, while it is open
    end

    properties (Constant)
        MAX_UNDO = 10       % copies of the data kept; old ones are dropped
    end

    methods
        function obj = Cleaning(app)
            obj.App = app;
        end

        function open(obj, mode)
            %OPEN  The cleaning window, on MODE ("delete", "cosmic", "stitch").
            if isempty(obj.App.Raw) || obj.App.Raw.nSpectra == 0
                uialert(obj.App.Fig, "Load the spectra first (stage 1).", "No data");
                return
            end
            if ~isempty(obj.Window) && isvalid(obj.Window) && isvalid(obj.Window.Fig)
                obj.Window.setMode(mode);
                figure(obj.Window.Fig);
                return
            end
            obj.Window = raman.app.ui.CleanWindow(obj, mode);
        end

        function ok = apply(obj, label, fcn)
            %APPLY  Clean the data with FCN (SpectrumSet -> SpectrumSet).
            ok = false;
            app = obj.App;
            try
                raw = fcn(app.Raw);
                work = app.Working;
                if ~isempty(work), work = fcn(work); end
            catch ME
                uialert(app.Fig, ME.message, "Could not clean the data");
                return
            end
            obj.Undo(end+1) = struct('Label', string(label), 'Raw', app.Raw, ...
                'Working', app.Working);
            if numel(obj.Undo) > obj.MAX_UNDO, obj.Undo(1) = []; end
            app.Raw = raw; app.Working = work;
            obj.afterChange(label);
            ok = true;
        end

        function undo(obj)
            %UNDO  Put back the data as it was before the last cleaning step.
            if isempty(obj.Undo)
                obj.App.say("Nothing to undo."); return
            end
            u = obj.Undo(end); obj.Undo(end) = [];
            obj.App.Raw = u.Raw; obj.App.Working = u.Working;
            obj.afterChange("Undone: " + u.Label);
        end

        function s = lastLabel(obj)
            s = "";
            if ~isempty(obj.Undo), s = obj.Undo(end).Label; end
        end
    end

    methods (Access = private)
        function afterChange(obj, label)
            app = obj.App;
            app.Sources.register("raw.data", app.Raw);
            try app.Stages.data.refreshDataPlot(); catch, end
            try app.refreshFitSpectra(); catch, end
            try app.updateFigureControls(); catch, end
            if ~isempty(obj.Window) && isvalid(obj.Window), obj.Window.refresh(); end
            msg = label + ".";
            corrected = ~isempty(app.Sources.keys()) && ...
                any(startsWith(app.Sources.keys(), "corrected."));
            if corrected
                msg = msg + " Apply the corrections (stage 2) again to carry it through.";
            end
            if ~isempty(app.Project)
                try
                    app.IO.saveRawVariant("data");
                    app.wrote(app.Project.folder("raw.data"), "%s", msg);
                    return
                catch
                end
            end
            app.say("%s", msg);
            app.Cmd.refresh();
        end
    end
end
