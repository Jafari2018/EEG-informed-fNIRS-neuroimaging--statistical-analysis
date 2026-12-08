%% =========================================================
% Batch EEG-informed fNIRS GLM using Homer3
%
% Runs for:
%   REST, PASAT, TWOBACK, TAP
%
% Expected EEG PCA CSV structure:
%   Column 1 = TimeSec
%   Column 2 = ValidForGLM
%   Column 3:end = EEG PCA frequency-band regressors
%
% Main features:
%   - Reads age from demographics Excel file
%   - Uses tIncAuto to inactivate invalid / zero EEG rows
%   - Uses Homer3 idxBasis=2 modified-gamma HRFs separately for HbO and HbR
%   - Extracts EEG beta values from beta_aux_blks{1}
%   - Converts beta values from M to µM for plots/tables
%   - Uses one common color scale for all heatmaps
%   - Uses one common y-axis scale for all mean-beta plots
%   - Creates activation maps using LONG fNIRS channels only
%   - Activation maps color the source-detector channel LINE, not circles
%   - Activation maps show numeric beta values on each channel line
%   - All activation maps share one common color scale
%
% No helper functions are used.
%% =========================================================

clc;
clear;
close all;

% ---------------------------------------------------------
% Set Homer3 path
% ---------------------------------------------------------

cd('/Users/behnazj/Desktop/Levan/Software/Homer3');
setpaths;

% ---------------------------------------------------------
% Select folders
% ---------------------------------------------------------

eegCsvFolder = uigetdir(pwd, 'Select folder containing EEG PCA CSV files');

if isequal(eegCsvFolder, 0)
    error('No EEG CSV folder selected.');
end
% ============================================================
% LIST AVAILABLE EEG PC1 CSV FILES
% ============================================================

fprintf('\n============================================================\n');
fprintf(' AVAILABLE EEG PC1 CSV FILES\n');
fprintf('============================================================\n');

eegPc1Files = dir(fullfile( ...
    eegCsvFolder, ...
    '*_filt_ica_clean_bandpower_PC1_centeredWelch_fnirsaligned.csv'));

if isempty(eegPc1Files)

    fprintf('NO matching EEG PC1 CSV files found in:\n%s\n', ...
        eegCsvFolder);

else

    fprintf('EEG PCA folder:\n%s\n\n', eegCsvFolder);

    fprintf('Found %d matching EEG PC1 file(s):\n', ...
        numel(eegPc1Files));

    for k = 1:numel(eegPc1Files)
        fprintf('  %2d. %s\n', ...
            k, eegPc1Files(k).name);
    end

end

fprintf('============================================================\n\n');
%%
nirsFolder = uigetdir(pwd, 'Select folder containing matching task .nirs files');

if isequal(nirsFolder, 0)
    error('No NIRS folder selected.');
end
% ============================================================
% LIST AVAILABLE TASK NIRS FILES
% ============================================================

fprintf('\n============================================================\n');
fprintf(' AVAILABLE fNIRS TASK FILES\n');
fprintf('============================================================\n');

nirsFilesAvailable = dir(fullfile(nirsFolder, 'Pruned_*.nirs'));

if isempty(nirsFilesAvailable)

    fprintf('NO .nirs files found in:\n%s\n', ...
        nirsFolder);

else

    fprintf('fNIRS folder:\n%s\n\n', nirsFolder);

    fprintf('Found %d .nirs file(s):\n', ...
        numel(nirsFilesAvailable));

    for k = 1:numel(nirsFilesAvailable)
        fprintf('  %2d. %s\n', ...
            k, nirsFilesAvailable(k).name);
    end

end

fprintf('============================================================\n\n');

outRoot = fullfile(eegCsvFolder, 'EEG_informed_fNIRS_GLM_outputs');

fprintf('\nEEG CSV folder:\n%s\n', eegCsvFolder);
fprintf('NIRS folder:\n%s\n', nirsFolder);
fprintf('Output folder:\n%s\n', outRoot);

%% ---------------------------------------------------------
% Tasks to process
% ---------------------------------------------------------

tasks_all = ["REST","PASAT","TWOBACK","TAP"];

% ---------------------------------------------------------
% Load demographics and select subject
% ---------------------------------------------------------

demographicsFile = '/Users/behnazj/Desktop/Levan/Data/demogrpahics.xlsx';


sheetnames(demographicsFile)
demographics = readtable(demographicsFile, ...
    'Sheet', 'Sheet1', ...   % change this to the correct sheet name
    'ReadVariableNames', true, ...
    'VariableNamingRule', 'preserve');

% Keep only the first 4 columns: id, age, gender, notes
demographics = demographics(:, 1:4);

% Remove completely empty columns
emptyCols = varfun(@(x) all(ismissing(x)), demographics, 'OutputFormat', 'uniform');
demographics(:, emptyCols) = [];

% Clean variable names
demographics.Properties.VariableNames = {'id','age','gender','notes'};

demographics.id = string(demographics.id);
demographics.age = double(demographics.age);
demographics.gender = string(demographics.gender);
demographics.notes = string(demographics.notes);


[idIdx, ok] = listdlg( ...
    'PromptString', 'Select Subject ID:', ...
    'ListString', demographics.id, ...
    'SelectionMode', 'single', ...
    'ListSize', [300 300]);

if ~ok
    error('No subject selected.');
end

subjID = demographics.id(idIdx);
subjDigits = regexp(subjID, '\d+', 'match');
subjDigits = subjDigits{end};   % example: "012"

subjFileID = subjDigits;         % use this for all output filenames

subjNum = regexp(subjID, '\d+', 'match');
if isempty(subjNum)
    error('Invalid subjID format.');
end

fprintf('Selected subject: %s \n', subjID);

age = demographics.age(idIdx);
fprintf('Subject age: %.2f\n', age);

% ============================================================
% TASK AVAILABILITY CHECK
% ============================================================

fprintf('\n============================================================\n');
fprintf(' TASK INPUT AVAILABILITY CHECK\n');
fprintf('============================================================\n');

tasksCheck = ["REST","PASAT","TWOBACK","TAP"];

for k = 1:numel(tasksCheck)

    taskCheck = char(tasksCheck(k));

    eegPatternCheck = sprintf( ...
        '*%s*%s*bandpower_PC1_centeredWelch_fnirsaligned.csv', ...
        subjDigits, taskCheck);

    eegCheck = dir(fullfile( ...
        eegCsvFolder, eegPatternCheck));

    nirsPatternCheck = sprintf( ...
        '*%s*%s*.nirs', ...
        subjDigits, taskCheck);

    nirsCheck = dir(fullfile( ...
        nirsFolder, nirsPatternCheck));

    fprintf('\n%-8s : ', taskCheck);

    if isempty(eegCheck)
        fprintf('EEG PC1 = MISSING');
    else
        fprintf('EEG PC1 = FOUND');
    end

    fprintf(' | ');

    if isempty(nirsCheck)
        fprintf('fNIRS = MISSING');
    else
        fprintf('fNIRS = FOUND');
    end

end

fprintf('\n============================================================\n\n');

% ============================================================
% Aim-1 fNIRS-only GLM output folder
% ============================================================

outRootAim1 = fullfile( ...
    '/Users/behnazj/Desktop/Levan/Data', ...
    char(subjID), ...
    'Aim1GLM');

if ~exist(outRootAim1, 'dir')
    mkdir(outRootAim1);
end

fprintf('Aim-1 fNIRS-only GLM output folder:\n%s\n', outRootAim1);

if ~exist(outRoot, 'dir')
    mkdir(outRoot);
end

% ---------------------------------------------------------
% Shared parameters
% ---------------------------------------------------------

lambda = [760 850];

% DPF formula from your current script
alpha = 223.3;
beta_dpf  = 0.05624;
gamma_dpf = 0.8493;
delta = -5.723e-7;
epsilon = 0.001245;
zeta = -0.9025;

DPF = alpha + beta_dpf * (age^gamma_dpf) + ...
      delta * (lambda.^3) + ...
      epsilon * (lambda.^2) + ...
      zeta .* lambda;

DPF = DPF(:)';

disp(table(lambda(:), DPF(:), 'VariableNames', {'Wavelength','DPF'}));

% fNIRS preprocessing
hpf = 0.01;
lpf = 0.09;

iqr = 1.219;
turnon = 1;

% GLM parameters
rhoSD_ssThresh = 1.0;%source-detector distance threshold for short channels
trange = [0 25];%HRF time window.
glmSolveMethod = 1; % ordinary least squares to solve GLM
idxBasis = 2; % modified gamma function for HRF shape

% Homer3 modified-gamma HRF parameters with no undershoot and different parameters for different parameters for HbO and HbR:
% HbO peak around 6 s; HbR peak around 10 s
% Main EEG-HRF convolution below uses:
% HbO: tau = 3.0, sigma = 3.0
% HbR: tau = 7.0, sigma = 3.0
paramsBasis = [3.0 3.0 7.0 3.0];%HRF basis-function parameters tau and sigma parameters
%tau shows stretching the HRF along the time axis. sigma controls the amount of rise

flagNuisanceRMethod = 1;%Nuisance-regression method for short channels. 1--> Most highly correlated short-separation channel
driftOrder = 3; %polynomial drift regression order of 3
c_vector = 0; %Contrast vector across conditions

% ---------------------------------------------------------
% Batch summary and plot storage
% ---------------------------------------------------------

BatchSummary = table();

% Store heatmap data so all heatmaps use one common color scale
HeatmapStore = struct( ...
    'subjID', {}, ...
    'task', {}, ...
    'hbLabel', {}, ...
    'betaMat_uM', {}, ...
    'regressorNames', {}, ...
    'longChannels', {}, ...
    'ml_pairs', {}, ...
    'taskOutDir', {});

globalHeatmapAbsMax_uM = 0;

% Store mean-beta data so all mean-beta plots use one common y-axis scale
MeanBetaStore = struct( ...
    'subjID', {}, ...
    'task', {}, ...
    'hbLabel', {}, ...
    'meanBeta_uM', {}, ...
    'semBeta_uM', {}, ...
    'regressorNames', {}, ...
    'taskOutDir', {});

globalMeanBetaAbsMax_uM = 0;

% Store activation-map data so all activation maps use one common color scale
ActivationMapStore = struct( ...
    'subjID', {}, ...
    'task', {}, ...
    'taskOutDir', {}, ...
    'regressorNames', {}, ...
    'longChannels', {}, ...
    'ml_pairs', {}, ...
    'SrcPos', {}, ...
    'DetPos', {}, ...
    'B_uM', {}, ...
    'B_HbT_uM', {});

