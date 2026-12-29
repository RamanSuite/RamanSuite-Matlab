classdef ModelLibrary < handle
%MODELLIBRARY  Components to add, as tiles each drawing its own shape.
%
%       L = raman.app.ui.ModelLibrary(parent, Names=["constant" "linear" ...], ...
%               X=[0 1000], OnPick=@(name) ...);
%
%   Each tile draws the component over X with its default parameters, so
%   the shape says what it is before its name does. A click adds it.
%
%   See also raman.app.ui.BackgroundWindow

    properties
        Html
        OnPick = []
    end

    methods
        function obj = ModelLibrary(parent, opts)
            arguments
                parent
                opts.Names (1,:) string = string.empty(1, 0)
                opts.X (1,2) double = [0 1000]
                opts.OnPick = []
            end
            obj.OnPick = opts.OnPick;
            obj.Html = uihtml(parent, HTMLSource=obj.page(), ...
                HTMLEventReceivedFcn=@(~, ev) obj.pick(string(ev.HTMLEventData)));
            obj.show(opts.Names, opts.X);
        end

        function show(obj, names, X)
            %SHOW  The tiles for NAMES, each drawn over X.
            items = {};
            x = linspace(X(1), X(2), 60)';
            for nm = reshape(names, 1, [])
                try
                    c = raman.model.get(nm);
                    p = reshape(c.Params.Default, 1, []);
                    p = thumbParams(c, p, X);
                    y = c.eval(p, x);
                catch
                    continue
                end
                if ~all(isfinite(y)), y(~isfinite(y)) = 0; end
                lo = min(y); hi = max(y);
                if hi - lo < eps(max(abs([lo hi 1]))) * 100, yy = 0.5 * ones(size(y));
                else, yy = (y - lo) / (hi - lo);
                end
                px = 4 + 92 * (x - X(1)) / (X(2) - X(1));
                py = 40 - (4 + 32 * yy);
                pts = strjoin(compose("%.1f,%.1f", [px py]), " ");
                items{end+1} = struct('name', char(nm), 'label', char(label(nm)), ...
                    'kind', char(c.Kind), 'pts', char(pts), 'tip', char(c.Description)); %#ok<AGROW>
            end
            obj.Html.Data = struct('items', {items});
        end
    end

    methods (Access = private)
        function pick(obj, name)
            if ~isempty(obj.OnPick) && strlength(name) > 0, obj.OnPick(name); end
        end

        function html = page(~)
            th = raman.app.ui.Theme.colors();
            hex = @(c) char(raman.app.ui.Theme.hex(c));
            acc = hex(th.Accent); bd = hex(th.Border); mut = hex(th.Muted); ink = hex(th.Text);
            font = char(raman.app.ui.Theme.font());
            css = [ ...
                '*{box-sizing:border-box}html,body{margin:0;font-family:"' font '",Segoe UI,sans-serif;' ...
                'font-size:11.5px;color:' ink ';background:transparent;overflow-y:auto}' ...
                '#g{display:grid;grid-template-columns:repeat(auto-fill,minmax(92px,1fr));gap:6px;padding:2px}' ...
                '.t{border:1px solid ' bd ';border-radius:9px;background:#fff;padding:5px 5px 4px;cursor:pointer;text-align:center}' ...
                '.t:hover{border-color:' acc ';box-shadow:0 2px 6px rgba(30,50,90,.10)}' ...
                '.t svg{width:100%;height:34px;display:block}' ...
                '.t polyline{fill:none;stroke:' acc ';stroke-width:1.8;vector-effect:non-scaling-stroke;stroke-linejoin:round}' ...
                '.t .ax{stroke:#C9D0DA;stroke-width:1;vector-effect:non-scaling-stroke}' ...
                '.t div{margin-top:2px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;color:' ink '}' ...
                '.t.c div{color:' mut '}'];
            js = [ ...
                'function setup(h){var G=document.getElementById("g");' ...
                ' function draw(){var D=h.Data||{}; var I=D.items||[]; if(!Array.isArray(I)) I=[I]; G.innerHTML="";' ...
                '  I.forEach(function(it){var t=document.createElement("div"); t.className="t"+(it.kind=="continuum"?" c":"");' ...
                '   t.title=(it.tip||it.label)+"  (click to add)";' ...
                '   t.innerHTML="<svg viewBox=\"0 0 100 40\" preserveAspectRatio=\"none\"><line class=ax x1=4 y1=37 x2=96 y2=37 />"+' ...
                '    "<line class=ax x1=4 y1=3 x2=4 y2=37 /><polyline points=\""+it.pts+"\"/></svg>";' ...
                '   var l=document.createElement("div"); l.textContent=it.label; t.appendChild(l);' ...
                '   t.addEventListener("click",function(){h.sendEventToMATLAB("pick",it.name);}); G.appendChild(t);});}' ...
                ' h.addEventListener("DataChanged",draw); draw();}'];
            css = raman.app.ui.Theme.retint(string(css));
            html = sprintf(['<!DOCTYPE html><html><head><meta charset="utf-8"><style>%s</style>' ...
                '<script>%s</script></head><body><div id="g"></div></body></html>'], css, js);
        end
    end
end

function p = thumbParams(c, p, X)
% Defaults that show the shape inside X: a centre or edge inside it, a width
% a fraction of it, a positive amplitude.
mid = mean(X); span = diff(X);
names = lower(string(c.paramNames));
for i = 1:numel(names)
    switch names(i)
        case {"xc", "x0"},          p(i) = mid;
        case "x1",                  p(i) = X(1) + 0.3 * span;
        case "x2",                  p(i) = X(1) + 0.7 * span;
        case {"w", "w1", "w2"},     p(i) = span / 12;
        case {"tau", "xt"},         p(i) = span / 5;
        case {"gamma"},             p(i) = span / 6;
        case {"a"},                 p(i) = max(abs(p(i)), 1);
        case {"a1"},                p(i) = 1;
        case {"a2"},                p(i) = 1 / span;
        case {"a3"},                p(i) = 1 / span^2;
        case {"alpha"},             p(i) = 1;
        case {"beta"},              p(i) = 0.8;
        case {"n"},                 p(i) = 0.6;
    end
end
end

function s = label(nm)
% "logisticPlateau" -> "Logistic plateau"; acronyms kept as such.
known = struct('mfl', "MFL", 'qepDrude', "QEP Drude", 'boseTail', "Bose tail");
if isfield(known, nm), s = known.(nm); return, end
s = regexprep(string(nm), "([a-z])([A-Z])", "$1 $2");
s = lower(s); s = upper(extractBefore(s, 2)) + extractAfter(s, 1);
end
