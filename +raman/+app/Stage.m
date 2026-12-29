classdef Stage < handle
%STAGE  One stage of the RamanApp pipeline.
%
%   The window is six stages behind a rail. Each is a small class: it builds
%   its own controls into the panel the shell hands it, and it owns the
%   actions those controls fire. It does not own the data: the application
%   object does, so a stage reaches Raw, Working, Model, Fits and the rest
%   through App, and every stage sees the same ones.
%
%   Subclasses implement BUILD. Everything else is theirs to add.
%
%       classdef MyStage < raman.app.Stage
%           methods
%               function obj = MyStage(app), obj@raman.app.Stage(app); end
%               function build(obj)
%                   g = uigridlayout(obj.Panel, [2 1]);
%                   ...
%               end
%           end
%       end
%
%   Controls go into App.Ctrl and axes into App.Ax, both keyed by name, so
%   the whole window stays drivable from one place:
%
%       app.Ctrl.folder.Value = "D:\data";  app.doScan();
%
%   See also RamanApp, raman.app.DataStage, raman.app.FitStage

    properties
        App                     % the RamanApp this stage belongs to
    end

    properties (SetAccess = private)
        Stale (1,:) string = string.empty(1,0)   % redraws owed for when shown
    end

    properties (Dependent, SetAccess = private)
        Panel                   % the uipanel the shell made for this stage
    end

    methods
        function obj = Stage(app)
            obj.App = app;
        end

        function p = get.Panel(obj)
            p = obj.App.Panels.(obj.key());
        end

        function onShow(~)
            %ONSHOW  Called when the rail brings this stage to the front.
            %   A stage that draws from data another stage produced overrides
            %   this, so that arriving at it shows the current state rather
            %   than whatever was on screen when it was last left.
        end

        function tf = later(obj, method)
            %LATER  Put off a redraw while this stage is not on screen.
            %
            %   if obj.later("refreshFitPlot"), return, end
            %
            %   at the top of a redraw method skips the work while the stage
            %   is hidden and remembers it; catchUp runs it once when the
            %   stage is next shown. Drawing a tab nobody is looking at is
            %   most of what makes loading and switching slow on a weak
            %   machine. Off when the performance settings say so.
            tf = false;
            if ~raman.util.Perf.settings().DeferHidden, return, end
            if strlength(obj.App.Stage) == 0 || obj.App.Stage == obj.key(), return, end
            tf = true;
            if ~ismember(method, obj.Stale), obj.Stale(end+1) = method; end
        end

        function catchUp(obj)
            %CATCHUP  Do the redraws put off while the stage was hidden.
            owed = obj.Stale;
            obj.Stale = string.empty(1,0);
            for m = owed, obj.(m)(); end
        end

        function k = key(obj)
            %KEY  The stage's short name: "data", "fit", and so on.
            %   Derived from the class name, so DataStage is "data" without a
            %   second list to keep in step.
            c = string(class(obj));
            c = extractAfter(c, strlength("raman.app."));
            k = lower(extractBefore(c, strlength(c) - strlength("Stage") + 1));
        end
    end

    methods (Abstract)
        %BUILD  Put this stage's controls and axes into its panel.
        build(obj)
    end
end
