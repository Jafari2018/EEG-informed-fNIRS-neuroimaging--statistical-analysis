%% =========================================================
% Build EEG250 dataset, align events to 250 Hz EEG time base,
% save T_events, and extract broad task files
%
% ASSUMPTION:
% The 125 Hz XDF EEG stream and the 250 Hz SD-card EEG start
% at the same real-world time.
%% =========================================================

clc;
clear;
close all;
cd('/Users/behnazj/Desktop/Levan/Data/');

% ---------------------------------------------------------
% 0) Run your SD-card parsing script first
% ---------------------------------------------------------
hexadecimal;
clearvars -except fullpath tbl_uV
clc;

% ---------------------------------------------------------
% 1) Check required variables
% ---------------------------------------------------------
if ~exist('fullpath','var') || isempty(fullpath)
    error(['Variable "fullpath" was not found. Run your hexadecimal script first, ' ...
           'or define fullpath manually.']);
end

if ~exist('tbl_uV','var') || isempty(tbl_uV)
    error(['Variable "tbl_uV" was not found. Run your hexadecimal script first, ' ...
           'or load the SD-card EEG table before running this script.']);
end

fprintf('\nUsing SD-card file:\n%s\n', fullpath);

% ---------------------------------------------------------
% 2) Extract subject ID from fullpath
% ---------------------------------------------------------
tok = regexp(fullpath, 'HARMONY-(\d+)', 'tokens', 'once');

if isempty(tok)
    error('Could not extract subject ID from fullpath:\n%s', fullpath);
end

subjID = tok{1};
fprintf('Extracted subject ID: %s\n', subjID);

% ---------------------------------------------------------
% 3) Set paths and names
% ---------------------------------------------------------
sdFolder   = fileparts(fileparts(fullpath));
saveFolder = fullfile(sdFolder, 'ProcessedEEG250');

if ~exist(saveFolder, 'dir')
    mkdir(saveFolder);
end

setBaseName = sprintf('EEG250_%s', subjID);
setFileName = sprintf('%s.set', setBaseName);

fprintf('Dataset will be saved as:\n%s\n', fullfile(saveFolder, setFileName));

% ---------------------------------------------------------
% 4) Load probe info and XDF
% ---------------------------------------------------------
cd('/Users/behnazj/Desktop/Levan/Data/');
load('Standard_probeInfo.mat');

[xdfFile, dataDir] = uigetfile('*.xdf', 'Select XDF fNIRS file');
if isequal(xdfFile, 0)
    error('No XDF file selected.');
end

[streams, ~] = load_xdf(fullfile(dataDir, xdfFile));

chanLabels = {'Fp1','Fp2','FFC5h','FFC6h','FTT7h','FTT8h', ...
              'FCC3h','FCC4h','CCP5h','CCP6h','CPP3h','CPP4h', ...
              'AFz','Fz','Cz','CPz'};

% ---------------------------------------------------------
% 5) Find streams
% ---------------------------------------------------------
fprintf('\nProcessing XDF file:\n%s\n', xdfFile);

targetName = "obci_eeg1";   % your XDF EEG stream (125 Hz)
streamIdx  = [];
markersIdx = [];
fNIRSIdx   = [];

fprintf('Loaded %d stream(s):\n', numel(streams));

for k = 1:numel(streams)
    s = streams{k};
    streamName = "stream_" + string(k);

    if isfield(s.info, 'name') && ~isempty(s.info.name)
        streamName = string(s.info.name);
    end

    if contains(lower(streamName), lower(targetName))
        streamIdx = k;
    end
    if strcmpi(streamName, "Markers")
        markersIdx = k;
    end
    if strcmpi(streamName, "NIRStar")
        fNIRSIdx = k; %#ok<NASGU>
    end

    fprintf('  %2d) %s\n', k, streamName);
end

if isempty(streamIdx)
    error('Could not find EEG stream "%s" in XDF.', targetName);
end

if isempty(markersIdx)
    error('Could not find Markers stream in XDF.');
end

% Save raw streams for reference
streamsMatName = sprintf('streams_%s.mat', subjID);
save(fullfile(saveFolder, streamsMatName), 'streams', '-v7.3');
fprintf('Saved streams as:\n%s\n', fullfile(saveFolder, streamsMatName));


Markerstream = streams{markersIdx};

Markers_name = string(Markerstream.time_series);
Markers_time = Markerstream.time_stamps(:);   % absolute XDF timestamps (seconds)

Eventtype  = strings(0,1);
StartTimes = [];
EndTimes   = [];

N = numel(Markers_name);
i = 1;

% Keep track of synthesized block limits for tasks that do not have
% explicit TASK_ON / TASK_OFF markers
tapStarts = [];
tapEnds   = [];

twbStarts = [];
twbEnds   = [];

while i <= N

    thisName = Markers_name(i);

    % =====================================================
    % REST block
    % REST_ON -> REST_OFF
    % =====================================================
    if thisName == "REST_ON"
        offRel = find(Markers_name(i+1:end) == "REST_OFF", 1, 'first');

        Eventtype(end+1)  = "REST";
        StartTimes(end+1) = Markers_time(i);

        if ~isempty(offRel)
            offIdx = i + offRel;
            EndTimes(end+1) = Markers_time(offIdx);
            i = offIdx + 1;
        else
            EndTimes(end+1) = NaN;
            i = i + 1;
        end
        continue
    end

    if thisName == "REST_OFF"
        i = i + 1;
        continue
    end

    % =====================================================
    % PASAT block
    % PASAT_ON -> PASAT_OFF
    % Also keep PASAT_TRIAL# rows separately
    % =====================================================
    if thisName == "PASAT_ON"
        offRel = find(Markers_name(i+1:end) == "PASAT_OFF", 1, 'first');

        Eventtype(end+1)  = "PASAT";
        StartTimes(end+1) = Markers_time(i);

        if ~isempty(offRel)
            offIdx = i + offRel;
            EndTimes(end+1) = Markers_time(offIdx);
        else
            EndTimes(end+1) = NaN;
        end

        % Do NOT jump to PASAT_OFF; trials in between must still be parsed
        i = i + 1;
        continue
    end

    if thisName == "PASAT_OFF"
        i = i + 1;
        continue
    end

    % PASAT trials:
    % end = next PASAT_TRIAL or PASAT_OFF, whichever comes first
    if startsWith(thisName, "PASAT_TRIAL")
        Eventtype(end+1)  = thisName;
        StartTimes(end+1) = Markers_time(i);

        searchNames = Markers_name(i+1:end);

        nextTrialRel = find(startsWith(searchNames, "PASAT_TRIAL"), 1, 'first');
        offRel       = find(searchNames == "PASAT_OFF", 1, 'first');

        candidateIdx = [];

        if ~isempty(nextTrialRel)
            candidateIdx(end+1) = i + nextTrialRel;
        end
        if ~isempty(offRel)
            candidateIdx(end+1) = i + offRel;
        end

        if ~isempty(candidateIdx)
            EndTimes(end+1) = Markers_time(min(candidateIdx));
        else
            EndTimes(end+1) = NaN;
        end

        i = i + 1;
        continue
    end

    % =====================================================
    % TAP trial parts
    % no TAP_ON / TAP_OFF
    % task block will be synthesized later from first *_ON and last *_OFF
    % each trial part uses exact matching OFF
    % =====================================================
    if startsWith(thisName, "TAP_TRIAL") && endsWith(thisName, "_ON")

        if endsWith(thisName, "_REST_ON")
            rowName      = replace(thisName, "_REST_ON", "_REST");
            expectedOff  = replace(thisName, "_REST_ON", "_REST_OFF");
        elseif endsWith(thisName, "_TASK_ON")
            rowName      = replace(thisName, "_TASK_ON", "_TASK");
            expectedOff  = replace(thisName, "_TASK_ON", "_TASK_OFF");
        else
            rowName      = "TAP_UNKNOWN";
            expectedOff  = "";
        end

        Eventtype(end+1)  = rowName;
        StartTimes(end+1) = Markers_time(i);

        if expectedOff ~= ""
            offRel = find(Markers_name(i+1:end) == expectedOff, 1, 'first');
        else
            offRel = [];
        end

        if ~isempty(offRel)
            offIdx = i + offRel;
            EndTimes(end+1) = Markers_time(offIdx);

            tapStarts(end+1) = Markers_time(i);
            tapEnds(end+1)   = Markers_time(offIdx);

            i = offIdx + 1;
        else
            EndTimes(end+1) = NaN;
            i = i + 1;
        end
        continue
    end

    % =====================================================
    % TWOBACK / ONEBACK / NBACK trial rows
    % no TWOBACK_ON / TWOBACK_OFF
    % task block will be synthesized later from first *_ON and last *_OFF
    % each trial uses exact matching OFF
    % =====================================================
    if endsWith(thisName, "_TARGET_ON") || endsWith(thisName, "_STANDARD_ON")

        originalName = thisName;

        if endsWith(originalName, "_TARGET_ON")
            expectedOff = replace(originalName, "_TARGET_ON", "_TARGET_OFF");
            rowName = replace(originalName, "_TARGET_ON", "_MATCH");
        else
            expectedOff = replace(originalName, "_STANDARD_ON", "_STANDARD_OFF");
            rowName = replace(originalName, "_STANDARD_ON", "_NOMATCH");
        end

        % Normalize ONEBACK / NBACK -> TWOBACK
        rowName = replace(rowName, "ONEBACK", "TWOBACK");
        rowName = replace(rowName, "NBACK",   "TWOBACK");

        expectedOffNorm = replace(expectedOff, "ONEBACK", "TWOBACK");
        expectedOffNorm = replace(expectedOffNorm, "NBACK", "TWOBACK");

        % Search with original marker name, because the raw marker stream
        % itself may still contain ONEBACK or NBACK
        offRel = find(Markers_name(i+1:end) == expectedOff, 1, 'first');

        Eventtype(end+1)  = rowName;
        StartTimes(end+1) = Markers_time(i);

        if ~isempty(offRel)
            offIdx = i + offRel;
            EndTimes(end+1) = Markers_time(offIdx);

            twbStarts(end+1) = Markers_time(i);
            twbEnds(end+1)   = Markers_time(offIdx);

            i = offIdx + 1;
        else
            EndTimes(end+1) = NaN;
            i = i + 1;
        end
        continue
    end

    % Otherwise skip marker (responses, END_EXPERIMENT, etc.)
    i = i + 1;
