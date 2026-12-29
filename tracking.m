% tracking.m
% Einzelanalyse eines Hochgeschwindigkeitsvideos einer Staubflamme.
% Segmentiert die Flamme ueber den Rotkanal, bestimmt Hoehe, Breite, Flaeche
% und Geschwindigkeiten und speichert die Zeitreihen als csv/xlsx/mat.
%
% Laeuft entweder alleine (Video wird per Dialog gewaehlt) oder ueber
% batch_tracking.m (dann ist RUN_FROM_BATCH gesetzt und video_datei vorgegeben).
%
% Nikolaus Klingenstein, Masterarbeit, Montanuniversitaet Leoben, 2025

is_batch = exist('RUN_FROM_BATCH','var') && RUN_FROM_BATCH;

if is_batch
    fprintf('[tracking] Batch-Run\n');
else
    fprintf('[tracking] Manueller Modus\n');
    clear; clc; close all;
    is_batch = false;
    clear video_datei
end

FORCE_CALIBRATE = false;   % true = mm/px neu ueber zwei Klickpunkte bestimmen

%% Parameter (Erklaerung siehe docs/parameter.md)
mm_pro_pixel       = 0.678;
fps_phys           = 1519.889;
schwelle_rot       = 0.40;
min_flaeche_start  = 300;
morph_radius       = 1;
min_flaeche_frame  = 180;
min_col_height_px  = 5;
use_fixed_window   = true;
max_phys_window_s  = 0.35;
glattN_lin         = 7;
glattN_flaeche     = 15;
w_med_top_frames   = 5;

use_consistency           = true;
N_consistency             = 5;
K_consistency             = 3;
consistency_delay_frames  = 100;

use_min_bbox       = true;
min_bbox_w_px      = 25;
min_bbox_h_px      = 25;

use_bottom_gate          = true;
gate_from_bottom_mm      = 300;
use_gate_after_time      = true;
gate_start_phys_s        = 0.25;
interp_max_gap_frames    = 175;

speichere_jeden    = 10;
schreibe_csv       = true;
schreibe_xlsx      = true;
speichere_mat      = true;

%% Video laden
if ~exist('video_datei','var') || isempty(video_datei)
    [fn, pfad] = uigetfile({'*.mp4;*.mov','Video (*.mp4,*.mov)'}, 'Video waehlen');
    if isequal(fn,0), return; end
    video_datei = fullfile(pfad, fn);
end
[~, basisname] = fileparts(video_datei);
vr = VideoReader(video_datei);

%% Laengen-Kalibrierung
do_calibrate        = ~is_batch && FORCE_CALIBRATE;
calib_offset_frames = 320;
calib_frame_index   = [];
known_length_mm     = [];

if do_calibrate
    % hellen Frame suchen (kurz nach dem Start)
    if isempty(calib_frame_index)
        vr.CurrentTime = 0;
        k_scan = 0; lit_k = [];
        while hasFrame(vr)
            k_scan = k_scan + 1;
            frame = readFrame(vr);
            R  = im2double(frame(:,:,1));
            bw = (R > schwelle_rot);
            if morph_radius > 0, bw = imopen(bw, strel('disk',morph_radius)); end
            bw = imfill(bw,'holes');
            bw = bwareaopen(bw, min_flaeche_frame);
            if nnz(bw) >= min_flaeche_start
                lit_k = k_scan + max(0,calib_offset_frames);
                break
            end
        end
        if isempty(lit_k), lit_k = 1; end
        calib_frame_index = lit_k;
    end

    vr.CurrentTime = (calib_frame_index-1)/vr.FrameRate;
    frame_cal = readFrame(vr);

    figure('Color','w'); imshow(frame_cal);
    title(sprintf('Kalibrierung (Frame %d): 2 Punkte anklicken', calib_frame_index));
    hold on; [x,y] = ginput(2); plot(x,y,'r.-','LineWidth',2,'MarkerSize',16);
    pxDist = hypot(diff(x), diff(y));
    if isempty(known_length_mm), known_length_mm = input('Distanz [mm]: '); end

    mm_per_px_raw = known_length_mm / pxDist;
    mm_pro_pixel  = mm_per_px_raw;

    % Massstab zur Kontrolle einzeichnen
    scale_mm = 100; scale_px = scale_mm / mm_pro_pixel;
    x0 = 40; y0 = size(frame_cal,1) - 40;
    plot([x0 x0+scale_px], [y0 y0], 'g-', 'LineWidth', 3);
    text(x0, y0-10, sprintf('%d mm', scale_mm), 'Color','g', 'FontSize',11, 'FontWeight','bold');
    out_dir_cal = fullfile(pwd, 'results', '_calibration');
    if ~isfolder(out_dir_cal), mkdir(out_dir_cal); end
    saveas(gcf, fullfile(out_dir_cal, sprintf('scale_check_frame%05d.png', calib_frame_index)));
    close(gcf);
    vr.CurrentTime = 0;
