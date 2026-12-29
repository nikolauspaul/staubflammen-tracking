% analyse.m
% Statistische Auswertung der Einzelversuche aus results/.
% Fuer jedes Setup werden die Maximalwerte der Kenngroessen gemittelt
% (Mittelwert + Standardfehler), auf das Referenz-Setup ohne Hindernis
% normiert (dimensionslos) und gemittelte Zeitverlaeufe erzeugt.
%
% Braucht results/run_conditions.xlsx (Sheet "runs") mit den Versuchsbedingungen,
% Spalten siehe docs/run_conditions_vorlage.csv.

clear; clc; close all;

res_root = fullfile(pwd,'results');
rc_path  = fullfile(res_root,'run_conditions.xlsx');   % .csv geht auch
sheet_rc = 'runs';

out_root  = fullfile(pwd,'results_ANALYSE');
out_abs_p = fullfile(out_root,'ABSOLUT','plots');          ensure_dir(out_abs_p);
out_abs_t = fullfile(out_root,'ABSOLUT','tabellen');       ensure_dir(out_abs_t);
out_dim_p = fullfile(out_root,'DIMENSIONSLOS','plots');    ensure_dir(out_dim_p);
out_dim_t = fullfile(out_root,'DIMENSIONSLOS','tabellen'); ensure_dir(out_dim_t);
out_kur_p = fullfile(out_root,'KURVEN','plots');           ensure_dir(out_kur_p);
out_kur_t = fullfile(out_root,'KURVEN','tabellen');        ensure_dir(out_kur_t);
out_setups_root = fullfile(out_root,'SETUPS');             ensure_dir(out_setups_root);

%% Analyse-Parameter
SAVE_PLOTS  = true;
SAVE_TABLES = true;

MARKER  = 9;
JITTER  = 0.003;
REF_TOL = 1e-6;
DO_BOOT = true;     % Bootstrap fuer das Konfidenzintervall des Fit-Extremums
NBOOT   = 1000;

LIM.width_max_mm   = 395;
LIM.vtop_max_mm_s  = 2e4;
LIM.atop_max_mm_s2 = 2e6;
LIM.max_gap_interp = 5;
LIM.hampel_win     = 7;
LIM.hampel_sigma   = 3.0;

% Farben je Layout
C.raster3x3 = [0.30 0.55 0.90];
C.raster5x3 = [0.95 0.75 0.25];
C.leiter    = [0.90 0.40 0.40];
C.kreuz     = [0.35 0.70 0.40];
C.einzeln   = [0.95 0.60 0.15];
C.leer      = [0.55 0.55 0.55];

%% Kenngroessen: Spalte, Label, Kurzname, Modus, geglaettet bevorzugen
METR = {
 'h_mm',         'Hoehe h_{peak} [mm]',          'h_peak',     'max',    false;
 'v_top_mm_s',   'v_{oben,peak} [mm/s]',         'vtop_peak',  'max',    false;
 'width_mm',     'Breite width_{peak} [mm]',     'width_peak', 'max',    false;
 'A_mm2_glatt',  'Flaeche A_{peak} [mm^2]',      'A_peak',     'max',    true;
 'dA_dt_mm2_s',  '(dA/dt)_{peak} [mm^2/s]',      'dAdt_peak',  'maxabs', false
};

YLABS = containers.Map( ...
    {'h','vtop','atop','A','dAdt','width'}, ...
    {'Hoehe h [mm]','v_{oben} [mm/s]','a_{oben} [mm/s^2]','Flaeche A [mm^2]','dA/dt [mm^2/s]','Breite w [mm]'} );

COLMAP = struct( ...
    'h',     'h_mm', ...
    'vtop',  'v_top_mm_s', ...
    'A',     'A_mm2', ...
    'dAdt',  'dA_dt_mm2_s', ...
    'width', 'width_mm' ...
);

%% Versuchsbedingungen einlesen und csv-Dateien zuordnen
RC = read_rc_simple(rc_path, sheet_rc);

Meta = table;
Meta.video_key   = RC.video_key;
Meta.setup_key   = RC.setup_key;
Meta.setup_label = RC.setup_label;
Meta.mass_g      = RC.mass_g;
Meta.blockage    = RC.blockage;
Meta.layout      = RC.layout;
Meta.form        = RC.form;

Meta.csv_path = strings(height(Meta),1);
Meta.ok       = false(height(Meta),1);
for i = 1:height(Meta)
    vkey = char(Meta.video_key(i));
    fdir = fullfile(res_root, vkey);
    if exist(fdir,'dir') ~= 0
        L = dir(fullfile(fdir, '*_metrics.csv'));
        if isempty(L), L = dir(fullfile(fdir, 'metrics.csv'));  end
        if isempty(L), L = dir(fullfile(fdir, '*metrics*.csv')); end
        if ~isempty(L)
            Meta.csv_path(i) = string(fullfile(fdir, L(1).name));
            Meta.ok(i)       = true;
        end
    end