end

% ---------------------------------------------------------
% Add synthesized block rows for TAP and TWOBACK
% ---------------------------------------------------------
if ~isempty(tapStarts) && ~isempty(tapEnds)
    Eventtype(end+1)  = "TAP";
    StartTimes(end+1) = min(tapStarts);
    EndTimes(end+1)   = max(tapEnds);
end

if ~isempty(twbStarts) && ~isempty(twbEnds)
    Eventtype(end+1)  = "TWOBACK";
    StartTimes(end+1) = min(twbStarts);
    EndTimes(end+1)   = max(twbEnds);
end

T_events = table(Eventtype(:), StartTimes(:), EndTimes(:), ...
    'VariableNames', {'EventType', 'StartTime', 'EndTime'});

% ---------------------------------------------------------
% 7) Build event times in the 250 Hz EEG time base
% ---------------------------------------------------------
EEGstream = streams{streamIdx};  % 125 Hz XDF EEG stream
ref0 = EEGstream.time_stamps(1); % reference start time

Fs250 = 250;

% Convert absolute marker times to relative seconds from EEG start
T_events.RelStartSec = T_events.StartTime - ref0;
T_events.RelEndSec   = T_events.EndTime   - ref0;

% Replace missing end times with start times
missingEnd = isnan(T_events.RelEndSec);
T_events.RelEndSec(missingEnd) = T_events.RelStartSec(missingEnd);

% Durations in seconds
T_events.DurationSec = T_events.RelEndSec - T_events.RelStartSec;
T_events.DurationSec(T_events.DurationSec < 0) = 0;

% ---------------------------------------------------------
% 8) Build EEG250 from SD-card table
% ---------------------------------------------------------
% tbl_uV column 1 = index
% tbl_uV columns 2:17 = EEG channels
EEG_data = double(tbl_uV{:, 2:17}');   % channels x samples

N_SD = size(EEG_data, 2);

% Relative EEG time in ms for EEGLAB
times_ms = ((0:N_SD-1) / Fs250) * 1000;

% Absolute timestamps for SD-card EEG (based on shared-start assumption)
ts_SD = ref0 + ((0:N_SD-1) / Fs250);

% Convert relative seconds to 250 Hz sample indices
T_events.StartSample250 = round(T_events.RelStartSec * Fs250) + 1;
T_events.EndSample250   = round(T_events.RelEndSec   * Fs250) + 1;

% Clip to valid EEG bounds
T_events.StartSample250 = max(1, min(N_SD, T_events.StartSample250));
T_events.EndSample250   = max(1, min(N_SD, T_events.EndSample250));

T_events.DurationSample250 = T_events.EndSample250 - T_events.StartSample250;
T_events.DurationSample250(T_events.DurationSample250 < 0) = 0;

% Mark whether event start falls in EEG range before clipping
T_events.InBounds250 = T_events.RelStartSec >= 0 & T_events.RelStartSec <= ((N_SD-1)/Fs250);

fprintf('\nEEG250 duration: %.3f sec\n', (N_SD-1)/Fs250);
fprintf('Events relative start range: %.3f to %.3f sec\n', ...
    min(T_events.RelStartSec), max(T_events.RelStartSec));

% ---------------------------------------------------------
% 9) Add broad task labels
% ---------------------------------------------------------
taskNames = string(T_events.EventType);
mainTask = strings(size(taskNames));

mainTask(taskNames == "REST") = "REST";
mainTask(startsWith(taskNames, "TWOBACK")) = "TWOBACK";
mainTask(startsWith(taskNames, "NBACK"))   = "TWOBACK";
mainTask(startsWith(taskNames, "ONEBACK")) = "TWOBACK";
mainTask(startsWith(taskNames, "TAP"))     = "TAP";
mainTask(startsWith(taskNames, "PASAT"))   = "PASAT";

T_events.mainTask = mainTask;

disp('Unique broad tasks found:')
disp(unique(T_events.mainTask))

% ---------------------------------------------------------
% 10) Save T_events after alignment
% ---------------------------------------------------------
eventsMatName = sprintf('T_events_%s.mat', subjID);
eventsCsvName = sprintf('T_events_%s.csv', subjID);

save(fullfile(saveFolder, eventsMatName), 'T_events');
writetable(T_events, fullfile(saveFolder, eventsCsvName));

fprintf('Saved T_events as:\n%s\n%s\n', ...
    fullfile(saveFolder, eventsMatName), ...
    fullfile(saveFolder, eventsCsvName));

% ---------------------------------------------------------
% 11) Initialize EEGLAB dataset
% ---------------------------------------------------------
eeglab;  %#ok<*NOPTS>

EEG250 = struct();
EEG250.setname    = setBaseName;
EEG250.filename   = setFileName;
EEG250.filepath   = saveFolder;

EEG250.nbchan     = size(EEG_data, 1);
EEG250.srate      = Fs250;
EEG250.times      = times_ms;
EEG250.data       = EEG_data;
EEG250.pnts       = N_SD;
EEG250.trials     = 1;
EEG250.xmin       = 0;
EEG250.xmax       = (N_SD-1) / Fs250;

% Keep absolute time separately
EEG250.etc.time_abs = ts_SD;
EEG250.etc.reference_start_xdf = ref0;
EEG250.etc.event_alignment_note = ...
    'Markers converted from absolute XDF time to relative seconds, then to 250 Hz sample indices.';

% Required empty ICA fields
EEG250.icawinv    = [];
EEG250.icasphere  = [];
EEG250.icaweights = [];
EEG250.icaact     = [];

EEG250.event   = struct([]);
EEG250.urevent = struct([]);

% ---------------------------------------------------------
% 12) Add EEGLAB events using 250 Hz sample indices
% ---------------------------------------------------------
validEv = find(T_events.InBounds250);

for ii = 1:numel(validEv)
    iEv = validEv(ii);
    EEG250.event(ii).type     = char(T_events.EventType{iEv});
    EEG250.event(ii).latency  = T_events.StartSample250(iEv);
    EEG250.event(ii).duration = T_events.DurationSample250(iEv);
end

% ---------------------------------------------------------
% 13) Add channel names and positions
% ---------------------------------------------------------
for i = 1:EEG250.nbchan
    EEG250.chanlocs(i).labels = chanLabels{i};
    EEG250.chanlocs(i).X = probeInfo.probes.coords_o3(i,1);
    EEG250.chanlocs(i).Y = probeInfo.probes.coords_o3(i,2);
    EEG250.chanlocs(i).Z = probeInfo.probes.coords_o3(i,3);
end

EEG250.chaninfo.nosedir = '+Y';
EEG250.chanlocs = eeg_checkchanlocs(EEG250.chanlocs);
EEG250 = eeg_checkset(EEG250, 'eventconsistency');