end

bild_h    = vr.Height;
bild_b    = vr.Width;
fps_datei = vr.FrameRate;

nutze_morph = (morph_radius > 0);
if nutze_morph, SE = strel('disk', morph_radius); end

%% Ausgabeordner
out_dir  = fullfile(pwd, 'results', basisname);
ovl_dir  = fullfile(out_dir, 'overlay_frames');
spy_dir  = fullfile(out_dir, 'spy_frames');
hist_dir = fullfile(out_dir, 'hist_frames');
if ~isfolder(out_dir),  mkdir(out_dir);  end
if ~isfolder(ovl_dir),  mkdir(ovl_dir);  end
if ~isfolder(spy_dir),  mkdir(spy_dir);  end
if ~isfolder(hist_dir), mkdir(hist_dir); end

log_dir  = fullfile(pwd, 'results');
if ~isfolder(log_dir), mkdir(log_dir); end
log_csv  = fullfile(log_dir, '_master_params_log.csv');
log_xlsx = fullfile(log_dir, '_master_params_log.xlsx');

%% Startframe (Zuendzeitpunkt)
vr.CurrentTime = 0;
k_all = 0; start_k = [];
while hasFrame(vr)
    k_all = k_all + 1;
    frame = readFrame(vr);
    R  = im2double(frame(:,:,1));
    bw = (R > schwelle_rot);
    if nutze_morph, bw = imopen(bw, SE); end
    bw = imfill(bw,'holes');
    bw = bwareaopen(bw, min_flaeche_frame);
    if nnz(bw) >= min_flaeche_start
        start_k = k_all; break;
    end
end
if isempty(start_k), error('Kein Start gefunden'); end

fprintf('Start: %s | Frame %d | t_video=%.3f s | t_phys=%.6f s\n', ...
    basisname, start_k, (start_k-1)/fps_datei, (start_k-1)/fps_phys);

%% Pre-Tracking
vr.CurrentTime = (start_k - 1) / fps_datei;
N_gesamt = floor(vr.Duration * fps_datei);
N        = N_gesamt - start_k + 1;

if use_fixed_window
    N_win = floor(max_phys_window_s * fps_phys) + 1;
    N     = min(N, N_win);
end

if use_bottom_gate
    gate_y_px = bild_h - round(gate_from_bottom_mm / mm_pro_pixel) + 1;
    gate_y_px = min(max(gate_y_px,1), bild_h);
else
    gate_y_px = [];
end

oben_y     = nan(N,1);
unten_y    = nan(N,1);
links_x    = nan(N,1);
rechts_x   = nan(N,1);
flaeche_px = nan(N,1);

if use_consistency
    recent = false(1, N_consistency);
    K_consistency = min(K_consistency, N_consistency);
end

gate_active   = false;
t_gate_phys_s = NaN;
gate_reason   = "";