globalActivationAbsMax_uM = 0;

% =========================================================
% Loop over tasks
% =========================================================

for iTask = 1:numel(tasks_all)

    taskName = tasks_all(iTask);
    taskChar = char(taskName);

    fprintf('\n\n============================================================\n');
    fprintf('Processing task: %s\n', taskChar);
    fprintf('============================================================\n');

    try

        % -------------------------------------------------
        % Find matching EEG PCA CSV
        % -------------------------------------------------

        % Find matching EEG PCA CSV
        subjDigits = regexp(subjID, '\d+', 'match');
        subjDigits = subjDigits{end};   % "012"
        
        csvPattern = sprintf( ...
            '*%s*%s*bandpower_PC1_centeredWelch_fnirsaligned.csv', ...
            subjDigits, taskChar);
        
        csvCandidates = dir(fullfile(eegCsvFolder, csvPattern));
        
        if isempty(csvCandidates)
            error('No exact EEG fNIRS-aligned PCA CSV found for subject %s task %s.', ...
                subjID, taskChar);
        end
        
        if numel(csvCandidates) > 1
            fprintf('\nMultiple matching EEG CSV files found:\n');
            disp({csvCandidates.name}');
            error('Multiple exact EEG PCA CSV matches found. Resolve before continuing.');
        end
        
        csvFile = fullfile(csvCandidates(1).folder, csvCandidates(1).name);
        
        fprintf('Using EEG CSV:\n%s\n', csvFile);
        % Find matching NIRS file
        nirsFile = '';
        
        nirsPatterns = {
            sprintf('Pruned_%s_%s.nirs', subjID, taskChar)
            sprintf('pruned_%s_%s.nirs', subjID, taskChar)
            sprintf('nirs_%s_%s.nirs', subjID, taskChar)
            sprintf('*_%s_%s.nirs', subjID, taskChar)
            sprintf('*%s*%s*.nirs', subjID, taskChar)
            sprintf('*%s*%s*.nirs', subjDigits, taskChar)
            sprintf('*%s*.nirs', taskChar)
        };
        
        for p = 1:numel(nirsPatterns)
            tmp = dir(fullfile(nirsFolder, nirsPatterns{p}));
            if ~isempty(tmp)
                [~, newestNirsIdx] = max([tmp.datenum]);
                nirsFile = fullfile(tmp(newestNirsIdx).folder, tmp(newestNirsIdx).name);
                break;
            end
        end
        
        if isempty(nirsFile)
            warning('No matching NIRS file found for subject %s task %s. Skipping.', subjID, taskChar);
            continue;
        end
        
        fprintf('Using NIRS file:\n%s\n', nirsFile);
        % -------------------------------------------------
        % Output directory for this task
        % -------------------------------------------------

        taskOutDir = fullfile(outRoot, taskChar);

        if ~exist(taskOutDir, 'dir')
            mkdir(taskOutDir);
        end


        % -------------------------------------------------
        % Load EEG PCA CSV
        % -------------------------------------------------

        regTbl = readtable(csvFile);

        if width(regTbl) < 3
            error('CSV must contain TimeSec, ValidForGLM, and at least one EEG regressor.');
        end

        timeEEG = regTbl{:,1};

        validRaw = regTbl{:,2};

        if islogical(validRaw)
            validForGLM = validRaw;
        elseif isnumeric(validRaw)
            validForGLM = validRaw ~= 0;
        elseif iscell(validRaw)
            validString = string(validRaw);
            validForGLM = strcmpi(validString, "true") | ...
                          strcmpi(validString, "1") | ...
                          strcmpi(validString, "yes");
        elseif isstring(validRaw) || ischar(validRaw)
            validString = string(validRaw);
            validForGLM = strcmpi(validString, "true") | ...
                          strcmpi(validString, "1") | ...
                          strcmpi(validString, "yes");
        else
            error('Unsupported ValidForGLM column type.');
        end

        validForGLM = validForGLM(:);

        regressorNames = regTbl.Properties.VariableNames(3:end);

        % Column 3 onward = EEG PCA frequency-band regressors
        Araw_full = regTbl{:,3:end};

        fprintf('Loaded EEG PCA CSV: %d rows x %d regressors\n', ...
            size(Araw_full,1), size(Araw_full,2));

        disp('EEG regressors:');
        disp(regressorNames(:));

        % -------------------------------------------------
        % Load NIRS
        % -------------------------------------------------

        nirsData = load(nirsFile, '-mat');

        fprintf('Loaded NIRS file: %s\n', nirsFile);
        fprintf('nirsData.d size: %d x %d\n', size(nirsData.d,1), size(nirsData.d,2));

        % -------------------------------------------------
        % Measurement list and masks
        % -------------------------------------------------

        ml = nirsData.SD.MeasList;
        mlActAuto = nirsData.SD.MeasListAct(:);

        ml_full = nirsData.SD.MeasList;
        lstW1 = find(ml_full(:,4) == 1);
        pairAct = nirsData.SD.MeasListAct(lstW1) == 1;

        fprintf('Full MeasList size: %d x %d\n', size(ml_full,1), size(ml_full,2));
        fprintf('Number of wavelength-1 pairs: %d\n', length(lstW1));
        fprintf('pairAct length for GLM: %d\n', length(pairAct));

        % -------------------------------------------------
        % Short and long separation channels
        % -------------------------------------------------

        lst = find(ml(:,4) == 1);
        rhoSD = zeros(length(lst),1);

        for iML = 1:length(lst)
            src = ml(lst(iML),1);
            det = ml(lst(iML),2);
            rhoSD(iML) = norm(nirsData.SD.SrcPos(src,:) - nirsData.SD.DetPos(det,:));
        end

        activePairs = mlActAuto(lst) == 1;

        lstSS = lst(rhoSD <= rhoSD_ssThresh & activePairs);
        lstLS = lst(rhoSD >  rhoSD_ssThresh & activePairs);

        fprintf('Active short-separation pairs: %d\n', length(lstSS));
        fprintf('Active long-separation pairs: %d\n', length(lstLS));

        % -------------------------------------------------
        % Convert to SNIRF object
        % -------------------------------------------------

        snirfIn = SnirfClass(nirsData);

        intensity = snirfIn.data;
        probe = snirfIn.probe;

        % -------------------------------------------------
        % Homer3 preprocessing
        % -------------------------------------------------

        dod = hmrR_Intensity2OD(intensity);

        SD_wavelet = nirsData.SD;
        SD_wavelet.MeasListAct = nirsData.SD.MeasListAct(:);

        dod_mc = dod;

        dod_mc.dataTimeSeries = hmrR_MotionCorrectWavelet_Nirs( ...
            dod.dataTimeSeries, ...
            SD_wavelet, ...
            iqr, ...
            turnon);

        dc = hmrR_OD2Conc(dod_mc, probe, DPF);

        dc = hmrR_BandpassFilt(dc, hpf, lpf);

        % -------------------------------------------------
        % Check EEG and fNIRS lengths
        % -------------------------------------------------

        tNIRS = dc(1).GetTime();
        nT = length(tNIRS);
        dt = mean(diff(tNIRS));

        if size(Araw_full,1) ~= nT
            error(['EEG PCA CSV rows must match fNIRS time points.\n' ...
                   'EEG rows = %d, fNIRS rows = %d'], size(Araw_full,1), nT);
        end
        % -------------------------------------------------
        % Verify exact EEG/fNIRS time alignment
        % -------------------------------------------------
        
        tNIRSrel = tNIRS(:) - tNIRS(1);
        timeEEGrel = timeEEG(:) - timeEEG(1);
        
        if numel(timeEEGrel) ~= numel(tNIRSrel)
            error('EEG and fNIRS time vectors have different lengths.');
        end
        
        maxTimeDiff = max(abs(timeEEGrel - tNIRSrel));
        
        fprintf('Maximum EEG-fNIRS timestamp difference = %.9f s\n', maxTimeDiff);
        
        timeTol = max(1e-6, 0.01*dt);
        
        if maxTimeDiff > timeTol
            error(['EEG and fNIRS timestamps are not aligned. ' ...
                   'Maximum difference = %.9f s.'], maxTimeDiff);
        end

        if numel(validForGLM) ~= nT
            error('ValidForGLM length does not match fNIRS time length.');
        end

        % -------------------------------------------------
        % tIncAuto: inactivate invalid / zero EEG rows
        % -------------------------------------------------

        finiteRows = all(isfinite(Araw_full), 2);

        % Rows where all EEG PCA regressors are zero
        zeroEEGRows = all(abs(Araw_full) < 1e-12, 2);

        unexpectedZeroRows = validForGLM & zeroEEGRows;
        
        if any(unexpectedZeroRows)
            warning('%d ValidForGLM rows contain all-zero EEG regressors.', ...
                sum(unexpectedZeroRows));
        end
        % -------------------------------------------------
        % Final EEG-validity mask for EEG-informed GLM
        % -------------------------------------------------
        
        keepRows = ...
            validForGLM & ...
            finiteRows & ...
            ~zeroEEGRows;

        % -------------------------------------------------
        % Report contiguous invalid EEG intervals
        % -------------------------------------------------
        % Initialize in case there are no bad intervals
        badStart  = [];
        badEnd    = [];
        badDurSec = [];
        badMask = ~keepRows;
        
        dBad = diff([false; badMask; false]);
        
        badStart = find(dBad == 1);
        badEnd   = find(dBad == -1) - 1;
        
        if ~isempty(badStart)
        
            badDurSec = (badEnd - badStart + 1) * dt;
        
            fprintf('\nInvalid EEG intervals for %s:\n', taskChar);
        
            for iBad = 1:numel(badStart)
                fprintf('  Gap %d: %.2f to %.2f s | duration %.2f s\n', ...
                    iBad, ...
                    tNIRSrel(badStart(iBad)), ...
                    tNIRSrel(badEnd(iBad)), ...
                    badDurSec(iBad));
            end
        
            fprintf('  Longest invalid interval = %.2f s\n', max(badDurSec));
        end
        % Actual EEG-validity mask used for EEG-informed GLM
        tIncAuto = {double(keepRows(:))};

        fprintf('\nTime-point inactivation report for %s:\n', taskChar);
        fprintf('  ValidForGLM rows: %d / %d\n', sum(validForGLM), nT);
        fprintf('  Finite EEG rows: %d / %d\n', sum(finiteRows), nT);
        fprintf('  Zero EEG PCA rows: %d / %d\n', sum(zeroEEGRows), nT);
        fprintf('  Rows included in GLM: %d / %d\n', sum(keepRows), nT);
        fprintf('  Rows inactivated in GLM: %d / %d\n', sum(~keepRows), nT);
        fprintf('  GLM inclusion percentage: %.1f%%\n', ...
                100 * sum(keepRows) / nT);

        if sum(keepRows) < 20
            error('Too few valid EEG/fNIRS rows remain for GLM.');
        end

        keepIdx = find(keepRows);

        if any(diff(keepIdx) > 1)
            warning(['Internal invalid EEG intervals detected for task %s. ' ...
                'They will be excluded from GLM fitting and replaced by the ' ...
                'centered mean (0) only for HRF convolution continuity.'], ...
                taskChar);
        end

        dc_glm = dc;
        Araw = Araw_full;



        % -------------------------------------------------
        % Homer3 idxBasis = 2 modified-gamma HRF
        % Separate HbO/HbR EEG-HRF regressors for GLM
        % -------------------------------------------------
        
        tHRF = 0:dt:30;
        % Optimizing the general linear model for functional near-infrared spectroscopy: 
        % an adaptive hemodynamic response function approach
        % safer block-style timing
        tau_HbO = 3.0;
        sigma_HbO = 3.0;   % HbO peak = 6 s
        
        tau_HbR = 7.0;
        sigma_HbR = 3.0;   % HbR peak = 10 s
        
        hrf_HbO = (exp(1) .* ((tHRF - tau_HbO).^2 ./ sigma_HbO^2)) .* ...
                  exp(-((tHRF - tau_HbO).^2 ./ sigma_HbO^2));
        hrf_HbO(tHRF < tau_HbO) = 0;
        hrf_HbO = hrf_HbO ./ max(abs(hrf_HbO));
        
        hrf_HbR = (exp(1) .* ((tHRF - tau_HbR).^2 ./ sigma_HbR^2)) .* ...
                  exp(-((tHRF - tau_HbR).^2 ./ sigma_HbR^2));
        hrf_HbR(tHRF < tau_HbR) = 0;
        hrf_HbR = hrf_HbR ./ max(abs(hrf_HbR));

        
        figHRF = figure('Visible','off');
        plot(tHRF, hrf_HbO, 'r-', 'LineWidth', 2);
        hold on;
        plot(tHRF, hrf_HbR, 'b-', 'LineWidth', 2);
        hold off;
        xlabel('Time (s)');
        ylabel('Normalized HRF amplitude');
        title(sprintf('%s - Homer3 idxBasis=2 modified-gamma HRFs', taskChar));
        legend('HbO HRF', 'HbR HRF');
        grid on;
        
        exportgraphics(figHRF, ...
            fullfile(taskOutDir, sprintf('%s_%s_Homer_idxBasis2_HbO_HbR_HRFs.png', subjFileID, taskChar)), ...
            'Resolution', 300);
        
        close(figHRF);
        
        % -------------------------------------------------
        % Prepare EEG-informed design matrix Aaux
        % Aaux(:,:,1) = HbO-HRF-convolved EEG regressors
        % Aaux(:,:,2) = HbR-HRF-convolved EEG regressors
        % -------------------------------------------------
        
        finiteReg = all(isfinite(Araw(keepRows,:)), 1);
        nonconstantReg = std(Araw(keepRows,:), 0, 1, 'omitnan') > 0;
        goodReg = finiteReg & nonconstantReg;
        
        if any(~goodReg)
            fprintf('\nRemoving bad EEG PCA regressors before HRF convolution:\n');
            disp(regressorNames(~goodReg)');
        end
        
        Araw = Araw(:, goodReg);
        regressorNames = regressorNames(goodReg);
        
        if isempty(regressorNames)
            error('No usable EEG PCA regressors remain.');
        end
        
        
        % -------------------------------------------------
        % Center EEG regressors using VALID EEG rows only
        % -------------------------------------------------
        
        muRaw = mean(Araw(keepRows,:), 1, 'omitnan');
        Acenter = Araw - muRaw;
        
        % Keep invalid rows explicitly missing in the stored centered signal
        Acenter(~keepRows,:) = NaN;
        
        % -------------------------------------------------
        % Make continuous EEG regressor ONLY for HRF convolution
        % -------------------------------------------------
        
        AcenterForConv = Acenter;
        
        % Invalid EEG rows are unknown and remain excluded from the GLM.
        % For HRF convolution only, replace them with the valid-data
        % centered mean (= 0) to preserve a continuous predictor.
        AcenterForConv(~keepRows,:) = 0;
        
        % Safety check
        if any(~isfinite(AcenterForConv), 'all')
            error('Nonfinite EEG values remain before HRF convolution.');
        end
        % -------------------------------------------------
        % Continuous HRF convolution
        % -------------------------------------------------
        
        Aconv_HbO = zeros(size(AcenterForConv));
        Aconv_HbR = zeros(size(AcenterForConv));
        
        for kReg = 1:size(AcenterForConv,2)
        
            tmpConvO = conv(AcenterForConv(:,kReg), hrf_HbO(:), 'full');
            Aconv_HbO(:,kReg) = tmpConvO(1:nT);
        
            tmpConvR = conv(AcenterForConv(:,kReg), hrf_HbR(:), 'full');
            Aconv_HbR(:,kReg) = tmpConvR(1:nT);
        
        end
        
        % Safety check after convolution
        if any(~isfinite(Aconv_HbO), 'all') || ...
           any(~isfinite(Aconv_HbR), 'all')
        
            error('Nonfinite values found in HRF-convolved EEG regressors.');
        end
            
        
        % -------------------------------------------------
        % Z-score statistics using included rows only
        % -------------------------------------------------
        
        muConv_HbO = mean(Aconv_HbO(keepRows,:), 1, 'omitnan');
        sdConv_HbO = std(Aconv_HbO(keepRows,:), 0, 1, 'omitnan');
        
        muConv_HbR = mean(Aconv_HbR(keepRows,:), 1, 'omitnan');
        sdConv_HbR = std(Aconv_HbR(keepRows,:), 0, 1, 'omitnan');
        
        % -------------------------------------------------
        % Identify unusable HRF-convolved regressors
        % -------------------------------------------------
        
        badConv = ...
            ~isfinite(muConv_HbO) | ...
            ~isfinite(sdConv_HbO) | ...
            ~isfinite(muConv_HbR) | ...
            ~isfinite(sdConv_HbR) | ...
            sdConv_HbO <= 0 | ...
            sdConv_HbR <= 0;
        
        if any(badConv)
        
            fprintf('\nRemoving unusable EEG-HRF regressors:\n');
            disp(regressorNames(badConv)');
        
            Aconv_HbO(:,badConv) = [];
            Aconv_HbR(:,badConv) = [];
            regressorNames(badConv) = [];
        
            muConv_HbO(badConv) = [];
            sdConv_HbO(badConv) = [];
            muConv_HbR(badConv) = [];
            sdConv_HbR(badConv) = [];
        end
        
        if isempty(regressorNames)
            error('No usable EEG-HRF regressors remain after convolution.');
        end
        

        
        Aaux_HbO = (Aconv_HbO - muConv_HbO) ./ sdConv_HbO;
        Aaux_HbR = (Aconv_HbR - muConv_HbR) ./ sdConv_HbR;
        % Excluded rows are ignored by tIncAuto and set to 0
        Aaux_HbO(~keepRows,:) = 0;
        Aaux_HbR(~keepRows,:) = 0;
        

        
        badCols = any(~isfinite(Aaux_HbO), 1) | any(~isfinite(Aaux_HbR), 1);
        
        if any(badCols)
            fprintf('\nRemoving nonfinite final Aaux columns:\n');
            disp(regressorNames(badCols)');
            Aaux_HbO(:, badCols) = [];
            Aaux_HbR(:, badCols) = [];
            regressorNames(badCols) = [];
        end
        if isempty(regressorNames)
            error('No usable EEG regressors remain in final Aaux.');
        end
        
        % Final 3D Aaux passed into modified hmrR_GLM_NoStim
        Aaux = zeros(nT, size(Aaux_HbO,2), 2);
        Aaux(:,:,1) = Aaux_HbO;
        Aaux(:,:,2) = Aaux_HbR;
        
        fprintf('\nFinal Aaux size for %s: %d x %d x %d\n', ...
            taskChar, size(Aaux,1), size(Aaux,2), size(Aaux,3));
        
        disp('Final regressors used in GLM:');
        disp(regressorNames(:));

        % -------------------------------------------------
        % Run GLM
        % -------------------------------------------------

        rcMap = [];%No tCCA
        stim = [];% No stimulus

        ml_pairs_glm = dc_glm(1).GetMeasListSrcDetPairs('reshape');

        fprintf('\nGLM pairs: %d, pairAct length: %d\n', ...
            size(ml_pairs_glm,1), length(pairAct));
        if size(ml_pairs_glm,1) ~= numel(pairAct)

            error(['GLM channel-pair count does not match pairAct. ' ...
                   'GLM pairs = %d, pairAct = %d.'], ...
                   size(ml_pairs_glm,1), ...
                   numel(pairAct));
        
        end

        mlActAuto_glm = {double(pairAct(:))};

        [dcAvg, dcAvgStd, nTrials, dcNew, dcResid, dcSum2, beta, beta_aux_blks, R, hmrstats] = ...
            hmrR_GLM_NoStim(dc_glm, stim, probe, mlActAuto_glm, Aaux, tIncAuto, rcMap, ...
                         trange, glmSolveMethod, idxBasis, paramsBasis, ...
                         rhoSD_ssThresh, flagNuisanceRMethod, driftOrder, c_vector);

        disp('EEG-informed GLM complete.');
        % ============================================================
        % AIM 1: fNIRS-ONLY NUISANCE GLM
        % No EEG auxiliary regressors
        % ============================================================
        
        fprintf('\n============================================================\n');
        fprintf(' AIM 1: fNIRS-ONLY NUISANCE GLM\n');
        fprintf('============================================================\n');
        
        % No stimulus regressors
        stim_Aim1 = [];
        
        % No EEG auxiliary regressors
        Aaux_Aim1 = [];
        
        % IMPORTANT:
        % Aim 1 should not inherit EEG-related invalid-row censoring.
        % Use all rows in the already preprocessed task time series.
        % fNIRS motion correction has already been performed upstream.
        % has already been performed upstream.
        tIncAuto_Aim1 = {ones(nT,1)};
        
        fprintf('Aim-1 included rows: %d / %d\n', ...
            sum(tIncAuto_Aim1{1}), nT);
        
        [dcAvg_Aim1, dcAvgStd_Aim1, nTrials_Aim1, ...
         dcNew_Aim1, dcResid_Aim1, dcSum2_Aim1, ...
         beta_Aim1, beta_aux_Aim1, R_Aim1, hmrstats_Aim1] = ...
            hmrR_GLM_NoStim( ...
                dc_glm, ...
                stim_Aim1, ...
                probe, ...
                mlActAuto_glm, ...
                Aaux_Aim1, ...
                tIncAuto_Aim1, ...
                rcMap, ...
                trange, ...
                glmSolveMethod, ...
                idxBasis, ...
                paramsBasis, ...
                rhoSD_ssThresh, ...
                flagNuisanceRMethod, ...
                driftOrder, ...
                c_vector);
        
        fprintf('Aim-1 fNIRS-only GLM complete.\n');
        if iscell(beta_aux_Aim1)
        
            auxHasValues_Aim1 = any( ...
                ~cellfun(@isempty, beta_aux_Aim1));
        
        else
        
            auxHasValues_Aim1 = ~isempty(beta_aux_Aim1);
        
        end
        
        if auxHasValues_Aim1
        
            warning(['Aim-1 returned non-empty auxiliary beta values even though ' ...
                     'Aaux_Aim1 was empty. Check hmrR_GLM_NoStim.']);
        
        else
        
            fprintf('Aim-1 auxiliary beta output is empty as expected.\n');
        
        end
        % ============================================================
        % Extract Aim-1 nuisance-cleaned fNIRS
        % ============================================================
        
        yAim1Clean = ...
            dcNew_Aim1(1).GetDataTimeSeries('reshape');
        
        yAim1Resid = ...
            dcResid_Aim1(1).GetDataTimeSeries('reshape');
        
        tAim1 = dc_glm(1).GetTime();
        
        % Check that dcNew and residual are effectively identical
        % because there are no regressors of interest in Aim 1.
        if ~isequal(size(yAim1Clean), size(yAim1Resid))
            error('Aim-1 dcNew and dcResid dimensions do not match.');
        end
        
        aim1MaxDiff = ...
            max(abs(yAim1Clean(:) - yAim1Resid(:)), ...
            [], 'omitnan');
        
        fprintf('Aim-1 max |dcNew - dcResid| = %.3g\n', ...
            aim1MaxDiff);
        if aim1MaxDiff > 1e-10
            warning(['Aim-1 dcNew and dcResid differ more than expected. ' ...
                     'Max difference = %.3g'], aim1MaxDiff);
        end
        % ============================================================
        % Save Aim-1 results separately
        % ============================================================
        
        outMatAim1 = fullfile( ...
            outRootAim1, ...
            sprintf('%s_%s_Aim1_fNIRS_only_NoAux_GLM.mat', ...
            subjFileID, taskChar));
        
        save(outMatAim1, ...
            'subjFileID', ...
            'taskChar', ...
            'nirsFile', ...
            'dc_glm', ...
            'dcAvg_Aim1', ...
            'dcAvgStd_Aim1', ...
            'nTrials_Aim1', ...
            'dcNew_Aim1', ...
            'dcResid_Aim1', ...
            'dcSum2_Aim1', ...
            'beta_Aim1', ...
            'beta_aux_Aim1', ...
            'R_Aim1', ...
            'hmrstats_Aim1', ...
            'yAim1Clean', ...
            'yAim1Resid', ...
            'tAim1', ...
            'aim1MaxDiff', ...
            'tIncAuto_Aim1', ...
            'mlActAuto_glm', ...
            'pairAct', ...
            'trange', ...
            'glmSolveMethod', ...
            'idxBasis', ...
            'paramsBasis', ...
            'rhoSD_ssThresh', ...
            'flagNuisanceRMethod', ...
            'driftOrder', ...
            'c_vector', ...
            '-v7.3');
        
        fprintf('Saved Aim-1 result:\n%s\n', outMatAim1);

        % -------------------------------------------------
        % Long channels
        % -------------------------------------------------

        yBefore = dc_glm(1).GetDataTimeSeries('reshape');
        %dcNew: removes nuisance components while retaining the stimulus response and unexplained noise.
        yAfter  = dcNew(1).GetDataTimeSeries('reshape');
        tPlot = dc_glm(1).GetTime();

        ml_pairs = dc_glm(1).GetMeasListSrcDetPairs('reshape');

        SrcPos = probe.GetSrcPos();
        DetPos = probe.GetDetPos();

        longChannels = [];

        for ch = 1:size(ml_pairs,1)

            src = ml_pairs(ch,1);
            det = ml_pairs(ch,2);

            rho = norm(SrcPos(src,:) - DetPos(det,:));

            if rho > rhoSD_ssThresh && pairAct(ch) == 1
                longChannels(end+1) = ch; %#ok<AGROW>
            end
        end

        fprintf('Active long channels for %s: %d\n', taskChar, length(longChannels));

        % -------------------------------------------------
        % Extract EEG beta values from beta_aux_blks
        %
        % beta_aux_blks{1} is:
        %   EEG regressors x fNIRS channels x HbO/HbR
        %
        % Convert to:
        %   B = EEG regressors x HbO/HbR x fNIRS channels
        %
        % Then convert:
        %   B_uM = B * 1e6
        % -------------------------------------------------

        nReg = length(regressorNames);
        nChGLM = size(yBefore, 3);
        nHbBeta = 2;   % beta_aux_blks from your function contains HbO and HbR only

        fprintf('\nRaw beta_aux_blks class: %s\n', class(beta_aux_blks));

        if iscell(beta_aux_blks)
            beta_aux_cell = beta_aux_blks{1};% HRF beta coefficients separately for each data block
        else
            beta_aux_cell = beta_aux_blks;
        end

        fprintf('beta_aux_cell size: [%s]\n', num2str(size(beta_aux_cell)));
        fprintf('Expected approximately: nReg x nChannels x 2 = %d x %d x 2\n', ...
            nReg, nChGLM);

        if isempty(beta_aux_cell)
            error('beta_aux_blks{1} is empty. The GLM did not return EEG auxiliary beta values.');
        end

        if ndims(beta_aux_cell) < 3
            error(['beta_aux_blks{1} is not 3D. Size = [%s].\n' ...
                   'Expected nReg x nChannels x 2.'], num2str(size(beta_aux_cell)));
        end

        if size(beta_aux_cell,1) ~= nReg
            error(['First dimension of beta_aux_blks{1} does not match number of EEG regressors.\n' ...
                   'size(beta_aux_blks{1},1) = %d, nReg = %d'], ...
                   size(beta_aux_cell,1), nReg);
        end

        if size(beta_aux_cell,3) ~= 2
            error(['Third dimension of beta_aux_blks{1} should be 2 for HbO/HbR.\n' ...
                   'size(beta_aux_blks{1},3) = %d'], size(beta_aux_cell,3));
        end
        if size(beta_aux_cell,2) ~= nChGLM

            error(['Second dimension of beta_aux_blks does not match ' ...
                   'number of fNIRS channels. beta channels = %d, ' ...
                   'GLM channels = %d.'], ...
                   size(beta_aux_cell,2), ...
                   nChGLM);
        
        end

        % B is in M
        B = permute(beta_aux_cell, [1 3 2]);

        % B_uM is in micromolar
        B_uM = B * 1e6;

        % HbT in µM = HbO + HbR
        B_HbT_uM = squeeze(B_uM(:,1,:) + B_uM(:,2,:));

        fprintf('Oriented B size: [%s] = regressors x HbO/HbR x channels\n', ...
            num2str(size(B)));

        hbLabels = {'HbO','HbR'};

        % -------------------------------------------------
        % Build beta table WITHOUT row-extension warnings
        % -------------------------------------------------
        
        nLong = length(longChannels);
        nRowsHbOR = nReg * nHbBeta * nLong;
        nRowsHbT  = nReg * nLong;
        nRowsTotal = nRowsHbOR + nRowsHbT;
        
        SubjectID = strings(nRowsTotal,1);
        Task      = strings(nRowsTotal,1);
        Regressor = strings(nRowsTotal,1);
        HbType    = strings(nRowsTotal,1);
        
        Channel  = zeros(nRowsTotal,1);
        Source   = zeros(nRowsTotal,1);
        Detector = zeros(nRowsTotal,1);
        Beta_M   = zeros(nRowsTotal,1);
        Beta_uM  = zeros(nRowsTotal,1);
        
        row = 0;
        
        % HbO and HbR rows
        for r = 1:nReg
            for h = 1:nHbBeta
                for ii = 1:nLong
        
                    ch = longChannels(ii);
                    row = row + 1;
        
                    SubjectID(row) = string(subjID);
                    Task(row)      = string(taskChar);
                    Regressor(row) = string(regressorNames{r});
                    HbType(row)    = string(hbLabels{h});
        
                    Channel(row)  = ch;
                    Source(row)   = ml_pairs(ch,1);
                    Detector(row) = ml_pairs(ch,2);
        
                    Beta_M(row)  = B(r,h,ch);
                    Beta_uM(row) = B_uM(r,h,ch);
                end
            end
        end
        
        % HbT rows
        for r = 1:nReg
            for ii = 1:nLong
        
                ch = longChannels(ii);
                row = row + 1;
        
                SubjectID(row) = string(subjID);
                Task(row)      = string(taskChar);
                Regressor(row) = string(regressorNames{r});
                HbType(row)    = "HbT";
        
                Channel(row)  = ch;
                Source(row)   = ml_pairs(ch,1);
                Detector(row) = ml_pairs(ch,2);
        
                Beta_M(row)  = B(r,1,ch) + B(r,2,ch);
                Beta_uM(row) = B_HbT_uM(r,ch);
            end
        end
        
        BetaTable = table( ...
            SubjectID, Task, Regressor, HbType, ...
            Channel, Source, Detector, Beta_M, Beta_uM);
        
        betaCsvName = fullfile(taskOutDir, ...
            sprintf('%s_%s_EEG_informed_fNIRS_beta_values_uM.csv', subjFileID, taskChar));
        
        writetable(BetaTable, betaCsvName);
        
        fprintf('Saved beta table:\n%s\n', betaCsvName);
        % -------------------------------------------------
        % Also save combined beta table to central BetaValues folder
        % One file per subject per task
        % -------------------------------------------------
        
        centralBetaDir = '/Users/behnazj/Desktop/Levan/Data/BetaValues';
        
        if ~exist(centralBetaDir, 'dir')
            mkdir(centralBetaDir);
        end
        
        subjDigits = regexp(subjID, '\d+', 'match');
        subjDigits = subjDigits{end};
        
        centralBetaCsvName = fullfile(centralBetaDir, ...
            sprintf('%s_%s_beta_values_uM.csv', subjDigits, taskChar));
        
        writetable(BetaTable, centralBetaCsvName);
        
        fprintf('Saved central beta table:\n%s\n', centralBetaCsvName);

        % -------------------------------------------------
        % Store heatmap data for common color scale later
        % -------------------------------------------------

        for h = 1:nHbBeta

            if isempty(longChannels)
                continue;
            end

            betaMat_uM = squeeze(B_uM(:, h, longChannels));
            % betaMat_uM = regressors x long channels

            if ~isempty(betaMat_uM)
                thisMax = max(abs(betaMat_uM(:)), [], 'omitnan');

                if isfinite(thisMax)
                    globalHeatmapAbsMax_uM = max(globalHeatmapAbsMax_uM, thisMax);
                end
            end

            HeatmapStore(end+1).subjID = subjFileID; %#ok<SAGROW>
            HeatmapStore(end).task = taskChar;
            HeatmapStore(end).hbLabel = hbLabels{h};
            HeatmapStore(end).betaMat_uM = betaMat_uM;
            HeatmapStore(end).regressorNames = regressorNames;
            HeatmapStore(end).longChannels = longChannels;
            HeatmapStore(end).ml_pairs = ml_pairs;
            HeatmapStore(end).taskOutDir = taskOutDir;
        end

        % -------------------------------------------------
        % Store mean beta data for common y-axis scale later
        % -------------------------------------------------

        if ~isempty(longChannels)

            meanBeta_uM = mean(B_uM(:,:,longChannels), 3, 'omitnan');
            semBeta_uM = std(B_uM(:,:,longChannels), 0, 3, 'omitnan') ./ sqrt(length(longChannels));

            for h = 1:nHbBeta

                yLower = meanBeta_uM(:,h) - semBeta_uM(:,h);
                yUpper = meanBeta_uM(:,h) + semBeta_uM(:,h);

                thisMeanPlotMax = max(abs([yLower(:); yUpper(:)]), [], 'omitnan');

                if isfinite(thisMeanPlotMax)
                    globalMeanBetaAbsMax_uM = max(globalMeanBetaAbsMax_uM, thisMeanPlotMax);
                end

                MeanBetaStore(end+1).subjID = subjFileID; %#ok<SAGROW>
                MeanBetaStore(end).task = taskChar;
                MeanBetaStore(end).hbLabel = hbLabels{h};
                MeanBetaStore(end).meanBeta_uM = meanBeta_uM(:,h);
                MeanBetaStore(end).semBeta_uM = semBeta_uM(:,h);
                MeanBetaStore(end).regressorNames = regressorNames;
                MeanBetaStore(end).taskOutDir = taskOutDir;
            end
        end

        % -------------------------------------------------
        % Store activation map data for common activation scale later
        % -------------------------------------------------

        if ~isempty(longChannels)

            tmpHbO = B_uM(:,1,longChannels);
            tmpHbR = B_uM(:,2,longChannels);
            
            maxHbO = max(abs(tmpHbO(:)), [], 'omitnan');
            maxHbR = max(abs(tmpHbR(:)), [], 'omitnan');
            
            % HbT is still computed and saved, but not used for plotting scale
            theseMax = [maxHbO, maxHbR];
            theseMax = theseMax(isfinite(theseMax));

            if ~isempty(theseMax)
                globalActivationAbsMax_uM = max([globalActivationAbsMax_uM, theseMax]);
            end
        end

        ActivationMapStore(end+1).subjID = subjFileID; %#ok<SAGROW>
        ActivationMapStore(end).task = taskChar;
        ActivationMapStore(end).taskOutDir = taskOutDir;
        ActivationMapStore(end).regressorNames = regressorNames;
        ActivationMapStore(end).longChannels = longChannels;
        ActivationMapStore(end).ml_pairs = ml_pairs;
        ActivationMapStore(end).SrcPos = SrcPos;
        ActivationMapStore(end).DetPos = DetPos;
        ActivationMapStore(end).B_uM = B_uM;
        ActivationMapStore(end).B_HbT_uM = B_HbT_uM;

        % -------------------------------------------------
        % Plot before vs after regression
        % -------------------------------------------------

        beforeAfterDir = fullfile(taskOutDir, 'before_after_regression');

        if ~exist(beforeAfterDir, 'dir')
            mkdir(beforeAfterDir);
        end

        for ii = 1:length(longChannels)

            ch = longChannels(ii);

            fig = figure('Visible','off');

            subplot(2,1,1);
            plot(tPlot, squeeze(yBefore(:,1,ch)), 'LineWidth', 1);
            hold on;
            plot(tPlot, squeeze(yAfter(:,1,ch)), 'LineWidth', 1);
            hold off;
            title(sprintf('%s %s Long Channel %d - HbO Before vs After Regression', subjFileID, taskChar, ch));
            xlabel('Time (s)');
            ylabel('HbO concentration (M/L)');
            legend('Before regression', 'After regression');

            subplot(2,1,2);
            plot(tPlot, squeeze(yBefore(:,2,ch)), 'LineWidth', 1);
            hold on;
            plot(tPlot, squeeze(yAfter(:,2,ch)), 'LineWidth', 1);
            hold off;
            title(sprintf('Subject %s %s Long Channel %d - HbR Before vs After Regression', subjFileID, taskChar, ch));
            xlabel('Time (s)');
            ylabel('HbR concentration');
            legend('Before regression', 'After regression');

            outFig = fullfile(beforeAfterDir, ...
                sprintf('%s_%s_channel_%03d_before_after.png', subjFileID, taskChar, ch));

            exportgraphics(fig, outFig, 'Resolution', 300);
            close(fig);
        end

        % -------------------------------------------------
        % Save MAT output
        % -------------------------------------------------

        outMat = fullfile(taskOutDir, ...
            sprintf('%s_%s_EEG_informed_fNIRS_GLM_outputs.mat', subjFileID, taskChar));

        save(outMat, ...
            'csvFile', ...
            'nirsFile', ...
            'regTbl', ...
            'regressorNames', ...
            'timeEEG', ...
            'validForGLM', ...
            'keepRows', ...
            'AcenterForConv', ...
            'tIncAuto', ...
            'Araw_full', ...
            'Araw', ...
            'Acenter', ...
            'badStart', ...
            'badEnd', ...
            'badDurSec', ...
            'badMask', ...
            'hrf_HbO', ...
            'hrf_HbR', ...
            'tau_HbO', ...
            'sigma_HbO', ...
            'tau_HbR', ...
            'sigma_HbR', ...
            'Aconv_HbO', ...
            'Aconv_HbR', ...
            'Aaux_HbO', ...
            'Aaux_HbR', ...
            'Aaux', ...
            'tHRF', ...
            'dc_glm', ...
            'dcNew', ...
            'dcResid', ...
            'beta', ...
            'beta_aux_blks', ...
            'beta_aux_cell', ...
            'B', ...
            'B_uM', ...
            'B_HbT_uM', ...
            'BetaTable', ...
            'longChannels', ...
            'ml_pairs', ...
            'R', ...
            'hmrstats', ...
            '-v7.3');

        fprintf('Saved MAT output:\n%s\n', outMat);

        % -------------------------------------------------
        % Success summary
        % -------------------------------------------------

        successRow = table( ...
            string(subjID), ...
            string(taskChar), ...
            true, ...
            "OK", ...
            nT, ...
            sum(keepRows), ...
            length(regressorNames), ...
            length(longChannels), ...
            'VariableNames', {'SubjectID','Task','Success','Message', ...
                              'NTime','NIncluded', ...
                              'NRegressors','NLongChannels'});

        BatchSummary = [BatchSummary; successRow]; %#ok<AGROW>

    catch ME

        warning('Task %s failed: %s', taskChar, ME.message);

        failedRow = table( ...
            string(subjID), ...
            string(taskChar), ...
            false, ...
            string(ME.message), ...
            NaN, ...
            NaN, ...
            NaN, ...
            NaN, ...
            'VariableNames', {'SubjectID','Task','Success','Message', ...
                              'NTime','NIncluded', ...
                              'NRegressors','NLongChannels'});

        BatchSummary = [BatchSummary; failedRow]; %#ok<AGROW>
    end
end

% ---------------------------------------------------------
% Plot all beta heatmaps using one common color scale
% ---------------------------------------------------------

fprintf('\nCreating heatmaps with common color scale across all tasks...\n');

if isempty(HeatmapStore)

    warning('No heatmap data were stored. Skipping heatmap plotting.');

else

    if globalHeatmapAbsMax_uM == 0 || ~isfinite(globalHeatmapAbsMax_uM)

        warning('Global beta max is zero or nonfinite. Using automatic color scale.');
        useCommonHeatmapScale = false;

    else

        useCommonHeatmapScale = true;
        commonHeatmapCLim_uM = [-globalHeatmapAbsMax_uM globalHeatmapAbsMax_uM];

        fprintf('Common heatmap color scale:\n');
        fprintf('  caxis = [%.6g, %.6g] µM\n', commonHeatmapCLim_uM(1), commonHeatmapCLim_uM(2));

        commonScaleTable = table(commonHeatmapCLim_uM(1), commonHeatmapCLim_uM(2), ...
            'VariableNames', {'ColorMin_uM','ColorMax_uM'});

        writetable(commonScaleTable, fullfile(outRoot, ...
            sprintf('%s_common_heatmap_color_scale_uM.csv', subjFileID)));
    end

    for iH = 1:2:numel(HeatmapStore)
    
        H1 = HeatmapStore(iH);
        H2 = HeatmapStore(iH+1);
    
        subj_i = H1.subjID;
        task_i = H1.task;
        taskOutDir_i = H1.taskOutDir;
    
        betaMat_HbO = H1.betaMat_uM;
        betaMat_HbR = H2.betaMat_uM;
    
        regressorNames_i = H1.regressorNames;
        regressorNames_i = cellstr(regressorNames_i);
    
        cleanRegressorNames_i = regressorNames_i;
    
        for rr = 1:length(regressorNames_i)
    
            tmp = regressorNames_i{rr};
            tmp = strrep(tmp, '_Hz', '');
    
            parts = split(tmp, '_');
    
            if numel(parts) >= 3
                bandName = parts{1};
                lowFreq  = strrep(parts{2}, 'p', '.');
                highFreq = strrep(parts{3}, 'p', '.');
    
                cleanRegressorNames_i{rr} = sprintf('%s %s to %s Hz', ...
                    bandName, lowFreq, highFreq);
            else
                cleanRegressorNames_i{rr} = strrep(tmp, '_', ' ');
            end
        end
    
        longChannels_i = H1.longChannels;
        ml_pairs_i = H1.ml_pairs;

        channelLabels_i = strings(length(longChannels_i),1);
        
        for cc = 1:length(longChannels_i)
            ch = longChannels_i(cc);
            src = ml_pairs_i(ch,1);
            det = ml_pairs_i(ch,2);
            channelLabels_i(cc) = sprintf('S%d-D%d', src, det);
        end

    
        fig = figure('Visible','off', ...
            'Color','w', ...
            'Position',[100 100 1600 750]);
    
        t = tiledlayout(fig,1,2, ...
            'TileSpacing','compact', ...
            'Padding','compact');
    
        ax1 = nexttile(t,1);
        ax1.FontSize = 17;

        ax1.FontWeight = 'bold';


        imagesc(ax1, betaMat_HbO');
    
        if useCommonHeatmapScale
            caxis(ax1, commonHeatmapCLim_uM);
        end
    
        title(ax1, 'HbO', ...
            'FontSize',16, ...
            'FontWeight','bold', ...
            'Color','r');
    
        xticks(ax1, 1:length(regressorNames_i));
        xticklabels(ax1, cleanRegressorNames_i);
        xtickangle(ax1, 45);
        ax1.XAxis.FontName = 'Arial';
        ax1.XAxis.FontSize = 15;
        ax1.XAxis.FontWeight = 'bold';
        ax1.YAxis.FontName = 'Arial';
        ax1.YAxis.FontSize = 15;
        ax1.YAxis.FontWeight = 'bold';
        
    
        yticks(ax1, 1:length(longChannels_i));
        yticklabels(ax1, channelLabels_i);
    
        xlabel(ax1, 'Frequency-band regressors', ...
            'FontSize', 16, ...
            'FontWeight', 'bold');
        
        ylabel(ax1, 'Long fNIRS channel', ...
            'FontSize', 16, ...
            'FontWeight', 'bold');
    
        ax2 = nexttile(t,2);

        ax2.FontSize = 17;
        ax2.FontWeight = 'bold';

        imagesc(ax2, betaMat_HbR');
    
        if useCommonHeatmapScale
            caxis(ax2, commonHeatmapCLim_uM);
        end
    
        title(ax2, 'HbR', ...
            'FontSize',16, ...
            'FontWeight','bold', ...
            'Color','b');
    
        xticks(ax2, 1:length(regressorNames_i));
        xticklabels(ax2, cleanRegressorNames_i);
        xtickangle(ax2, 45);
        ax2.XAxis.FontName = 'Arial';
        ax2.XAxis.FontSize = 15;
        ax2.XAxis.FontWeight = 'bold';
        
        ax2.YAxis.FontName = 'Arial';
        ax2.YAxis.FontSize = 15;
        ax2.YAxis.FontWeight = 'bold';
    
        yticks(ax2, 1:length(longChannels_i));
        yticklabels(ax2, channelLabels_i);
    
        xlabel(ax2, 'Frequency-band regressors', ...
            'FontSize', 16, ...
            'FontWeight', 'bold');
        
        ylabel(ax2, 'Long fNIRS channel', ...
            'FontSize', 16, ...
            'FontWeight', 'bold');

        sgtitle(t, sprintf('Subject %s | %s | 1st PC EEG frequency-band regressor mean Beta heatmap', ...
            subj_i, task_i), ...
            'FontWeight','bold', ...
            'FontSize',18);
    
        cb = colorbar(ax2, 'eastoutside');
        cb.Label.String = 'Beta (\muM per 1 SD EEG-HRF regressor)';
        cb.Label.FontWeight = 'bold';
        cb.FontSize = 14;
        cb.FontWeight = 'bold';
    
        outFig = fullfile(taskOutDir_i, ...
            sprintf('%s_%s_beta_heatmap_HbO_HbR_COMMON_SCALE_uM.png', ...
            subj_i, task_i));
    
        exportgraphics(fig, outFig, 'Resolution', 300);
        close(fig);
    
        fprintf('Saved combined HbO/HbR heatmap:\n%s\n', outFig);
    end
end

% ---------------------------------------------------------
% Plot all mean-beta graphs using one common y-axis scale
% ---------------------------------------------------------

fprintf('\nCreating mean-beta plots with common y-axis scale across all tasks and Hb types...\n');

if isempty(MeanBetaStore)

    warning('No mean-beta data were stored. Skipping mean-beta plotting.');

else

    if globalMeanBetaAbsMax_uM == 0 || ~isfinite(globalMeanBetaAbsMax_uM)

        warning('Global mean-beta max is zero or nonfinite. Using automatic y-axis scale.');
        useCommonMeanScale = false;

    else

        useCommonMeanScale = true;

        % Add 5 percent padding so error bars do not touch plot border
        commonMeanYLim_uM = [-1.05 * globalMeanBetaAbsMax_uM, 1.05 * globalMeanBetaAbsMax_uM];

        fprintf('Common mean-beta y-axis scale:\n');
        fprintf('  ylim = [%.6g, %.6g] µM\n', commonMeanYLim_uM(1), commonMeanYLim_uM(2));

        commonMeanScaleTable = table(commonMeanYLim_uM(1), commonMeanYLim_uM(2), ...
            'VariableNames', {'YMin_uM','YMax_uM'});

        writetable(commonMeanScaleTable, fullfile(outRoot, ...
            sprintf('%s_common_mean_beta_y_scale_uM.csv', subjFileID)));
    end

    for iM = 1:2:numel(MeanBetaStore)

        M1 = MeanBetaStore(iM);
        M2 = MeanBetaStore(iM+1);
    
        subj_i = M1.subjID;
        task_i = M1.task;
        taskOutDir_i = M1.taskOutDir;
    
        meanBeta_HbO = M1.meanBeta_uM;
        semBeta_HbO  = M1.semBeta_uM;
    
        meanBeta_HbR = M2.meanBeta_uM;
        semBeta_HbR  = M2.semBeta_uM;
    
        regressorNames_i = M1.regressorNames;
        regressorNames_i = cellstr(regressorNames_i);
    
        cleanRegressorNames_i = regressorNames_i;
    
        for rr = 1:length(regressorNames_i)
    
            tmp = regressorNames_i{rr};
            tmp = strrep(tmp, '_Hz', '');
    
            parts = split(tmp, '_');
    
            if numel(parts) >= 3
                bandName = parts{1};
                lowFreq  = strrep(parts{2}, 'p', '.');
                highFreq = strrep(parts{3}, 'p', '.');
    
                cleanRegressorNames_i{rr} = sprintf('%s %s to %s Hz', ...
                    bandName, lowFreq, highFreq);
            else
                cleanRegressorNames_i{rr} = strrep(tmp, '_', ' ');
            end
        end
    
        fig = figure('Visible','off', ...
            'Color','w', ...
            'Position',[100 100 900 750]);
        
        x = 1:length(regressorNames_i);
        
        Y = [meanBeta_HbO(:), meanBeta_HbR(:)];
        
        b = bar(x, Y, 'grouped');
        b(1).FaceColor = 'r';
        b(2).FaceColor = 'b';
        
        hold on;
        
        ngroups = size(Y,1);
        nbars = size(Y,2);
        groupwidth = min(0.8, nbars/(nbars + 1.5));
        
        for k = 1:nbars
            if k == 1
                err = semBeta_HbO(:);
            else
                err = semBeta_HbR(:);
            end
        
            xErr = x - groupwidth/2 + (2*k-1) * groupwidth / (2*nbars);
        
            errorbar(xErr, Y(:,k), err, ...
                'k.', ...
                'LineWidth', 1.5);
        end
        
        hold off;
        
        if useCommonMeanScale
            ylim(commonMeanYLim_uM);
        end
        
        xticks(x);
        xticklabels(cleanRegressorNames_i);
        xtickangle(45);
        xlim([0.5, length(regressorNames_i) + 0.5]);
        
        ylabel('Mean beta across long channels (\muM)', ...
            'FontSize', 16, ...
            'FontWeight', 'bold');
        
        xlabel('Frequency-band regressors', ...
            'FontSize', 16, ...
            'FontWeight', 'bold');
        
        title(sprintf('Subject %s | %s | 1st PC EEG frequency-band regressor mean Beta', ...
            subj_i, task_i), ...
            'FontWeight','bold', ...
            'FontSize',18);
        
        legend({'HbO','HbR'}, ...
            'Location','best', ...
            'FontSize',12, ...
            'Box','on');
        
        set(gca, ...
            'FontSize',14, ...
            'FontWeight','bold');
        
        grid on;
    
        outFig = fullfile(taskOutDir_i, ...
            sprintf('%s_%s_mean_beta_HbO_HbR_COMMON_SCALE_uM.png', ...
            subj_i, task_i));
    
        exportgraphics(fig, outFig, 'Resolution', 300);
        close(fig);
    
        fprintf('Saved combined HbO/HbR mean-beta plot:\n%s\n', outFig);
    end
end

% ---------------------------------------------------------
% Plot activation maps: one figure per frequency band
% HbO and HbR shown side-by-side with shared colorbar
% ---------------------------------------------------------

fprintf('\nCreating activation-map plots with HbO and HbR together...\n');

hideDetectorLabels = 16;
hideDetectorDots   = 16;

if isempty(ActivationMapStore)

    warning('No activation-map data were stored. Skipping activation-map plotting.');

else

    nC = 256;
    xi = linspace(0,1,nC);
    
    cmapBWR = [ ...
        interp1([0 0.5 1], [0 1 1], xi)', ...
        interp1([0 0.5 1], [0 1 0], xi)', ...
        interp1([0 0.5 1], [1 1 0], xi)' ...
    ];
    sat = 0.45;   % smaller = stronger color contrast
    thisCLim = [-sat sat];

    for iA = 1:numel(ActivationMapStore)

        subj_i = ActivationMapStore(iA).subjID;
        task_i = ActivationMapStore(iA).task;
        taskOutDir_i = ActivationMapStore(iA).taskOutDir;
        regressorNames_i = ActivationMapStore(iA).regressorNames;
        longChannels_i = ActivationMapStore(iA).longChannels;
        ml_pairs_i = ActivationMapStore(iA).ml_pairs;
        SrcPos_i = ActivationMapStore(iA).SrcPos;
        DetPos_i = ActivationMapStore(iA).DetPos;
        B_uM_i = ActivationMapStore(iA).B_uM;

        if isempty(longChannels_i)
            continue;
        end
       

        % Remove channels using detector 16
        keepLong = true(size(longChannels_i));

        for j = 1:length(longChannels_i)
            ch = longChannels_i(j);
            det = ml_pairs_i(ch,2);
            if det == 16
                keepLong(j) = false;
            end
        end

        longChannels_i = longChannels_i(keepLong);

        if isempty(longChannels_i)
            continue;
        end

        longSrcIdx = unique(ml_pairs_i(longChannels_i,1));
        longDetIdx = unique(ml_pairs_i(longChannels_i,2));
        longDetIdx = setdiff(longDetIdx, hideDetectorDots);

        allX = [SrcPos_i(longSrcIdx,1); DetPos_i(longDetIdx,1)];
        allY = [SrcPos_i(longSrcIdx,2); DetPos_i(longDetIdx,2)];

        xRange = max(allX) - min(allX);
        yRange = max(allY) - min(allY);

        if xRange == 0
            xRange = 1;
        end

        if yRange == 0
            yRange = 1;
        end

        labelYOffset = 0.025 * yRange;

        nBands_i = length(regressorNames_i);
        hbLabelsAct = {'HbO','HbR'};

        for r = 1:nBands_i

            regNameRaw = regressorNames_i{r};

            cleanRegName = strrep(regNameRaw, '_Hz', '');
            parts = split(cleanRegName, '_');
            
            if numel(parts) >= 3
                bandName = parts{1};
                lowFreq  = strrep(parts{2}, 'p', '.');
                highFreq = strrep(parts{3}, 'p', '.');
            
                cleanRegName = sprintf('%s %s to %s Hz', ...
                    bandName, lowFreq, highFreq);
            else
                cleanRegName = strrep(cleanRegName, '_', ' ');
                cleanRegName = [cleanRegName ' Hz'];
            end

            safeRegName = regexprep(regNameRaw, '[^a-zA-Z0-9_]', '_');

            betaHbO_vec = squeeze(B_uM_i(r,1,longChannels_i));
            betaHbR_vec = squeeze(B_uM_i(r,2,longChannels_i));

            betaHbO_vec = betaHbO_vec(:);
            betaHbR_vec = betaHbR_vec(:);
            localBandTaskMaxAbs_uM = max(abs([betaHbO_vec; betaHbR_vec]), [], 'omitnan');

            fig = figure('Visible','off', ...
                'Color','w', ...
                'Position',[100 100 1900 950]);

            t = tiledlayout(fig,1,2, ...
                'TileSpacing','compact', ...
                'Padding','compact');

            axHbO = nexttile(t,1);
            axHbR = nexttile(t,2);
            colormap(axHbO, cmapBWR);
            colormap(axHbR, cmapBWR);
            caxis(axHbO, thisCLim);
            caxis(axHbR, thisCLim);

            axesList = [axHbO axHbR];

            for h = 1:2

                ax = axesList(h);
                hold(ax,'on');

                if h == 1
                    betaVec_uM = betaHbO_vec;
                else
                    betaVec_uM = betaHbR_vec;
                end

                colormap(ax, cmapBWR);
                caxis(ax, thisCLim);

                for j = 1:length(longChannels_i)

                    ch = longChannels_i(j);
                    src = ml_pairs_i(ch,1);
                    det = ml_pairs_i(ch,2);

                    betaVal = betaVec_uM(j);

                    normVal = (betaVal - thisCLim(1)) / ...
                              (thisCLim(2) - thisCLim(1));
                    normVal = max(0, min(1, normVal));

                    colorIdx = round(1 + normVal * (size(cmapBWR,1) - 1));
                    lineColor = cmapBWR(colorIdx, :);

                    plot(ax, ...
                        [SrcPos_i(src,1), DetPos_i(det,1)], ...
                        [SrcPos_i(src,2), DetPos_i(det,2)], ...
                        '-', ...
                        'Color', [0.15 0.15 0.15], ...
                        'LineWidth', 6);

                    plot(ax, ...
                        [SrcPos_i(src,1), DetPos_i(det,1)], ...
                        [SrcPos_i(src,2), DetPos_i(det,2)], ...
                        '-', ...
                        'Color', lineColor, ...
                        'LineWidth', 5);

                    % Channel midpoint
                    midX = mean([SrcPos_i(src,1), DetPos_i(det,1)]);
                    midY = mean([SrcPos_i(src,2), DetPos_i(det,2)]);
                    
                    % Decide left vs right hemisphere based on channel midpoint
                    layoutCenterX = mean(allX);
                    
                    textOffset = 0.025 * xRange;
                    
                    if midX < layoutCenterX
                        % Left hemisphere: put value to LEFT of channel line
                        txtX = midX - textOffset;
                        txtAlign = 'right';
                        textOffset = 0.025 * xRange;
                    else
                        % Right hemisphere: put value to RIGHT of channel line
                        txtX = midX + textOffset;
                        txtAlign = 'left';
                    end
                    
                    txtY = midY;
                    
                    text(ax, txtX, txtY, sprintf('%.2f', betaVal), ...
                        'FontSize', 14, ...
                        'FontWeight', 'bold', ...
                        'Color', 'k', ...
                        'HorizontalAlignment', txtAlign, ...
                        'VerticalAlignment', 'middle', ...
                        'BackgroundColor', 'w', ...
                        'Margin', 0.2);
                end

                plot(ax, SrcPos_i(longSrcIdx,1), SrcPos_i(longSrcIdx,2), 'ro', ...
                    'MarkerSize', 10, ...
                    'MarkerFaceColor', 'r', ...
                    'MarkerEdgeColor', 'k', ...
                    'LineWidth', 1.2);

                plot(ax, DetPos_i(longDetIdx,1), DetPos_i(longDetIdx,2), 'bo', ...
                    'MarkerSize', 10, ...
                    'MarkerFaceColor', 'b', ...
                    'MarkerEdgeColor', 'k', ...
                    'LineWidth', 1.2);

                for ss = 1:length(longSrcIdx)
                    s = longSrcIdx(ss);

                    text(ax, SrcPos_i(s,1), SrcPos_i(s,2) + labelYOffset, sprintf('S%d', s), ...
                        'Color', 'r', ...
                        'FontSize', 14, ...
                        'FontWeight', 'bold', ...
                        'HorizontalAlignment', 'center');
                end

                for dd = 1:length(longDetIdx)
                    d = longDetIdx(dd);

                    if ismember(d, hideDetectorLabels)
                        continue;
                    end

                    text(ax, DetPos_i(d,1), DetPos_i(d,2) - labelYOffset, sprintf('D%d', d), ...
                        'Color', 'b', ...
                        'FontSize', 14, ...
                        'FontWeight', 'bold', ...
                        'HorizontalAlignment', 'center');
                end

                axis(ax,'equal');

                xPadLeft  = 0.12 * xRange;
                xPadRight = 0.18 * xRange;
                yPadTop   = 0.10 * yRange;
                yPadBot   = 0.08 * yRange;

                xlim(ax, [min(allX)-xPadLeft, max(allX)+xPadRight]);
                ylim(ax, [min(allY)-yPadBot, max(allY)+yPadTop]);

                axis(ax,'off');

                title(ax, hbLabelsAct{h}, ...
                    'FontSize',18, ...
                    'FontWeight','bold');
            end

            sgtitle(t, sprintf('Subject %s_%s_EEG_informed_fNIRS_GLM | %s | Activation map', ...
                subj_i, task_i, cleanRegName), ...
                'Interpreter','none', ...
                'FontSize',18, ...
                'FontWeight','bold');

            subtitle(t, sprintf('Band/Task max Beta abs = %.4f \\muM | Global max Beta abs = %.4f \\muM', ...
                localBandTaskMaxAbs_uM, globalActivationAbsMax_uM), ...
                'FontSize', 15, ...
                'FontWeight', 'normal');

            cb = colorbar(axHbR, 'eastoutside');
            cb.Label.String = 'Beta (\muM per 1 SD EEG-HRF regressor)';
            cb.Label.FontWeight = 'bold';
            cb.FontWeight = 'bold';
            cb.FontSize = 14;
            cb.Limits = thisCLim;

            hSrc = plot(axHbO, nan, nan, 'ro', ...
                'MarkerFaceColor','r', ...
                'MarkerEdgeColor','k');

            hDet = plot(axHbO, nan, nan, 'bo', ...
                'MarkerFaceColor','b', ...
                'MarkerEdgeColor','k');

            hLine = plot(axHbO, nan, nan, 'k-', 'LineWidth',2);

            lgd = legend(axHbO, [hSrc hDet hLine], ...
                {'Source','Detector','Channel line'}, ...
                'FontSize',12, ...
                'Box','on', ...
                'Location','none');
            
            lgd.AutoUpdate = 'off';
            lgd.Units = 'normalized';
            lgd.ItemTokenSize = [14 8];
            
            % right side, below title, not at very top
            lgd.Position = [0.82 0.78 0.06 0.055];

            outFig = fullfile(taskOutDir_i, ...
                sprintf('%s_%s_activation_map_%s_HbO_HbR.png', ...
                subj_i, task_i, safeRegName));

            exportgraphics(fig, outFig, 'Resolution', 300);
            close(fig);

            fprintf('Saved activation map:\n%s\n', outFig);
        end
    end
end


% ---------------------------------------------------------%
% Plot beta x HRF probe layout% NO side table% LONG channels only:
%   - long channel lines only%   - sources used by long channels only
%   - detectors used by long channels only
% ---------------------------------------------------------

fprintf('\nCreating beta x HRF probe-layout plots...\n');

waveScale = 4.3;
betaFontSize = 12;
waveLineWidth = 2.1;

hideDetectorLabels = 16;
hideDetectorDots   = 16;

for iA = 1:numel(ActivationMapStore)

subj_i = ActivationMapStore(iA).subjID;
task_i = ActivationMapStore(iA).task;
taskOutDir_i = ActivationMapStore(iA).taskOutDir;
regressorNames_i = ActivationMapStore(iA).regressorNames;
longChannels_i = ActivationMapStore(iA).longChannels;
ml_pairs_i = ActivationMapStore(iA).ml_pairs;
SrcPos_i = ActivationMapStore(iA).SrcPos;
DetPos_i = ActivationMapStore(iA).DetPos;
B_uM_i = ActivationMapStore(iA).B_uM;

if isempty(longChannels_i)
    continue;
end

keepLong = true(size(longChannels_i));
for j = 1:length(longChannels_i)
    ch = longChannels_i(j);
    if ml_pairs_i(ch,2) == 16
        keepLong(j) = false;
    end
end

longChannels_i = longChannels_i(keepLong);


if isempty(longChannels_i)
    continue;
end

nBands_i = length(regressorNames_i);

% Only sources/detectors used by long channels
longSrcIdx = unique(ml_pairs_i(longChannels_i,1));
longDetIdx = unique(ml_pairs_i(longChannels_i,2));

longDetIdx = setdiff(longDetIdx, hideDetectorDots);

% Mini HRF shapes using Homer3 idxBasis = 2 modified gamma

tMini = linspace(0, 15, 120);


tau_HbO = 3.0;
sigma_HbO = 3.0;

tau_HbR = 7.0;
sigma_HbR = 3.0;

hrfMini_HbO = (exp(1) .* ((tMini - tau_HbO).^2 ./ sigma_HbO^2)) .* ...
              exp(-((tMini - tau_HbO).^2 ./ sigma_HbO^2));
hrfMini_HbO(tMini < tau_HbO) = 0;
hrfMini_HbO = hrfMini_HbO ./ max(abs(hrfMini_HbO));

hrfMini_HbR = (exp(1) .* ((tMini - tau_HbR).^2 ./ sigma_HbR^2)) .* ...
              exp(-((tMini - tau_HbR).^2 ./ sigma_HbR^2));
hrfMini_HbR(tMini < tau_HbR) = 0;
hrfMini_HbR = hrfMini_HbR ./ max(abs(hrfMini_HbR));

% Visual beta scale
if globalActivationAbsMax_uM > 0 && isfinite(globalActivationAbsMax_uM)
    betaScale = globalActivationAbsMax_uM;
else
    betaScale = 1;
end

% Layout scaling based only on long-channel optodes
allX = [SrcPos_i(longSrcIdx,1); DetPos_i(longDetIdx,1)];
allY = [SrcPos_i(longSrcIdx,2); DetPos_i(longDetIdx,2)];

xRange = max(allX) - min(allX);
yRange = max(allY) - min(allY);

if xRange == 0
    xRange = 1;
end

if yRange == 0
    yRange = 1;
end

waveWidth = 0.045 * xRange;
waveAmp   = 0.033 * yRange * waveScale;

labelYOffset = 0.018 * yRange;

for r = 1:nBands_i
    regNameRaw = regressorNames_i{r};

    cleanRegName = strrep(regNameRaw, '_Hz', '');
    parts = split(cleanRegName, '_');
    
    if numel(parts) >= 3
        bandName = parts{1};
        lowFreq  = strrep(parts{2}, 'p', '.');
        highFreq = strrep(parts{3}, 'p', '.');
    
        cleanRegName = sprintf('%s %s to %s Hz', ...
            bandName, lowFreq, highFreq);
    else
        cleanRegName = strrep(cleanRegName, '_', ' ');
    end
    
    safeRegName = regexprep(regNameRaw, '[^a-zA-Z0-9_]', '_');
    
     fig = figure('Visible','off', ...
        'Color','w', ...
        'Position',[100 100 1200 950]);
    
    ax = axes(fig);
    hold(ax, 'on');

    % Draw LONG source-detector channel lines only
    for j = 1:length(longChannels_i)

        ch = longChannels_i(j);
        src = ml_pairs_i(ch,1);
        det = ml_pairs_i(ch,2);

        plot([SrcPos_i(src,1), DetPos_i(det,1)], ...
             [SrcPos_i(src,2), DetPos_i(det,2)], ...
             'k-', 'LineWidth', 1);
    end

    betaHbO_vec = squeeze(B_uM_i(r,1,longChannels_i));
    betaHbR_vec = squeeze(B_uM_i(r,2,longChannels_i));
    
    betaHbO_vec = betaHbO_vec(:);
    betaHbR_vec = betaHbR_vec(:);

    % Plot only sources used by LONG channels
    plot(SrcPos_i(longSrcIdx,1), SrcPos_i(longSrcIdx,2), 'ro', ...
        'MarkerSize', 8, ...
        'MarkerFaceColor', 'r', ...
        'MarkerEdgeColor', 'k');

    for ss = 1:length(longSrcIdx)
        s = longSrcIdx(ss);

        text(SrcPos_i(s,1), SrcPos_i(s,2) + labelYOffset, sprintf('S%d', s), ...
            'Color', 'r', ...
            'FontSize', 12, ...
            'FontWeight', 'bold', ...
            'HorizontalAlignment', 'center');
    end

    % Plot only detectors used by LONG channels
    plot(DetPos_i(longDetIdx,1), DetPos_i(longDetIdx,2), 'bo', ...
        'MarkerSize', 8, ...
        'MarkerFaceColor', 'b', ...
        'MarkerEdgeColor', 'k');

    for dd = 1:length(longDetIdx)
        d = longDetIdx(dd);

        if ismember(d, hideDetectorLabels)
            continue;
        end

        text(DetPos_i(d,1), DetPos_i(d,2) - labelYOffset, sprintf('D%d', d), ...
            'Color', 'b', ...
            'FontSize', 12, ...
            'FontWeight', 'bold', ...
            'HorizontalAlignment', 'center');
    end

    % Plot mini HbO/HbR HRF waves on LONG channels only
    for j = 1:length(longChannels_i)

        ch = longChannels_i(j);
        src = ml_pairs_i(ch,1);
        det = ml_pairs_i(ch,2);

        midX = mean([SrcPos_i(src,1), DetPos_i(det,1)]);
        midY = mean([SrcPos_i(src,2), DetPos_i(det,2)]);

        betaHbO = B_uM_i(r,1,ch);
        betaHbR = B_uM_i(r,2,ch);

        
        % Put mini HRF exactly centered on the long-channel midpoint
        x0 = midX - 0.5 * waveWidth;
        y0 = midY;
        


        xWave = x0 + linspace(0, waveWidth, numel(tMini));
        yBase = y0;

        yHbO = yBase + waveAmp * (betaHbO / betaScale) * hrfMini_HbO;
        yHbR = yBase + waveAmp * (betaHbR / betaScale) * hrfMini_HbR;

        plot(xWave, yHbO, 'r-', 'LineWidth', waveLineWidth);
        plot(xWave, yHbR, 'b-', 'LineWidth', waveLineWidth);

        plot([xWave(1), xWave(end)], [yBase, yBase], ...
            'k-', 'LineWidth', 1);

        txtX = x0 + 0.55 * waveWidth;
        txtY = yBase - 0.025 * yRange;
        lineStep = 0.020 * yRange;
        
        
        text(txtX, txtY, sprintf('O %.2f', betaHbO), ...
            'Color', 'r', ...
            'FontSize', betaFontSize, ...
            'FontWeight', 'bold', ...
            'HorizontalAlignment', 'center', ...
            'VerticalAlignment', 'top');
        
        text(txtX, txtY - lineStep, sprintf('R %.2f', betaHbR), ...
            'Color', 'b', ...
            'FontSize', betaFontSize, ...
            'FontWeight', 'bold', ...
            'HorizontalAlignment', 'center', ...
            'VerticalAlignment', 'top');
    end
    % Max absolute beta for this frequency band within this task
    thisBandHbO = squeeze(B_uM_i(r,1,longChannels_i));
    thisBandHbR = squeeze(B_uM_i(r,2,longChannels_i));
    
    thisBandMaxAbs_uM = max(abs([thisBandHbO(:); thisBandHbR(:)]), [], 'omitnan');

    axis(ax, 'equal');

    xlim_current = xlim(ax);
    ylim_current = ylim(ax);
    
    xPadLeft  = 0.15 * range(xlim_current);
    xPadRight = 0.07 * range(xlim_current);
    yPadTop   = 0.05 * range(ylim_current);
    yPadBot   = 0.05 * range(ylim_current);
    
    xlim(ax, [xlim_current(1) - xPadLeft, xlim_current(2) + xPadRight]);
    ylim(ax, [ylim_current(1) - yPadBot,  ylim_current(2) + yPadTop]);
    
    axis(ax, 'off');
    
    title(ax, { ...
        sprintf('Subject %s_%s_EEG-informed fNIRS GLM | %s | beta * HRF', ...
            subj_i, task_i, cleanRegName), ...
        sprintf('Band/task max abs = %.4f \\muM | global max abs = %.4f \\muM', ...
            thisBandMaxAbs_uM, globalActivationAbsMax_uM)}, ...
        'Interpreter', 'none', ...
        'FontSize', 14, ...
        'FontWeight', 'bold');
    %% Legend only
    hold(ax, 'on');
    
    hHbO = plot(ax, nan, nan, 'r-', 'LineWidth', 2);
    hHbR = plot(ax, nan, nan, 'b-', 'LineWidth', 2);
    hSrc = plot(ax, nan, nan, 'ro', 'MarkerFaceColor', 'r', 'MarkerEdgeColor', 'k');
    hDet = plot(ax, nan, nan, 'bo', 'MarkerFaceColor', 'b', 'MarkerEdgeColor', 'k');
    
    lgd = legend(ax, [hHbO hHbR hSrc hDet], ...
        {'HbO','HbR','Source','Detector'}, ...
        'FontSize',12, ...
        'Box','on', ...
        'Location','none');
    
    lgd.ItemTokenSize = [8 6];
    lgd.AutoUpdate = 'off';
    lgd.Units = 'normalized';
    lgd.Position = [0.78 0.80 0.04 0.09];
    outFig = fullfile(taskOutDir_i, ...
        sprintf('%s_%s_%s_beta_x_HRF_HbO_HbR_shared_axis_LONG_ONLY.png', ...
        subj_i, task_i, safeRegName));

    exportgraphics(fig, outFig, 'Resolution', 300);
    close(fig);

    fprintf('Saved beta x HRF LONG-only shared-axis plot:\n%s\n', outFig);
end


end