% ---------------------------------------------------------
% 14) Check SD-card EEG for NaNs BEFORE saving
%     Show summary, plot in EEGLAB, allow user to inspect,
%     then choose ANY channels to remove from Command Window
% ---------------------------------------------------------
EEG250.etc.removed_channels = {};
EEG250.etc.nan_cleanup_performed = false;

while true

    nanMask   = any(isnan(EEG250.data), 2);
    nanCounts = sum(isnan(EEG250.data), 2);

    fprintf('\n========================================\n');
    fprintf('CHANNEL REVIEW BEFORE SAVE\n');
    fprintf('========================================\n');

    if any(nanMask)
        badIdx = find(nanMask);
        nanPct = 100 * nanCounts(badIdx) / size(EEG250.data, 2);

        fprintf('NaN summary detected in SD-card EEG:\n');
        fprintf('Idx\tLabel\tNaN_count\tPercent_of_samples\n');
        fprintf('--------------------------------------------------\n');

        for ii = 1:numel(badIdx)
            ch = badIdx(ii);
            fprintf('%d\t%s\t%d\t\t%.4f%%\n', ...
                ch, EEG250.chanlocs(ch).labels, nanCounts(ch), nanPct(ii));
        end

        EEG250.etc.nan_cleanup_performed = true;
        EEG250.etc.nan_channels_lastcheck.indices = badIdx;
        EEG250.etc.nan_channels_lastcheck.labels  = {EEG250.chanlocs(badIdx).labels};
        EEG250.etc.nan_channels_lastcheck.counts  = nanCounts(badIdx);
        EEG250.etc.nan_channels_lastcheck.percent = nanPct;
    else
        fprintf('No NaNs detected in the current EEG data.\n');
    end

    fprintf('\nFull channel list:\n');
    fprintf('Idx\tLabel\tStatus\n');
    fprintf('--------------------------------------------------\n');

    for ch = 1:EEG250.nbchan
        if nanMask(ch)
            fprintf('%d\t%s\tNaN present (%d samples)\n', ...
                ch, EEG250.chanlocs(ch).labels, nanCounts(ch));
        else
            fprintf('%d\t%s\tOK\n', ch, EEG250.chanlocs(ch).labels);
        end
    end

    % Open EEG plot for review
    pop_eegplot(EEG250, 1, 1, 1);
    set(gcf, 'Name', ['Channel review - ' EEG250.setname], 'NumberTitle', 'off');

    fprintf('\nInspect the EEGLAB plot now.\n');
    fprintf('You can click, zoom, scroll, and inspect channels freely.\n');
    fprintf('When ready, return to the Command Window and type channel numbers to delete.\n');
    fprintf('Example: [1 3 7]\n');
    fprintf('Press Enter with [] for none.\n\n');

    removeIdx = input('Channels to delete: ');

    if isempty(removeIdx)
        if any(nanMask)
            stopChoice = input('NaN channels still exist. Stop with error? y/n: ', 's');
            stopChoice = lower(strtrim(stopChoice));

            if strcmp(stopChoice, 'y') || strcmp(stopChoice, 'yes')
                error('NaN-containing channels remain in the dataset.');
            else
                fprintf('Returning to EEG review.\n');
                continue;
            end
        else
            fprintf('No channels selected for deletion.\n');
            break;
        end
    end

    removeIdx = unique(removeIdx(:)');  % force row vector, unique values

    % Validate indices
    if any(removeIdx < 1) || any(removeIdx > EEG250.nbchan) || any(mod(removeIdx,1) ~= 0)
        fprintf('Invalid channel indices entered. Please try again.\n');
        continue;
    end

    removeLabels = {EEG250.chanlocs(removeIdx).labels};

    fprintf('\nDeleting channels: %s\n', strjoin(removeLabels, ', '));

    % Remove channels from EEG structure
    EEG250 = pop_select(EEG250, 'nochannel', removeIdx);
    EEG250.nbchan = size(EEG250.data, 1);
    EEG250 = eeg_checkset(EEG250, 'eventconsistency');

    % Record removed channels
    EEG250.etc.removed_channels = [EEG250.etc.removed_channels, removeLabels];

    if ~isfield(EEG250.etc, 'removed_channel_indices')
        EEG250.etc.removed_channel_indices = [];
    end
    EEG250.etc.removed_channel_indices = [EEG250.etc.removed_channel_indices, removeIdx];

    fprintf('Updated nbchan after deletion: %d\n', EEG250.nbchan);

    if EEG250.nbchan < 2
        error('Fewer than 2 channels remain after deletion. Cannot continue.');
    end

    % Recheck after deletion
    nanMaskAfter = any(isnan(EEG250.data), 2);

    if ~any(nanMaskAfter)
        moreChoice = input('No NaNs remain. Remove more channels? y/n: ', 's');
        moreChoice = lower(strtrim(moreChoice));

        if strcmp(moreChoice, 'n') || strcmp(moreChoice, 'no')
            break;
        end
    else
        fprintf('NaNs still remain after deletion. Review again.\n');
    end
end

EEG250.nbchan = size(EEG250.data, 1);
EEG250 = eeg_checkset(EEG250, 'eventconsistency');

fprintf('Final channels kept (%d): %s\n', ...
    EEG250.nbchan, strjoin(string({EEG250.chanlocs.labels}), ', '));

% ---------------------------------------------------------
% 15) Save full EEG250 dataset
% ---------------------------------------------------------
EEG250 = pop_saveset(EEG250, 'filename', EEG250.filename, 'filepath', EEG250.filepath);

fprintf('\nSaved EEGLAB dataset successfully:\n%s\n', ...
    fullfile(EEG250.filepath, EEG250.filename));
fprintf('Full EEG duration: %.2f sec (%.2f min)\n', EEG250.pnts/EEG250.srate, EEG250.pnts/EEG250.srate/60);

% ---------------------------------------------------------
% 15) Extract broad task files from EEG250 using sample points
% ---------------------------------------------------------
outFolder = fullfile(saveFolder, [setBaseName '_Tasks']);
if ~exist(outFolder, 'dir')
    mkdir(outFolder);
end

broadTasks = ["REST", "TWOBACK", "TAP", "PASAT"];

for i = 1:numel(broadTasks)
    thisTask = broadTasks(i);

    rows = T_events.EventType == thisTask & T_events.InBounds250;

    if ~any(rows)
        warning('No rows found for task %s', thisTask);
        continue;
    end

    pStart = min(T_events.StartSample250(rows));
    pEnd   = max(T_events.EndSample250(rows));

    pStart = max(1, min(EEG250.pnts, pStart));
    pEnd   = max(1, min(EEG250.pnts, pEnd));

    fprintf('\n----------------------------------\n');
    fprintf('Task: %s\n', char(thisTask));
    fprintf('Requested sample window: %d to %d\n', pStart, pEnd);

    if pEnd <= pStart
        warning('Invalid sample window for task %s', thisTask);
        continue;
    end

    EEG_task = pop_select(EEG250, 'point', [pStart pEnd]);
    EEG_task = eeg_checkset(EEG_task);

    fprintf('Extracted %s -> nbchan=%d | pnts=%d | size(data)=[%s]\n', ...
        char(thisTask), EEG_task.nbchan, EEG_task.pnts, num2str(size(EEG_task.data)));

    if isempty(EEG_task.data) || EEG_task.pnts == 0
        warning('Task %s extracted as empty.', thisTask);
        continue;
    end

    newSetName = sprintf('EEG250_%s_%s', subjID, char(thisTask));
    EEG_task.setname  = newSetName;
    EEG_task.filename = [newSetName '.set'];
    EEG_task.filepath = outFolder;
    duration_sec = EEG_task.xmax - EEG_task.xmin;
    fprintf('Duration from EEG timing: %.2f sec\n', duration_sec);

    pop_saveset(EEG_task, ...
        'filename', [newSetName '.set'], ...
        'filepath', outFolder);

    fprintf('Saved task dataset:\n%s\n', fullfile(outFolder, [newSetName '.set']));
end

fprintf('\nDone.\n');
fprintf('Full EEG saved to:\n%s\n', fullfile(saveFolder, setFileName));
fprintf('Task files saved to:\n%s\n', outFolder);
%
clearvars -except T_events saveFolder subjID
%streams
% -------------------------
% 1) Select EEG task folder
% -------------------------
taskFolder = uigetdir(pwd, 'Select folder containing task .set files');
if isequal(taskFolder, 0)
    error('No task folder selected.');
end

fprintf('Task folder:\n%s\n', taskFolder);

% -------------------------
% 2) Find .set files
% -------------------------
setFiles = dir(fullfile(taskFolder, '*.set'));

if isempty(setFiles)
    error('No .set files found in:\n%s', taskFolder);
end

fprintf('Found %d .set files.\n', numel(setFiles));