end
Meta = Meta(Meta.ok,:);
assert(~isempty(Meta), 'Keine *_metrics.csv in results/ gefunden.');
massen = unique(Meta.mass_g,'sorted');

%% ABSOLUT
for r = 1:size(METR,1)
    base = METR{r,1}; ylab = METR{r,2}; tag = METR{r,3};
    mode = METR{r,4}; prefer_glatt = METR{r,5};

    T_abs = cell2table(cell(0,8), 'VariableNames', ...
        {'mass_g','setup','blockage','Y','SEM','layout','form','quelle'});

    for m = massen.'
        M = Meta(Meta.mass_g==m,:); if isempty(M), continue; end

        Peaks = table('Size',[0 7], 'VariableTypes', ...
            {'string','string','double','double','double','string','string'}, ...
            'VariableNames', {'setup','quelle','blockage','Yrun','SEMrun','layout','form'});
        for i = 1:height(M)
            Ti = readtable(M.csv_path(i), 'VariableNamingRule','preserve');
            [yi, sem_i] = pick_series_peak(Ti, base, mode, prefer_glatt, LIM);
            Peaks = [Peaks; {M.setup_label(i), M.csv_path(i), M.blockage(i), yi, sem_i, M.layout(i), M.form(i)}]; %#ok<AGROW>
        end

        % Mittel je Setup
        setups_u = unique(Peaks.setup,'stable');
        Ag = table('Size',[numel(setups_u) 7], 'VariableTypes', ...
            {'string','double','double','double','string','string','string'}, ...
            'VariableNames', {'setup','blockage','Y','SEM','layout','form','quelle'});
        for k = 1:numel(setups_u)
            mask = Peaks.setup==setups_u(k);
            yv   = Peaks.Yrun(mask); yv = yv(isfinite(yv));
            Ag.setup(k)    = setups_u(k);
            Ag.blockage(k) = mean(Peaks.blockage(mask),'omitnan');
            Ag.Y(k)        = mean(yv,'omitnan');
            Ag.SEM(k)      = sem_of(yv);
            Ag.layout(k)   = Peaks.layout(find(mask,1,'first'));
            Ag.form(k)     = Peaks.form(find(mask,1,'first'));
            Ag.quelle(k)   = "<mean of run peaks>";
        end

        % Plot
        if SAVE_PLOTS
            f = figure('Visible','off','Position',[220 120 1100 760]); hold on; grid on; box on;
            x = 1:height(Ag);
            for i = 1:height(Ag)
                mk = pick_marker(Ag.form(i)); col = C.(safe_layout(Ag.layout(i)));
                if isfinite(Ag.SEM(i)), errorbar(x(i), Ag.Y(i), Ag.SEM(i), 'k', 'CapSize',4, 'LineWidth',1.0); end
                plot(x(i), Ag.Y(i), mk, 'MarkerSize',MARKER+2, 'MarkerFaceColor',col, ...
                     'MarkerEdgeColor','k', 'LineWidth',1.0);
            end
            set(gca,'XTick',x,'XTickLabel',cellstr(Ag.setup)); xtickangle(25);
            xlabel('Setup'); ylabel(ylab);
            title(sprintf('ABSOLUT - %gg - %s (Mean der Run-Peaks)', m, regexprep(ylab,'\\','')));
            yTop = max(Ag.Y + Ag.SEM, [], 'omitnan');
            if ~isfinite(yTop), yTop = max(Ag.Y,[],'omitnan'); end
            if ~isfinite(yTop) || yTop<=0, yTop = 1; end
            ylim([0, yTop*1.20]);
            saveas(f, fullfile(out_abs_p, sprintf('ABSOLUT_%gg_%s_AGG.png', m, tag)));
            close(f);
        end

        if SAVE_TABLES
            for i = 1:height(Ag)
                T_abs = [T_abs; {m, Ag.setup(i), Ag.blockage(i), Ag.Y(i), Ag.SEM(i), Ag.layout(i), Ag.form(i), Ag.quelle(i)}]; %#ok<AGROW>
            end
        end
    end

    if SAVE_TABLES
        writetable(T_abs, fullfile(out_abs_t, sprintf('_ABSOLUT_%s_by_setup_AGG.csv', tag)));
    end
end

