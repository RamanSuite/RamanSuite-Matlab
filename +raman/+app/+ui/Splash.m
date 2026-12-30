classdef Splash < handle
%SPLASH  The title card, shown while the window is assembled.
%
%   card = raman.app.ui.Splash();   % appears, and draws itself in
%   ... build the application ...
%   card.finish(1.8)                % waits out the dwell, then goes
%
%   Laid out as MATLAB's own splash is: the product name across the middle,
%   who made it in the bottom-left corner, the version in the bottom-right.
%
%   The mark is a Raman spectrum computed from a sum of Lorentzians, what
%   the Fit stage builds, and it draws itself on across the card. Nothing
%   here reads a file, so the card can never be the reason a launch fails.
%
%   FINISH holds the card up for a minimum time before removing it. Without
%   that the card is destroyed the moment the window is ready, which on a
%   fast machine is too brief to read.
%
%   See also RamanApp, RamanSuite

    properties
        Fig     matlab.ui.Figure
        Ax      matlab.ui.control.UIAxes
    end

    properties (Access = private)
        Line            % the spectrum, revealed left to right
        Shade           % the fill under it
        XFull           % the whole abscissa
        YFull           % the whole ordinate
        Started         % tic at the moment the card appeared
    end

    properties (Constant)
        W = 620
        H = 360
        Ink    = [0.13 0.16 0.21]
        Muted  = [0.46 0.49 0.56]
        Accent = [0.14 0.42 0.58]
        Paper  = [1 1 1]
        DRAW   = 0.55      % seconds the spectrum takes to draw itself on
    end

    methods
        function obj = Splash()
            obj.Fig = raman.app.ui.window(Name="RamanSuite", ...
                Position=obj.centred(), Color=obj.Paper, ...
                Resize="off", WindowStyle="modal");
            raman.app.ui.Theme.claim(obj.Fig);
            % A card, not a window: clicking the close box does nothing, and
            % it goes when the application is ready.
            obj.Fig.CloseRequestFcn = @(~,~) [];

            g = uigridlayout(obj.Fig, [1 1], Padding=[0 0 0 0]);
            obj.Ax = uiaxes(g);
            obj.layOut();

            drawnow
            % The clock starts when the card is actually on screen, not when
            % the constructor was entered. Creating the first uifigure of a
            % session costs several seconds of graphics warm-up, and a dwell
            % measured from before that would already have expired by the
            % time anyone could see the card.
            obj.Started = tic;
            obj.animate();
        end

        function finish(obj, minSeconds)
            %FINISH  Hold the card up for its minimum time, then take it down.
            %
            %   The minimum runs from the moment the card appeared, so a slow
            %   build adds no extra wait: if assembling the window already
            %   took longer than this, the card goes as soon as it is called.
            arguments
                obj
                minSeconds (1,1) double = 1.8
            end
            left = minSeconds - toc(obj.Started);
            if left > 0, pause(left); end
            obj.close();
        end

        function close(obj)
            %CLOSE  Remove the card, leaving the object usable.
            if ~isempty(obj.Fig) && isvalid(obj.Fig), delete(obj.Fig); end
        end

        function delete(obj)
            obj.close();
        end
    end

    methods (Static)
        function s = credit()
            %CREDIT  Who wrote it, and where.
            s = "Shubham Farswan  and  Dr. Kaushik Sen";
        end

        function s = lab()
            s = "Q" + char(178) + " Lab,  IIT Delhi";
        end

        function s = stamp()
            %STAMP  Version and year, taken from the one place that states it.
            s = "Version " + RamanApp.Version;
        end

        function [x, y] = trace()
            %TRACE  The mark: peaks on a falling continuum, in card units
            %   (0..1 both ways). Shared with the start screen's loading card.
            u = linspace(0, 1, 460)';
            w = 80 + u * 820;                       % a plausible shift axis
            peaks = [148 0.80 5; 236 0.40 7; 336 0.62 6; 468 1.00 5; ...
                     612 0.44 8; 742 0.55 6; 838 0.24 10];
            v = 0.09 + 0.10 * exp(-w / 620);
            for k = 1:size(peaks, 1)
                c = peaks(k,1); a = peaks(k,2); gw = peaks(k,3);
                v = v + a * gw^2 ./ ((w - c).^2 + gw^2);
            end
            v = v / max(v);
            x = 0.055 + u * 0.89;                   % inset from both edges
            y = 0.30 + v * 0.30;                    % the band behind the type
        end
    end

    methods (Access = private)
        function p = centred(obj)
            %CENTRED  The middle of the primary display.
            su = get(0, "ScreenSize");
            p = [su(1) + (su(3) - obj.W)/2, su(2) + (su(4) - obj.H)/2, ...
                 obj.W, obj.H];
        end

        function layOut(obj)
            %LAYOUT  Everything is drawn in one axes, so the card scales as a
            %   unit and the spectrum can run the full width behind the type.
            ax = obj.Ax;
            ax.XLim = [0 1]; ax.YLim = [0 1];
            ax.Color = obj.Paper;
            ax.XColor = "none"; ax.YColor = "none";
            % An axes made while another window is being torn down (a
            % restart) can come without a toolbar: nothing to hide then.
            try
                if ~isempty(ax.Toolbar), ax.Toolbar.Visible = "off"; end
                disableDefaultInteractivity(ax);
            catch
            end
            hold(ax, "on")

            % --- the spectrum, precomputed, revealed by ANIMATE -----------
            [obj.XFull, obj.YFull] = obj.markTrace();
            obj.Shade = fill(ax, [obj.XFull(1) obj.XFull(1)], [0.30 0.30], ...
                obj.Accent, FaceAlpha=0.10, EdgeColor="none");
            obj.Line = plot(ax, obj.XFull(1), obj.YFull(1), ...
                LineWidth=1.7, Color=obj.Accent);

            % --- the wordmark --------------------------------------------
            text(ax, 0.5, 0.80, "RamanSuite", ...
                FontSize=34, FontWeight="bold", Color=obj.Ink, ...
                HorizontalAlignment="center", VerticalAlignment="middle");
            text(ax, 0.5, 0.695, "Raman spectroscopy analysis", ...
                FontSize=10.5, Color=obj.Muted, ...
                HorizontalAlignment="center", VerticalAlignment="middle");

            % --- a rule above the footer ---------------------------------
            plot(ax, [0.055 0.945], [0.175 0.175], LineWidth=0.75, ...
                Color=[0.86 0.88 0.91]);

            % --- bottom left: who ----------------------------------------
            text(ax, 0.055, 0.115, obj.credit(), ...
                FontSize=10.5, Color=obj.Ink, ...
                HorizontalAlignment="left", VerticalAlignment="middle");
            text(ax, 0.055, 0.055, obj.lab(), ...
                FontSize=9.5, Color=obj.Muted, ...
                HorizontalAlignment="left", VerticalAlignment="middle");

            % --- bottom right: which build -------------------------------
            text(ax, 0.945, 0.115, obj.stamp(), ...
                FontSize=10.5, FontWeight="bold", Color=obj.Ink, ...
                HorizontalAlignment="right", VerticalAlignment="middle");
            text(ax, 0.945, 0.055, string(year(datetime("now"))), ...
                FontSize=9.5, Color=obj.Muted, ...
                HorizontalAlignment="right", VerticalAlignment="middle");

            hold(ax, "off")
        end

        function animate(obj)
            %ANIMATE  Reveal the spectrum left to right.
            %
            %   Paced by the clock rather than by a fixed pause per frame, so
            %   it takes the same time on a slow machine as on a fast one and
            %   simply draws in fewer steps when it has to.
            n = numel(obj.XFull);
            t0 = tic;
            while true
                f = min(1, toc(t0) / obj.DRAW);
                m = max(2, round(f * n));
                if ~isvalid(obj.Line), return, end
                set(obj.Line, XData=obj.XFull(1:m), YData=obj.YFull(1:m));
                set(obj.Shade, ...
                    XData=[obj.XFull(1:m); flipud(obj.XFull(1:m))], ...
                    YData=[obj.YFull(1:m); repmat(0.30, m, 1)]);
                drawnow limitrate
                if f >= 1, break, end
            end
            % The last frame is drawn in full, not rate-limited, so the card
            % never sits there showing a spectrum that stopped short.
            set(obj.Line, XData=obj.XFull, YData=obj.YFull);
            set(obj.Shade, XData=[obj.XFull; flipud(obj.XFull)], ...
                YData=[obj.YFull; repmat(0.30, n, 1)]);
            drawnow
        end

        function [x, y] = markTrace(~)
            %MARKTRACE  The mark (see TRACE).
            [x, y] = raman.app.ui.Splash.trace();
        end
    end
end