% -------------------------
% 3) Filter settings
% -------------------------
hp_ica    = 1;
lp_ica    = 100;
notchBand = [59 61];

% -------------------------
% 4) Loop through task files
% -------------------------
for k = 1:numel(setFiles)

    thisFile = setFiles(k).name;

    % Skip already processed files
    if contains(thisFile, '_filt')
        fprintf('\nSkipping already filtered file: %s\n', thisFile);
        continue;
    end

    fprintf('\n========================================\n');
    fprintf('Processing file %d of %d:\n%s\n', k, numel(setFiles), thisFile);

    % Load dataset
    EEG = pop_loadset('filename', thisFile, 'filepath', taskFolder);
    EEG = eeg_checkset(EEG);

    fprintf('Loaded: %s\n', EEG.setname);
    fprintf('Loaded dims -> nbchan: %d | pnts: %d | trials: %d | size(data): [%s]\n', ...
        EEG.nbchan, EEG.pnts, EEG.trials, num2str(size(EEG.data)));

    % Skip empty datasets
    if isempty(EEG.data) || EEG.pnts == 0 || size(EEG.data,2) == 0
        warning('Skipping %s because dataset is empty.', thisFile);
        continue;
    end

    % Working copy
    EEG_filt = EEG;

    % -------------------------
    % High-pass filter
    % -------------------------
    EEG_filt = pop_eegfiltnew(EEG_filt, hp_ica, 0, []);
    EEG_filt = eeg_checkset(EEG_filt);
    fprintf('High-pass applied: %.2f Hz\n', hp_ica);

    % -------------------------
    % Low-pass filter
    % -------------------------
    EEG_filt = pop_eegfiltnew(EEG_filt, 0, lp_ica, []);
    EEG_filt = eeg_checkset(EEG_filt);
    fprintf('Low-pass applied: %.2f Hz\n', lp_ica);

    % -------------------------
    % Notch filter
    % -------------------------
    EEG_filt = pop_eegfiltnew(EEG_filt, notchBand(1), notchBand(2), [], 1);
    EEG_filt = eeg_checkset(EEG_filt);
    fprintf('Notch filter applied: %.1f-%.1f Hz\n', notchBand(1), notchBand(2));

    % Check again after filtering
    if isempty(EEG_filt.data) || EEG_filt.pnts == 0 || size(EEG_filt.data,2) == 0
        warning('Skipping %s because dataset became empty after filtering.', thisFile);
        continue;
    end

    if EEG_filt.nbchan < 2
        warning('Skipping %s because fewer than 2 channels remain.', thisFile);
        continue;
    end

    % -------------------------
    % Average rereference
    % -------------------------
    EEG_filt = pop_reref(EEG_filt, []);
    EEG_filt = eeg_checkset(EEG_filt);
    fprintf('Average rereference applied.\n');

    % -------------------------
    % Save in same folder
    % -------------------------
    [~, baseName, ~] = fileparts(thisFile);
    newName = [baseName '_filt.set'];

    EEG_filt.setname  = [baseName '_filt'];
    EEG_filt.filename = newName;
    EEG_filt.filepath = taskFolder;

    pop_saveset(EEG_filt, ...
        'filename', newName, ...
        'filepath', taskFolder);

    fprintf('Saved ICA-ready file:\n%s\n', fullfile(taskFolder, newName));

    clear EEG EEG_filt
end

fprintf('\n========================================\n');
fprintf('Done. Filtered task files saved in:\n%s\n', taskFolder);

%% =========================================================
% Batch ICA workflow for all filtered task files
% - loads each *_filt.set
% - prechecks continuous data
% - runs ICA
% - runs ICLabel
% - shows IC plots interactively
% - asks which ICs to reject
% - saves outputs in the SAME folder
%
% Input files expected:
%   EEG250_###_TASK_filt.set
%
% Output files:
%   EEG250_###_TASK_filt_ica.set
%   EEG250_###_TASK_filt_ica_lbl.set
%   EEG250_###_TASK_filt_ica_clean.set
%   optional: EEG250_###_TASK_filt_ica_clean_ica2.set
%% =========================================================

clc;

close all;
[ALLEEG, EEG, CURRENTSET, ALLCOM] = eeglab;
% -------------------------
% 1) Select folder with filtered task files
% -------------------------
taskFolder = uigetdir(pwd, 'Select folder containing *_filt.set task files');
if isequal(taskFolder, 0)
    error('No folder selected.');
end

fprintf('Task folder:\n%s\n', taskFolder);

% -------------------------
% 2) Find filtered task files
% -------------------------
setFiles = dir(fullfile(taskFolder, '*_filt.set'));
%

if isempty(setFiles)
    error('No *_filt.set files found in:\n%s', taskFolder);
end

fprintf('Found %d filtered task file(s).\n', numel(setFiles));

% -------------------------
% 3) ICA settings
% -------------------------
icaAlgo = 'runica';