%% Tracking-Schleife
for k = 1:N
    if ~hasFrame(vr), N = k-1; break; end
    frame = readFrame(vr);
    R = im2double(frame(:,:,1));

    bw_raw = (R > schwelle_rot);
    if nutze_morph, bw_raw = imopen(bw_raw, SE); end
    bw_raw = imfill(bw_raw,'holes');
    bw_raw = bwareaopen(bw_raw, min_flaeche_frame);

    % nur die groesste Komponente behalten
    CC0 = bwconncomp(bw_raw);
    if CC0.NumObjects > 1
        S0 = regionprops(CC0,'Area');
        [~,imax0] = max([S0.Area]);
        bw_raw = false(size(bw_raw)); bw_raw(CC0.PixelIdxList{imax0}) = true;
    end

    rows_raw = find(any(bw_raw, 2));
    cols_raw = find(any(bw_raw, 1));
    has_blob0 = ~isempty(rows_raw) && ~isempty(cols_raw);

    % Gate aktivieren: nach fixer Zeit oder wenn die Flamme abhebt
    if use_bottom_gate && ~gate_active
        cond_time    = use_gate_after_time && ((k-1)/fps_phys >= gate_start_phys_s);
        cond_liftoff = has_blob0 && (rows_raw(end) <= gate_y_px);
        if cond_time || cond_liftoff
            gate_active = true;
            if isnan(t_gate_phys_s)
                if cond_time
                    t_gate_phys_s = gate_start_phys_s;  gate_reason = "time";
                else
                    t_gate_phys_s = (k-1)/fps_phys;     gate_reason = "liftoff";
                end
            end
        end
    end

    bw = bw_raw;
    if use_bottom_gate && gate_active
        bw(max(gate_y_px,1):end, :) = false;
    end

    CC = bwconncomp(bw);
    if CC.NumObjects > 1
        S = regionprops(CC,'Area');
        [~,imax] = max([S.Area]);
        bw = false(size(bw)); bw(CC.PixelIdxList{imax}) = true;
    end

    rows = find(any(bw, 2));
    cols = find(any(bw, 1));
    has_blob = ~isempty(rows) && ~isempty(cols);

    if has_blob && use_min_bbox
        box_h = rows(end) - rows(1) + 1;
        box_w = cols(end) - cols(1) + 1;
        if box_h < min_bbox_h_px || box_w < min_bbox_w_px
            has_blob = false;
        end
    end

    % Konsistenzfilter: Flamme muss in K der letzten N Frames da sein
    if use_consistency
        recent = circshift(recent, -1);
        recent(end) = has_blob;
        if k > consistency_delay_frames && sum(recent) < K_consistency
            has_blob = false;
        end
    end

    if has_blob
        oben_y(k)  = rows(1);
        unten_y(k) = rows(end);

        col_heights = sum(bw,1);
        cols_true   = find(col_heights >= min_col_height_px);
        if ~isempty(cols_true)
            links_x(k)  = cols_true(1);
            rechts_x(k) = cols_true(end);
        end
        flaeche_px(k) = nnz(bw);
    end

    % Kontrollbilder (nur jeden n-ten Frame)
    if mod(k-1, speichere_jeden) == 0
        fig0 = figure('Visible','off'); imshow(frame); hold on;
        overlay = imshow(cat(3, ones(bild_h,bild_b), zeros(bild_h,bild_b), zeros(bild_h,bild_b)));
        set(overlay,'AlphaData', 0.25*bw);
        if ~isnan(oben_y(k)),   plot([1, bild_b], [oben_y(k) oben_y(k)],   'c-',  'LineWidth', 2); end
        if ~isnan(unten_y(k)),  plot([1, bild_b], [unten_y(k) unten_y(k)], 'c--', 'LineWidth', 1); end
        if ~isnan(links_x(k)),  plot([links_x(k) links_x(k)],   [1 bild_h], 'g--', 'LineWidth', 1); end
        if ~isnan(rechts_x(k)), plot([rechts_x(k) rechts_x(k)], [1 bild_h], 'g--', 'LineWidth', 1); end
        if use_bottom_gate, plot([1, bild_b], [gate_y_px gate_y_px], 'y--', 'LineWidth', 2); end
        fr = getframe(gca);
        imwrite(fr.cdata, fullfile(ovl_dir, sprintf('overlay_%05d.png', k)));
        close(fig0);

        figS = figure('Visible','off'); spy(bw); axis ij; xlim([1 bild_b]); ylim([1 bild_h]);
        saveas(figS, fullfile(spy_dir, sprintf('spy_%05d.png', k))); close(figS);

        figH = figure('Visible','off');
        histogram(R(:), 128, 'BinLimits',[0 1]); grid on; xlim([0 1]);
        yl = ylim; line([schwelle_rot schwelle_rot], [yl(1) yl(2)], 'Color','r', 'LineWidth',2);
        title(sprintf('Histogramm - Frame %d', k));
        saveas(figH, fullfile(hist_dir, sprintf('hist_%05d.png', k))); close(figH);
    end
end

%% QA (vor Interpolation)
n_frames = numel(oben_y);
is_valid = ~isnan(oben_y);