%% DIMENSIONSLOS (normiert auf das leere Setup)
for r = 1:size(METR,1)
    base = METR{r,1}; ylab_full = METR{r,2}; tag = METR{r,3};
    mode = METR{r,4}; prefer_glatt = METR{r,5};

    T_dim = cell2table(cell(0,12), 'VariableNames', ...
        {'mass_g','setup','blockage','Y','Y_star','SEM','SEM_star','layout','form','quelle','M_ref','isRef'});
    T_fit = cell2table(cell(0,9), 'VariableNames', ...
        {'mass_g','metric','M_ref','a','b','c','R2','x_star','x_star_CI95'});

    for m = massen.'
        M = Meta(Meta.mass_g==m,:); if isempty(M), continue; end

        Peaks = table('Size',[0 7], 'VariableTypes', ...
            {'string','string','double','double','double','string','string'}, ...
            'VariableNames', {'setup','quelle','blockage','Yrun','SEMrun','layout','form'});
        for i = 1:height(M)
            Ti = readtable(M.csv_path(i), 'VariableNamingRule','preserve');
            [yi, sem_i] = pick_series_peak(Ti, base, mode, prefer_glatt, LIM);
            Peaks = [Peaks; {M.setup_label(i), M.csv_path(i), M.blockage(i), yi, sem_i, M.layout(i), M.form(i)}]; %#ok<AGROW>
        end

        % Mittel je Setup
        setups_u = unique(Peaks.setup,'stable');
        Ag = table('Size',[numel(setups_u) 7], 'VariableTypes', ...
            {'string','double','double','double','string','string','string'}, ...
            'VariableNames', {'setup','blockage','Y','SEM','layout','form','quelle'});
        for k = 1:numel(setups_u)
            mask = Peaks.setup==setups_u(k);
            yv   = Peaks.Yrun(mask); yv = yv(isfinite(yv));
            Ag.setup(k)    = setups_u(k);
            Ag.blockage(k) = mean(Peaks.blockage(mask),'omitnan');
            Ag.Y(k)        = mean(yv,'omitnan');
            Ag.SEM(k)      = sem_of(yv);
            Ag.layout(k)   = Peaks.layout(find(mask,1,'first'));
            Ag.form(k)     = Peaks.form(find(mask,1,'first'));
            Ag.quelle(k)   = "<mean of run peaks>";
        end

        % Referenz bestimmen: Layout "leer" bzw. Blockage 0,
        % sonst das Setup mit der kleinsten Blockage
        x = Ag.blockage; y = Ag.Y; ye = Ag.SEM;
        ref_idx = strcmpi(cellstr(Ag.layout),'leer') | abs(x) < REF_TOL;
        pos_ref = ref_idx & (y>0);
        if any(pos_ref)
            M_ref = median(y(pos_ref),'omitnan'); ref_flag = pos_ref;
        else
            pos_all = (y>0) & isfinite(x);
            if any(pos_all)
                [~,ix] = min(x(pos_all)); pos_ids = find(pos_all);
                M_ref = y(pos_ids(ix)); ref_flag = false(size(y)); ref_flag(pos_ids(ix)) = true;
            else
                M_ref = 1; ref_flag = false(size(y));
            end
        end
        if ~isfinite(M_ref) || M_ref<=0, M_ref = 1; end

        ystar  = y ./ M_ref;
        yestar = ye ./ max(M_ref, eps);

        [xsort, idx] = sort(x,'ascend','MissingPlacement','last');
        ysort  = y(idx); ystars = ystar(idx); yes = ye(idx); yestars = yestar(idx);
        Ms     = Ag(idx,:); ref_s = ref_flag(idx);

        % Plot + quadratischer Fit
        b = [NaN;NaN;NaN]; R2 = NaN; x_star = NaN; xstar_CI = [NaN NaN];
        if SAVE_PLOTS
            f = figure('Visible','off','Position',[220 120 1100 780]); hold on; grid on; box on;

            hRef = yline(1,'--','Color',[0.65 0.65 0.65],'LineWidth',1,'DisplayName','Referenz (1)');

            for i = 1:height(Ms)
                xj  = xsort(i) + (rand-0.5)*JITTER/2;
                mk  = pick_marker(Ms.form(i));
                col = C.(safe_layout(Ms.layout(i)));
                if isfinite(yestars(i)), errorbar(xj, ystars(i), yestars(i), 'k', 'CapSize',4, 'LineWidth',0.8); end
                plot(xj, ystars(i), mk, 'MarkerSize',MARKER+2, 'MarkerFaceColor',col, ...
                     'MarkerEdgeColor','k', 'LineWidth',1.0);
            end

            % Dummy-Handles fuer die Legende
            layouts_used = unique(cellstr(Ms.layout));
            hL = gobjects(0); lblL = {};
            for ii = 1:numel(layouts_used)
                lay = layouts_used{ii};
                col = [0.5 0.5 0.5]; try, col = C.(safe_layout(lay)); end
                h = plot(nan, nan, 'o', 'MarkerSize',MARKER+2, 'MarkerFaceColor',col, 'MarkerEdgeColor','k', 'LineWidth',1.0);
                hL(end+1) = h; lblL{end+1} = sprintf('Layout: %s', lay); %#ok<AGROW,SAGROW>
            end

            forms_used = unique(cellstr(Ms.form));
            hF = gobjects(0); lblF = {};
            for ii = 1:numel(forms_used)
                fstr = forms_used{ii}; mk = pick_marker(fstr);
                h = plot(nan, nan, mk, 'MarkerSize',MARKER+2, 'MarkerFaceColor',[1 1 1], 'MarkerEdgeColor','k', 'LineWidth',1.0);
                hF(end+1) = h; lblF{end+1} = sprintf('Form: %s', fstr); %#ok<AGROW,SAGROW>
            end

            hFit = gobjects(0);
        end

        % quadratischer Fit y* = a x^2 + b x + c, Extremum bei x* = -b/(2a)
        good = isfinite(xsort) & isfinite(ystars);
        if sum(good) >= 3
            X  = [xsort(good).^2, xsort(good), ones(sum(good),1)];
            b  = X \ ystars(good);

            yhat = X*b;
            R2 = 1 - sum((ystars(good)-yhat).^2) / max(sum((ystars(good)-mean(ystars(good))).^2), eps);
            if b(1)~=0 && isfinite(b(1)), x_star = -b(2)/(2*b(1)); end

            if SAVE_PLOTS
                xx = linspace(min(xsort(good)), max(xsort(good)), 200);
                yy = b(1)*xx.^2 + b(2)*xx + b(3);
                hFit = plot(xx, yy, '-', 'Color',[0 0 0], 'LineWidth',1.3, 'DisplayName','Quadratischer Fit');
            end

            if DO_BOOT
                xv = xsort(good); yv = ystars(good);
                xstar_boot = nan(NBOOT,1); rng(42);
                for bi = 1:NBOOT
                    idxb = randi(numel(xv), numel(xv), 1);
                    xb = xv(idxb); yb = yv(idxb);
                    Xb = [xb.^2, xb, ones(numel(xb),1)];
                    if rank(Xb) >= 3
                        bb = Xb \ yb;
                        if isfinite(bb(1)) && bb(1)~=0, xstar_boot(bi) = -bb(2)/(2*bb(1)); end
                    end
                end
                xstar_boot = xstar_boot(isfinite(xstar_boot));
                if ~isempty(xstar_boot), xstar_CI = prctile(xstar_boot, [2.5 97.5]); end
            end
        end

        if SAVE_PLOTS
            handles = gobjects(0); labels = {};
            if isgraphics(hRef), handles(end+1) = hRef; labels{end+1} = 'Referenz (1)'; end
            if ~isempty(hFit) && isgraphics(hFit), handles(end+1) = hFit; labels{end+1} = 'Quadratischer Fit'; end
            handles = [handles, hL(:).', hF(:).']; labels = [labels, lblL(:).', lblF(:).'];
            if ~isempty(handles)
                leg = legend(handles, labels, 'Location','bestoutside', 'Interpreter','none');
                try, leg.Title.String = 'Legende (Farbe=Layout, Marker=Form, Linie=Fit)'; end
            end

            xlabel('Blockage-Rate [-]');
            ylabel(sprintf('%s* (rel. Referenz)', regexprep(ylab_full,'\\','')));
            title(sprintf('DIMENSIONSLOS - %gg - %s', m, regexprep(ylab_full,'\\','')));
            saveas(f, fullfile(out_dim_p, sprintf('DIMENSIONSLOS_%gg_%s_AGG.png', m, tag)));
            close(f);
        end

        % Tabellen
        if SAVE_TABLES
            for i = 1:height(Ms)
                T_dim = [T_dim; {m, Ms.setup(i), xsort(i), ysort(i), ystars(i), ...
                                 yes(i), yestars(i), Ms.layout(i), Ms.form(i), Ms.quelle(i), ...
                                 M_ref, logical(ref_s(i))}]; %#ok<AGROW>
            end
            T_fit = [T_fit; {m, base, M_ref, b(1), b(2), b(3), R2, x_star, xstar_CI}]; %#ok<AGROW>
        end
    end

    if SAVE_TABLES
        writetable(T_dim, fullfile(out_dim_t, sprintf('_DIMENSIONSLOS_%s_by_setup_AGG.csv', tag)));
        writetable(T_fit, fullfile(out_dim_t, sprintf('_DIMENSIONSLOS_%s_fit_AGG.csv', tag)));
    end