% -------------------------
% 4) Loop through files
% -------------------------
for k = 1:numel(setFiles)

    thisFile = setFiles(k).name;
    [~, baseName, ~] = fileparts(thisFile);
    % -------------------------------------------------
    % Skip tasks that already have an approved ICA-clean file
    % -------------------------------------------------
    existingCleanFile = fullfile(taskFolder, ...
        [baseName '_ica_clean.set']);
    
    if exist(existingCleanFile, 'file')
        fprintf('\nSKIPPING %s\n', thisFile);
        fprintf('Approved ICA-clean file already exists:\n%s\n', ...
            existingCleanFile);
        continue;
    end

    fprintf('\n========================================\n');
    fprintf('Processing file %d of %d:\n%s\n', k, numel(setFiles), thisFile);

    % ---------------------------------
    % Load dataset
    % ---------------------------------
    EEG = pop_loadset('filename', thisFile, 'filepath', taskFolder);
    EEG = eeg_checkset(EEG);

    fprintf('Loaded: %s\n', EEG.setname);
    fprintf('Loaded dims -> nbchan: %d | pnts: %d | trials: %d | size(data): [%s]\n', ...
        EEG.nbchan, EEG.pnts, EEG.trials, num2str(size(EEG.data)));

    % ---------------------------------
    % Precheck before ICA
    % ---------------------------------
    disp('Running pre-checks ...');

    if isempty(EEG.data) || EEG.pnts == 0
        warning('Skipping %s because EEG.data is empty.', thisFile);
        continue;
    end

    if ~isnumeric(EEG.data)
        EEG.data = double(EEG.data);
        disp('EEG.data converted to double.');
    elseif ~isa(EEG.data, 'double')
        EEG.data = double(EEG.data);
        disp('EEG.data cast to double.');
    end

    assert(isnumeric(EEG.data), 'EEG.data must be numeric.');
    if any(isnan(EEG.data(:)))
        nanMaskICA = any(isnan(EEG.data), 2);
        badIdxICA = find(nanMaskICA);
    
        if isfield(EEG, 'chanlocs') && numel(EEG.chanlocs) >= max(badIdxICA)
            badLabelsICA = {EEG.chanlocs(badIdxICA).labels};
        else
            badLabelsICA = arrayfun(@(x) sprintf('Ch%d', x), badIdxICA, 'UniformOutput', false);
        end
    
        error('EEG.data still contains NaNs before ICA. Channels with NaNs: %s', ...
            strjoin(badLabelsICA, ', '));
    end
   

    if ~isnumeric(EEG.srate) || EEG.srate <= 0
        error('EEG.srate must be a positive numeric value.');
    end

    dataSize = size(EEG.data);
    if ndims(EEG.data) == 2
        fprintf('Continuous data detected (2D), which is fine for ICA. Size: [%s]\n', num2str(dataSize));
        nCh = size(EEG.data, 1);
        nSampTotal = size(EEG.data, 2);
    elseif ndims(EEG.data) == 3
        fprintf('Epoched data detected (3D). Size: [%s]\n', num2str(dataSize));
        nCh = size(EEG.data, 1);
        nSampTotal = size(EEG.data, 2) * size(EEG.data, 3);
    else
        error('Unexpected EEG.data dimensions: [%s]', num2str(dataSize));
    end

    if nSampTotal < nCh * 3
        warning('Samples (%d) are not much larger than channels (%d). ICA may be unstable.', ...
            nSampTotal, nCh);
    end

    % ---------------------------------
    % Compute data rank
    % ---------------------------------
    % Average reference can reduce rank by 1, so use PCA if needed.
    rankData = rank(double(EEG.data(:,:))');
    fprintf('Estimated data rank: %d (nbchan = %d)\n', rankData, EEG.nbchan);

    % ---------------------------------
    % Run ICA
    % ---------------------------------
    fprintf('Running ICA with %s ...\n', icaAlgo);

    if rankData < EEG.nbchan
        fprintf('Rank < nbchan, so using PCA = %d for ICA.\n', rankData);
        EEG_ica = pop_runica(EEG, ...
            'icatype', icaAlgo, ...
            'extended', 1, ...
            'pca', rankData, ...
            'interrupt', 'on');
    else
        EEG_ica = pop_runica(EEG, ...
            'icatype', icaAlgo, ...
            'extended', 1, ...
            'interrupt', 'on');
    end

    EEG_ica = eeg_checkset(EEG_ica);
    fprintf('ICA finished with %s.\n', icaAlgo);

    % Save ICA decomposition
    EEG_ica.setname  = [baseName '_ica'];
    EEG_ica.filename = [baseName '_ica.set'];
    EEG_ica.filepath = taskFolder;

    pop_saveset(EEG_ica, ...
        'filename', EEG_ica.filename, ...
        'filepath', taskFolder);

    fprintf('Saved ICA dataset:\n%s\n', fullfile(taskFolder, EEG_ica.filename));

    % ---------------------------------
    % ICLabel
    % ---------------------------------
    EEG_ica_lbl = pop_iclabel(EEG_ica, 'default');
    EEG_ica_lbl = eeg_checkset(EEG_ica_lbl);

    classes = EEG_ica_lbl.etc.ic_classification.ICLabel.classes;
    probs   = EEG_ica_lbl.etc.ic_classification.ICLabel.classifications;
    nIC     = size(probs, 1);

    fprintf('\nICLabel classification results:\n');
    fprintf('---------------------------------------------\n');
    fprintf('IC\tLabel\t\tProbability\n');
    fprintf('---------------------------------------------\n');

    for ic = 1:nIC
        [maxProb, idx] = max(probs(ic, :));
        fprintf('%d\t%s\t\t%.2f\n', ic, classes{idx}, maxProb);
    end

    EEG_ica_lbl.setname  = [baseName '_ica_lbl'];
    EEG_ica_lbl.filename = [baseName '_ica_lbl.set'];
    EEG_ica_lbl.filepath = taskFolder;

    pop_saveset(EEG_ica_lbl, ...
        'filename', EEG_ica_lbl.filename, ...
        'filepath', taskFolder);

    fprintf('Saved ICLabel dataset:\n%s\n', fullfile(taskFolder, EEG_ica_lbl.filename));
    [ALLEEG, EEG, CURRENTSET] = eeg_store(ALLEEG, EEG_ica_lbl, 0);
    
    eeglab redraw;
    fprintf('\nSpectrum plot is open. Inspect it now.\n');
    fprintf('Press Enter in MATLAB only when finished.\n');
    pause;

    % ---------------------------------
    % Interactive viewing
    % ---------------------------------
    pop_eegplot(EEG_ica, 0, 1, 1);
    set(gcf, 'Name', ['IC activations - ' baseName], 'NumberTitle', 'off');

    nPlot = size(EEG_ica.icaweights, 1);
    nCols = ceil(sqrt(nPlot));
    nRows = ceil(nPlot / nCols);

    pop_topoplot(EEG_ica, 0, 1:nPlot, baseName, [nRows nCols], 0, 'electrodes', 'on');
    set(gcf, 'Name', ['IC topographies - ' baseName], 'NumberTitle', 'off');


    % ---------------------------------
    % Manual IC rejection (non-modal workflow)
    % ---------------------------------

    disp(' ');
    fprintf('Inspect the IC figures for %s.\n', baseName);
    fprintf('When ready, click in the Command Window and type the IC numbers.\n');
    fprintf('Example: 1 3 7\n');
    fprintf('Press Enter with nothing typed for none.\n\n');
    
    drawnow;
    fprintf('\nUse the EEGLAB GUI now to inspect spectra/properties.\n');
    fprintf('When finished, return here and press Enter.\n');
    pause;
    
    txt = input(sprintf('ICs to reject for %s: ', baseName), 's');
    txt = strtrim(txt);
    
    if isempty(txt)
        badICs = [];
        fprintf('No ICs selected for rejection for %s.\n', baseName);
    else
        badICs = sscanf(txt, '%d').';
        fprintf('Selected ICs for rejection in %s: %s\n', baseName, mat2str(badICs));
    end

    % ---------------------------------
    % Remove selected ICs
    % ---------------------------------
    if isempty(badICs)
        EEG_clean = EEG_ica;
        fprintf('No ICs removed for %s.\n', baseName);
    else
        EEG_clean = pop_subcomp(EEG_ica, badICs, 0);
    
        % Keep your prior workflow: average rereference again after IC removal
        EEG_clean = pop_reref(EEG_clean, []);
        EEG_clean = eeg_checkset(EEG_clean);
    
        fprintf('Removed ICs and re-referenced cleaned data for %s.\n', baseName);
    end
    
    % ---------------------------------
    % Save cleaned ICA dataset
    % ---------------------------------
    EEG_clean.setname  = [baseName '_ica_clean'];
    EEG_clean.filename = [baseName '_ica_clean.set'];
    EEG_clean.filepath = taskFolder;
    EEG_clean.etc.badICs = badICs;
    
    pop_saveset(EEG_clean, ...
        'filename', EEG_clean.filename, ...
        'filepath', taskFolder);
    
    fprintf('Saved cleaned ICA dataset:\n%s\n', fullfile(taskFolder, EEG_clean.filename));
    
    pop_eegplot(EEG_clean, 1, 1, 1);
    set(gcf, 'Name', ['Cleaned EEG after ICA - ' baseName], 'NumberTitle', 'off');

    % ---------------------------------
    % Optional second ICA (non-modal workflow)
    % ---------------------------------
    drawnow;
    
    choiceTxt = input(sprintf('Run a SECOND ICA on %s? Type y or n: ', baseName), 's');
    choiceTxt = lower(strtrim(choiceTxt));
    
    if strcmp(choiceTxt, 'y') || strcmp(choiceTxt, 'yes')
        fprintf('Running second ICA on %s ...\n', baseName);
    
        rankClean = rank(double(EEG_clean.data(:,:))');
        fprintf('Estimated cleaned data rank: %d\n', rankClean);
    
        if rankClean < EEG_clean.nbchan
            EEG_ica2 = pop_runica(EEG_clean, ...
                'icatype', icaAlgo, ...
                'extended', 1, ...
                'pca', rankClean, ...
                'interrupt', 'on');
        else
            EEG_ica2 = pop_runica(EEG_clean, ...
                'icatype', icaAlgo, ...
                'extended', 1, ...
                'interrupt', 'on');
        end
    
        EEG_ica2 = eeg_checkset(EEG_ica2);
    
        pop_eegplot(EEG_ica2, 0, 1, 1);
        set(gcf, 'Name', ['Second ICA - ' baseName], 'NumberTitle', 'off');
    
        nPlot2 = size(EEG_ica2.icaweights, 1);
        nCols2 = ceil(sqrt(nPlot2));
        nRows2 = ceil(nPlot2 / nCols2);
    
        pop_topoplot(EEG_ica2, 0, 1:nPlot2, [baseName ' second ICA'], [nRows2 nCols2], 0, 'electrodes', 'on');
        set(gcf, 'Name', ['Second ICA topographies - ' baseName], 'NumberTitle', 'off');
    
        EEG_ica2.setname  = [baseName '_ica_clean_ica2'];
        EEG_ica2.filename = [baseName '_ica_clean_ica2.set'];
        EEG_ica2.filepath = taskFolder;
    
        pop_saveset(EEG_ica2, ...
            'filename', EEG_ica2.filename, ...
            'filepath', taskFolder);
    
        fprintf('Second ICA completed and saved:\n%s\n', fullfile(taskFolder, EEG_ica2.filename));
    else
        fprintf('Second ICA skipped for %s.\n', baseName);
    end
    %if strcmp(choice, 'Yes')
    %   EEG_final = EEG_ica2;
    %else
    %   EEG_final = EEG_clean;
end


fprintf('\n========================================\n');
fprintf('Batch ICA workflow and final filtering finished.\n');
fprintf('All outputs saved in:\n%s\n', taskFolder);
%clearvars -except streams T_events taskFolder subjID EEG_final


%% ============================================
% Build EEG frequency-band regressors aligned to fNIRS task time
% NEW METHOD:
%   - No STFT interpolation
%   - No extrapolation
%   - No padding
%   - For each fNIRS timestamp:
%       1) Take a 2-second EEG window centered on that fNIRS timestamp
%       2) Compute Welch PSD for each EEG channel
%       3) Extract band power for each band
%       4) Use PCA across EEG channels to create ONE regressor per band
%
% Final output:
%   TimeSec | ValidForGLM | Delta | Theta | Alpha | Beta | Gamma
%
% This gives beta coefficients later as:
%   frequency band × fNIRS channel × Hb type
%% ============================================
%
% Input EEG files:
%   EEG250_<subjID>_<TASK>_filt_ica_clean.set
%
% Input fNIRS files:
%   Pruned_<subjID>_<TASK>.nirs   or   pruned_<subjID>_<TASK>.nirs
%
% Final output:
%   regTblEEG = [time x eegbands] on the EXACT fNIRS task timestamps
%   number of EEG regressor rows = number of fNIRS timestamps
%
% Optional debug output:
%   regTblEEG_raw = EEG/STFT-grid version before interpolation
%% ============================================