%% Lueckeninterpolation
oben_y     = fillmissing(oben_y,     'linear','MaxGap',interp_max_gap_frames);
unten_y    = fillmissing(unten_y,    'linear','MaxGap',interp_max_gap_frames);
links_x    = fillmissing(links_x,    'linear','MaxGap',interp_max_gap_frames);
rechts_x   = fillmissing(rechts_x,   'linear','MaxGap',interp_max_gap_frames);
flaeche_px = fillmissing(flaeche_px, 'linear','MaxGap',interp_max_gap_frames);

%% Kenngroessen
t_phys  = (0:numel(oben_y)-1)' / fps_phys;
t_video = (0:numel(oben_y)-1)' / fps_datei;

oben_y_smooth = movmedian(oben_y, w_med_top_frames, 'omitnan');

h_mm        = (bild_h - oben_y_smooth + 1) * mm_pro_pixel;
y_bottom_mm = (bild_h - unten_y + 1)       * mm_pro_pixel;
x_left_mm   = (links_x  - 1) * mm_pro_pixel;
x_right_mm  = (rechts_x - 1) * mm_pro_pixel;
width_mm    = (rechts_x - links_x + 1) * mm_pro_pixel;
thick_mm    = (unten_y - oben_y + 1)   * mm_pro_pixel;
A_mm2       = flaeche_px * (mm_pro_pixel^2);

A_mm2_med   = movmedian(A_mm2, glattN_flaeche, 'omitnan');
A_mm2_glatt = fillmissing(A_mm2_med, 'linear', 'MaxGap', interp_max_gap_frames);
dA_dt_mm2_s = gradient(A_mm2_glatt, t_phys);

% Geschwindigkeiten ueber lokale lineare Regression
[h_lin_mm,  v_top_mm_s]   = loclin_smooth(t_phys, h_mm,        glattN_lin);
[xL_lin_mm, v_left_mm_s]  = loclin_smooth(t_phys, x_left_mm,   glattN_lin);
[xR_lin_mm, v_right_mm_s] = loclin_smooth(t_phys, x_right_mm,  glattN_lin);
[~,         v_bottom_mm_s]= loclin_smooth(t_phys, y_bottom_mm, glattN_lin);
width_lin_mm = xR_lin_mm - xL_lin_mm;

% Asymmetrie der seitlichen Ausbreitung, Wertebereich [-1..1]
den = abs(v_right_mm_s) + abs(v_left_mm_s); den(den==0) = NaN;
asym_v = (v_right_mm_s - v_left_mm_s) ./ den;

%% Event-Maske
thrA_evt = 0.15 * max(A_mm2_glatt, [], 'omitnan');
evt      = conv(double(A_mm2_glatt > thrA_evt), ones(3,1), 'same') >= 3;

if nnz(evt) > 0
    valid_ratio_event = nnz(is_valid & evt) / nnz(evt);
else
    valid_ratio_event = NaN;
end
event_duration_s = nnz(evt) / fps_phys;

% Rauigkeit der Hoehenkurve als Qualitaetsmass
res = h_mm - h_lin_mm;
if any(evt)
    num  = median(abs(res(evt)), 'omitnan');
    medH = median(h_mm(evt), 'omitnan');
    denr = median(abs(h_mm(evt) - medH), 'omitnan');
    if ~isfinite(denr) || denr == 0
        hh = h_mm(evt); denr = max(hh,[],'omitnan') - min(hh,[],'omitnan');
        if ~isfinite(denr) || denr == 0, denr = eps; end
    end
    roughness_h = num / denr;
else
    roughness_h = NaN;
end

%% Plots
figAll = figure('Visible','off','Position',[120 100 1200 820]);
subplot(3,1,1); plot(t_phys, h_mm, 'LineWidth',1.2); grid on;
xlabel('t_{phys} [s]'); ylabel('Hoehe h [mm]');
subplot(3,1,2); plot(t_phys, v_top_mm_s, 'LineWidth',1.2); grid on;
xlabel('t_{phys} [s]'); ylabel('v_{oben} [mm/s]');
subplot(3,1,3); plot(t_phys, dA_dt_mm2_s, 'LineWidth',1.2); grid on;
xlabel('t_{phys} [s]'); ylabel('dA/dt [mm^2/s]');
saveas(figAll, fullfile(out_dir, sprintf('%s_plots.png', basisname)));
close(figAll);