end

%% KURVEN (gemittelte Verlaeufe je Setup)
for m = massen.'
    M = Meta(Meta.mass_g==m,:); if isempty(M), continue; end
    setups_u = unique(M.setup_label, 'stable');
    VARS     = {'h','vtop','atop','A','dAdt','width'};
    SetupTables = containers.Map('KeyType','char','ValueType','any');

    for vi = 1:numel(VARS)
        vname = VARS{vi}; ylab = YLABS(vname); tag = vname;

        Agg = struct; list_safe = {};
        for k = 1:numel(setups_u)
            setupk = setups_u(k);
            Mk = M(M.setup_label==setupk,:); if isempty(Mk), continue; end

            runs = struct('t',{},'y',{});
            for i = 1:height(Mk)
                Ti = readtable(Mk.csv_path(i),'VariableNamingRule','preserve');
                if ~any(strcmp('t_phys_s', Ti.Properties.VariableNames)), continue; end
                t = Ti.t_phys_s(:); if isempty(t), continue; end
                t = t - t(1);

                switch vname
                    case 'h'
                        y = pick_mean(Ti, COLMAP.h, LIM);
                    case 'vtop'
                        y = pick_mean(Ti, COLMAP.vtop, LIM); y(~isnan(y) & y<=0) = NaN;
                    case 'A'
                        y = pick_mean_prefA(Ti, LIM);
                    case 'dAdt'
                        if any(strcmp('dA_dt_mm2_s', Ti.Properties.VariableNames))
                            y = Ti.dA_dt_mm2_s(:); y(~isnan(y) & y<=0) = NaN;
                            y = clean_series(Ti, y, 'dA_dt_mm2_s', LIM);
                        else
                            Ause = pick_mean_prefA(Ti, LIM);
                            y    = gradient(Ause, t); y(~isnan(y) & y<=0) = NaN;
                            y    = clean_series(Ti, y, 'dA_dt_mm2_s', LIM);
                        end
                    case 'width'
                        y = pick_mean(Ti, 'width_lin_mm', LIM);
                        if all(isnan(y)), y = pick_mean(Ti, COLMAP.width, LIM); end
                    case 'atop'
                        % Beschleunigung der Flammenspitze aus v_oben
                        v = pick_mean(Ti, COLMAP.vtop, LIM); v(~isnan(v) & v<=0) = NaN;
                        y = gradient(v, t); y = clean_series(Ti, y, 'a_top_mm_s2', LIM);
                    otherwise
                        y = nan(size(t));
                end

                if numel(y) ~= numel(t), y = y(:); end
                runs(end+1).t = t(:); %#ok<AGROW>
                runs(end).y   = y(:);
            end
            if isempty(runs), continue; end

            % Resampling auf gemeinsames Grid
            [t_grid, y_mean, y_sem] = avg_on_common_grid(runs);
            if isempty(t_grid), continue; end

            safeLbl = matlab.lang.makeValidName(char(setupk));
            Agg.(safeLbl) = struct('t', t_grid, 'y', y_mean, 's', y_sem, ...
                                   'layout', M.layout(find(M.setup_label==setupk,1,'first')), ...
                                   'form',   M.form(  find(M.setup_label==setupk,1,'first')) );
            list_safe{end+1} = safeLbl; %#ok<SAGROW>

            if ~isKey(SetupTables, safeLbl)
                TT = table(t_grid, 'VariableNames', {'t_phys_s'});
            else
                TT = SetupTables(safeLbl);
                if height(TT) ~= numel(t_grid)
                    t_common = max(TT.t_phys_s(1), t_grid(1)) : min(TT.t_phys_s(end), t_grid(end));
                    if isempty(t_common), continue; end
                    TT = resample_table_to(TT, t_common(:));
                    [y_mean, y_sem] = interp_to_grid(t_grid, y_mean, y_sem, t_common(:));
                    t_grid = t_common(:);
                end
            end
            TT.([vname '_mean']) = y_mean;
            TT.([vname '_sem'])  = y_sem;
            SetupTables(safeLbl) = TT;
        end

        if isempty(list_safe), continue; end

        % Uebersichtsplot pro Variable
        if SAVE_PLOTS
            f = figure('Visible','off','Position',[220 120 1100 760]); hold on; grid on; box on;
            H = []; L = {};
            for s = 1:numel(list_safe)
                safeLbl = list_safe{s};
                si = Agg.(safeLbl); t_grid = si.t; ym = si.y; ys = si.s;

                if numel(t_grid) > 1
                    dt_loc  = median(diff(t_grid), 'omitnan');
                    maxGapN = max(1, round(0.03 / max(dt_loc, eps)));
                    ym_plot = fillmissing(ym, 'linear', 'MaxGap', maxGapN);
                    ys_plot = fillmissing(ys, 'linear', 'MaxGap', maxGapN);
                else
                    ym_plot = ym; ys_plot = ys;
                end

                if ~isempty(ys_plot) && any(isfinite(ys_plot))
                    y1 = ym_plot - ys_plot; y2 = ym_plot + ys_plot;
                    patch([t_grid; flipud(t_grid)], [y1; flipud(y2)], [0 0 0], 'FaceAlpha',0.10, 'EdgeColor','none');
                end
                h = plot(t_grid, ym_plot, '-', 'LineWidth', 1.8);
                H(end+1) = h; %#ok<AGROW>
                L{end+1} = strrep(safeLbl,'_',' '); %#ok<SAGROW>
            end
            xlabel('t_{phys} [s]'); ylabel(ylab);
            title(sprintf('KURVEN - %gg - %s (Mean +- SEM je Setup)', m, regexprep(ylab,'\\','')));
            if ~isempty(H), legend(H(:).', L, 'Location','bestoutside'); end
            saveas(f, fullfile(out_kur_p, sprintf('KURVEN_%gg_%s_MEAN.png', m, tag)));
            close(f);
        end

        if SAVE_TABLES
            Tm = table(Agg.(list_safe{1}).t, 'VariableNames', {'t_phys_s'});
            Ts = table(Agg.(list_safe{1}).t, 'VariableNames', {'t_phys_s'});
            for s = 1:numel(list_safe)
                safeLbl = list_safe{s}; si = Agg.(safeLbl);
                Tm.(safeLbl) = si.y;
                Ts.(safeLbl) = si.s;
            end
            writetable(Tm, fullfile(out_kur_t, sprintf('KURVEN_%gg_%s_MEAN.csv', m, tag)));
            writetable(Ts, fullfile(out_kur_t, sprintf('KURVEN_%gg_%s_SEM.csv',  m, tag)));

            for s = 1:numel(list_safe)
                safeLbl = list_safe{s}; si = Agg.(safeLbl);
                setup_dir = fullfile(out_setups_root, safeLbl); ensure_dir(setup_dir);

                Tsetup = table(si.t, si.y, si.s, 'VariableNames', {'t_phys_s',[vname '_mean'],[vname '_sem']});
                writetable(Tsetup, fullfile(setup_dir, sprintf('SETUP_%s_%gg_%s_MEAN_SEM.csv', safeLbl, m, vname)));

                if SAVE_PLOTS
                    fS = figure('Visible','off','Position',[760 240 720 480]); hold on; grid on; box on;
                    t_loc = si.t; y_loc = si.y; s_loc = si.s;
                    if numel(t_loc) > 1
                        dt_loc  = median(diff(t_loc), 'omitnan');
                        maxGapN = max(1, round(0.03 / max(dt_loc, eps)));
                        y_plot  = fillmissing(y_loc, 'linear', 'MaxGap', maxGapN);
                        s_plot  = fillmissing(s_loc, 'linear', 'MaxGap', maxGapN);
                    else
                        y_plot = y_loc; s_plot = s_loc;
                    end
                    if any(isfinite(s_plot))
                        y1 = y_plot - s_plot; y2 = y_plot + s_plot;
                        patch([t_loc; flipud(t_loc)], [y1; flipud(y2)], [0 0 0], 'FaceAlpha',0.10, 'EdgeColor','none');
                    end
                    plot(t_loc, y_plot, '-', 'LineWidth',1.8);
                    xlabel('t_{phys} [s]'); ylabel(ylab);
                    title(sprintf('Setup %s - %gg - %s', strrep(safeLbl,'_',' '), m, ylab));
                    saveas(fS, fullfile(setup_dir, sprintf('SETUP_%s_%gg_%s_MEAN.png', safeLbl, m, vname)));
                    close(fS);
                end
            end
        end
    end

    if SAVE_TABLES
        keysS = keys(SetupTables);
        for ks = 1:numel(keysS)
            safeLbl = keysS{ks};
            setup_dir = fullfile(out_setups_root, safeLbl); ensure_dir(setup_dir);
            TT = SetupTables(safeLbl);
            writetable(TT, fullfile(setup_dir, sprintf('SETUP_%s_%gg_ALLVARS_MEAN_SEM.csv', safeLbl, m)));
        end
    end
end

fprintf('\nFertig %s\n', out_root);


%% Hilfsfunktionen
function ensure_dir(p)
    if isstring(p), p = char(p); end
    if exist(p,'dir')==0, mkdir(p); end
end

function RC = read_rc_simple(rc_path, sheet_name)
    assert(exist(rc_path,'file')~=0, ['Fehlt: ' rc_path]);
    [~,~,ext] = fileparts(rc_path);
    if strcmpi(ext,'.csv')
        T = readtable(rc_path, 'TextType','string', 'VariableNamingRule','preserve');
    else
        T = readtable(rc_path, 'Sheet', sheet_name, 'TextType','string', 'VariableNamingRule','preserve');
    end
    need = {'video','setup','maisstärke_g','grundflaeche_mm2','blockage_mm2/mm2','layout','form'};
    cols = T.Properties.VariableNames; miss = {};
    for i = 1:numel(need)
        if ~any(strcmpi(need{i}, cols)), miss{end+1} = need{i}; end %#ok<AGROW>
    end
    if ~isempty(miss)
        error(['run_conditions: fehlende Spalten: ' strjoin(miss, ', ')]);
    end
    RC = table;
    RC.video_key   = lower(strtrim(string(T.video)));
    RC.setup_key   = lower(strtrim(string(T.setup)));
    RC.setup_label = strtrim(string(T.setup));
    RC.mass_g      = str2double(string(T.('maisstärke_g')));

    br = T.('blockage_mm2/mm2');
    if ~isnumeric(br)
        brS = replace(strtrim(string(br)), ",", ".");
        brS = replace(brS, "%", "");
        br  = str2double(brS);
    end
    if max(br,[],'omitnan') > 1.5, br = br/100; end   % Prozent -> Anteil
    RC.blockage = br;
    RC.layout   = lower(strtrim(string(T.layout)));
    RC.form     = lower(strtrim(string(T.form)));
end

function mk = pick_marker(formVal)
    f = lower(strtrim(string(formVal)));
    if startsWith(f,"dn") || contains(f,"rohr")
        mk = 'o';
    elseif startsWith(f,"rp") || contains(f,"rechteck")
        mk = 's';
    else
        mk = 'd';
    end
end

function key = safe_layout(s)
    ss = lower(strtrim(string(s)));
    switch ss
        case 'raster3x3', key = 'raster3x3';
        case 'raster5x3', key = 'raster5x3';
        case 'leiter',    key = 'leiter';
        case 'kreuz',     key = 'kreuz';
        case 'einzeln',   key = 'einzeln';
        case 'leer',      key = 'leer';
        otherwise,        key = 'einzeln';
    end
end

function [y_peak, sem_at_peak] = pick_series_peak(T, base, mode, prefer_glatt, LIM) %#ok<INUSL>
    % mode ist im Moment nicht ausgewertet, es wird immer der Maximalwert genommen
    ycol = [base '_mean'];
    if any(strcmp(ycol, T.Properties.VariableNames))
        y = T.(ycol);
    else
        if prefer_glatt && strcmp(base,'A_mm2_glatt') && any(strcmp('A_mm2',T.Properties.VariableNames))
            y = T.('A_mm2');
        elseif any(strcmp(base,T.Properties.VariableNames))
            y = T.(base);
        elseif strcmp(base,'A_mm2_glatt') && any(strcmp('A_mm2_mean',T.Properties.VariableNames))
            y = T.A_mm2_mean;
        else
            y = nan(height(T),1);
        end
    end
    y = y(:);
    y = clean_series(T, y, base, LIM);

    pos = isfinite(y) & (y > 0);
    if ~any(pos), y_peak = NaN; sem_at_peak = NaN; return; end
    y_pos = y; y_pos(~pos) = -inf;

    % Peakindex
    [~,ix] = max(y_pos, [], 'omitnan');
    if isempty(ix) || ~isfinite(ix), ix = 1; end
    y_peak = y(ix);

    scol = [base '_sem'];
    if any(strcmp(scol, T.Properties.VariableNames))
        s = T.(scol);
        if numel(s)>=ix && isfinite(s(ix)), sem_at_peak = s(ix); else, sem_at_peak = NaN; end
    else
        sem_at_peak = NaN;
    end
end

function y = pick_mean(T, base, LIM)
    if nargin<3, LIM = struct; end
    ycol = [base '_mean'];
    if any(strcmp(ycol, T.Properties.VariableNames))
        y = T.(ycol);
    elseif any(strcmp(base, T.Properties.VariableNames))
        y = T.(base);
    else
        y = nan(height(T),1);
    end
    y = clean_series(T, y, base, LIM);
end

function A = pick_mean_prefA(T, LIM)
    if any(strcmp('A_mm2_glatt_mean', T.Properties.VariableNames))
        A = T.A_mm2_glatt_mean;
    elseif any(strcmp('A_mm2_mean', T.Properties.VariableNames))
        A = T.A_mm2_mean;
    elseif any(strcmp('A_mm2_glatt', T.Properties.VariableNames))
        A = T.A_mm2_glatt;
    elseif any(strcmp('A_mm2', T.Properties.VariableNames))
        A = T.A_mm2;
    else
        A = nan(height(T),1);
    end
    A = clean_series(T, A(:), 'A_mm2', LIM);
end

function s = sem_of(x)
    x = x(isfinite(x)); n = numel(x);
    if n<=1, s = NaN; else, s = std(x,0,'omitnan')/sqrt(n); end
end

function [t_grid, y_mean, y_sem] = avg_on_common_grid(runs)
    % alle Laeufe eines Setups auf ein gemeinsames Zeitraster bringen und mitteln
    if isempty(runs), t_grid=[]; y_mean=[]; y_sem=[]; return; end
    MAX_GAP_FILL_S = 0.03;

    t0 = inf; t1 = -inf; dts = [];
    for i = 1:numel(runs)
        ti = runs(i).t; if isempty(ti), continue; end
        t0 = min(t0, ti(1)); t1 = max(t1, ti(end));
        if numel(ti) >= 2, dts(end+1) = median(diff(ti), 'omitnan'); end %#ok<AGROW>
    end
    if ~isfinite(t0) || ~isfinite(t1) || t1<=t0, t_grid=[]; y_mean=[]; y_sem=[]; return; end
    dt = median(dts, 'omitnan'); if ~isfinite(dt) || dt<=0, dt=1/1000; end
    t_grid = (t0:dt:t1).';

    Y = nan(numel(t_grid), numel(runs));
    for i = 1:numel(runs)
        ti = runs(i).t; yi = runs(i).y;
        if numel(ti) < 2, continue; end
        valid = isfinite(ti) & isfinite(yi);
        ti = ti(valid); yi = yi(valid);
        if numel(ti) < 2, continue; end
        inside = (t_grid >= ti(1)) & (t_grid <= ti(end));
        Y(inside, i) = interp1(ti, yi, t_grid(inside), 'linear', NaN);
    end

    y_mean = mean(Y, 2, 'omitnan');
    y_sem  = nan(size(y_mean));
    for j = 1:numel(t_grid)
        row = Y(j,:); row = row(isfinite(row)); n = numel(row);
        if n==0, y_sem(j)=NaN; elseif n==1, y_sem(j)=0; else, y_sem(j)=std(row,0,'omitnan')/sqrt(n); end
    end

    maxGapN = max(1, round(MAX_GAP_FILL_S / max(dt, eps)));
    y_mean = fillmissing(y_mean, 'linear', 'MaxGap', maxGapN);
    y_sem  = fillmissing(y_sem,  'linear', 'MaxGap', maxGapN);
end

function TT2 = resample_table_to(TT, t_new)
    t_old = TT.t_phys_s(:);
    TT2   = table(t_new, 'VariableNames', {'t_phys_s'});
    vars  = TT.Properties.VariableNames;
    vars  = vars(~strcmp(vars,'t_phys_s'));
    for i = 1:numel(vars)
        v = TT.(vars{i});
        TT2.(vars{i}) = interp1(t_old, v, t_new, 'linear', NaN);
    end
end

function [ymean_new, ysem_new] = interp_to_grid(t_old, ymean_old, ysem_old, t_new)
    ymean_new = interp1(t_old, ymean_old, t_new, 'linear', NaN);
    if isempty(ysem_old), ysem_new = nan(size(t_new));
    else, ysem_new = interp1(t_old, ysem_old, t_new, 'linear', NaN);
    end
end

function y = clean_series(T, y, name, LIM)
    % Ausreisser und physikalisch unplausible Werte entfernen
    if nargin<4, LIM = struct; end
    y = y(:);

    % Tail-Trim: alles nach dem letzten gueltigen Frame weg
    i_last = ref_last_good_idx(T);
    if isfinite(i_last) && i_last > 0 && i_last < numel(y), y(i_last+1:end) = NaN; end

    nm = lower(string(name));
    if contains(nm,'width')
        y(y<=0) = NaN; if isfield(LIM,'width_max_mm'), y(y > LIM.width_max_mm) = NaN; end
    elseif contains(nm,'v_top')
        if isfield(LIM,'vtop_max_mm_s'), y(~isnan(y) & abs(y)>LIM.vtop_max_mm_s) = NaN; end
    elseif contains(nm,'a_top')
        if isfield(LIM,'atop_max_mm_s2'), y(~isnan(y) & abs(y)>LIM.atop_max_mm_s2) = NaN; end
    elseif contains(nm,'dA_dt') || contains(nm,'a_mm2')
        y(y<=0) = NaN;
    elseif contains(nm,'h_mm')
        y(y<0) = NaN;
    end

    win  = getfield_with_default(LIM,'hampel_win',7);
    nsig = getfield_with_default(LIM,'hampel_sigma',3.0);
    y = hampel_nan(y, win, nsig);

    maxgap = getfield_with_default(LIM,'max_gap_interp',5);
    try, y = fillmissing(y, 'linear', 'MaxGap', maxgap); catch, end
end

function v = getfield_with_default(S, f, d)
    if isstruct(S) && isfield(S,f), v = S.(f); else, v = d; end
end

function y = hampel_nan(y, win, nsig)
    % Hampel-Filter, der mit NaNs umgehen kann
    if nargin<2, win=7; end
    if nargin<3, nsig=3.0; end
    y = y(:);
    med   = movmedian(y, win, 'omitnan');
    absdv = movmad(y, win, 1, 'omitnan');
    k = nsig * 1.4826 * absdv;
    bad = abs(y - med) > k;
    y(bad) = NaN;
end

function i_last = ref_last_good_idx(T)
    i_last = NaN; cand = [];
    if any(strcmp('A_mm2', T.Properties.VariableNames)),           cand = T.A_mm2(:);
    elseif any(strcmp('A_mm2_glatt', T.Properties.VariableNames)), cand = T.A_mm2_glatt(:);
    elseif any(strcmp('A_mm2_mean', T.Properties.VariableNames)),  cand = T.A_mm2_mean(:);
    elseif any(strcmp('h_mm', T.Properties.VariableNames)),        cand = T.h_mm(:);
    elseif any(strcmp('h_mm_mean', T.Properties.VariableNames)),   cand = T.h_mm_mean(:);
    end
    if ~isempty(cand)
        good = isfinite(cand) & (cand > 0); idx = find(good);
        i_last = iff(~isempty(idx), idx(end), 1);
    else
        i_last = 0;
    end
end

function y = iff(cond, a, b)
    if cond, y=a; else, y=b; end
end