%% ============================================
% Build EEG frequency-band regressors aligned EXACTLY to fNIRS task time
%
% NEW METHOD:
%   - No STFT interpolation
%   - No extrapolation
%   - No padding
%   - For each fNIRS timestamp:
%       1) Take a 2-second EEG window centered on that fNIRS timestamp
%       2) Compute Welch PSD for each EEG channel
%       3) Extract band power for each band
%       4) Use PCA across EEG channels to create ONE regressor per band
%
% Final output:
%   TimeSec | ValidForGLM | Delta | Theta | Alpha | Beta | Gamma
%
% This gives beta coefficients later as:
%   frequency band × fNIRS channel × Hb type
%% ============================================

clc;
clear;
close all;
eeglab;

% ---------------------------------------------------------
% 0) Select folder with parsed task-specific fNIRS files
% ---------------------------------------------------------
fnirsFolder = uigetdir(pwd, 'Select folder containing parsed task .nirs files');
if isequal(fnirsFolder, 0)
    error('No fNIRS folder selected.');
end

fnirsFiles = dir(fullfile(fnirsFolder, 'Pruned_*.nirs'));
if isempty(fnirsFiles)
    error('No .nirs files found in:\n%s', fnirsFolder);
end

fprintf('Found %d parsed fNIRS task file(s).\n', numel(fnirsFiles));
for i = 1:numel(fnirsFiles)
    fprintf('fNIRS file %d: %s\n', i, fnirsFiles(i).name);
end

%% ---------------------------------------------------------
% 1) Select folder with clean EEG task files
% ---------------------------------------------------------
taskFolder = uigetdir(pwd, 'Select folder containing *_filt_ica_clean.set files');
if isequal(taskFolder, 0)
    error('No EEG task folder selected.');
end

setFiles = dir(fullfile(taskFolder, '*_filt_ica_clean.set'));
if isempty(setFiles)
    error('No *_filt_ica_clean.set files found in:\n%s', taskFolder);
end

fprintf('Found %d EEG clean task file(s).\n', numel(setFiles));
for i = 1:numel(setFiles)
    fprintf('EEG file %d: %s\n', i, setFiles(i).name);
end

% ---------------------------------------------------------
% 2) Frequency band definitions
% ---------------------------------------------------------
bandNames = {'Delta','Theta','Alpha','Beta','Gamma'};

bandLabels = { ...
    'Delta (1-3.99 Hz)', ...
    'Theta (4-7.99 Hz)', ...
    'Alpha (8-12.99 Hz)', ...
    'Beta (13-30.99 Hz)', ...
    'Gamma (31-58.99 Hz)'};

bandFileTags = { ...
    'Delta_1_3p99_Hz', ...
    'Theta_4_7p99_Hz', ...
    'Alpha_8_12p99_Hz', ...
    'Beta_13_30p99_Hz', ...
    'Gamma_31_58p99_Hz'};

bandRanges = [ ...
     1    3.99;
     4    7.99;
     8   12.99;
    13   30.99;
    31   58.99];

nBands = size(bandRanges, 1);

% ---------------------------------------------------------
% 3) Parameters
% ---------------------------------------------------------
winSec = 2.0;              % centered 2-second EEG window 
halfWin = winSec / 2;      % 1 sec before and 1 sec after each fNIRS timestamp

diagRows = cell(0,11);
exportSubjID = '';

