classdef Monitor < handle
%MONITOR  Watches a fit while it runs: how long, how far, and whether to stop.
%
%   The fitting engine calls POLL on every evaluation of the model. A few
%   times a second (PERIOD) that turns into a call to FCN with what is known
%   so far; FCN returns true to stop, and the fit then ends with the error
%   "raman:fit:cancelled"; nothing it found is kept.
%
%       mon = raman.fit.Monitor(@(info) showProgress(info));
%       R = raman.fit.fitSpectrum(s, M, Monitor=mon);
%
%   INFO has Elapsed (s), Evaluations, Cost (the best sum of squares so far)
%   and Stage, a few words on what is being done ("start 2 of 5", ...).
%   One monitor can be handed to several fits in a row; a fit and its
%   refinement, or a whole batch, so Elapsed runs across all of them.
%
%   See also raman.fit.fitSpectrum, raman.fit.fitSet

    properties
        Fcn = []                % @(info) -> logical, true to stop
        Period (1,1) double = 0.25
        Stage (1,1) string = ""
        Evaluations (1,1) double = 0
        Cost (1,1) double = Inf
        Stopped (1,1) logical = false
    end

    properties (Access = private)
        T0
        Last
    end

    methods
        function obj = Monitor(fcn, opts)
            arguments
                fcn = []
                opts.Period (1,1) double = 0.25
            end
            obj.Fcn = fcn;
            obj.Period = opts.Period;
            obj.T0 = tic;
            obj.Last = tic;
        end

        function t = elapsed(obj)
            t = toc(obj.T0);
        end

        function reset(obj, stage)
            %RESET  A new piece of work: the best cost starts again.
            if nargin > 1, obj.Stage = string(stage); end
            obj.Cost = Inf;
        end

        function poll(obj, cost)
            %POLL  One evaluation done. Every PERIOD seconds, report; stop if
            %   asked to.
            obj.Evaluations = obj.Evaluations + 1;
            if cost < obj.Cost, obj.Cost = cost; end
            if obj.Stopped
                error("raman:fit:cancelled", "Stopped by the user.");
            end
            if isempty(obj.Fcn) || toc(obj.Last) < obj.Period, return, end
            obj.Last = tic;
            info = struct('Elapsed', toc(obj.T0), 'Evaluations', obj.Evaluations, ...
                'Cost', obj.Cost, 'Stage', obj.Stage);
            if obj.Fcn(info)
                obj.Stopped = true;
                error("raman:fit:cancelled", "Stopped by the user.");
            end
        end
    end
end
