% batch_tracking.m
% Laesst tracking.m ueber alle Videos in einem Ordner (inkl. Unterordner) laufen,
% damit alle Aufnahmen mit denselben Parametern ausgewertet werden.
% Schreibt eine Zusammenfassung und ein Fehlerprotokoll nach results/.

clear; clc;

scriptPath = 'tracking.m';
rootDir    = '';                 % leer = Ordner per Dialog waehlen
patterns   = {'*.mp4','*.mov'};

if isempty(rootDir)
    rootDir = uigetdir(pwd, 'Ordner mit Videos waehlen');
    if isequal(rootDir,0), return; end
end

% Ergebnisse
res_dir = fullfile(pwd,'results');
if ~isfolder(res_dir), mkdir(res_dir); end
log_csv = fullfile(res_dir,'_master_params_log.csv');
sum_csv = fullfile(res_dir,'_batch_summary.csv');
err_csv = fullfile(res_dir,'_batch_errors.csv');

% Videos suchen (results-Ordner ueberspringen)
paths = strsplit(genpath(rootDir), pathsep);
files = {};
for i = 1:numel(paths)
    d = paths{i};
    if isempty(d), continue; end
    if contains([d filesep], [filesep 'results' filesep]), continue; end
    for p = 1:numel(patterns)
        L = dir(fullfile(d, patterns{p}));
        for k = 1:numel(L)
            if ~L(k).isdir
                files{end+1,1} = fullfile(L(k).folder, L(k).name); %#ok<AGROW>
            end
        end
    end
end
if isempty(files)
    fprintf('Keine Videos gefunden: %s\n', rootDir);
    return;
end
files = unique(files);

fprintf('Gefundene Videos: %d\n', numel(files));

% Summary
summary = table('Size',[0 5], ...
    'VariableTypes', {'string','double','double','double','string'}, ...
    'VariableNames', {'video','valid_ratio_event','roughness_h','event_duration_s','status'});

E = strings(0,3);

% Hauptloop
for i = 1:numel(files)
    video_datei = files{i};
    [~, base] = fileparts(video_datei);
    fprintf('[%3d/%3d] %s\n', i, numel(files), base);
    try
        RUN_FROM_BATCH = true;
        run(scriptPath);

        % QA-Werte des Laufs aus dem Master-Log holen
        vre = NaN; rh = NaN; ed = NaN;
        if isfile(log_csv)
            T = readtable(log_csv);
            idx = find(strcmp(T.video, string(base)), 1, 'last');
            if ~isempty(idx)
                if any(strcmp('valid_ratio_event', T.Properties.VariableNames))
                    vre = T.valid_ratio_event(idx);
                end
                if any(strcmp('roughness_h', T.Properties.VariableNames))
                    rh = T.roughness_h(idx);
                end
                if any(strcmp('event_duration_s', T.Properties.VariableNames))
                    ed = T.event_duration_s(idx);
                end
            end
        end
        summary = [summary; {string(base), vre, rh, ed, "ok"}]; %#ok<AGROW>

    catch ME
        warning('Fehler bei %s: %s', base, ME.message);
        E(end+1, :) = [string(base), string(class(ME)), string(ME.message)]; %#ok<SAGROW>
        summary = [summary; {string(base), NaN, NaN, NaN, "error"}]; %#ok<AGROW>
    end
end

% Fehler & Summary schreiben
if ~isempty(E)
    ET = table(E(:,1), E(:,2), E(:,3), 'VariableNames', {'video','error_class','message'});
    writetable(ET, err_csv);
    fprintf('Fehler protokolliert in %s\n', err_csv);
end
writetable(summary, sum_csv);
try
    writetable(summary, strrep(sum_csv,'.csv','.xlsx'), 'FileType','spreadsheet');
catch
end

okN  = sum(summary.status=="ok");
errN = sum(summary.status=="error");
medV = median(summary.valid_ratio_event, 'omitnan');
medR = median(summary.roughness_h, 'omitnan');
fprintf('FERTIG: ok=%d | error=%d | median(valid_ratio_event)=%.3f | median(roughness_h)=%.3f\n', ...
    okN, errN, medV, medR);