figBB = figure('Visible','off','Position',[120 100 1200 820]);
subplot(2,1,1);
    plot(t_phys, xL_lin_mm,    'LineWidth',1.2); hold on;
    plot(t_phys, xR_lin_mm,    'LineWidth',1.2);
    plot(t_phys, width_lin_mm, 'LineWidth',1.2);
    grid on; legend({'x_{links}','x_{rechts}','Breite'},'Location','best');
    xlabel('t_{phys} [s]'); ylabel('Seitenausdehnung [mm]');
subplot(2,1,2);
    plot(t_phys, v_left_mm_s,   'LineWidth',1.2); hold on;
    plot(t_phys, v_right_mm_s,  'LineWidth',1.2);
    plot(t_phys, v_bottom_mm_s, 'LineWidth',1.2);
    grid on; legend({'v_{links}','v_{rechts}','v_{unten}'},'Location','best');
    xlabel('t_{phys} [s]'); ylabel('Geschwindigkeit [mm/s]');
saveas(figBB, fullfile(out_dir, sprintf('%s_bbox_plots.png', basisname)));
close(figBB);

%% Export
T = table( ...
    t_video, t_phys, ...
    h_mm, h_lin_mm, v_top_mm_s, ...
    A_mm2, A_mm2_glatt, dA_dt_mm2_s, ...
    x_left_mm, x_right_mm, width_mm, width_lin_mm, ...
    y_bottom_mm, thick_mm, ...
    v_left_mm_s, v_right_mm_s, v_bottom_mm_s, asym_v, ...
    'VariableNames', {'t_video_s','t_phys_s', ...
                      'h_mm','h_mm_lin','v_top_mm_s', ...
                      'A_mm2','A_mm2_glatt','dA_dt_mm2_s', ...
                      'x_left_mm','x_right_mm','width_mm','width_lin_mm', ...
                      'y_bottom_mm','thickness_mm', ...
                      'v_left_mm_s','v_right_mm_s','v_bottom_mm_s','asym_v'});

if schreibe_csv
    writetable(T, fullfile(out_dir, sprintf('%s_metrics.csv', basisname)));
end
if schreibe_xlsx
    writetable(T, fullfile(out_dir, sprintf('%s_metrics.xlsx', basisname)), 'FileType','spreadsheet');
end
if speichere_mat
    meta = struct( ...
        'video',                     basisname, ...
        'fps_phys',                  fps_phys, ...
        'fps_datei',                 fps_datei, ...
        'mm_pro_pixel',              mm_pro_pixel, ...
        'schwelle_rot',              schwelle_rot, ...
        'min_flaeche_start',         min_flaeche_start, ...
        'min_flaeche_frame',         min_flaeche_frame, ...
        'min_col_height_px',         min_col_height_px, ...
        'morph_radius',              morph_radius, ...
        'use_fixed_window',          use_fixed_window, ...
        'max_phys_window_s',         max_phys_window_s, ...
        'glattN_lin',                glattN_lin, ...
        'glattN_flaeche',            glattN_flaeche, ...
        'w_med_top_frames',          w_med_top_frames, ...
        'use_consistency',           use_consistency, ...
        'N_consistency',             N_consistency, ...
        'K_consistency',             K_consistency, ...
        'consistency_delay_frames',  consistency_delay_frames, ...
        'use_min_bbox',              use_min_bbox, ...
        'min_bbox_w_px',             min_bbox_w_px, ...
        'min_bbox_h_px',             min_bbox_h_px, ...
        'use_bottom_gate',           use_bottom_gate, ...
        'gate_from_bottom_mm',       gate_from_bottom_mm, ...
        'use_gate_after_time',       use_gate_after_time, ...
        'gate_start_phys_s',         gate_start_phys_s, ...
        'interp_max_gap_frames',     interp_max_gap_frames, ...
        'valid_ratio_event',         valid_ratio_event, ...
        'event_duration_s',          event_duration_s, ...
        'roughness_h',               roughness_h, ...
        't_gate_phys_s',             t_gate_phys_s, ...
        'gate_reason',               gate_reason ...
    );
    save(fullfile(out_dir, sprintf('%s_metrics.mat', basisname)), 'T','meta');
end

%% QA-Logging (eine Zeile pro Lauf in _master_params_log.csv)
trial_id = 1;
if isfile(log_csv)
    try
        Tprev = readtable(log_csv);
        if any(strcmpi(Tprev.Properties.VariableNames,'video'))
            trial_id = sum(strcmp(Tprev.video, basisname)) + 1;
        else
            trial_id = height(Tprev) + 1;
        end
    catch
        trial_id = 1;
    end
