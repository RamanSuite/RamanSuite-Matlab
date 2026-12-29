classdef Component
%COMPONENT  One additive term of a spectral model: a peak, background or continuum.
%
%   A model in this app is a *sum of components*. A component bundles four
%   things: a name, a kind, a function of (parameters, x), and a description of
%   its parameters (defaults and bounds). Nothing else in the fitting engine
%   needs to know what the function does, which is why a component you write
%   yourself is a first-class citizen alongside the built-in ones.
%
%   KIND is "peak", "background" or "continuum" for a term of a spectrum, or
%   "trend" for a term of a derived curve: omega(T), Gamma(T), area(T). The
%   fitting engine treats them identically; the kind decides only which picker
%   the component shows up in.
%
%   THREE WAYS TO ADD YOUR OWN BACKGROUND (or peak, or continuum)
%   ------------------------------------------------------------
%   1) From a formula string: no MATLAB coding, works from the app UI:
%
%          c = raman.model.fromExpression("background", "myTail", ...
%                  "A*exp(-x/tau) + c0", ...
%                  Defaults=[500 150 20], Lower=[0 1 0], Upper=[1e5 1e4 1e4]);
%
%      Any name in the expression that is not "x" becomes a fitted parameter,
%      in the order it first appears.
%
%   2) Constructed directly, when you want a hand-written vectorised function:
%
%          c = raman.model.Component( ...
%              Name        = "myTail", ...
%              Kind        = "background", ...
%              Fcn         = @(p,x) p(1)*exp(-x/p(2)) + p(3), ...
%              Params      = raman.model.params( ...
%                              ["A" "tau" "c0"], [500 150 20], ...
%                              [0 1 0], [1e5 1e4 1e4]), ...
%              Description = "Exponential tail on a constant pedestal");
%          raman.model.register(c);            % available for this session
%
%   3) As a plugin file, so it survives restarts and can be shared. Drop a
%      function into RamanSuite/userlib/ whose name starts with "bg_", "peak_"
%      or "cont_" and which returns a Component:
%
%          % userlib/bg_myTail.m
%          function c = bg_myTail()
%              c = raman.model.Component(Name="myTail", Kind="background", ...);
%          end
%
%      raman.model.library() discovers it automatically. User plugins override
%      a built-in of the same name, so you can replace a supplied background
%      without editing the app.
%
%   A component may optionally supply GUESS, a function @(x,y) -> parameter
%   vector, used to seed the fit from the data instead of from Defaults.
%
%   See also raman.model.params, raman.model.fromExpression,
%            raman.model.register, raman.model.library

    properties
        Name        (1,1) string = ""
        Kind        (1,1) string = "background"   % "peak" | "background" | "continuum"
        Fcn         (1,1) function_handle = @(p,x) zeros(size(x))
        Params      table = table()               % Name Default Lower Upper Fixed Unit Description
        Guess       = []                          % optional @(x,y) -> p0
        Description (1,1) string = ""
        Source      (1,1) string = "builtin"      % "builtin" | "user" | "expression"
        % Optional @(p,x) -> nPoints-by-nParams matrix of df/dp. With it the
        % fit gets its derivatives in one evaluation instead of one per
        % parameter; without it they are found by finite differences.
        Jac         = []
    end

    properties (Constant)
        % "peak"/"background"/"continuum" are terms of a spectrum, y against
        % wavenumber. "trend" is a term of a *derived* curve, a fitted
        % frequency or linewidth against temperature, an integrated area
        % against field. Both kinds are fitted by exactly the same engine, so
        % raman.physics gets errors, bounds flags, ties and multi-start for
        % free; the kind only decides which picker a component appears in.
        VALID_KINDS = ["peak" "background" "continuum" "trend"]
        SPECTRAL_KINDS = ["peak" "background" "continuum"]
    end

    properties (Dependent, SetAccess = private)
        nParams
        paramNames
    end

    methods
        function obj = Component(opts)
            arguments
                opts.Name        (1,1) string = ""
                opts.Kind        (1,1) string = "background"
                opts.Fcn         (1,1) function_handle = @(p,x) zeros(size(x))
                opts.Params      table = table()
                opts.Guess       = []
                opts.Description (1,1) string = ""
                opts.Source      (1,1) string = "builtin"
                opts.Jac         = []
            end
            obj.Name = opts.Name;
            obj.Kind = lower(opts.Kind);
            obj.Fcn = opts.Fcn;
            obj.Params = opts.Params;
            obj.Guess = opts.Guess;
            obj.Jac = opts.Jac;
            obj.Description = opts.Description;
            obj.Source = opts.Source;
            obj.validate();
        end

        function v = get.nParams(obj), v = height(obj.Params); end

        function v = get.paramNames(obj)
            if isempty(obj.Params), v = string.empty(1,0);
            else, v = reshape(string(obj.Params.Name), 1, []);
            end
        end

        function validate(obj)
            %VALIDATE  Check the component is self-consistent before it is used.
            %   Called on construction and again by register(), so a broken
            %   user plugin fails with a clear message instead of producing
            %   silent nonsense deep inside lsqcurvefit.
            if strlength(obj.Name) == 0
                error("raman:model:noName", "A Component needs a Name.");
            end
            if ~ismember(obj.Kind, obj.VALID_KINDS)
                error("raman:model:badKind", ...
                    "Component '%s' has Kind '%s'; expected one of: %s.", ...
                    obj.Name, obj.Kind, strjoin(obj.VALID_KINDS, ", "));
            end
            if isempty(obj.Params)
                error("raman:model:noParams", ...
                    "Component '%s' declares no parameters.", obj.Name);
            end
            need = ["Name" "Default" "Lower" "Upper"];
            miss = setdiff(need, string(obj.Params.Properties.VariableNames));
            if ~isempty(miss)
                error("raman:model:badParamTable", ...
                    "Component '%s': parameter table is missing column(s) %s. " + ...
                    "Build it with raman.model.params().", ...
                    obj.Name, strjoin(miss, ", "));
            end
            if nargin(obj.Fcn) ~= 2 && nargin(obj.Fcn) >= 0
                error("raman:model:badSignature", ...
                    "Component '%s': Fcn must take exactly two inputs (p, x); " + ...
                    "this one takes %d.", obj.Name, nargin(obj.Fcn));
            end
            bad = obj.Params.Lower > obj.Params.Upper;
            if any(bad)
                error("raman:model:badBounds", ...
                    "Component '%s': parameter '%s' has Lower > Upper.", ...
                    obj.Name, obj.Params.Name(find(bad,1)));
            end
            out = obj.Params.Default < obj.Params.Lower | ...
                  obj.Params.Default > obj.Params.Upper;
            if any(out)
                error("raman:model:defaultOutOfBounds", ...
                    "Component '%s': default for '%s' lies outside its bounds.", ...
                    obj.Name, obj.Params.Name(find(out,1)));
            end
        end

        function y = eval(obj, p, x)
            %EVAL  Evaluate the component, with errors attributed to the component.
            arguments, obj, p (1,:) double, x (:,1) double, end
            if numel(p) ~= obj.nParams
                error("raman:model:paramCount", ...
                    "Component '%s' expects %d parameters (%s) but received %d.", ...
                    obj.Name, obj.nParams, strjoin(obj.paramNames, ", "), numel(p));
            end
            try
                y = obj.Fcn(p, x);
            catch ME
                error("raman:model:evalFailed", ...
                    "Component '%s' failed to evaluate: %s", obj.Name, ME.message);
            end
            y = y(:);
            if numel(y) ~= numel(x)
                error("raman:model:badOutputSize", ...
                    "Component '%s' returned %d values for %d x points. " + ...
                    "Make sure the function is vectorised (use .* ./ .^).", ...
                    obj.Name, numel(y), numel(x));
            end
            if ~isreal(y)
                error("raman:model:complexOutput", ...
                    "Component '%s' returned complex values; take real() inside " + ...
                    "the function if that is intended.", obj.Name);
            end
        end

        function p0 = initial(obj, x, y)
            %INITIAL  Starting parameters: from Guess when supplied, else Defaults.
            arguments, obj, x (:,1) double = [], y (:,1) double = [], end
            if ~isempty(obj.Guess) && ~isempty(x)
                try
                    p0 = reshape(obj.Guess(x, y), 1, []);
                    if numel(p0) == obj.nParams, return, end
                    warning("raman:model:badGuess", ...
                        "Guess for '%s' returned %d values, expected %d; " + ...
                        "using defaults.", obj.Name, numel(p0), obj.nParams);
                catch ME
                    warning("raman:model:guessFailed", ...
                        "Guess for '%s' failed (%s); using defaults.", ...
                        obj.Name, ME.message);
                end
            end
            p0 = reshape(obj.Params.Default, 1, []);
        end

        function [lb, ub] = bounds(obj)
            lb = reshape(obj.Params.Lower, 1, []);
            ub = reshape(obj.Params.Upper, 1, []);
            if ismember("Fixed", string(obj.Params.Properties.VariableNames))
                f = logical(obj.Params.Fixed);
                d = reshape(obj.Params.Default, 1, []);
                lb(f) = d(f);  ub(f) = d(f);
            end
        end

        function h = preview(obj, x, p)
            %PREVIEW  Plot the component over x, for checking a new function.
            arguments
                obj
                x (:,1) double = linspace(0, 1000, 1000)'
                p (1,:) double = []
            end
            if isempty(p), p = obj.initial(); end
            h = plot(x, obj.eval(p, x), LineWidth=1.4);
            xlabel("Raman shift (cm^{-1})"); ylabel("Intensity (a.u.)");
            title(sprintf("%s [%s]", obj.Name, obj.Kind), Interpreter="none");
            grid on, box on
        end

        function disp(obj)
            fprintf("  raman.model.Component '%s' [%s, %s]\n", ...
                obj.Name, obj.Kind, obj.Source);
            if strlength(obj.Description) > 0
                fprintf("    %s\n", obj.Description);
            end
            fprintf("    %d parameters: %s\n\n", obj.nParams, ...
                strjoin(obj.paramNames, ", "));
        end
    end
end