% ---------------------------------------------------------
% 4) Loop through cleaned EEG task files
% ---------------------------------------------------------
for k = 1:numel(setFiles)

    clear EEG fnirsData nirsTime_task regTime bandPowerCh bandPowerPC1
    clear bandPowerPC1_Z validForGLM PC1_explained PC1_loadings
     % VERY IMPORTANT:
    % Reset bad intervals for every new subject/task
    badSegmentsSec = zeros(0,2);

    thisFile = setFiles(k).name;
    [~, baseName, ~] = fileparts(thisFile);

    fprintf('\n====================================\n');
    fprintf('Processing %d / %d: %s\n', k, numel(setFiles), thisFile);

    % -----------------------------------------------------
    % Parse subject ID and task from EEG filename
    % Expected: EEG250_###_TASK_filt_ica_clean.set
    % -----------------------------------------------------
    tok = regexp(baseName, '^EEG250_(\d+)_(.+)_filt_ica_clean$', 'tokens', 'once');

    if isempty(tok)
        warning('Could not parse subject/task from EEG filename: %s. Skipping.', thisFile);
        continue;
    end

    subjID   = tok{1};
    taskName = tok{2};

    if isempty(exportSubjID)
        exportSubjID = subjID;
    end

    % -----------------------------------------------------
    % Match fNIRS file by subject ID + task name
    % -----------------------------------------------------
    expectedFnirsName1 = sprintf('Pruned_%s_%s.nirs', subjID, taskName);
    expectedFnirsName2 = sprintf('pruned_%s_%s.nirs', subjID, taskName);

    fnirsNames = {fnirsFiles.name};

    matchIdx = find(strcmpi(fnirsNames, expectedFnirsName1) | ...
                    strcmpi(fnirsNames, expectedFnirsName2), 1, 'first');

    if isempty(matchIdx)
        matchIdx = find(contains(upper(fnirsNames), upper(['_' subjID '_'])) & ...
                        contains(upper(fnirsNames), upper(taskName)), 1, 'first');
    end

    if isempty(matchIdx)
        warning('No matching parsed fNIRS file found for EEG task %s subject %s. Skipping.', ...
            taskName, subjID);
        continue;
    end

    fnirsFile = fullfile(fnirsFolder, fnirsFiles(matchIdx).name);
    fprintf('Matched EEG task %s to fNIRS file:\n%s\n', taskName, fnirsFile);

    % -----------------------------------------------------
    % Load fNIRS task file and extract time vector
    % -----------------------------------------------------
    fnirsData = load(fnirsFile, '-mat');

    if isfield(fnirsData, 't')
        nirsTime_task = fnirsData.t(:);
    elseif isfield(fnirsData, 'nirs') && isfield(fnirsData.nirs, 't')
        nirsTime_task = fnirsData.nirs.t(:);
    else
        error('Could not find time vector t in %s.', fnirsFile);
    end

    if isempty(nirsTime_task) || numel(nirsTime_task) < 2
        warning('Parsed fNIRS file %s has no usable time vector. Skipping.', fnirsFile);
        continue;
    end

    % Make fNIRS time relative to task start
    nirsTime_task = nirsTime_task - nirsTime_task(1);
    regTime = nirsTime_task(:);

    fnirsTaskPoints = numel(regTime);
    fnirsTaskDurationSec = regTime(end) - regTime(1);

    fprintf('Matched fNIRS task points: %d\n', fnirsTaskPoints);
    fprintf('fNIRS task duration: %.3f sec\n', fnirsTaskDurationSec);

    % -----------------------------------------------------
    % Load cleaned EEG task file
    % -----------------------------------------------------
    EEG = pop_loadset('filename', thisFile, 'filepath', taskFolder);
    EEG = eeg_checkset(EEG);

    if isempty(EEG.data) || EEG.pnts == 0
        warning('Skipping %s because EEG is empty.', thisFile);
        continue;
    end

    EEG.data = double(EEG.data);

    fs = EEG.srate;
    eegData = double(EEG.data);      % channels x samples
    nCh = EEG.nbchan;

    eegTime = ((0:EEG.pnts-1) ./ fs)';

    eegTaskPoints = EEG.pnts;
    eegTaskDurationSec = EEG.xmax - EEG.xmin;

    fprintf('Matched EEG task points: %d\n', eegTaskPoints);
    fprintf('EEG task duration: %.3f sec\n', eegTaskDurationSec);

    % -----------------------------------------------------
    % Timing diagnostics
    % -----------------------------------------------------
    nirsDt = median(diff(regTime));
    durationDiffSec = eegTaskDurationSec - fnirsTaskDurationSec;
    diffInFnirsFrames = durationDiffSec / nirsDt;

    % -----------------------------------------------------
    % Channel labels
    % -----------------------------------------------------
    chanLabels = cell(1, nCh);

    for ch = 1:nCh
        if isfield(EEG, 'chanlocs') && numel(EEG.chanlocs) >= ch && ...
                isfield(EEG.chanlocs(ch), 'labels') && ~isempty(EEG.chanlocs(ch).labels)

            chanLabels{ch} = EEG.chanlocs(ch).labels;
        else
            chanLabels{ch} = sprintf('Ch%d', ch);
        end
    end

    % -----------------------------------------------------
    % Centered 2-second Welch settings
    % -----------------------------------------------------
    winSamp = round(winSec * fs);
    nfft = max(256, 2^nextpow2(winSamp)); % to find spacing between frequency bins

    fprintf('Centered Welch settings -> fs: %.3f Hz | window: %.2f s | samples: %d | nfft: %d\n', ...
        fs, winSec, winSamp, nfft);

    % -----------------------------------------------------
    % Valid rows:
    % A full centered window must exist.
    %
    % Example:
    %   fNIRS time = 0 sec requires EEG -1 to +1 sec, impossible.
    %   Therefore first ~1 sec and last ~1 sec are invalid.
    % -----------------------------------------------------
    validForGLM = ...
        regTime >= eegTime(1) + halfWin & ...
        regTime <= eegTime(end) - halfWin;

    fprintf('Centered windows available before PSD: %d / %d fNIRS samples\n', ...
        sum(validForGLM), numel(validForGLM));
    %% -----------------------------------------------------
    % Exclude manually identified bad EEG intervals
    %
    % badSegmentsSec contains ORIGINAL task-relative times.
    %
    % Example:
    %     [0 24
    %      67 70]
    %
    % Each band-power estimate uses a centered 2-sec EEG
    % window, therefore any window overlapping a bad
    % segment is excluded from ValidForGLM.
    % -----------------------------------------------------
    
    badIntervalFile = fullfile(taskFolder, ...
        sprintf('EEG250_%s_%s_filt_BadEEGIntervals.mat', ...
        subjID, taskName));
    
    % Always start empty for this subject/task
    badSegmentsSec = zeros(0,2);
    
    if exist(badIntervalFile, 'file')
    
        Sbad = load(badIntervalFile);
    
        if isfield(Sbad, 'badSegmentsSec')
    
            badSegmentsSec = Sbad.badSegmentsSec;
    
            fprintf('\nLoaded bad EEG intervals:\n%s\n', ...
                badIntervalFile);
    
            disp(badSegmentsSec);
    
            if ~isempty(badSegmentsSec)
    
                validBeforeBadSegments = validForGLM;
    
                for iBad = 1:size(badSegmentsSec,1)
    
                    badStart = badSegmentsSec(iBad,1);
                    badEnd   = badSegmentsSec(iBad,2);
    
                    % Current EEG window:
                    %
                    % regTime-halfWin  -->  regTime+halfWin
                    %
                    % Reject if this window overlaps bad EEG.
                    overlapsBadEEG = ...
                        (regTime + halfWin >= badStart) & ...
                        (regTime - halfWin <= badEnd);
    
                    validForGLM(overlapsBadEEG) = false;
    
                    fprintf(['Bad EEG segment %d: %.3f - %.3f sec\n' ...
                             '  fNIRS-centered windows overlapping segment: %d\n'], ...
                        iBad, ...
                        badStart, ...
                        badEnd, ...
                        sum(overlapsBadEEG));
    
                end
    
                newlyInvalid = ...
                    validBeforeBadSegments & ~validForGLM;
    
                fprintf('\nManual bad-EEG masking summary:\n');
    
                fprintf('  Valid before masking : %d / %d\n', ...
                    sum(validBeforeBadSegments), ...
                    numel(validForGLM));
    
                fprintf('  Newly invalid        : %d\n', ...
                    sum(newlyInvalid));
    
                fprintf('  Valid after masking  : %d / %d\n\n', ...
                    sum(validForGLM), ...
                    numel(validForGLM));
    
            else
    
                fprintf('Bad interval file exists but contains no rejected intervals.\n');
    
            end
    
        else
    
            warning(['Bad EEG interval MAT exists but does not contain ' ...
                     'badSegmentsSec:\n%s'], ...
                     badIntervalFile);
    
        end
    
    else
    
        fprintf('\nNo manually rejected EEG intervals for:\n');
        fprintf('Subject %s | Task %s\n', subjID, taskName);
    
    end


    % Preallocate:
    % bandPowerCh = fNIRS time x frequency band x EEG channel
    bandPowerCh = nan(numel(regTime), nBands, nCh);

    % -----------------------------------------------------
    % Compute Welch band power for each fNIRS timestamp and EEG channel
    % -----------------------------------------------------
    for iT = 1:numel(regTime)

        if ~validForGLM(iT)
            continue;
        end

        tCenter = regTime(iT);
        tStart = tCenter - halfWin;
        tEnd   = tCenter + halfWin;

        idx = eegTime >= tStart & eegTime < tEnd;

        if sum(idx) < round(0.90 * winSamp)
            validForGLM(iT) = false;
            continue;
        end

        for ch = 1:nCh

            x = eegData(ch, idx);
            x = x(:);

            if any(~isfinite(x)) || std(x) == 0
                continue;
            end

            % Remove DC offset
            x = detrend(x, 'constant');

            % Welch PSD inside the centered 2-second window. It returns freq and power
            [pxx, f] = pwelch( ...
                x, ...
                hamming(length(x)), ...
                0, ...
                nfft, ...
                fs);

            % Integrate PSD within each frequency band (for domain of alpha , beta, gamma,...)
            for b = 1:nBands

                lo = bandRanges(b, 1);
                hi = bandRanges(b, 2);

                if b == nBands
                    bandIdx = f >= lo & f <= hi;
                else
                    bandIdx = f >= lo & f < hi;
                end

                if any(bandIdx)
                    bandPowerCh(iT, b, ch) = trapz(f(bandIdx), pxx(bandIdx));
                end
            end
        end
    end

    % Final valid rows must have at least one finite EEG channel for every band
    validForGLM = validForGLM & squeeze(all(any(isfinite(bandPowerCh), 3), 2));

    fprintf('Final valid rows after Welch band power: %d / %d\n', ...
        sum(validForGLM), numel(validForGLM));

    if sum(validForGLM) < 10
        warning('Very few valid rows for %s. Skipping.', baseName);
        continue;
    end

    % -----------------------------------------------------
    % PCA across EEG channels separately for each band
    %
    % Goal:
    %   one final regressor per frequency band
    %
    % IMPORTANT METHOD:
    %   - use raw Welch band-power values
    %   - NO log10 transform
    %   - NO z-score before PCA
    %   - mean-center each EEG channel before PCA
    %   - apply PCA across EEG channels
    %   - keep PC1
    %   - flip PC1 sign if mean loading is negative
    %
    % Final regressors:
    %   Delta_PC1, Theta_PC1, Alpha_PC1, Beta_PC1, Gamma_PC1
    % -----------------------------------------------------
    
    bandPowerPC1 = zeros(numel(regTime), nBands);
    PC1_explained = nan(1, nBands);
    PC1_loadings = nan(nCh, nBands);
    PC1_channelMeans = nan(nCh, nBands);
    
    for b = 1:nBands
    
        fprintf('\nRunning raw mean-centered PCA for %s...\n', bandLabels{b});
    
        % X = time x EEG channels for this frequency band
        % These are RAW Welch band-power values.
        X = squeeze(bandPowerCh(:, b, :));
    
        % Use only valid rows for PCA fitting
        X_valid = X(validForGLM, :);
    
        % Keep EEG channels that are finite and nonconstant
        goodCh = all(isfinite(X_valid), 1) & ...
                 std(X_valid, 0, 1, 'omitnan') > 0;
    
        if sum(goodCh) < 2
            warning('Not enough usable EEG channels for PCA in %s for %s. Skipping this band.', ...
                bandLabels{b}, baseName);
            continue;
        end
    
        % Keep only usable EEG channels
        X_use = X_valid(:, goodCh);
    
        % -------------------------------------------------
        % Mean-center only
        % No log-transform.
        % No z-score.
        % -------------------------------------------------
        channelMeans = mean(X_use, 1, 'omitnan');
        X_use = X_use - channelMeans;
    
        % PCA across EEG channels.
        % We already mean-centered manually, so do not let pca center again.
        [coeff, score, ~, ~, explained] = pca(X_use, 'Centered', false);
    
        pc1 = score(:, 1);
        load1 = coeff(:, 1);% how much each channel contributed in PC
    
        % -------------------------------------------------
        % Fix PCA sign ambiguity for consistency
        % If the average loading is negative, flip PC1 and loadings.
        % This makes interpretation more consistent across subjects/tasks.
        % -------------------------------------------------
        % standardizes the direction.
        if mean(load1, 'omitnan') < 0 % check the average loading if it is negative flip it, score × loading needs to be 1
            pc1 = -pc1;
            load1 = -load1;
        end
    
        % Put PC1 back into full-length vector
        % Invalid rows remain 0 in the CSV, but will be excluded later in GLM.
        bandPowerPC1(validForGLM, b) = pc1;
        bandPowerPC1(~validForGLM, b) = 0;
    
        % Save PCA diagnostics
        PC1_explained(b) = explained(1);
    
        tmpLoad = nan(nCh, 1);
        tmpLoad(goodCh) = load1;
        PC1_loadings(:, b) = tmpLoad;
    
        tmpMeans = nan(nCh, 1);
        tmpMeans(goodCh) = channelMeans;
        PC1_channelMeans(:, b) = tmpMeans;
    
        fprintf('%s: PC1 explained variance = %.2f%%\n', ...
            bandLabels{b}, PC1_explained(b));
    end

    % -----------------------------------------------------
    % Remove bad frequency-band regressors if needed
    % -----------------------------------------------------
    badBands = any(~isfinite(bandPowerPC1(validForGLM,:)), 1) | ...
               std(bandPowerPC1(validForGLM,:), 0, 1, 'omitnan') == 0 | ...
               isnan(PC1_explained);

    if any(badBands)
        fprintf('Removing bad frequency-band regressors:\n');
        disp(bandFileTags(badBands)');
    end

    bandPowerPC1(:, badBands) = [];
    
    bandFileTagsUsed = bandFileTags(~badBands);
    bandLabelsUsed = bandLabels(~badBands);
    bandNamesUsed = bandNames(~badBands);
    PC1_explained_used = PC1_explained(~badBands);
    PC1_loadings_used = PC1_loadings(:, ~badBands);
    PC1_channelMeans_used = PC1_channelMeans(:, ~badBands);

    if isempty(bandFileTagsUsed)
        warning('No usable frequency-band regressors for %s. Skipping.', baseName);
        continue;
    end

    % -----------------------------------------------------
    % Final z-score of PC1 regressors using valid rows only
    % -----------------------------------------------------
    mu = mean(bandPowerPC1(validForGLM,:), 1, 'omitnan');
    sd = std(bandPowerPC1(validForGLM,:), 0, 1, 'omitnan');
    
    badAfterPCA = sd == 0 | ~isfinite(sd);
    
    if any(badAfterPCA)
        fprintf('Removing bad PC1 regressors after PCA z-score check:\n');
        disp(bandFileTagsUsed(badAfterPCA)');
    end
    
    bandPowerPC1(:, badAfterPCA) = [];
    bandFileTagsUsed = bandFileTagsUsed(~badAfterPCA);
    bandLabelsUsed = bandLabelsUsed(~badAfterPCA);
    bandNamesUsed = bandNamesUsed(~badAfterPCA);
    PC1_explained_used = PC1_explained_used(~badAfterPCA);
    PC1_loadings_used = PC1_loadings_used(:, ~badAfterPCA);
    PC1_channelMeans_used = PC1_channelMeans_used(:, ~badAfterPCA);
    
    mu(:, badAfterPCA) = [];
    sd(:, badAfterPCA) = [];
    
    bandPowerPC1_Z = zeros(size(bandPowerPC1));
    
    bandPowerPC1_Z(validForGLM,:) = ...
        (bandPowerPC1(validForGLM,:) - mu) ./ sd;
    
    bandPowerPC1_Z(~validForGLM,:) = 0;
    % -----------------------------------------------------
    % Create final CSV table
    %
    % Important:
    %   Column 1 = TimeSec
    %   Column 2 = ValidForGLM
    %   Columns 3 onward = EEG frequency-band regressors
    % -----------------------------------------------------
    regTblEEG = table(regTime, validForGLM, ...
        'VariableNames', {'TimeSec','ValidForGLM'});

    regTblEEG = [regTblEEG array2table(bandPowerPC1_Z, ...
        'VariableNames', bandFileTagsUsed)];

    % -----------------------------------------------------
    % Save final CSV
    % -----------------------------------------------------
    outEEGCSV = fullfile(taskFolder, ...
        [baseName '_bandpower_PC1_centeredWelch_fnirsaligned.csv']);

    writetable(regTblEEG, outEEGCSV);

    fprintf('Saved FINAL centered-Welch PC1 EEG regressors aligned to fNIRS grid:\n%s\n', ...
        outEEGCSV);

    % -----------------------------------------------------
    % Save MAT file too
    % -----------------------------------------------------
    outEEGMAT = fullfile(taskFolder, ...
        [baseName '_bandpower_PC1_centeredWelch_fnirsaligned.mat']);
    save(outEEGMAT, ...
    'regTblEEG', ...
    'bandPowerCh', ...
    'bandPowerPC1', ...
    'bandPowerPC1_Z', ...
    'regTime', ...
    'validForGLM', ...
    'badSegmentsSec', ...
    'PC1_explained', ...
    'PC1_loadings', ...
    'PC1_channelMeans', ...
    'PC1_explained_used', ...
    'PC1_loadings_used', ...
    'PC1_channelMeans_used', ...
    'bandNamesUsed', ...
    'bandLabelsUsed', ...
    'bandFileTagsUsed', ...
    'bandRanges', ...
    'chanLabels', ...
    'fs', ...
    'winSec', ...
    'winSamp', ...
    'nfft');

    fprintf('Saved centered-Welch PC1 EEG regressor MAT:\n%s\n', outEEGMAT);

    % -----------------------------------------------------
    % Save PCA explained variance report
    % -----------------------------------------------------
    explTbl = table(bandLabelsUsed(:), PC1_explained_used(:), ...
        'VariableNames', {'Band', 'PC1_Explained_Percent'});

    outExplCSV = fullfile(taskFolder, ...
        [baseName '_centeredWelch_PC1_explained.csv']);

    writetable(explTbl, outExplCSV);

    fprintf('Saved PCA explained variance report:\n%s\n', outExplCSV);

    % -----------------------------------------------------
    % Quick plot
    % -----------------------------------------------------
    fig = figure('Name', ['Centered Welch PC1 Explained Variance - ' baseName], ...
        'NumberTitle', 'off');

    bar(PC1_explained_used);

    ax = gca;
    ax.XTick = 1:numel(bandLabelsUsed);
    ax.XTickLabel = bandLabelsUsed;
    xtickangle(ax, 90);

    ylim([0 100]);
    yticks(0:10:100);

    ylabel('Variance Explained (%)');
    title(sprintf('Subject %s - %s', subjID, strrep(taskName, '_', ' ')), ...
        'Interpreter', 'none');

    grid on;

    exportgraphics(fig, fullfile(taskFolder, ...
        [baseName '_centeredWelch_PC1_explainedVariance.png']), ...
        'Resolution', 300);

    close(fig);
    

    % -----------------------------------------------------
    % Add diagnostics row
    % -----------------------------------------------------
    pctIncluded = 100 * sum(validForGLM) / numel(validForGLM);
    
    diagRows(end+1,1:11) = { ...
        subjID, ...
        taskName, ...
        eegTaskPoints, ...
        eegTaskDurationSec, ...
        fnirsTaskPoints, ...
        fnirsTaskDurationSec, ...
        durationDiffSec, ...
        nirsDt, ...
        diffInFnirsFrames, ...
        sum(validForGLM), ...
        pctIncluded};
end

% ---------------------------------------------------------
% 5) Save diagnostics table
% ---------------------------------------------------------
diagTbl = cell2table(diagRows, ...
    'VariableNames', {'SubjectID','Task','EEG_Points','EEG_Duration_Sec', ...
                      'fNIRS_Points','fNIRS_Duration_Sec','Duration_Diff_Sec', ...
                      'Approx_fNIRS_dt_Sec','Diff_in_fNIRS_Frames', ...
                      'ValidRows_For_GLM','PctRows_For_GLM'});

diagTbl = unique(diagTbl, 'rows', 'stable');

if isempty(exportSubjID)
    exportSubjID = 'unknown';
end

outXlsx = fullfile(taskFolder, ...
    sprintf('EEG_fNIRS_centeredWelch_duration_diagnostics_%s.xlsx', exportSubjID));

writetable(diagTbl, outXlsx);

fprintf('Saved duration diagnostics table:\n%s\n', outXlsx);
fprintf('\nDone.\n');