end

logRow = table( ...
    string(basisname), datetime('now'), trial_id, string(out_dir), ...
    fps_phys, fps_datei, mm_pro_pixel, ...
    schwelle_rot, morph_radius, ...
    min_flaeche_start, min_flaeche_frame, min_col_height_px, ...
    use_min_bbox, min_bbox_w_px, min_bbox_h_px, ...
    use_bottom_gate, gate_from_bottom_mm, use_gate_after_time, gate_start_phys_s, ...
    use_consistency, N_consistency, K_consistency, consistency_delay_frames, ...
    glattN_lin, w_med_top_frames, glattN_flaeche, ...
    interp_max_gap_frames, ...
    n_frames, valid_ratio_event, event_duration_s, roughness_h, t_gate_phys_s, string(gate_reason), ...
    'VariableNames', { ...
      'video','timestamp','trial_id','out_dir', ...
      'fps_phys','fps_datei','mm_per_pixel', ...
      'schwelle_rot','morph_radius', ...
      'min_flaeche_start','min_flaeche_frame','min_col_height_px', ...
      'use_min_bbox','min_bbox_w_px','min_bbox_h_px', ...
      'use_bottom_gate','gate_from_bottom_mm','use_gate_after_time','gate_start_phys_s', ...
      'use_consistency','N_consistency','K_consistency','consistency_delay_frames', ...
      'glattN_lin','w_med_top_frames','glattN_flaeche', ...
      'interp_max_gap_frames', ...
      'n_frames','valid_ratio_event','event_duration_s','roughness_h','t_gate_phys_s','gate_reason'});

if isfile(log_csv)
    % alte und neue Spalten angleichen, falls sich Parameter geaendert haben
    Tprev = readtable(log_csv);
    vars = union(Tprev.Properties.VariableNames, logRow.Properties.VariableNames, 'stable');
    for i = 1:numel(vars)
        vn = vars{i};
        if ~ismember(vn, Tprev.Properties.VariableNames)
            sample = logRow.(vn);
            if isdatetime(sample),     Tprev.(vn) = NaT(height(Tprev),1);
            elseif isnumeric(sample),  Tprev.(vn) = NaN(height(Tprev),1);
            elseif islogical(sample),  Tprev.(vn) = false(height(Tprev),1);
            else,                      Tprev.(vn) = strings(height(Tprev),1);
            end
        end
    end
    for i = 1:numel(vars)
        vn = vars{i};
        if ~ismember(vn, logRow.Properties.VariableNames)
            sample = Tprev.(vn);
            if isdatetime(sample),     logRow.(vn) = NaT(1,1);
            elseif isnumeric(sample),  logRow.(vn) = NaN(1,1);
            elseif islogical(sample),  logRow.(vn) = false(1,1);
            else,                      logRow.(vn) = strings(1,1);
            end
        end
    end
    for i = 1:numel(vars)
        vn = vars{i};
        if ~strcmp(class(Tprev.(vn)), class(logRow.(vn)))
            Tprev.(vn)  = string(Tprev.(vn));
            logRow.(vn) = string(logRow.(vn));
        end
    end
    Tprev  = Tprev(:, vars);
    logRow = logRow(:, vars);
    Tnew   = [Tprev; logRow];
    writetable(Tnew, log_csv);
else
    writetable(logRow, log_csv);
end

try
    Tfull = readtable(log_csv);
    writetable(Tfull, log_xlsx, 'FileType','spreadsheet');
catch
end

fprintf('Fertig.\n');


%% Hilfsfunktion
function [y_lin, dydt_lin] = loclin_smooth(t, y, n)
    % lineare Regression in einem gleitenden Fenster (+-n Frames)
    % liefert geglaetteten Wert und Steigung (= Geschwindigkeit)
    t = t(:); y = y(:);
    N = numel(y); y_lin = NaN(N,1); dydt_lin = NaN(N,1);
    for i = 1:N
        i1 = max(1,i-n); i2 = min(N,i+n);
        idx = i1:i2; idx = idx(isfinite(t(idx)) & isfinite(y(idx)));
        if numel(idx) >= 2
            p = polyfit(t(idx), y(idx), 1);
            y_lin(i)    = polyval(p, t(i));
            dydt_lin(i) = p(1);
        end
    end
end
